class_name NeedsPanelRenderer
extends RefCounted
## Renders the hand-inked NEEDS character status panel with portrait bezel and 8 status icons.

const BASE_W := 641.0
const BASE_H := 893.0

static var _loaded := false
static var _tex_bg: Texture2D = null
static var _tex_ledger_bg: Texture2D = null
static var _tex_telemetry_bg: Texture2D = null
static var _tex_quest_bg: Texture2D = null
static var _tex_minimap_bg: Texture2D = null
static var _tex_btn_accept: Texture2D = null
static var _tex_btn_decline: Texture2D = null
static var _icons: Dictionary = {}
static var _res_icons: Dictionary = {}


static func _load_png(res_path: String) -> Texture2D:
	if ResourceLoader.exists(res_path):
		var res := ResourceLoader.load(res_path)
		if res is Texture2D:
			return res
	var img := Image.load_from_file(ProjectSettings.globalize_path(res_path))
	if img != null and not img.is_empty():
		return ImageTexture.create_from_image(img)
	return null


static func _ensure_assets() -> void:
	if _loaded:
		return
	_loaded = true
	_tex_bg = _load_png("res://assets/ui/needs_panel_bg.png")
	_tex_ledger_bg = _load_png("res://assets/ui/resource_ledger_bg.png")
	_tex_telemetry_bg = _load_png("res://assets/ui/world_telemetry_bg.png")
	_tex_quest_bg = _load_png("res://assets/ui/quest_tracker_bg.png")
	_tex_minimap_bg = _load_png("res://assets/ui/minimap_frame_bg.png")
	_tex_btn_accept = _load_png("res://assets/ui/btn_accept_frame.png")
	_tex_btn_decline = _load_png("res://assets/ui/btn_decline_frame.png")
	for id: String in [
		"health", "food", "rest", "mood", "wealth", "bag", "loyalty", "traits",
		"gps_pin", "zombie_count", "roof_indoor", "power_bolt",
		"stockpile_crate", "jobs_gear", "quest_done", "quest_todo",
	]:
		var tex := _load_png("res://assets/ui/hud/%s.png" % id)
		if tex != null:
			_icons[id] = tex
	var res_map := {
		"wood": "wood", "scrap": "scrap", "food": "apple", "components": "components",
		"fuel": "fuel", "medkit": "medkit", "ammo": "ammo", "cloth": "cloth",
	}
	for k: String in res_map.keys():
		var rtex := _load_png("res://assets/ui/items/%s.png" % String(res_map[k]))
		if rtex != null:
			_res_icons[k] = rtex


static func draw_resource_ledger_frame(canvas: CanvasItem, rect: Rect2) -> void:
	_ensure_assets()
	if _tex_ledger_bg != null:
		canvas.draw_texture_rect(_tex_ledger_bg, rect, false)
	else:
		canvas.draw_rect(rect, Color(0.04, 0.06, 0.07, 0.92))


static func draw_world_telemetry_frame(canvas: CanvasItem, rect: Rect2) -> void:
	_ensure_assets()
	if _tex_telemetry_bg != null:
		canvas.draw_texture_rect(_tex_telemetry_bg, rect, false)
	else:
		canvas.draw_rect(rect, Color(0.04, 0.06, 0.07, 0.88))


static func draw_quest_tracker_frame(canvas: CanvasItem, rect: Rect2) -> void:
	_ensure_assets()
	if _tex_quest_bg != null:
		canvas.draw_texture_rect(_tex_quest_bg, rect, false)
	else:
		canvas.draw_rect(rect, Color(0.03, 0.06, 0.07, 0.88))


static func draw_minimap_frame(canvas: CanvasItem, rect: Rect2) -> void:
	_ensure_assets()
	if _tex_minimap_bg != null:
		canvas.draw_texture_rect(_tex_minimap_bg, rect, false)
	else:
		canvas.draw_rect(rect, Color(0.04, 0.06, 0.08, 0.90))
		canvas.draw_rect(rect, Color("4b6661"), false, 1.2)


static func draw_accept_button_frame(canvas: CanvasItem, rect: Rect2, disabled: bool = false) -> void:
	_ensure_assets()
	if _tex_btn_accept != null:
		var mod := Color(0.55, 0.58, 0.60, 0.78) if disabled else Color.WHITE
		canvas.draw_texture_rect(_tex_btn_accept, rect, false, mod)
	else:
		canvas.draw_rect(rect, Color(0.14, 0.28, 0.16, 0.95) if not disabled else Color(0.14, 0.16, 0.18, 0.90))
		canvas.draw_rect(rect, Color("8bd48b") if not disabled else Color(0.45, 0.50, 0.52), false, 1.1)


