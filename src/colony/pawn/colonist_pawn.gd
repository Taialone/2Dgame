class_name ColonistPawn
extends RefCounted
## Đại diện cho 1 người sống sót trong căn cứ (RimWorld-style Colonist Pawn).
## Mọi vị trí bắt buộc dùng WorldPosition (số nguyên milimét) để không lệch khi FloatingOrigin dịch chuyển.
## Triển khai theo lộ trình:
## - Mốc 4: Tách khỏi WASD, di chuyển theo đường tìm AStarGrid2D, chế độ Draft (R/F) & chọn khung RTS.
## - Mốc 5: Nhận JobTicket từ ColonyJobScheduler (chặt cây, phá dỡ, khuân vác, xây Blueprint).
## - Mốc 6: Nhiều ColonistPawn trong căn cứ, phân biệt bảng màu quần áo/mũ/tóc & Work Priorities.
## - Mốc 7: Hệ thống Needs (Đói, Ngủ, Tinh thần, Máu) và chiến đấu phòng thủ căn cứ.

const Equipment = preload("res://src/colony/combat/colony_equipment.gd")

enum State {
	IDLE = 0,
	MOVING = 1,
	WORKING = 2,
	FIGHTING = 3,
	SLEEPING = 4,
}

enum CombatStance {
	AGGRESSIVE = 0,
	DEFENSIVE = 1,
	STAND_GROUND = 2,
}

enum TacticalOrder {
	NONE = 0,
	ATTACK_MOVE = 1,
	PATROL = 2,
	HOLD_POSITION = 3,
}

const DEFAULT_RADIUS_MM := 250
const DEFAULT_WALK_SPEED_MPS := 1.65
const DEFAULT_DRAFT_SPEED_MPS := 2.45
const MAX_CARRY_CAPACITY := 25
const MAX_PER_TYPE_INVENTORY := 100
const AURA_MORALE_DAMAGE_MULT := 0.5

var pawn_id: String = "colonist_01"
var display_name: String = "Survivor"
var role_title: String = "Survivor"
var profession: String = ""
var pos: WorldPosition
var facing: Vector2 = Vector2(1.0, 0.0)
var state: int = State.IDLE
var is_leader: bool = false
## Session-only mouse control: explicit orders run, autonomous jobs wait until [L].
var player_controlled: bool = false
var renown: int = 0
var in_command_aura: bool = false
var loyalty: float = 80.0
var is_on_strike: bool = false
var is_prisoner: bool = false
var recruit_progress: float = 0.0
var recruit_requirement: Dictionary = {}
var leader_skills: Dictionary = {}
var ammo_count: int = 0
var combat_stance: int = CombatStance.DEFENSIVE
var tactical_order: int = TacticalOrder.NONE
var order_anchor_tile: Vector2i = Vector2i(2147483647, 2147483647)
var patrol_point_a: Vector2i = Vector2i(2147483647, 2147483647)
var patrol_point_b: Vector2i = Vector2i(2147483647, 2147483647)
var patrol_heading_b: bool = true
var is_drafted: bool = false
var is_escort: bool = false
var is_selected: bool = false
var palette_variant: int = 0
var skin_id: String = "default"

## Chỉ số sinh tồn (Needs: 0.0 -> 100.0, Mốc 7)
var hp: int = 100
var max_hp: int = 100
var hunger: float = 100.0
var rest: float = 100.0
var morale: float = 85.0

## Kỹ năng (Skills: 0 -> 20, dùng cho tốc độ làm việc & độ chính xác ở Mốc 5-7)
var skills: Dictionary = {
	"construction": 5,
	"mining": 4,
	"farming": 4,
	"shooting": 5,
	"melee": 5,
	"medical": 3,
}

## Độ ưu tiên công việc (Work Tab Mốc 6: 0 = tắt, 1 = ưu tiên cao nhất .. 4 = ưu tiên thấp nhất)
var work_priorities: Dictionary = {
	"firefight": 1,
	"patient": 1,
	"doctor": 2,
	"construct": 2,
	"cook": 2,
	"craft": 2,
	"chop": 2,
	"plant": 3,
	"haul": 3,
	"clean": 4,
}

## Trang bị cá nhân & vật phẩm đang vác trên tay (Mốc 5-7)
var equipment: Dictionary = {
	"weapon": "",
	"armor": "",
	"utility": "",
}
var carrying_item_id: String = ""
var carrying_count: int = 0
var carrying_pawn_id: String = ""
var inventory: Dictionary = {} # item_type -> int (max MAX_PER_TYPE_INVENTORY per type)
var injuries: Array[Dictionary] = []
var traits: Array[String] = []
var memories: Array[Dictionary] = []
var opinions: Dictionary = {}
var mood_reasons: Array[Dictionary] = []
var social_cooldown_sec: float = 0.0
var schedule: Array[int] = []
var allowed_area: String = "UNRESTRICTED"
var is_defender: bool = false
var on_expedition: bool = false
var expedition_id: String = ""

