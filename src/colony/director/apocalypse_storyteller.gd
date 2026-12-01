class_name ApocalypseStoryteller
extends RefCounted
## Quản lý sự kiện ngẫu nhiên, gia tăng dân số và đợt càn quét Zombie (Mốc 6 & Mốc 7).
## Hoạt động giống Storyteller của RimWorld: tính toán điểm đe dọa theo số ngày sinh tồn
## (survival_days), quy mô dân số (colonist_count) và giá trị tài sản căn cứ (colony_wealth).

enum EventType {
	RADIO_DISTRESS = 0,
	WANDERER_JOINS = 1,
	TRADER_CARAVAN = 2,
	ZOMBIE_RAID = 3,
}

const SECONDS_PER_DAY := 90.0
const FIRST_EVENT_DELAY_SEC := 180.0
const EVENT_INTERVAL_SEC := 240.0
const MAX_AUTO_COLONISTS := 6

const SURVIVOR_ARCHETYPES: Array[Dictionary] = [
	{
		"name": "Elena",
		"profession": "medic",
		"role_title": "Medic",
		"palette_variant": 1,
		"skills": {"construction": 3, "mining": 2, "farming": 5, "shooting": 4, "melee": 3, "medical": 9},
		"work_priorities": {"firefight": 1, "patient": 1, "doctor": 1, "construct": 4, "cook": 2, "craft": 2, "chop": 3, "plant": 2, "haul": 2, "clean": 2},
	},
	{
		"name": "Marcus",
		"profession": "engineer",
		"role_title": "Engineer",
		"palette_variant": 2,
		"skills": {"construction": 9, "mining": 7, "farming": 3, "shooting": 6, "melee": 4, "medical": 4},
		"work_priorities": {"firefight": 1, "patient": 1, "doctor": 3, "construct": 1, "cook": 3, "craft": 1, "chop": 2, "plant": 4, "haul": 2, "clean": 3},
	},
	{
		"name": "Viktor",
		"profession": "soldier",
		"role_title": "Soldier",
		"palette_variant": 3,
		"is_defender": true,
		"skills": {"construction": 4, "mining": 4, "farming": 2, "shooting": 9, "melee": 8, "medical": 3},
		"work_priorities": {"firefight": 1, "patient": 1, "doctor": 3, "construct": 3, "cook": 4, "craft": 2, "chop": 2, "plant": 4, "haul": 2, "clean": 4},
	},
	{
		"name": "Nadia",
		"profession": "scout",
		"role_title": "Scout",
		"palette_variant": 4,
		"skills": {"construction": 4, "mining": 5, "farming": 4, "shooting": 7, "melee": 7, "medical": 3},
		"work_priorities": {"firefight": 1, "patient": 1, "doctor": 3, "construct": 3, "cook": 3, "craft": 3, "chop": 1, "plant": 3, "haul": 1, "clean": 4},
	},
	{
		"name": "Hana",
		"profession": "botanist_cook",
		"role_title": "Botanist/Cook",
		"palette_variant": 5,
		"skills": {"construction": 4, "mining": 3, "farming": 9, "shooting": 4, "melee": 4, "medical": 5},
		"work_priorities": {"firefight": 1, "patient": 1, "doctor": 2, "construct": 3, "cook": 1, "craft": 2, "chop": 2, "plant": 1, "haul": 2, "clean": 2},
	},
]


static func build_recruit_requirement(profession: String) -> Dictionary:
	match profession:
		"medic":
			return {"renown": 10, "item_type": "medkit", "item_count": 1}
		"engineer":
			return {"renown": 10, "item_type": "meal", "item_count": 2}
		"soldier":
			return {"renown": 15, "item_type": "meal", "item_count": 2}
		"scout":
			return {"renown": 5, "item_type": "food", "item_count": 2}
		"botanist_cook":
			return {"renown": 5, "item_type": "meal", "item_count": 1}
		_:
			return {"renown": 5, "item_type": "food", "item_count": 2}

var survival_days: int = 1
var elapsed_day_sec: float = 0.0
var next_event_timer_sec: float = FIRST_EVENT_DELAY_SEC
var colony_wealth: float = 100.0
var event_log: Array[Dictionary] = []
var _next_event_seq: int = 1


