class_name ColonyJobRunner
extends RefCounted
## Executes automated colony work FSM for ColonistPawn:
## - Steps CHOP_TREE, DECONSTRUCT, HAUL_ITEM, CONSTRUCT_BLUEPRINT, RESCUE_SURVIVOR, PLANT_CROP, HARVEST_CROP
## - Delegates area scanning and ticket creation to ColonyJobScanner.

const Navigation = preload("res://src/colony/pawn/colony_navigation.gd")
const JobScanner = preload("res://src/colony/jobs/colony_job_scanner.gd")
const Leadership = preload("res://src/colony/pawn/colony_leadership.gd")
const Exploration = preload("res://src/colony/director/colony_exploration.gd")


static func has_tree_at(sim: WorldSimulation, tile: Vector2i, floor_id: int = 0) -> bool:
	return JobScanner.has_tree_at(sim, tile, floor_id)


static func designate_chop_rect(
	sim: WorldSimulation,
	scheduler: ColonyJobScheduler,
	min_tile: Vector2i,
	max_tile: Vector2i,
	floor_id: int = 0
) -> int:
	return JobScanner.designate_chop_rect(sim, scheduler, min_tile, max_tile, floor_id)


static func designate_deconstruct_rect(
	sim: WorldSimulation,
	blueprints: BlueprintManager,
	scheduler: ColonyJobScheduler,
	min_tile: Vector2i,
	max_tile: Vector2i,
	floor_id: int = 0
) -> int:
	return JobScanner.designate_deconstruct_rect(sim, blueprints, scheduler, min_tile, max_tile, floor_id)


static func queue_missing_haul_jobs(
	sim: WorldSimulation,
	zones: ZoneManager,
	scheduler: ColonyJobScheduler
) -> int:
	return JobScanner.queue_missing_haul_jobs(sim, zones, scheduler)


static func designate_rescue_survivor(
	sim: WorldSimulation,
	scheduler: ColonyJobScheduler,
	ent: Dictionary,
	floor_id: int = 0
) -> JobTicket:
	return JobScanner.designate_rescue_survivor(sim, scheduler, ent, floor_id)


static func queue_growing_jobs(
	sim: WorldSimulation,
	zones: ZoneManager,
	scheduler: ColonyJobScheduler
) -> int:
	return JobScanner.queue_growing_jobs(sim, zones, scheduler)


static func queue_forestry_jobs(
	sim: WorldSimulation,
	zones: ZoneManager,
	scheduler: ColonyJobScheduler,
	floor_id: int = 0
) -> int:
	return JobScanner.queue_forestry_jobs(sim, zones, scheduler, floor_id)


