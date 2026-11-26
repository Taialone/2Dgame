class_name ColonyJobScanner
extends RefCounted
## Scans tiles, zones, blueprints, and ground items to create JobTickets for ColonyJobScheduler.


static func has_tree_at(sim: WorldSimulation, tile: Vector2i, floor_id: int = 0) -> bool:
	if sim == null or sim.streamer == null:
		return false
	var t := sim.streamer.get_tile_at(sim.region_id, tile.x, tile.y, floor_id)
	if t != ChunkData.TileType.GRASS:
		return false
	if sim.streamer.is_tree_cleared(sim.region_id, tile.x, tile.y, floor_id):
		return false
	return tree_seed_matches(tile.x, tile.y)


static func tree_seed_matches(tx: int, ty: int) -> bool:
	var h := (tx * 374761393 + ty * 668265263) & 0x7FFFFFFF
	h = ((h ^ (h >> 13)) * 1274126177) & 0x7FFFFFFF
	var seed_value := h ^ (h >> 16)
	return seed_value % 97 == 0 or seed_value % 31 == 0


static func find_trees_near_screen_pos(map: Node2D, screen_pos: Vector2, floor_id: int = 0, radius_tiles: int = 4) -> Array[Vector2i]:
	var result: Array[Vector2i] = []
	if map == null or map.sim == null:
		return result
	var center_tile: Vector2i = map._screen_tile(screen_pos)
	if has_tree_at(map.sim, center_tile, floor_id):
		result.append(center_tile)
		return result

	var best_tile := Vector2i(2147483647, 2147483647)
	var best_dist := INF
	var zoom: float = float(map.zoom_level)
	var tree_w := 64.0 * 1.52 * zoom
	var tree_h := 168.0 * zoom
	for dy in range(-radius_tiles, radius_tiles + 1):
		for dx in range(-radius_tiles, radius_tiles + 1):
			var tile := center_tile + Vector2i(dx, dy)
			if not has_tree_at(map.sim, tile, floor_id):
				continue
			var base_scr: Vector2 = map._screen_pos(WorldPosition.from_meters(map.sim.region_id, float(tile.x) + 0.5, float(tile.y) + 0.5, floor_id))
			var tree_rect := Rect2(base_scr.x - tree_w * 0.5, base_scr.y - tree_h + 8.0 * zoom, tree_w, tree_h)
			if tree_rect.has_point(screen_pos):
				var d := screen_pos.distance_to(base_scr - Vector2(0.0, tree_h * 0.5))
				if d < best_dist:
					best_dist = d
					best_tile = tile

	if best_tile.x != 2147483647:
		result.append(best_tile)
	return result


static func find_trees_in_screen_box(map: Node2D, screen_box: Rect2, min_tile: Vector2i, max_tile: Vector2i, floor_id: int = 0) -> Array[Vector2i]:
	var found: Dictionary = {}
	var result: Array[Vector2i] = []
	if map == null or map.sim == null:
		return result
	var x0 := mini(min_tile.x, max_tile.x)
	var x1 := maxi(min_tile.x, max_tile.x)
	var y0 := mini(min_tile.y, max_tile.y)
	var y1 := maxi(min_tile.y, max_tile.y)
	for ty in range(y0, y1 + 1):
		for tx in range(x0, x1 + 1):
			var tile := Vector2i(tx, ty)
			if has_tree_at(map.sim, tile, floor_id):
				found[tile] = true

	var zoom: float = float(map.zoom_level)
	var tree_w := 64.0 * 1.52 * zoom
	var tree_h := 168.0 * zoom
	var pad := 3
	for ty in range(y0 - pad, y1 + pad + 1):
		for tx in range(x0 - pad, x1 + pad + 1):
			var tile := Vector2i(tx, ty)
			if found.has(tile) or not has_tree_at(map.sim, tile, floor_id):
				continue
			var base_scr: Vector2 = map._screen_pos(WorldPosition.from_meters(map.sim.region_id, float(tile.x) + 0.5, float(tile.y) + 0.5, floor_id))
			var tree_rect := Rect2(base_scr.x - tree_w * 0.5, base_scr.y - tree_h + 8.0 * zoom, tree_w, tree_h)
			if screen_box.intersects(tree_rect):
				found[tile] = true

	for t in found.keys():
		result.append(t as Vector2i)
	return result


