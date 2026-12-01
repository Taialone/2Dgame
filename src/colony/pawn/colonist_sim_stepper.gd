class_name ColonistSimStepper
extends RefCounted
## Executes per-frame colonist navigation, needs, self-defense / drafted combat,
## autonomous job stepping, and door opening during travel.

const Navigation = preload("res://src/colony/pawn/colony_navigation.gd")
const Leadership = preload("res://src/colony/pawn/colony_leadership.gd")
const Equipment = preload("res://src/colony/combat/colony_equipment.gd")
const Tactics = preload("res://src/colony/combat/colony_tactics.gd")
const VehicleRenderer = preload("res://src/world/render/world_vehicle_renderer.gd")


static func order_move_pawn(map: Node2D, target_pawn: ColonistPawn, tile: Vector2i) -> bool:
	if target_pawn == null or target_pawn.downed:
		return false
	var path := Navigation.find_path(map.sim, target_pawn.get_tile_coords(), tile, target_pawn.pos.floor_id)
	if path.is_empty():
		target_pawn.clear_navigation()
		target_pawn.target_world_pos = null
		target_pawn.state = ColonistPawn.State.IDLE
		map.last_event_msg = Navigation.explain_unreachable(map.sim, target_pawn.get_tile_coords(), tile, target_pawn.pos.floor_id)
		return false
	target_pawn.clear_navigation()
	target_pawn.nav_path_tiles = path.slice(Navigation.steering_index(map.sim, target_pawn.pos, path))
	target_pawn.target_world_pos = WorldPosition.new(map.sim.region_id, tile.x * 1000 + 500, tile.y * 1000 + 500, target_pawn.pos.floor_id)
	target_pawn.state = ColonistPawn.State.MOVING
	map._refresh_window()
	return true


static func step_colonists(map: Node2D, dt: float) -> void:
	map.is_walking = false
	Leadership.update_auras(map.colonists)
	ColonyPsychology.step_social_interactions(map.colonists, dt)
	var ledger_tot: Dictionary = map.sim.get_colony_resource_ledger(map.zones).get("total", {}) as Dictionary
	var has_food: bool = (int(ledger_tot.get("food", 0)) + int(ledger_tot.get("meal", 0))) > 0
	for c_pawn: ColonistPawn in map.colonists.duplicate():
		if c_pawn == null:
			continue
		var indoors: bool = map.room_detector != null and map.room_detector.has_roof_at(c_pawn.get_tile_coords())
		var loy_ev: String = ColonyPsychology.step_loyalty(c_pawn, dt, map.colonists, indoors, has_food)
		if loy_ev == "deserted":
			if c_pawn.current_job_id != "" and map.scheduler != null:
				var dt_t: JobTicket = map.scheduler.get_ticket(c_pawn.current_job_id)
				if dt_t != null:
					dt_t.release_reservation()
				c_pawn.current_job_id = ""
			c_pawn.clear_navigation()
			map.colonists.erase(c_pawn)
			if map.pawn == c_pawn:
				map.pawn = Leadership.find_leader(map.colonists)
			map.last_event_msg = "%s deserted the colony due to low loyalty!" % c_pawn.display_name
			continue
		elif loy_ev == "strike":
			map.last_event_msg = "%s is on strike (low loyalty)!" % c_pawn.display_name
		step_single_colonist(map, c_pawn, dt)
	step_prisoners(map, dt)


static func step_prisoners(map: Node2D, dt: float) -> void:
	if map == null or not ("prisoners" in map) or (map.prisoners as Array).is_empty():
		return
	var leader := Leadership.find_leader(map.colonists)
	for pr_raw in (map.prisoners as Array).duplicate():
		var pr := pr_raw as ColonistPawn
		if pr == null or not pr.is_prisoner:
			continue
		var rate := 1.5 if leader != null else 0.0
		var near_ally := false
		for col: ColonistPawn in map.colonists:
			if col != null and not col.downed and not col.on_expedition and col.pos.floor_id == pr.pos.floor_id and col.pos.distance_meters_to(pr.pos) <= 8.0:
				near_ally = true
				break
		if near_ally:
			rate = 5.0
		if leader != null:
			rate += float(leader.renown) * 0.05
			if bool(leader.leader_skills.get("charisma", false)):
				rate *= 1.5
		pr.recruit_progress = minf(100.0, pr.recruit_progress + rate * dt)
		if pr.recruit_progress >= 100.0 and Leadership.can_recruit(map.colonists):
			(map.prisoners as Array).erase(pr)
			pr.is_prisoner = false
			pr.loyalty = 65.0
			if pr.role_title == "Raider":
				pr.role_title = pr.profession.capitalize() if pr.profession != "" else "Survivor"
			map.colonists.append(pr)
			Leadership.add_renown(map.colonists, 5)
			map._refresh_window()
			map.last_event_msg = "%s was won over and joined the colony!" % pr.display_name


