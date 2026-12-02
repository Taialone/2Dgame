class_name WorldTurfRenderer
extends RefCounted
## Cohesive zone-based turf renderer:
## - Building apron (<= 2m around walls/doors/floors): consistent stained concrete sidewalk
## - Roadside shoulder (<= 1m along roads/bridges): consistent muddy tire tracks
## - Open terrain: large organic biome regions (~18m value noise) blending lush moss grass
##   and blighted cracked earth without 4x4m square patchwork.
## - Indoor floors (TileType.FLOOR / wood_floor): crisp wood planks.

const IsoConst = preload("res://src/world/render/world_iso_constants.gd")
const BuildingRenderer = preload("res://src/world/render/world_building_renderer.gd")

const ZONE_GRASS_MOSS := 0
const ZONE_GRASS_BLIGHTED := 1
const ZONE_MUD_TRACKS := 2
const ZONE_CONCRETE := 3
const ZONE_WOOD_FLOOR := 4
const ZONE_ASPHALT := 5

const ZONE_UV_BOUNDS := [
	[0.120, 0.850, 0.190, 0.750], # 0: dst_classic/turf_grass.png
	[0.086, 0.832, 0.134, 0.742], # 1: zombie_apocalypse/turf_blighted_grass.png
	[0.060, 0.840, 0.060, 0.880], # 2: zombie_apocalypse/turf_muddy_tracks.png
	[0.050, 0.900, 0.050, 0.900], # 3: zombie_apocalypse/turf_stained_concrete.png
	[0.000, 1.000, 0.000, 1.000], # 4: dst_classic/turf_wood_planks_tileable.png
	[0.120, 0.820, 0.060, 0.860], # 5: zombie_apocalypse/turf_cracked_asphalt.png
]


static func _make_layer() -> Dictionary:
	return {
		"pts": PackedVector2Array(),
		"uvs": PackedVector2Array(),
		"cols": PackedColorArray(),
		"idx": PackedInt32Array(),
	}


static func new_batch() -> Dictionary:
	var layers: Array[Dictionary] = []
	for _i in 6:
		layers.append(_make_layer())
	return {
		"layers": layers,
		"stripe_polys": [],
		"textures": [
			IsoConst.get_dst_grass_tex(),
			IsoConst.get_blighted_grass_tex(),
			IsoConst.get_muddy_tracks_tex(),
			IsoConst.get_stained_concrete_tex(),
			IsoConst.get_dst_wood_planks_tex(),
			IsoConst.get_cracked_asphalt_tex(),
		],
	}


static func _hash2(ix: int, iy: int) -> float:
	var h := (ix * 374761393 + iy * 668265263) & 0x7FFFFFFF
	h = ((h ^ (h >> 13)) * 1274126177) & 0x7FFFFFFF
	h = h ^ (h >> 16)
	return float(h & 0xFFFF) / 65535.0


static func _value_noise(x: float, y: float) -> float:
	var ix := floori(x)
	var iy := floori(y)
	var fx := x - float(ix)
	var fy := y - float(iy)
	var ux := fx * fx * (3.0 - 2.0 * fx)
	var uy := fy * fy * (3.0 - 2.0 * fy)
	var a := _hash2(ix, iy)
	var b := _hash2(ix + 1, iy)
	var c := _hash2(ix, iy + 1)
	var d := _hash2(ix + 1, iy + 1)
	return lerpf(lerpf(a, b, ux), lerpf(c, d, ux), uy)


