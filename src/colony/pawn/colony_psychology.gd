class_name ColonyPsychology
extends RefCounted
## Manages colonist traits, mood memories, social opinions, and mood breakdown explanations.

const TRAIT_CATALOG: Dictionary = {
	"optimist": {
		"id": "optimist",
		"label": "Optimist",
		"mood_offset": 8.0,
		"work_speed_mult": 1.0,
		"night_mood_bonus": 0.0,
		"social_gain_mult": 1.0,
	},
	"hard_worker": {
		"id": "hard_worker",
		"label": "Hard Worker",
		"mood_offset": 0.0,
		"work_speed_mult": 1.20,
		"night_mood_bonus": 0.0,
		"social_gain_mult": 1.0,
	},
	"night_owl": {
		"id": "night_owl",
		"label": "Night Owl",
		"mood_offset": 0.0,
		"work_speed_mult": 1.0,
		"night_mood_bonus": 8.0,
		"social_gain_mult": 1.0,
	},
	"compassionate": {
		"id": "compassionate",
		"label": "Compassionate",
		"mood_offset": 2.0,
		"work_speed_mult": 1.0,
		"night_mood_bonus": 0.0,
		"social_gain_mult": 1.5,
	},
	"nervous": {
		"id": "nervous",
		"label": "Nervous",
		"mood_offset": -6.0,
		"work_speed_mult": 1.0,
		"night_mood_bonus": 0.0,
		"social_gain_mult": 1.0,
	},
}

const DEFAULT_TRAIT_ORDER: Array[String] = ["optimist", "hard_worker", "night_owl", "compassionate", "nervous"]
const LEADER_AURA_MOOD_BONUS := 8.0
const LOYALTY_STRIKE_THRESHOLD := 30.0
const LOYALTY_DESERT_THRESHOLD := 10.0


static func pick_default_traits(pawn_id: String) -> Array[String]:
	var h: int = absi(pawn_id.hash())
	var t1: String = DEFAULT_TRAIT_ORDER[h % DEFAULT_TRAIT_ORDER.size()]
	var t2: String = DEFAULT_TRAIT_ORDER[(floori(float(h) / 5.0) + 1) % DEFAULT_TRAIT_ORDER.size()]
	if t1 == t2:
		return [t1]
	return [t1, t2]


static func get_trait_label(trait_id: String) -> String:
	var d: Dictionary = TRAIT_CATALOG.get(trait_id, {}) as Dictionary
	return String(d.get("label", trait_id.capitalize()))


static func get_work_speed_mult(pawn: ColonistPawn) -> float:
	if pawn == null:
		return 1.0
	var mult: float = 1.0
	for tid: String in pawn.traits:
		var d: Dictionary = TRAIT_CATALOG.get(tid, {}) as Dictionary
		mult *= float(d.get("work_speed_mult", 1.0))
	return mult


static func add_memory(pawn: ColonistPawn, mem_id: String, label: String, mood_delta: float, duration_sec: float = 180.0) -> void:
	if pawn == null:
		return
	for m: Dictionary in pawn.memories:
		if String(m.get("id", "")) == mem_id:
			m["label"] = label
			m["mood_delta"] = mood_delta
			m["remaining_sec"] = duration_sec
			return
	pawn.memories.append({
		"id": mem_id,
		"label": label,
		"mood_delta": mood_delta,
		"remaining_sec": duration_sec,
	})


static func step_memories(pawn: ColonistPawn, dt: float) -> void:
	if pawn == null:
		return
	if pawn.social_cooldown_sec > 0.0:
		pawn.social_cooldown_sec = maxf(0.0, pawn.social_cooldown_sec - dt)
	for i in range(pawn.memories.size() - 1, -1, -1):
		var m: Dictionary = pawn.memories[i]
		var rem: float = float(m.get("remaining_sec", 0.0)) - dt
		m["remaining_sec"] = rem
		if rem <= 0.0:
			pawn.memories.remove_at(i)


static func adjust_opinion(a: ColonistPawn, b: ColonistPawn, delta: int) -> void:
	if a == null or b == null or a.pawn_id == b.pawn_id:
		return
	var mult_a: float = 1.5 if "compassionate" in a.traits else 1.0
	var mult_b: float = 1.5 if "compassionate" in b.traits else 1.0
	var cur_a: int = int(a.opinions.get(b.pawn_id, 0))
	var cur_b: int = int(b.opinions.get(a.pawn_id, 0))
	a.opinions[b.pawn_id] = clampi(cur_a + roundi(float(delta) * mult_a), -100, 100)
	b.opinions[a.pawn_id] = clampi(cur_b + roundi(float(delta) * mult_b), -100, 100)


static func get_relation_label(opinion: int) -> String:
	if opinion >= 45:
		return "Close Friend"
	if opinion >= 20:
		return "Friend"
	if opinion <= -25:
		return "Rival"
	return "Acquaintance"


