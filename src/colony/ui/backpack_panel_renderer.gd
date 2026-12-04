class_name BackpackPanelRenderer
extends RefCounted
## Renders and hit-tests the 5x4 hand-inked backpack inventory popup panel.

const PANEL_ASPECT := 935.0 / 665.0
const COL_XS: Array[float] = [0.0695, 0.2513, 0.4342, 0.6160, 0.7968]
const ROW_YS: Array[float] = [0.2150, 0.3985, 0.5820, 0.7654]
const SLOT_W := 0.1340
const SLOT_H := 0.1414

const C_TEXT := Color("#ece6d8")
const C_AMBER := Color("#e0a938")
const C_MUTED := Color("#9c988b")


static func slot_rect(panel_size: Vector2, idx: int) -> Rect2:
	var col := idx % 5
	var row := idx / 5
	if row < 0 or row >= 4:
		return Rect2()
	return Rect2(
		panel_size.x * COL_XS[col],
		panel_size.y * ROW_YS[row],
		panel_size.x * SLOT_W,
		panel_size.y * SLOT_H
	)


static func hit_test(panel_size: Vector2, mpos: Vector2) -> int:
	for i in range(20):
		if slot_rect(panel_size, i).has_point(mpos):
			return i
	return -1


static func draw_panel(
	c: Control,
	tex_bg: Texture2D,
	stacks: Array[Dictionary],
	hover_idx: int,
	resolve_icon: Callable
) -> void:
	var sz := c.size
	var font := ThemeDB.fallback_font
	# Solid dark backing so the panel is never see-through
	var inner_pad := Vector2(sz.x * 0.035, sz.y * 0.05)
	c.draw_rect(Rect2(inner_pad, sz - inner_pad * 2.0), Color(0.06, 0.08, 0.09, 0.97), true)
	if tex_bg != null:
		c.draw_texture_rect(tex_bg, Rect2(Vector2.ZERO, sz), false)
	else:
		c.draw_rect(Rect2(Vector2.ZERO, sz), C_AMBER, false, 1.5)

	var filled_count := 0
	for st: Dictionary in stacks:
		if not st.is_empty():
			filled_count += 1
	var header_txt := "BACKPACK · %d/20" % mini(20, filled_count)
	c.draw_string(font, Vector2(sz.x * 0.21, sz.y * 0.136), header_txt, HORIZONTAL_ALIGNMENT_LEFT, -1, maxi(14, int(round(sz.y * 0.040))), C_AMBER)

	var hint_txt := "Drag / Shift+Click: Move · [Q] Drop"
	if hover_idx >= 0 and hover_idx < stacks.size() and not stacks[hover_idx].is_empty():
		var hid := String(stacks[hover_idx]["id"]).capitalize()
		var hcnt := int(stacks[hover_idx]["count"])
		hint_txt = "%s ×%d · Shift+Click: Move · [Q] Drop" % [hid, hcnt]
	c.draw_string(font, Vector2(sz.x * 0.49, sz.y * 0.136), hint_txt, HORIZONTAL_ALIGNMENT_LEFT, sz.x * 0.43, maxi(11, int(round(sz.y * 0.028))), C_MUTED)

	for i in range(20):
		var sr := slot_rect(sz, i)
		if hover_idx == i:
			c.draw_rect(sr, Color(1.0, 0.85, 0.45, 0.14), true)
			c.draw_rect(sr, C_AMBER, false, 1.2)
		if i < stacks.size() and not stacks[i].is_empty():
			var item_id := String(stacks[i]["id"])
			var cnt := int(stacks[i]["count"])
			var tex: Texture2D = resolve_icon.call(item_id) as Texture2D
			if tex != null:
				var pad_x := sr.size.x * 0.16
				var pad_y := sr.size.y * 0.10
				var side := minf(sr.size.x - pad_x * 2.0, sr.size.y - pad_y * 2.0)
				var icon_pos := sr.get_center() - Vector2(side * 0.5, side * 0.5)
				c.draw_texture_rect(tex, Rect2(icon_pos, Vector2(side, side)), false)
			else:
				c.draw_string(font, sr.get_center() + Vector2(-12.0, 4.0), item_id.left(3).to_upper(), HORIZONTAL_ALIGNMENT_LEFT, -1, 11, C_TEXT)
			if cnt > 1:
				var cnt_txt := "×%d" % cnt
				c.draw_string(font, sr.end - Vector2(26.0, 6.0), cnt_txt, HORIZONTAL_ALIGNMENT_LEFT, -1, maxi(10, int(round(sr.size.y * 0.24))), C_TEXT)