static func step_pawn_autonomous_job(
	pawn: ColonistPawn,
	sim: WorldSimulation,
	zones: ZoneManager,
	blueprints: BlueprintManager,
	scheduler: ColonyJobScheduler,
	room_detector: EnclosedRoomDetector,
	physics_root: Node2D,
	chunk_bodies: Dictionary,
	dt: float,
	callbacks: Dictionary = {},
	bills: ProductionBillManager = null
) -> Dictionary:
	var result := {"world_changed": false, "event_msg": ""}
	if pawn == null or pawn.is_drafted or pawn.downed or pawn.has_meta("in_caravan"):
		return result
	if pawn.player_controlled and pawn.current_job_id == "":
		return result
	if pawn.is_on_strike or pawn.is_prisoner:
		if pawn.current_job_id != "" and scheduler != null:
			var st_t := scheduler.get_ticket(pawn.current_job_id)
			if st_t != null:
				st_t.release_reservation()
			pawn.current_job_id = ""
		pawn.clear_navigation()
		if pawn.state == ColonistPawn.State.WORKING:
			pawn.state = ColonistPawn.State.IDLE
		return result
	var bill_mgr: ProductionBillManager = bills
	if bill_mgr == null and callbacks.has("bills"):
		bill_mgr = callbacks.get("bills") as ProductionBillManager
	var colonists_list: Array = callbacks.get("colonists", []) as Array
	var colony_alert: bool = bool(callbacks.get("colony_alert", false))
	var power_mgr: PowerResearchManager = callbacks.get("power_mgr") as PowerResearchManager
	for id in pawn.job_retry_delays.keys():
		pawn.job_retry_delays[id] = float(pawn.job_retry_delays[id]) - dt
		if float(pawn.job_retry_delays[id]) <= 0.0:
			pawn.job_retry_delays.erase(id)

	if not colonists_list.is_empty() and not pawn.player_controlled:
		_try_take_leader_rescue(pawn, sim, scheduler, colonists_list)

	if scheduler != null and (colonists_list.is_empty() or colonists_list[0] == pawn):
		scheduler.auto_scan_accum += dt

	if pawn.current_job_id == "":
		if not pawn.nav_path_tiles.is_empty():
			return result
		if scheduler.should_auto_scan(0.4):
			JobScanner.queue_missing_haul_jobs(sim, zones, scheduler)
			JobScanner.queue_growing_jobs(sim, zones, scheduler)
			JobScanner.queue_forestry_jobs(sim, zones, scheduler)
			if bill_mgr != null:
				JobScanner.queue_production_bill_jobs(sim, zones, bill_mgr, scheduler)
			if not colonists_list.is_empty():
				JobScanner.queue_medical_jobs(sim, colonists_list, scheduler)
			if power_mgr != null:
				JobScanner.queue_power_and_research_jobs(sim, power_mgr, scheduler, colonists_list)
		var filter := func(t: JobTicket) -> bool:
			if pawn.job_retry_delays.has(t.ticket_id) or t.target_pos.floor_id != pawn.pos.floor_id or t.target_pos.region_id != pawn.pos.region_id:
				return false
			if not ColonySchedule.is_tile_allowed(pawn, t.target_tile, pawn.pos.floor_id, zones, room_detector, colony_alert):
				return false
			if t.job_type == JobTicket.JobType.CARRY_TO_BED or t.job_type == JobTicket.JobType.TEND_PATIENT:
				return String(t.payload.get("patient_id", "")) != pawn.pawn_id
			if t.job_type == JobTicket.JobType.CRAFT_BILL:
				if bill_mgr == null:
					return false
				var b_check: Dictionary = bill_mgr.get_bill(String(t.payload.get("bill_id", "")))
				if b_check.is_empty() or not bill_mgr.is_bill_active(b_check, sim, zones):
					return false
				var b_miss: Dictionary = ProductionBillManager.get_missing_ingredients(b_check)
				for mat_type: String in b_miss.keys():
					if pawn.carrying_item_id == mat_type and pawn.carrying_count > 0:
						continue
					if JobScanner.find_best_material_item(sim, zones, pawn.get_tile_coords(), mat_type, pawn.pos.floor_id, false).is_empty():
						return false
				return true
			if t.job_type != JobTicket.JobType.CONSTRUCT_BLUEPRINT:
				return true
			var bp_check := blueprints.get_blueprint_at(sim.region_id, t.target_tile, pawn.pos.floor_id)
			if bp_check.is_empty():
				return false
			var miss := BlueprintManager.get_missing_materials(bp_check)
			for mat_type in miss.keys():
				if pawn.carrying_item_id == String(mat_type) and pawn.carrying_count > 0:
					continue
				if JobScanner.find_best_material_item(sim, zones, pawn.get_tile_coords(), String(mat_type), pawn.pos.floor_id, false).is_empty():
					bp_check["waiting_reason"] = "Missing %s · designate trees or bring supplies" % String(mat_type)
					return false
			return true
		var next_ticket := scheduler.request_best_job_for_pawn(pawn, filter)
		if next_ticket == null:
			return result

	var ticket := scheduler.get_ticket(pawn.current_job_id)
	if ticket == null or ticket.status == JobTicket.Status.COMPLETED or ticket.status == JobTicket.Status.CANCELLED or ticket.assigned_pawn_id != pawn.pawn_id:
		pawn.current_job_id = ""
		pawn.clear_navigation()
		if pawn.state == ColonistPawn.State.WORKING:
			pawn.state = ColonistPawn.State.IDLE
		return result

	var pawn_tile := pawn.get_tile_coords()
	match ticket.job_type:
		JobTicket.JobType.CHOP_TREE:
			return _step_chop_tree(pawn, ticket, pawn_tile, sim, callbacks, dt)
		JobTicket.JobType.DECONSTRUCT:
			return _step_deconstruct(pawn, ticket, pawn_tile, sim, room_detector, physics_root, chunk_bodies, callbacks, dt)
		JobTicket.JobType.HAUL_ITEM:
			return _step_haul_item(pawn, ticket, pawn_tile, sim, zones, dt, colonists_list)
		JobTicket.JobType.CONSTRUCT_BLUEPRINT:
			return _step_construct_blueprint(pawn, ticket, pawn_tile, sim, zones, blueprints, room_detector, physics_root, chunk_bodies, callbacks, dt)
		JobTicket.JobType.RESCUE_SURVIVOR:
			return _step_rescue_survivor(pawn, ticket, pawn_tile, sim, callbacks, dt)
		JobTicket.JobType.PLANT_CROP:
			return _step_plant_crop(pawn, ticket, pawn_tile, sim, zones, dt)
		JobTicket.JobType.HARVEST_CROP:
			return _step_harvest_crop(pawn, ticket, pawn_tile, sim, zones, dt)
		JobTicket.JobType.CRAFT_BILL:
			return _step_craft_bill(pawn, ticket, pawn_tile, sim, zones, bill_mgr, dt)
		JobTicket.JobType.CARRY_TO_BED:
			return _step_carry_to_bed(pawn, ticket, pawn_tile, sim, colonists_list)
		JobTicket.JobType.TEND_PATIENT:
			return _step_tend_patient(pawn, ticket, pawn_tile, sim, zones, colonists_list, dt)
		JobTicket.JobType.REFUEL_GENERATOR:
			return _step_refuel_generator(pawn, ticket, pawn_tile, sim, zones, dt)
		JobTicket.JobType.RESEARCH:
			return _step_research(pawn, ticket, sim, power_mgr, dt, colonists_list)
		JobTicket.JobType.SALVAGE_VEHICLE:
			return _step_salvage_vehicle(pawn, ticket, pawn_tile, sim, callbacks, dt)
		JobTicket.JobType.SCAVENGE_BUILDING:
			return _step_scavenge_building(pawn, ticket, pawn_tile, sim, callbacks, dt)
		_:
			return result


static func _try_take_leader_rescue(
	pawn: ColonistPawn,
	sim: WorldSimulation,
	scheduler: ColonyJobScheduler,
	colonists_list: Array
) -> void:
	if pawn == null or sim == null or scheduler == null or colonists_list.is_empty():
		return
	var leader := Leadership.find_leader(colonists_list)
	if leader == null or leader == pawn or not leader.downed:
		return
	if leader.pos == null or pawn.pos == null or leader.pos.floor_id != pawn.pos.floor_id:
		return
	if pawn.pos.distance_meters_to(leader.pos) > Leadership.LEADER_RESCUE_RADIUS_M:
		return
	if pawn.carrying_pawn_id != "":
		return
	if pawn.current_job_id != "":
		var cur_t := scheduler.get_ticket(pawn.current_job_id)
		if cur_t != null and bool(cur_t.payload.get("leader", false)):
			return
	JobScanner.queue_medical_jobs(sim, colonists_list, scheduler)
	var best_carry: JobTicket = null
	var best_tend: JobTicket = null
	for t: JobTicket in scheduler.tickets:
		if not t.is_available() or not bool(t.payload.get("leader", false)):
			continue
		if t.target_pos == null or t.target_pos.floor_id != pawn.pos.floor_id:
			continue
		if pawn.job_retry_delays.has(t.ticket_id):
			continue
		if t.job_type == JobTicket.JobType.CARRY_TO_BED and best_carry == null:
			best_carry = t
		elif t.job_type == JobTicket.JobType.TEND_PATIENT and best_tend == null:
			best_tend = t
	var best: JobTicket = best_carry if best_carry != null else best_tend
	if best == null:
		return
	if pawn.current_job_id != "":
		var old_t := scheduler.get_ticket(pawn.current_job_id)
		if old_t != null:
			old_t.release_reservation()
		pawn.current_job_id = ""
	pawn.clear_navigation()
	pawn.active_need_goal = ""
	if pawn.state == ColonistPawn.State.WORKING:
		pawn.state = ColonistPawn.State.IDLE
	best.reserve_for(pawn.pawn_id)
	pawn.current_job_id = best.ticket_id


