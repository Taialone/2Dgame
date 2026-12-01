class_name FactionExpeditionManager
extends RefCounted
## Manages neighboring survivor factions, trading, away-from-base expeditions,
## and physical road POI loot caravans.

const Navigation = preload("res://src/colony/pawn/colony_navigation.gd")
const Exploration = preload("res://src/colony/director/colony_exploration.gd")
const VehicleRenderer = preload("res://src/world/render/world_vehicle_renderer.gd")

const MISSION_CATALOG: Dictionary = {
	"medical_run": {
		"id": "medical_run",
		"label": "Medical Run (2 Pawns)",
		"faction_id": "tram_yte_thu_duc",
		"required_pawns": 2,
		"duration_sec": 45.0,
		"rewards": {"medkit": 4, "food": 4},
		"risk_hp": 8,
	},
	"supply_scavenge": {
		"id": "supply_scavenge",
		"label": "Scavenge Depot (1 Pawn)",
		"faction_id": "xuong_co_khi",
		"required_pawns": 1,
		"duration_sec": 35.0,
		"rewards": {"wood": 12, "scrap": 10},
		"risk_hp": 6,
	},
	"trade_caravan": {
		"id": "trade_caravan",
		"label": "Trade Caravan (1 Pawn)",
		"faction_id": "cho_nong_san",
		"required_pawns": 1,
		"duration_sec": 30.0,
		"rewards": {"meal": 6, "medkit": 2},
		"risk_hp": 0,
	},
}

var factions: Dictionary = {}
var active_expeditions: Array[Dictionary] = []
var _next_exp_seq: int = 1
var active_caravans: Array[Dictionary] = []
var _next_caravan_seq: int = 1


func _init() -> void:
	reset()


func reset() -> void:
	factions = {
		"tram_yte_thu_duc": {"id": "tram_yte_thu_duc", "name": "Red Cross Field Clinic", "relation": 25, "specialty": "medkit"},
		"cho_nong_san": {"id": "cho_nong_san", "name": "Harvest Exchange", "relation": 15, "specialty": "food"},
		"xuong_co_khi": {"id": "xuong_co_khi", "name": "Ironworks Salvage", "relation": 10, "specialty": "scrap"},
		"ironjaw_raiders": {"id": "ironjaw_raiders", "name": "Ironjaw Raiders", "relation": -60, "hostile": true, "specialty": "ammo"},
	}
	active_expeditions.clear()
	_next_exp_seq = 1
	active_caravans.clear()
	_next_caravan_seq = 1


func get_available_defenders(colonists: Array) -> Array[ColonistPawn]:
	var avail: Array[ColonistPawn] = []
	for p_raw in colonists:
		var p: ColonistPawn = p_raw as ColonistPawn
		if p != null and not p.downed and not p.on_expedition:
			avail.append(p)
	return avail


func trade_with_faction(
	faction_id: String,
	give_item: String,
	give_count: int,
	get_item: String,
	get_count: int,
	sim: WorldSimulation,
	drop_tile: Vector2i,
	floor_id: int = 0
) -> Dictionary:
	if sim == null or not factions.has(faction_id) or give_count <= 0 or get_count <= 0:
		return {"ok": false, "event_msg": "Invalid trade parameters"}
	var ledger: Dictionary = sim.get_colony_resource_ledger().get("stockpile", {}) as Dictionary
	if int(ledger.get(give_item, 0)) < give_count:
		return {"ok": false, "event_msg": "Not enough %s in stockpile to trade (need %d)" % [give_item, give_count]}

	sim.consume_colony_item(give_item, give_count)

	sim.spawn_ground_item(get_item, get_count, drop_tile, floor_id)
	var fac: Dictionary = factions[faction_id] as Dictionary
	fac["relation"] = clampi(int(fac.get("relation", 0)) + 5, -100, 100)
	return {
		"ok": true,
		"event_msg": "Traded %d %s -> %d %s with %s" % [give_count, give_item, get_count, get_item, String(fac.get("name", faction_id))],
	}


