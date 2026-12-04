class_name ColonyProgression
extends RefCounted
## Base Development Milestones (Tiers 1 -> 3) giving clear survival goals and colony buffs.

const Leadership = preload("res://src/colony/pawn/colony_leadership.gd")
const NeedsPanelRenderer = preload("res://scripts/ui/needs_panel_renderer.gd")

var current_tier: int = 1
var looted_containers_count: int = 0
var work_speed_mult: float = 1.0


func to_dict() -> Dictionary:
	return {
		"current_tier": current_tier,
		"looted_containers_count": looted_containers_count,
		"work_speed_mult": work_speed_mult,
	}


func from_dict(data: Dictionary) -> void:
	current_tier = clampi(int(data.get("current_tier", 1)), 1, 4)
	looted_containers_count = maxi(0, int(data.get("looted_containers_count", 0)))
	work_speed_mult = clampf(float(data.get("work_speed_mult", 1.0)), 1.0, 1.5)


func get_tier_title() -> String:
	match current_tier:
		1:
			return "TIER 1 · SURVIVOR CAMP"
		2:
			return "TIER 2 · FORTIFIED OUTPOST"
		3:
			return "TIER 3 · SELF-SUSTAINING HAVEN"
		_:
			return "COLONY ESTABLISHED"


func _count_looted_entities(sim: WorldSimulation) -> int:
	var n := looted_containers_count
	if sim != null and sim.streamer != null:
		for d: Variant in sim.streamer.entity_deltas.values():
			if d is Dictionary and bool((d as Dictionary).get("looted", false)):
				n += 1
	return n


func _count_adapted_buildings(sim: WorldSimulation) -> int:
	var n := 0
	if sim != null and sim.streamer != null:
		for d: Variant in sim.streamer.entity_deltas.values():
			if d is Dictionary and String((d as Dictionary).get("adapted_role", "")) != "":
				n += 1
	return n


func _count_structures(sim: WorldSimulation, ids: Array[String]) -> int:
	var n := 0
	if sim != null and sim.streamer != null:
		for st: Variant in sim.streamer.placed_structures.values():
			if st is Dictionary and String((st as Dictionary).get("id", "")) in ids:
				n += 1
	return n


func get_goals(map: Node2D) -> Array[Dictionary]:
	if map == null or map.sim == null:
		return []
	var sp_tiles: int = map.zones.get_tiles_of_type(ZoneManager.ZoneType.STOCKPILE, 0).size()
	var looted := _count_looted_entities(map.sim)
	var ledger: Dictionary = map.sim.get_colony_resource_ledger(map.zones)
	var tot: Dictionary = ledger.get("total", {}) as Dictionary
	var sp: Dictionary = ledger.get("stockpile", {}) as Dictionary
	var wood_have := int(tot.get("wood", 0))
	var food_sp := int(sp.get("food", 0)) + int(sp.get("meal", 0))
	var scrap_sp := int(sp.get("scrap", 0))
	var col_cnt: int = map.colonists.size()

	if current_tier == 1:
		return [
			{"label": "Stockpile [P] (%d/4)" % mini(sp_tiles, 4), "done": sp_tiles >= 4},
			{"label": "Loot containers (%d/2)" % mini(looted, 2), "done": looted >= 2},
			{"label": "Gather Wood (%d/15)" % mini(wood_have, 15), "done": wood_have >= 15},
		]
	elif current_tier == 2:
		var beds_or_adapt := _count_adapted_buildings(map.sim) + _count_structures(map.sim, ["bed"])
		var defs := _count_structures(map.sim, ["wood_wall", "metal_wall", "sandbag", "spike_trap", "gate", "watchtower"])
		return [
			{"label": "Adapt Bldg or Bed (%d/1)" % mini(beds_or_adapt, 1), "done": beds_or_adapt >= 1},
			{"label": "Survivors (%d/2)" % mini(col_cnt, 2), "done": col_cnt >= 2},
			{"label": "Build Defenses (%d/4)" % mini(defs, 4), "done": defs >= 4},
		]
	elif current_tier == 3:
		var stations := _count_structures(map.sim, ["workbench", "generator"])
		var days := int(map.storyteller.survival_days) if map.storyteller != null else 1
		return [
			{"label": "Workbench/Generator (%d/1)" % mini(stations, 1), "done": stations >= 1},
			{"label": "Stock Food/Scrap (%d/25, %d/15)" % [mini(food_sp, 25), mini(scrap_sp, 15)], "done": food_sp >= 25 and scrap_sp >= 15},
			{"label": "4 Colonists or Day 3", "done": col_cnt >= 4 or days >= 3},
		]
	return []