static func classify_zone(grid_chunks: Array[PackedByteArray], min_cx: int, max_cx: int, min_cy: int, max_cy: int, grid_w: int, tx: int, ty: int) -> int:
	var near_road := false
	var building_hits := 0
	for dy in range(-5, 6):
		var ny := ty + dy
		var cy := floori(float(ny) / float(ChunkData.SIZE))
		if cy < min_cy or cy > max_cy:
			continue
		var ly := posmod(ny, ChunkData.SIZE)
		var row_off := (cy - min_cy) * grid_w
		for dx in range(-5, 6):
			if dx == 0 and dy == 0:
				continue
			var nx := tx + dx
			var cx := floori(float(nx) / float(ChunkData.SIZE))
			if cx < min_cx or cx > max_cx:
				continue
			var bytes: PackedByteArray = grid_chunks[row_off + (cx - min_cx)]
			if bytes.is_empty():
				continue
			var lx := posmod(nx, ChunkData.SIZE)
			var nt: int = bytes[(ly << 6) | lx]
			if nt == ChunkData.TileType.WALL or nt == ChunkData.TileType.DOOR_CLOSED or nt == ChunkData.TileType.DOOR_OPEN or nt == ChunkData.TileType.FLOOR:
				if absi(dx) <= 2 and absi(dy) <= 2:
					return ZONE_CONCRETE
				building_hits += 1
			elif absi(dx) <= 1 and absi(dy) <= 1 and (nt == ChunkData.TileType.ROAD or nt == ChunkData.TileType.BRIDGE):
				near_road = true
	if near_road:
		return ZONE_CONCRETE if building_hits > 0 else ZONE_MUD_TRACKS

	var n := _value_noise(float(tx) / 18.0, float(ty) / 18.0)
	# Urban blocks (multiple buildings nearby) are paved concrete with only small park patches
	if building_hits >= 3:
		return ZONE_GRASS_MOSS if n > 0.78 else ZONE_CONCRETE
	return ZONE_GRASS_BLIGHTED if n > 0.56 else ZONE_GRASS_MOSS


static func append_tile(batch: Dictionary, zone: int, lx: int, ly: int, tx: int, ty: int, rot: int) -> bool:
	var textures: Array = batch["textures"]
	if textures[zone] == null:
		return false
	var layer: Dictionary = (batch["layers"] as Array)[zone]
	var pts: PackedVector2Array = layer["pts"]
	var uvs: PackedVector2Array = layer["uvs"]
	var cols: PackedColorArray = layer["cols"]
	var idx: PackedInt32Array = layer["idx"]
	var base_v := pts.size()

	pts.append(BuildingRenderer.proj_canon(float(lx), float(ly), rot))
	pts.append(BuildingRenderer.proj_canon(float(lx + 1), float(ly), rot))
	pts.append(BuildingRenderer.proj_canon(float(lx + 1), float(ly + 1), rot))
	pts.append(BuildingRenderer.proj_canon(float(lx), float(ly + 1), rot))

	var step := 0.25
	var qx := float(tx & 3) * 0.25
	var qy := float(3 - (ty & 3)) * 0.25

	var uv_b: Array = ZONE_UV_BOUNDS[zone]
	var u_min: float = uv_b[0]
	var u_span: float = uv_b[1]
	var v_min: float = uv_b[2]
	var v_span: float = uv_b[3]
	var u0 := u_min + u_span * qx
	var u1 := u_min + u_span * (qx + step)
	# +ty maps upward in FloatingOrigin.meters_to_iso, so V decreases as ty increases
	var v0 := v_min + v_span * (qy + step)
	var v1 := v_min + v_span * qy

	uvs.append(Vector2(u0, v0))
	uvs.append(Vector2(u1, v0))
	uvs.append(Vector2(u1, v1))
	uvs.append(Vector2(u0, v1))
	cols.append(Color.WHITE)
	cols.append(Color.WHITE)
	cols.append(Color.WHITE)
	cols.append(Color.WHITE)

	idx.append(base_v)
	idx.append(base_v + 1)
	idx.append(base_v + 2)
	idx.append(base_v)
	idx.append(base_v + 2)
	idx.append(base_v + 3)

	layer["pts"] = pts
	layer["uvs"] = uvs
	layer["cols"] = cols
	layer["idx"] = idx
	return true


static func _is_road_at(grid_chunks: Array[PackedByteArray], min_cx: int, max_cx: int, min_cy: int, max_cy: int, grid_w: int, tx: int, ty: int) -> bool:
	var cy := floori(float(ty) / float(ChunkData.SIZE))
	var cx := floori(float(tx) / float(ChunkData.SIZE))
	if cx < min_cx or cx > max_cx or cy < min_cy or cy > max_cy:
		return false
	var bytes: PackedByteArray = grid_chunks[(cy - min_cy) * grid_w + (cx - min_cx)]
	if bytes.is_empty():
		return false
	var t: int = bytes[(posmod(ty, ChunkData.SIZE) << 6) | posmod(tx, ChunkData.SIZE)]
	return t == ChunkData.TileType.ROAD or t == ChunkData.TileType.BRIDGE