static func _defer_job(pawn: ColonistPawn, ticket: JobTicket) -> void:
	ticket.release_reservation()
	ticket.payload.erase("material_item_id")
	var ptile := pawn.get_tile_coords()
	var is_far := absi(ticket.target_tile.x - ptile.x) > 128 or absi(ticket.target_tile.y - ptile.y) > 128
	pawn.job_retry_delays[ticket.ticket_id] = 12.0 if is_far else 3.0
	pawn.current_job_id = ""
	pawn.clear_navigation()
	pawn.state = ColonistPawn.State.IDLE


static func _ensure_pawn_path_to(pawn: ColonistPawn, sim: WorldSimulation, target_tile: Vector2i, require_adjacent: bool, strict_adjacent: bool = false) -> bool:
	var pawn_tile := pawn.get_tile_coords()
	# Finish the chosen approach instead of replacing it with the center of each
	# adjacent tile crossed on the way. Re-centering early causes visible reversals.
	if not pawn.nav_path_tiles.is_empty():
		var goal_tile: Vector2i = pawn.nav_path_tiles.back()
		var suitable := Navigation.is_adjacent_or_on(goal_tile, target_tile) if require_adjacent else goal_tile == target_tile
		if suitable and not (strict_adjacent and goal_tile == target_tile):
			return false
	var in_range := Navigation.is_adjacent_or_on(pawn_tile, target_tile) if require_adjacent else pawn_tile == target_tile
	if strict_adjacent and pawn_tile == target_tile:
		in_range = false
	if in_range:
		# Finish centering before work so a new wall cannot overlap the worker's body.
		if pawn.pos.east_mm == pawn_tile.x * 1000 + 500 and pawn.pos.north_mm == pawn_tile.y * 1000 + 500:
			pawn.clear_navigation()
			return true
		pawn.nav_path_tiles.assign([pawn_tile])
		pawn.state = ColonistPawn.State.MOVING
		return false

	var path := Navigation.find_path_to_work_tile(sim, pawn_tile, target_tile, require_adjacent, pawn.pos.floor_id)
	if path.is_empty():
		return false
	pawn.nav_path_tiles = path
	pawn.state = ColonistPawn.State.MOVING
	return false


static func _step_chop_tree(
	pawn: ColonistPawn,
	ticket: JobTicket,
	_pawn_tile: Vector2i,
	sim: WorldSimulation,
	callbacks: Dictionary,
	dt: float
) -> Dictionary:
	var target_tile := ticket.target_tile
	if not JobScanner.has_tree_at(sim, target_tile, pawn.pos.floor_id):
		ticket.status = JobTicket.Status.COMPLETED
		pawn.current_job_id = ""
		pawn.state = ColonistPawn.State.IDLE
		return {"world_changed": false, "event_msg": ""}

	if not _ensure_pawn_path_to(pawn, sim, target_tile, true):
		if pawn.nav_path_tiles.is_empty():
			var reason := Navigation.explain_unreachable(sim, _pawn_tile, target_tile, pawn.pos.floor_id)
			ticket.player_forced = false
			_defer_job(pawn, ticket)
			return {"world_changed": false, "event_msg": reason}
		return {"world_changed": false, "event_msg": ""}

	pawn.state = ColonistPawn.State.WORKING
	ticket.status = JobTicket.Status.IN_PROGRESS
	ticket.work_left_sec -= dt * pawn.get_utility_work_mult()
	if ticket.work_left_sec <= 0.0:
		sim.streamer.mark_tree_cleared(sim.region_id, target_tile.x, target_tile.y, pawn.pos.floor_id)
		sim.spawn_ground_item("wood", 10, target_tile, pawn.pos.floor_id)
		ticket.status = JobTicket.Status.COMPLETED
		pawn.current_job_id = ""
		pawn.state = ColonistPawn.State.IDLE
		if callbacks.has("on_terrain_dirty"):
			(callbacks["on_terrain_dirty"] as Callable).call()
		return {"world_changed": true, "event_msg": "%s chopped tree at %s (+10 Wood)" % [pawn.display_name, target_tile]}
	return {"world_changed": false, "event_msg": ""}