static func step_social_interactions(colonists: Array, _dt: float) -> void:
	if colonists.size() < 2:
		return
	for i in range(colonists.size()):
		var a: ColonistPawn = colonists[i] as ColonistPawn
		if a == null or a.downed or a.social_cooldown_sec > 0.0:
			continue
		for j in range(i + 1, colonists.size()):
			var b: ColonistPawn = colonists[j] as ColonistPawn
			if b == null or b.downed or b.social_cooldown_sec > 0.0:
				continue
			if a.pos.floor_id == b.pos.floor_id and a.pos.distance_meters_to(b.pos) <= 4.0:
				adjust_opinion(a, b, 6)
				add_memory(a, "chatted_ally", "Nice chat with %s" % b.display_name, 5.0, 140.0)
				add_memory(b, "chatted_ally", "Nice chat with %s" % a.display_name, 5.0, 140.0)
				a.social_cooldown_sec = 45.0
				b.social_cooldown_sec = 45.0
				break


static func compute_mood_breakdown(
	pawn: ColonistPawn,
	all_colonists: Array,
	indoors: bool,
	is_night: bool
) -> Dictionary:
	var target: float = 78.0
	var reasons: Array[Dictionary] = []

	for tid: String in pawn.traits:
		var td: Dictionary = TRAIT_CATALOG.get(tid, {}) as Dictionary
		var off: float = float(td.get("mood_offset", 0.0))
		if absf(off) > 0.01:
			target += off
			reasons.append({"label": String(td.get("label", tid)), "delta": off})
		var night_b: float = float(td.get("night_mood_bonus", 0.0))
		if is_night and absf(night_b) > 0.01:
			target += night_b
			reasons.append({"label": "Night Owl (Night)", "delta": night_b})

	if pawn.hunger < 25.0:
		target -= 25.0
		reasons.append({"label": "Hungry", "delta": -25.0})
	if pawn.rest < 25.0:
		target -= 20.0
		reasons.append({"label": "Exhausted", "delta": -20.0})
	if pawn.hp < 60 or not pawn.injuries.is_empty():
		target -= 15.0
		reasons.append({"label": "In pain / injured", "delta": -15.0})
	if indoors:
		target += 5.0
		reasons.append({"label": "Sheltered indoors", "delta": 5.0})

	for m: Dictionary in pawn.memories:
		var md: float = float(m.get("mood_delta", 0.0))
		if absf(md) > 0.01:
			target += md
			reasons.append({"label": String(m.get("label", "")), "delta": md})

	for other_raw in all_colonists:
		var other: ColonistPawn = other_raw as ColonistPawn
		if other == null or other.pawn_id == pawn.pawn_id:
			continue
		var op: int = int(pawn.opinions.get(other.pawn_id, 0))
		if op >= 20 and (other.downed or not other.injuries.is_empty()):
			target -= 12.0
			reasons.append({"label": "Friend %s injured" % other.display_name, "delta": -12.0})
			break

	if pawn.in_command_aura:
		target += LEADER_AURA_MOOD_BONUS
		reasons.append({"label": "Leader nearby", "delta": LEADER_AURA_MOOD_BONUS})

	reasons.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return absf(float(a["delta"])) > absf(float(b["delta"])))
	return {
		"target": clampf(target, 5.0, 100.0),
		"reasons": reasons,
	}


static func step_loyalty(pawn: ColonistPawn, dt: float, colonists: Array, indoors: bool, has_food: bool) -> String:
	if pawn == null or pawn.is_prisoner:
		return ""
	if pawn.is_leader:
		pawn.loyalty = 100.0
		pawn.is_on_strike = false
		return ""
	var leader: ColonistPawn = null
	for c_raw in colonists:
		var c := c_raw as ColonistPawn
		if c != null and c.is_leader:
			leader = c
			break
	var pos_rate := 0.0
	if pawn.morale >= 65.0:
		pos_rate += 0.35
	if pawn.in_command_aura:
		pos_rate += 0.25
	if indoors:
		pos_rate += 0.10
	if leader != null and leader.renown >= 25:
		pos_rate += 0.10
	if leader != null and bool(leader.leader_skills.get("charisma", false)) and pos_rate > 0.0:
		pos_rate *= 1.15
	var neg_rate := 0.0
	if pawn.hunger < 20.0:
		neg_rate += 0.80
	if not has_food:
		neg_rate += 0.25
	if pawn.morale < 35.0:
		neg_rate += 0.65
	if pawn.rest < 15.0:
		neg_rate += 0.30
	if not pawn.injuries.is_empty():
		neg_rate += 0.20
	var was_strike := pawn.is_on_strike
	pawn.loyalty = clampf(pawn.loyalty + (pos_rate - neg_rate) * dt, 0.0, 100.0)
	pawn.is_on_strike = pawn.loyalty < LOYALTY_STRIKE_THRESHOLD
	if pawn.loyalty <= LOYALTY_DESERT_THRESHOLD and not pawn.downed:
		return "deserted"
	if pawn.is_on_strike and not was_strike:
		return "strike"
	return ""
