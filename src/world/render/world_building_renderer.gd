class_name WorldBuildingRenderer
extends RefCounted
## Renders seamless connected thin walls, aligned doorways, green-shuttered
## Vietnamese windows, and unified 3D pitched/terrace Vietnamese roofs.

const CountryStyle = preload("res://src/world/render/country_building_style.gd")

const WALL_THICKNESS := 0.28
const WALL_HALF_T := WALL_THICKNESS * 0.5
const WALL_HEIGHT_PX := 38.0
const STORY_HEIGHT_PX := 26.0

const INK_OUTLINE := Color("151c20")

const FACADE_PALETTES: Array[Dictionary] = [
	{"sun": Color("f6e6c2"), "shade": Color("bdb092"), "trim": Color("fff2d6")}, # Vôi vàng Hà Nội / Sài Gòn
	{"sun": Color("ebe4d2"), "shade": Color("b5afa0"), "trim": Color("f7f2e4")}, # Vôi kem nhạt
	{"sun": Color("d5e0ce"), "shade": Color("9fa998"), "trim": Color("e6efe0")}, # Xanh rêu vôi cũ
	{"sun": Color("ebd0be"), "shade": Color("b59b8a"), "trim": Color("f5dfd0")}, # Gạch vữa ấm
]


class DrawBatch:
	var verts := PackedVector2Array()
	var cols := PackedColorArray()
	var uvs := PackedVector2Array()

	func push_tri(a: Vector2, b: Vector2, c: Vector2, col: Color) -> void:
		var wuv := CountryStyle.white_uv()
		verts.append(a)
		verts.append(b)
		verts.append(c)
		cols.append(col)
		cols.append(col)
		cols.append(col)
		uvs.append(wuv)
		uvs.append(wuv)
		uvs.append(wuv)

	func push_tri_uv(a: Vector2, b: Vector2, c: Vector2, uva: Vector2, uvb: Vector2, uvc: Vector2, col: Color) -> void:
		verts.append(a)
		verts.append(b)
		verts.append(c)
		cols.append(col)
		cols.append(col)
		cols.append(col)
		uvs.append(uva)
		uvs.append(uvb)
		uvs.append(uvc)

	func push_quad(a: Vector2, b: Vector2, c: Vector2, d: Vector2, col: Color) -> void:
		var wuv := CountryStyle.white_uv()
		push_quad_uv(a, b, c, d, wuv, wuv, wuv, wuv, col)

	func push_quad_uv(a: Vector2, b: Vector2, c: Vector2, d: Vector2, uva: Vector2, uvb: Vector2, uvc: Vector2, uvd: Vector2, col: Color) -> void:
		verts.append(a)
		verts.append(b)
		verts.append(c)
		verts.append(a)
		verts.append(c)
		verts.append(d)
		cols.append(col)
		cols.append(col)
		cols.append(col)
		cols.append(col)
		cols.append(col)
		cols.append(col)
		uvs.append(uva)
		uvs.append(uvb)
		uvs.append(uvc)
		uvs.append(uva)
		uvs.append(uvc)
		uvs.append(uvd)


static func new_batch() -> DrawBatch:
	return DrawBatch.new()


static func _push_tri(batch: DrawBatch, a: Vector2, b: Vector2, c: Vector2, col: Color) -> void:
	batch.push_tri(a, b, c, col)


static func _push_quad(batch: DrawBatch, a: Vector2, b: Vector2, c: Vector2, d: Vector2, col: Color) -> void:
	batch.push_quad(a, b, c, d, col)


static func _push_quad_rect_uv(batch: DrawBatch, a: Vector2, b: Vector2, c: Vector2, d: Vector2, uv_rect: Rect2, col: Color) -> void:
	if not uv_rect.has_area():
		batch.push_quad(a, b, c, d, col)
		return
	var u0 := uv_rect.position.x
	var v0 := uv_rect.position.y
	var u1 := uv_rect.end.x
	var v1 := uv_rect.end.y
	batch.push_quad_uv(a, b, c, d, Vector2(u0, v1), Vector2(u1, v1), Vector2(u1, v0), Vector2(u0, v0), col)


static func _push_seg(batch: DrawBatch, a: Vector2, b: Vector2, width: float, col: Color) -> void:
	var diff := b - a
	var len_sq := diff.length_squared()
	if len_sq <= 0.0001:
		return
	var n := diff.orthogonal() * (width * 0.5 / sqrt(len_sq))
	batch.push_quad(a - n, b - n, b + n, a + n, col)