func reset() -> void:
	survival_days = 1
	elapsed_day_sec = 0.0
	next_event_timer_sec = FIRST_EVENT_DELAY_SEC
	colony_wealth = 100.0
	event_log.clear()
	_next_event_seq = 1


func get_day_time_ratio() -> float:
	return clampf(elapsed_day_sec / SECONDS_PER_DAY, 0.0, 1.0)


func get_hour_of_day() -> int:
	return int(fmod(get_day_time_ratio() * 24.0 + 6.0, 24.0)) % 24


func is_night() -> bool:
	return get_day_time_ratio() >= 0.58


func get_time_label() -> String:
	var total_min := int(fmod(get_day_time_ratio() * 24.0 + 6.0, 24.0) * 60.0)
	@warning_ignore("integer_division")
	var hh := (total_min / 60) % 24
	var mm := total_min % 60
	return "Day %d · %02d:%02d (%s)" % [survival_days, hh, mm, "Night" if is_night() else "Day"]


func calculate_colony_wealth(
	colonist_count: int,
	structure_count: int,
	resource_ledger: Dictionary
) -> float:
	var item_total := 0.0
	for k in resource_ledger.keys():
		item_total += float(int(resource_ledger[k])) * 2.5
	colony_wealth = float(maxi(1, colonist_count)) * 120.0 + float(structure_count) * 18.0 + item_total
	return colony_wealth


func calculate_raid_zombie_count(colonist_count: int) -> int:
	var base := 2 + int(floor(float(survival_days) * 0.75))
	var wealth_bonus := int(floor(colony_wealth / 250.0))
	return clampi(base + colonist_count + wealth_bonus, 2, 36)


func generate_survivor_profile(seed_val: int, custom_name: String = "") -> Dictionary:
	var idx := absi(seed_val) % SURVIVOR_ARCHETYPES.size()
	var arch := (SURVIVOR_ARCHETYPES[idx] as Dictionary).duplicate(true)
	if custom_name != "":
		arch["name"] = custom_name
	return arch


func build_colonist_from_profile(
	profile: Dictionary,
	spawn_pos: WorldPosition,
	colonist_seq: int
) -> ColonistPawn:
	var pawn_id := "colonist_%02d" % colonist_seq
	var pname := String(profile.get("display_name", profile.get("name", "Survivor %d" % colonist_seq)))
	var variant := int(profile.get("palette_variant", ((colonist_seq - 1) % 5) + 1))
	var npc := ColonistPawn.new(pawn_id, pname, spawn_pos, variant)
	npc.role_title = String(profile.get("role_title", "Survivor"))
	npc.profession = String(profile.get("profession", ""))
	npc.is_defender = bool(profile.get("is_defender", false))
	npc.loyalty = float(profile.get("loyalty", 80.0))
	if profile.has("recruit_requirement") and profile["recruit_requirement"] is Dictionary:
		npc.recruit_requirement = (profile["recruit_requirement"] as Dictionary).duplicate(true)
	if profile.has("hp"):
		npc.hp = clampi(int(profile["hp"]), 35, npc.max_hp)
	if profile.has("skills") and profile["skills"] is Dictionary:
		npc.skills = (profile["skills"] as Dictionary).duplicate()
	if profile.has("work_priorities") and profile["work_priorities"] is Dictionary:
		npc.work_priorities = (profile["work_priorities"] as Dictionary).duplicate()
	return npc


