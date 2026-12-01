class_name ColonyJobSpecial
extends RefCounted
## Executes automated colony work FSM for ColonistPawn:
## - Steps CHOP_TREE, DECONSTRUCT, HAUL_ITEM, CONSTRUCT_BLUEPRINT, RESCUE_SURVIVOR, PLANT_CROP, HARVEST_CROP
## - Delegates area scanning and ticket creation to ColonyJobScanner.

const Navigation = preload("res://src/colony/pawn/colony_navigation.gd")
const JobScanner = preload("res://src/colony/jobs/colony_job_scanner.gd")
const Leadership = preload("res://src/colony/pawn/colony_leadership.gd")
const Exploration = preload("res://src/colony/director/colony_exploration.gd")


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
				ColonyJobRunner._defer_job(pawn, ticket)
				return {"world_changed": false, "event_msg": "Clear zombies around SOS survivor first!"}

	if not ColonyJobRunner._ensure_pawn_path_to(pawn, sim, target_tile, true):
		if pawn.nav_path_tiles.is_empty():
			var reason := Navigation.explain_unreachable(sim, _pawn_tile, target_tile, pawn.pos.floor_id)
			ticket.player_forced = false
			ColonyJobRunner._defer_job(pawn, ticket)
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
			if not ColonyJobRunner._ensure_pawn_path_to(pawn, sim, station_tile, true, true):
				if pawn.nav_path_tiles.is_empty():
					ColonyJobRunner._defer_job(pawn, ticket)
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
			ColonyJobRunner._defer_job(pawn, ticket)
			return {"world_changed": false, "event_msg": ""}

		var m_tile: Vector2i = Vector2i(int(mat_item["tile_x"]), int(mat_item["tile_y"]))
		if not ColonyJobRunner._ensure_pawn_path_to(pawn, sim, m_tile, true):
			if pawn.nav_path_tiles.is_empty():
				ColonyJobRunner._defer_job(pawn, ticket)
			return {"world_changed": false, "event_msg": ""}

		var taken: int = sim.consume_ground_item(String(mat_item["item_id"]), needed_amt)
		ticket.payload.erase("material_item_id")
		if taken > 0:
			pawn.carrying_item_id = needed_type
			pawn.carrying_count = taken
			ColonyJobRunner._ensure_pawn_path_to(pawn, sim, station_tile, true, true)
		return {"world_changed": true, "event_msg": ""}

	# Phase 2: Work at the station
	if not ColonyJobRunner._ensure_pawn_path_to(pawn, sim, station_tile, true, true):
		if pawn.nav_path_tiles.is_empty():
			ColonyJobRunner._defer_job(pawn, ticket)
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
		if not ColonyJobRunner._ensure_pawn_path_to(pawn, sim, ptile, true):
			if pawn.nav_path_tiles.is_empty():
				ColonyJobRunner._defer_job(pawn, ticket)
			return {"world_changed": false, "event_msg": ""}
		pawn.carrying_pawn_id = pid
		patient.pos = pawn.pos.duplicate_pos()
		ColonyJobRunner._ensure_pawn_path_to(pawn, sim, bed_tile, false)
		return {"world_changed": false, "event_msg": "%s picked up %s" % [pawn.display_name, patient.display_name]}

	if pawn_tile != bed_tile:
		if not ColonyJobRunner._ensure_pawn_path_to(pawn, sim, bed_tile, false):
			if pawn.nav_path_tiles.is_empty():
				pawn.carrying_pawn_id = ""
				ColonyJobRunner._defer_job(pawn, ticket)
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
			if not ColonyJobRunner._ensure_pawn_path_to(pawn, sim, m_tile, true):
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
	if not ColonyJobRunner._ensure_pawn_path_to(pawn, sim, ptile, true):
		if pawn.nav_path_tiles.is_empty():
			ColonyJobRunner._defer_job(pawn, ticket)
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
			ColonyJobRunner._defer_job(pawn, ticket)
			return {"world_changed": false, "event_msg": ""}
		var ftile := Vector2i(int(fuel_item["tile_x"]), int(fuel_item["tile_y"]))
		if not ColonyJobRunner._ensure_pawn_path_to(pawn, sim, ftile, true):
			if pawn.nav_path_tiles.is_empty():
				ColonyJobRunner._defer_job(pawn, ticket)
			return {"world_changed": false, "event_msg": ""}
		var take_amt: int = 1 if fuel_type == "fuel" else 2
		var taken: int = sim.consume_ground_item(String(fuel_item["item_id"]), take_amt)
		if taken > 0:
			pawn.carrying_item_id = fuel_type
			pawn.carrying_count = taken
		return {"world_changed": true, "event_msg": ""}

	if not ColonyJobRunner._ensure_pawn_path_to(pawn, sim, gen_tile, true, true):
		if pawn.nav_path_tiles.is_empty():
			ColonyJobRunner._defer_job(pawn, ticket)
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

	if not ColonyJobRunner._ensure_pawn_path_to(pawn, sim, wb_tile, true, true):
		if pawn.nav_path_tiles.is_empty():
			ColonyJobRunner._defer_job(pawn, ticket)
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

	if not ColonyJobRunner._ensure_pawn_path_to(pawn, sim, target_tile, true):
		if pawn.nav_path_tiles.is_empty():
			var reason := Navigation.explain_unreachable(sim, pawn_tile, target_tile, floor_id)
			ticket.player_forced = false
			ColonyJobRunner._defer_job(pawn, ticket)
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

	if not ColonyJobRunner._ensure_pawn_path_to(pawn, sim, target_tile, true):
		if pawn.nav_path_tiles.is_empty():
			var reason := Navigation.explain_unreachable(sim, pawn_tile, target_tile, floor_id)
			ticket.player_forced = false
			ColonyJobRunner._defer_job(pawn, ticket)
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