static func flush_batch(target: Variant, is_rid: bool, batch: DrawBatch, tex_rid: RID = RID()) -> void:
	if batch.verts.is_empty():
		return
	var rid: RID = (target as RID) if is_rid else (target as CanvasItem).get_canvas_item()
	if tex_rid.is_valid() and batch.uvs.size() == batch.verts.size():
		RenderingServer.canvas_item_add_triangle_array(rid, PackedInt32Array(), batch.verts, batch.cols, batch.uvs, PackedInt32Array(), PackedFloat32Array(), tex_rid)
	else:
		RenderingServer.canvas_item_add_triangle_array(rid, PackedInt32Array(), batch.verts, batch.cols)


static func build_array_mesh(verts: PackedVector2Array, cols: PackedColorArray, uvs: PackedVector2Array = PackedVector2Array()) -> ArrayMesh:
	if verts.is_empty():
		return null
	var mesh := ArrayMesh.new()
	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_COLOR] = cols
	if uvs.size() == verts.size():
		arrays[Mesh.ARRAY_TEX_UV] = uvs
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh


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
	batch: DrawBatch,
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
	draw_plinth: bool = true,
	uv_side: Rect2 = Rect2(),
	uv_top: Rect2 = Rect2()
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

	_push_quad_rect_uv(batch, base[li], base[fi], top[fi], top[li], uv_side, cl)
	_push_quad_rect_uv(batch, base[fi], base[ri], top[ri], top[fi], uv_side, cr)
	if draw_plinth and h_px >= 14.0 * zoom:
		# Ground contact AO shadow + dark plinth baseboard
		_push_seg(batch, base[li], base[fi], maxf(2.0, 2.5 * zoom), Color(0.04, 0.07, 0.08, 0.38 * alpha))
		_push_seg(batch, base[fi], base[ri], maxf(2.0, 2.5 * zoom), Color(0.04, 0.07, 0.08, 0.38 * alpha))
		if not uv_side.has_area():
			var ph := minf(4.5 * zoom, h_px * 0.20)
			var pl_col := _with_alpha(col_left.darkened(0.28), alpha)
			var pr_col := _with_alpha(col_right.darkened(0.28), alpha)
			_push_quad(batch, base[li], base[fi], base[fi] - Vector2(0.0, ph), base[li] - Vector2(0.0, ph), pl_col)
			_push_quad(batch, base[fi], base[ri], base[ri] - Vector2(0.0, ph), base[fi] - Vector2(0.0, ph), pr_col)
	_push_quad_rect_uv(batch, top[0], top[1], top[2], top[3], uv_top, ct)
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


static func _append_window_on_face(batch: DrawBatch, p_a: Vector2, p_b: Vector2, h_px: float, zoom: float, alpha: float, boarded: bool = false, style_id: String = "vn") -> void:
	if p_a.distance_to(p_b) < 12.0 * zoom:
		return
	var u0 := 0.22
	var u1 := 0.78
	var z_bot := h_px * 0.26
	var z_top := h_px * 0.76
	var ba := p_a.lerp(p_b, u0) - Vector2(0.0, z_bot)
	var bb := p_a.lerp(p_b, u1) - Vector2(0.0, z_bot)
	var ta := p_a.lerp(p_b, u0) - Vector2(0.0, z_top)
	var tb := p_a.lerp(p_b, u1) - Vector2(0.0, z_top)
	var c_ink := _with_alpha(INK_OUTLINE, alpha)
	var win_uv := CountryStyle.get_uv("window_shutter", style_id)
	if win_uv.has_area():
		_push_quad_rect_uv(batch, ba, bb, tb, ta, win_uv, _with_alpha(Color.WHITE, alpha))
	else:
		_push_quad(batch, ba, bb, tb, ta, _with_alpha(Color("263c42"), alpha))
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


static func _archetype_palette(style_id: String, style_seed: int, archetype: String) -> Dictionary:
	if archetype == "clinic_vn":
		return {"sun": Color("e8f2ea"), "shade": Color("b5c4b8"), "trim": Color("f4faf5")}
	if archetype == "workshop_vn":
		return {"sun": Color("a4b2ba"), "shade": Color("798790"), "trim": Color("bcc8d0")}
	if archetype == "supermarket_vn":
		return {"sun": Color("e2dac8"), "shade": Color("b2ab9b"), "trim": Color("c95a42")}
	var palettes := CountryStyle.get_facade_palettes(style_id)
	return palettes[absi(style_seed) % palettes.size()]