static func _step_deconstruct(
	pawn: ColonistPawn,
	ticket: JobTicket,
	_pawn_tile: Vector2i,
	sim: WorldSimulation,
	room_detector: EnclosedRoomDetector,
	physics_root: Node2D,
	chunk_bodies: Dictionary,
	callbacks: Dictionary,
	dt: float
) -> Dictionary:
	var target_tile := ticket.target_tile
	var floor_id := pawn.pos.floor_id
	if not _ensure_pawn_path_to(pawn, sim, target_tile, true):
		if pawn.nav_path_tiles.is_empty():
			var reason := Navigation.explain_unreachable(sim, _pawn_tile, target_tile, pawn.pos.floor_id)
			ticket.player_forced = false
			_defer_job(pawn, ticket)
			return {"world_changed": false, "event_msg": reason}
		return {"world_changed": false, "event_msg": ""}

	pawn.state = ColonistPawn.State.WORKING
	ticket.status = JobTicket.Status.IN_PROGRESS
	ticket.work_left_sec -= dt * pawn.get_utility_work_mult()
	if ticket.work_left_sec <= 0.0:
		var removed := sim.streamer.remove_placed_structure(sim.region_id, target_tile.x, target_tile.y, floor_id)
		sim.streamer.remove_built_door(sim.region_id, target_tile.x, target_tile.y, floor_id)
		var cid := sim.streamer.set_tile_override(sim.region_id, target_tile.x, target_tile.y, floor_id, ChunkData.TileType.GRASS)
		var ck := WorldPosition.from_meters(sim.region_id, float(target_tile.x) + 0.5, float(target_tile.y) + 0.5, floor_id).to_chunk_key()
		ChunkColliderBuilder.rebuild_chunk_collider_and_nav(sim, ck, physics_root, chunk_bodies)
		if room_detector != null:
			room_detector.recompute_rooms_around(sim, target_tile, floor_id)
		if not removed.is_empty() and removed.has("cost"):
			var cost := removed["cost"] as Dictionary
			for mat in cost.keys():
				var refund := maxi(1, floori(float(int(cost[mat])) / 2.0))
				sim.spawn_ground_item(String(mat), refund, target_tile, floor_id)
		else:
			sim.spawn_ground_item("scrap", 4, target_tile, floor_id)
		ticket.status = JobTicket.Status.COMPLETED
		pawn.current_job_id = ""
		pawn.state = ColonistPawn.State.IDLE
		if callbacks.has("on_terrain_dirty"):
			(callbacks["on_terrain_dirty"] as Callable).call()
		return {"world_changed": true, "event_msg": "%s deconstructed at %s (%s)" % [pawn.display_name, target_tile, cid]}
	return {"world_changed": false, "event_msg": ""}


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
		if not _ensure_pawn_path_to(pawn, sim, itile, true):
			if pawn.nav_path_tiles.is_empty():
				var pick_reason := Navigation.explain_unreachable(sim, pawn_tile, itile, pawn.pos.floor_id)
				ticket.player_forced = false
				_defer_job(pawn, ticket)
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
			_defer_job(pawn, ticket)
			return {"world_changed": false, "event_msg": "Target Stockpile tile is full (max capacity)."}

		var item_count := int(item["count"])
		var take_count := mini(item_count, max_carry)
		var haul_path: Array[Vector2i] = []
		if pawn_tile != dest:
			haul_path = Navigation.find_path_to_work_tile(sim, pawn_tile, dest, false, pawn.pos.floor_id)
			if haul_path.is_empty():
				var drop_reason := Navigation.explain_unreachable(sim, pawn_tile, dest, pawn.pos.floor_id)
				ticket.player_forced = false
				_defer_job(pawn, ticket)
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
			_ensure_pawn_path_to(pawn, sim, dest, false)
		return {"world_changed": true, "event_msg": ""}

	# Carrying item -> deliver to Stockpile destination
	var drop_tile := ticket.destination_tile
	var res_dest: Vector2i = ticket.payload.get("reserved_dest", drop_tile) as Vector2i
	var res_cnt: int = int(ticket.payload.get("reserved_count", pawn.carrying_count))
	if not _ensure_pawn_path_to(pawn, sim, drop_tile, false):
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
					_ensure_pawn_path_to(pawn, sim, fallback, false)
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
			if not _ensure_pawn_path_to(pawn, sim, bp_tile, true):
				if pawn.nav_path_tiles.is_empty():
					bp["waiting_reason"] = "No path to construction site"
					_defer_job(pawn, ticket)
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
			_defer_job(pawn, ticket)
			return {"world_changed": false, "event_msg": "Missing %s for %s" % [needed_type, String(bp["label"])]}

		var m_tile := Vector2i(int(mat_item["tile_x"]), int(mat_item["tile_y"]))
		if not _ensure_pawn_path_to(pawn, sim, m_tile, true):
			if pawn.nav_path_tiles.is_empty():
				_defer_job(pawn, ticket)
			return {"world_changed": false, "event_msg": ""}

		var carry_cap := pawn.get_carry_capacity(Leadership.get_colony_carry_bonus(callbacks.get("colonists", []) as Array))
		var take_limit := mini(needed_amt, carry_cap)
		var taken := sim.consume_ground_item(String(mat_item["item_id"]), take_limit)
		ticket.payload.erase("material_item_id")
		if taken > 0:
			pawn.carrying_item_id = needed_type
			pawn.carrying_count = taken
			_ensure_pawn_path_to(pawn, sim, bp_tile, true)
		return {"world_changed": true, "event_msg": ""}

	# Phase 2: All materials delivered -> stand adjacent (or on non-blocking) and build!
	var must_stand_adjacent := bool(bp.get("blocks_movement", false))
	if not _ensure_pawn_path_to(pawn, sim, bp_tile, true, must_stand_adjacent):
		if pawn.nav_path_tiles.is_empty():
			bp["waiting_reason"] = "No safe place to stand and build"
			_defer_job(pawn, ticket)
		return {"world_changed": false, "event_msg": ""}

	if must_stand_adjacent and callbacks.has("is_tile_occupied") and bool((callbacks["is_tile_occupied"] as Callable).call(bp_tile, floor_id)):
		bp["waiting_reason"] = "Waiting for colonist to leave the construction tile"
		_defer_job(pawn, ticket)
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


