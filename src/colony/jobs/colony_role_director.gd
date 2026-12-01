class_name ColonyRoleDirector
extends RefCounted
## Soft-specialization role director and automatic colony quota manager.
## Specialists work 1.4x faster at their primary craft, while universal labor
## (chop, demolish, haul) remains doable by any colonist at 0.75x fallback speed.

const ROLE_SPEED_PRIMARY := 1.4
const ROLE_SPEED_FALLBACK := 0.75
const DEFAULT_WOOD_QUOTA := 50
const DEFAULT_SCRAP_QUOTA := 30
const DEFAULT_MEDKIT_QUOTA := 4
const MAX_AUTO_CHOP_TICKETS := 4
const MAX_AUTO_SALVAGE_TICKETS := 2
const AUTO_CHOP_RADIUS_M := 24
const Navigation = preload("res://src/colony/pawn/colony_navigation.gd")
const Leadership = preload("res://src/colony/pawn/colony_leadership.gd")


static func get_job_speed_multiplier(pawn: ColonistPawn, job_type: int) -> float:
	if pawn == null:
		return 1.0
	var prof := String(pawn.profession)
	if prof == "" or prof == "leader":
		return 1.0
	match prof:
		"engineer":
			if job_type in [JobTicket.JobType.CONSTRUCT_BLUEPRINT, JobTicket.JobType.DECONSTRUCT, JobTicket.JobType.CRAFT_BILL, JobTicket.JobType.REFUEL_GENERATOR, JobTicket.JobType.RESEARCH, JobTicket.JobType.SALVAGE_VEHICLE]:
				return ROLE_SPEED_PRIMARY
		"scout", "gatherer":
			if job_type in [JobTicket.JobType.CHOP_TREE, JobTicket.JobType.HAUL_ITEM, JobTicket.JobType.SCAVENGE_BUILDING, JobTicket.JobType.SALVAGE_VEHICLE]:
				return ROLE_SPEED_PRIMARY
		"botanist_cook":
			if job_type in [JobTicket.JobType.PLANT_CROP, JobTicket.JobType.HARVEST_CROP, JobTicket.JobType.CRAFT_BILL]:
				return ROLE_SPEED_PRIMARY
		"medic":
			if job_type in [JobTicket.JobType.TEND_PATIENT, JobTicket.JobType.CARRY_TO_BED, JobTicket.JobType.RESCUE_SURVIVOR]:
				return ROLE_SPEED_PRIMARY
		"soldier":
			if job_type in [JobTicket.JobType.RESCUE_SURVIVOR]:
				return ROLE_SPEED_PRIMARY
	if job_type in [JobTicket.JobType.CHOP_TREE, JobTicket.JobType.DECONSTRUCT, JobTicket.JobType.HAUL_ITEM]:
		return ROLE_SPEED_FALLBACK
	return 1.0


static func apply_role_priorities(pawn: ColonistPawn, profession: String) -> void:
	if pawn == null:
		return
	pawn.profession = profession
	# Everyone keeps universal fallback labor enabled at priority 3
	var base := {
		"firefight": 1, "patient": 1, "doctor": 4, "construct": 3,
		"cook": 3, "craft": 3, "chop": 3, "plant": 3, "haul": 3, "clean": 4,
	}
	match profession:
		"engineer":
			base["construct"] = 1
			base["craft"] = 1
			base["haul"] = 2
		"medic":
			base["doctor"] = 1
			base["cook"] = 2
		"botanist_cook":
			base["plant"] = 1
			base["cook"] = 1
			base["haul"] = 2
		"scout", "gatherer":
			base["chop"] = 1
			base["haul"] = 1
		"soldier":
			base["firefight"] = 1
			base["haul"] = 2
	pawn.work_priorities = base


static func _get_base_center_tile(zones: ZoneManager, colonists: Array) -> Vector2i:
	if zones != null:
		var sp := zones.get_tiles_of_type(ZoneManager.ZoneType.STOCKPILE)
		if not sp.is_empty():
			return sp[0]
		var hm := zones.get_tiles_of_type(ZoneManager.ZoneType.HOME)
		if not hm.is_empty():
			return hm[0]
	for p_raw in colonists:
		var p := p_raw as ColonistPawn
		if p != null and not p.downed and p.pos != null:
			return p.get_tile_coords()
	return Vector2i(0, 0)


