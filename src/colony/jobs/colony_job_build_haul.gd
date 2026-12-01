class_name ColonyJobBuildHaul
extends RefCounted
## Executes automated colony work FSM for ColonistPawn:
## - Steps CHOP_TREE, DECONSTRUCT, HAUL_ITEM, CONSTRUCT_BLUEPRINT, RESCUE_SURVIVOR, PLANT_CROP, HARVEST_CROP
## - Delegates area scanning and ticket creation to ColonyJobScanner.

const Navigation = preload("res://src/colony/pawn/colony_navigation.gd")
const JobScanner = preload("res://src/colony/jobs/colony_job_scanner.gd")
const Leadership = preload("res://src/colony/pawn/colony_leadership.gd")
const Exploration = preload("res://src/colony/director/colony_exploration.gd")


static func _step_haul_item(
	pawn: ColonistPawn,
	ticket: JobTicket,
	pawn_tile: Vector2i,
	sim: WorldSimulation,
	zones: ZoneManager,
	_dt: float,
	colonists_list: Array = []
) -> Dictionary:
	var item_id := String(ticket.payload.get("item_id", ""))
	if pawn.carrying_item_id == "":
		if not sim.streamer.ground_items.has(item_id):
			ticket.status = JobTicket.Status.CANCELLED
			pawn.current_job_id = ""
			pawn.state = ColonistPawn.State.IDLE
			return {"world_changed": false, "event_msg": ""}
		var item := sim.streamer.ground_items[item_id] as Dictionary
		var itile := Vector2i(int(item["tile_x"]), int(item["tile_y"]))
		if not ColonyJobRunner._ensure_pawn_path_to(pawn, sim, itile, true):
			if pawn.nav_path_tiles.is_empty():
				var pick_reason := Navigation.explain_unreachable(sim, pawn_tile, itile, pawn.pos.floor_id)
				ticket.player_forced = false
				ColonyJobRunner._defer_job(pawn, ticket)
				return {"world_changed": false, "event_msg": pick_reason}
			return {"world_changed": false, "event_msg": ""}

		var itype := String(item["item_type"])
		var dest := zones.find_nearest_stockpile_tile(pawn_tile, sim, itype, pawn.pos.floor_id)
		if dest.x == 2147483647:
			ticket.status = JobTicket.Status.CANCELLED
			pawn.current_job_id = ""
			pawn.state = ColonistPawn.State.IDLE
			return {"world_changed": false, "event_msg": "No free Stockpile tile available to store items."}

		var dest_free := zones.get_tile_capacity_free(dest, sim, pawn.pos.floor_id)
		var carry_cap := pawn.get_carry_capacity(Leadership.get_colony_carry_bonus(colonists_list))
		var max_carry := mini(carry_cap, dest_free)
		if max_carry <= 0:
			ColonyJobRunner._defer_job(pawn, ticket)
			return {"world_changed": false, "event_msg": "Target Stockpile tile is full (max capacity)."}

		var item_count := int(item["count"])
		var take_count := mini(item_count, max_carry)
		var haul_path: Array[Vector2i] = []
		if pawn_tile != dest:
			haul_path = Navigation.find_path_to_work_tile(sim, pawn_tile, dest, false, pawn.pos.floor_id)
			if haul_path.is_empty():
				var drop_reason := Navigation.explain_unreachable(sim, pawn_tile, dest, pawn.pos.floor_id)
				ticket.player_forced = false
				ColonyJobRunner._defer_job(pawn, ticket)
				return {"world_changed": false, "event_msg": drop_reason}

		pawn.carrying_item_id = itype
		pawn.carrying_count = take_count
		if item_count > take_count:
			item["count"] = item_count - take_count
		else:
			sim.streamer.ground_items.erase(item_id)

		zones.reserve_stockpile_space(dest, take_count, pawn.pos.floor_id)
		ticket.destination_tile = dest
		ticket.payload["reserved_dest"] = dest
		ticket.payload["reserved_count"] = take_count
		if not haul_path.is_empty():
			pawn.nav_path_tiles = haul_path
			pawn.state = ColonistPawn.State.MOVING
		else:
			ColonyJobRunner._ensure_pawn_path_to(pawn, sim, dest, false)
		return {"world_changed": true, "event_msg": ""}

	# Carrying item -> deliver to Stockpile destination
	var drop_tile := ticket.destination_tile
	var res_dest: Vector2i = ticket.payload.get("reserved_dest", drop_tile) as Vector2i
	var res_cnt: int = int(ticket.payload.get("reserved_count", pawn.carrying_count))
	if not ColonyJobRunner._ensure_pawn_path_to(pawn, sim, drop_tile, false):
		if pawn.nav_path_tiles.is_empty():
			zones.release_stockpile_reservation(res_dest, res_cnt, pawn.pos.floor_id)
			var fallback := zones.find_nearest_stockpile_tile(pawn_tile, sim, pawn.carrying_item_id, pawn.pos.floor_id)
			if fallback.x != 2147483647 and (pawn_tile == fallback or not Navigation.find_path_to_work_tile(sim, pawn_tile, fallback, false, pawn.pos.floor_id).is_empty()):
				var f_free := zones.get_tile_capacity_free(fallback, sim, pawn.pos.floor_id)
				if f_free >= pawn.carrying_count:
					zones.reserve_stockpile_space(fallback, pawn.carrying_count, pawn.pos.floor_id)
					ticket.destination_tile = fallback
					ticket.payload["reserved_dest"] = fallback
					ticket.payload["reserved_count"] = pawn.carrying_count
					ColonyJobRunner._ensure_pawn_path_to(pawn, sim, fallback, false)
					return {"world_changed": false, "event_msg": ""}
			var haul_reason := Navigation.explain_unreachable(sim, pawn_tile, drop_tile, pawn.pos.floor_id)
			pawn.status_hint = "Stockpile full" if haul_reason.to_lower().contains("full") else "No path"
			sim.spawn_ground_item(pawn.carrying_item_id, pawn.carrying_count, pawn_tile, pawn.pos.floor_id)
			pawn.carrying_item_id = ""
			pawn.carrying_count = 0
			ticket.player_forced = false
			ticket.status = JobTicket.Status.CANCELLED
			pawn.current_job_id = ""
			pawn.state = ColonistPawn.State.IDLE
			return {"world_changed": true, "event_msg": haul_reason}
		return {"world_changed": false, "event_msg": ""}

	zones.release_stockpile_reservation(res_dest, res_cnt, pawn.pos.floor_id)
	sim.spawn_ground_item(pawn.carrying_item_id, pawn.carrying_count, drop_tile, pawn.pos.floor_id)
	var msg := "%s hauled %d %s to stockpile" % [pawn.display_name, pawn.carrying_count, pawn.carrying_item_id]
	pawn.carrying_item_id = ""
	pawn.carrying_count = 0
	ticket.status = JobTicket.Status.COMPLETED
	pawn.current_job_id = ""
	pawn.state = ColonistPawn.State.IDLE
	return {"world_changed": true, "event_msg": msg}


