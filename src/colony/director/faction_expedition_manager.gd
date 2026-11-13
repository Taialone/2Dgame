class_name FactionExpeditionManager
extends RefCounted
## Manages neighboring survivor factions, trading, and away-from-base expeditions
## where dispatching colonists temporarily reduces base defenders until they return.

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


func _init() -> void:
	reset()


func reset() -> void:
	factions = {
		"tram_yte_thu_duc": {"id": "tram_yte_thu_duc", "name": "Tram Y Te Thu Duc", "relation": 25, "specialty": "medkit"},
		"cho_nong_san": {"id": "cho_nong_san", "name": "Cho Nong San DHQG", "relation": 15, "specialty": "food"},
		"xuong_co_khi": {"id": "xuong_co_khi", "name": "Xuong Co Khi", "relation": 10, "specialty": "scrap"},
	}
	active_expeditions.clear()
	_next_exp_seq = 1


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
	var ledger: Dictionary = sim.get_colony_resource_ledger().get("total", {}) as Dictionary
	if int(ledger.get(give_item, 0)) < give_count:
		return {"ok": false, "event_msg": "Not enough %s to trade (need %d)" % [give_item, give_count]}

	var remaining: int = give_count
	for iid: String in sim.streamer.ground_items.keys():
		if remaining <= 0:
			break
		var item: Dictionary = sim.streamer.ground_items[iid] as Dictionary
		if String(item.get("item_type", "")) == give_item:
			remaining -= sim.consume_ground_item(iid, remaining)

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
