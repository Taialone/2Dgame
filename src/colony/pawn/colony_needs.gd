class_name ColonyNeeds
extends RefCounted
## Milestone 7 Survival Needs system (Hunger, Rest, Morale, Health).
## Drives autonomous eating from ground/stockpile food and sleeping in beds at night.

const Navigation = preload("res://src/colony/pawn/colony_navigation.gd")

const HUNGER_DECAY_PER_SEC := 0.20
const REST_DECAY_AWAKE_PER_SEC := 0.16
const REST_GAIN_BED_PER_SEC := 7.0
const REST_GAIN_GROUND_PER_SEC := 4.2
const HUNGER_SEEK_THRESHOLD := 32.0
const REST_SEEK_THRESHOLD := 28.0
const REST_NIGHT_SEEK_THRESHOLD := 52.0
const FOOD_RESTORE_AMOUNT := 60.0
const NEED_UNSET := Vector2i(2147483647, 2147483647)


static func step_pawn_needs(
	pawn: ColonistPawn,
	dt: float,
	sim: WorldSimulation,
	zones: ZoneManager,
	room_detector: EnclosedRoomDetector,
	scheduler: ColonyJobScheduler,
	is_night: bool,
	all_colonists: Array = [],
	hour_of_day: int = -1
) -> Dictionary:
	if pawn == null or sim == null:
		return {"override_work": false, "event_msg": ""}

	if pawn.attack_cooldown_sec > 0.0:
		pawn.attack_cooldown_sec = maxf(0.0, pawn.attack_cooldown_sec - dt)

	var floor_id := pawn.pos.floor_id
	var pawn_tile := pawn.get_tile_coords()
	var on_bed := _is_bed_at(sim, pawn_tile, floor_id)
	var indoors := (room_detector != null and room_detector.has_roof_at(pawn_tile))
	pawn.step_injuries(dt, on_bed)
	ColonyPsychology.step_memories(pawn, dt)

	if pawn.downed:
		pawn.morale = maxf(0.0, pawn.morale - dt * 0.5)
		if on_bed and pawn.hp < pawn.max_hp:
			pawn.heal_accum_sec += dt
			if pawn.heal_accum_sec >= 1.5:
				pawn.heal_accum_sec -= 1.5
				pawn.heal(1)
		return {"override_work": true, "event_msg": ""}

	# Hunger ticks down steadily even while asleep (half speed while sleeping).
	var hunger_mult := 0.5 if pawn.state == ColonistPawn.State.SLEEPING else 1.0
	pawn.hunger = maxf(0.0, pawn.hunger - HUNGER_DECAY_PER_SEC * hunger_mult * dt)
	if pawn.hunger <= 0.0:
		pawn.starve_accum_sec += dt
		pawn.morale = maxf(0.0, pawn.morale - dt * 1.2)
		if pawn.starve_accum_sec >= 3.0:
			pawn.starve_accum_sec -= 3.0
			pawn.take_damage(1)
	else:
		pawn.starve_accum_sec = 0.0

	# Active sleeping recovery
	if pawn.state == ColonistPawn.State.SLEEPING:
		if pawn.is_drafted or pawn.player_controlled:
			pawn.active_need_goal = ""
			pawn.state = ColonistPawn.State.IDLE
			return {"override_work": false, "event_msg": ""}
		var rest_rate := REST_GAIN_BED_PER_SEC if on_bed else REST_GAIN_GROUND_PER_SEC
		if indoors:
			rest_rate += 1.0
		pawn.rest = minf(100.0, pawn.rest + rest_rate * dt)
		pawn.morale = minf(100.0, pawn.morale + (1.4 if on_bed else 0.5) * dt)
		if on_bed and pawn.hp < pawn.max_hp:
			pawn.heal_accum_sec += dt
			if pawn.heal_accum_sec >= 1.2:
				pawn.heal_accum_sec -= 1.2
				pawn.heal(1)
		if pawn.rest >= 96.0:
			if on_bed and indoors:
				ColonyPsychology.add_memory(pawn, "slept_warm_bed", "Slept in warm bed", 6.0, 200.0)
			elif not indoors:
				ColonyPsychology.add_memory(pawn, "slept_outdoors", "Slept outdoors", -10.0, 240.0)
			pawn.active_need_goal = ""
			pawn.need_target_tile = NEED_UNSET
			pawn.state = ColonistPawn.State.IDLE
			return {"override_work": false, "event_msg": "%s woke up rested" % pawn.display_name}
		return {"override_work": true, "event_msg": ""}

	# Awake rest decay & morale drift
	var work_mult := 1.25 if pawn.state == ColonistPawn.State.WORKING else 1.0
	pawn.rest = maxf(0.0, pawn.rest - REST_DECAY_AWAKE_PER_SEC * work_mult * dt)
	var mood_info: Dictionary = ColonyPsychology.compute_mood_breakdown(pawn, all_colonists, indoors, is_night)
	pawn.mood_reasons = mood_info.get("reasons", []) as Array[Dictionary]
	var morale_target: float = float(mood_info.get("target", 78.0))
	pawn.morale = clampf(move_toward(pawn.morale, morale_target, dt * 0.8), 0.0, 100.0)

	if pawn.is_drafted or pawn.player_controlled or pawn.state == ColonistPawn.State.FIGHTING or (pawn.is_leader and bool(pawn.get_meta("lock_player_only", false))):
		return {"override_work": false, "event_msg": ""}

	# 1. Urgent Need: Eat food
	if pawn.hunger <= HUNGER_SEEK_THRESHOLD or pawn.active_need_goal == "eat":
		if pawn.hunger >= 85.0:
			pawn.active_need_goal = ""
		else:
			var food_info := _find_nearest_food_item(sim, zones, pawn_tile, floor_id)
			if not food_info.is_empty():
				var food_tile := food_info["tile"] as Vector2i
				var food_iid := String(food_info["item_id"])
				_release_job(pawn, scheduler)
				pawn.active_need_goal = "eat"
				pawn.need_target_tile = food_tile
				if Navigation.is_adjacent_or_on(pawn_tile, food_tile):
					var food_type: String = String(food_info.get("item_type", "food"))
					var consumed := sim.consume_ground_item(food_iid, 1)
					if consumed > 0:
						var restore: float = 50.0 if food_type == "meal" else FOOD_RESTORE_AMOUNT
						var morale_gain: float = 12.0 if food_type == "meal" else 4.0
						if food_type == "meal":
							ColonyPsychology.add_memory(pawn, "ate_cooked_meal", "Ate cooked meal", 8.0, 180.0)
						pawn.hunger = minf(100.0, pawn.hunger + restore)
						pawn.morale = minf(100.0, pawn.morale + morale_gain)
						pawn.active_need_goal = ""
						pawn.need_target_tile = NEED_UNSET
						pawn.clear_navigation()
						return {"override_work": true, "event_msg": "%s ate %s" % [pawn.display_name, food_type]}
				else:
					_move_toward_need(pawn, sim, food_tile, true)
					return {"override_work": true, "event_msg": ""}
			else:
				pawn.active_need_goal = ""

	# 2. Rest Need: Go sleep in a Bed (or on floor if exhausted <= 15)
	var sched_act: int = ColonySchedule.get_activity_at(pawn, hour_of_day) if hour_of_day >= 0 else ColonySchedule.Activity.ANYTHING
	var wants_sleep := pawn.rest <= REST_SEEK_THRESHOLD or (is_night and pawn.rest <= REST_NIGHT_SEEK_THRESHOLD) or (sched_act == ColonySchedule.Activity.SLEEP and pawn.rest < 88.0)
	if wants_sleep or pawn.active_need_goal == "sleep":
		var bed_tile := _find_nearest_bed_tile(sim, pawn_tile, floor_id)
		var urgent_sleep := pawn.rest <= 20.0
		if bed_tile != NEED_UNSET and (urgent_sleep or pawn.current_job_id == "" or is_night):
			_release_job(pawn, scheduler)
			pawn.active_need_goal = "sleep"
			pawn.need_target_tile = bed_tile
			if pawn_tile == bed_tile:
				pawn.clear_navigation()
				pawn.state = ColonistPawn.State.SLEEPING
				return {"override_work": true, "event_msg": "%s went to sleep in bed" % pawn.display_name}
			_move_toward_need(pawn, sim, bed_tile, false)
			return {"override_work": true, "event_msg": ""}
		elif urgent_sleep and pawn.rest <= 14.0:
			_release_job(pawn, scheduler)
			pawn.clear_navigation()
			pawn.active_need_goal = "sleep"
			pawn.state = ColonistPawn.State.SLEEPING
			return {"override_work": true, "event_msg": "%s collapsed asleep on the ground" % pawn.display_name}

	if pawn.active_need_goal != "":
		pawn.active_need_goal = ""
		pawn.need_target_tile = NEED_UNSET
	if sched_act == ColonySchedule.Activity.RECREATION:
		pawn.morale = minf(100.0, pawn.morale + 0.8 * dt)
		if pawn.current_job_id == "":
			return {"override_work": true, "event_msg": ""}
	return {"override_work": false, "event_msg": ""}