static func append_road_tile(batch: Dictionary, grid_chunks: Array[PackedByteArray], min_cx: int, max_cx: int, min_cy: int, max_cy: int, grid_w: int, lx: int, ly: int, tx: int, ty: int, rot: int) -> bool:
	var textures: Array = batch["textures"]
	if textures[ZONE_ASPHALT] == null:
		return false
	var l_dist := 0
	while l_dist < 6 and _is_road_at(grid_chunks, min_cx, max_cx, min_cy, max_cy, grid_w, tx - l_dist - 1, ty):
		l_dist += 1
	var r_dist := 0
	while r_dist < 6 and _is_road_at(grid_chunks, min_cx, max_cx, min_cy, max_cy, grid_w, tx + r_dist + 1, ty):
		r_dist += 1
	var d_dist := 0
	while d_dist < 6 and _is_road_at(grid_chunks, min_cx, max_cx, min_cy, max_cy, grid_w, tx, ty - d_dist - 1):
		d_dist += 1
	var u_dist := 0
	while u_dist < 6 and _is_road_at(grid_chunks, min_cx, max_cx, min_cy, max_cy, grid_w, tx, ty + u_dist + 1):
		u_dist += 1

	var h_span := l_dist + r_dist + 1
	var v_span := d_dist + u_dist + 1
	var ew_road := v_span < h_span

	var layer: Dictionary = (batch["layers"] as Array)[ZONE_ASPHALT]
	var pts: PackedVector2Array = layer["pts"]
	var uvs: PackedVector2Array = layer["uvs"]
	var cols: PackedColorArray = layer["cols"]
	var idx: PackedInt32Array = layer["idx"]
	var base_v := pts.size()
	pts.append(BuildingRenderer.proj_canon(float(lx), float(ly), rot))
	pts.append(BuildingRenderer.proj_canon(float(lx + 1), float(ly), rot))
	pts.append(BuildingRenderer.proj_canon(float(lx + 1), float(ly + 1), rot))
	pts.append(BuildingRenderer.proj_canon(float(lx), float(ly + 1), rot))

	# Sample only the clean interior asphalt (no dark outer border or edge cracks), mirrored across 4x4 tiles for seamless roads
	var mx := (tx & 3) if ((tx >> 2) & 1) == 0 else (3 - (tx & 3))
	var my := (3 - (ty & 3)) if ((ty >> 2) & 1) == 0 else (ty & 3)
	var u0 := 0.19 + 0.22 * (float(mx) * 0.25)
	var u1 := 0.19 + 0.22 * (float(mx + 1) * 0.25)
	if ((tx >> 2) & 1) != 0:
		var tmp_u := u0
		u0 = u1
		u1 = tmp_u
	var v0 := 0.18 + 0.60 * (float(my + 1) * 0.25)
	var v1 := 0.18 + 0.60 * (float(my) * 0.25)
	if ((ty >> 2) & 1) != 0:
		var tmp_v := v0
		v0 = v1
		v1 = tmp_v
	uvs.append(Vector2(u0, v0))
	uvs.append(Vector2(u1, v0))
	uvs.append(Vector2(u1, v1))
	uvs.append(Vector2(u0, v1))

	for _c in 4:
		cols.append(Color.WHITE)
	idx.append(base_v)
	idx.append(base_v + 1)
	idx.append(base_v + 2)
	idx.append(base_v)
	idx.append(base_v + 2)
	idx.append(base_v + 3)
	layer["pts"] = pts
	layer["uvs"] = uvs
	layer["cols"] = cols
	layer["idx"] = idx

	# Draw crisp, straight dashed yellow centerline (Color #a48f3d) on 2-lane roads
	var stripe_polys: Array = batch["stripe_polys"]
	if ew_road and v_span >= 4 and d_dist <= 4 and u_dist <= 4 and (tx & 1) == 0:
		if d_dist == u_dist or d_dist - u_dist == 1:
			var yc := float(ly) + 0.5 + 0.5 * float(u_dist - d_dist)
			var y_prev := _smooth_road_center_y(grid_chunks, min_cx, max_cx, min_cy, max_cy, grid_w, tx - 2, ty, ly, yc)
			var y_next := _smooth_road_center_y(grid_chunks, min_cx, max_cx, min_cy, max_cy, grid_w, tx + 2, ty, ly, yc)
			var y0 := lerpf(y_prev, y_next, 0.35)
			var y1 := lerpf(y_prev, y_next, 0.65)
			stripe_polys.append(PackedVector2Array([
				BuildingRenderer.proj_canon(float(lx) + 0.12, y0 - 0.07, rot),
				BuildingRenderer.proj_canon(float(lx) + 0.88, y1 - 0.07, rot),
				BuildingRenderer.proj_canon(float(lx) + 0.88, y1 + 0.07, rot),
				BuildingRenderer.proj_canon(float(lx) + 0.12, y0 + 0.07, rot),
			]))
	elif (not ew_road) and h_span >= 4 and l_dist <= 4 and r_dist <= 4 and (ty & 1) == 0:
		if l_dist == r_dist or l_dist - r_dist == 1:
			var xc := float(lx) + 0.5 + 0.5 * float(r_dist - l_dist)
			var x_prev := _smooth_road_center_x(grid_chunks, min_cx, max_cx, min_cy, max_cy, grid_w, tx, ty - 2, lx, xc)
			var x_next := _smooth_road_center_x(grid_chunks, min_cx, max_cx, min_cy, max_cy, grid_w, tx, ty + 2, lx, xc)
			var x0 := lerpf(x_prev, x_next, 0.35)
			var x1 := lerpf(x_prev, x_next, 0.65)
			stripe_polys.append(PackedVector2Array([
				BuildingRenderer.proj_canon(x0 - 0.07, float(ly) + 0.12, rot),
				BuildingRenderer.proj_canon(x0 + 0.07, float(ly) + 0.12, rot),
				BuildingRenderer.proj_canon(x1 + 0.07, float(ly) + 0.88, rot),
				BuildingRenderer.proj_canon(x1 - 0.07, float(ly) + 0.88, rot),
			]))
	return true


