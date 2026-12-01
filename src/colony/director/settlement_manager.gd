class_name SettlementManager
extends RefCounted
## Manages physical survivor settlements & raider camps on the world map (140m-320m around start).

const Generator = preload("res://src/world/gameplay/settlement_generator.gd")
const RoleDirector = preload("res://src/colony/jobs/colony_role_director.gd")
const Leadership = preload("res://src/colony/pawn/colony_leadership.gd")

var settlements: Dictionary = {} # id -> Dictionary
var wandering_trader_active: bool = false
var wandering_trader_timer: float = 0.0
var _event_accum_sec: float = 0.0


func reset() -> void:
	settlements.clear()
	wandering_trader_active = false
	wandering_trader_timer = 0.0
	_event_accum_sec = 0.0


func ensure_settlements_around(origin_tile: Vector2i, factions_mgr: FactionExpeditionManager = null) -> void:
	if settlements.size() >= 4:
		return
	var specs: Array[Dictionary] = [
		{
			"id": "tram_yte_thu_duc",
			"name": "Red Cross Field Clinic",
			"offset": Vector2i(150, -90),
			"hostile": false,
			"color_hex": "5cd68d",
			"give_item": "wood",
			"give_count": 3,
			"get_item": "medicine",
			"get_count": 1,
			"recruit_prof": "medic",
			"recruit_cost_food": 5,
			"quest_item": "wood",
			"quest_count": 10,
			"quest_reward": "medkit",
			"quest_reward_count": 3,
		},
		{
			"id": "cho_nong_san",
			"name": "Harvest Exchange",
			"offset": Vector2i(-170, -110),
			"hostile": false,
			"color_hex": "e6c35c",
			"give_item": "scrap",
			"give_count": 2,
			"get_item": "food",
			"get_count": 3,
			"recruit_prof": "gatherer",
			"recruit_cost_food": 4,
			"quest_item": "wood",
			"quest_count": 12,
			"quest_reward": "meal",
			"quest_reward_count": 6,
		},
		{
			"id": "xuong_co_khi",
			"name": "Ironworks Salvage",
			"offset": Vector2i(210, 140),
			"hostile": false,
			"color_hex": "66b3ff",
			"give_item": "wood",
			"give_count": 4,
			"get_item": "ammo",
			"get_count": 6,
			"recruit_prof": "engineer",
			"recruit_cost_food": 6,
			"quest_item": "scrap",
			"quest_count": 8,
			"quest_reward": "components",
			"quest_reward_count": 4,
		},
		{
			"id": "ironjaw_raiders",
			"name": "Ironjaw Raiders",
			"offset": Vector2i(-240, 180),
			"hostile": true,
			"color_hex": "e85c4a",
			"give_item": "",
			"give_count": 0,
			"get_item": "",
			"get_count": 0,
			"recruit_prof": "soldier",
			"recruit_cost_food": 0,
			"quest_item": "",
			"quest_count": 0,
			"quest_reward": "",
			"quest_reward_count": 0,
		},
	]
	for sp: Dictionary in specs:
		var sid := String(sp["id"])
		if settlements.has(sid):
			continue
		var center := origin_tile + (sp["offset"] as Vector2i)
		var fname := String(sp["name"])
		if factions_mgr != null and factions_mgr.factions.has(sid):
			fname = String((factions_mgr.factions[sid] as Dictionary).get("name", fname))
		settlements[sid] = {
			"id": sid,
			"name": fname,
			"center_tile": center,
			"trader_tile": center + Vector2i(0, 1),
			"radius_m": 7,
			"hostile": bool(sp["hostile"]),
			"raided": false,
			"stamped": false,
			"color_hex": String(sp["color_hex"]),
			"give_item": String(sp["give_item"]),
			"give_count": int(sp["give_count"]),
			"get_item": String(sp["get_item"]),
			"get_count": int(sp["get_count"]),
			"recruit_prof": String(sp["recruit_prof"]),
			"recruit_cost_food": int(sp["recruit_cost_food"]),
			"recruited": false,
			"quest_item": String(sp["quest_item"]),
			"quest_count": int(sp["quest_count"]),
			"quest_reward": String(sp["quest_reward"]),
			"quest_reward_count": int(sp["quest_reward_count"]),
			"quest_done": false,
			"distress_active": false,
		}