static func step_single_colonist(map: Node2D, c_pawn: ColonistPawn, dt: float) -> void:
	if c_pawn == null or c_pawn.on_expedition:
		return
	var previous_goal: Variant = c_pawn.nav_path_tiles.back() if not c_pawn.nav_path_tiles.is_empty() else null
	var need_res: Dictionary = ColonyNeeds.step_pawn_needs(c_pawn, dt, map.sim, map.zones, map.room_detector, map.scheduler, map.storyteller.is_night(), map.colonists, map.storyteller.get_hour_of_day())
	if String(need_res.get("event_msg", "")) != "":
		map.last_event_msg = String(need_res["event_msg"])
	if c_pawn.downed:
		if c_pawn.is_mounted():
			dismount_pawn(map, c_pawn)
		c_pawn.pending_mount_vehicle = {}
		c_pawn.pending_interact_entity = {}
		c_pawn.attack_target = {}
		return
	if VehicleRenderer.VEHICLES_ENABLED and not c_pawn.pending_mount_vehicle.is_empty():
		var wm := c_pawn.pending_mount_vehicle.get("world_m", Vector2.ZERO) as Vector2
		var vpos := WorldPosition.from_meters(map.sim.region_id, wm.x, wm.y, c_pawn.pos.floor_id)
		if c_pawn.pos.distance_meters_to(vpos) <= 2.2:
			mount_pawn_to_vehicle(map, c_pawn, c_pawn.pending_mount_vehicle)
			c_pawn.clear_navigation()
			c_pawn.state = ColonistPawn.State.IDLE
			return
	if not c_pawn.pending_interact_entity.is_empty():
		var ent := c_pawn.pending_interact_entity
		var epos := WorldPosition.from_meters(map.sim.region_id, float(int(ent.get("tile_x", 0))) + 0.5, float(int(ent.get("tile_y", 0))) + 0.5, c_pawn.pos.floor_id)
		if c_pawn.pos.distance_meters_to(epos) <= 1.85:
			loot_crate_entity(map, c_pawn, ent)
			c_pawn.pending_interact_entity = {}
			c_pawn.clear_navigation()
			c_pawn.state = ColonistPawn.State.IDLE
			return

	if c_pawn.is_drafted:
		var hold_ground := c_pawn.combat_stance == ColonistPawn.CombatStance.STAND_GROUND or c_pawn.tactical_order == ColonistPawn.TacticalOrder.HOLD_POSITION
		var preferred_target: Dictionary = c_pawn.attack_target
		if not preferred_target.is_empty():
			if int(preferred_target.get("hp", 0)) <= 0 or not map.zombie_mgr.zombies.has(preferred_target):
				c_pawn.attack_target = {}
				if map.attack_target == preferred_target:
					map.attack_target = {}
				preferred_target = {}
		if preferred_target.is_empty() and c_pawn.combat_stance == ColonistPawn.CombatStance.AGGRESSIVE and not hold_ground and not (map.commander_mode and c_pawn.is_leader):
			var aggro_d := 14.0 + c_pawn.get_vision_bonus_m()
			var best_z: Dictionary = {}
			for z_cand: Dictionary in map.zombie_mgr.zombies:
				var zpos_c := z_cand.get("pos") as WorldPosition
				if zpos_c == null or zpos_c.floor_id != c_pawn.pos.floor_id:
					continue
				var zd := c_pawn.pos.distance_meters_to(zpos_c)
				if zd < aggro_d:
					aggro_d = zd
					best_z = z_cand
			if not best_z.is_empty():
				preferred_target = best_z
				c_pawn.attack_target = best_z
		if not preferred_target.is_empty():
			var tpos := preferred_target["pos"] as WorldPosition
			var wid_c := String(c_pawn.equipment.get("weapon", ""))
			var max_d := 7.5 if wid_c == "" else float(Equipment.get_weapon(wid_c).get("range_m", 7.5))
			if c_pawn.pos.distance_meters_to(tpos) > max_d and not hold_ground:
				if c_pawn.nav_path_tiles.is_empty() or c_pawn.nav_path_tiles.back() != tpos.to_tile_coords():
					if not order_move_pawn(map, c_pawn, tpos.to_tile_coords()):
						c_pawn.attack_target = {}
						if map.attack_target == preferred_target:
							map.attack_target = {}
						preferred_target = {}
		var atk: Dictionary = map.zombie_mgr.colonist_attack_nearest(map.sim, c_pawn, preferred_target, 7.5)
		if bool(atk.get("hit", false)):
			if float(atk.get("noise_m", 0.0)) > 0.0:
				map.zombie_mgr.alert_noise(c_pawn.pos, float(atk["noise_m"]))
				map.emit_noise_ripple(c_pawn.pos, float(atk["noise_m"]))
			if c_pawn.tactical_order == ColonistPawn.TacticalOrder.ATTACK_MOVE:
				c_pawn.clear_navigation()
			map.combat_tracers.append({"from": atk["from"], "to": atk["to"], "ttl": 0.16, "melee": bool(atk.get("melee", false))})
			if bool(atk.get("defeated", false)):
				Leadership.add_renown(map.colonists, 2 if c_pawn.is_leader else 1)
				if not preferred_target.is_empty() and int(preferred_target.get("hp", 0)) <= 0:
					c_pawn.attack_target = {}
					if map.attack_target == preferred_target:
						map.attack_target = {}
				map.last_event_msg = "%s defeated a zombie!" % c_pawn.display_name
			map._refresh_window()
		else:
			if bool(atk.get("out_of_ammo", false)):
				map.last_event_msg = "%s is out of ammo!" % c_pawn.display_name
			if c_pawn.tactical_order == ColonistPawn.TacticalOrder.ATTACK_MOVE and c_pawn.nav_path_tiles.is_empty() and c_pawn.order_anchor_tile.x != 2147483647:
				if c_pawn.get_tile_coords() != c_pawn.order_anchor_tile:
					order_move_pawn(map, c_pawn, c_pawn.order_anchor_tile)
				else:
					c_pawn.tactical_order = ColonistPawn.TacticalOrder.NONE
			elif c_pawn.tactical_order == ColonistPawn.TacticalOrder.PATROL and c_pawn.nav_path_tiles.is_empty():
				var next_pt := c_pawn.patrol_point_b if c_pawn.patrol_heading_b else c_pawn.patrol_point_a
				if next_pt.x != 2147483647:
					if c_pawn.get_tile_coords() == next_pt:
						c_pawn.patrol_heading_b = not c_pawn.patrol_heading_b
						next_pt = c_pawn.patrol_point_b if c_pawn.patrol_heading_b else c_pawn.patrol_point_a
					if next_pt.x != 2147483647 and c_pawn.get_tile_coords() != next_pt:
						order_move_pawn(map, c_pawn, next_pt)
	elif not bool(need_res.get("override_work", false)):
		if not c_pawn.attack_target.is_empty():
			c_pawn.attack_target = {}
		if not c_pawn.player_controlled and not c_pawn.has_meta("in_caravan") and not ColonySchedule.is_tile_allowed(c_pawn, c_pawn.get_tile_coords(), c_pawn.pos.floor_id, map.zones, map.room_detector, map.colony_alert_active):
			if c_pawn.current_job_id != "":
				var old_t: JobTicket = map.scheduler.get_ticket(c_pawn.current_job_id)
				if old_t != null:
					old_t.release_reservation()
				c_pawn.current_job_id = ""
			if c_pawn.nav_path_tiles.is_empty():
				var safe_tile: Vector2i = ColonySchedule.find_nearest_safe_tile(c_pawn, map.sim, map.zones, map.room_detector, map.colony_alert_active)
				if safe_tile.x != 2147483647:
					order_move_pawn(map, c_pawn, safe_tile)
		else:
			var def_range := 7.5 if Leadership.is_guarding_downed_leader(c_pawn, map.colonists) else 1.8
			var self_def: Dictionary = map.zombie_mgr.colonist_attack_nearest(map.sim, c_pawn, {}, def_range)
			if bool(self_def.get("hit", false)):
				if float(self_def.get("noise_m", 0.0)) > 0.0:
					map.zombie_mgr.alert_noise(c_pawn.pos, float(self_def["noise_m"]))
					map.emit_noise_ripple(c_pawn.pos, float(self_def["noise_m"]))
				map.combat_tracers.append({"from": self_def["from"], "to": self_def["to"], "ttl": 0.16, "melee": bool(self_def.get("melee", true))})
				if bool(self_def.get("defeated", false)):
					Leadership.add_renown(map.colonists, 2 if c_pawn.is_leader else 1)
			else:
				var work_dt := Leadership.get_work_dt(c_pawn, dt)
				var job_res: Dictionary = ColonyJobRunner.step_pawn_autonomous_job(
					c_pawn, map.sim, map.zones, map.blueprints, map.scheduler, map.room_detector, map.physics_root, map.chunk_bodies, work_dt,
					{
						"on_terrain_dirty": Callable(map, "_invalidate_terrain_cache"),
						"on_zones_dirty": Callable(map, "_refresh_window"),
						"on_survivor_rescued": Callable(map, "_on_survivor_rescued"),
						"on_vehicle_salvaged": Callable(map, "_on_vehicle_salvaged"),
						"is_tile_occupied": Callable(map, "_construction_site_occupied"),
						"bills": map.bills,
						"colonists": map.colonists,
						"colony_alert": map.colony_alert_active,
						"power_mgr": map.power_mgr,
						"zombie_mgr": map.zombie_mgr,
						"exploration": map.exploration,
					}
				)
				if String(job_res.get("event_msg", "")) != "":
					map.last_event_msg = String(job_res["event_msg"])
				if bool(job_res.get("world_changed", false)):
					map._sync_all_indoor_buildings()
	if not c_pawn.nav_path_tiles.is_empty() and previous_goal != c_pawn.nav_path_tiles.back():
		map._refresh_window()
	var speed := ColonistPawn.DEFAULT_DRAFT_SPEED_MPS if c_pawn.is_drafted else ColonistPawn.DEFAULT_WALK_SPEED_MPS
	if c_pawn.is_mounted():
		speed = 7.5 if c_pawn.mounted_vehicle_tex.begins_with("motorbike_") else 10.0
	else:
		speed *= c_pawn.get_move_speed_multiplier()
	var budget := speed * dt * 1000.0
	var choose_heading := not c_pawn.nav_path_tiles.is_empty() and c_pawn.nav_path_tiles[0] == c_pawn.get_tile_coords()
	while not c_pawn.nav_path_tiles.is_empty() and budget > 0.0:
		if choose_heading:
			var visible := Navigation.steering_index(map.sim, c_pawn.pos, c_pawn.nav_path_tiles)
			if visible > 0:
				c_pawn.nav_path_tiles = c_pawn.nav_path_tiles.slice(visible)
				map._refresh_window()
			choose_heading = false
		var tile := c_pawn.nav_path_tiles[0]
		var offset := Vector2(tile.x * 1000 + 500 - c_pawn.pos.east_mm, tile.y * 1000 + 500 - c_pawn.pos.north_mm)
		var distance := offset.length()
		var step := offset.limit_length(minf(budget, 100.0))
		var e := c_pawn.pos.east_mm + roundi(step.x)
		var n := c_pawn.pos.north_mm + roundi(step.y)
		open_door_if_closed(map, c_pawn, tile)
		if not map.sim._can_stand_at(e, n, c_pawn.pos.floor_id):
			var goal: Vector2i = c_pawn.nav_path_tiles.back()
			var reroute := Navigation.find_path(map.sim, c_pawn.get_tile_coords(), goal, c_pawn.pos.floor_id)
			if reroute.is_empty():
				c_pawn.clear_navigation()
				c_pawn.target_world_pos = null
				c_pawn.state = ColonistPawn.State.IDLE
				var blocked_t: JobTicket = map.scheduler.get_ticket(c_pawn.current_job_id)
				if blocked_t != null:
					blocked_t.release_reservation()
					c_pawn.job_retry_delays[blocked_t.ticket_id] = 3.0
					c_pawn.current_job_id = ""
				map.last_event_msg = "%s: %s" % [c_pawn.display_name, Navigation.explain_unreachable(map.sim, c_pawn.get_tile_coords(), goal, c_pawn.pos.floor_id)]
			else:
				c_pawn.nav_path_tiles = reroute
			map._refresh_window()
			return
		c_pawn.pos.east_mm = e
		c_pawn.pos.north_mm = n
		if distance > 0.0:
			var metric_dir := offset.normalized()
			var iso_dir := FloatingOrigin.meters_to_iso(metric_dir).normalized()
			c_pawn.set_meta("facing_metric", metric_dir)
			c_pawn.facing = iso_dir
			if c_pawn == map.pawn:
				map.is_walking = true
				map.facing_dir = iso_dir
		budget -= step.length()
		if step.length() + 0.01 < distance:
			if budget < 0.5:
				_sync_carried_pawn(map, c_pawn)
				return
			continue
		c_pawn.nav_path_tiles.pop_front()
		choose_heading = true
		if c_pawn.nav_path_tiles.is_empty():
			c_pawn.target_world_pos = null
			if c_pawn.current_job_id == "":
				c_pawn.state = ColonistPawn.State.IDLE
			map._refresh_window()
	_sync_carried_pawn(map, c_pawn)
	try_auto_dropoff_inventory(map, c_pawn)


