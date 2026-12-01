class_name WorldBuildingRenderer
extends RefCounted
## Renders seamless connected thin walls, aligned doorways, green-shuttered
## Vietnamese windows, and unified 3D pitched/terrace Vietnamese roofs.

const CountryStyle = preload("res://src/world/render/country_building_style.gd")
const RoofsFB = preload("res://src/world/render/world_building_roofs_and_fallback.gd")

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

static func append_vietnamese_house_roof(batch: DrawBatch, map: Node2D, bounds: Rect2i, levels: int, style_seed: int, is_player_room: bool, cam_local: Vector2, center_px: Vector2, origin_e_m: float, origin_n_m: float, zoom: float, alpha: float = 1.0, forced_style: String = "", shade_mul: float = 1.0, archetype: String = "", rot: int = 0, style_id: String = "vn") -> void:
	RoofsFB.append_vietnamese_house_roof(batch, map, bounds, levels, style_seed, is_player_room, cam_local, center_px, origin_e_m, origin_n_m, zoom, alpha, forced_style, shade_mul, archetype, rot, style_id)

static func draw_iso_prism(target: Variant, is_rid: bool, map: Node2D, x0: float, y0: float, x1: float, y1: float, z_base_px: float, h_px: float, col_top: Color, col_left: Color, col_right: Color, col_outline: Color, cam_local: Vector2, center_px: Vector2, origin_e_m: float, origin_n_m: float, zoom: float, alpha: float = 1.0, draw_plinth: bool = true) -> Dictionary:
	return RoofsFB.draw_iso_prism(target, is_rid, map, x0, y0, x1, y1, z_base_px, h_px, col_top, col_left, col_right, col_outline, cam_local, center_px, origin_e_m, origin_n_m, zoom, alpha, draw_plinth)

static func _wall_palette(sid: String) -> Array[Color]:
	if sid == "wood_wall":
		return [Color("9c6d49"), Color("8b5f3d"), Color("63432b"), INK_OUTLINE]
	if sid == "metal_wall":
		return [Color("788891"), Color("65747d"), Color("48545c"), INK_OUTLINE]
	return [Color("b4ae95"), Color("9e9a85"), Color("747364"), INK_OUTLINE]

static func draw_connected_wall_tile(target: Variant, is_rid: bool, map: Node2D, tx: int, ty: int, sid: String, mask_nesw: int, cam_local: Vector2, center_px: Vector2, origin_e_m: float, origin_n_m: float, zoom: float, alpha: float = 1.0) -> void:
	RoofsFB.draw_connected_wall_tile(target, is_rid, map, tx, ty, sid, mask_nesw, cam_local, center_px, origin_e_m, origin_n_m, zoom, alpha)

static func draw_connected_door_tile(target: Variant, is_rid: bool, map: Node2D, tx: int, ty: int, is_open: bool, sid: String, mask_nesw: int, cam_local: Vector2, center_px: Vector2, origin_e_m: float, origin_n_m: float, zoom: float, alpha: float = 1.0) -> void:
	RoofsFB.draw_connected_door_tile(target, is_rid, map, tx, ty, is_open, sid, mask_nesw, cam_local, center_px, origin_e_m, origin_n_m, zoom, alpha)

static func draw_vietnamese_house_roof(target: Variant, is_rid: bool, map: Node2D, bounds: Rect2i, levels: int, style_seed: int, is_player_room: bool, cam_local: Vector2, center_px: Vector2, origin_e_m: float, origin_n_m: float, zoom: float, alpha: float = 1.0, forced_style: String = "", shade_mul: float = 1.0) -> void:
	RoofsFB.draw_vietnamese_house_roof(target, is_rid, map, bounds, levels, style_seed, is_player_room, cam_local, center_px, origin_e_m, origin_n_m, zoom, alpha, forced_style, shade_mul)