static func _step_construct_blueprint(
	pawn: ColonistPawn,
	ticket: JobTicket,
	pawn_tile: Vector2i,
	sim: WorldSimulation,
	zones: ZoneManager,
	blueprints: BlueprintManager,
	room_detector: EnclosedRoomDetector,
	physics_root: Node2D,
	chunk_bodies: Dictionary,
	callbacks: Dictionary,
	dt: float
) -> Dictionary:
	var bp_tile := ticket.target_tile
	var floor_id := pawn.pos.floor_id
	var bp := blueprints.get_blueprint_at(sim.region_id, bp_tile, floor_id)
	if bp.is_empty():
		ticket.status = JobTicket.Status.COMPLETED
		pawn.current_job_id = ""
		pawn.state = ColonistPawn.State.IDLE
		return {"world_changed": false, "event_msg": ""}
	bp["waiting_reason"] = ""

	# Phase 1: Deliver any missing materials
	var missing := BlueprintManager.get_missing_materials(bp)
	if not missing.is_empty():
		var needed_type := String(missing.keys()[0])
		var needed_amt := int(missing[needed_type])

		if pawn.carrying_item_id == needed_type and pawn.carrying_count > 0:
			if not ColonyJobRunner._ensure_pawn_path_to(pawn, sim, bp_tile, true):
				if pawn.nav_path_tiles.is_empty():
					bp["waiting_reason"] = "No path to construction site"
					ColonyJobRunner._defer_job(pawn, ticket)
				return {"world_changed": false, "event_msg": ""}
			var used := BlueprintManager.deliver_material(bp, needed_type, pawn.carrying_count)
			pawn.status_hint = ""
			pawn.carrying_count -= used
			if pawn.carrying_count <= 0:
				pawn.carrying_item_id = ""
				pawn.carrying_count = 0
			else:
				sim.spawn_ground_item(pawn.carrying_item_id, pawn.carrying_count, pawn_tile, floor_id)
				pawn.carrying_item_id = ""
				pawn.carrying_count = 0
			return {"world_changed": true, "event_msg": ""}

		if pawn.carrying_item_id != "" and pawn.carrying_count > 0:
			sim.spawn_ground_item(pawn.carrying_item_id, pawn.carrying_count, pawn_tile, floor_id)
			pawn.carrying_item_id = ""
			pawn.carrying_count = 0

		var cached_id := String(ticket.payload.get("material_item_id", ""))
		var mat_item := sim.streamer.ground_items.get(cached_id, {}) as Dictionary
		if String(mat_item.get("item_type", "")) != needed_type or int(mat_item.get("count", 0)) <= 0:
			mat_item = JobScanner.find_best_material_item(sim, zones, pawn_tile, needed_type, floor_id)
			if not mat_item.is_empty():
				ticket.payload["material_item_id"] = mat_item["item_id"]
		if mat_item.is_empty():
			bp["waiting_reason"] = "No reachable %s" % needed_type
			pawn.status_hint = "Need %s" % needed_type
			ColonyJobRunner._defer_job(pawn, ticket)
			return {"world_changed": false, "event_msg": "Missing %s for %s" % [needed_type, String(bp["label"])]}

		var m_tile := Vector2i(int(mat_item["tile_x"]), int(mat_item["tile_y"]))
		if not ColonyJobRunner._ensure_pawn_path_to(pawn, sim, m_tile, true):
			if pawn.nav_path_tiles.is_empty():
				ColonyJobRunner._defer_job(pawn, ticket)
			return {"world_changed": false, "event_msg": ""}

		var carry_cap := pawn.get_carry_capacity(Leadership.get_colony_carry_bonus(callbacks.get("colonists", []) as Array))
		var take_limit := mini(needed_amt, carry_cap)
		var taken := sim.consume_ground_item(String(mat_item["item_id"]), take_limit)
		ticket.payload.erase("material_item_id")
		if taken > 0:
			pawn.carrying_item_id = needed_type
			pawn.carrying_count = taken
			ColonyJobRunner._ensure_pawn_path_to(pawn, sim, bp_tile, true)
		return {"world_changed": true, "event_msg": ""}

	# Phase 2: All materials delivered -> stand adjacent (or on non-blocking) and build!
	var must_stand_adjacent := bool(bp.get("blocks_movement", false))
	if not ColonyJobRunner._ensure_pawn_path_to(pawn, sim, bp_tile, true, must_stand_adjacent):
		if pawn.nav_path_tiles.is_empty():
			bp["waiting_reason"] = "No safe place to stand and build"
			ColonyJobRunner._defer_job(pawn, ticket)
		return {"world_changed": false, "event_msg": ""}

	if must_stand_adjacent and callbacks.has("is_tile_occupied") and bool((callbacks["is_tile_occupied"] as Callable).call(bp_tile, floor_id)):
		bp["waiting_reason"] = "Waiting for colonist to leave the construction tile"
		ColonyJobRunner._defer_job(pawn, ticket)
		return {"world_changed": false, "event_msg": ""}
	pawn.state = ColonistPawn.State.WORKING
	ticket.status = JobTicket.Status.IN_PROGRESS
	var skill_mult := 1.0 + float(int(pawn.skills.get("construction", 5))) * 0.08
	var work_step := dt * skill_mult * pawn.get_utility_work_mult()
	bp["work_left_sec"] = maxf(0.0, float(bp["work_left_sec"]) - work_step)
	ticket.work_left_sec = float(bp["work_left_sec"])
	if float(bp["work_left_sec"]) <= 0.0:
		var label := String(bp["label"])
		blueprints.complete_blueprint(bp, sim)
		var ck := WorldPosition.from_meters(sim.region_id, float(bp_tile.x) + 0.5, float(bp_tile.y) + 0.5, floor_id).to_chunk_key()
		ChunkColliderBuilder.rebuild_chunk_collider_and_nav(sim, ck, physics_root, chunk_bodies)
		if room_detector != null:
			room_detector.recompute_rooms_around(sim, bp_tile, floor_id)
		ticket.status = JobTicket.Status.COMPLETED
		pawn.current_job_id = ""
		pawn.state = ColonistPawn.State.IDLE
		if callbacks.has("on_terrain_dirty"):
			(callbacks["on_terrain_dirty"] as Callable).call()
		return {"world_changed": true, "event_msg": "%s built %s at %s" % [pawn.display_name, label, bp_tile]}
	return {"world_changed": false, "event_msg": ""}