static func open_door_if_closed(map: Node2D, c_pawn: ColonistPawn, tile: Vector2i) -> void:
	if map.sim.streamer.get_tile_at(map.sim.region_id, tile.x, tile.y, c_pawn.pos.floor_id) != ChunkData.TileType.DOOR_CLOSED:
		return
	var opened_entity := false
	for entity: Dictionary in map.sim.streamer.find_entities_near(c_pawn.pos, 2.2):
		if entity.get("kind") == "door" and Vector2i(int(entity["tile_x"]), int(entity["tile_y"])) == tile:
			map.sim.streamer.set_entity_delta(String(entity["entity_id"]), {"open": true})
			map._update_door_physics_shape(String(entity["entity_id"]), true)
			var door_ck_e := WorldPosition.new(map.sim.region_id, tile.x * 1000 + 500, tile.y * 1000 + 500, c_pawn.pos.floor_id).to_chunk_key()
			if map.has_method("_invalidate_chunk_cache"):
				map._invalidate_chunk_cache(door_ck_e.to_id())
			else:
				map._invalidate_terrain_cache()
			opened_entity = true
			break
	if not opened_entity:
		map.sim.streamer.set_tile_override(map.sim.region_id, tile.x, tile.y, c_pawn.pos.floor_id, ChunkData.TileType.DOOR_OPEN)
		var door_ck := WorldPosition.new(map.sim.region_id, tile.x * 1000 + 500, tile.y * 1000 + 500, c_pawn.pos.floor_id).to_chunk_key()
		ChunkColliderBuilder.rebuild_chunk_collider_and_nav(map.sim, door_ck, map.physics_root, map.chunk_bodies)
		if map.has_method("_invalidate_chunk_cache"):
			map._invalidate_chunk_cache(door_ck.to_id())
		else:
			map._invalidate_terrain_cache()