static func designate_chop_rect(
	sim: WorldSimulation,
	scheduler: ColonyJobScheduler,
	min_tile: Vector2i,
	max_tile: Vector2i,
	floor_id: int = 0
) -> int:
	var x0 := mini(min_tile.x, max_tile.x)
	var x1 := maxi(min_tile.x, max_tile.x)
	var y0 := mini(min_tile.y, max_tile.y)
	var y1 := maxi(min_tile.y, max_tile.y)
	var created := 0
	for ty in range(y0, y1 + 1):
		for tx in range(x0, x1 + 1):
			var tile := Vector2i(tx, ty)
			if not has_tree_at(sim, tile, floor_id):
				continue
			if not scheduler.get_tickets_at_tile(tile).is_empty():
				continue
			var pos := WorldPosition.from_meters(sim.region_id, float(tx) + 0.5, float(ty) + 0.5, floor_id)
			scheduler.create_ticket(JobTicket.JobType.CHOP_TREE, pos, 2.0, {"tile": tile, "floor_id": floor_id})
			created += 1
	return created


static func queue_forestry_jobs(
	sim: WorldSimulation,
	zones: ZoneManager,
	scheduler: ColonyJobScheduler,
	floor_id: int = 0
) -> int:
	if sim == null or zones == null or scheduler == null:
		return 0
	var created := 0
	for tile: Vector2i in zones.get_tiles_of_type(ZoneManager.ZoneType.FORESTRY, floor_id):
		if not has_tree_at(sim, tile, floor_id):
			continue
		if not scheduler.get_tickets_at_tile(tile).is_empty():
			continue
		var pos := WorldPosition.from_meters(sim.region_id, float(tile.x) + 0.5, float(tile.y) + 0.5, floor_id)
		scheduler.create_ticket(JobTicket.JobType.CHOP_TREE, pos, 2.0, {"tile": tile, "floor_id": floor_id})
		created += 1
	return created


static func designate_deconstruct_rect(
	sim: WorldSimulation,
	blueprints: BlueprintManager,
	scheduler: ColonyJobScheduler,
	min_tile: Vector2i,
	max_tile: Vector2i,
	floor_id: int = 0
) -> int:
	var x0 := mini(min_tile.x, max_tile.x)
	var x1 := maxi(min_tile.x, max_tile.x)
	var y0 := mini(min_tile.y, max_tile.y)
	var y1 := maxi(min_tile.y, max_tile.y)
	var created := 0
	for ty in range(y0, y1 + 1):
		for tx in range(x0, x1 + 1):
			var tile := Vector2i(tx, ty)
			if blueprints.has_blueprint_at(sim.region_id, tile, floor_id):
				blueprints.cancel_blueprint(sim, tile, floor_id)
				scheduler.cancel_tickets_at_tile(tile)
				continue
			var st := sim.streamer.get_placed_structure(sim.region_id, tx, ty, floor_id)
			var tile_type := sim.streamer.get_tile_at(sim.region_id, tx, ty, floor_id)
			var is_destructible := not st.is_empty() or tile_type == ChunkData.TileType.WALL or tile_type == ChunkData.TileType.CRATE or tile_type == ChunkData.TileType.DOOR_CLOSED or tile_type == ChunkData.TileType.DOOR_OPEN
			if not is_destructible:
				continue
			if not scheduler.get_tickets_at_tile(tile).is_empty():
				continue
			var pos := WorldPosition.from_meters(sim.region_id, float(tx) + 0.5, float(ty) + 0.5, floor_id)
			scheduler.create_ticket(JobTicket.JobType.DECONSTRUCT, pos, 2.0, {"tile": tile, "floor_id": floor_id})
			created += 1
	return created