static func append_connected_wall_tile(
	batch: DrawBatch,
	lx: float,
	ly: float,
	tx: int,
	ty: int,
	sid: String,
	mask_nesw: int,
	rot: int,
	alpha: float = 1.0,
	style_id: String = "vn",
	style_seed: int = -1,
	archetype: String = ""
) -> void:
	var pal := _wall_palette(sid)
	var c_top := pal[0]
	var c_left := pal[1]
	var c_right := pal[2]
	var c_out := pal[3]
	var wall_uv := Rect2()
	if sid == "":
		var bseed := style_seed if style_seed >= 0 else absi((tx >> 3) * 73856093 ^ (ty >> 3) * 19349663)
		var f_pal := _archetype_palette(style_id, bseed, archetype)
		var use_brick := (bseed % 5) == 0 and archetype != "clinic_vn" and archetype != "supermarket_vn"
		wall_uv = CountryStyle.get_uv("wall_brick" if use_brick else "wall_stucco", style_id)
		c_top = f_pal["trim"] as Color
		c_left = f_pal["sun"] as Color
		c_right = f_pal["shade"] as Color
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
		face_res = append_iso_prism_batched(batch, null, cx0 - 0.04, cy0 - 0.04, cx1 + 0.04, cy1 + 0.04, 0.0, wh, c_top, c_left, c_right, c_out, rot, Vector2.ZERO, Vector2.ZERO, 0.0, 0.0, 1.0, alpha, true, wall_uv)
	else:
		if has_e or has_w:
			var ex0 := lx if has_w else cx0
			var ex1 := lx + 1.0 if has_e else cx1
			face_res = append_iso_prism_batched(batch, null, ex0, cy0, ex1, cy1, 0.0, wh, c_top, c_left, c_right, c_out, rot, Vector2.ZERO, Vector2.ZERO, 0.0, 0.0, 1.0, alpha, true, wall_uv)
		if has_n or has_s:
			var ny0 := ly if has_n else cy0
			var ny1 := ly + 1.0 if has_s else cy1
			var ns_res := append_iso_prism_batched(batch, null, cx0, ny0, cx1, ny1, 0.0, wh, c_top, c_left, c_right, c_out, rot, Vector2.ZERO, Vector2.ZERO, 0.0, 0.0, 1.0, alpha, true, wall_uv)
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
			var ew_wall := has_e and has_w and not has_n and not has_s
			var spacing_ok := (posmod(tx, 3) == 1) if ew_wall else (posmod(ty, 3) == 1)
			var h_w := absi(tx * 7 + ty * 13)
			if spacing_ok and (h_w % 2) == 0:
				var boarded := (absi(tx * 17 + ty * 31) % 5) == 0
				if la.distance_to(lb_p) >= ra.distance_to(rb_p):
					_append_window_on_face(batch, la, lb_p, wh, 1.0, alpha, boarded, style_id)
				else:
					_append_window_on_face(batch, ra, rb_p, wh, 1.0, alpha, boarded, style_id)