func start_expedition(
	mission_id: String,
	chosen_pawns: Array,
	return_tile: Vector2i,
	floor_id: int = 0,
	scheduler: ColonyJobScheduler = null
) -> Dictionary:
	if not MISSION_CATALOG.has(mission_id):
		return {"ok": false, "event_msg": "Unknown mission"}
	var mission: Dictionary = MISSION_CATALOG[mission_id] as Dictionary
	var req: int = int(mission.get("required_pawns", 1))
	var valid: Array[ColonistPawn] = []
	for p_raw in chosen_pawns:
		var p: ColonistPawn = p_raw as ColonistPawn
		if p != null and not p.downed and not p.on_expedition:
			valid.append(p)
			if valid.size() >= req:
				break
	if valid.size() < req:
		return {"ok": false, "event_msg": "Need %d healthy colonists for %s" % [req, String(mission.get("label", mission_id))]}

	var eid: String = "exp_%04d" % _next_exp_seq
	_next_exp_seq += 1
	var pids: Array[String] = []
	for p: ColonistPawn in valid:
		if scheduler != null and p.current_job_id != "":
			var t: JobTicket = scheduler.get_ticket(p.current_job_id)
			if t != null:
				t.release_reservation()
			p.current_job_id = ""
		p.clear_navigation()
		p.is_drafted = false
		p.is_selected = false
		p.on_expedition = true
		p.expedition_id = eid
		pids.append(p.pawn_id)

	var exp_rec: Dictionary = {
		"expedition_id": eid,
		"mission_id": mission_id,
		"faction_id": String(mission.get("faction_id", "")),
		"pawn_ids": pids,
		"remaining_sec": float(mission.get("duration_sec", 30.0)),
		"return_tile": return_tile,
		"floor_id": floor_id,
		"rewards": (mission.get("rewards", {}) as Dictionary).duplicate(true),
		"risk_hp": int(mission.get("risk_hp", 0)),
	}
	active_expeditions.append(exp_rec)
	return {
		"ok": true,
		"expedition_id": eid,
		"event_msg": "Dispatched %d colonist(s) on %s" % [pids.size(), String(mission.get("label", mission_id))],
	}


func step_expeditions(dt: float, sim: WorldSimulation, colonists: Array) -> Dictionary:
	if active_expeditions.is_empty():
		return {"completed": false, "event_msg": ""}
	var completed_any: bool = false
	var last_msg: String = ""
	for i in range(active_expeditions.size() - 1, -1, -1):
		var exp_rec: Dictionary = active_expeditions[i]
		var rem: float = float(exp_rec.get("remaining_sec", 0.0)) - dt
		exp_rec["remaining_sec"] = rem
		if rem > 0.0:
			continue

		var ret_tile: Vector2i = exp_rec.get("return_tile", Vector2i.ZERO) as Vector2i
		var floor_id: int = int(exp_rec.get("floor_id", 0))
		var risk_hp: int = int(exp_rec.get("risk_hp", 0))
		var pids: Array = exp_rec.get("pawn_ids", []) as Array
		for p_raw in colonists:
			var p: ColonistPawn = p_raw as ColonistPawn
			if p != null and p.pawn_id in pids:
				p.on_expedition = false
				p.expedition_id = ""
				if sim != null:
					p.pos = WorldPosition.from_meters(sim.region_id, float(ret_tile.x) + 0.5, float(ret_tile.y) + 0.5, floor_id)
				if risk_hp > 0:
					p.take_damage(risk_hp)

		if sim != null:
			var rewards: Dictionary = exp_rec.get("rewards", {}) as Dictionary
			for item_type: String in rewards.keys():
				sim.spawn_ground_item(item_type, int(rewards[item_type]), ret_tile, floor_id)

		var fid: String = String(exp_rec.get("faction_id", ""))
		if factions.has(fid):
			var fac: Dictionary = factions[fid] as Dictionary
			fac["relation"] = clampi(int(fac.get("relation", 0)) + 10, -100, 100)

		var mlabel: String = String((MISSION_CATALOG.get(String(exp_rec.get("mission_id", "")), {}) as Dictionary).get("label", "Expedition"))
		last_msg = "%s returned with supplies!" % mlabel
		completed_any = true
		active_expeditions.remove_at(i)

	return {"completed": completed_any, "event_msg": last_msg}


