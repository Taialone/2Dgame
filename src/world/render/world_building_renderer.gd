class_name WorldBuildingRenderer
extends RefCounted
## Renders seamless connected thin walls, aligned doorways, green-shuttered
## Vietnamese windows, and unified 3D pitched/terrace Vietnamese roofs.

const WALL_THICKNESS := 0.28
const WALL_HALF_T := WALL_THICKNESS * 0.5
const WALL_HEIGHT_PX := 38.0
const STORY_HEIGHT_PX := 26.0

const INK_OUTLINE := Color("151c20")

const FACADE_PALETTES: Array[Dictionary] = [
	{"sun": Color("a5a089"), "shade": Color("7d7b6a"), "trim": Color("b8b39b")}, # Muted warm olive-cream stucco
	{"sun": Color("9a9b88"), "shade": Color("737668"), "trim": Color("aeaf9c")}, # Weathered sage plaster
	{"sun": Color("b1a690"), "shade": Color("857c6b"), "trim": Color("c4b9a3")}, # Muted sand stucco
	{"sun": Color("8f998f"), "shade": Color("67726a"), "trim": Color("a3ada3")}, # Pale moss stucco
]


static func new_batch() -> Dictionary:
	return {"verts": PackedVector2Array(), "cols": PackedColorArray()}


static func _push_tri(batch: Dictionary, a: Vector2, b: Vector2, c: Vector2, col: Color) -> void:
	var verts := batch["verts"] as PackedVector2Array
	var cols := batch["cols"] as PackedColorArray
	verts.append(a)
	verts.append(b)
	verts.append(c)
	cols.append(col)
	cols.append(col)
	cols.append(col)
	batch["verts"] = verts
	batch["cols"] = cols


static func _push_quad(batch: Dictionary, a: Vector2, b: Vector2, c: Vector2, d: Vector2, col: Color) -> void:
	var verts := batch["verts"] as PackedVector2Array
	var cols := batch["cols"] as PackedColorArray
	verts.append(a)
	verts.append(b)
	verts.append(c)
	verts.append(a)
	verts.append(c)
	verts.append(d)
	for _i in 6:
		cols.append(col)
	batch["verts"] = verts
	batch["cols"] = cols


static func _push_seg(batch: Dictionary, a: Vector2, b: Vector2, width: float, col: Color) -> void:
	var diff := b - a
	var len_sq := diff.length_squared()
	if len_sq <= 0.0001:
		return
	var n := diff.orthogonal() * (width * 0.5 / sqrt(len_sq))
	_push_quad(batch, a - n, b - n, b + n, a + n, col)


static func flush_batch(target: Variant, is_rid: bool, batch: Dictionary) -> void:
	var verts: PackedVector2Array = batch["verts"] as PackedVector2Array
	if verts.is_empty():
		return
	var rid: RID = (target as RID) if is_rid else (target as CanvasItem).get_canvas_item()
	RenderingServer.canvas_item_add_triangle_array(rid, PackedInt32Array(), verts, batch["cols"] as PackedColorArray)


static func proj_canon(lx: float, ly: float, rot: int) -> Vector2:
	var rv: Vector2
	match rot & 3:
		1:
			rv = Vector2(ly, -lx)
		2:
			rv = Vector2(-lx, -ly)
		3:
			rv = Vector2(-ly, lx)
		_:
			rv = Vector2(lx, ly)
	return FloatingOrigin.meters_to_iso(rv)


static func _poly(target: Variant, is_rid: bool, pts: PackedVector2Array, col: Color) -> void:
	if is_rid:
		RenderingServer.canvas_item_add_polygon(target as RID, pts, PackedColorArray([col]))
	else:
		(target as CanvasItem).draw_colored_polygon(pts, col)


static func _line(target: Variant, is_rid: bool, a: Vector2, b: Vector2, col: Color, width: float = 1.0) -> void:
	if is_rid:
		RenderingServer.canvas_item_add_line(target as RID, a, b, col, width)
	else:
		(target as CanvasItem).draw_line(a, b, col, width)


static func _proj(
	map: Node2D,
	wx: float,
	wy: float,
	cam_local: Vector2,
	center_px: Vector2,
	origin_e_m: float,
	origin_n_m: float
) -> Vector2:
	return map._world_m_to_screen(Vector2(wx - origin_e_m, wy - origin_n_m), cam_local, center_px)


static func is_wall_like(tile_type: int, sid: String = "") -> bool:
	if tile_type == ChunkData.TileType.WALL or tile_type == ChunkData.TileType.DOOR_CLOSED or tile_type == ChunkData.TileType.DOOR_OPEN:
		return true
	return sid == "wood_wall" or sid == "metal_wall" or sid == "wood_door" or sid == "gate"


static func _with_alpha(c: Color, alpha: float) -> Color:
	return Color(c.r, c.g, c.b, c.a * alpha)


static func _proj_pt(
	map: Node2D,
	wx: float,
	wy: float,
	rot: int,
	cam_local: Vector2,
	center_px: Vector2,
	origin_e_m: float,
	origin_n_m: float
) -> Vector2:
	if map == null:
		return proj_canon(wx, wy, rot)
	return _proj(map, wx, wy, cam_local, center_px, origin_e_m, origin_n_m)


