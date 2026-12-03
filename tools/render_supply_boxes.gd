extends SceneTree
## Renders Survival / Zombie Apocalypse styled supply crate UI templates (4x4 and 5x6)
## matching the game's HUD & format-build palette (#121312, #5e6461, #7a3f26, #a48f3d, #6c583e, #5d6145).

class SupplyBoxDrawer extends Control:
	var cols: int = 4
	var rows: int = 4
	var cell_px: int = 76
	var pad: int = 16
	var header_h: int = 42
	var gap: int = 10
	var font: Font = ThemeDB.fallback_font

	func get_total_size() -> Vector2i:
		var grid_w := cols * cell_px
		var grid_h := rows * cell_px
		return Vector2i(pad * 2 + grid_w, pad * 2 + header_h + gap + grid_h)

	func _draw_rivet(pos: Vector2) -> void:
		draw_circle(pos, 3.0, Color("121312"))
		draw_circle(pos, 2.0, Color("5e6461"))
		draw_circle(pos - Vector2(0.5, 0.5), 0.9, Color("8b8165"))

	func _draw_diagonal_hatch(r: Rect2, col: Color, step: float = 7.0) -> void:
		var w := r.size.x
		var h := r.size.y
		var d := 0.0
		while d < w + h:
			var ax := clampf(d, 0.0, w)
			var ay := maxf(0.0, d - w)
			var bx := maxf(0.0, d - h)
			var by := clampf(d, 0.0, h)
			draw_line(r.position + Vector2(ax, ay), r.position + Vector2(bx, by), col, 1.2)
			d += step

	func _draw_corner_brackets(r: Rect2, col: Color, tick: float = 6.0, lw: float = 1.6) -> void:
		var x0 := r.position.x
		var y0 := r.position.y
		var x1 := r.end.x
		var y1 := r.end.y
		draw_line(Vector2(x0, y0), Vector2(x0 + tick, y0), col, lw)
		draw_line(Vector2(x0, y0), Vector2(x0, y0 + tick), col, lw)
		draw_line(Vector2(x1, y0), Vector2(x1 - tick, y0), col, lw)
		draw_line(Vector2(x1, y0), Vector2(x1, y0 + tick), col, lw)
		draw_line(Vector2(x0, y1), Vector2(x0 + tick, y1), col, lw)
		draw_line(Vector2(x0, y1), Vector2(x0, y1 - tick), col, lw)
		draw_line(Vector2(x1, y1), Vector2(x1 - tick, y1), col, lw)
		draw_line(Vector2(x1, y1), Vector2(x1, y1 - tick), col, lw)

	func _draw_magnifier(center: Vector2, radius: float, col: Color, lw: float) -> void:
		draw_arc(center, radius, 0.0, TAU, 28, col, lw, true)
		var dir := Vector2(0.7071, 0.7071)
		draw_line(center + dir * (radius + 0.5), center + dir * (radius * 2.15), col, lw + 0.8, true)

	func _draw() -> void:
		var sz := Vector2(get_total_size())
		var outer := Rect2(Vector2.ZERO, sz)
		# Dark weathered survival slate frame with #121312 ink outline & metallic trim
		draw_rect(outer, Color("101418"), true)
		draw_rect(outer.grow(-1.0), Color("121312"), false, 2.0)
		draw_rect(outer.grow(-3.0), Color("4a4f4d"), false, 1.0)

		# Corner rivets on outer crate frame
		_draw_rivet(Vector2(8, 8))
		_draw_rivet(Vector2(sz.x - 8, 8))
		_draw_rivet(Vector2(8, sz.y - 8))
		_draw_rivet(Vector2(sz.x - 8, sz.y - 8))

		# Header: Rusty survival metal + hazard yellow stripe bar (#7a3f26 / #4d231a / #a48f3d)
		var hdr := Rect2(Vector2(pad, pad), Vector2(cols * cell_px, header_h))
		draw_rect(hdr, Color("261b18"), true)
		# Rust/grime gradient band + hazard caution hatch
		draw_rect(Rect2(hdr.position, Vector2(hdr.size.x, 4.0)), Color("a48f3d"), true)
		_draw_diagonal_hatch(Rect2(hdr.position, Vector2(hdr.size.x, 4.0)), Color("121312"), 8.0)
		_draw_diagonal_hatch(Rect2(hdr.position + Vector2(0, 4.0), Vector2(hdr.size.x, hdr.size.y - 4.0)), Color(0.48, 0.25, 0.15, 0.16), 7.0)
		draw_rect(hdr, Color("121312"), false, 1.5)
		_draw_corner_brackets(hdr.grow(-1.0), Color("a48f3d"), 6.0, 1.5)

		# Header magnifier + title
		var mag_c := hdr.position + Vector2(22.0, header_h * 0.5 + 1.0)
		_draw_magnifier(mag_c, 6.2, Color("a48f3d"), 1.8)
		var title := "ĐANG TÌM QUÂN NHU  [%d×%d]" % [cols, rows]
		draw_string(font, hdr.position + Vector2(40.0, header_h * 0.5 + 6.0), title, HORIZONTAL_ALIGNMENT_LEFT, -1, 13, Color("d8d0c2"))

		# Grid container (recessed survival crate interior)
		var grid_origin := Vector2(pad, pad + header_h + gap)
		var grid_rect := Rect2(grid_origin, Vector2(cols * cell_px, rows * cell_px))
		draw_rect(grid_rect, Color("14191e"), true)

		for r in rows:
			for c in cols:
				var cell := Rect2(grid_origin + Vector2(c * cell_px, r * cell_px), Vector2(cell_px, cell_px))
				var is_scanning := (r == 0 and c == 0)
				var is_queued := (r == 0 and c == 1)
				if is_scanning:
					draw_rect(cell, Color("1e2524"), true)
					_draw_diagonal_hatch(cell, Color(0.64, 0.56, 0.24, 0.16), 6.5)
				elif is_queued:
					draw_rect(cell, Color("181e21"), true)
					_draw_diagonal_hatch(cell, Color(0.36, 0.38, 0.27, 0.14), 6.5)
				else:
					draw_rect(cell, Color("151a1f"), true)
					# Weathered wood/metal inner slot bevel
					draw_rect(cell.grow(-3.0), Color("242b31"), false, 1.0)

				# Hand-inked dark slot border
				draw_rect(cell, Color("2e353b"), false, 1.0)

				if is_scanning:
					_draw_corner_brackets(cell.grow(-2.0), Color("a48f3d"), 7.0, 1.8)
					_draw_magnifier(cell.get_center() - Vector2(3.0, 3.0), 12.0, Color("d8d0c2"), 3.2)

		draw_rect(grid_rect, Color("121312"), false, 1.5)


func _render_variant(cols: int, rows: int, cell_px: int, out_res: String) -> void:
	var drawer := SupplyBoxDrawer.new()
	drawer.cols = cols
	drawer.rows = rows
	drawer.cell_px = cell_px
	var sz := drawer.get_total_size()
	drawer.size = Vector2(sz)

	var vp := SubViewport.new()
	vp.size = sz
	vp.transparent_bg = false
	vp.render_target_update_mode = SubViewport.UPDATE_ONCE
	vp.add_child(drawer)
	root.add_child(vp)

	await process_frame
	await process_frame
	var img := vp.get_texture().get_image()
	var out_abs := ProjectSettings.globalize_path(out_res)
	DirAccess.make_dir_recursive_absolute(out_abs.get_base_dir())
	img.save_png(out_abs)
	print("SAVED ", out_res, " size=", img.get_size())
	vp.queue_free()
	await process_frame


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	await _render_variant(4, 4, 76, "res://assets/ui/supply_box_4x4.png")
	await _render_variant(5, 6, 70, "res://assets/ui/supply_box_5x6.png")
	quit(0)
