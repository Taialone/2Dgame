class_name CommanderBarHud
extends RefCounted
## Clean 2-layer UI bar for Surviving-the-Aftermath flow:
## - Field Mode (default on F5): compact escort status [Q], Commander [B], Save/Load
## - Commander Overlay ([B]/[Tab]): 4 high-level buttons (Build / Claim / Demolish / People) + Advanced RTS toggle.

const RoleDirector = preload("res://src/colony/jobs/colony_role_director.gd")
const GameI18n = preload("res://src/colony/ui/game_i18n.gd")

const PROFESSIONS: Array[String] = ["engineer", "gatherer", "botanist_cook", "medic", "soldier"]
const PROF_LABELS: Dictionary = {
	"engineer": "Engineer",
	"gatherer": "Gatherer",
	"botanist_cook": "Botanist",
	"medic": "Medic",
	"soldier": "Soldier",
	"leader": "Leader",
}


static func draw_field_or_commander_bar(
	hud: ColonyHud,
	canvas: CanvasItem,
	font: Font,
	viewport_size: Vector2,
	colonists: Array[ColonistPawn],
	commander_active: bool
) -> bool:
	if hud == null or not hud.field_mode:
		return false
	hud._button_rects.clear()
	var bar_y := viewport_size.y - 102.0
	var x := 16.0
	var btn_h := 28.0
	var gap := 6.0

	if not hud.commander_overlay_open:
		var stance_idx := int(canvas.escort_stance) if ("escort_stance" in canvas) else 0
		var stance_lbls: Array[String] = [GameI18n.t("stance_follow"), GameI18n.t("stance_hold"), GameI18n.t("stance_engage")]
		var esc_count := 0
		for cp: ColonistPawn in colonists:
			if cp != null and cp.is_escort and not cp.downed:
				esc_count += 1

		var cmd_rect := Rect2(x, bar_y, 152.0, btn_h)
		canvas.draw_rect(cmd_rect, Color(0.12, 0.22, 0.24, 0.94))
		canvas.draw_rect(cmd_rect, Color("f5d27a"), false, 1.4)
		canvas.draw_string(font, cmd_rect.position + Vector2(10, 19), GameI18n.t("hud_commander"), HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color("f5d27a"))
		hud._button_rects.append({"rect": cmd_rect, "kind": "commander_overlay_toggle"})
		x += 152.0 + gap

		var esc_rect := Rect2(x, bar_y, 186.0, btn_h)
		canvas.draw_rect(esc_rect, Color(0.08, 0.14, 0.16, 0.92))
		canvas.draw_rect(esc_rect, Color("63e0e8"), false, 1.2)
		canvas.draw_string(font, esc_rect.position + Vector2(10, 19), "%s: %s (%d)" % [GameI18n.t("hud_escort"), stance_lbls[clampi(stance_idx, 0, 2)], esc_count], HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color("63e0e8"))
		hud._button_rects.append({"rect": esc_rect, "kind": "cycle_escort_stance"})
		x += 186.0 + gap

		var fac_rect := Rect2(x, bar_y, 108.0, btn_h)
		canvas.draw_rect(fac_rect, Color(0.16, 0.22, 0.28, 0.95) if hud.show_factions_tab else Color(0.06, 0.09, 0.10, 0.92))
		canvas.draw_rect(fac_rect, Color("f5d27a") if hud.show_factions_tab else Color(0.55, 0.65, 0.62, 0.55), false, 1.2)
		canvas.draw_string(font, fac_rect.position + Vector2(10, 19), GameI18n.t("hud_enclaves"), HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color("f4f1de"))
		hud._button_rects.append({"rect": fac_rect, "kind": "factions_toggle"})
		x += 108.0 + gap

		var set_rect := Rect2(x, bar_y, 88.0, btn_h)
		canvas.draw_rect(set_rect, Color(0.08, 0.12, 0.14, 0.92))
		canvas.draw_rect(set_rect, Color("97aaa4"), false, 1.2)
		canvas.draw_string(font, set_rect.position + Vector2(10, 19), GameI18n.t("hud_settings"), HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color("e0dfca"))
		hud._button_rects.append({"rect": set_rect, "kind": "open_settings"})
		x += 88.0 + gap

		var save_rect := Rect2(x, bar_y, 58.0, btn_h)
		canvas.draw_rect(save_rect, Color(0.06, 0.12, 0.10, 0.92))
		canvas.draw_rect(save_rect, Color("8bd48b"), false, 1.2)
		canvas.draw_string(font, save_rect.position + Vector2(10, 19), GameI18n.t("hud_save"), HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color("8bd48b"))
		hud._button_rects.append({"rect": save_rect, "kind": "save_game"})
		x += 58.0 + gap

		var load_rect := Rect2(x, bar_y, 58.0, btn_h)
		canvas.draw_rect(load_rect, Color(0.06, 0.10, 0.14, 0.92))
		canvas.draw_rect(load_rect, Color("63e0e8"), false, 1.2)
		canvas.draw_string(font, load_rect.position + Vector2(10, 19), GameI18n.t("hud_load"), HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color("63e0e8"))
		hud._button_rects.append({"rect": load_rect, "kind": "load_game"})
		x += 58.0 + gap
		hud.draw_skin_button_and_picker(canvas, font, viewport_size, colonists, x, bar_y, btn_h)
		return true

	# Commander Overlay: 4 high-level actions + Advanced RTS fallback
	var back_rect := Rect2(x, bar_y, 134.0, btn_h)
	canvas.draw_rect(back_rect, Color(0.28, 0.22, 0.06, 0.95) if not commander_active else Color(0.08, 0.12, 0.14, 0.92))
	canvas.draw_rect(back_rect, Color("ffd34d"), false, 1.4)
	canvas.draw_string(font, back_rect.position + Vector2(10, 19), GameI18n.t("hud_field_mode"), HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color("ffd34d"))
	hud._button_rects.append({"rect": back_rect, "kind": "commander_overlay_toggle"})
	x += 134.0 + gap

	var build_open: bool = hud.active_category == ColonyHud.ArchitectCategory.STRUCTURE or hud.active_category == ColonyHud.ArchitectCategory.FURNITURE
	var b_rect := Rect2(x, bar_y, 94.0, btn_h)
	canvas.draw_rect(b_rect, Color(0.14, 0.24, 0.26, 0.95) if build_open else Color(0.05, 0.08, 0.09, 0.92))
	canvas.draw_rect(b_rect, Color("f5d27a") if build_open else Color(0.55, 0.65, 0.62, 0.55), false, 1.2)
	canvas.draw_string(font, b_rect.position + Vector2(12, 19), GameI18n.t("hud_build"), HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color("f4f1de"))
	hud._button_rects.append({"rect": b_rect, "kind": "category", "id": ColonyHud.ArchitectCategory.STRUCTURE})
	x += 94.0 + gap

	var furn_rect := Rect2(x, bar_y, 98.0, btn_h)
	var furn_open: bool = hud.active_category == ColonyHud.ArchitectCategory.FURNITURE
	canvas.draw_rect(furn_rect, Color(0.14, 0.24, 0.26, 0.95) if furn_open else Color(0.05, 0.08, 0.09, 0.92))
	canvas.draw_rect(furn_rect, Color("f5d27a") if furn_open else Color(0.55, 0.65, 0.62, 0.55), false, 1.2)
	canvas.draw_string(font, furn_rect.position + Vector2(10, 19), GameI18n.t("hud_furniture"), HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color("f4f1de"))
	hud._button_rects.append({"rect": furn_rect, "kind": "category", "id": ColonyHud.ArchitectCategory.FURNITURE})
	x += 98.0 + gap

	var claim_rect := Rect2(x, bar_y, 118.0, btn_h)
	var claim_on: bool = hud.selected_tool_id == "adapt_building"
	canvas.draw_rect(claim_rect, Color(0.14, 0.26, 0.20, 0.95) if claim_on else Color(0.05, 0.08, 0.09, 0.92))
	canvas.draw_rect(claim_rect, Color("63e084") if claim_on else Color(0.55, 0.65, 0.62, 0.55), false, 1.2)
	canvas.draw_string(font, claim_rect.position + Vector2(10, 19), GameI18n.t("hud_claim"), HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color("f4f1de"))
	hud._button_rects.append({"rect": claim_rect, "kind": "tool", "id": "adapt_building"})
	x += 118.0 + gap

	var dem_rect := Rect2(x, bar_y, 118.0, btn_h)
	var dem_on: bool = hud.selected_tool_id == "demolish_building"
	canvas.draw_rect(dem_rect, Color(0.28, 0.14, 0.10, 0.95) if dem_on else Color(0.05, 0.08, 0.09, 0.92))
	canvas.draw_rect(dem_rect, Color("e6a952") if dem_on else Color(0.55, 0.65, 0.62, 0.55), false, 1.2)
	canvas.draw_string(font, dem_rect.position + Vector2(10, 19), GameI18n.t("hud_demolish"), HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color("f4f1de"))
	hud._button_rects.append({"rect": dem_rect, "kind": "tool", "id": "demolish_building"})
	x += 118.0 + gap

	var ppl_rect := Rect2(x, bar_y, 92.0, btn_h)
	canvas.draw_rect(ppl_rect, Color(0.16, 0.22, 0.28, 0.95) if hud.show_people_tab else Color(0.05, 0.08, 0.09, 0.92))
	canvas.draw_rect(ppl_rect, Color("63e0e8") if hud.show_people_tab else Color(0.55, 0.65, 0.62, 0.55), false, 1.2)
	canvas.draw_string(font, ppl_rect.position + Vector2(12, 19), GameI18n.t("hud_people"), HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color("f4f1de"))
	hud._button_rects.append({"rect": ppl_rect, "kind": "people_tab_toggle"})

	if hud.active_category != ColonyHud.ArchitectCategory.NONE and ColonyHud.TOOLS_BY_CATEGORY.has(hud.active_category):
		var tools: Array = ColonyHud.TOOLS_BY_CATEGORY[hud.active_category]
		var tx := 16.0
		var ty := bar_y - 34.0
		for tool_def in tools:
			var tid := String((tool_def as Dictionary)["id"])
			var label := String((tool_def as Dictionary)["label"])
			var tw := maxf(130.0, font.get_string_size(label, HORIZONTAL_ALIGNMENT_LEFT, -1, 12).x + 20.0)
			var trect := Rect2(tx, ty, tw, btn_h)
			var active := hud.selected_tool_id == tid
			canvas.draw_rect(trect, Color(0.16, 0.26, 0.20, 0.95) if active else Color(0.05, 0.08, 0.09, 0.90))
			canvas.draw_rect(trect, Color("63e0e8") if active else Color(0.50, 0.60, 0.58, 0.50), false, 1.2)
			canvas.draw_string(font, trect.position + Vector2(8, 19), label, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color("f4f1de"))
			hud._button_rects.append({"rect": trect, "kind": "tool", "id": tid})
			tx += tw + gap

	if hud.show_people_tab and not colonists.is_empty():
		_draw_people_panel(hud, canvas, font, bar_y - 42.0, colonists)
	return true