static func append_iso_prism_batched(
	batch: Dictionary,
	map: Node2D,
	x0: float,
	y0: float,
	x1: float,
	y1: float,
	z_base_px: float,
	h_px: float,
	col_top: Color,
	col_left: Color,
	col_right: Color,
	col_outline: Color,
	rot: int,
	cam_local: Vector2,
	center_px: Vector2,
	origin_e_m: float,
	origin_n_m: float,
	zoom: float,
	alpha: float = 1.0,
	draw_plinth: bool = true
) -> Dictionary:
	var b0 := _proj_pt(map, x0, y0, rot, cam_local, center_px, origin_e_m, origin_n_m) - Vector2(0.0, z_base_px)
	var b1 := _proj_pt(map, x1, y0, rot, cam_local, center_px, origin_e_m, origin_n_m) - Vector2(0.0, z_base_px)
	var b2 := _proj_pt(map, x1, y1, rot, cam_local, center_px, origin_e_m, origin_n_m) - Vector2(0.0, z_base_px)
	var b3 := _proj_pt(map, x0, y1, rot, cam_local, center_px, origin_e_m, origin_n_m) - Vector2(0.0, z_base_px)
	var base: Array[Vector2] = [b0, b1, b2, b3]
	var top: Array[Vector2] = [
		b0 - Vector2(0.0, h_px),
		b1 - Vector2(0.0, h_px),
		b2 - Vector2(0.0, h_px),
		b3 - Vector2(0.0, h_px),
	]

	var fi := 0
	for i in range(1, 4):
		if base[i].y > base[fi].y:
			fi = i
	var prev_i := (fi + 3) % 4
	var next_i := (fi + 1) % 4
	var li := prev_i if base[prev_i].x < base[next_i].x else next_i
	var ri := next_i if li == prev_i else prev_i

	var cl := _with_alpha(col_left, alpha)
	var cr := _with_alpha(col_right, alpha)
	var ct := _with_alpha(col_top, alpha)
	var co := _with_alpha(col_outline, alpha)

	_push_quad(batch, base[li], base[fi], top[fi], top[li], cl)
	_push_quad(batch, base[fi], base[ri], top[ri], top[fi], cr)
	if draw_plinth and h_px >= 14.0 * zoom:
		# Ground contact AO shadow + dark plinth baseboard
		_push_seg(batch, base[li], base[fi], maxf(2.0, 2.5 * zoom), Color(0.04, 0.07, 0.08, 0.38 * alpha))
		_push_seg(batch, base[fi], base[ri], maxf(2.0, 2.5 * zoom), Color(0.04, 0.07, 0.08, 0.38 * alpha))
		var ph := minf(4.5 * zoom, h_px * 0.20)
		var pl_col := _with_alpha(col_left.darkened(0.28), alpha)
		var pr_col := _with_alpha(col_right.darkened(0.28), alpha)
		_push_quad(batch, base[li], base[fi], base[fi] - Vector2(0.0, ph), base[li] - Vector2(0.0, ph), pl_col)
		_push_quad(batch, base[fi], base[ri], base[ri] - Vector2(0.0, ph), base[fi] - Vector2(0.0, ph), pr_col)
	_push_quad(batch, top[0], top[1], top[2], top[3], ct)
	var lw := maxf(1.4, 1.6 * zoom)
	_push_seg(batch, base[li], base[fi], lw, co)
	_push_seg(batch, base[fi], base[ri], lw, co)
	_push_seg(batch, base[li], top[li], lw, co)
	_push_seg(batch, base[fi], top[fi], lw, co)
	_push_seg(batch, base[ri], top[ri], lw, co)
	_push_seg(batch, top[li], top[fi], lw, co)
	_push_seg(batch, top[fi], top[ri], lw, co)

	return {
		"left_bot": [base[li], base[fi]],
		"right_bot": [base[fi], base[ri]],
		"h_px": h_px,
	}


static func _append_window_on_face(batch: Dictionary, p_a: Vector2, p_b: Vector2, h_px: float, zoom: float, alpha: float, boarded: bool = false) -> void:
	if p_a.distance_to(p_b) < 12.0 * zoom:
		return
	var u0 := 0.24
	var u1 := 0.76
	var z_bot := h_px * 0.30
	var z_top := h_px * 0.74
	var ba := p_a.lerp(p_b, u0) - Vector2(0.0, z_bot)
	var bb := p_a.lerp(p_b, u1) - Vector2(0.0, z_bot)
	var ta := p_a.lerp(p_b, u0) - Vector2(0.0, z_top)
	var tb := p_a.lerp(p_b, u1) - Vector2(0.0, z_top)
	var c_ink := _with_alpha(INK_OUTLINE, alpha)
	_push_quad(batch, ba, bb, tb, ta, _with_alpha(Color("263c42"), alpha))
	# Diagonal glass sky glint + cross mullions
	_push_seg(batch, ba.lerp(ta, 0.45).lerp(bb.lerp(tb, 0.45), 0.18), ba.lerp(ta, 0.80).lerp(bb.lerp(tb, 0.80), 0.48), maxf(1.2, 1.4 * zoom), _with_alpha(Color("5f8285"), alpha))
	_push_seg(batch, ba.lerp(bb, 0.5), ta.lerp(tb, 0.5), maxf(1.0, zoom), _with_alpha(Color("a6a694"), alpha))
	_push_seg(batch, ba.lerp(ta, 0.5), bb.lerp(tb, 0.5), maxf(1.0, zoom), _with_alpha(Color("a6a694"), alpha))
	# Outer #151c20 frame + pale windowsill
	_push_seg(batch, ta, tb, maxf(1.4, 1.5 * zoom), c_ink)
	_push_seg(batch, ba, ta, maxf(1.2, 1.4 * zoom), c_ink)
	_push_seg(batch, bb, tb, maxf(1.2, 1.4 * zoom), c_ink)
	_push_seg(batch, ba, bb, maxf(1.4, 1.6 * zoom), _with_alpha(Color("d4cbb4"), alpha))
	if boarded:
		for fz in [0.35, 0.68]:
			var p0 := ba.lerp(ta, fz) - Vector2(0.0, 1.5 * zoom)
			var p1 := bb.lerp(tb, fz) - Vector2(0.0, 1.5 * zoom)
			var p2 := bb.lerp(tb, fz) + Vector2(0.0, 1.5 * zoom)
			var p3 := ba.lerp(ta, fz) + Vector2(0.0, 1.5 * zoom)
			_push_quad(batch, p0, p1, p2, p3, _with_alpha(Color("9c6d49"), alpha))
			_push_seg(batch, p0, p1, maxf(1.0, zoom), c_ink)
			_push_seg(batch, p3, p2, maxf(1.0, zoom), c_ink)


static func append_connected_wall_tile(
	batch: Dictionary,
	lx: float,
	ly: float,
	tx: int,
	ty: int,
	sid: String,
	mask_nesw: int,
	rot: int,
	alpha: float = 1.0
) -> void:
	var pal := _wall_palette(sid)
	var c_top := pal[0]
	var c_left := pal[1]
	var c_right := pal[2]
	var c_out := pal[3]
	var wh := WALL_HEIGHT_PX
	var has_n := (mask_nesw & 1) != 0
	var has_e := (mask_nesw & 2) != 0
	var has_s := (mask_nesw & 4) != 0
	var has_w := (mask_nesw & 8) != 0
	var cx0 := lx + 0.5 - WALL_HALF_T
	var cx1 := lx + 0.5 + WALL_HALF_T
	var cy0 := ly + 0.5 - WALL_HALF_T
	var cy1 := ly + 0.5 + WALL_HALF_T

	var face_res := {}
	if not has_n and not has_e and not has_s and not has_w:
		face_res = append_iso_prism_batched(batch, null, cx0 - 0.04, cy0 - 0.04, cx1 + 0.04, cy1 + 0.04, 0.0, wh, c_top, c_left, c_right, c_out, rot, Vector2.ZERO, Vector2.ZERO, 0.0, 0.0, 1.0, alpha)
	else:
		if has_e or has_w:
			var ex0 := lx if has_w else cx0
			var ex1 := lx + 1.0 if has_e else cx1
			face_res = append_iso_prism_batched(batch, null, ex0, cy0, ex1, cy1, 0.0, wh, c_top, c_left, c_right, c_out, rot, Vector2.ZERO, Vector2.ZERO, 0.0, 0.0, 1.0, alpha)
		if has_n or has_s:
			var ny0 := ly if has_n else cy0
			var ny1 := ly + 1.0 if has_s else cy1
			var ns_res := append_iso_prism_batched(batch, null, cx0, ny0, cx1, ny1, 0.0, wh, c_top, c_left, c_right, c_out, rot, Vector2.ZERO, Vector2.ZERO, 0.0, 0.0, 1.0, alpha)
			if face_res.is_empty():
				face_res = ns_res

	if not face_res.is_empty():
		var lb: Array = face_res["left_bot"] as Array
		var rb: Array = face_res["right_bot"] as Array
		var la := lb[0] as Vector2
		var lb_p := lb[1] as Vector2
		var ra := rb[0] as Vector2
		var rb_p := rb[1] as Vector2
		if sid == "wood_wall":
			for pz in [0.28, 0.52, 0.76]:
				_push_seg(batch, la - Vector2(0.0, wh * pz), lb_p - Vector2(0.0, wh * pz), 1.0, _with_alpha(Color("3e2a1c"), alpha))
				_push_seg(batch, ra - Vector2(0.0, wh * pz), rb_p - Vector2(0.0, wh * pz), 1.0, _with_alpha(INK_OUTLINE, alpha))
		elif sid == "metal_wall":
			for pu in [0.33, 0.66]:
				var ml := la.lerp(lb_p, pu)
				var mr := ra.lerp(rb_p, pu)
				_push_seg(batch, ml, ml - Vector2(0.0, wh * 0.92), 1.0, _with_alpha(Color("30383e"), alpha))
				_push_seg(batch, mr, mr - Vector2(0.0, wh * 0.92), 1.0, _with_alpha(Color("252c31"), alpha))
		elif sid == "" and ((has_e and has_w and not has_n and not has_s) or (has_n and has_s and not has_e and not has_w)):
			var h_w := absi(tx * 7 + ty * 13)
			if h_w % 2 == 0:
				var boarded := (absi(tx * 17 + ty * 31) % 5) == 0
				if la.distance_to(lb_p) >= ra.distance_to(rb_p):
					_append_window_on_face(batch, la, lb_p, wh, 1.0, alpha, boarded)
				else:
					_append_window_on_face(batch, ra, rb_p, wh, 1.0, alpha, boarded)
			elif h_w % 7 == 0:
				# Subtle exposed-brick patch near plinth
				var b0 := la.lerp(lb_p, 0.35) - Vector2(0.0, 5.0)
				var b1 := la.lerp(lb_p, 0.65) - Vector2(0.0, 5.0)
				_push_quad(batch, b0, b1, b1 - Vector2(0.0, 4.0), b0 - Vector2(0.0, 4.0), _with_alpha(Color("8c6244"), alpha))