func trigger_radio_distress(sim: WorldSimulation, center_pos: WorldPosition, zombie_mgr: WorldZombieManager = null) -> Dictionary:
	if sim == null or center_pos == null:
		return {}
	var seq := _next_event_seq
	_next_event_seq += 1
	var profile := generate_survivor_profile(seq - 1)
	profile["entity_id"] = "distress_survivor_%03d" % seq
	profile["display_name"] = String(profile["name"])
	profile["hp"] = 70
	var placed := ProceduralHouseGenerator.spawn_rescue_encounter_near(sim, center_pos, profile)
	if placed.is_empty():
		return {}
	if zombie_mgr != null:
		var sx := int(placed.get("tile_x", 0))
		var sy := int(placed.get("tile_y", 0))
		var sf := int(placed.get("floor_id", center_pos.floor_id))
		var spawned_guards := 0
		for off: Vector2i in [Vector2i(2, 0), Vector2i(-2, 0), Vector2i(0, 2), Vector2i(0, -2), Vector2i(3, 1), Vector2i(-3, -1)]:
			if spawned_guards >= 2:
				break
			var gx := sx + off.x
			var gy := sy + off.y
			if sim.is_tile_walkable(gx, gy, sf):
				var gpos := WorldPosition.from_meters(sim.region_id, float(gx) + 0.5, float(gy) + 0.5, sf)
				zombie_mgr.zombies.append({
					"id": "sos_guard_%d_%d" % [seq, spawned_guards],
					"chunk_id": gpos.to_chunk_key().to_id(),
					"pos": gpos,
					"variant": (seq + spawned_guards) % 3,
					"hp": WorldZombieManager.ZOMBIE_MAX_HP,
					"facing": Vector2(1.0, 0.0),
					"state": "wander",
					"wander_dir": Vector2(1.0, 0.0),
					"wander_timer": 1.5,
					"hit_cd": 0.0,
					"trap_cd": 0.0,
				})
				spawned_guards += 1
	var ev := {
		"event_id": "evt_%03d" % seq,
		"type": EventType.RADIO_DISTRESS,
		"day": survival_days,
		"survivor": placed,
		"message": "SOS Signal! %s (%s) is trapped near the colony (%d, %d)." % [
			String(placed.get("display_name", "Survivor")),
			String(placed.get("role_title", "Survivor")),
			int(placed.get("tile_x", 0)),
			int(placed.get("tile_y", 0)),
		],
	}
	event_log.append(ev)
	return ev


func trigger_wanderer_joins(
	sim: WorldSimulation,
	anchor_pos: WorldPosition,
	colonist_seq: int,
	as_candidate: bool = false
) -> Dictionary:
	if sim == null or anchor_pos == null:
		return {}
	var seq := _next_event_seq
	_next_event_seq += 1
	var profile := generate_survivor_profile(seq)
	var base := anchor_pos.to_tile_coords()
	var spawn_tile := base
	var found := false
	for r in range(2, 10):
		for dy in range(-r, r + 1):
			for dx in range(-r, r + 1):
				var candidate := base + Vector2i(dx, dy)
				if sim._can_stand_at(candidate.x * 1000 + 500, candidate.y * 1000 + 500, anchor_pos.floor_id):
					spawn_tile = candidate
					found = true
					break
			if found:
				break
		if found:
			break
	var spawn_pos := WorldPosition.from_meters(sim.region_id, float(spawn_tile.x) + 0.5, float(spawn_tile.y) + 0.5, anchor_pos.floor_id)
	var new_pawn := build_colonist_from_profile(profile, spawn_pos, colonist_seq)
	var ev := {
		"event_id": "evt_%03d" % seq,
		"type": EventType.WANDERER_JOINS,
		"day": survival_days,
		"wanderer": new_pawn,
	}
	if as_candidate:
		new_pawn.recruit_requirement = build_recruit_requirement(new_pawn.profession)
		var req := new_pawn.recruit_requirement
		ev["message"] = "%s (%s) nearby · Persuade: %d Renown + %dx %s" % [
			new_pawn.display_name,
			new_pawn.role_title,
			int(req.get("renown", 0)),
			int(req.get("item_count", 0)),
			String(req.get("item_type", "food")),
		]
	else:
		ev["colonist"] = new_pawn
		ev["message"] = "%s (%s) arrived at the colony and wants to join!" % [new_pawn.display_name, new_pawn.role_title]
	event_log.append(ev)
	return ev