static func _step_rescue_survivor(
	pawn: ColonistPawn,
	ticket: JobTicket,
	_pawn_tile: Vector2i,
	sim: WorldSimulation,
	callbacks: Dictionary,
	dt: float
) -> Dictionary:
	var eid := String(ticket.payload.get("entity_id", ""))
	var target_tile := ticket.target_tile
	if eid == "" or bool(sim.streamer.get_entity_delta(eid).get("rescued", false)):
		ticket.status = JobTicket.Status.COMPLETED
		pawn.current_job_id = ""
		pawn.state = ColonistPawn.State.IDLE
		return {"world_changed": false, "event_msg": ""}

	if callbacks.has("zombie_mgr") and callbacks["zombie_mgr"] != null:
		var zm := callbacks["zombie_mgr"] as WorldZombieManager
		if zm != null:
			var surv_pos := WorldPosition.from_meters(sim.region_id, float(target_tile.x) + 0.5, float(target_tile.y) + 0.5, pawn.pos.floor_id)
			var has_sos_guards := false
			var any_near_z := false
			for z: Dictionary in zm.zombies:
				var zpos := z.get("pos") as WorldPosition
				if zpos == null or zpos.floor_id != pawn.pos.floor_id:
					continue
				if zpos.distance_meters_to(surv_pos) <= 4.5:
					any_near_z = true
					if String(z.get("id", "")).begins_with("sos_guard_"):
						has_sos_guards = true
			if any_near_z and (has_sos_guards or bool((ticket.payload.get("survivor", {}) as Dictionary).get("guarded", false))):
				_defer_job(pawn, ticket)
				return {"world_changed": false, "event_msg": "Clear zombies around SOS survivor first!"}

	if not _ensure_pawn_path_to(pawn, sim, target_tile, true):
		if pawn.nav_path_tiles.is_empty():
			var reason := Navigation.explain_unreachable(sim, _pawn_tile, target_tile, pawn.pos.floor_id)
			ticket.player_forced = false
			_defer_job(pawn, ticket)
			return {"world_changed": false, "event_msg": reason}
		return {"world_changed": false, "event_msg": ""}

	pawn.state = ColonistPawn.State.WORKING
	ticket.status = JobTicket.Status.IN_PROGRESS
	var med_mult := 1.0 + float(int(pawn.skills.get("medical", 3))) * 0.1
	ticket.work_left_sec -= dt * med_mult
	if ticket.work_left_sec <= 0.0:
		sim.streamer.set_entity_delta(eid, {"rescued": true})
		var surv := (ticket.payload.get("survivor", {}) as Dictionary).duplicate(true)
		if callbacks.has("on_survivor_rescued"):
			(callbacks["on_survivor_rescued"] as Callable).call(surv, target_tile)
		ticket.status = JobTicket.Status.COMPLETED
		pawn.current_job_id = ""
		pawn.state = ColonistPawn.State.IDLE
		var sname := String(surv.get("display_name", "Survivor"))
		return {"world_changed": true, "event_msg": "%s rescued %s into the colony!" % [pawn.display_name, sname]}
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
	if not _ensure_pawn_path_to(pawn, sim, target_tile, true):
		if pawn.nav_path_tiles.is_empty():
			var reason := Navigation.explain_unreachable(sim, _pawn_tile, target_tile, pawn.pos.floor_id)
			ticket.player_forced = false
			_defer_job(pawn, ticket)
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
	if not _ensure_pawn_path_to(pawn, sim, target_tile, true):
		if pawn.nav_path_tiles.is_empty():
			var reason := Navigation.explain_unreachable(sim, _pawn_tile, target_tile, pawn.pos.floor_id)
			ticket.player_forced = false
			_defer_job(pawn, ticket)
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


static func _step_craft_bill(
	pawn: ColonistPawn,
	ticket: JobTicket,
	pawn_tile: Vector2i,
	sim: WorldSimulation,
	zones: ZoneManager,
	bills: ProductionBillManager,
	dt: float
) -> Dictionary:
	if bills == null:
		ticket.status = JobTicket.Status.CANCELLED
		pawn.current_job_id = ""
		pawn.state = ColonistPawn.State.IDLE
		return {"world_changed": false, "event_msg": ""}
	var bid: String = String(ticket.payload.get("bill_id", ""))
	var bill: Dictionary = bills.get_bill(bid)
	var station_tile: Vector2i = ticket.target_tile
	var floor_id: int = pawn.pos.floor_id
	var st: Dictionary = sim.streamer.get_placed_structure(sim.region_id, station_tile.x, station_tile.y, floor_id)
	if bill.is_empty() or st.is_empty() or not bills.is_bill_active(bill, sim, zones):
		ticket.status = JobTicket.Status.CANCELLED
		pawn.current_job_id = ""
		pawn.state = ColonistPawn.State.IDLE
		return {"world_changed": false, "event_msg": ""}

	# Phase 1: Gather missing ingredients to the workbench
	var missing: Dictionary = ProductionBillManager.get_missing_ingredients(bill)
	if not missing.is_empty():
		var needed_type: String = String(missing.keys()[0])
		var needed_amt: int = int(missing[needed_type])

		if pawn.carrying_item_id == needed_type and pawn.carrying_count > 0:
			if not _ensure_pawn_path_to(pawn, sim, station_tile, true, true):
				if pawn.nav_path_tiles.is_empty():
					_defer_job(pawn, ticket)
				return {"world_changed": false, "event_msg": ""}
			var used: int = ProductionBillManager.deliver_ingredient(bill, needed_type, pawn.carrying_count)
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

		var cached_id: String = String(ticket.payload.get("material_item_id", ""))
		var mat_item: Dictionary = sim.streamer.ground_items.get(cached_id, {}) as Dictionary
		if String(mat_item.get("item_type", "")) != needed_type or int(mat_item.get("count", 0)) <= 0:
			mat_item = JobScanner.find_best_material_item(sim, zones, pawn_tile, needed_type, floor_id)
			if not mat_item.is_empty():
				ticket.payload["material_item_id"] = mat_item["item_id"]
		if mat_item.is_empty():
			_defer_job(pawn, ticket)
			return {"world_changed": false, "event_msg": ""}

		var m_tile: Vector2i = Vector2i(int(mat_item["tile_x"]), int(mat_item["tile_y"]))
		if not _ensure_pawn_path_to(pawn, sim, m_tile, true):
			if pawn.nav_path_tiles.is_empty():
				_defer_job(pawn, ticket)
			return {"world_changed": false, "event_msg": ""}

		var taken: int = sim.consume_ground_item(String(mat_item["item_id"]), needed_amt)
		ticket.payload.erase("material_item_id")
		if taken > 0:
			pawn.carrying_item_id = needed_type
			pawn.carrying_count = taken
			_ensure_pawn_path_to(pawn, sim, station_tile, true, true)
		return {"world_changed": true, "event_msg": ""}

	# Phase 2: Work at the station
	if not _ensure_pawn_path_to(pawn, sim, station_tile, true, true):
		if pawn.nav_path_tiles.is_empty():
			_defer_job(pawn, ticket)
		return {"world_changed": false, "event_msg": ""}

	pawn.state = ColonistPawn.State.WORKING
	ticket.status = JobTicket.Status.IN_PROGRESS
	ticket.work_left_sec -= dt * pawn.get_utility_work_mult()
	if ticket.work_left_sec <= 0.0:
		var rec: Dictionary = bills.complete_bill_cycle(bid)
		var out_item: String = String(rec.get("output_item", ""))
		var out_count: int = int(rec.get("output_count", 1))
		if out_item != "" and out_count > 0:
			sim.spawn_ground_item(out_item, out_count, pawn_tile, floor_id)
		ticket.status = JobTicket.Status.COMPLETED
		pawn.current_job_id = ""
		pawn.state = ColonistPawn.State.IDLE
		return {"world_changed": true, "event_msg": "%s produced +%d %s" % [pawn.display_name, out_count, out_item]}
	return {"world_changed": false, "event_msg": ""}