static func append_connected_door_tile(
	batch: Dictionary,
	lx: float,
	ly: float,
	is_open: bool,
	sid: String,
	mask_nesw: int,
	rot: int,
	alpha: float = 1.0
) -> void:
	var ew_span := (mask_nesw & 10) != 0 or (mask_nesw & 5) == 0
	var wh := WALL_HEIGHT_PX
	var lintel_h := 9.0
	var door_h := wh - lintel_h
	var pal := _wall_palette("wood_wall" if sid == "wood_door" else ("metal_wall" if sid == "gate" else ""))
	var cy0 := ly + 0.5 - WALL_HALF_T
	var cy1 := ly + 0.5 + WALL_HALF_T
	var cx0 := lx + 0.5 - WALL_HALF_T
	var cx1 := lx + 0.5 + WALL_HALF_T

	if ew_span:
		append_iso_prism_batched(batch, null, lx, cy0, lx + 0.22, cy1, 0.0, wh, pal[0], pal[1], pal[2], pal[3], rot, Vector2.ZERO, Vector2.ZERO, 0.0, 0.0, 1.0, alpha, false)
		append_iso_prism_batched(batch, null, lx + 0.78, cy0, lx + 1.0, cy1, 0.0, wh, pal[0], pal[1], pal[2], pal[3], rot, Vector2.ZERO, Vector2.ZERO, 0.0, 0.0, 1.0, alpha, false)
		append_iso_prism_batched(batch, null, lx + 0.22, cy0, lx + 0.78, cy1, door_h, lintel_h, pal[0], pal[1], pal[2], pal[3], rot, Vector2.ZERO, Vector2.ZERO, 0.0, 0.0, 1.0, alpha, false)
	else:
		append_iso_prism_batched(batch, null, cx0, ly, cx1, ly + 0.22, 0.0, wh, pal[0], pal[1], pal[2], pal[3], rot, Vector2.ZERO, Vector2.ZERO, 0.0, 0.0, 1.0, alpha, false)
		append_iso_prism_batched(batch, null, cx0, ly + 0.78, cx1, ly + 1.0, 0.0, wh, pal[0], pal[1], pal[2], pal[3], rot, Vector2.ZERO, Vector2.ZERO, 0.0, 0.0, 1.0, alpha, false)
		append_iso_prism_batched(batch, null, cx0, ly + 0.22, cx1, ly + 0.78, door_h, lintel_h, pal[0], pal[1], pal[2], pal[3], rot, Vector2.ZERO, Vector2.ZERO, 0.0, 0.0, 1.0, alpha, false)

	if not is_open:
		var is_wood := sid == "wood_door" or sid == ""
		var d_top := Color("885b3a") if is_wood else Color("4a626d")
		var d_left := Color("9c6d49") if is_wood else Color("5c7782")
		var d_right := Color("6e4a2f") if is_wood else Color("3b4f58")
		var d_out := INK_OUTLINE
		if ew_span:
			append_iso_prism_batched(batch, null, lx + 0.22, ly + 0.44, lx + 0.78, ly + 0.56, 0.0, door_h, d_top, d_left, d_right, d_out, rot, Vector2.ZERO, Vector2.ZERO, 0.0, 0.0, 1.0, alpha, false)
			append_iso_prism_batched(batch, null, lx + 0.20, ly + 0.56, lx + 0.80, ly + 0.74, 0.0, 2.5, Color("c4bba5"), Color("a89f8b"), Color("827b6b"), d_out, rot, Vector2.ZERO, Vector2.ZERO, 0.0, 0.0, 1.0, alpha, false)
		else:
			append_iso_prism_batched(batch, null, lx + 0.44, ly + 0.22, lx + 0.56, ly + 0.78, 0.0, door_h, d_top, d_left, d_right, d_out, rot, Vector2.ZERO, Vector2.ZERO, 0.0, 0.0, 1.0, alpha, false)
			append_iso_prism_batched(batch, null, lx + 0.56, ly + 0.20, lx + 0.74, ly + 0.80, 0.0, 2.5, Color("c4bba5"), Color("a89f8b"), Color("827b6b"), d_out, rot, Vector2.ZERO, Vector2.ZERO, 0.0, 0.0, 1.0, alpha, false)