static func auto_queue_colony_quotas(
	sim: WorldSimulation,
	zones: ZoneManager,
	scheduler: ColonyJobScheduler,
	colonists: Array,
	floor_id: int = 0,
	bills: ProductionBillManager = null
) -> int:
	if sim == null or scheduler == null or colonists.is_empty():
		return 0
	var total_queued := 0

	# 1. Auto-queue wood chopping near base if stockpile wood is below quota (no manual zone required)
	var ledger := sim.get_colony_resource_ledger(zones).get("stockpile", {}) as Dictionary
	var wood_have := int(ledger.get("wood", 0))
	if wood_have < DEFAULT_WOOD_QUOTA:
		var active_chops := 0
		for t: JobTicket in scheduler.tickets:
			if t != null and t.job_type == JobTicket.JobType.CHOP_TREE and t.status != JobTicket.Status.COMPLETED and t.status != JobTicket.Status.CANCELLED:
				active_chops += 1
		var needed := maxi(0, MAX_AUTO_CHOP_TICKETS - active_chops)
		if needed > 0:
			var center := _get_base_center_tile(zones, colonists)
			var candidates: Array[Dictionary] = []
			for dy in range(-AUTO_CHOP_RADIUS_M, AUTO_CHOP_RADIUS_M + 1):
				for dx in range(-AUTO_CHOP_RADIUS_M, AUTO_CHOP_RADIUS_M + 1):
					var tile := center + Vector2i(dx, dy)
					if not ColonyJobScanner.has_tree_at(sim, tile, floor_id):
						continue
					if not scheduler.get_tickets_at_tile(tile).is_empty():
						continue
					candidates.append({"tile": tile, "d2": dx * dx + dy * dy})
			candidates.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return int(a["d2"]) < int(b["d2"]))
			for i in mini(needed, candidates.size()):
				var t_tile := candidates[i]["tile"] as Vector2i
				var wpos := WorldPosition.from_meters(sim.region_id, float(t_tile.x) + 0.5, float(t_tile.y) + 0.5, floor_id)
				scheduler.create_ticket(JobTicket.JobType.CHOP_TREE, wpos, 2.0, {"tile": t_tile, "floor_id": floor_id, "auto_quota": true})
				total_queued += 1

	# 2. Auto-queue nearby vehicle salvage when scrap < DEFAULT_SCRAP_QUOTA
	var scrap_have := int(ledger.get("scrap", 0))
	if scrap_have < DEFAULT_SCRAP_QUOTA and sim.streamer != null:
		var active_salvage := 0
		for t2: JobTicket in scheduler.tickets:
			if t2 != null and t2.job_type == JobTicket.JobType.SALVAGE_VEHICLE and t2.status != JobTicket.Status.COMPLETED and t2.status != JobTicket.Status.CANCELLED:
				active_salvage += 1
		if active_salvage < MAX_AUTO_SALVAGE_TICKETS:
			var center_s := _get_base_center_tile(zones, colonists)
			var c_pos := WorldPosition.from_meters(sim.region_id, float(center_s.x) + 0.5, float(center_s.y) + 0.5, floor_id)
			for ent: Dictionary in sim.streamer.find_entities_near(c_pos, 28.0):
				if active_salvage >= MAX_AUTO_SALVAGE_TICKETS:
					break
				if String(ent.get("kind", "")) != "vehicle":
					continue
				var eid := String(ent.get("entity_id", ""))
				if eid == "" or bool(sim.streamer.entity_deltas.get(eid, {}).get("salvaged", false)):
					continue
				var vt := Vector2i(int(ent.get("tile_x", 0)), int(ent.get("tile_y", 0)))
				if not scheduler.get_tickets_at_tile(vt).is_empty():
					continue
				var vpos := WorldPosition.from_meters(sim.region_id, float(vt.x) + 0.5, float(vt.y) + 0.5, floor_id)
				scheduler.create_ticket(JobTicket.JobType.SALVAGE_VEHICLE, vpos, 2.0, {"tile": vt, "floor_id": floor_id, "entity_id": eid, "auto_quota": true})
				active_salvage += 1
				total_queued += 1

	# 3. Auto-maintain Meal (3 * population) and Medkit (>= 4) bills on a placed workbench
	if bills != null and sim.streamer != null:
		var wb_tile := _find_station_tile(sim, "workbench", floor_id)
		if wb_tile.x != 2147483647:
			var meal_target := maxi(3, colonists.size() * 3)
			if not _has_station_recipe_bill(bills, wb_tile, floor_id, "cook_meal"):
				bills.add_bill("cook_meal", wb_tile, floor_id, ProductionBillManager.BillMode.MAINTAIN_COUNT, meal_target)
				total_queued += 1
			if not _has_station_recipe_bill(bills, wb_tile, floor_id, "craft_medkit"):
				bills.add_bill("craft_medkit", wb_tile, floor_id, ProductionBillManager.BillMode.MAINTAIN_COUNT, DEFAULT_MEDKIT_QUOTA)
				total_queued += 1

	# 4. Auto-queue missing haul jobs for loose ground items
	if zones != null:
		total_queued += ColonyJobScanner.queue_missing_haul_jobs(sim, zones, scheduler)
	return total_queued