## Hành trình AStarGrid2D, công việc & nhu cầu sinh tồn (Mốc 4-7)
var nav_path_tiles: Array[Vector2i] = []
var current_job_id: String = ""
var status_hint: String = ""
var job_retry_delays: Dictionary = {}
var target_world_pos: WorldPosition = null
var active_need_goal: String = ""
var need_target_tile: Vector2i = Vector2i(2147483647, 2147483647)
var attack_cooldown_sec: float = 0.0
var downed: bool = false
var died_at_elapsed: float = -1.0
var mounted_vehicle_id: String = ""
var mounted_vehicle_tex: String = ""
var mounted_vehicle_flip: bool = false
var pending_mount_vehicle: Dictionary = {}
var pending_interact_entity: Dictionary = {}
var attack_target: Dictionary = {}
var starve_accum_sec: float = 0.0
var heal_accum_sec: float = 0.0


func _init(
	p_id: String = "colonist_01",
	p_name: String = "Survivor",
	p_start_pos: WorldPosition = null,
	p_palette_variant: int = 0
) -> void:
	pawn_id = p_id
	display_name = p_name
	pos = p_start_pos.duplicate_pos() if p_start_pos != null else WorldPosition.new()
	palette_variant = p_palette_variant
	traits = ColonyPsychology.pick_default_traits(pawn_id)
	schedule = ColonySchedule.make_default_schedule()


func get_tile_coords() -> Vector2i:
	return pos.to_tile_coords()


func get_chunk_key() -> ChunkKey:
	return pos.to_chunk_key()


func is_mounted() -> bool:
	return mounted_vehicle_id != "" and mounted_vehicle_tex != ""


func clear_mount() -> void:
	mounted_vehicle_id = ""
	mounted_vehicle_tex = ""
	mounted_vehicle_flip = false
	pending_mount_vehicle = {}


func set_drafted(drafted: bool) -> void:
	is_drafted = drafted
	if is_drafted:
		current_job_id = ""
		active_need_goal = ""
		if state == State.WORKING or state == State.SLEEPING:
			state = State.IDLE
	else:
		attack_target = {}
		tactical_order = TacticalOrder.NONE


func equip_item(slot: String, item_id: String) -> String:
	if not Equipment.is_valid_for_slot(slot, item_id):
		return ""
	var prev := String(equipment.get(slot, ""))
	equipment[slot] = item_id
	return prev


func get_carry_capacity(extra_bonus: int = 0) -> int:
	var util := Equipment.get_utility(String(equipment.get("utility", "")))
	return MAX_CARRY_CAPACITY + int(util.get("carry_bonus", 0)) + maxi(0, extra_bonus)


func get_inventory_count(item_type: String) -> int:
	return int(inventory.get(item_type, 0))


func get_inventory_free(item_type: String) -> int:
	return maxi(0, MAX_PER_TYPE_INVENTORY - get_inventory_count(item_type))


func add_inventory_item(item_type: String, amount: int) -> int:
	if item_type == "" or amount <= 0:
		return 0
	var room := get_inventory_free(item_type)
	var added := mini(amount, room)
	if added > 0:
		inventory[item_type] = get_inventory_count(item_type) + added
	return added


func remove_inventory_item(item_type: String, amount: int) -> int:
	if item_type == "" or amount <= 0:
		return 0
	var cur := get_inventory_count(item_type)
	var removed := mini(cur, amount)
	var rem := cur - removed
	if rem <= 0:
		inventory.erase(item_type)
	else:
		inventory[item_type] = rem
	return removed


func get_inventory_summary() -> String:
	if inventory.is_empty():
		return ""
	var parts: PackedStringArray = []
	for k_raw in inventory.keys():
		var k := String(k_raw)
		var cnt := int(inventory[k_raw])
		if cnt > 0:
			parts.append("%s %d" % [k.capitalize(), cnt])
			if parts.size() >= 3:
				break
	return ", ".join(parts)


func get_utility_work_mult() -> float:
	var util := Equipment.get_utility(String(equipment.get("utility", "")))
	return float(util.get("work_speed_mult", 1.0))


func get_vision_bonus_m() -> float:
	var util := Equipment.get_utility(String(equipment.get("utility", "")))
	return float(util.get("vision_bonus_m", 0.0))