func spawn_capturable_raider(sim: WorldSimulation, center_pos: WorldPosition, seq_num: int) -> ColonistPawn:
	if sim == null or center_pos == null:
		return null
	var arch := generate_survivor_profile(seq_num + 2)
	arch["role_title"] = "Raider"
	arch["hp"] = 40
	arch["loyalty"] = 35.0
	var base := center_pos.to_tile_coords()
	var spawn_tile := base
	for off: Vector2i in [Vector2i(2, 0), Vector2i(-2, 0), Vector2i(0, 2), Vector2i(0, -2), Vector2i(1, 1)]:
		var c := base + off
		if sim.is_tile_walkable(c.x, c.y, center_pos.floor_id):
			spawn_tile = c
			break
	var spos := WorldPosition.from_meters(sim.region_id, float(spawn_tile.x) + 0.5, float(spawn_tile.y) + 0.5, center_pos.floor_id)
	var pr := build_colonist_from_profile(arch, spos, seq_num)
	pr.pawn_id = "prisoner_%03d" % seq_num
	pr.is_prisoner = true
	pr.recruit_progress = 0.0
	pr.loyalty = 35.0
	return pr


func trigger_zombie_raid(
	sim: WorldSimulation,
	target_pos: WorldPosition,
	colonist_count: int,
	zombie_mgr: WorldZombieManager,
	count_override: int = -1
) -> Dictionary:
	if sim == null or target_pos == null or zombie_mgr == null:
		return {}
	var seq := _next_event_seq
	_next_event_seq += 1
	var desired := count_override if count_override > 0 else calculate_raid_zombie_count(colonist_count)
	var spawned := zombie_mgr.spawn_raid_wave(sim, target_pos, desired)
	if spawned <= 0:
		return {}
	var ev := {
		"event_id": "evt_%03d" % seq,
		"type": EventType.ZOMBIE_RAID,
		"day": survival_days,
		"count": spawned,
		"wealth": colony_wealth,
		"message": "RAID! %d Zombies incoming! (Day %d, Wealth %.0f)" % [spawned, survival_days, colony_wealth],
	}
	event_log.append(ev)
	return ev


func step(
	dt: float,
	sim: WorldSimulation,
	colonists: Array,
	zones: ZoneManager,
	structures_count: int,
	zombie_mgr: WorldZombieManager = null
) -> Dictionary:
	elapsed_day_sec += dt
	while elapsed_day_sec >= SECONDS_PER_DAY:
		elapsed_day_sec -= SECONDS_PER_DAY
		survival_days += 1

	var ledger := sim.get_colony_resource_ledger(zones).get("total", {}) as Dictionary
	calculate_colony_wealth(colonists.size(), structures_count, ledger)

	next_event_timer_sec -= dt
	if next_event_timer_sec <= 0.0:
		next_event_timer_sec = EVENT_INTERVAL_SEC
		if not colonists.is_empty():
			var focus := (colonists[0] as ColonistPawn).pos
			if zombie_mgr != null and (is_night() or colonists.size() >= MAX_AUTO_COLONISTS or (_next_event_seq % 3) == 0):
				return trigger_zombie_raid(sim, focus, colonists.size(), zombie_mgr)
			if colonists.size() < MAX_AUTO_COLONISTS:
				if (_next_event_seq % 2) == 1:
					return trigger_radio_distress(sim, focus, zombie_mgr)
				return trigger_wanderer_joins(sim, focus, colonists.size() + 1, true)
	return {}


func to_dict() -> Dictionary:
	return {
		"survival_days": survival_days,
		"elapsed_day_sec": elapsed_day_sec,
		"next_event_timer_sec": next_event_timer_sec,
		"colony_wealth": colony_wealth,
		"next_event_seq": _next_event_seq,
		"event_log": event_log.duplicate(true),
	}


func from_dict(data: Dictionary) -> void:
	reset()
	survival_days = maxi(1, int(data.get("survival_days", 1)))
	elapsed_day_sec = float(data.get("elapsed_day_sec", 0.0))
	next_event_timer_sec = float(data.get("next_event_timer_sec", FIRST_EVENT_DELAY_SEC))
	colony_wealth = float(data.get("colony_wealth", 100.0))
	_next_event_seq = maxi(1, int(data.get("next_event_seq", 1)))
	event_log.clear()
	for ev in data.get("event_log", []):
		if ev is Dictionary:
			event_log.append((ev as Dictionary).duplicate(true))