static func append_vietnamese_house_roof(
	batch: Dictionary,
	map: Node2D,
	bounds: Rect2i,
	levels: int,
	style_seed: int,
	is_player_room: bool,
	cam_local: Vector2,
	center_px: Vector2,
	origin_e_m: float,
	origin_n_m: float,
	zoom: float,
	alpha: float = 1.0,
	forced_style: String = "",
	shade_mul: float = 1.0,
	archetype: String = ""
) -> void:
	if bounds.size.x <= 0 or bounds.size.y <= 0:
		return
	var r := bounds
	var inset := 0.36
	var x0 := float(r.position.x) + inset
	var y0 := float(r.position.y) + inset
	var x1 := float(r.end.x) - inset
	var y1 := float(r.end.y) - inset
	if x1 <= x0 + 0.2 or y1 <= y0 + 0.2:
		return

	var z_top := (WALL_HEIGHT_PX - 2.0) * zoom
	var clamped_levels := clampi(levels, 1, 2 if archetype in ["cottage_vn", "townhouse_vn", "minimart_vn", "workshop_vn", "supermarket_vn"] else 3)
	if archetype == "cottage_vn" or archetype == "minimart_vn" or archetype == "workshop_vn":
		clamped_levels = 1
	var f_pal := FACADE_PALETTES[absi(style_seed) % FACADE_PALETTES.size()]
	if archetype == "clinic_vn":
		f_pal = {"sun": Color("d5dfd6"), "shade": Color("a4b3a8"), "trim": Color("e8efe9")}
	elif archetype == "workshop_vn":
		f_pal = {"sun": Color("7f8d96"), "shade": Color("5b6770"), "trim": Color("9aa8b0")}
	elif archetype == "supermarket_vn":
		f_pal = {"sun": Color("c7bfae"), "shade": Color("9a9384"), "trim": Color("c95a42")}
	if clamped_levels >= 2:
		for lv in range(1, clamped_levels):
			var sh := STORY_HEIGHT_PX * zoom
			var lv_res := append_iso_prism_batched(
				batch, map, x0, y0, x1, y1, z_top, sh,
				(f_pal["trim"] as Color) * Color(shade_mul, shade_mul, shade_mul, 1.0),
				(f_pal["sun"] as Color) * Color(shade_mul, shade_mul, shade_mul, 1.0),
				(f_pal["shade"] as Color) * Color(shade_mul, shade_mul, shade_mul, 1.0),
				INK_OUTLINE,
				0, cam_local, center_px, origin_e_m, origin_n_m, zoom, alpha, false
			)
			if zoom >= 0.65:
				for side_key: String in ["left_bot", "right_bot"]:
					var seg: Array = lv_res[side_key] as Array
					var pa := seg[0] as Vector2
					var pb := seg[1] as Vector2
					var win_cnt := maxi(1, floori(pa.distance_to(pb) / (26.0 * zoom)))
					for wi in win_cnt:
						var sub_a := pa.lerp(pb, float(wi) / float(win_cnt))
						var sub_b := pa.lerp(pb, float(wi + 1) / float(win_cnt))
						_append_window_on_face(batch, sub_a, sub_b, sh, zoom, alpha)
			z_top += sh

	if archetype == "supermarket_vn":
		# Bold commercial parapet + rooftop skylights & HVAC units
		var para_h := 6.5 * zoom
		var sm_top := Color("6c757a") * Color(shade_mul, shade_mul, shade_mul, 1.0)
		var sm_band := Color("c95a42") * Color(shade_mul, shade_mul, shade_mul, 1.0)
		append_iso_prism_batched(batch, map, x0 - 0.14, y0 - 0.14, x1 + 0.14, y1 + 0.14, z_top, para_h, sm_top, sm_band, sm_band.darkened(0.22), INK_OUTLINE, 0, cam_local, center_px, origin_e_m, origin_n_m, zoom, alpha, false)
		if zoom >= 0.50:
			var sw := x1 - x0
			var sh_m := y1 - y0
			# Skylight grid
			var sky_cols := clampi(floori(sw / 7.0), 1, 3)
			var sky_rows := clampi(floori(sh_m / 7.0), 1, 3)
			for sr in sky_rows:
				for sc in sky_cols:
					var sx0 := x0 + sw * (float(sc) + 0.25) / float(sky_cols)
					var sy0 := y0 + sh_m * (float(sr) + 0.25) / float(sky_rows)
					var sx1 := minf(x1 - 0.6, sx0 + 1.8)
					var sy1 := minf(y1 - 0.6, sy0 + 1.4)
					if sx1 > sx0 + 0.4 and sy1 > sy0 + 0.4:
						append_iso_prism_batched(batch, map, sx0, sy0, sx1, sy1, z_top + para_h, 2.2 * zoom, Color("6fa0a8"), Color("4d7a82"), Color("365860"), INK_OUTLINE, 0, cam_local, center_px, origin_e_m, origin_n_m, zoom, alpha, false)
			# Rooftop HVAC units
			append_iso_prism_batched(batch, map, x0 + 0.8, y0 + 0.8, minf(x1 - 0.4, x0 + 2.2), minf(y1 - 0.4, y0 + 2.0), z_top + para_h, 7.5 * zoom, Color("b4bec4"), Color("929da3"), Color("68737a"), INK_OUTLINE, 0, cam_local, center_px, origin_e_m, origin_n_m, zoom, alpha, false)
		return

	if archetype == "minimart_vn":
		# Flat shop roof + red-and-cream striped storefront awning
		var para_h := 5.0 * zoom
		append_iso_prism_batched(batch, map, x0 - 0.14, y0 - 0.14, x1 + 0.14, y1 + 0.14, z_top, para_h, Color("868b86"), Color("c95a42"), Color("943e2d"), INK_OUTLINE, 0, cam_local, center_px, origin_e_m, origin_n_m, zoom, alpha, false)
		if zoom >= 0.55:
			var aw_y0 := y1 - 0.1
			var aw_y1 := y1 + 0.65
			var segs := clampi(floori((x1 - x0) / 1.1), 3, 8)
			for si in segs:
				var ax0 := lerpf(x0, x1, float(si) / float(segs))
				var ax1 := lerpf(x0, x1, float(si + 1) / float(segs))
				var aw_col := Color("c95a42") if (si & 1) == 0 else Color("e6dec5")
				append_iso_prism_batched(batch, map, ax0, aw_y0, ax1, aw_y1, (WALL_HEIGHT_PX - 11.0) * zoom, 3.2 * zoom, aw_col, aw_col.darkened(0.15), aw_col.darkened(0.3), INK_OUTLINE, 0, cam_local, center_px, origin_e_m, origin_n_m, zoom, alpha, false)
		return

	if archetype == "clinic_vn":
		# Clean medical flat roof + AC box + red cross emblem on front parapet
		var para_h := 5.5 * zoom
		append_iso_prism_batched(batch, map, x0 - 0.14, y0 - 0.14, x1 + 0.14, y1 + 0.14, z_top, para_h, Color("dce6de"), f_pal["sun"] as Color, f_pal["shade"] as Color, INK_OUTLINE, 0, cam_local, center_px, origin_e_m, origin_n_m, zoom, alpha, false)
		if zoom >= 0.55:
			var xm := (x0 + x1) * 0.5
			var ym := (y0 + y1) * 0.5
			var cp := _proj(map, xm, ym, cam_local, center_px, origin_e_m, origin_n_m) - Vector2(0.0, z_top + para_h + 2.0 * zoom)
			var cr := 4.0 * zoom
			var c_red := _with_alpha(Color("c9483b"), alpha)
			_push_quad(batch, cp + Vector2(-cr * 0.35, -cr), cp + Vector2(cr * 0.35, -cr), cp + Vector2(cr * 0.35, cr), cp + Vector2(-cr * 0.35, cr), c_red)
			_push_quad(batch, cp + Vector2(-cr, -cr * 0.35), cp + Vector2(cr, -cr * 0.35), cp + Vector2(cr, cr * 0.35), cp + Vector2(-cr, cr * 0.35), c_red)
		return

	var use_terracotta := (archetype == "cottage_vn") or (forced_style == "terracotta") or (archetype != "workshop_vn" and forced_style == "" and (absi(style_seed) % 3) != 1)
	if (archetype == "townhouse_vn" or (archetype == "" and clamped_levels >= 2)) and (absi(style_seed) % 2) == 0 and forced_style == "":
		var para_h := 5.5 * zoom
		append_iso_prism_batched(batch, map, x0 - 0.14, y0 - 0.14, x1 + 0.14, y1 + 0.14, z_top, para_h, Color("8d938f"), f_pal["sun"] as Color, f_pal["shade"] as Color, INK_OUTLINE, 0, cam_local, center_px, origin_e_m, origin_n_m, zoom, alpha, false)
		if zoom >= 0.55:
			var tx0 := x0 + (x1 - x0) * 0.62
			var ty0 := y0 + (y1 - y0) * 0.62
			append_iso_prism_batched(batch, map, tx0, ty0, minf(x1 - 0.2, tx0 + 0.9), minf(y1 - 0.2, ty0 + 0.9), z_top + para_h, 11.0 * zoom, Color("ced7dc"), Color("b7c3c9"), Color("86949c"), INK_OUTLINE, 0, cam_local, center_px, origin_e_m, origin_n_m, zoom, alpha, false)
		return

	var ov := 0.24
	var ex0 := x0 - ov
	var ey0 := y0 - ov
	var ex1 := x1 + ov
	var ey1 := y1 + ov
	var bw := ex1 - ex0
	var bh := ey1 - ey0
	var ridge_h := clampf(minf(bw, bh) * 4.5, 13.0, 24.0) * zoom

	var c_sun := (Color("965c45") if use_terracotta else Color("4c6368")) * Color(shade_mul, shade_mul, shade_mul, 1.0)
	var c_shd := (Color("764535") if use_terracotta else Color("384b50")) * Color(shade_mul, shade_mul, shade_mul, 1.0)
	var c_gable := (f_pal["sun"] as Color) * Color(shade_mul, shade_mul, shade_mul, 1.0)
	var c_ridge := (Color("b57b5b") if use_terracotta else Color("6c868c")) * Color(shade_mul, shade_mul, shade_mul, 1.0)
	var c_seam := (Color("5a3327") if use_terracotta else Color("27363a")) * Color(shade_mul, shade_mul, shade_mul, 1.0)
	var c_edge := INK_OUTLINE

	var ew0 := _proj(map, ex0, ey0, cam_local, center_px, origin_e_m, origin_n_m) - Vector2(0.0, z_top)
	var ew1 := _proj(map, ex1, ey0, cam_local, center_px, origin_e_m, origin_n_m) - Vector2(0.0, z_top)
	var ew2 := _proj(map, ex1, ey1, cam_local, center_px, origin_e_m, origin_n_m) - Vector2(0.0, z_top)
	var ew3 := _proj(map, ex0, ey1, cam_local, center_px, origin_e_m, origin_n_m) - Vector2(0.0, z_top)

	var ra: Vector2
	var rb: Vector2
	var faces: Array[Dictionary] = []
	if bw >= bh:
		var ym := (ey0 + ey1) * 0.5
		ra = _proj(map, ex0, ym, cam_local, center_px, origin_e_m, origin_n_m) - Vector2(0.0, z_top + ridge_h)
		rb = _proj(map, ex1, ym, cam_local, center_px, origin_e_m, origin_n_m) - Vector2(0.0, z_top + ridge_h)
		faces.append({"pts": [ew0, ew3, ra], "col": c_gable, "kind": "gable", "e0": ew0, "e1": ew3, "r": ra})
		faces.append({"pts": [ew1, ew2, rb], "col": c_gable.darkened(0.18), "kind": "gable", "e0": ew1, "e1": ew2, "r": rb})
		faces.append({"pts": [ew0, ew1, rb, ra], "col": c_sun if ew0.y > ew3.y else c_shd, "kind": "slope", "e0": ew0, "e1": ew1, "r0": ra, "r1": rb})
		faces.append({"pts": [ew3, ew2, rb, ra], "col": c_sun if ew3.y >= ew0.y else c_shd, "kind": "slope", "e0": ew3, "e1": ew2, "r0": ra, "r1": rb})
	else:
		var xm := (ex0 + ex1) * 0.5
		ra = _proj(map, xm, ey0, cam_local, center_px, origin_e_m, origin_n_m) - Vector2(0.0, z_top + ridge_h)
		rb = _proj(map, xm, ey1, cam_local, center_px, origin_e_m, origin_n_m) - Vector2(0.0, z_top + ridge_h)
		faces.append({"pts": [ew0, ew1, ra], "col": c_gable, "kind": "gable", "e0": ew0, "e1": ew1, "r": ra})
		faces.append({"pts": [ew3, ew2, rb], "col": c_gable.darkened(0.18), "kind": "gable", "e0": ew3, "e1": ew2, "r": rb})
		faces.append({"pts": [ew0, ew3, rb, ra], "col": c_sun if ew0.y > ew1.y else c_shd, "kind": "slope", "e0": ew0, "e1": ew3, "r0": ra, "r1": rb})
		faces.append({"pts": [ew1, ew2, rb, ra], "col": c_sun if ew1.y >= ew0.y else c_shd, "kind": "slope", "e0": ew1, "e1": ew2, "r0": ra, "r1": rb})

	for f: Dictionary in faces:
		var pts: Array = f["pts"] as Array
		var sum_y := 0.0
		for p: Vector2 in pts:
			sum_y += p.y
		f["cy"] = sum_y / float(pts.size())
	faces.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return float(a["cy"]) < float(b["cy"]))

	var edge_col := _with_alpha(c_edge, alpha * 0.92)
	var seam_col := _with_alpha(c_seam, alpha * 0.72)
	var lw := maxf(1.4, 1.6 * zoom)
	for f: Dictionary in faces:
		var pts: Array = f["pts"] as Array
		var fcol := _with_alpha(f["col"] as Color, alpha)
		if pts.size() == 3:
			_push_tri(batch, pts[0] as Vector2, pts[1] as Vector2, pts[2] as Vector2, fcol)
			if zoom >= 0.65 and String(f.get("kind", "")) == "gable":
				var g_mid := ((f["e0"] as Vector2) + (f["e1"] as Vector2)) * 0.5
				var vent_c := g_mid.lerp(f["r"] as Vector2, 0.48)
				var vr := 3.5 * zoom
				_push_quad(batch, vent_c + Vector2(-vr, -vr * 0.6), vent_c + Vector2(vr, -vr * 0.6), vent_c + Vector2(vr, vr * 0.6), vent_c + Vector2(-vr, vr * 0.6), _with_alpha(Color("242d31"), alpha))
		else:
			_push_quad(batch, pts[0] as Vector2, pts[1] as Vector2, pts[2] as Vector2, pts[3] as Vector2, fcol)
			if zoom >= 0.60 and String(f.get("kind", "")) == "slope":
				var e0p := f["e0"] as Vector2
				var e1p := f["e1"] as Vector2
				var r0p := f["r0"] as Vector2
				var r1p := f["r1"] as Vector2
				for row in range(1, 5):
					var tf := float(row) / 5.0
					var sa := e0p.lerp(r0p, tf)
					var sb := e1p.lerp(r1p, tf)
					_push_seg(batch, sa, sb, maxf(1.0, zoom), seam_col)
					var cols_n := clampi(floori(sa.distance_to(sb) / (18.0 * zoom)), 2, 10)
					var next_tf := float(row + 1) / 5.0
					var na := e0p.lerp(r0p, next_tf)
					var nb := e1p.lerp(r1p, next_tf)
					var off_u := 0.5 if (row & 1) == 1 else 0.0
					for ci in range(1, cols_n):
						var u := clampf((float(ci) + off_u) / float(cols_n), 0.05, 0.95)
						_push_seg(batch, sa.lerp(sb, u), na.lerp(nb, u), maxf(0.8, 0.9 * zoom), seam_col)
		for pi in pts.size():
			_push_seg(batch, pts[pi] as Vector2, pts[(pi + 1) % pts.size()] as Vector2, lw, edge_col)
	_push_seg(batch, ra, rb, maxf(2.0, 2.6 * zoom), _with_alpha(c_ridge, alpha))


