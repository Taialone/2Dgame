class_name ColonyLeadership
extends RefCounted
## Leader identity, Command Aura, Renown / Command Cap, and downed-leader protection.

const AURA_RADIUS_M := 8.0
const AURA_WORK_MULT := 1.25
const BASE_COMMAND_CAP := 3
const RENOWN_PER_CAP := 25
const MAX_COMMAND_CAP := 12
const LEADER_GUARD_RADIUS_M := 12.0
const LEADER_RESCUE_RADIUS_M := 30.0
const RENOWN_RESCUE := 10
const RENOWN_NEW_DAY := 5
const SKILL_POINT_RENOWN := 15

const LEADER_SKILLS: Dictionary = {
	"charisma": {"id": "charisma", "label": "Charisma", "desc": "+2 Command Cap & +15% Loyalty"},
	"tactician": {"id": "tactician", "label": "Tactician", "desc": "Unlocks Military Tech & stronger Aura"},
	"quartermaster": {"id": "quartermaster", "label": "Quartermaster", "desc": "+10 Carry Capacity colony-wide"},
	"field_medic": {"id": "field_medic", "label": "Field Medicine", "desc": "Faster healing & rescue"},
}


static func find_leader(colonists: Array) -> ColonistPawn:
	for c_raw in colonists:
		var p := c_raw as ColonistPawn
		if p != null and p.is_leader:
			return p
	return null


static func update_auras(colonists: Array) -> void:
	var leader := find_leader(colonists)
	var active := leader != null and not leader.downed and not leader.on_expedition and leader.pos != null
	for c_raw in colonists:
		var p := c_raw as ColonistPawn
		if p == null:
			continue
		p.in_command_aura = active and p != leader and p.pos != null and p.pos.floor_id == leader.pos.floor_id and p.pos.distance_meters_to(leader.pos) <= AURA_RADIUS_M


static func get_work_dt(p: ColonistPawn, dt: float) -> float:
	if p != null and p.in_command_aura:
		return dt * AURA_WORK_MULT
	return dt


static func get_command_cap(leader: ColonistPawn) -> int:
	if leader == null:
		return BASE_COMMAND_CAP
	var bonus := 2 if bool(leader.leader_skills.get("charisma", false)) else 0
	@warning_ignore("integer_division")
	return mini(MAX_COMMAND_CAP, BASE_COMMAND_CAP + maxi(0, leader.renown) / RENOWN_PER_CAP + bonus)


static func available_skill_points(leader: ColonistPawn) -> int:
	if leader == null or not leader.is_leader:
		return 0
	@warning_ignore("integer_division")
	return maxi(0, (maxi(0, leader.renown) / SKILL_POINT_RENOWN) - leader.leader_skills.size())


static func can_unlock_leader_skill(leader: ColonistPawn, skill_id: String) -> bool:
	if leader == null or not leader.is_leader:
		return false
	if not LEADER_SKILLS.has(skill_id) or bool(leader.leader_skills.get(skill_id, false)):
		return false
	return available_skill_points(leader) > 0


static func unlock_leader_skill(leader: ColonistPawn, skill_id: String) -> Dictionary:
	if not can_unlock_leader_skill(leader, skill_id):
		return {"ok": false, "msg": "Need %d Renown per Leader Skill point" % SKILL_POINT_RENOWN}
	leader.leader_skills[skill_id] = true
	var lbl := String((LEADER_SKILLS[skill_id] as Dictionary).get("label", skill_id))
	return {"ok": true, "msg": "Leader unlocked %s!" % lbl}


static func has_leader_skill(colonists: Array, skill_id: String) -> bool:
	var leader := find_leader(colonists)
	return leader != null and bool(leader.leader_skills.get(skill_id, false))


static func get_colony_carry_bonus(colonists: Array) -> int:
	return 10 if has_leader_skill(colonists, "quartermaster") else 0


static func follower_count(colonists: Array) -> int:
	var n := 0
	for c_raw in colonists:
		var p := c_raw as ColonistPawn
		if p != null and not p.is_leader:
			n += 1
	return n


static func can_recruit(colonists: Array) -> bool:
	var leader := find_leader(colonists)
	if leader == null:
		return true
	return follower_count(colonists) < get_command_cap(leader)


static func add_renown(colonists: Array, amount: int) -> void:
	if amount <= 0:
		return
	var leader := find_leader(colonists)
	if leader != null:
		leader.renown += amount


static func is_guarding_downed_leader(p: ColonistPawn, colonists: Array) -> bool:
	if p == null or p.pos == null:
		return false
	var leader := find_leader(colonists)
	if leader == null or not leader.downed or p == leader or leader.pos == null:
		return false
	return p.pos.floor_id == leader.pos.floor_id and p.pos.distance_meters_to(leader.pos) <= LEADER_GUARD_RADIUS_M


static func get_command_label(colonists: Array) -> String:
	var leader := find_leader(colonists)
	if leader == null:
		return ""
	return "RENOWN %d · CMD %d/%d" % [leader.renown, follower_count(colonists), get_command_cap(leader)]