static func interrupt_player_order(map: Node2D, pawn: ColonistPawn, drop_carried: bool = true) -> void:
	# A new order releases both the job and its cargo reservation before changing paths.
	var ticket: JobTicket = map.scheduler.get_ticket(pawn.current_job_id)
	if ticket != null and ticket.assigned_pawn_id == pawn.pawn_id:
		if ticket.payload.has("reserved_dest"):
			map.zones.release_stockpile_reservation(ticket.payload["reserved_dest"], int(ticket.payload.get("reserved_count", 0)), pawn.pos.floor_id)
			ticket.payload.erase("reserved_dest")
			ticket.payload.erase("reserved_count")
		ticket.release_reservation()
		if ticket.job_type == JobTicket.JobType.HAUL_ITEM and pawn.carrying_count > 0:
			ticket.status = JobTicket.Status.CANCELLED
	if drop_carried:
		if pawn.carrying_item_id != "" and pawn.carrying_count > 0:
			map.sim.spawn_ground_item(pawn.carrying_item_id, pawn.carrying_count, pawn.get_tile_coords(), pawn.pos.floor_id)
		pawn.carrying_item_id = ""
		pawn.carrying_count = 0
	_sync_carried_pawn(map, pawn)
	pawn.carrying_pawn_id = ""
	pawn.current_job_id = ""
	pawn.active_need_goal = ""
	pawn.need_target_tile = ColonyNeeds.NEED_UNSET
	pawn.attack_target = {}
	pawn.pending_mount_vehicle = {}
	pawn.pending_interact_entity = {}
	pawn.clear_navigation()
	pawn.target_world_pos = null
	pawn.state = ColonistPawn.State.IDLE


