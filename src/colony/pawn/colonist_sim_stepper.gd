class_name ColonistSimStepper
extends RefCounted
## Executes per-frame colonist navigation, needs, self-defense / drafted combat,
## autonomous job stepping, and door opening during travel.

const Navigation = preload("res://src/colony/pawn/colony_navigation.gd")
const Leadership = preload("res://src/colony/pawn/colony_leadership.gd")
const Equipment = preload("res://src/colony/combat/colony_equipment.gd")
const Tactics = preload("res://src/colony/combat/colony_tactics.gd")
const VehicleRenderer = preload("res://src/world/render/world_vehicle_renderer.gd")
const DirectActions = preload("res://src/colony/pawn/colonist_direct_actions.gd")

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
	if c_pawn.has_meta("pending_pickup_tile"):
		var pk_tile := c_pawn.get_meta("pending_pickup_tile") as Vector2i
		if Navigation.is_adjacent_or_on(c_pawn.get_tile_coords(), pk_tile):
			DirectActions.pickup_ground_items_at(map, c_pawn, pk_tile)
			c_pawn.remove_meta("pending_pickup_tile")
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
		if not c_pawn.player_controlled and not c_pawn.is_escort and not c_pawn.has_meta("in_caravan") and not ColonySchedule.is_tile_allowed(c_pawn, c_pawn.get_tile_coords(), c_pawn.pos.floor_id, map.zones, map.room_detector, map.colony_alert_active):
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
			elif not c_pawn.is_escort and not bool(c_pawn.get_meta("working_indoors", false)) and (c_pawn.current_job_id != "" or not (c_pawn.is_leader and (bool(c_pawn.get_meta("lock_player_only", false)) or (map.colony_hud != null and map.colony_hud.field_mode)))):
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
				if c_pawn.current_job_id == "" and c_pawn.nav_path_tiles.is_empty():
					DirectActions.try_npc_bag_pickup(map, c_pawn, dt)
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
	if pawn.has_meta("pending_pickup_tile"):
		pawn.remove_meta("pending_pickup_tile")
	pawn.clear_navigation()
	pawn.target_world_pos = null
	pawn.state = ColonistPawn.State.IDLE

static func move_pawn_direct(map: Node2D, c_pawn: ColonistPawn, metric_dir: Vector2, dt: float, sprint: bool = false) -> bool:
	return DirectActions.move_pawn_direct(map, c_pawn, metric_dir, dt, sprint)

static func try_auto_dropoff_inventory(map: Node2D, c_pawn: ColonistPawn) -> int:
	return DirectActions.try_auto_dropoff_inventory(map, c_pawn)

static func barricade_door_at(map: Node2D, c_pawn: ColonistPawn, tile: Vector2i) -> Dictionary:
	return DirectActions.barricade_door_at(map, c_pawn, tile)

static func direct_attack_toward(map: Node2D, c_pawn: ColonistPawn, click_px: Vector2, world_pos: WorldPosition) -> Dictionary:
	return DirectActions.direct_attack_toward(map, c_pawn, click_px, world_pos)

static func direct_interact_nearby(map: Node2D, c_pawn: ColonistPawn) -> Dictionary:
	return DirectActions.direct_interact_nearby(map, c_pawn)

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
	DirectActions.mount_pawn_to_vehicle(map, c_pawn, veh)

static func dismount_pawn(map: Node2D, c_pawn: ColonistPawn) -> void:
	DirectActions.dismount_pawn(map, c_pawn)

static func find_lootable_crate_at(sim: WorldSimulation, tile: Vector2i, floor_id: int) -> Dictionary:
	return DirectActions.find_lootable_crate_at(sim, tile, floor_id)

static func loot_crate_entity(map: Node2D, c_pawn: ColonistPawn, ent: Dictionary) -> Dictionary:
	return DirectActions.loot_crate_entity(map, c_pawn, ent)