static func queue_missing_haul_jobs(
	sim: WorldSimulation,
	zones: ZoneManager,
	scheduler: ColonyJobScheduler
) -> int:
	if zones.get_tiles_of_type(ZoneManager.ZoneType.STOCKPILE).is_empty():
		return 0
	var reserved_items: Dictionary = {}
	for t in scheduler.tickets:
		if t.job_type == JobTicket.JobType.HAUL_ITEM and (t.status == JobTicket.Status.PENDING or t.status == JobTicket.Status.RESERVED or t.status == JobTicket.Status.IN_PROGRESS):
			reserved_items[String(t.payload.get("item_id", ""))] = true

	var created := 0
	for iid in sim.streamer.ground_items.keys():
		if reserved_items.has(iid):
			continue
		var item := sim.streamer.ground_items[iid] as Dictionary
		var floor_id := int(item.get("floor_id", 0))
		var tile := Vector2i(int(item.get("tile_x", 0)), int(item.get("tile_y", 0)))
		var itype: String = String(item.get("item_type", ""))
		if zones.get_zone_at(tile, floor_id) == ZoneManager.ZoneType.STOCKPILE and zones.is_item_allowed_at_stockpile(tile, itype, floor_id):
			continue
		var dest := zones.find_nearest_stockpile_tile(tile, sim, itype, floor_id)
		if dest.x == 2147483647:
			continue
		var tpos := (item["pos"] as WorldPosition).duplicate_pos()
		var ticket := scheduler.create_ticket(JobTicket.JobType.HAUL_ITEM, tpos, 0.3, {"item_id": iid, "floor_id": floor_id})
		ticket.destination_tile = dest
		created += 1
	return created


static func designate_rescue_survivor(
	sim: WorldSimulation,
	scheduler: ColonyJobScheduler,
	ent: Dictionary,
	floor_id: int = 0
) -> JobTicket:
	if sim == null or scheduler == null or ent.is_empty():
		return null
	var eid := String(ent.get("entity_id", ""))
	if eid == "" or bool(sim.streamer.get_entity_delta(eid).get("rescued", false)):
		return null
	var tx := int(ent.get("tile_x", 0))
	var ty := int(ent.get("tile_y", 0))
	var tile := Vector2i(tx, ty)
	for existing in scheduler.get_tickets_at_tile(tile):
		if existing.job_type == JobTicket.JobType.RESCUE_SURVIVOR and String(existing.payload.get("entity_id", "")) == eid:
			return existing
	var pos := WorldPosition.from_meters(sim.region_id, float(tx) + 0.5, float(ty) + 0.5, floor_id)
	return scheduler.create_ticket(
		JobTicket.JobType.RESCUE_SURVIVOR,
		pos,
		3.0,
		{"entity_id": eid, "survivor": ent.duplicate(true), "tile": tile, "floor_id": floor_id}
	)


static func queue_growing_jobs(
	sim: WorldSimulation,
	zones: ZoneManager,
	scheduler: ColonyJobScheduler
) -> int:
	if sim == null or zones == null or scheduler == null:
		return 0
	var created := 0
	for key in zones.tile_zones.keys():
		var entry := zones.tile_zones[key] as Dictionary
		if int(entry.get("zone_type", ZoneManager.ZoneType.NONE)) != ZoneManager.ZoneType.GROWING:
			continue
		var tile := entry["tile"] as Vector2i
		var floor_id := int(entry.get("floor_id", 0))
		var t := sim.streamer.get_tile_at(sim.region_id, tile.x, tile.y, floor_id)
		if t != ChunkData.TileType.GRASS or has_tree_at(sim, tile, floor_id) or sim.is_structure_blocking_tile(sim.region_id, tile.x, tile.y, floor_id):
			continue
		if not scheduler.get_tickets_at_tile(tile).is_empty():
			continue
		var crop := zones.tile_crops.get(key, {}) as Dictionary
		var pos := WorldPosition.from_meters(sim.region_id, float(tile.x) + 0.5, float(tile.y) + 0.5, floor_id)
		if crop.is_empty() or not bool(crop.get("planted", false)):
			scheduler.create_ticket(JobTicket.JobType.PLANT_CROP, pos, 1.8, {"tile": tile, "floor_id": floor_id})
			created += 1
		elif float(crop.get("growth", 0.0)) >= 1.0:
			scheduler.create_ticket(JobTicket.JobType.HARVEST_CROP, pos, 1.5, {"tile": tile, "floor_id": floor_id})
			created += 1
	return created