static func move_pawn_direct(map: Node2D, c_pawn: ColonistPawn, metric_dir: Vector2, dt: float, sprint: bool = false) -> bool:
	if map == null or map.sim == null or c_pawn == null or c_pawn.downed or c_pawn.on_expedition or dt <= 0.0:
		return false
	if metric_dir.length_squared() <= 0.000001:
		return false
	var norm_dir := metric_dir.normalized()
	var speed := (2.95 if sprint else ColonistPawn.DEFAULT_DRAFT_SPEED_MPS) * c_pawn.get_move_speed_multiplier()
	var total_mm := speed * dt * float(WorldPosition.TILE_MM)
	var dx_mm := roundi(norm_dir.x * total_mm)
	var dy_mm := roundi(norm_dir.y * total_mm)
	if dx_mm == 0 and dy_mm == 0:
		dx_mm = signi(roundi(norm_dir.x * 100.0))
		dy_mm = signi(roundi(norm_dir.y * 100.0))
	var prev_ck := c_pawn.get_chunk_key().to_id()
	var moved := false
	for axis in 2:
		var rem := dx_mm if axis == 0 else dy_mm
		while rem != 0:
			var step := clampi(rem, -100, 100)
			rem -= step
			var ce := c_pawn.pos.east_mm + (step if axis == 0 else 0)
			var cn := c_pawn.pos.north_mm + (0 if axis == 0 else step)
			var front_tile := WorldPosition.new(c_pawn.pos.region_id, ce, cn, c_pawn.pos.floor_id).to_tile_coords()
			open_door_if_closed(map, c_pawn, front_tile)
			if map.sim._can_stand_at(ce, cn, c_pawn.pos.floor_id):
				c_pawn.pos.east_mm = ce
				c_pawn.pos.north_mm = cn
				moved = true
			else:
				break
	c_pawn.set_meta("facing_metric", norm_dir)
	var iso_dir := FloatingOrigin.meters_to_iso(norm_dir).normalized()
	c_pawn.facing = iso_dir
	c_pawn.state = ColonistPawn.State.MOVING if moved else ColonistPawn.State.IDLE
	map.is_walking = moved
	map.facing_dir = iso_dir
	_sync_carried_pawn(map, c_pawn)
	map.sim.player_pos = c_pawn.pos
	map.camera_focus_world_pos = c_pawn.pos.duplicate_pos()
	if map.sim.floating_origin.update_for_camera(map.camera_focus_world_pos):
		map._reposition_physics_bodies_after_origin_shift()
	if c_pawn.get_chunk_key().to_id() != prev_ck:
		map._refresh_window()
	try_auto_dropoff_inventory(map, c_pawn)
	return moved


static func try_auto_dropoff_inventory(map: Node2D, c_pawn: ColonistPawn) -> int:
	if map == null or map.sim == null or map.zones == null or c_pawn == null or c_pawn.inventory.is_empty():
		return 0
	var pt := c_pawn.get_tile_coords()
	var fid := c_pawn.pos.floor_id
	var is_sp: bool = map.zones.get_zone_at(pt, fid) == ZoneManager.ZoneType.STOCKPILE
	if not is_sp:
		var st: Dictionary = map.sim.streamer.get_placed_structure(map.sim.region_id, pt.x, pt.y, fid)
		is_sp = String(st.get("id", "")) == "storage_crate"
	if not is_sp:
		return 0
	var total_deposited := 0
	for k_raw in c_pawn.inventory.keys().duplicate():
		var k := String(k_raw)
		var cnt := int(c_pawn.inventory[k_raw])
		if k != "" and cnt > 0 and map.zones.is_item_allowed_at_stockpile(pt, k, fid):
			map.sim.spawn_ground_item(k, cnt, pt, fid)
			c_pawn.inventory.erase(k)
			total_deposited += cnt
	if total_deposited > 0:
		map.last_event_msg = "%s auto-deposited %d items into Stockpile" % [c_pawn.display_name, total_deposited]
	return total_deposited


static func barricade_door_at(map: Node2D, c_pawn: ColonistPawn, tile: Vector2i) -> Dictionary:
	if map == null or map.sim == null:
		return {"ok": false, "reason": "No simulation"}
	var fid := c_pawn.pos.floor_id if c_pawn != null else 0
	var door_tile := Vector2i(2147483647, 2147483647)
	var door_eid := ""
	var candidates: Array[Vector2i] = [tile, tile + Vector2i.UP, tile + Vector2i.DOWN, tile + Vector2i.LEFT, tile + Vector2i.RIGHT]
	for ct: Vector2i in candidates:
		var tt: int = map.sim.streamer.get_tile_at(map.sim.region_id, ct.x, ct.y, fid)
		if tt == ChunkData.TileType.DOOR_CLOSED or tt == ChunkData.TileType.DOOR_OPEN:
			door_tile = ct
			break
	if door_tile.x == 2147483647:
		return {"ok": false, "reason": "No door nearby to barricade"}

	var dpos := WorldPosition.from_meters(map.sim.region_id, float(door_tile.x) + 0.5, float(door_tile.y) + 0.5, fid)
	for ent: Dictionary in map.sim.streamer.find_entities_near(dpos, 1.2):
		if ent.get("kind") == "door" and Vector2i(int(ent["tile_x"]), int(ent["tile_y"])) == door_tile:
			door_eid = String(ent.get("entity_id", ""))
			break

	# Pay 2 wood from pawn inventory or stockpile
	var have_w := (c_pawn.get_inventory_count("wood") if c_pawn != null else 0) + int(map.sim.get_colony_resource_ledger(map.zones).get("stockpile", {}).get("wood", 0))
	if have_w < 2:
		map.last_event_msg = "Need 2 Wood to barricade door"
		return {"ok": false, "reason": "Need 2 Wood"}
	var rem := 2
	if c_pawn != null:
		rem -= c_pawn.remove_inventory_item("wood", rem)
	if rem > 0:
		map.sim.consume_colony_item("wood", rem, map.zones)

	if door_eid != "":
		map.sim.streamer.set_entity_delta(door_eid, {"open": false, "barricade_hp": 180})
		map._update_door_physics_shape(door_eid, false)
	else:
		map.sim.streamer.set_tile_override(map.sim.region_id, door_tile.x, door_tile.y, fid, ChunkData.TileType.DOOR_CLOSED)
		var dck := dpos.to_chunk_key()
		ChunkColliderBuilder.rebuild_chunk_collider_and_nav(map.sim, dck, map.physics_root, map.chunk_bodies)

	var obs_key := "%s:%d:%d:%d" % [map.sim.region_id, door_tile.x, door_tile.y, fid]
	var cur_hp := int(map.zombie_mgr.obstacle_hp.get(obs_key, 100))
	var new_hp := cur_hp + 180
	map.zombie_mgr.obstacle_hp[obs_key] = new_hp
	map.zombie_mgr.alert_noise(dpos, 5.0)
	map.emit_noise_ripple(dpos, 5.0)
	map._invalidate_terrain_cache()
	map.last_event_msg = "Barricaded door (%d HP)" % new_hp
	return {"ok": true, "tile": door_tile, "hp": new_hp}