func to_dict() -> Dictionary:
	var ser_exp: Array[Dictionary] = []
	for exp_rec: Dictionary in active_expeditions:
		var rt: Vector2i = exp_rec.get("return_tile", Vector2i.ZERO) as Vector2i
		ser_exp.append({
			"expedition_id": String(exp_rec.get("expedition_id", "")),
			"mission_id": String(exp_rec.get("mission_id", "")),
			"faction_id": String(exp_rec.get("faction_id", "")),
			"pawn_ids": (exp_rec.get("pawn_ids", []) as Array).duplicate(),
			"remaining_sec": float(exp_rec.get("remaining_sec", 0.0)),
			"tile_x": rt.x,
			"tile_y": rt.y,
			"floor_id": int(exp_rec.get("floor_id", 0)),
			"rewards": (exp_rec.get("rewards", {}) as Dictionary).duplicate(true),
			"risk_hp": int(exp_rec.get("risk_hp", 0)),
		})
	return {
		"factions": factions.duplicate(true),
		"active_expeditions": ser_exp,
		"next_exp_seq": _next_exp_seq,
		"active_caravans": _serialize_caravans(),
		"next_caravan_seq": _next_caravan_seq,
	}


func from_dict(data: Dictionary) -> void:
	reset()
	if data.has("factions") and data["factions"] is Dictionary:
		factions = (data["factions"] as Dictionary).duplicate(true)
	_next_exp_seq = int(data.get("next_exp_seq", 1))
	for raw_e in data.get("active_expeditions", []):
		var d: Dictionary = raw_e as Dictionary
		if d.is_empty():
			continue
		active_expeditions.append({
			"expedition_id": String(d.get("expedition_id", "")),
			"mission_id": String(d.get("mission_id", "")),
			"faction_id": String(d.get("faction_id", "")),
			"pawn_ids": (d.get("pawn_ids", []) as Array).duplicate(),
			"remaining_sec": float(d.get("remaining_sec", 0.0)),
			"return_tile": Vector2i(int(d.get("tile_x", 0)), int(d.get("tile_y", 0))),
			"floor_id": int(d.get("floor_id", 0)),
			"rewards": (d.get("rewards", {}) as Dictionary).duplicate(true),
			"risk_hp": int(d.get("risk_hp", 0)),
		})
	_next_caravan_seq = int(data.get("next_caravan_seq", 1))
	for raw_c in data.get("active_caravans", []):
		var c: Dictionary = raw_c as Dictionary
		if c.is_empty():
			continue
		active_caravans.append({
			"caravan_id": String(c.get("caravan_id", "")),
			"building_id": String(c.get("building_id", "")),
			"poi_name": String(c.get("poi_name", "")),
			"poi_role": String(c.get("poi_role", "residential")),
			"target_tile": Vector2i(int(c.get("tx", 0)), int(c.get("ty", 0))),
			"base_tile": Vector2i(int(c.get("bx", 0)), int(c.get("by", 0))),
			"bounds": Rect2i(int(c.get("rx", 0)), int(c.get("ry", 0)), int(c.get("rw", 1)), int(c.get("rh", 1))),
			"floor_id": int(c.get("floor_id", 0)),
			"pawn_ids": (c.get("pawn_ids", []) as Array).duplicate(),
			"phase": String(c.get("phase", "outbound")),
			"loot_timer": float(c.get("loot_timer", 3.0)),
			"uses_vehicle": bool(c.get("uses_vehicle", false)),
			"guard_spawned": bool(c.get("guard_spawned", false)),
			"cargo": (c.get("cargo", {}) as Dictionary).duplicate(true),
		})