static func draw_decline_button_frame(canvas: CanvasItem, rect: Rect2) -> void:
	_ensure_assets()
	if _tex_btn_decline != null:
		canvas.draw_texture_rect(_tex_btn_decline, rect, false)
	else:
		canvas.draw_rect(rect, Color(0.28, 0.10, 0.10, 0.95))
		canvas.draw_rect(rect, Color("e05a47"), false, 1.1)


static func get_resource_icon(kind: String) -> Texture2D:
	_ensure_assets()
	return _res_icons.get(kind, null) as Texture2D


static func get_hud_icon(id: String) -> Texture2D:
	_ensure_assets()
	return _icons.get(id, null) as Texture2D


static func draw_needs_panel(
	canvas: CanvasItem,
	font: Font,
	selected_pawn: ColonistPawn,
	time_label: String,
	colony_wealth: float,
	carry_str: String,
	carry_col: Color,
	bag_txt: String,
	bag_has_items: bool,
	eq_txt: String,
	trait_str: String
) -> void:
	if canvas == null or font == null or selected_pawn == null:
		return
	_ensure_assets()

	var pos := Vector2(14.0, 188.0)
	var panel_w := 304.0
	var sx := panel_w / BASE_W
	var panel_h := BASE_H * sx

	if _tex_bg != null:
		canvas.draw_texture_rect(_tex_bg, Rect2(pos, Vector2(panel_w, panel_h)), false)
	else:
		canvas.draw_rect(Rect2(pos, Vector2(panel_w, panel_h)), Color(0.06, 0.08, 0.08, 0.92))

	# 1. Top-left Portrait Bezel
	var port_rect := Rect2(pos + Vector2(46.0 * sx, 28.0 * sx), Vector2(114.0 * sx, 114.0 * sx))
	var role_col: Color = selected_pawn.shirt_color if "shirt_color" in selected_pawn else Color("6ea868")
	canvas.draw_rect(port_rect.grow(-4.0 * sx), Color(role_col.r * 0.25, role_col.g * 0.25, role_col.b * 0.25, 0.9), true)
	var pctr := port_rect.get_center()
	canvas.draw_circle(pctr + Vector2(0, -6.0 * sx), 18.0 * sx, Color("d8c4a6"))
	canvas.draw_arc(pctr + Vector2(0, -6.0 * sx), 18.0 * sx, 0.0, TAU, 24, Color("#121312"), 2.0)
	canvas.draw_circle(pctr + Vector2(0, 22.0 * sx), 22.0 * sx, role_col)
	if selected_pawn.is_leader:
		canvas.draw_string(font, port_rect.position + Vector2(6.0 * sx, 16.0 * sx), "★", HORIZONTAL_ALIGNMENT_LEFT, -1, 13, Color("ffd34d"))

	# 2. Top Olive Nameplate (Name, Role, Time, Wealth)
	var name_x := pos.x + 196.0 * sx
	canvas.draw_string(font, Vector2(name_x, pos.y + 66.0 * sx), "%s (%s)" % [selected_pawn.display_name, selected_pawn.role_title], HORIZONTAL_ALIGNMENT_LEFT, int(panel_w - 220.0 * sx), 12, Color("f2ead7"))
	canvas.draw_string(font, Vector2(name_x, pos.y + 98.0 * sx), time_label, HORIZONTAL_ALIGNMENT_LEFT, int(panel_w - 220.0 * sx), 10, Color("c4ccb8"))

	# 3. Wealth & Core 4 Stat Bars with hand-inked icons
	var body_x := pos.x + 24.0
	var row_y := pos.y + 184.0 * sx + 18.0
	var icon_lg := 26.0
	var icon_sm := 24.0

	if _icons.has("wealth"):
		canvas.draw_texture_rect(_icons["wealth"], Rect2(Vector2(body_x, row_y - 18.0), Vector2(icon_lg, icon_lg)), false)
	canvas.draw_string(font, Vector2(body_x + 32.0, row_y), "Wealth: %.0f" % colony_wealth, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color("e6c875"))
	row_y += 29.0

	var bars := [
		["health", "Health", float(selected_pawn.hp) / float(maxi(1, selected_pawn.max_hp)), "%d/%d" % [selected_pawn.hp, selected_pawn.max_hp], Color("8bd48b") if selected_pawn.hp > 45 else Color("e05a47")],
		["food", "Food", selected_pawn.hunger / 100.0, "%.0f%%" % selected_pawn.hunger, Color("e6a952")],
		["rest", "Rest", selected_pawn.rest / 100.0, "%.0f%%" % selected_pawn.rest, Color("63e0e8")],
		["mood", "Mood", selected_pawn.morale / 100.0, "%.0f%%" % selected_pawn.morale, Color("d49ef0")],
	]
	for idx in bars.size():
		var b: Array = bars[idx]
		var icon_id := String(b[0])
		var ratio := clampf(float(b[2]), 0.0, 1.0)
		var col := b[4] as Color
		if _icons.has(icon_id):
			canvas.draw_texture_rect(_icons[icon_id], Rect2(Vector2(body_x, row_y - 18.0), Vector2(icon_lg, icon_lg)), false)
		canvas.draw_string(font, Vector2(body_x + 32.0, row_y), String(b[1]), HORIZONTAL_ALIGNMENT_LEFT, -1, 11, Color("e0dfca"))
		var bar_r := Rect2(body_x + 84.0, row_y - 10.0, 114.0, 11.0)
		canvas.draw_rect(bar_r, Color(0.08, 0.10, 0.11, 0.95))
		canvas.draw_rect(Rect2(bar_r.position, Vector2(bar_r.size.x * ratio, bar_r.size.y)), col)
		canvas.draw_rect(bar_r, Color("#121312"), false, 1.2)
		canvas.draw_string(font, Vector2(bar_r.end.x + 6.0, row_y), String(b[3]), HORIZONTAL_ALIGNMENT_LEFT, -1, 10, col)
		row_y += 27.0

	row_y += 6.0
	# 4. Bag / Carrying row
	if _icons.has("bag"):
		canvas.draw_texture_rect(_icons["bag"], Rect2(Vector2(body_x, row_y - 16.0), Vector2(icon_sm, icon_sm)), false)
	canvas.draw_string(font, Vector2(body_x + 32.0, row_y), carry_str, HORIZONTAL_ALIGNMENT_LEFT, int(panel_w - 72.0), 11, carry_col)
	row_y += 18.0
	canvas.draw_string(font, Vector2(body_x + 32.0, row_y), bag_txt, HORIZONTAL_ALIGNMENT_LEFT, int(panel_w - 72.0), 10, Color("8bd48b") if bag_has_items else Color("85918e"))
	row_y += 24.0

	# 5. Loyalty & Equipment
	if _icons.has("loyalty"):
		canvas.draw_texture_rect(_icons["loyalty"], Rect2(Vector2(body_x, row_y - 16.0), Vector2(icon_sm, icon_sm)), false)
	var loy_txt := "Leader · Loyalty 100%" if selected_pawn.is_leader else ("STRIKE · Loyalty %.0f%%" % selected_pawn.loyalty if selected_pawn.is_on_strike else "Loyalty: %.0f%%" % selected_pawn.loyalty)
	var loy_col := Color("ffd34d") if selected_pawn.is_leader else (Color("e05a47") if selected_pawn.is_on_strike else Color("8bd48b"))
	canvas.draw_string(font, Vector2(body_x + 32.0, row_y), loy_txt, HORIZONTAL_ALIGNMENT_LEFT, int(panel_w - 72.0), 11, loy_col)
	row_y += 18.0
	canvas.draw_string(font, Vector2(body_x + 32.0, row_y), eq_txt, HORIZONTAL_ALIGNMENT_LEFT, int(panel_w - 72.0), 10, Color("9bb6c9"))
	row_y += 23.0

	# 6. Injury (if any)
	if not selected_pawn.injuries.is_empty():
		var inj: Dictionary = selected_pawn.injuries[0]
		var inj_status: String = "Treated" if bool(inj.get("treated", false)) else "Untreated"
		var inj_col: Color = Color("8bd48b") if bool(inj.get("treated", false)) else Color("e05a47")
		canvas.draw_string(font, Vector2(body_x + 4.0, row_y), "%s · %s (%.1fd)" % [String(inj.get("label", "Injury")), inj_status, float(inj.get("remaining_days", 0.0))], HORIZONTAL_ALIGNMENT_LEFT, int(panel_w - 48.0), 10, inj_col)
		row_y += 16.0

	# 7. Traits & Mood reasons
	if trait_str != "":
		if _icons.has("traits"):
			canvas.draw_texture_rect(_icons["traits"], Rect2(Vector2(body_x, row_y - 16.0), Vector2(icon_sm, icon_sm)), false)
		canvas.draw_string(font, Vector2(body_x + 32.0, row_y), "Traits: %s" % trait_str, HORIZONTAL_ALIGNMENT_LEFT, int(panel_w - 72.0), 10, Color("63e0e8"))
		row_y += 18.0

	var max_y := pos.y + panel_h - 18.0
	for r_idx in range(mini(3, selected_pawn.mood_reasons.size())):
		if row_y > max_y:
			break
		var mr: Dictionary = selected_pawn.mood_reasons[r_idx]
		var d_val: float = float(mr.get("delta", 0.0))
		var r_col: Color = Color("8bd48b") if d_val >= 0.0 else Color("e08568")
		var sign_str: String = "+" if d_val >= 0.0 else ""
		canvas.draw_string(font, Vector2(body_x + 32.0, row_y), "%s%.0f %s" % [sign_str, d_val, String(mr.get("label", ""))], HORIZONTAL_ALIGNMENT_LEFT, int(panel_w - 72.0), 10, r_col)
		row_y += 15.0