static func _smooth_road_center_y(grid_chunks: Array[PackedByteArray], min_cx: int, max_cx: int, min_cy: int, max_cy: int, grid_w: int, tx: int, ty: int, base_ly: int, fallback: float) -> float:
	if not _is_road_at(grid_chunks, min_cx, max_cx, min_cy, max_cy, grid_w, tx, ty):
		return fallback
	var d_d := 0
	while d_d < 5 and _is_road_at(grid_chunks, min_cx, max_cx, min_cy, max_cy, grid_w, tx, ty - d_d - 1):
		d_d += 1
	var u_d := 0
	while u_d < 5 and _is_road_at(grid_chunks, min_cx, max_cx, min_cy, max_cy, grid_w, tx, ty + u_d + 1):
		u_d += 1
	if d_d >= 5 or u_d >= 5:
		return fallback
	return float(base_ly) + 0.5 + 0.5 * float(u_d - d_d)


static func _smooth_road_center_x(grid_chunks: Array[PackedByteArray], min_cx: int, max_cx: int, min_cy: int, max_cy: int, grid_w: int, tx: int, ty: int, base_lx: int, fallback: float) -> float:
	if not _is_road_at(grid_chunks, min_cx, max_cx, min_cy, max_cy, grid_w, tx, ty):
		return fallback
	var l_d := 0
	while l_d < 5 and _is_road_at(grid_chunks, min_cx, max_cx, min_cy, max_cy, grid_w, tx - l_d - 1, ty):
		l_d += 1
	var r_d := 0
	while r_d < 5 and _is_road_at(grid_chunks, min_cx, max_cx, min_cy, max_cy, grid_w, tx + r_d + 1, ty):
		r_d += 1
	if l_d >= 5 or r_d >= 5:
		return fallback
	return float(base_lx) + 0.5 + 0.5 * float(r_d - l_d)


static func flush_batch(ground_rid: RID, batch: Dictionary) -> void:
	var layers: Array = batch["layers"]
	var textures: Array = batch["textures"]
	for i in layers.size():
		var tex := textures[i] as Texture2D
		if tex == null:
			continue
		var layer: Dictionary = layers[i]
		var idx: PackedInt32Array = layer["idx"]
		if idx.is_empty():
			continue
		RenderingServer.canvas_item_add_triangle_array(
			ground_rid,
			idx,
			layer["pts"],
			layer["cols"],
			layer["uvs"],
			PackedInt32Array(),
			PackedFloat32Array(),
			tex.get_rid()
		)
	var stripe_polys: Array = batch.get("stripe_polys", [])
	var stripe_col := Color("a48f3d")
	for sp: PackedVector2Array in stripe_polys:
		RenderingServer.canvas_item_add_polygon(ground_rid, sp, PackedColorArray([stripe_col]))