func take_damage(amount: int) -> void:
	if amount <= 0 or downed:
		return
	var arm := Equipment.get_armor(String(equipment.get("armor", "")))
	var red := float(arm.get("damage_reduction", 0.0))
	var final_dmg := maxi(1, roundi(float(amount) * (1.0 - red)))
	hp = maxi(0, hp - final_dmg)
	morale = maxf(0.0, morale - 3.5 * (AURA_MORALE_DAMAGE_MULT if in_command_aura else 1.0))
	var inj_mult := float(arm.get("injury_chance_mult", 1.0))
	var apply_inj := false
	if inj_mult >= 0.999:
		apply_inj = final_dmg >= 10 and injuries.size() < 3
	else:
		var roll := (hp + final_dmg) % 100
		apply_inj = final_dmg >= 10 and injuries.size() < 3 and roll < roundi(100.0 * inj_mult) and (inj_mult > 0.25 or final_dmg >= 14)
	if apply_inj:
		if (hp + final_dmg) % 2 == 0:
			add_injury("leg_wound", "Leg Wound", "leg", 2.5, 0.65)
		else:
			add_injury("torso_cut", "Torso Cut", "torso", 2.0, 0.90)
	if hp <= 0:
		downed = true
		is_drafted = false
		current_job_id = ""
		carrying_pawn_id = ""
		active_need_goal = ""
		attack_target = {}
		pending_mount_vehicle = {}
		pending_interact_entity = {}
		clear_navigation()
		state = State.IDLE


func add_injury(
	injury_id: String,
	label: String,
	part: String = "leg",
	remaining_days: float = 2.0,
	move_mult: float = 0.65
) -> void:
	for inj: Dictionary in injuries:
		if String(inj.get("id", "")) == injury_id:
			inj["remaining_days"] = maxf(float(inj.get("remaining_days", 0.0)), remaining_days)
			inj["treated"] = false
			return
	injuries.append({
		"id": injury_id,
		"label": label,
		"part": part,
		"treated": false,
		"move_mult": move_mult,
		"remaining_days": remaining_days,
	})


func has_untreated_injury() -> bool:
	for inj: Dictionary in injuries:
		if not bool(inj.get("treated", false)):
			return true
	return false


func needs_medical_care() -> bool:
	return downed or has_untreated_injury() or hp < max_hp - 10


func get_move_speed_multiplier() -> float:
	var mult: float = 1.0
	for inj: Dictionary in injuries:
		mult = minf(mult, float(inj.get("move_mult", 1.0)))
	if carrying_pawn_id != "":
		mult *= 0.60
	return clampf(mult, 0.25, 1.0)


func treat_injuries(med_skill: int, used_medkit: bool) -> int:
	var count_treated: int = 0
	for inj: Dictionary in injuries:
		if not bool(inj.get("treated", false)):
			inj["treated"] = true
			if used_medkit:
				inj["remaining_days"] = float(inj.get("remaining_days", 1.0)) * 0.5
			count_treated += 1
	var base_heal: int = 30 if used_medkit else 12
	var skill_bonus: int = maxi(0, med_skill) * 2
	heal(base_heal + skill_bonus)
	return count_treated


func step_injuries(dt: float, in_bed: bool) -> void:
	if injuries.is_empty():
		return
	var day_rate: float = (1.0 / 180.0) * (2.0 if in_bed else 1.0)
	for i in range(injuries.size() - 1, -1, -1):
		var inj: Dictionary = injuries[i]
		var treat_mult: float = 1.5 if bool(inj.get("treated", false)) else 0.7
		var rem: float = float(inj.get("remaining_days", 0.0)) - dt * day_rate * treat_mult
		inj["remaining_days"] = rem
		if rem <= 0.0:
			injuries.remove_at(i)


func heal(amount: int) -> void:
	if amount <= 0:
		return
	hp = mini(max_hp, hp + amount)
	if downed and hp >= 25:
		downed = false


func clear_navigation() -> void:
	nav_path_tiles.clear()
	target_world_pos = null
	if state == State.MOVING:
		state = State.IDLE


func get_state_label() -> String:
	if is_prisoner:
		return "Prisoner"
	if downed:
		return "Downed"
	if is_on_strike:
		return "On Strike"
	if on_expedition:
		return "Expedition"
	match state:
		State.IDLE:
			return "Drafted" if is_drafted else "Idle"
		State.MOVING:
			if active_need_goal == "eat":
				return "Hungry"
			if active_need_goal == "sleep":
				return "Tired"
			return "Moving"
		State.WORKING:
			return "Working"
		State.FIGHTING:
			return "Fighting"
		State.SLEEPING:
			return "Sleeping"
		_:
			return "Unknown"