func _serialize_caravans() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for c: Dictionary in active_caravans:
		var tt: Vector2i = c.get("target_tile", Vector2i.ZERO) as Vector2i
		var bt: Vector2i = c.get("base_tile", Vector2i.ZERO) as Vector2i
		var br: Rect2i = c.get("bounds", Rect2i()) as Rect2i
		out.append({
			"caravan_id": String(c.get("caravan_id", "")),
			"building_id": String(c.get("building_id", "")),
			"poi_name": String(c.get("poi_name", "")),
			"poi_role": String(c.get("poi_role", "residential")),
			"tx": tt.x,
			"ty": tt.y,
			"bx": bt.x,
			"by": bt.y,
			"rx": br.position.x,
			"ry": br.position.y,
			"rw": br.size.x,
			"rh": br.size.y,
			"floor_id": int(c.get("floor_id", 0)),
			"pawn_ids": (c.get("pawn_ids", []) as Array).duplicate(),
			"phase": String(c.get("phase", "outbound")),
			"loot_timer": float(c.get("loot_timer", 3.0)),
			"uses_vehicle": bool(c.get("uses_vehicle", false)),
			"guard_spawned": bool(c.get("guard_spawned", false)),
			"cargo": (c.get("cargo", {}) as Dictionary).duplicate(true),
		})
	return out


func _path_to_poi_or_waypoint(sim: WorldSimulation, start_tile: Vector2i, dest_tile: Vector2i, floor_id: int) -> Dictionary:
	var direct_dist := Vector2(start_tile).distance_to(Vector2(dest_tile))
	if direct_dist <= 48.0:
		var adj_path := Navigation.find_path_to_work_tile(sim, start_tile, dest_tile, true, floor_id)
		if not adj_path.is_empty():
			return {"dest": adj_path.back(), "path": adj_path}
		# Fallback spiral preferring road tiles around POI
		var best_road := Vector2i(2147483647, 2147483647)
		var best_any := Vector2i(2147483647, 2147483647)
		var best_road_path: Array[Vector2i] = []
		var best_any_path: Array[Vector2i] = []
		for r in range(1, 7):
			for oy in range(-r, r + 1):
				for ox in range(-r, r + 1):
					if absi(ox) != r and absi(oy) != r:
						continue
					var cand := dest_tile + Vector2i(ox, oy)
					if not sim.is_tile_walkable(cand.x, cand.y, floor_id):
						continue
					var cand_path := Navigation.find_path(sim, start_tile, cand, floor_id)
					if cand_path.is_empty():
						continue
					var t := sim.streamer.get_tile_at(sim.region_id, cand.x, cand.y, floor_id)
					if t == ChunkData.TileType.ROAD or t == ChunkData.TileType.BRIDGE:
						best_road = cand
						best_road_path = cand_path
						break
					if best_any.x == 2147483647:
						best_any = cand
						best_any_path = cand_path
				if best_road.x != 2147483647:
					break
			if best_road.x != 2147483647:
				break
		if best_road.x != 2147483647:
			return {"dest": best_road, "path": best_road_path}
		if best_any.x != 2147483647:
			return {"dest": best_any, "path": best_any_path}

	var dir := Vector2(dest_tile - start_tile)
	if dir.length_squared() <= 0.0001:
		return {}
	dir = dir.normalized()
	for d_m: float in [minf(direct_dist, 24.0), 18.0, 12.0, 6.0]:
		if d_m < 1.5:
			continue
		var base_t := start_tile + Vector2i(roundi(dir.x * d_m), roundi(dir.y * d_m))
		for r in range(0, 5):
			for oy in range(-r, r + 1):
				for ox in range(-r, r + 1):
					if r > 0 and absi(ox) != r and absi(oy) != r:
						continue
					var cand := base_t + Vector2i(ox, oy)
					if not sim.is_tile_walkable(cand.x, cand.y, floor_id):
						continue
					var p := Navigation.find_path(sim, start_tile, cand, floor_id)
					if not p.is_empty():
						return {"dest": cand, "path": p}
	return {}