static func find_best_material_item(
	sim: WorldSimulation,
	zones: ZoneManager,
	origin_tile: Vector2i,
	mat_type: String,
	floor_id: int,
	check_reachable: bool = true
) -> Dictionary:
	var candidates: Array[Dictionary] = []
	for item in sim.streamer.ground_items.values():
		var d := item as Dictionary
		if String(d.get("item_type", "")) != mat_type or int(d.get("floor_id", 0)) != floor_id or int(d.get("count", 0)) <= 0:
			continue
		var itile := Vector2i(int(d.get("tile_x", 0)), int(d.get("tile_y", 0)))
		var dist := absi(itile.x - origin_tile.x) + absi(itile.y - origin_tile.y)
		var in_stock := zones.get_zone_at(itile, floor_id) == ZoneManager.ZoneType.STOCKPILE
		var score := dist + (0 if in_stock else 1000)
		candidates.append({"item": d, "tile": itile, "score": score})
	candidates.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return int(a["score"]) < int(b["score"]))
	for candidate in candidates:
		var tile := candidate["tile"] as Vector2i
		if not check_reachable or tile == origin_tile or not preload("res://src/colony/pawn/colony_navigation.gd").find_path_to_work_tile(sim, origin_tile, tile, true, floor_id).is_empty():
			return candidate["item"] as Dictionary
	return {}


static func queue_production_bill_jobs(
	sim: WorldSimulation,
	zones: ZoneManager,
	bills: ProductionBillManager,
	scheduler: ColonyJobScheduler
) -> int:
	if sim == null or bills == null or scheduler == null:
		return 0
	var active_bill_ids: Dictionary = {}
	for t: JobTicket in scheduler.tickets:
		if t.job_type == JobTicket.JobType.CRAFT_BILL and (t.status == JobTicket.Status.PENDING or t.status == JobTicket.Status.RESERVED or t.status == JobTicket.Status.IN_PROGRESS):
			active_bill_ids[String(t.payload.get("bill_id", ""))] = true

	var created: int = 0
	for i in range(bills.bills.size() - 1, -1, -1):
		var bill: Dictionary = bills.bills[i]
		var bid: String = String(bill.get("bill_id", ""))
		var tile: Vector2i = bill.get("station_tile", Vector2i.ZERO) as Vector2i
		var floor_id: int = int(bill.get("floor_id", 0))
		var st: Dictionary = sim.streamer.get_placed_structure(sim.region_id, tile.x, tile.y, floor_id)
		if st.is_empty():
			bills.bills.remove_at(i)
			continue
		if active_bill_ids.has(bid):
			continue
		if not bills.is_bill_active(bill, sim, zones):
			continue
		var rec: Dictionary = ProductionBillManager.get_recipe(String(bill.get("recipe_id", "")))
		if rec.is_empty():
			continue
		var pos: WorldPosition = WorldPosition.from_meters(sim.region_id, float(tile.x) + 0.5, float(tile.y) + 0.5, floor_id)
		var ticket: JobTicket = scheduler.create_ticket(
			JobTicket.JobType.CRAFT_BILL,
			pos,
			1.6,
			{
				"bill_id": bid,
				"recipe_id": String(bill.get("recipe_id", "")),
				"work_category": String(rec.get("work_category", "craft")),
				"tile": tile,
				"floor_id": floor_id,
			}
		)
		ticket.work_left_sec = float(rec.get("work_sec", 2.5))
		created += 1
	return created