static func direct_attack_toward(map: Node2D, c_pawn: ColonistPawn, click_px: Vector2, world_pos: WorldPosition) -> Dictionary:
	if map == null or map.sim == null or c_pawn == null or c_pawn.downed or c_pawn.on_expedition:
		return {"hit": false}
	var dx_m := float(world_pos.east_mm - c_pawn.pos.east_mm) * 0.001
	var dy_m := float(world_pos.north_mm - c_pawn.pos.north_mm) * 0.001
	var aim_metric := Vector2(dx_m, dy_m)
	if aim_metric.length_squared() > 0.0001:
		aim_metric = aim_metric.normalized()
		c_pawn.set_meta("facing_metric", aim_metric)
		c_pawn.facing = FloatingOrigin.meters_to_iso(aim_metric).normalized()
	var wid := String(c_pawn.equipment.get("weapon", ""))
	var wspec := Equipment.get_weapon(wid)
	var eff_range := 2.0 if wid == "" else float(wspec.get("range_m", 2.0))
	var best_z: Dictionary = {}
	var best_score := INF
	for z: Dictionary in map.zombie_mgr.zombies:
		var zpos := z.get("pos") as WorldPosition
		if zpos == null or zpos.floor_id != c_pawn.pos.floor_id:
			continue
		var zscr: Vector2 = map._screen_pos(zpos)
		var hit_box := Rect2(zscr - Vector2(18, 48) * map.zoom_level, Vector2(36, 52) * map.zoom_level)
		var d := c_pawn.pos.distance_meters_to(zpos)
		if d > eff_range + 0.5:
			continue
		if hit_box.has_point(click_px):
			best_z = z
			break
		var zvec := Vector2(float(zpos.east_mm - c_pawn.pos.east_mm), float(zpos.north_mm - c_pawn.pos.north_mm))
		var dot_val := 1.0 if zvec.length_squared() <= 0.0001 else aim_metric.dot(zvec.normalized())
		if (dot_val >= 0.35 or d <= 2.0) and d < best_score:
			best_score = d
			best_z = z
	if best_z.is_empty():
		map.last_event_msg = "%s swings/aims — no zombie in range" % c_pawn.display_name
		return {"hit": false}
	var atk: Dictionary = map.zombie_mgr.colonist_attack_nearest(map.sim, c_pawn, best_z, eff_range + 0.5)
	if bool(atk.get("hit", false)):
		if float(atk.get("noise_m", 0.0)) > 0.0:
			map.zombie_mgr.alert_noise(c_pawn.pos, float(atk["noise_m"]))
		map.combat_tracers.append({"from": atk["from"], "to": atk["to"], "ttl": 0.16, "melee": bool(atk.get("melee", false))})
		if bool(atk.get("defeated", false)):
			Leadership.add_renown(map.colonists, 2 if c_pawn.is_leader else 1)
			map.last_event_msg = "%s defeated a zombie!" % c_pawn.display_name
		else:
			map.last_event_msg = "%s hit zombie!" % c_pawn.display_name
		map._refresh_window()
	elif bool(atk.get("out_of_ammo", false)):
		map.last_event_msg = "%s is out of ammo!" % c_pawn.display_name
	return atk


