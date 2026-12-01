class_name ColonyJobRunner
extends RefCounted
## Executes automated colony work FSM for ColonistPawn:
## - Steps CHOP_TREE, DECONSTRUCT, HAUL_ITEM, CONSTRUCT_BLUEPRINT, RESCUE_SURVIVOR, PLANT_CROP, HARVEST_CROP
## - Delegates area scanning and ticket creation to ColonyJobScanner.

const Navigation = preload("res://src/colony/pawn/colony_navigation.gd")
const JobScanner = preload("res://src/colony/jobs/colony_job_scanner.gd")
const Leadership = preload("res://src/colony/pawn/colony_leadership.gd")
const Exploration = preload("res://src/colony/director/colony_exploration.gd")
const BuildHaul = preload("res://src/colony/jobs/colony_job_build_haul.gd")
const SpecialJobs = preload("res://src/colony/jobs/colony_job_special.gd")
const RoleDirector = preload("res://src/colony/jobs/colony_role_director.gd")
const BuildingDemolisher = preload("res://src/colony/building/building_demolisher.gd")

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
	var role_dt: float = dt * RoleDirector.get_job_speed_multiplier(pawn, ticket.job_type)
	match ticket.job_type:
		JobTicket.JobType.CHOP_TREE:
			return _step_chop_tree(pawn, ticket, pawn_tile, sim, callbacks, role_dt)
		JobTicket.JobType.DECONSTRUCT:
			return _step_deconstruct(pawn, ticket, pawn_tile, sim, room_detector, physics_root, chunk_bodies, callbacks, role_dt)
		JobTicket.JobType.HAUL_ITEM:
			return BuildHaul._step_haul_item(pawn, ticket, pawn_tile, sim, zones, role_dt, colonists_list)
		JobTicket.JobType.CONSTRUCT_BLUEPRINT:
			return BuildHaul._step_construct_blueprint(pawn, ticket, pawn_tile, sim, zones, blueprints, room_detector, physics_root, chunk_bodies, callbacks, role_dt)
		JobTicket.JobType.RESCUE_SURVIVOR:
			return SpecialJobs._step_rescue_survivor(pawn, ticket, pawn_tile, sim, callbacks, role_dt)
		JobTicket.JobType.PLANT_CROP:
			return BuildHaul._step_plant_crop(pawn, ticket, pawn_tile, sim, zones, role_dt)
		JobTicket.JobType.HARVEST_CROP:
			return BuildHaul._step_harvest_crop(pawn, ticket, pawn_tile, sim, zones, role_dt)
		JobTicket.JobType.CRAFT_BILL:
			return SpecialJobs._step_craft_bill(pawn, ticket, pawn_tile, sim, zones, bill_mgr, role_dt)
		JobTicket.JobType.CARRY_TO_BED:
			return SpecialJobs._step_carry_to_bed(pawn, ticket, pawn_tile, sim, colonists_list)
		JobTicket.JobType.TEND_PATIENT:
			return SpecialJobs._step_tend_patient(pawn, ticket, pawn_tile, sim, zones, colonists_list, role_dt)
		JobTicket.JobType.REFUEL_GENERATOR:
			return SpecialJobs._step_refuel_generator(pawn, ticket, pawn_tile, sim, zones, role_dt)
		JobTicket.JobType.RESEARCH:
			return SpecialJobs._step_research(pawn, ticket, sim, power_mgr, role_dt, colonists_list)
		JobTicket.JobType.SALVAGE_VEHICLE:
			return SpecialJobs._step_salvage_vehicle(pawn, ticket, pawn_tile, sim, callbacks, role_dt)
		JobTicket.JobType.SCAVENGE_BUILDING:
			return SpecialJobs._step_scavenge_building(pawn, ticket, pawn_tile, sim, callbacks, role_dt)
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
		BuildingDemolisher.on_demolish_tile_completed(sim, ticket)
		ticket.status = JobTicket.Status.COMPLETED
		pawn.current_job_id = ""
		pawn.state = ColonistPawn.State.IDLE
		if callbacks.has("on_terrain_dirty"):
			(callbacks["on_terrain_dirty"] as Callable).call()
		return {"world_changed": true, "event_msg": "%s deconstructed at %s (%s)" % [pawn.display_name, target_tile, cid]}
	return {"world_changed": false, "event_msg": ""}