static func append_connected_door_tile(
	batch: DrawBatch,
	lx: float,
	ly: float,
	is_open: bool,
	sid: String,
	mask_nesw: int,
	rot: int,
	alpha: float = 1.0,
	style_id: String = "vn"
) -> void:
	var ew_span := (mask_nesw & 10) != 0 or (mask_nesw & 5) == 0
	var wh := WALL_HEIGHT_PX
	var lintel_h := 9.0
	var door_h := wh - lintel_h
	var pal := _wall_palette("wood_wall" if sid == "wood_door" else ("metal_wall" if sid == "gate" else ""))
	var jamb_uv := CountryStyle.get_uv("wall_stucco", style_id) if sid == "" else Rect2()
	var cy0 := ly + 0.5 - WALL_HALF_T
	var cy1 := ly + 0.5 + WALL_HALF_T
	var cx0 := lx + 0.5 - WALL_HALF_T
	var cx1 := lx + 0.5 + WALL_HALF_T

	if ew_span:
		append_iso_prism_batched(batch, null, lx, cy0, lx + 0.22, cy1, 0.0, wh, pal[0], pal[1], pal[2], pal[3], rot, Vector2.ZERO, Vector2.ZERO, 0.0, 0.0, 1.0, alpha, false, jamb_uv)
		append_iso_prism_batched(batch, null, lx + 0.78, cy0, lx + 1.0, cy1, 0.0, wh, pal[0], pal[1], pal[2], pal[3], rot, Vector2.ZERO, Vector2.ZERO, 0.0, 0.0, 1.0, alpha, false, jamb_uv)
		append_iso_prism_batched(batch, null, lx + 0.22, cy0, lx + 0.78, cy1, door_h, lintel_h, pal[0], pal[1], pal[2], pal[3], rot, Vector2.ZERO, Vector2.ZERO, 0.0, 0.0, 1.0, alpha, false, jamb_uv)
	else:
		append_iso_prism_batched(batch, null, cx0, ly, cx1, ly + 0.22, 0.0, wh, pal[0], pal[1], pal[2], pal[3], rot, Vector2.ZERO, Vector2.ZERO, 0.0, 0.0, 1.0, alpha, false, jamb_uv)
		append_iso_prism_batched(batch, null, cx0, ly + 0.78, cx1, ly + 1.0, 0.0, wh, pal[0], pal[1], pal[2], pal[3], rot, Vector2.ZERO, Vector2.ZERO, 0.0, 0.0, 1.0, alpha, false, jamb_uv)
		append_iso_prism_batched(batch, null, cx0, ly + 0.22, cx1, ly + 0.78, door_h, lintel_h, pal[0], pal[1], pal[2], pal[3], rot, Vector2.ZERO, Vector2.ZERO, 0.0, 0.0, 1.0, alpha, false, jamb_uv)

	if not is_open:
		var is_wood := sid == "wood_door" or sid == ""
		var door_uv := CountryStyle.get_uv("door_wood", style_id) if is_wood else Rect2()
		var d_top := Color("885b3a") if is_wood else Color("4a626d")
		var d_left := Color.WHITE if door_uv.has_area() else (Color("9c6d49") if is_wood else Color("5c7782"))
		var d_right := Color("d0ccc4") if door_uv.has_area() else (Color("6e4a2f") if is_wood else Color("3b4f58"))
		var d_out := INK_OUTLINE
		if ew_span:
			append_iso_prism_batched(batch, null, lx + 0.22, ly + 0.44, lx + 0.78, ly + 0.56, 0.0, door_h, d_top, d_left, d_right, d_out, rot, Vector2.ZERO, Vector2.ZERO, 0.0, 0.0, 1.0, alpha, false, door_uv)
			append_iso_prism_batched(batch, null, lx + 0.20, ly + 0.56, lx + 0.80, ly + 0.74, 0.0, 2.5, Color("c4bba5"), Color("a89f8b"), Color("827b6b"), d_out, rot, Vector2.ZERO, Vector2.ZERO, 0.0, 0.0, 1.0, alpha, false)
		else:
			append_iso_prism_batched(batch, null, lx + 0.44, ly + 0.22, lx + 0.56, ly + 0.78, 0.0, door_h, d_top, d_left, d_right, d_out, rot, Vector2.ZERO, Vector2.ZERO, 0.0, 0.0, 1.0, alpha, false, door_uv)
			append_iso_prism_batched(batch, null, lx + 0.56, ly + 0.20, lx + 0.74, ly + 0.80, 0.0, 2.5, Color("c4bba5"), Color("a89f8b"), Color("827b6b"), d_out, rot, Vector2.ZERO, Vector2.ZERO, 0.0, 0.0, 1.0, alpha, false)