func _assign_caravan_pawn_path(p: ColonistPawn, sim: WorldSimulation, dest_tile: Vector2i, floor_id: int) -> bool:
	var p_start := p.get_tile_coords()
	if Vector2(p_start).distance_to(Vector2(dest_tile)) <= 1.5:
		p.clear_navigation()
		return true
	var wp := _path_to_poi_or_waypoint(sim, p_start, dest_tile, floor_id)
	if wp.is_empty():
		return false
	var path: Array[Vector2i] = wp["path"] as Array[Vector2i]
	var step_dest: Vector2i = wp["dest"] as Vector2i
	p.clear_navigation()
	p.nav_path_tiles = path.slice(Navigation.steering_index(sim, p.pos, path))
	p.target_world_pos = WorldPosition.new(sim.region_id, step_dest.x * 1000 + 500, step_dest.y * 1000 + 500, floor_id)
	p.state = ColonistPawn.State.MOVING
	return true


func start_poi_caravan(
	poi: Dictionary,
	squad: Array,
	base_tile: Vector2i,
	floor_id: int,
	sim: WorldSimulation,
	scheduler: ColonyJobScheduler = null,
	_exploration: Exploration = null,
	use_vehicle: bool = true
) -> Dictionary:
	if sim == null or sim.streamer == null or poi.is_empty():
		return {"ok": false, "event_msg": "Invalid POI or simulation."}
	var bid: String = String(poi.get("building_id", ""))
	if bid == "" or bool(sim.streamer.get_entity_delta("bldg:" + bid).get("looted", false)):
		return {"ok": false, "event_msg": "POI is already looted or invalid."}

	var busy_pids: Dictionary = {}
	for c_raw: Dictionary in active_caravans:
		for pid_var in c_raw.get("pawn_ids", []):
			busy_pids[String(pid_var)] = true

	var chosen: Array[ColonistPawn] = []
	for p_raw in squad:
		var p: ColonistPawn = p_raw as ColonistPawn
		if p == null or p.downed or p.on_expedition or p.is_prisoner or busy_pids.has(p.pawn_id):
			continue
		chosen.append(p)
		if chosen.size() >= 4:
			break
	if chosen.is_empty():
		return {"ok": false, "event_msg": "No available colonists for POI caravan."}

	var cid: String = "caravan_%04d" % _next_caravan_seq
	_next_caravan_seq += 1
	var allow_veh: bool = use_vehicle and VehicleRenderer.VEHICLES_ENABLED
	var fueled: bool = false
	if allow_veh:
		var ledger_sp: Dictionary = sim.get_colony_resource_ledger().get("stockpile", {}) as Dictionary
		if int(ledger_sp.get("fuel", 0)) >= 2 and sim.consume_colony_item("fuel", 2) >= 2:
			fueled = true

	var target_tile: Vector2i = poi.get("tile", Vector2i.ZERO) as Vector2i
	var pids: Array[String] = []
	for p: ColonistPawn in chosen:
		if scheduler != null and p.current_job_id != "":
			var old_t: JobTicket = scheduler.get_ticket(p.current_job_id)
			if old_t != null:
				old_t.release_reservation()
			p.current_job_id = ""
		p.active_need_goal = ""
		p.set_meta("in_caravan", cid)
		if fueled and not p.is_mounted():
			p.mounted_vehicle_id = cid + "_" + p.pawn_id
			p.mounted_vehicle_tex = "car_tan"
			p.mounted_vehicle_flip = false
		_assign_caravan_pawn_path(p, sim, target_tile, floor_id)
		pids.append(p.pawn_id)

	var rec: Dictionary = {
		"caravan_id": cid,
		"building_id": bid,
		"poi_name": String(poi.get("name", "POI")),
		"poi_role": String(poi.get("poi_role", "residential")),
		"target_tile": target_tile,
		"base_tile": base_tile,
		"bounds": poi.get("bounds", Rect2i(target_tile, Vector2i(4, 4))) as Rect2i,
		"floor_id": floor_id,
		"pawn_ids": pids,
		"phase": "outbound",
		"loot_timer": 3.0,
		"uses_vehicle": fueled or chosen[0].is_mounted(),
		"guard_spawned": false,
		"cargo": {},
	}
	active_caravans.append(rec)
	var mode_str: String = "by Vehicle" if bool(rec["uses_vehicle"]) else "on Foot"
	return {
		"ok": true,
		"caravan_id": cid,
		"uses_vehicle": bool(rec["uses_vehicle"]),
		"event_msg": "Caravan (%d colonists, %s) heading to %s" % [pids.size(), mode_str, String(rec["poi_name"])],
	}