static func _find_station_tile(sim: WorldSimulation, station_id: String, floor_id: int) -> Vector2i:
	for pk_raw: Variant in sim.streamer.placed_structures.keys():
		var st := sim.streamer.placed_structures[pk_raw] as Dictionary
		if String(st.get("id", "")) != station_id:
			continue
		var parts := String(pk_raw).split(":")
		if parts.size() >= 4 and int(parts[3]) == floor_id:
			return Vector2i(int(parts[1]), int(parts[2]))
	return Vector2i(2147483647, 2147483647)


static func _has_station_recipe_bill(bills: ProductionBillManager, tile: Vector2i, floor_id: int, recipe_id: String) -> bool:
	for b: Dictionary in bills.get_bills_at_station(tile, floor_id):
		if String(b.get("recipe_id", "")) == recipe_id:
			return true
	return false


static func step_soldier_patrol(map: Node2D, dt: float) -> void:
	if map == null or map.sim == null:
		return
	var center := _get_base_center_tile(map.zones, map.colonists)
	var patrol_offsets: Array[Vector2i] = [
		Vector2i(5, 0), Vector2i(0, 5), Vector2i(-5, 0), Vector2i(0, -5),
	]
	for raw_p in map.colonists:
		var c := raw_p as ColonistPawn
		if c == null or c.profession != "soldier" or c.downed or c.is_escort or c.is_drafted or c.player_controlled or c.is_on_strike or c.on_expedition:
			continue
		if map.zombie_mgr != null and not map.zombie_mgr.zombies.is_empty():
			var atk: Dictionary = map.zombie_mgr.colonist_attack_nearest(map.sim, c, {}, 10.0)
			if bool(atk.get("hit", false)):
				c.state = ColonistPawn.State.FIGHTING
				if float(atk.get("noise_m", 0.0)) > 0.0:
					map.zombie_mgr.alert_noise(c.pos, float(atk["noise_m"]))
				if "combat_tracers" in map:
					map.combat_tracers.append({"from": atk["from"], "to": atk["to"], "ttl": 0.16, "melee": bool(atk.get("melee", false))})
				if bool(atk.get("defeated", false)):
					Leadership.add_renown(map.colonists, 1)
				continue
		if c.current_job_id != "" or not c.nav_path_tiles.is_empty() or c.active_need_goal != "":
			continue
		var cd := maxf(0.0, float(c.get_meta("soldier_patrol_cd", 0.0)) - dt)
		c.set_meta("soldier_patrol_cd", cd)
		if cd > 0.0:
			continue
		c.set_meta("soldier_patrol_cd", 3.0)
		var pt_idx := int(c.get_meta("soldier_patrol_idx", 0)) % patrol_offsets.size()
		c.set_meta("soldier_patrol_idx", pt_idx + 1)
		var dest := center + patrol_offsets[pt_idx]
		if Navigation._is_tile_navigable(map.sim, dest, c.pos.floor_id):
			var path := Navigation.find_path(map.sim, c.get_tile_coords(), dest, c.pos.floor_id)
			if not path.is_empty():
				c.nav_path_tiles = path
				c.state = ColonistPawn.State.MOVING