static func append_vietnamese_house_roof(
	batch: DrawBatch,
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
	archetype: String = "",
	rot: int = 0,
	style_id: String = "vn"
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
	var f_pal := _archetype_palette(style_id, style_seed, archetype)
	var facade_uv := CountryStyle.get_uv("wall_brick" if ((absi(style_seed) % 5) == 0 and archetype != "clinic_vn" and archetype != "supermarket_vn") else "wall_stucco", style_id)
	if clamped_levels >= 2:
		for lv in range(1, clamped_levels):
			var sh := STORY_HEIGHT_PX * zoom
			var lv_res := append_iso_prism_batched(
				batch, map, x0, y0, x1, y1, z_top, sh,
				(f_pal["trim"] as Color) * Color(shade_mul, shade_mul, shade_mul, 1.0),
				(f_pal["sun"] as Color) * Color(shade_mul, shade_mul, shade_mul, 1.0),
				(f_pal["shade"] as Color) * Color(shade_mul, shade_mul, shade_mul, 1.0),
				INK_OUTLINE,
				rot, cam_local, center_px, origin_e_m, origin_n_m, zoom, alpha, false, facade_uv
			)
			if zoom >= 0.65:
				for side_key: String in ["left_bot", "right_bot"]:
					var seg: Array = lv_res[side_key] as Array
					var pa := seg[0] as Vector2
					var pb := seg[1] as Vector2
					var face_len := pa.distance_to(pb)
					var win_cnt := clampi(floori(face_len / (96.0 * zoom)), 1, 5)
					var p_start := pa.lerp(pb, 0.08)
					var p_end := pa.lerp(pb, 0.92)
					var max_slot_w := 26.0 * zoom
					for wi in win_cnt:
						var slot_a := p_start.lerp(p_end, float(wi) / float(win_cnt))
						var slot_b := p_start.lerp(p_end, float(wi + 1) / float(win_cnt))
						var slot_mid := slot_a.lerp(slot_b, 0.5)
						var half_dir := (slot_b - slot_a) * 0.5
						if half_dir.length() > max_slot_w * 0.5:
							half_dir = half_dir.normalized() * (max_slot_w * 0.5)
						_append_window_on_face(batch, slot_mid - half_dir, slot_mid + half_dir, sh, zoom, alpha, false, style_id)
			z_top += sh

	if archetype == "supermarket_vn":
		# Bold commercial parapet + rooftop skylights & HVAC units
		var para_h := 6.5 * zoom
		var sm_top := Color("6c757a") * Color(shade_mul, shade_mul, shade_mul, 1.0)
		var sm_band := Color("c95a42") * Color(shade_mul, shade_mul, shade_mul, 1.0)
		append_iso_prism_batched(batch, map, x0 - 0.14, y0 - 0.14, x1 + 0.14, y1 + 0.14, z_top, para_h, sm_top, sm_band, sm_band.darkened(0.22), INK_OUTLINE, rot, cam_local, center_px, origin_e_m, origin_n_m, zoom, alpha, false)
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
						append_iso_prism_batched(batch, map, sx0, sy0, sx1, sy1, z_top + para_h, 2.2 * zoom, Color("6fa0a8"), Color("4d7a82"), Color("365860"), INK_OUTLINE, rot, cam_local, center_px, origin_e_m, origin_n_m, zoom, alpha, false)
			# Rooftop HVAC units
			append_iso_prism_batched(batch, map, x0 + 0.8, y0 + 0.8, minf(x1 - 0.4, x0 + 2.2), minf(y1 - 0.4, y0 + 2.0), z_top + para_h, 7.5 * zoom, Color("b4bec4"), Color("929da3"), Color("68737a"), INK_OUTLINE, rot, cam_local, center_px, origin_e_m, origin_n_m, zoom, alpha, false)
		return

	if archetype == "minimart_vn":
		# Flat shop roof + red-and-cream striped storefront awning
		var para_h := 5.0 * zoom
		append_iso_prism_batched(batch, map, x0 - 0.14, y0 - 0.14, x1 + 0.14, y1 + 0.14, z_top, para_h, Color("868b86"), Color("c95a42"), Color("943e2d"), INK_OUTLINE, rot, cam_local, center_px, origin_e_m, origin_n_m, zoom, alpha, false)
		if zoom >= 0.55:
			var aw_y0 := y1 - 0.1
			var aw_y1 := y1 + 0.65
			var segs := clampi(floori((x1 - x0) / 1.1), 3, 8)
			for si in segs:
				var ax0 := lerpf(x0, x1, float(si) / float(segs))
				var ax1 := lerpf(x0, x1, float(si + 1) / float(segs))
				var aw_col := Color("c95a42") if (si & 1) == 0 else Color("e6dec5")
				append_iso_prism_batched(batch, map, ax0, aw_y0, ax1, aw_y1, (WALL_HEIGHT_PX - 11.0) * zoom, 3.2 * zoom, aw_col, aw_col.darkened(0.15), aw_col.darkened(0.3), INK_OUTLINE, rot, cam_local, center_px, origin_e_m, origin_n_m, zoom, alpha, false)
		return

	if archetype == "clinic_vn":
		# Clean medical flat roof + AC box + red cross emblem on front parapet
		var para_h := 5.5 * zoom
		append_iso_prism_batched(batch, map, x0 - 0.14, y0 - 0.14, x1 + 0.14, y1 + 0.14, z_top, para_h, Color("dce6de"), f_pal["sun"] as Color, f_pal["shade"] as Color, INK_OUTLINE, rot, cam_local, center_px, origin_e_m, origin_n_m, zoom, alpha, false)
		if zoom >= 0.55:
			var xm := (x0 + x1) * 0.5
			var ym := (y0 + y1) * 0.5
			var cp := _proj_pt(map, xm, ym, rot, cam_local, center_px, origin_e_m, origin_n_m) - Vector2(0.0, z_top + para_h + 2.0 * zoom)
			var cr := 4.0 * zoom
			var c_red := _with_alpha(Color("c9483b"), alpha)
			_push_quad(batch, cp + Vector2(-cr * 0.35, -cr), cp + Vector2(cr * 0.35, -cr), cp + Vector2(cr * 0.35, cr), cp + Vector2(-cr * 0.35, cr), c_red)
			_push_quad(batch, cp + Vector2(-cr, -cr * 0.35), cp + Vector2(cr, -cr * 0.35), cp + Vector2(cr, cr * 0.35), cp + Vector2(-cr, cr * 0.35), c_red)
		return

	var use_terracotta := (forced_style == "terracotta") or (archetype != "workshop_vn" and forced_style == "" and ((absi(style_seed) % 100) < 55))
	var is_flat_terrace := (archetype == "townhouse_vn" and (absi(style_seed) % 3) != 2) or (archetype == "" and clamped_levels >= 2 and (absi(style_seed) % 2) == 0)
	if is_flat_terrace and forced_style == "":
		var para_h := 5.5 * zoom
		var flat_uv := CountryStyle.get_uv("flat_concrete", style_id)
		append_iso_prism_batched(batch, map, x0 - 0.14, y0 - 0.14, x1 + 0.14, y1 + 0.14, z_top, para_h, Color(shade_mul, shade_mul, shade_mul, 1.0), (f_pal["sun"] as Color) * Color(shade_mul, shade_mul, shade_mul, 1.0), (f_pal["shade"] as Color) * Color(shade_mul, shade_mul, shade_mul, 1.0), INK_OUTLINE, rot, cam_local, center_px, origin_e_m, origin_n_m, zoom, alpha, false, facade_uv, flat_uv)
		if zoom >= 0.50:
			var rw_m := x1 - x0
			var rh_m := y1 - y0
			if rw_m >= 6.0 and rh_m >= 6.0:
				var tum_x0 := lerpf(x0, x1, 0.16)
				var tum_y0 := lerpf(y0, y1, 0.18)
				var tum_x1 := minf(x1 - 0.8, tum_x0 + 2.2)
				var tum_y1 := minf(y1 - 0.8, tum_y0 + 2.0)
				if tum_x1 > tum_x0 + 1.0 and tum_y1 > tum_y0 + 1.0:
					append_iso_prism_batched(batch, map, tum_x0, tum_y0, tum_x1, tum_y1, z_top + para_h, 14.0 * zoom, (f_pal["trim"] as Color) * Color(shade_mul, shade_mul, shade_mul, 1.0), (f_pal["sun"] as Color) * Color(shade_mul, shade_mul, shade_mul, 1.0), (f_pal["shade"] as Color) * Color(shade_mul, shade_mul, shade_mul, 1.0), INK_OUTLINE, rot, cam_local, center_px, origin_e_m, origin_n_m, zoom, alpha, false, facade_uv, flat_uv)
			var tank_uv := CountryStyle.get_uv("rooftop_tank", style_id)
			var txm := lerpf(x0, x1, 0.72)
			var tym := lerpf(y0, y1, 0.68)
			var tp := _proj_pt(map, txm, tym, rot, cam_local, center_px, origin_e_m, origin_n_m) - Vector2(0.0, z_top + para_h)
			var tank_sz := clampf(minf(rw_m, rh_m) * 5.0, 42.0, 56.0) * zoom
			_push_quad_rect_uv(batch, tp + Vector2(-tank_sz * 0.5, 8.0 * zoom), tp + Vector2(tank_sz * 0.5, 8.0 * zoom), tp + Vector2(tank_sz * 0.5, 8.0 * zoom - tank_sz), tp + Vector2(-tank_sz * 0.5, 8.0 * zoom - tank_sz), tank_uv, _with_alpha(Color(shade_mul, shade_mul, shade_mul, 1.0), alpha))
		return

	var ov := 0.24
	var ex0 := x0 - ov
	var ey0 := y0 - ov
	var ex1 := x1 + ov
	var ey1 := y1 + ov
	var bw := ex1 - ex0
	var bh := ey1 - ey0
	var ridge_h := clampf(minf(bw, bh) * 4.5, 13.0, 24.0) * zoom

	var roof_uv := CountryStyle.get_uv("roof_terracotta" if use_terracotta else "roof_tin", style_id)
	var c_sun := Color(shade_mul, shade_mul, shade_mul, 1.0) if roof_uv.has_area() else (Color("965c45") if use_terracotta else Color("4c6368")) * Color(shade_mul, shade_mul, shade_mul, 1.0)
	var c_shd := Color(0.74 * shade_mul, 0.74 * shade_mul, 0.78 * shade_mul, 1.0) if roof_uv.has_area() else (Color("764535") if use_terracotta else Color("384b50")) * Color(shade_mul, shade_mul, shade_mul, 1.0)
	var c_gable := (f_pal["sun"] as Color) * Color(shade_mul, shade_mul, shade_mul, 1.0)
	var c_ridge := (Color("b57b5b") if use_terracotta else Color("6c868c")) * Color(shade_mul, shade_mul, shade_mul, 1.0)
	var c_edge := INK_OUTLINE

	var ew0 := _proj_pt(map, ex0, ey0, rot, cam_local, center_px, origin_e_m, origin_n_m) - Vector2(0.0, z_top)
	var ew1 := _proj_pt(map, ex1, ey0, rot, cam_local, center_px, origin_e_m, origin_n_m) - Vector2(0.0, z_top)
	var ew2 := _proj_pt(map, ex1, ey1, rot, cam_local, center_px, origin_e_m, origin_n_m) - Vector2(0.0, z_top)
	var ew3 := _proj_pt(map, ex0, ey1, rot, cam_local, center_px, origin_e_m, origin_n_m) - Vector2(0.0, z_top)

	var ra: Vector2
	var rb: Vector2
	var faces: Array[Dictionary] = []
	if bw >= bh:
		var ym := (ey0 + ey1) * 0.5
		ra = _proj_pt(map, ex0, ym, rot, cam_local, center_px, origin_e_m, origin_n_m) - Vector2(0.0, z_top + ridge_h)
		rb = _proj_pt(map, ex1, ym, rot, cam_local, center_px, origin_e_m, origin_n_m) - Vector2(0.0, z_top + ridge_h)
		faces.append({"pts": [ew0, ew3, ra], "col": c_gable, "kind": "gable", "e0": ew0, "e1": ew3, "r": ra})
		faces.append({"pts": [ew1, ew2, rb], "col": c_gable.darkened(0.18), "kind": "gable", "e0": ew1, "e1": ew2, "r": rb})
		faces.append({"pts": [ew0, ew1, rb, ra], "col": c_sun if ew0.y > ew3.y else c_shd, "kind": "slope", "e0": ew0, "e1": ew1, "r0": ra, "r1": rb})
		faces.append({"pts": [ew3, ew2, rb, ra], "col": c_sun if ew3.y >= ew0.y else c_shd, "kind": "slope", "e0": ew3, "e1": ew2, "r0": ra, "r1": rb})
	else:
		var xm := (ex0 + ex1) * 0.5
		ra = _proj_pt(map, xm, ey0, rot, cam_local, center_px, origin_e_m, origin_n_m) - Vector2(0.0, z_top + ridge_h)
		rb = _proj_pt(map, xm, ey1, rot, cam_local, center_px, origin_e_m, origin_n_m) - Vector2(0.0, z_top + ridge_h)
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
			if roof_uv.has_area() and String(f.get("kind", "")) == "slope":
				_push_quad_rect_uv(batch, f["e0"] as Vector2, f["e1"] as Vector2, f["r1"] as Vector2, f["r0"] as Vector2, roof_uv, fcol)
			else:
				_push_quad(batch, pts[0] as Vector2, pts[1] as Vector2, pts[2] as Vector2, pts[3] as Vector2, fcol)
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
	draw_plinth: bool = true,
	uv_side: Rect2 = Rect2(),
	uv_top: Rect2 = Rect2()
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