func _is_near_poi(ppos: WorldPosition, target_tile: Vector2i, bounds: Rect2i) -> bool:
	var tpos := WorldPosition.from_meters(ppos.region_id, float(target_tile.x) + 0.5, float(target_tile.y) + 0.5, ppos.floor_id)
	if ppos.distance_meters_to(tpos) <= 4.0:
		return true
	if bounds.size.x > 0 and bounds.size.y > 0:
		var pm := Vector2(float(ppos.east_mm) / 1000.0, float(ppos.north_mm) / 1000.0)
		var expanded := Rect2(Vector2(bounds.position) - Vector2(2.5, 2.5), Vector2(bounds.size) + Vector2(5.0, 5.0))
		return expanded.has_point(pm)
	return false


func step_caravans(
	dt: float,
	sim: WorldSimulation,
	colonists: Array,
	exploration: Exploration = null,
	power_mgr: PowerResearchManager = null,
	zombie_mgr: WorldZombieManager = null
) -> Array[String]:
	var events: Array[String] = []
	if active_caravans.is_empty() or sim == null:
		return events

	var pawn_by_id: Dictionary = {}
	for p_raw in colonists:
		var p: ColonistPawn = p_raw as ColonistPawn
		if p != null:
			pawn_by_id[p.pawn_id] = p

	for i in range(active_caravans.size() - 1, -1, -1):
		var c: Dictionary = active_caravans[i]
		var pids: Array = c.get("pawn_ids", []) as Array
		var squad: Array[ColonistPawn] = []
		for pid_var in pids:
			var sp := pawn_by_id.get(String(pid_var), null) as ColonistPawn
			if sp != null and sp.hp > 0 and not sp.downed:
				squad.append(sp)
		if squad.is_empty():
			for pid_var2 in pids:
				var dp := pawn_by_id.get(String(pid_var2), null) as ColonistPawn
				if dp != null:
					dp.remove_meta("in_caravan")
					if dp.mounted_vehicle_id.begins_with("caravan_"):
						dp.clear_mount()
			active_caravans.remove_at(i)
			continue

		var lead: ColonistPawn = squad[0]
		var floor_id: int = int(c.get("floor_id", 0))
		var target_tile: Vector2i = c.get("target_tile", Vector2i.ZERO) as Vector2i
		var base_tile: Vector2i = c.get("base_tile", Vector2i.ZERO) as Vector2i
		var bounds: Rect2i = c.get("bounds", Rect2i()) as Rect2i
		var poi_id: String = String(c.get("building_id", ""))
		var poi_role: String = String(c.get("poi_role", "residential"))
		var phase: String = String(c.get("phase", "outbound"))

		if phase == "outbound":
			var arrived := false
			for sp: ColonistPawn in squad:
				if _is_near_poi(sp.pos, target_tile, bounds):
					arrived = true
					break
			if arrived:
				for sp: ColonistPawn in squad:
					sp.clear_navigation()
				c["phase"] = "looting"
				if poi_role == "security" and not bool(c.get("guard_spawned", false)) and zombie_mgr != null:
					c["guard_spawned"] = true
					var g_tile := target_tile + Vector2i(3, 0)
					if not sim.is_tile_walkable(g_tile.x, g_tile.y, floor_id):
						g_tile = lead.get_tile_coords() + Vector2i(2, 0)
					for gi in 2:
						zombie_mgr.zombies.append({
							"id": "poi_guard_%s_%d" % [poi_id, gi],
							"chunk_id": "poi_guard",
							"pos": WorldPosition.from_meters(sim.region_id, float(g_tile.x + gi) + 0.5, float(g_tile.y) + 0.5, floor_id),
							"hp": 55,
							"max_hp": 55,
							"damage": 14,
							"state": "chase",
							"speed_mps": 1.6,
							"attack_cooldown": 0.0,
							"door_hit_accum": 0.0,
							"home_pos": lead.pos.duplicate_pos(),
							"patrol_dir": Vector2(1.0, 0.0),
							"patrol_timer": 0.0,
							"wander_dir": Vector2(1.0, 0.0),
							"wander_timer": 1.2,
							"hit_cd": 0.0,
							"variant": 0,
							"facing": Vector2(1.0, 0.0),
						})
					events.append("Alert: Armed zombies guarding %s!" % String(c.get("poi_name", "POI")))
			else:
				for sp: ColonistPawn in squad:
					if sp.nav_path_tiles.is_empty():
						_assign_caravan_pawn_path(sp, sim, target_tile, floor_id)
		elif phase == "looting":
			var lt: float = float(c.get("loot_timer", 3.0)) - dt
			c["loot_timer"] = lt
			if lt <= 0.0:
				sim.streamer.set_entity_delta("bldg:" + poi_id, {"looted": true})
				if exploration != null:
					exploration.mark_poi_looted(poi_id)
				var loot: Dictionary = Exploration.get_poi_loot_table(poi_role, poi_id.hash())
				c["cargo"] = loot
				if poi_role == "education" and power_mgr != null:
					power_mgr.add_research_points(15.0, colonists)
				c["phase"] = "returning"
				for sp: ColonistPawn in squad:
					_assign_caravan_pawn_path(sp, sim, base_tile, floor_id)
				events.append("Caravan looted %s, returning to base" % String(c.get("poi_name", "POI")))
		elif phase == "returning":
			var base_wpos := WorldPosition.from_meters(sim.region_id, float(base_tile.x) + 0.5, float(base_tile.y) + 0.5, floor_id)
			var home := false
			for sp: ColonistPawn in squad:
				if sp.pos.distance_meters_to(base_wpos) <= 3.0:
					home = true
					break
			if home:
				var cargo: Dictionary = c.get("cargo", {}) as Dictionary
				sim.spawn_modern_loot(cargo, base_tile, floor_id)
				for pid_var3 in pids:
					var sp3 := pawn_by_id.get(String(pid_var3), null) as ColonistPawn
					if sp3 != null:
						sp3.remove_meta("in_caravan")
						sp3.clear_navigation()
						sp3.state = ColonistPawn.State.IDLE
						if sp3.mounted_vehicle_id.begins_with("caravan_"):
							sp3.clear_mount()
				active_caravans.remove_at(i)
				events.append("Caravan returned from %s with supplies!" % String(c.get("poi_name", "POI")))
			else:
				for sp: ColonistPawn in squad:
					if sp.nav_path_tiles.is_empty():
						_assign_caravan_pawn_path(sp, sim, base_tile, floor_id)

	if exploration != null:
		exploration.refresh_visibility(sim, colonists)
	return events