static func queue_medical_jobs(
	sim: WorldSimulation,
	colonists: Array,
	scheduler: ColonyJobScheduler
) -> int:
	if sim == null or scheduler == null or colonists.is_empty():
		return 0
	var active_carry: Dictionary = {}
	var active_tend: Dictionary = {}
	for t: JobTicket in scheduler.tickets:
		if t.status == JobTicket.Status.COMPLETED or t.status == JobTicket.Status.CANCELLED:
			continue
		var pid: String = String(t.payload.get("patient_id", ""))
		if t.job_type == JobTicket.JobType.CARRY_TO_BED:
			active_carry[pid] = true
		elif t.job_type == JobTicket.JobType.TEND_PATIENT:
			active_tend[pid] = true

	var carried_ids: Dictionary = {}
	var occupied_beds: Dictionary = {}
	for c_raw in colonists:
		var c: ColonistPawn = c_raw as ColonistPawn
		if c == null:
			continue
		if c.carrying_pawn_id != "":
			carried_ids[c.carrying_pawn_id] = true
		if c.downed or c.state == ColonistPawn.State.SLEEPING:
			occupied_beds[c.get_tile_coords()] = true

	var created: int = 0
	for p_raw in colonists:
		var p: ColonistPawn = p_raw as ColonistPawn
		if p == null or carried_ids.has(p.pawn_id):
			continue
		var p_tile: Vector2i = p.get_tile_coords()
		var floor_id: int = p.pos.floor_id
		if p.downed and not active_carry.has(p.pawn_id):
			var st: Dictionary = sim.streamer.get_placed_structure(sim.region_id, p_tile.x, p_tile.y, floor_id)
			if String(st.get("id", "")) != "bed":
				var best_bed := Vector2i(2147483647, 2147483647)
				var best_dist: int = 999999999
				for s_raw in sim.streamer.placed_structures.values():
					var s: Dictionary = s_raw as Dictionary
					if String(s.get("id", "")) != "bed" or int(s.get("floor_id", 0)) != floor_id:
						continue
					var btile := Vector2i(int(s.get("tile_x", 0)), int(s.get("tile_y", 0)))
					if occupied_beds.has(btile):
						continue
					var d: int = absi(btile.x - p_tile.x) + absi(btile.y - p_tile.y)
					if d < best_dist:
						best_dist = d
						best_bed = btile
				if best_bed.x != 2147483647:
					occupied_beds[best_bed] = true
					var t_carry: JobTicket = scheduler.create_ticket(
						JobTicket.JobType.CARRY_TO_BED,
						p.pos.duplicate_pos(),
						3.2,
						{"patient_id": p.pawn_id, "bed_tile": best_bed, "tile": p_tile, "floor_id": floor_id, "leader": p.is_leader}
					)
					t_carry.destination_tile = best_bed
					created += 1

		if p.needs_medical_care() and not active_tend.has(p.pawn_id):
			var t_tend: JobTicket = scheduler.create_ticket(
				JobTicket.JobType.TEND_PATIENT,
				p.pos.duplicate_pos(),
				3.0,
				{"patient_id": p.pawn_id, "tile": p_tile, "floor_id": floor_id, "leader": p.is_leader}
			)
			t_tend.work_left_sec = 2.0
			created += 1
	return created


static func queue_power_and_research_jobs(
	sim: WorldSimulation,
	power_mgr: PowerResearchManager,
	scheduler: ColonyJobScheduler,
	colonists: Array = []
) -> int:
	if sim == null or power_mgr == null or scheduler == null:
		return 0
	var active_refuel: Dictionary = {}
	var has_active_research: bool = false
	for t: JobTicket in scheduler.tickets:
		if t.status == JobTicket.Status.COMPLETED or t.status == JobTicket.Status.CANCELLED:
			continue
		if t.job_type == JobTicket.JobType.REFUEL_GENERATOR:
			active_refuel[t.target_tile] = true
		elif t.job_type == JobTicket.JobType.RESEARCH:
			has_active_research = true

	var created: int = 0
	var wb_tile := Vector2i(2147483647, 2147483647)
	var wb_floor: int = 0
	for st_raw in sim.streamer.placed_structures.values():
		var st: Dictionary = st_raw as Dictionary
		var sid: String = String(st.get("id", ""))
		var tile := Vector2i(int(st.get("tile_x", 0)), int(st.get("tile_y", 0)))
		var floor_id: int = int(st.get("floor_id", 0))
		if sid == "generator" and float(st.get("fuel_sec", 0.0)) < 30.0 and not active_refuel.has(tile):
			var gpos: WorldPosition = WorldPosition.from_meters(sim.region_id, float(tile.x) + 0.5, float(tile.y) + 0.5, floor_id)
			var rt: JobTicket = scheduler.create_ticket(JobTicket.JobType.REFUEL_GENERATOR, gpos, 2.2, {"tile": tile, "floor_id": floor_id})
			rt.work_left_sec = 1.5
			created += 1
		elif sid == "workbench" and wb_tile.x == 2147483647:
			wb_tile = tile
			wb_floor = floor_id

	if not has_active_research and wb_tile.x != 2147483647 and power_mgr.active_research_id != "" and not power_mgr.is_tech_unlocked(power_mgr.active_research_id):
		if colonists.is_empty() or bool(power_mgr.can_research_tech(power_mgr.active_research_id, colonists).get("ok", true)):
			var wpos: WorldPosition = WorldPosition.from_meters(sim.region_id, float(wb_tile.x) + 0.5, float(wb_tile.y) + 0.5, wb_floor)
			var res_t: JobTicket = scheduler.create_ticket(JobTicket.JobType.RESEARCH, wpos, 0.9, {"tile": wb_tile, "floor_id": wb_floor})
			res_t.work_left_sec = 5.0
			created += 1
	return created