static func _step_plant_crop(
	pawn: ColonistPawn,
	ticket: JobTicket,
	_pawn_tile: Vector2i,
	sim: WorldSimulation,
	zones: ZoneManager,
	dt: float
) -> Dictionary:
	var target_tile := ticket.target_tile
	var floor_id := pawn.pos.floor_id
	if zones.get_zone_at(target_tile, floor_id) != ZoneManager.ZoneType.GROWING:
		ticket.status = JobTicket.Status.CANCELLED
		pawn.current_job_id = ""
		pawn.state = ColonistPawn.State.IDLE
		return {"world_changed": false, "event_msg": ""}
	if not ColonyJobRunner._ensure_pawn_path_to(pawn, sim, target_tile, true):
		if pawn.nav_path_tiles.is_empty():
			var reason := Navigation.explain_unreachable(sim, _pawn_tile, target_tile, pawn.pos.floor_id)
			ticket.player_forced = false
			ColonyJobRunner._defer_job(pawn, ticket)
			return {"world_changed": false, "event_msg": reason}
		return {"world_changed": false, "event_msg": ""}
	pawn.state = ColonistPawn.State.WORKING
	ticket.status = JobTicket.Status.IN_PROGRESS
	var farm_mult := 1.0 + float(int(pawn.skills.get("farming", 4))) * 0.08
	ticket.work_left_sec -= dt * farm_mult
	if ticket.work_left_sec <= 0.0:
		var key := ZoneManager.make_tile_key(zones.region_id, target_tile, floor_id)
		zones.tile_crops[key] = {"tile": target_tile, "floor_id": floor_id, "planted": true, "growth": 0.05}
		ticket.status = JobTicket.Status.COMPLETED
		pawn.current_job_id = ""
		pawn.state = ColonistPawn.State.IDLE
		return {"world_changed": false, "event_msg": "%s planted crops at %s" % [pawn.display_name, target_tile]}
	return {"world_changed": false, "event_msg": ""}