static func draw_iso_prism(
	target: Variant,
	is_rid: bool,
	map: Node2D,
	x0: float,
	y0: float,
	x1: float,
	y1: float,
	z_base_px: float,
	h_px: float,
	col_top: Color,
	col_left: Color,
	col_right: Color,
	col_outline: Color,
	cam_local: Vector2,
	center_px: Vector2,
	origin_e_m: float,
	origin_n_m: float,
	zoom: float,
	alpha: float = 1.0,
	draw_plinth: bool = true
) -> Dictionary:
	var b0 := _proj(map, x0, y0, cam_local, center_px, origin_e_m, origin_n_m) - Vector2(0.0, z_base_px)
	var b1 := _proj(map, x1, y0, cam_local, center_px, origin_e_m, origin_n_m) - Vector2(0.0, z_base_px)
	var b2 := _proj(map, x1, y1, cam_local, center_px, origin_e_m, origin_n_m) - Vector2(0.0, z_base_px)
	var b3 := _proj(map, x0, y1, cam_local, center_px, origin_e_m, origin_n_m) - Vector2(0.0, z_base_px)
	var base: Array[Vector2] = [b0, b1, b2, b3]
	var top: Array[Vector2] = [
		b0 - Vector2(0.0, h_px),
		b1 - Vector2(0.0, h_px),
		b2 - Vector2(0.0, h_px),
		b3 - Vector2(0.0, h_px),
	]

	var fi := 0
	for i in range(1, 4):
		if base[i].y > base[fi].y:
			fi = i
	var prev_i := (fi + 3) % 4
	var next_i := (fi + 1) % 4
	var li := prev_i if base[prev_i].x < base[next_i].x else next_i
	var ri := next_i if li == prev_i else prev_i

	var cl := _with_alpha(col_left, alpha)
	var cr := _with_alpha(col_right, alpha)
	var ct := _with_alpha(col_top, alpha)
	var co := _with_alpha(col_outline, alpha)

	var left_poly := PackedVector2Array([base[li], base[fi], top[fi], top[li]])
	var right_poly := PackedVector2Array([base[fi], base[ri], top[ri], top[fi]])
	var top_poly := PackedVector2Array([top[0], top[1], top[2], top[3]])

	_poly(target, is_rid, left_poly, cl)
	_poly(target, is_rid, right_poly, cr)
	if draw_plinth and h_px >= 14.0 * zoom:
		var ph := minf(4.5 * zoom, h_px * 0.20)
		var pl_col := _with_alpha(col_left.darkened(0.28), alpha)
		var pr_col := _with_alpha(col_right.darkened(0.28), alpha)
		_poly(target, is_rid, PackedVector2Array([base[li], base[fi], base[fi] - Vector2(0.0, ph), base[li] - Vector2(0.0, ph)]), pl_col)
		_poly(target, is_rid, PackedVector2Array([base[fi], base[ri], base[ri] - Vector2(0.0, ph), base[fi] - Vector2(0.0, ph)]), pr_col)
	_poly(target, is_rid, top_poly, ct)
	_line(target, is_rid, base[fi], top[fi], co, maxf(1.0, zoom))
	_line(target, is_rid, top[li], top[fi], _with_alpha(col_top.lightened(0.14), alpha), maxf(1.0, zoom))
	_line(target, is_rid, top[fi], top[ri], co, maxf(1.0, zoom))

	return {
		"left_bot": [base[li], base[fi]],
		"right_bot": [base[fi], base[ri]],
		"h_px": h_px,
	}