func to_dict() -> Dictionary:
	var nav_arr: Array = []
	for nt: Vector2i in nav_path_tiles:
		nav_arr.append([nt.x, nt.y])
	return {
		"pawn_id": pawn_id,
		"display_name": display_name,
		"role_title": role_title,
		"profession": profession,
		"pos": pos.to_dict() if pos != null else {},
		"facing_x": facing.x,
		"facing_y": facing.y,
		"state": state,
		"is_leader": is_leader,
		"renown": renown,
		"loyalty": loyalty,
		"is_on_strike": is_on_strike,
		"is_prisoner": is_prisoner,
		"recruit_progress": recruit_progress,
		"recruit_requirement": recruit_requirement.duplicate(true),
		"leader_skills": leader_skills.duplicate(true),
		"ammo_count": ammo_count,
		"combat_stance": combat_stance,
		"tactical_order": tactical_order,
		"order_anchor_tile": [order_anchor_tile.x, order_anchor_tile.y],
		"patrol_point_a": [patrol_point_a.x, patrol_point_a.y],
		"patrol_point_b": [patrol_point_b.x, patrol_point_b.y],
		"patrol_heading_b": patrol_heading_b,
		"is_drafted": is_drafted,
		"is_escort": is_escort,
		"palette_variant": palette_variant,
		"skin_id": skin_id,
		"hp": hp,
		"max_hp": max_hp,
		"hunger": hunger,
		"rest": rest,
		"morale": morale,
		"downed": downed,
		"died_at_elapsed": died_at_elapsed,
		"skills": skills.duplicate(),
		"work_priorities": work_priorities.duplicate(),
		"equipment": equipment.duplicate(),
		"carrying_item_id": carrying_item_id,
		"carrying_count": carrying_count,
		"carrying_pawn_id": carrying_pawn_id,
		"inventory": inventory.duplicate(true),
		"current_job_id": current_job_id,
		"active_need_goal": active_need_goal,
		"need_target_tile": [need_target_tile.x, need_target_tile.y],
		"attack_cooldown_sec": attack_cooldown_sec,
		"starve_accum_sec": starve_accum_sec,
		"heal_accum_sec": heal_accum_sec,
		"nav_path_tiles": nav_arr,
		"injuries": injuries.duplicate(true),
		"traits": traits.duplicate(),
		"memories": memories.duplicate(true),
		"opinions": opinions.duplicate(true),
		"schedule": schedule.duplicate(),
		"allowed_area": allowed_area,
		"is_defender": is_defender,
		"on_expedition": on_expedition,
		"expedition_id": expedition_id,
	}


