class_name ColonistSimStepper
extends RefCounted
## Executes per-frame colonist navigation, needs, self-defense / drafted combat,
## autonomous job stepping, and door opening during travel.

const Navigation = preload("res://src/colony/pawn/colony_navigation.gd")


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
	ColonyPsychology.step_social_interactions(map.colonists, dt)
	for c_pawn: ColonistPawn in map.colonists.duplicate():
		step_single_colonist(map, c_pawn, dt)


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
	if not c_pawn.pending_mount_vehicle.is_empty():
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
		var preferred_target: Dictionary = c_pawn.attack_target
		if not preferred_target.is_empty():
			if int(preferred_target.get("hp", 0)) <= 0 or not map.zombie_mgr.zombies.has(preferred_target):
				c_pawn.attack_target = {}
				if map.attack_target == preferred_target:
					map.attack_target = {}
				preferred_target = {}
			else:
				var tpos := preferred_target["pos"] as WorldPosition
				var max_d := 7.5
				if c_pawn.pos.distance_meters_to(tpos) > max_d:
					if c_pawn.nav_path_tiles.is_empty() or c_pawn.nav_path_tiles.back() != tpos.to_tile_coords():
						if not order_move_pawn(map, c_pawn, tpos.to_tile_coords()):
							c_pawn.attack_target = {}
							if map.attack_target == preferred_target:
								map.attack_target = {}
							preferred_target = {}
		var atk: Dictionary = map.zombie_mgr.colonist_attack_nearest(map.sim, c_pawn, preferred_target, 7.5)
		if bool(atk.get("hit", false)):
			map.combat_tracers.append({"from": atk["from"], "to": atk["to"], "ttl": 0.16, "melee": bool(atk.get("melee", false))})
			if bool(atk.get("defeated", false)):
				if not preferred_target.is_empty() and int(preferred_target.get("hp", 0)) <= 0:
					c_pawn.attack_target = {}
					if map.attack_target == preferred_target:
						map.attack_target = {}
				map.last_event_msg = "%s defeated a zombie!" % c_pawn.display_name
			map._refresh_window()
	elif not bool(need_res.get("override_work", false)):
		if not c_pawn.attack_target.is_empty():
			c_pawn.attack_target = {}
		if not ColonySchedule.is_tile_allowed(c_pawn, c_pawn.get_tile_coords(), c_pawn.pos.floor_id, map.zones, map.room_detector, map.colony_alert_active):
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
			var self_def: Dictionary = map.zombie_mgr.colonist_attack_nearest(map.sim, c_pawn, {}, 1.8)
			if bool(self_def.get("hit", false)):
				map.combat_tracers.append({"from": self_def["from"], "to": self_def["to"], "ttl": 0.16, "melee": true})
			else:
				var job_res: Dictionary = ColonyJobRunner.step_pawn_autonomous_job(
					c_pawn, map.sim, map.zones, map.blueprints, map.scheduler, map.room_detector, map.physics_root, map.chunk_bodies, dt,
					{
						"on_terrain_dirty": Callable(map, "_invalidate_terrain_cache"),
						"on_zones_dirty": Callable(map, "_refresh_window"),
						"on_survivor_rescued": Callable(map, "_on_survivor_rescued"),
						"is_tile_occupied": Callable(map, "_construction_site_occupied"),
						"bills": map.bills,
						"colonists": map.colonists,
						"colony_alert": map.colony_alert_active,
						"power_mgr": map.power_mgr,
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
		if map.sim.streamer.get_tile_at(map.sim.region_id, tile.x, tile.y, c_pawn.pos.floor_id) == ChunkData.TileType.DOOR_CLOSED:
			var opened_entity := false
			for entity: Dictionary in map.sim.streamer.find_entities_near(c_pawn.pos, 2.2):
				if entity.get("kind") == "door" and Vector2i(int(entity["tile_x"]), int(entity["tile_y"])) == tile:
					map.sim.streamer.set_entity_delta(String(entity["entity_id"]), {"open": true})
					map._update_door_physics_shape(String(entity["entity_id"]), true)
					map._invalidate_terrain_cache()
					opened_entity = true
					break
			if not opened_entity:
				map.sim.streamer.set_tile_override(map.sim.region_id, tile.x, tile.y, c_pawn.pos.floor_id, ChunkData.TileType.DOOR_OPEN)
				var door_ck := WorldPosition.new(map.sim.region_id, tile.x * 1000 + 500, tile.y * 1000 + 500, c_pawn.pos.floor_id).to_chunk_key()
				ChunkColliderBuilder.rebuild_chunk_collider_and_nav(map.sim, door_ck, map.physics_root, map.chunk_bodies)
				map._invalidate_terrain_cache()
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
	if c_pawn == null or c_pawn.downed or veh.is_empty():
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