static func _draw_window_on_face(
	target: Variant,
	is_rid: bool,
	p_a: Vector2,
	p_b: Vector2,
	h_px: float,
	zoom: float,
	alpha: float
) -> void:
	if p_a.distance_to(p_b) < 12.0 * zoom:
		return
	var u0 := 0.24
	var u1 := 0.76
	var z_bot := h_px * 0.30
	var z_top := h_px * 0.74
	var ba := p_a.lerp(p_b, u0) - Vector2(0.0, z_bot)
	var bb := p_a.lerp(p_b, u1) - Vector2(0.0, z_bot)
	var ta := p_a.lerp(p_b, u0) - Vector2(0.0, z_top)
	var tb := p_a.lerp(p_b, u1) - Vector2(0.0, z_top)
	# Dark recessed glass + Vietnamese green louvered shutter frame
	_poly(target, is_rid, PackedVector2Array([ba, bb, tb, ta]), _with_alpha(Color("284846"), alpha))
	var mid_b := ba.lerp(bb, 0.5)
	var mid_t := ta.lerp(tb, 0.5)
	_line(target, is_rid, mid_b, mid_t, _with_alpha(Color("5d836f"), alpha), maxf(1.0, zoom))
	_line(target, is_rid, ta, tb, _with_alpha(Color("454e49"), alpha), maxf(1.2, 1.4 * zoom))
	_line(target, is_rid, ba, bb, _with_alpha(Color("ece4cf"), alpha), maxf(1.0, 1.2 * zoom))


static func _wall_palette(sid: String) -> Array[Color]:
	if sid == "wood_wall":
		return [Color("9c6d49"), Color("8b5f3d"), Color("63432b"), INK_OUTLINE]
	if sid == "metal_wall":
		return [Color("788891"), Color("65747d"), Color("48545c"), INK_OUTLINE]
	return [Color("b4ae95"), Color("9e9a85"), Color("747364"), INK_OUTLINE]