func stamp_loaded_chunks(sim: WorldSimulation) -> int:
	if sim == null or sim.streamer == null:
		return 0
	var stamped_count := 0
	for sid_var: Variant in settlements.keys():
		var s := settlements[sid_var] as Dictionary
		if bool(s.get("stamped", false)):
			continue
		var center := s.get("center_tile", Vector2i.ZERO) as Vector2i
		var ck := WorldPosition.from_meters(sim.region_id, float(center.x) + 0.5, float(center.y) + 0.5, 0).to_chunk_key()
		var chunk := sim.streamer.loaded_chunks.get(ck.to_id()) as ChunkData
		if chunk != null:
			if Generator.stamp_settlement_into_chunk(chunk, s):
				s["stamped"] = true
				stamped_count += 1
	return stamped_count


func find_nearby_settlement_trader(pawn_pos: WorldPosition, radius_m: float = 3.5) -> Dictionary:
	if pawn_pos == null or pawn_pos.floor_id != 0:
		return {}
	var best: Dictionary = {}
	var best_d := radius_m + 0.01
	for s_var: Variant in settlements.values():
		var s := s_var as Dictionary
		var tt := s.get("trader_tile", Vector2i.ZERO) as Vector2i
		var wpos := WorldPosition.from_meters(pawn_pos.region_id, float(tt.x) + 0.5, float(tt.y) + 0.5, 0)
		var d := pawn_pos.distance_meters_to(wpos)
		if d < best_d:
			best_d = d
			best = s
	return best


func interact_with_settlement(
	sim: WorldSimulation,
	factions_mgr: FactionExpeditionManager,
	pawn: ColonistPawn,
	settlement: Dictionary
) -> Dictionary:
	if sim == null or pawn == null or settlement.is_empty():
		return {"ok": false, "event_msg": "No settlement nearby."}
	var sid := String(settlement.get("id", ""))
	var sname := String(settlement.get("name", "Settlement"))
	if bool(settlement.get("hostile", false)):
		if bool(settlement.get("raided", false)):
			return {"ok": false, "event_msg": "%s is already cleared." % sname}
		settlement["raided"] = true
		var drop := pawn.get_tile_coords()
		sim.spawn_ground_item("ammo", 6, drop, pawn.pos.floor_id)
		sim.spawn_ground_item("scrap", 4, drop, pawn.pos.floor_id)
		sim.spawn_ground_item("food", 2, drop, pawn.pos.floor_id)
		return {"ok": true, "raided": true, "event_msg": "Raided %s! Recovered Ammo x6, Scrap x4, Food x2." % sname}
	if factions_mgr == null:
		return {"ok": false, "event_msg": "Faction trade unavailable."}
	return factions_mgr.trade_with_faction(
		sid,
		String(settlement.get("give_item", "wood")),
		int(settlement.get("give_count", 3)),
		String(settlement.get("get_item", "medicine")),
		int(settlement.get("get_count", 1)),
		sim,
		pawn.get_tile_coords(),
		pawn.pos.floor_id
	)


func deliver_quest(
	sim: WorldSimulation,
	factions_mgr: FactionExpeditionManager,
	zones: ZoneManager,
	pawn: ColonistPawn,
	settlement: Dictionary
) -> Dictionary:
	if sim == null or pawn == null or settlement.is_empty():
		return {"ok": false, "event_msg": "Invalid quest target."}
	if bool(settlement.get("hostile", false)) or bool(settlement.get("quest_done", false)):
		return {"ok": false, "event_msg": "No open request at this camp."}
	var q_item := String(settlement.get("quest_item", "wood"))
	var q_cnt := int(settlement.get("quest_count", 10))
	var took := sim.consume_colony_item(q_item, q_cnt, zones)
	if took < q_cnt:
		var rem := q_cnt - took
		if pawn.remove_inventory_item(q_item, rem) < rem:
			if took > 0:
				sim.spawn_ground_item(q_item, took, pawn.get_tile_coords(), pawn.pos.floor_id)
			return {"ok": false, "event_msg": "Need %dx %s to complete camp request." % [q_cnt, q_item]}
	settlement["quest_done"] = true
	settlement["distress_active"] = false
	var r_item := String(settlement.get("quest_reward", "medkit"))
	var r_cnt := int(settlement.get("quest_reward_count", 2))
	sim.spawn_ground_item(r_item, r_cnt, pawn.get_tile_coords(), pawn.pos.floor_id)
	var sid := String(settlement.get("id", ""))
	if factions_mgr != null and factions_mgr.factions.has(sid):
		(factions_mgr.factions[sid] as Dictionary)["relation"] = mini(100, int((factions_mgr.factions[sid] as Dictionary).get("relation", 0)) + 20)
	return {"ok": true, "event_msg": "Camp Request Complete! %s rewarded %dx %s (+20 Relation)." % [String(settlement.get("name", "Camp")), r_cnt, r_item]}