static func _draw_people_panel(
	hud: ColonyHud,
	canvas: CanvasItem,
	font: Font,
	bottom_y: float,
	colonists: Array[ColonistPawn]
) -> void:
	var panel_w := 560.0
	var row_h := 28.0
	var panel_h := 36.0 + float(colonists.size()) * row_h
	var r := Rect2(16.0, bottom_y - panel_h, panel_w, panel_h)
	hud._people_panel_rect = r
	canvas.draw_rect(r, Color(0.04, 0.06, 0.08, 0.94))
	canvas.draw_rect(r, Color("63e0e8"), false, 1.4)
	canvas.draw_string(font, r.position + Vector2(12, 21), "PEOPLE & ROLES (Click Role to Reassign · Escort · Workplace)", HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color("f5d27a"))

	var y := r.position.y + 32.0
	for i in colonists.size():
		var c := colonists[i]
		if c == null:
			continue
		var pname := c.display_name
		var prof_lbl := String(PROF_LABELS.get(c.profession, "Worker"))
		canvas.draw_string(font, Vector2(r.position.x + 12.0, y + 18.0), pname, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color("f4f1de"))

		var role_r := Rect2(r.position.x + 140.0, y + 2.0, 118.0, 22.0)
		canvas.draw_rect(role_r, Color(0.10, 0.16, 0.20, 0.95))
		canvas.draw_rect(role_r, Color("8bd48b"), false, 1.0)
		canvas.draw_string(font, role_r.position + Vector2(8, 15), prof_lbl, HORIZONTAL_ALIGNMENT_LEFT, -1, 11, Color("8bd48b"))
		if not c.is_leader:
			hud._button_rects.append({"rect": role_r, "kind": "people_cycle_role", "pawn_idx": i})

		if not c.is_leader:
			var esc_r := Rect2(r.position.x + 270.0, y + 2.0, 124.0, 22.0)
			canvas.draw_rect(esc_r, Color(0.12, 0.24, 0.28, 0.95) if c.is_escort else Color(0.07, 0.10, 0.12, 0.90))
			canvas.draw_rect(esc_r, Color("63e0e8") if c.is_escort else Color(0.45, 0.55, 0.52, 0.55), false, 1.0)
			canvas.draw_string(font, esc_r.position + Vector2(8, 15), "Escort: ON" if c.is_escort else "Follow Me", HORIZONTAL_ALIGNMENT_LEFT, -1, 11, Color("f4f1de"))
			hud._button_rects.append({"rect": esc_r, "kind": "people_toggle_escort", "pawn_idx": i})

			var wp_r := Rect2(r.position.x + 406.0, y + 2.0, 138.0, 22.0)
			var wp_id := String(c.get_meta("workplace_building_id", ""))
			canvas.draw_rect(wp_r, Color(0.18, 0.16, 0.08, 0.95) if wp_id != "" else Color(0.07, 0.10, 0.12, 0.90))
			canvas.draw_rect(wp_r, Color("e6a952"), false, 1.0)
			canvas.draw_string(font, wp_r.position + Vector2(8, 15), "At Workplace" if wp_id != "" else "Assign Bldg", HORIZONTAL_ALIGNMENT_LEFT, -1, 11, Color("f5d27a"))
			hud._button_rects.append({"rect": wp_r, "kind": "people_assign_workplace", "pawn_idx": i})
		y += row_h


static func next_profession(current_prof: String) -> String:
	var idx := PROFESSIONS.find(current_prof)
	return PROFESSIONS[(idx + 1) % PROFESSIONS.size()]