static func draw_connected_wall_tile(
	target: Variant,
	is_rid: bool,
	map: Node2D,
	tx: int,
	ty: int,
	sid: String,
	mask_nesw: int,
	cam_local: Vector2,
	center_px: Vector2,
	origin_e_m: float,
	origin_n_m: float,
	zoom: float,
	alpha: float = 1.0
) -> void:
	var pal := _wall_palette(sid)
	var c_top := pal[0]
	var c_left := pal[1]
	var c_right := pal[2]
	var c_out := pal[3]
	var wh := WALL_HEIGHT_PX * zoom
	var has_n := (mask_nesw & 1) != 0
	var has_e := (mask_nesw & 2) != 0
	var has_s := (mask_nesw & 4) != 0
	var has_w := (mask_nesw & 8) != 0
	var cx0 := float(tx) + 0.5 - WALL_HALF_T
	var cx1 := float(tx) + 0.5 + WALL_HALF_T
	var cy0 := float(ty) + 0.5 - WALL_HALF_T
	var cy1 := float(ty) + 0.5 + WALL_HALF_T

	var face_res := {}
	if not has_n and not has_e and not has_s and not has_w:
		face_res = draw_iso_prism(target, is_rid, map, cx0 - 0.04, cy0 - 0.04, cx1 + 0.04, cy1 + 0.04, 0.0, wh, c_top, c_left, c_right, c_out, cam_local, center_px, origin_e_m, origin_n_m, zoom, alpha)
	else:
		if has_e or has_w:
			var ex0 := float(tx) if has_w else cx0
			var ex1 := float(tx) + 1.0 if has_e else cx1
			face_res = draw_iso_prism(target, is_rid, map, ex0, cy0, ex1, cy1, 0.0, wh, c_top, c_left, c_right, c_out, cam_local, center_px, origin_e_m, origin_n_m, zoom, alpha)
		if has_n or has_s:
			var ny0 := float(ty) if has_n else cy0
			var ny1 := float(ty) + 1.0 if has_s else cy1
			var ns_res := draw_iso_prism(target, is_rid, map, cx0, ny0, cx1, ny1, 0.0, wh, c_top, c_left, c_right, c_out, cam_local, center_px, origin_e_m, origin_n_m, zoom, alpha)
			if face_res.is_empty():
				face_res = ns_res

	if sid == "" and zoom >= 0.72 and ((has_e and has_w and not has_n and not has_s) or (has_n and has_s and not has_e and not has_w)):
		if absi(tx * 7 + ty * 13) % 2 == 0 and not face_res.is_empty():
			var lb: Array = face_res["left_bot"] as Array
			var rb: Array = face_res["right_bot"] as Array
			if (lb[0] as Vector2).distance_to(lb[1] as Vector2) >= (rb[0] as Vector2).distance_to(rb[1] as Vector2):
				_draw_window_on_face(target, is_rid, lb[0] as Vector2, lb[1] as Vector2, wh, zoom, alpha)
			else:
				_draw_window_on_face(target, is_rid, rb[0] as Vector2, rb[1] as Vector2, wh, zoom, alpha)


static func draw_connected_door_tile(
	target: Variant,
	is_rid: bool,
	map: Node2D,
	tx: int,
	ty: int,
	is_open: bool,
	sid: String,
	mask_nesw: int,
	cam_local: Vector2,
	center_px: Vector2,
	origin_e_m: float,
	origin_n_m: float,
	zoom: float,
	alpha: float = 1.0
) -> void:
	var ew_span := (mask_nesw & 10) != 0 or (mask_nesw & 5) == 0
	var wh := WALL_HEIGHT_PX * zoom
	var lintel_h := 9.0 * zoom
	var door_h := wh - lintel_h
	var pal := _wall_palette("wood_wall" if sid == "wood_door" else ("metal_wall" if sid == "gate" else ""))
	var cy0 := float(ty) + 0.5 - WALL_HALF_T
	var cy1 := float(ty) + 0.5 + WALL_HALF_T
	var cx0 := float(tx) + 0.5 - WALL_HALF_T
	var cx1 := float(tx) + 0.5 + WALL_HALF_T

	# Flanking wall jambs + top lintel
	if ew_span:
		draw_iso_prism(target, is_rid, map, float(tx), cy0, float(tx) + 0.22, cy1, 0.0, wh, pal[0], pal[1], pal[2], pal[3], cam_local, center_px, origin_e_m, origin_n_m, zoom, alpha, false)
		draw_iso_prism(target, is_rid, map, float(tx) + 0.78, cy0, float(tx) + 1.0, cy1, 0.0, wh, pal[0], pal[1], pal[2], pal[3], cam_local, center_px, origin_e_m, origin_n_m, zoom, alpha, false)
		draw_iso_prism(target, is_rid, map, float(tx) + 0.22, cy0, float(tx) + 0.78, cy1, door_h, lintel_h, pal[0], pal[1], pal[2], pal[3], cam_local, center_px, origin_e_m, origin_n_m, zoom, alpha, false)
	else:
		draw_iso_prism(target, is_rid, map, cx0, float(ty), cx1, float(ty) + 0.22, 0.0, wh, pal[0], pal[1], pal[2], pal[3], cam_local, center_px, origin_e_m, origin_n_m, zoom, alpha, false)
		draw_iso_prism(target, is_rid, map, cx0, float(ty) + 0.78, cx1, float(ty) + 1.0, 0.0, wh, pal[0], pal[1], pal[2], pal[3], cam_local, center_px, origin_e_m, origin_n_m, zoom, alpha, false)
		draw_iso_prism(target, is_rid, map, cx0, float(ty) + 0.22, cx1, float(ty) + 0.78, door_h, lintel_h, pal[0], pal[1], pal[2], pal[3], cam_local, center_px, origin_e_m, origin_n_m, zoom, alpha, false)

	if not is_open:
		var is_wood := sid == "wood_door"
		var d_top := Color("7d4e2d") if is_wood else Color("3d6e7a")
		var d_left := Color("8d5a36") if is_wood else Color("49828f")
		var d_right := Color("633d23") if is_wood else Color("305b66")
		var d_out := Color("331e11") if is_wood else Color("1c353d")
		if ew_span:
			draw_iso_prism(target, is_rid, map, float(tx) + 0.22, float(ty) + 0.44, float(tx) + 0.78, float(ty) + 0.56, 0.0, door_h, d_top, d_left, d_right, d_out, cam_local, center_px, origin_e_m, origin_n_m, zoom, alpha, false)
		else:
			draw_iso_prism(target, is_rid, map, float(tx) + 0.44, float(ty) + 0.22, float(tx) + 0.56, float(ty) + 0.78, 0.0, door_h, d_top, d_left, d_right, d_out, cam_local, center_px, origin_e_m, origin_n_m, zoom, alpha, false)