func evaluate(map: Node2D) -> bool:
	if map == null or current_tier > 3:
		return false
	var goals := get_goals(map)
	if goals.is_empty():
		return false
	for g: Dictionary in goals:
		if not bool(g.get("done", false)):
			return false

	var renown_bonus := 15 if current_tier == 1 else (25 if current_tier == 2 else 50)
	var mood_bonus := 6.0 if current_tier == 1 else (8.0 if current_tier == 2 else 10.0)
	Leadership.add_renown(map.colonists, renown_bonus)
	for cp: ColonistPawn in map.colonists:
		if cp != null:
			cp.morale = minf(100.0, cp.morale + mood_bonus)
	var completed := current_tier
	current_tier += 1
	if current_tier == 2:
		work_speed_mult = 1.05
	elif current_tier == 3:
		work_speed_mult = 1.10
	else:
		work_speed_mult = 1.15
	map.last_event_msg = "Milestone Tier %d Complete! +%d Renown & +%d Mood" % [completed, renown_bonus, int(mood_bonus)]
	return true


func draw_tracker(map: Node2D, font: Font, vp: Vector2) -> void:
	if map == null or font == null or not map.isometric_mode or current_tier > 3:
		if map != null and "colony_hud" in map and map.colony_hud != null:
			map.colony_hud._tracker_panel_rect = Rect2()
		return
	var goals := get_goals(map)
	var w := 276.0
	var h := 44.0 + float(goals.size()) * 20.0 + 14.0
	var top_y := 16.0
	if "colony_hud" in map and map.colony_hud != null and map.colony_hud._inspect_panel_rect.has_area():
		top_y = map.colony_hud._inspect_panel_rect.end.y + 8.0
	var pos := Vector2(vp.x - w - 16.0, top_y)
	if "colony_hud" in map and map.colony_hud != null:
		map.colony_hud._tracker_panel_rect = Rect2(pos, Vector2(w, h))
	NeedsPanelRenderer.draw_quest_tracker_frame(map, Rect2(pos, Vector2(w, h)))
	map.draw_string(font, pos + Vector2(20.0, 36.0), get_tier_title(), HORIZONTAL_ALIGNMENT_LEFT, int(w - 36.0), 11, Color("f5d27a"))
	for i in goals.size():
		var g: Dictionary = goals[i]
		var done := bool(g.get("done", false))
		var col := Color("7ad46e") if done else Color("d6ddd4")
		var gy := 56.0 + float(i) * 20.0
		var q_ic := NeedsPanelRenderer.get_hud_icon("quest_done" if done else "quest_todo")
		if q_ic != null:
			map.draw_texture_rect(q_ic, Rect2(pos + Vector2(20.0, gy - 13.0), Vector2(16.0, 16.0)), false)
			map.draw_string(font, pos + Vector2(40.0, gy), String(g["label"]), HORIZONTAL_ALIGNMENT_LEFT, int(w - 56.0), 11, col)
		else:
			var prefix := "[x] " if done else "[ ] "
			map.draw_string(font, pos + Vector2(20.0, gy), prefix + String(g["label"]), HORIZONTAL_ALIGNMENT_LEFT, int(w - 36.0), 11, col)