static func direct_interact_nearby(map: Node2D, c_pawn: ColonistPawn) -> Dictionary:
	if map == null or map.sim == null or c_pawn == null or c_pawn.downed or c_pawn.on_expedition:
		return {"ok": false}
	var fid := c_pawn.pos.floor_id
	var ptile := c_pawn.get_tile_coords()
	# 1. Drop carried downed ally (to nearby bed if present, else gently on ground)
	if c_pawn.carrying_pawn_id != "":
		for ally: ColonistPawn in map.colonists:
			if ally.pawn_id == c_pawn.carrying_pawn_id:
				ally.pos = c_pawn.pos.duplicate_pos()
				break
		c_pawn.carrying_pawn_id = ""
		map.last_event_msg = "%s set down carried survivor" % c_pawn.display_name
		return {"ok": true, "kind": "drop_pawn"}
	# 2. Treat or pick up nearby downed colonist
	for ally: ColonistPawn in map.colonists:
		if ally == null or ally == c_pawn or not ally.downed or ally.pos.floor_id != fid:
			continue
		if c_pawn.pos.distance_meters_to(ally.pos) <= 2.2:
			if c_pawn.carrying_item_id == "medkit" and c_pawn.carrying_count > 0:
				c_pawn.carrying_count -= 1
				if c_pawn.carrying_count <= 0:
					c_pawn.carrying_item_id = ""
				ally.treat_injuries(int(c_pawn.skills.get("medical", 3)), true)
				map.last_event_msg = "%s treated %s with medkit" % [c_pawn.display_name, ally.display_name]
				return {"ok": true, "kind": "treat_ally"}
			c_pawn.carrying_pawn_id = ally.pawn_id
			_sync_carried_pawn(map, c_pawn)
			map.last_event_msg = "%s is carrying %s" % [c_pawn.display_name, ally.display_name]
			return {"ok": true, "kind": "carry_ally"}
	# 3. Rescue nearby unrescued survivor
	for surv: Dictionary in map._collect_visible_unrescued_survivors():
		var st := Vector2i(int(surv.get("tile_x", 0)), int(surv.get("tile_y", 0)))
		var spos := WorldPosition.from_meters(map.sim.region_id, float(st.x) + 0.5, float(st.y) + 0.5, fid)
		if c_pawn.pos.distance_meters_to(spos) <= 2.2:
			var np: ColonistPawn = map.recruit_survivor(surv, st)
			if np != null:
				return {"ok": true, "kind": "rescue_survivor", "pawn_id": np.pawn_id}
	# 4. Toggle nearby OSM door or loot crate
	for ent: Dictionary in map.sim.streamer.find_entities_near(c_pawn.pos, 2.0):
		var ekind := String(ent.get("kind", ""))
		if ekind == "door":
			var dtile := Vector2i(int(ent.get("tile_x", 0)), int(ent.get("tile_y", 0)))
			var is_open := bool(ent.get("open", ent.get("default_open", false)))
			if is_open and dtile == ptile:
				continue
			map.sim.streamer.set_entity_delta(String(ent["entity_id"]), {"open": not is_open})
			map._update_door_physics_shape(String(ent["entity_id"]), not is_open)
			map._invalidate_terrain_cache()
			map.last_event_msg = "%s %s door" % [c_pawn.display_name, "closed" if is_open else "opened"]
			return {"ok": true, "kind": "door", "open": not is_open}
		elif (ekind == "crate" or (ekind == "furniture" and bool(ent.get("lootable", false)))) and not bool(ent.get("looted", false)):
			var lres := loot_crate_entity(map, c_pawn, ent)
			if bool(lres.get("ok", false)):
				return lres
	# 5. Toggle nearby player-built door / gate
	for off: Vector2i in [Vector2i.ZERO, Vector2i.UP, Vector2i.DOWN, Vector2i.LEFT, Vector2i.RIGHT]:
		var dt := ptile + off
		var tt: int = map.sim.streamer.get_tile_at(map.sim.region_id, dt.x, dt.y, fid)
		if tt == ChunkData.TileType.DOOR_CLOSED or (tt == ChunkData.TileType.DOOR_OPEN and off != Vector2i.ZERO):
			var next_tt := ChunkData.TileType.DOOR_OPEN if tt == ChunkData.TileType.DOOR_CLOSED else ChunkData.TileType.DOOR_CLOSED
			map.sim.streamer.set_tile_override(map.sim.region_id, dt.x, dt.y, fid, next_tt)
			var dck := WorldPosition.from_meters(map.sim.region_id, float(dt.x) + 0.5, float(dt.y) + 0.5, fid).to_chunk_key()
			ChunkColliderBuilder.rebuild_chunk_collider_and_nav(map.sim, dck, map.physics_root, map.chunk_bodies)
			map._invalidate_terrain_cache()
			map.last_event_msg = "%s %s door" % [c_pawn.display_name, "opened" if next_tt == ChunkData.TileType.DOOR_OPEN else "closed"]
			return {"ok": true, "kind": "built_door"}
	# 6. Pick up nearby ground item into 100/type inventory (or deposit bag onto Stockpile)
	for off: Vector2i in [Vector2i.ZERO, Vector2i.UP, Vector2i.DOWN, Vector2i.LEFT, Vector2i.RIGHT]:
		var items: Array = map.sim.get_ground_items_at_tile(ptile + off, fid)
		for item: Dictionary in items:
			var itype := String(item.get("item_type", ""))
			var iid := String(item.get("item_id", ""))
			var cnt := int(item.get("count", 0))
			if itype == "" or cnt <= 0:
				continue
			if itype == "ammo":
				var took_a: int = map.sim.consume_ground_item(iid, cnt)
				c_pawn.ammo_count += took_a
				map.last_event_msg = "%s loaded +%d ammo" % [c_pawn.display_name, took_a]
				return {"ok": true, "kind": "pickup_ammo", "count": took_a}
			var room: int = c_pawn.get_inventory_free(itype)
			if room > 0:
				var took: int = map.sim.consume_ground_item(iid, mini(cnt, room))
				if took > 0:
					c_pawn.add_inventory_item(itype, took)
					map.last_event_msg = "%s stored %d %s (%d/%d)" % [c_pawn.display_name, took, itype, c_pawn.get_inventory_count(itype), ColonistPawn.MAX_PER_TYPE_INVENTORY]
					return {"ok": true, "kind": "pickup_item", "item_type": itype, "count": took}
	if not c_pawn.inventory.is_empty():
		for off: Vector2i in [Vector2i.ZERO, Vector2i.UP, Vector2i.DOWN, Vector2i.LEFT, Vector2i.RIGHT]:
			var st_t := ptile + off
			var is_sp: bool = map.zones.get_zone_at(st_t, fid) == ZoneManager.ZoneType.STOCKPILE
			if not is_sp:
				var st_d: Dictionary = map.sim.streamer.get_placed_structure(map.sim.region_id, st_t.x, st_t.y, fid)
				is_sp = String(st_d.get("id", "")) == "storage_crate"
			if is_sp:
				var dep_types := 0
				for k_raw in c_pawn.inventory.keys():
					var k := String(k_raw)
					var cnt_d := int(c_pawn.inventory[k_raw])
					if k != "" and cnt_d > 0:
						map.sim.spawn_ground_item(k, cnt_d, st_t, fid)
						dep_types += 1
				c_pawn.inventory.clear()
				map.last_event_msg = "%s deposited %d resource type(s) into Stockpile" % [c_pawn.display_name, dep_types]
				return {"ok": true, "kind": "deposit_bag"}
	map.last_event_msg = "Nothing nearby to interact with"
	return {"ok": false}