static func draw_vietnamese_house_roof(
	target: Variant,
	is_rid: bool,
	map: Node2D,
	bounds: Rect2i,
	levels: int,
	style_seed: int,
	is_player_room: bool,
	cam_local: Vector2,
	center_px: Vector2,
	origin_e_m: float,
	origin_n_m: float,
	zoom: float,
	alpha: float = 1.0,
	forced_style: String = "",
	shade_mul: float = 1.0
) -> void:
	if bounds.size.x <= 0 or bounds.size.y <= 0:
		return
	var r := bounds
	var inset := 0.36
	var x0 := float(r.position.x) + inset
	var y0 := float(r.position.y) + inset
	var x1 := float(r.end.x) - inset
	var y1 := float(r.end.y) - inset
	if x1 <= x0 + 0.2 or y1 <= y0 + 0.2:
		return

	var z_top := (WALL_HEIGHT_PX - 2.0) * zoom
	var clamped_levels := clampi(levels, 1, 3)
	var f_pal := FACADE_PALETTES[absi(style_seed) % FACADE_PALETTES.size()]
	if clamped_levels >= 2:
		for lv in range(1, clamped_levels):
			var sh := STORY_HEIGHT_PX * zoom
			var lv_res := draw_iso_prism(
				target, is_rid, map, x0, y0, x1, y1, z_top, sh,
				f_pal["trim"] as Color, f_pal["sun"] as Color, f_pal["shade"] as Color, Color("4b4539"),
				cam_local, center_px, origin_e_m, origin_n_m, zoom, alpha, false
			)
			if zoom >= 0.65:
				for side_key: String in ["left_bot", "right_bot"]:
					var seg: Array = lv_res[side_key] as Array
					var pa := seg[0] as Vector2
					var pb := seg[1] as Vector2
					var win_cnt := maxi(1, floori(pa.distance_to(pb) / (26.0 * zoom)))
					for wi in win_cnt:
						var sub_a := pa.lerp(pb, float(wi) / float(win_cnt))
						var sub_b := pa.lerp(pb, float(wi + 1) / float(win_cnt))
						_draw_window_on_face(target, is_rid, sub_a, sub_b, sh, zoom, alpha)
			z_top += sh

	var use_terracotta := (forced_style == "terracotta") or (forced_style == "" and (absi(style_seed) % 3) != 1)
	if clamped_levels >= 2 and (absi(style_seed) % 2) == 0 and forced_style == "":
		# Vietnamese urban flat terrace with parapet + stainless-steel water tank
		var para_h := 5.5 * zoom
		draw_iso_prism(target, is_rid, map, x0 - 0.14, y0 - 0.14, x1 + 0.14, y1 + 0.14, z_top, para_h, Color("8d938f"), f_pal["sun"] as Color, f_pal["shade"] as Color, Color("444946"), cam_local, center_px, origin_e_m, origin_n_m, zoom, alpha, false)
		if zoom >= 0.55:
			var tx0 := x0 + (x1 - x0) * 0.62
			var ty0 := y0 + (y1 - y0) * 0.62
			draw_iso_prism(target, is_rid, map, tx0, ty0, minf(x1 - 0.2, tx0 + 0.9), minf(y1 - 0.2, ty0 + 0.9), z_top + para_h, 11.0 * zoom, Color("ced7dc"), Color("b7c3c9"), Color("86949c"), Color("3e484e"), cam_local, center_px, origin_e_m, origin_n_m, zoom, alpha, false)
		return

	# 3D isometric pitched gable roof (Mái ngói đỏ / Mái tôn xanh)
	var ov := 0.24
	var ex0 := x0 - ov
	var ey0 := y0 - ov
	var ex1 := x1 + ov
	var ey1 := y1 + ov
	var bw := ex1 - ex0
	var bh := ey1 - ey0
	var ridge_h := clampf(minf(bw, bh) * 4.5, 13.0, 24.0) * zoom

	var c_sun := Color("ae4e3b") if use_terracotta else Color("4f737a")
	var c_shd := Color("7d3427") if use_terracotta else Color("365158")
	var c_gable := (f_pal["sun"] as Color)
	var c_ridge := Color("cb8970") if use_terracotta else Color("77989f")
	var c_edge := Color("3b221a") if use_terracotta else Color("24363b")

	var ew0 := _proj(map, ex0, ey0, cam_local, center_px, origin_e_m, origin_n_m) - Vector2(0.0, z_top)
	var ew1 := _proj(map, ex1, ey0, cam_local, center_px, origin_e_m, origin_n_m) - Vector2(0.0, z_top)
	var ew2 := _proj(map, ex1, ey1, cam_local, center_px, origin_e_m, origin_n_m) - Vector2(0.0, z_top)
	var ew3 := _proj(map, ex0, ey1, cam_local, center_px, origin_e_m, origin_n_m) - Vector2(0.0, z_top)

	var ra: Vector2
	var rb: Vector2
	var faces: Array[Dictionary] = []
	if bw >= bh:
		var ym := (ey0 + ey1) * 0.5
		ra = _proj(map, ex0, ym, cam_local, center_px, origin_e_m, origin_n_m) - Vector2(0.0, z_top + ridge_h)
		rb = _proj(map, ex1, ym, cam_local, center_px, origin_e_m, origin_n_m) - Vector2(0.0, z_top + ridge_h)
		faces.append({"pts": PackedVector2Array([ew0, ew3, ra]), "col": c_gable})
		faces.append({"pts": PackedVector2Array([ew1, ew2, rb]), "col": c_gable.darkened(0.18)})
		faces.append({"pts": PackedVector2Array([ew0, ew1, rb, ra]), "col": c_sun if ew0.y > ew3.y else c_shd})
		faces.append({"pts": PackedVector2Array([ew3, ew2, rb, ra]), "col": c_sun if ew3.y >= ew0.y else c_shd})
	else:
		var xm := (ex0 + ex1) * 0.5
		ra = _proj(map, xm, ey0, cam_local, center_px, origin_e_m, origin_n_m) - Vector2(0.0, z_top + ridge_h)
		rb = _proj(map, xm, ey1, cam_local, center_px, origin_e_m, origin_n_m) - Vector2(0.0, z_top + ridge_h)
		faces.append({"pts": PackedVector2Array([ew0, ew1, ra]), "col": c_gable})
		faces.append({"pts": PackedVector2Array([ew3, ew2, rb]), "col": c_gable.darkened(0.18)})
		faces.append({"pts": PackedVector2Array([ew0, ew3, rb, ra]), "col": c_sun if ew0.y > ew1.y else c_shd})
		faces.append({"pts": PackedVector2Array([ew1, ew2, rb, ra]), "col": c_sun if ew1.y >= ew0.y else c_shd})

	for f: Dictionary in faces:
		var pts: PackedVector2Array = f["pts"] as PackedVector2Array
		var sum_y := 0.0
		for p: Vector2 in pts:
			sum_y += p.y
		f["cy"] = sum_y / float(pts.size())
	faces.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return float(a["cy"]) < float(b["cy"]))

	for f: Dictionary in faces:
		var pts: PackedVector2Array = f["pts"] as PackedVector2Array
		_poly(target, is_rid, pts, _with_alpha(f["col"] as Color, alpha))
		for pi in pts.size():
			_line(target, is_rid, pts[pi], pts[(pi + 1) % pts.size()], _with_alpha(c_edge, alpha * 0.75), maxf(1.0, zoom))
	_line(target, is_rid, ra, rb, _with_alpha(c_ridge, alpha), maxf(1.5, 2.2 * zoom))
