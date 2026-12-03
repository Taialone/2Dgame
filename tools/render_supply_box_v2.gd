extends SceneTree


class SupplyBoxV2Drawer extends Control:
	var cols: int = 4
	var rows: int = 4
	var cell_px: int = 78
	var gap: int = 10
	var pad_x: int = 24
	var header_h: int = 70
	var footer_h: int = 34

	const C_BG_TRANSPARENT := Color(0, 0, 0, 0)
	const C_INK := Color("#121312")
	const C_CASE_OUTER := Color("#1c211f")
	const C_CASE_RIM := Color("#2f3732")
	const C_OLIVE_ARMOR := Color("#434e3b")
	const C_OLIVE_DARK := Color("#242b22")
	const C_RUST := Color("#7a3f26")
	const C_AMBER := Color("#c89b3c")
	const C_AMBER_DIM := Color("#5a4720")
	const C_TEXT := Color("#d8d0c2")
	const C_TEXT_MUTED := Color("#8a877c")
	const C_SLOT_OPEN := Color("#131817")
	const C_SLOT_SEALED := Color("#191e1d")
	const C_SLOT_BORDER := Color("#333c38")
	const C_LATCH := Color("#505852")

	func total_size() -> Vector2i:
		var grid_w := cols * cell_px + (cols - 1) * gap
		var grid_h := rows * cell_px + (rows - 1) * gap
		return Vector2i(grid_w + pad_x * 2, header_h + grid_h + footer_h + 24)

	func _chamfer_poly(rect: Rect2, cut: float) -> PackedVector2Array:
		var x0 := rect.position.x
		var y0 := rect.position.y
		var x1 := rect.end.x
		var y1 := rect.end.y
		return PackedVector2Array([
			Vector2(x0 + cut, y0),
			Vector2(x1 - cut, y0),
			Vector2(x1, y0 + cut),
			Vector2(x1, y1 - cut),
			Vector2(x1 - cut, y1),
			Vector2(x0 + cut, y1),
			Vector2(x0, y1 - cut),
			Vector2(x0, y0 + cut),
		])

	func _draw_chamfer_box(rect: Rect2, cut: float, fill: Color, border: Color, border_w: float = 2.0) -> void:
		var pts := _chamfer_poly(rect, cut)
		draw_colored_polygon(pts, fill)
		var closed := PackedVector2Array(pts)
		closed.append(pts[0])
		draw_polyline(closed, border, border_w, true)

	func _draw_bolt(pos: Vector2) -> void:
		draw_circle(pos, 4.5, C_INK)
		draw_circle(pos, 3.0, C_LATCH)
		draw_line(pos + Vector2(-1.8, -1.2), pos + Vector2(1.8, 1.2), C_INK, 1.3, true)

	func _draw_reticle(center: Vector2, r: float, col: Color) -> void:
		draw_arc(center, r, 0.0, TAU, 36, col, 2.0, true)
		draw_arc(center, r * 0.45, 0.0, TAU, 24, Color(col.r, col.g, col.b, 0.7), 1.5, true)
		var arm := r + 5.0
		var gap_r := r * 0.58
		draw_line(center + Vector2(-arm, 0), center + Vector2(-gap_r, 0), col, 2.0, true)
		draw_line(center + Vector2(gap_r, 0), center + Vector2(arm, 0), col, 2.0, true)
		draw_line(center + Vector2(0, -arm), center + Vector2(0, -gap_r), col, 2.0, true)
		draw_line(center + Vector2(0, gap_r), center + Vector2(0, arm), col, 2.0, true)
		draw_circle(center, 2.2, col)

	func _draw_hatch(rect: Rect2, col: Color, step: float = 9.0) -> void:
		var x := -rect.size.y
		while x < rect.size.x:
			var p0 := Vector2(rect.position.x + maxf(0.0, x), rect.position.y + maxf(0.0, -x))
			var p1 := Vector2(rect.position.x + minf(rect.size.x, x + rect.size.y), rect.position.y + minf(rect.size.y, rect.size.x - x))
			if p0.x <= rect.end.x and p1.x >= rect.position.x and p1.y > p0.y:
				draw_line(p0, p1, col, 1.1, true)
			x += step

	func _draw() -> void:
		var sz := Vector2(total_size())
		var case_rect := Rect2(Vector2(6, 4), sz - Vector2(12, 8))

		# Side mechanical latches (left & right)
		var latch_h := 54.0
		var latch_y := sz.y * 0.5 - latch_h * 0.5
		_draw_chamfer_box(Rect2(Vector2(1, latch_y), Vector2(9, latch_h)), 2.5, C_OLIVE_ARMOR, C_INK, 2.0)
		_draw_chamfer_box(Rect2(Vector2(sz.x - 10, latch_y), Vector2(9, latch_h)), 2.5, C_OLIVE_ARMOR, C_INK, 2.0)

		# Outer heavy field case
		_draw_chamfer_box(case_rect, 12.0, C_CASE_OUTER, C_INK, 2.6)
		var inner_rim := case_rect.grow(-4.0)
		_draw_chamfer_box(inner_rim, 10.0, C_CASE_OUTER, C_CASE_RIM, 1.5)

		# Olive-drab top armor cap
		var cap_rect := Rect2(Vector2(12, 10), Vector2(sz.x - 24, 58))
		_draw_chamfer_box(cap_rect, 7.0, C_OLIVE_DARK, C_INK, 2.0)
		draw_line(Vector2(cap_rect.position.x + 10, cap_rect.position.y + 3), Vector2(cap_rect.end.x - 10, cap_rect.position.y + 3), C_OLIVE_ARMOR, 2.0, true)

		# Corner heavy bolts
		_draw_bolt(Vector2(20, 18))
		_draw_bolt(Vector2(sz.x - 20, 18))
		_draw_bolt(Vector2(20, sz.y - 18))
		_draw_bolt(Vector2(sz.x - 20, sz.y - 18))

		var font := ThemeDB.fallback_font
		# Stencil tag & rust badge
		var badge_rect := Rect2(Vector2(34, 17), Vector2(68, 17))
		_draw_chamfer_box(badge_rect, 3.0, C_RUST, C_INK, 1.5)
		draw_string(font, Vector2(41, 29), "HÒM 4×4", HORIZONTAL_ALIGNMENT_LEFT, -1, 11, C_TEXT)
		draw_string(font, Vector2(110, 29), "KHO QUÂN NHU DÃ CHIẾN", HORIZONTAL_ALIGNMENT_LEFT, -1, 11, C_TEXT_MUTED)

		# Main status + segmented progress bar
		draw_string(font, Vector2(34, 53), "ĐANG LỤC SOÁT...", HORIZONTAL_ALIGNMENT_LEFT, -1, 15, C_TEXT)
		var seg_count := 10
		var seg_w := 10.0
		var seg_gap := 3.0
		var bar_x := sz.x - 34.0 - (seg_count * (seg_w + seg_gap) - seg_gap) - 38.0
		var bar_y := 42.0
		for i in range(seg_count):
			var sr := Rect2(Vector2(bar_x + i * (seg_w + seg_gap), bar_y), Vector2(seg_w, 12))
			var lit := i < 6
			draw_rect(sr, C_AMBER if lit else Color("#181c1a"), true)
			draw_rect(sr, C_INK, false, 1.2)
		draw_string(font, Vector2(sz.x - 66, 53), "60%", HORIZONTAL_ALIGNMENT_LEFT, -1, 13, C_AMBER)

		# 4x4 Chamfered Metal Pockets
		var grid_top := float(header_h + 8)
		var grid_left := float(pad_x)
		for r in range(rows):
			for c in range(cols):
				var cell_rect := Rect2(
					Vector2(grid_left + c * (cell_px + gap), grid_top + r * (cell_px + gap)),
					Vector2(cell_px, cell_px)
				)
				var idx := r * cols + c
				var is_revealed := idx < 2
				var is_scanning := idx == 2

				if is_scanning:
					_draw_chamfer_box(cell_rect, 6.0, Color("#212217"), C_AMBER, 2.2)
					_draw_hatch(cell_rect.grow(-4.0), Color(C_AMBER.r, C_AMBER.g, C_AMBER.b, 0.14), 8.0)
					_draw_reticle(cell_rect.get_center(), 16.0, C_AMBER)
				elif is_revealed:
					_draw_chamfer_box(cell_rect, 6.0, C_SLOT_OPEN, C_OLIVE_ARMOR, 1.8)
					var inner_p := cell_rect.grow(-5.0)
					_draw_chamfer_box(inner_p, 4.0, Color("#0f1312"), Color("#232a26"), 1.0)
					# Subtle corner ticks showing searched/empty
					var t := 6.0
					draw_line(inner_p.position, inner_p.position + Vector2(t, 0), C_OLIVE_ARMOR, 1.5)
					draw_line(inner_p.position, inner_p.position + Vector2(0, t), C_OLIVE_ARMOR, 1.5)
					draw_line(inner_p.end, inner_p.end - Vector2(t, 0), C_OLIVE_ARMOR, 1.5)
					draw_line(inner_p.end, inner_p.end - Vector2(0, t), C_OLIVE_ARMOR, 1.5)
				else:
					_draw_chamfer_box(cell_rect, 6.0, C_SLOT_SEALED, C_SLOT_BORDER, 1.6)
					var shutter := cell_rect.grow(-4.0)
					_draw_hatch(shutter, Color(0.85, 0.82, 0.76, 0.05), 9.0)
					draw_rect(shutter, Color("#121514"), false, 1.0)
					# Center sealed rivet / unknown mark
					var ctr := cell_rect.get_center()
					draw_circle(ctr, 9.0, Color("#131716"))
					draw_arc(ctr, 9.0, 0.0, TAU, 20, Color("#2f3734"), 1.2, true)
					draw_string(font, ctr + Vector2(-3.5, 4.5), "?", HORIZONTAL_ALIGNMENT_LEFT, -1, 13, C_TEXT_MUTED)

		# Bottom telemetry strip
		var foot_y := sz.y - 30.0
		draw_line(Vector2(28, foot_y - 6), Vector2(sz.x - 28, foot_y - 6), C_CASE_RIM, 1.2)
		draw_string(font, Vector2(34, foot_y + 10), "SỨC CHỨA: 16 Ô", HORIZONTAL_ALIGNMENT_LEFT, -1, 11, C_TEXT_MUTED)
		draw_string(font, Vector2(sz.x - 148, foot_y + 10), "CHUẨN SINH TỒN // V2", HORIZONTAL_ALIGNMENT_LEFT, -1, 11, C_AMBER_DIM)


func _render_v2(out_path: String) -> void:
	var drawer := SupplyBoxV2Drawer.new()
	var sz := drawer.total_size()
	drawer.size = Vector2(sz)

	var vp := SubViewport.new()
	vp.size = sz
	vp.transparent_bg = true
	vp.render_target_update_mode = SubViewport.UPDATE_ONCE
	vp.msaa_2d = Viewport.MSAA_4X
	vp.add_child(drawer)
	root.add_child(vp)

	await process_frame
	await process_frame

	var img := vp.get_texture().get_image()
	var err := img.save_png(out_path)
	print("SAVED ", out_path, " err=", err, " size=", sz)
	vp.queue_free()


func _initialize() -> void:
	await _render_v2("res://assets/ui/supply_box_4x4_v2.png")
	quit(0)