static func _find_colonist_by_id(colonists: Array, pid: String) -> ColonistPawn:
	for c_raw in colonists:
		var c: ColonistPawn = c_raw as ColonistPawn
		if c != null and c.pawn_id == pid:
			return c
	return null


static func _step_carry_to_bed(
	pawn: ColonistPawn,
	ticket: JobTicket,
	pawn_tile: Vector2i,
	sim: WorldSimulation,
	colonists: Array
) -> Dictionary:
	var pid: String = String(ticket.payload.get("patient_id", ""))
	var patient: ColonistPawn = _find_colonist_by_id(colonists, pid)
	var bed_tile: Vector2i = ticket.destination_tile
	var floor_id: int = pawn.pos.floor_id
	if patient == null or not patient.downed:
		pawn.carrying_pawn_id = ""
		ticket.status = JobTicket.Status.CANCELLED
		pawn.current_job_id = ""
		pawn.state = ColonistPawn.State.IDLE
		return {"world_changed": false, "event_msg": ""}

	if pawn.carrying_pawn_id != pid:
		var ptile: Vector2i = patient.get_tile_coords()
		if not _ensure_pawn_path_to(pawn, sim, ptile, true):
			if pawn.nav_path_tiles.is_empty():
				_defer_job(pawn, ticket)
			return {"world_changed": false, "event_msg": ""}
		pawn.carrying_pawn_id = pid
		patient.pos = pawn.pos.duplicate_pos()
		_ensure_pawn_path_to(pawn, sim, bed_tile, false)
		return {"world_changed": false, "event_msg": "%s picked up %s" % [pawn.display_name, patient.display_name]}

	if pawn_tile != bed_tile:
		if not _ensure_pawn_path_to(pawn, sim, bed_tile, false):
			if pawn.nav_path_tiles.is_empty():
				pawn.carrying_pawn_id = ""
				_defer_job(pawn, ticket)
			return {"world_changed": false, "event_msg": ""}
		return {"world_changed": false, "event_msg": ""}

	patient.pos = WorldPosition.from_meters(sim.region_id, float(bed_tile.x) + 0.5, float(bed_tile.y) + 0.5, floor_id)
	pawn.carrying_pawn_id = ""
	ticket.status = JobTicket.Status.COMPLETED
	pawn.current_job_id = ""
	pawn.state = ColonistPawn.State.IDLE
	return {"world_changed": true, "event_msg": "%s carried %s to bed" % [pawn.display_name, patient.display_name]}


static func _step_tend_patient(
	pawn: ColonistPawn,
	ticket: JobTicket,
	pawn_tile: Vector2i,
	sim: WorldSimulation,
	zones: ZoneManager,
	colonists: Array,
	dt: float
) -> Dictionary:
	var pid: String = String(ticket.payload.get("patient_id", ""))
	var patient: ColonistPawn = _find_colonist_by_id(colonists, pid)
	var floor_id: int = pawn.pos.floor_id
	if patient == null or not patient.needs_medical_care():
		ticket.status = JobTicket.Status.COMPLETED
		pawn.current_job_id = ""
		pawn.state = ColonistPawn.State.IDLE
		return {"world_changed": false, "event_msg": ""}

	# Fetch 1 medkit if available and not yet checked
	if pawn.carrying_item_id != "medkit" and not bool(ticket.payload.get("checked_medkit", false)):
		var med_item: Dictionary = JobScanner.find_best_material_item(sim, zones, pawn_tile, "medkit", floor_id)
		if med_item.is_empty():
			ticket.payload["checked_medkit"] = true
		else:
			if pawn.carrying_item_id != "" and pawn.carrying_count > 0:
				sim.spawn_ground_item(pawn.carrying_item_id, pawn.carrying_count, pawn_tile, floor_id)
				pawn.carrying_item_id = ""
				pawn.carrying_count = 0
			var m_tile: Vector2i = Vector2i(int(med_item["tile_x"]), int(med_item["tile_y"]))
			if not _ensure_pawn_path_to(pawn, sim, m_tile, true):
				if pawn.nav_path_tiles.is_empty():
					ticket.payload["checked_medkit"] = true
				return {"world_changed": false, "event_msg": ""}
			var taken: int = sim.consume_ground_item(String(med_item["item_id"]), 1)
			ticket.payload["checked_medkit"] = true
			if taken > 0:
				pawn.carrying_item_id = "medkit"
				pawn.carrying_count = taken
			return {"world_changed": true, "event_msg": ""}

	var ptile: Vector2i = patient.get_tile_coords()
	if not _ensure_pawn_path_to(pawn, sim, ptile, true):
		if pawn.nav_path_tiles.is_empty():
			_defer_job(pawn, ticket)
		return {"world_changed": false, "event_msg": ""}

	pawn.state = ColonistPawn.State.WORKING
	ticket.status = JobTicket.Status.IN_PROGRESS
	var med_skill: int = int(pawn.skills.get("medical", 3))
	ticket.work_left_sec -= dt * (1.0 + float(med_skill) * 0.08)
	if ticket.work_left_sec <= 0.0:
		var used_medkit: bool = (pawn.carrying_item_id == "medkit" and pawn.carrying_count > 0)
		if used_medkit:
			pawn.carrying_count -= 1
			if pawn.carrying_count <= 0:
				pawn.carrying_item_id = ""
				pawn.carrying_count = 0
		patient.treat_injuries(med_skill, used_medkit)
		ColonyPsychology.adjust_opinion(pawn, patient, 15)
		ColonyPsychology.add_memory(pawn, "saved_ally", "Treated %s" % patient.display_name, 10.0, 220.0)
		ticket.status = JobTicket.Status.COMPLETED
		pawn.current_job_id = ""
		pawn.state = ColonistPawn.State.IDLE
		var msg: String = "%s treated %s%s" % [pawn.display_name, patient.display_name, " with Medkit" if used_medkit else ""]
		return {"world_changed": true, "event_msg": msg}
	return {"world_changed": false, "event_msg": ""}