static func _step_harvest_crop(
	pawn: ColonistPawn,
	ticket: JobTicket,
	_pawn_tile: Vector2i,
	sim: WorldSimulation,
	zones: ZoneManager,
	dt: float
) -> Dictionary:
	var target_tile := ticket.target_tile
	var floor_id := pawn.pos.floor_id
	var key := ZoneManager.make_tile_key(zones.region_id, target_tile, floor_id)
	var crop := zones.tile_crops.get(key, {}) as Dictionary
	if crop.is_empty() or not bool(crop.get("planted", false)) or float(crop.get("growth", 0.0)) < 1.0:
		ticket.status = JobTicket.Status.CANCELLED
		pawn.current_job_id = ""
		pawn.state = ColonistPawn.State.IDLE
		return {"world_changed": false, "event_msg": ""}
	if not ColonyJobRunner._ensure_pawn_path_to(pawn, sim, target_tile, true):
		if pawn.nav_path_tiles.is_empty():
			var reason := Navigation.explain_unreachable(sim, _pawn_tile, target_tile, pawn.pos.floor_id)
			ticket.player_forced = false
			ColonyJobRunner._defer_job(pawn, ticket)
			return {"world_changed": false, "event_msg": reason}
		return {"world_changed": false, "event_msg": ""}
	pawn.state = ColonistPawn.State.WORKING
	ticket.status = JobTicket.Status.IN_PROGRESS
	var farm_mult := 1.0 + float(int(pawn.skills.get("farming", 4))) * 0.08
	ticket.work_left_sec -= dt * farm_mult
	if ticket.work_left_sec <= 0.0:
		zones.tile_crops.erase(key)
		sim.spawn_ground_item("food", 4, target_tile, floor_id)
		ticket.status = JobTicket.Status.COMPLETED
		pawn.current_job_id = ""
		pawn.state = ColonistPawn.State.IDLE
		return {"world_changed": true, "event_msg": "%s harvested +4 Food at %s" % [pawn.display_name, target_tile]}
	return {"world_changed": false, "event_msg": ""}