static func from_dict(data: Dictionary) -> ColonistPawn:
	var p_pos := WorldPosition.from_dict(data.get("pos", {}))
	var pawn := ColonistPawn.new(
		String(data.get("pawn_id", "colonist_01")),
		String(data.get("display_name", "Survivor")),
		p_pos,
		int(data.get("palette_variant", 0))
	)
	pawn.role_title = String(data.get("role_title", "Survivor"))
	pawn.skin_id = String(data.get("skin_id", "default"))
	pawn.profession = String(data.get("profession", ""))
	pawn.facing = Vector2(float(data.get("facing_x", 1.0)), float(data.get("facing_y", 0.0)))
	pawn.state = int(data.get("state", State.IDLE))
	pawn.is_leader = bool(data.get("is_leader", false))
	pawn.renown = int(data.get("renown", 0))
	pawn.loyalty = float(data.get("loyalty", 80.0))
	pawn.is_on_strike = bool(data.get("is_on_strike", false))
	pawn.is_prisoner = bool(data.get("is_prisoner", false))
	pawn.recruit_progress = float(data.get("recruit_progress", 0.0))
	if data.has("recruit_requirement") and data["recruit_requirement"] is Dictionary:
		pawn.recruit_requirement = (data["recruit_requirement"] as Dictionary).duplicate(true)
	if data.has("leader_skills") and data["leader_skills"] is Dictionary:
		pawn.leader_skills = (data["leader_skills"] as Dictionary).duplicate(true)
	pawn.ammo_count = int(data.get("ammo_count", 0))
	pawn.combat_stance = int(data.get("combat_stance", CombatStance.DEFENSIVE))
	pawn.tactical_order = int(data.get("tactical_order", TacticalOrder.NONE))
	if data.has("order_anchor_tile") and data["order_anchor_tile"] is Array and (data["order_anchor_tile"] as Array).size() >= 2:
		var oa := data["order_anchor_tile"] as Array
		pawn.order_anchor_tile = Vector2i(int(oa[0]), int(oa[1]))
	if data.has("patrol_point_a") and data["patrol_point_a"] is Array and (data["patrol_point_a"] as Array).size() >= 2:
		var pa := data["patrol_point_a"] as Array
		pawn.patrol_point_a = Vector2i(int(pa[0]), int(pa[1]))
	if data.has("patrol_point_b") and data["patrol_point_b"] is Array and (data["patrol_point_b"] as Array).size() >= 2:
		var pb := data["patrol_point_b"] as Array
		pawn.patrol_point_b = Vector2i(int(pb[0]), int(pb[1]))
	pawn.patrol_heading_b = bool(data.get("patrol_heading_b", true))
	pawn.is_drafted = bool(data.get("is_drafted", false))
	pawn.is_escort = bool(data.get("is_escort", false))
	pawn.player_controlled = false
	pawn.hp = int(data.get("hp", 100))
	pawn.max_hp = int(data.get("max_hp", 100))
	pawn.hunger = float(data.get("hunger", 100.0))
	pawn.rest = float(data.get("rest", 100.0))
	pawn.morale = float(data.get("morale", 85.0))
	pawn.downed = bool(data.get("downed", false))
	pawn.died_at_elapsed = float(data.get("died_at_elapsed", -1.0))
	if data.has("skills") and data["skills"] is Dictionary:
		pawn.skills = (data["skills"] as Dictionary).duplicate()
	if data.has("work_priorities") and data["work_priorities"] is Dictionary:
		pawn.work_priorities = (data["work_priorities"] as Dictionary).duplicate()
	if data.has("equipment") and data["equipment"] is Dictionary:
		pawn.equipment = (data["equipment"] as Dictionary).duplicate()
	pawn.carrying_item_id = String(data.get("carrying_item_id", ""))
	pawn.carrying_count = int(data.get("carrying_count", 0))
	pawn.carrying_pawn_id = String(data.get("carrying_pawn_id", ""))
	pawn.inventory.clear()
	if data.has("inventory") and data["inventory"] is Dictionary:
		var inv_in := data["inventory"] as Dictionary
		for ik in inv_in.keys():
			var iv := int(inv_in[ik])
			if iv > 0:
				pawn.inventory[String(ik)] = mini(iv, MAX_PER_TYPE_INVENTORY)
	pawn.current_job_id = String(data.get("current_job_id", ""))
	pawn.active_need_goal = String(data.get("active_need_goal", ""))
	if data.has("need_target_tile") and data["need_target_tile"] is Array and (data["need_target_tile"] as Array).size() >= 2:
		var ntt := data["need_target_tile"] as Array
		pawn.need_target_tile = Vector2i(int(ntt[0]), int(ntt[1]))
	pawn.attack_cooldown_sec = float(data.get("attack_cooldown_sec", 0.0))
	pawn.starve_accum_sec = float(data.get("starve_accum_sec", 0.0))
	pawn.heal_accum_sec = float(data.get("heal_accum_sec", 0.0))
	pawn.nav_path_tiles.clear()
	for raw_nt in data.get("nav_path_tiles", []):
		if raw_nt is Array and (raw_nt as Array).size() >= 2:
			var nta := raw_nt as Array
			pawn.nav_path_tiles.append(Vector2i(int(nta[0]), int(nta[1])))
	pawn.injuries.clear()
	for raw_inj in data.get("injuries", []):
		if raw_inj is Dictionary:
			pawn.injuries.append((raw_inj as Dictionary).duplicate(true))
	if data.has("traits") and data["traits"] is Array:
		pawn.traits.clear()
		for raw_tr in data["traits"]:
			pawn.traits.append(String(raw_tr))
	if data.has("memories") and data["memories"] is Array:
		pawn.memories.clear()
		for raw_mem in data["memories"]:
			if raw_mem is Dictionary:
				pawn.memories.append((raw_mem as Dictionary).duplicate(true))
	if data.has("opinions") and data["opinions"] is Dictionary:
		pawn.opinions = (data["opinions"] as Dictionary).duplicate(true)
	if data.has("schedule") and data["schedule"] is Array and (data["schedule"] as Array).size() == 24:
		pawn.schedule.clear()
		for h_val in data["schedule"]:
			pawn.schedule.append(int(h_val))
	pawn.allowed_area = String(data.get("allowed_area", "UNRESTRICTED"))
	pawn.is_defender = bool(data.get("is_defender", false))
	pawn.on_expedition = bool(data.get("on_expedition", false))
	pawn.expedition_id = String(data.get("expedition_id", ""))
	return pawn