static func _step_refuel_generator(
	pawn: ColonistPawn,
	ticket: JobTicket,
	pawn_tile: Vector2i,
	sim: WorldSimulation,
	zones: ZoneManager,
	dt: float
) -> Dictionary:
	var gen_tile: Vector2i = ticket.target_tile
	var floor_id: int = pawn.pos.floor_id
	var st: Dictionary = sim.streamer.get_placed_structure(sim.region_id, gen_tile.x, gen_tile.y, floor_id)
	if st.is_empty() or String(st.get("id", "")) != "generator":
		ticket.status = JobTicket.Status.CANCELLED
		pawn.current_job_id = ""
		pawn.state = ColonistPawn.State.IDLE
		return {"world_changed": false, "event_msg": ""}

	if (pawn.carrying_item_id != "fuel" and pawn.carrying_item_id != "wood") or pawn.carrying_count <= 0:
		if pawn.carrying_item_id != "" and pawn.carrying_count > 0:
			sim.spawn_ground_item(pawn.carrying_item_id, pawn.carrying_count, pawn_tile, floor_id)
			pawn.carrying_item_id = ""
			pawn.carrying_count = 0
		var fuel_type: String = "fuel"
		var fuel_item: Dictionary = JobScanner.find_best_material_item(sim, zones, pawn_tile, "fuel", floor_id)
		if fuel_item.is_empty():
			fuel_type = "wood"
			fuel_item = JobScanner.find_best_material_item(sim, zones, pawn_tile, "wood", floor_id)
		if fuel_item.is_empty():
			_defer_job(pawn, ticket)
			return {"world_changed": false, "event_msg": ""}
		var ftile := Vector2i(int(fuel_item["tile_x"]), int(fuel_item["tile_y"]))
		if not _ensure_pawn_path_to(pawn, sim, ftile, true):
			if pawn.nav_path_tiles.is_empty():
				_defer_job(pawn, ticket)
			return {"world_changed": false, "event_msg": ""}
		var take_amt: int = 1 if fuel_type == "fuel" else 2
		var taken: int = sim.consume_ground_item(String(fuel_item["item_id"]), take_amt)
		if taken > 0:
			pawn.carrying_item_id = fuel_type
			pawn.carrying_count = taken
		return {"world_changed": true, "event_msg": ""}

	if not _ensure_pawn_path_to(pawn, sim, gen_tile, true, true):
		if pawn.nav_path_tiles.is_empty():
			_defer_job(pawn, ticket)
		return {"world_changed": false, "event_msg": ""}

	pawn.state = ColonistPawn.State.WORKING
	ticket.status = JobTicket.Status.IN_PROGRESS
	ticket.work_left_sec -= dt * pawn.get_utility_work_mult()
	if ticket.work_left_sec <= 0.0:
		var added_sec: float = PowerResearchManager.FUEL_PER_GAS_UNIT if pawn.carrying_item_id == "fuel" else PowerResearchManager.FUEL_PER_WOOD_BATCH
		pawn.carrying_count = 0
		pawn.carrying_item_id = ""
		st["fuel_sec"] = float(st.get("fuel_sec", 0.0)) + added_sec
		ticket.status = JobTicket.Status.COMPLETED
		pawn.current_job_id = ""
		pawn.state = ColonistPawn.State.IDLE
		return {"world_changed": true, "event_msg": "%s refueled Generator (+%.0fs)" % [pawn.display_name, added_sec]}
	return {"world_changed": false, "event_msg": ""}


static func _step_research(
	pawn: ColonistPawn,
	ticket: JobTicket,
	sim: WorldSimulation,
	power_mgr: PowerResearchManager,
	dt: float,
	colonists_list: Array = []
) -> Dictionary:
	var wb_tile: Vector2i = ticket.target_tile
	var floor_id: int = pawn.pos.floor_id
	var st: Dictionary = sim.streamer.get_placed_structure(sim.region_id, wb_tile.x, wb_tile.y, floor_id)
	if power_mgr == null or st.is_empty() or power_mgr.active_research_id == "":
		ticket.status = JobTicket.Status.CANCELLED
		pawn.current_job_id = ""
		pawn.state = ColonistPawn.State.IDLE
		return {"world_changed": false, "event_msg": ""}

	if not _ensure_pawn_path_to(pawn, sim, wb_tile, true, true):
		if pawn.nav_path_tiles.is_empty():
			_defer_job(pawn, ticket)
		return {"world_changed": false, "event_msg": ""}

	pawn.state = ColonistPawn.State.WORKING
	ticket.status = JobTicket.Status.IN_PROGRESS
	var res_out: Dictionary = power_mgr.add_research_points(dt, colonists_list)
	ticket.work_left_sec -= dt
	if bool(res_out.get("completed", false)) or ticket.work_left_sec <= 0.0:
		ticket.status = JobTicket.Status.COMPLETED
		pawn.current_job_id = ""
		pawn.state = ColonistPawn.State.IDLE
		if bool(res_out.get("completed", false)):
			return {"world_changed": true, "event_msg": "Research complete: %s!" % String(res_out.get("label", ""))}
	return {"world_changed": false, "event_msg": ""}