static func _release_job(pawn: ColonistPawn, scheduler: ColonyJobScheduler) -> void:
	if pawn.current_job_id == "" or scheduler == null:
		return
	var ticket := scheduler.get_ticket(pawn.current_job_id)
	if ticket != null:
		ticket.release_reservation()
	pawn.current_job_id = ""
	if pawn.state == ColonistPawn.State.WORKING:
		pawn.state = ColonistPawn.State.IDLE


static func _move_toward_need(pawn: ColonistPawn, sim: WorldSimulation, target_tile: Vector2i, allow_adjacent: bool) -> void:
	if not pawn.nav_path_tiles.is_empty():
		var dest := pawn.nav_path_tiles[pawn.nav_path_tiles.size() - 1]
		if dest == target_tile or (allow_adjacent and Navigation.is_adjacent_or_on(dest, target_tile)):
			return
	var path := Navigation.find_path_to_work_tile(sim, pawn.get_tile_coords(), target_tile, allow_adjacent)
	if not path.is_empty():
		pawn.nav_path_tiles = path
		pawn.state = ColonistPawn.State.MOVING


static func _is_bed_at(sim: WorldSimulation, tile: Vector2i, floor_id: int) -> bool:
	var st := sim.streamer.get_placed_structure(sim.region_id, tile.x, tile.y, floor_id)
	return String(st.get("id", "")) == "bed"