static func _sync_carried_pawn(map: Node2D, carrier: ColonistPawn) -> void:
	if carrier.carrying_pawn_id == "":
		return
	for p: ColonistPawn in map.colonists:
		if p.pawn_id == carrier.carrying_pawn_id and p.downed:
			p.pos = carrier.pos.duplicate_pos()
			return


static func construction_site_occupied(map: Node2D, tile: Vector2i, floor_id: int) -> bool:
	for colonist: ColonistPawn in map.colonists:
		if colonist.on_expedition or colonist.hp <= 0:
			continue
		if colonist.pos.floor_id != floor_id:
			continue
		var radius := ColonistPawn.DEFAULT_RADIUS_MM
		if colonist.pos.east_mm + radius > tile.x * 1000 and colonist.pos.east_mm - radius < (tile.x + 1) * 1000 and colonist.pos.north_mm + radius > tile.y * 1000 and colonist.pos.north_mm - radius < (tile.y + 1) * 1000:
			return true
	return false


static func mount_pawn_to_vehicle(map: Node2D, c_pawn: ColonistPawn, veh: Dictionary) -> void:
	if not VehicleRenderer.VEHICLES_ENABLED or c_pawn == null or c_pawn.downed or veh.is_empty():
		return
	var vid := String(veh.get("vehicle_id", ""))
	if vid == "":
		return
	if c_pawn.is_mounted():
		dismount_pawn(map, c_pawn)
	map.claimed_vehicles[vid] = c_pawn.pawn_id
	c_pawn.mounted_vehicle_id = vid
	c_pawn.mounted_vehicle_tex = String(veh.get("tex_id", "motorbike_red"))
	c_pawn.mounted_vehicle_flip = bool(veh.get("flip", false))
	c_pawn.pending_mount_vehicle = {}
	var vlabel := "motorbike" if c_pawn.mounted_vehicle_tex.begins_with("motorbike_") else "car"
	map.last_event_msg = "%s mounted %s ([X] or Right-Click self to dismount)" % [c_pawn.display_name, vlabel]
	map.queue_redraw()


static func dismount_pawn(map: Node2D, c_pawn: ColonistPawn) -> void:
	if c_pawn == null or not c_pawn.is_mounted():
		return
	var ptile := c_pawn.get_tile_coords()
	var drop_id := "parked_%s_%d_%d_%d" % [c_pawn.pawn_id, ptile.x, ptile.y, roundi(float(map.elapsed) * 10.0)]
	map.parked_vehicles[drop_id] = {
		"vehicle_id": drop_id,
		"tile": ptile,
		"world_m": Vector2(float(c_pawn.pos.east_mm) / 1000.0, float(c_pawn.pos.north_mm) / 1000.0),
		"tex_id": c_pawn.mounted_vehicle_tex,
		"flip": c_pawn.mounted_vehicle_flip,
	}
	c_pawn.clear_mount()
	map.last_event_msg = "%s dismounted vehicle" % c_pawn.display_name
	map.queue_redraw()


static func find_lootable_crate_at(sim: WorldSimulation, tile: Vector2i, floor_id: int) -> Dictionary:
	var probe := WorldPosition.from_meters(sim.region_id, float(tile.x) + 0.5, float(tile.y) + 0.5, floor_id)
	for ent: Dictionary in sim.streamer.find_entities_near(probe, 1.2):
		if String(ent.get("kind", "")) == "crate" and not bool(ent.get("looted", false)):
			if Vector2i(int(ent.get("tile_x", 0)), int(ent.get("tile_y", 0))) == tile:
				return ent
	return {}


static func loot_crate_entity(map: Node2D, c_pawn: ColonistPawn, ent: Dictionary) -> Dictionary:
	if c_pawn == null or ent.is_empty():
		return {"ok": false}
	var eid := String(ent.get("entity_id", ""))
	if eid == "" or bool(ent.get("looted", false)):
		map.last_event_msg = "Crate is already empty."
		return {"ok": false}
	var items: Array = ent.get("items", []) if (ent.has("items") and not (ent.get("items", []) as Array).is_empty()) else ent.get("default_items", [])
	var taken: Array[String] = []
	for item in items:
		var s := String(item)
		map.sim.player_inventory.append(s)
		taken.append(s)
	map.sim.streamer.set_entity_delta(eid, {"looted": true, "items": []})
	map.last_event_msg = "%s looted from crate: %s" % [c_pawn.display_name, ", ".join(PackedStringArray(taken)) if not taken.is_empty() else "empty"]
	map._invalidate_terrain_cache()
	map.queue_redraw()
	return {"ok": true, "entity_id": eid, "items_taken": taken}