func recruit_specialist(
	sim: WorldSimulation,
	factions_mgr: FactionExpeditionManager,
	zones: ZoneManager,
	colonists: Array,
	spawn_pos: WorldPosition,
	settlement: Dictionary
) -> Dictionary:
	if sim == null or settlement.is_empty() or not Leadership.can_recruit(colonists):
		return {"ok": false, "event_msg": "Colony at max capacity or camp unavailable."}
	if bool(settlement.get("hostile", false)) or bool(settlement.get("recruited", false)):
		return {"ok": false, "event_msg": "No specialist available to recruit here."}
	var cost_food := int(settlement.get("recruit_cost_food", 4))
	var took := sim.consume_colony_item("food", cost_food, zones)
	if took < cost_food:
		if took > 0:
			sim.spawn_ground_item("food", took, spawn_pos.to_tile_coords(), spawn_pos.floor_id)
		return {"ok": false, "event_msg": "Need %dx Food in storage to recruit specialist." % cost_food}
	var prof := String(settlement.get("recruit_prof", "gatherer"))
	var cid := "colonist_camp_%d" % (colonists.size() + 1)
	var names: Array[String] = ["Claire", "Rowan", "Liam", "Tessa", "Dante"]
	var nm := names[colonists.size() % names.size()]
	var np := ColonistPawn.new(cid, nm, spawn_pos.duplicate_pos(), colonists.size() % 6)
	RoleDirector.apply_role_priorities(np, prof)
	np.role_title = prof.capitalize()
	colonists.append(np)
	settlement["recruited"] = true
	var sid := String(settlement.get("id", ""))
	if factions_mgr != null and factions_mgr.factions.has(sid):
		(factions_mgr.factions[sid] as Dictionary)["relation"] = mini(100, int((factions_mgr.factions[sid] as Dictionary).get("relation", 0)) + 10)
	return {"ok": true, "pawn": np, "event_msg": "Recruited %s (%s) from %s!" % [nm, np.role_title, String(settlement.get("name", "Settlement"))]}


func step_world_events(map: Node2D, dt: float) -> String:
	if wandering_trader_active:
		wandering_trader_timer -= dt
		if wandering_trader_timer <= 0.0:
			wandering_trader_active = false
	_event_accum_sec += dt
	if _event_accum_sec < 180.0:
		return ""
	_event_accum_sec = 0.0
	if not wandering_trader_active:
		wandering_trader_active = true
		wandering_trader_timer = 90.0
		return "A Wandering Trader arrived near your base! Open Enclaves/Trader or [E] at a camp."
	for s_var: Variant in settlements.values():
		var s := s_var as Dictionary
		if not bool(s.get("hostile", false)) and not bool(s.get("distress_active", false)):
			s["distress_active"] = true
			return "DISTRESS CALL: %s is under Zombie Raid! Visit and aid them to earn Allied status." % String(s.get("name", "Allied Camp"))
	return ""


func to_dict() -> Dictionary:
	var out: Dictionary = {}
	for sid_var: Variant in settlements.keys():
		var s := settlements[sid_var] as Dictionary
		var c := s.get("center_tile", Vector2i.ZERO) as Vector2i
		var tt := s.get("trader_tile", Vector2i.ZERO) as Vector2i
		var copy := s.duplicate(true)
		copy["center_tile"] = [c.x, c.y]
		copy["trader_tile"] = [tt.x, tt.y]
		out[String(sid_var)] = copy
	return {
		"settlements": out,
		"wandering_trader_active": wandering_trader_active,
		"wandering_trader_timer": wandering_trader_timer,
		"event_accum_sec": _event_accum_sec,
	}


func from_dict(data: Dictionary) -> void:
	settlements.clear()
	wandering_trader_active = bool(data.get("wandering_trader_active", false))
	wandering_trader_timer = float(data.get("wandering_trader_timer", 0.0))
	_event_accum_sec = float(data.get("event_accum_sec", 0.0))
	var raw_map := data.get("settlements", {}) as Dictionary
	for sid_var: Variant in raw_map.keys():
		var s := (raw_map[sid_var] as Dictionary).duplicate(true)
		if s.get("center_tile") is Array and (s["center_tile"] as Array).size() >= 2:
			var ca := s["center_tile"] as Array
			s["center_tile"] = Vector2i(int(ca[0]), int(ca[1]))
		if s.get("trader_tile") is Array and (s["trader_tile"] as Array).size() >= 2:
			var ta := s["trader_tile"] as Array
			s["trader_tile"] = Vector2i(int(ta[0]), int(ta[1]))
		settlements[String(sid_var)] = s