static func _find_nearest_food_item(
	sim: WorldSimulation,
	zones: ZoneManager,
	origin_tile: Vector2i,
	floor_id: int
) -> Dictionary:
	var best: Dictionary = {}
	var best_score := 999999999
	for iid: String in sim.streamer.ground_items.keys():
		var item := sim.streamer.ground_items[iid] as Dictionary
		var itype: String = String(item.get("item_type", ""))
		if (itype != "meal" and itype != "food") or int(item.get("count", 0)) <= 0:
			continue
		if int(item.get("floor_id", 0)) != floor_id:
			continue
		var tile := Vector2i(int(item["tile_x"]), int(item["tile_y"]))
		var dist := absi(tile.x - origin_tile.x) + absi(tile.y - origin_tile.y)
		var in_stock := zones != null and zones.get_zone_at(tile, floor_id) == ZoneManager.ZoneType.STOCKPILE
		var meal_bonus: int = 8 if itype == "meal" else 0
		var score := dist - (4 if in_stock else 0) - meal_bonus
		if score < best_score:
			best_score = score
			best = {"tile": tile, "item_id": iid, "item_type": itype}
	return best


static func _find_nearest_bed_tile(
	sim: WorldSimulation,
	origin_tile: Vector2i,
	floor_id: int
) -> Vector2i:
	var best_tile := NEED_UNSET
	var best_dist := 999999999
	for st: Dictionary in sim.streamer.placed_structures.values():
		if String(st.get("id", "")) != "bed" or int(st.get("floor_id", 0)) != floor_id:
			continue
		var tile := Vector2i(int(st["tile_x"]), int(st["tile_y"]))
		var dist := absi(tile.x - origin_tile.x) + absi(tile.y - origin_tile.y)
		if dist < best_dist:
			best_dist = dist
			best_tile = tile
	return best_tile