static func designate_salvage_vehicle(
	sim: WorldSimulation,
	scheduler: ColonyJobScheduler,
	veh: Dictionary,
	floor_id: int = 0
) -> JobTicket:
	if sim == null or scheduler == null or veh.is_empty():
		return null
	var vid: String = String(veh.get("vehicle_id", ""))
	if vid == "" or bool(sim.streamer.get_entity_delta("veh:" + vid).get("salvaged", false)):
		return null
	for t: JobTicket in scheduler.tickets:
		if t.job_type == JobTicket.JobType.SALVAGE_VEHICLE and String(t.payload.get("vehicle_id", "")) == vid and t.status != JobTicket.Status.COMPLETED and t.status != JobTicket.Status.CANCELLED:
			return t
	var vtile: Vector2i = veh.get("tile", Vector2i.ZERO) as Vector2i
	var pos := WorldPosition.from_meters(sim.region_id, float(vtile.x) + 0.5, float(vtile.y) + 0.5, floor_id)
	var ticket := scheduler.create_ticket(
		JobTicket.JobType.SALVAGE_VEHICLE,
		pos,
		2.0,
		{"vehicle_id": vid, "tex_id": String(veh.get("tex_id", "car_tan")), "tile": vtile, "floor_id": floor_id}
	)
	ticket.work_left_sec = 3.0
	return ticket


static func designate_scavenge_building(
	sim: WorldSimulation,
	scheduler: ColonyJobScheduler,
	building_ent: Dictionary,
	work_tile: Vector2i,
	floor_id: int = 0
) -> JobTicket:
	if sim == null or scheduler == null or building_ent.is_empty():
		return null
	var bid: String = String(building_ent.get("entity_id", building_ent.get("id", "")))
	if bid == "" or bool(sim.streamer.get_entity_delta("bldg:" + bid).get("looted", false)):
		return null
	for t: JobTicket in scheduler.tickets:
		if t.job_type == JobTicket.JobType.SCAVENGE_BUILDING and String(t.payload.get("building_id", "")) == bid and t.status != JobTicket.Status.COMPLETED and t.status != JobTicket.Status.CANCELLED:
			return t
	var poi_role: String = String(building_ent.get("poi_role", (building_ent.get("meta", {}) as Dictionary).get("poi_role", "residential")))
	if poi_role == "":
		poi_role = "residential"
	var pos := WorldPosition.from_meters(sim.region_id, float(work_tile.x) + 0.5, float(work_tile.y) + 0.5, floor_id)
	var ticket := scheduler.create_ticket(
		JobTicket.JobType.SCAVENGE_BUILDING,
		pos,
		1.8,
		{
			"building_id": bid,
			"poi_role": poi_role,
			"name": String(building_ent.get("name", "")),
			"tile": work_tile,
			"floor_id": floor_id,
		}
	)
	ticket.work_left_sec = 3.2
	return ticket