static func _step_salvage_vehicle(
	pawn: ColonistPawn,
	ticket: JobTicket,
	pawn_tile: Vector2i,
	sim: WorldSimulation,
	callbacks: Dictionary,
	dt: float
) -> Dictionary:
	var vid: String = String(ticket.payload.get("vehicle_id", ""))
	var tex_id: String = String(ticket.payload.get("tex_id", "car_tan"))
	var target_tile: Vector2i = ticket.target_tile
	var floor_id: int = pawn.pos.floor_id
	if vid == "" or bool(sim.streamer.get_entity_delta("veh:" + vid).get("salvaged", false)):
		ticket.status = JobTicket.Status.COMPLETED
		pawn.current_job_id = ""
		pawn.state = ColonistPawn.State.IDLE
		return {"world_changed": false, "event_msg": ""}

	if not _ensure_pawn_path_to(pawn, sim, target_tile, true):
		if pawn.nav_path_tiles.is_empty():
			var reason := Navigation.explain_unreachable(sim, pawn_tile, target_tile, floor_id)
			ticket.player_forced = false
			_defer_job(pawn, ticket)
			return {"world_changed": false, "event_msg": reason}
		return {"world_changed": false, "event_msg": ""}

	pawn.state = ColonistPawn.State.WORKING
	ticket.status = JobTicket.Status.IN_PROGRESS
	var eng_mult: float = 1.3 if pawn.profession == "engineer" else 1.0
	ticket.work_left_sec -= dt * pawn.get_utility_work_mult() * eng_mult
	if ticket.work_left_sec <= 0.0:
		sim.streamer.set_entity_delta("veh:" + vid, {"salvaged": true})
		if callbacks.has("on_vehicle_salvaged"):
			(callbacks["on_vehicle_salvaged"] as Callable).call(vid)
		var loot: Dictionary = {"scrap": 3, "components": 1, "fuel": 2} if tex_id.begins_with("motorbike_") else {"scrap": 6, "components": 2, "fuel": 3, "cloth": 1}
		if tex_id == "car_police":
			loot["ammo"] = 4
		sim.spawn_modern_loot(loot, pawn.get_tile_coords(), floor_id)
		ticket.status = JobTicket.Status.COMPLETED
		pawn.current_job_id = ""
		pawn.state = ColonistPawn.State.IDLE
		return {"world_changed": true, "event_msg": "%s salvaged %s -> +%d Scrap, +%d Comp, +%d Fuel" % [pawn.display_name, tex_id, int(loot["scrap"]), int(loot["components"]), int(loot["fuel"])]}
	return {"world_changed": false, "event_msg": ""}


static func _step_scavenge_building(
	pawn: ColonistPawn,
	ticket: JobTicket,
	pawn_tile: Vector2i,
	sim: WorldSimulation,
	callbacks: Dictionary,
	dt: float
) -> Dictionary:
	var bid: String = String(ticket.payload.get("building_id", ""))
	var poi_role: String = String(ticket.payload.get("poi_role", "residential"))
	var target_tile: Vector2i = ticket.target_tile
	var floor_id: int = pawn.pos.floor_id
	if bid == "" or bool(sim.streamer.get_entity_delta("bldg:" + bid).get("looted", false)):
		ticket.status = JobTicket.Status.COMPLETED
		pawn.current_job_id = ""
		pawn.state = ColonistPawn.State.IDLE
		return {"world_changed": false, "event_msg": ""}

	if not _ensure_pawn_path_to(pawn, sim, target_tile, true):
		if pawn.nav_path_tiles.is_empty():
			var reason := Navigation.explain_unreachable(sim, pawn_tile, target_tile, floor_id)
			ticket.player_forced = false
			_defer_job(pawn, ticket)
			return {"world_changed": false, "event_msg": reason}
		return {"world_changed": false, "event_msg": ""}

	pawn.state = ColonistPawn.State.WORKING
	ticket.status = JobTicket.Status.IN_PROGRESS
	ticket.work_left_sec -= dt * pawn.get_utility_work_mult()
	if ticket.work_left_sec <= 0.0:
		sim.streamer.set_entity_delta("bldg:" + bid, {"looted": true})
		var expl: Exploration = callbacks.get("exploration") as Exploration
		if expl != null:
			expl.mark_poi_looted(bid)
		var loot: Dictionary = Exploration.get_poi_loot_table(poi_role, bid.hash())
		sim.spawn_modern_loot(loot, pawn.get_tile_coords(), floor_id)
		# Also mark up to 3 nearby furniture/crate containers in the building as looted
		var c_marked := 0
		for ent: Dictionary in sim.streamer.find_entities_near(pawn.pos, 10.0):
			var ek := String(ent.get("kind", ""))
			if ek != "furniture" and ek != "crate":
				continue
			var eid := String(ent.get("entity_id", ""))
			if eid == "" or bool(sim.streamer.get_entity_delta(eid).get("looted", false)):
				continue
			sim.streamer.set_entity_delta(eid, {"looted": true})
			c_marked += 1
			if c_marked >= 3:
				break
		var alarm_msg := ""
		if poi_role == "market" and (absi(bid.hash()) & 3) == 0:
			var zm: Variant = callbacks.get("zombie_mgr")
			if zm != null and zm.has_method("alert_noise"):
				zm.call("alert_noise", pawn.pos, 14.0)
			alarm_msg = " [ALARM!]"
		var pmgr: PowerResearchManager = callbacks.get("power_mgr") as PowerResearchManager
		if poi_role == "education" and pmgr != null:
			pmgr.add_research_points(15.0, callbacks.get("colonists", []) as Array)
		ticket.status = JobTicket.Status.COMPLETED
		pawn.current_job_id = ""
		pawn.state = ColonistPawn.State.IDLE
		return {"world_changed": true, "event_msg": "%s scavenged %s (%s)%s" % [pawn.display_name, Exploration.get_poi_label(poi_role), bid, alarm_msg]}
	return {"world_changed": false, "event_msg": ""}
