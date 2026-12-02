class_name OsmBuildingRasterizer
extends RefCounted
## Rasterizes OSM building footprints into grid-aligned walls, doors, and roof_rects.

const Parcelizer = preload("res://src/world/streaming/osm_building_parcelizer.gd")
const LAND_KIND := ChunkData.TileType
const MASS_STEP := 4
const HouseGen = preload("res://src/world/gameplay/procedural_house_generator.gd")


static func _polygon_metrics(pts: Array[Vector2]) -> Dictionary:
	var n := pts.size()
	if n < 3:
		return {"area": 0.0, "centroid": Vector2.ZERO, "min": Vector2.ZERO, "max": Vector2.ZERO}
	var min_v := Vector2(INF, INF)
	var max_v := Vector2(-INF, -INF)
	var area2 := 0.0
	var cx_acc := 0.0
	var cy_acc := 0.0
	for i in n:
		var a := pts[i]
		var b := pts[(i + 1) % n]
		min_v.x = minf(min_v.x, a.x)
		min_v.y = minf(min_v.y, a.y)
		max_v.x = maxf(max_v.x, a.x)
		max_v.y = maxf(max_v.y, a.y)
		var cross := a.x * b.y - b.x * a.y
		area2 += cross
		cx_acc += (a.x + b.x) * cross
		cy_acc += (a.y + b.y) * cross
	var area := absf(area2) * 0.5
	var centroid := (min_v + max_v) * 0.5
	if absf(area2) > 1e-4:
		centroid = Vector2(cx_acc / (3.0 * area2), cy_acc / (3.0 * area2))
	return {"area": area, "centroid": centroid, "min": min_v, "max": max_v}


static func _mask_or_poly(mask: PackedByteArray, x: int, y: int, local_pts: Array[Vector2]) -> bool:
	if x >= 0 and x < 64 and y >= 0 and y < 64:
		return mask[y * 64 + x] == 1
	return Parcelizer._point_in_polygon(Vector2(float(x) + 0.5, float(y) + 0.5), local_pts)


static func _prune_thin_stubs(mask: PackedByteArray, local_pts: Array[Vector2]) -> PackedByteArray:
	var core := PackedByteArray()
	core.resize(66 * 66)
	for cy in range(-1, 65):
		for cx in range(-1, 65):
			var solid := true
			for dy in range(-1, 2):
				for dx in range(-1, 2):
					if not _mask_or_poly(mask, cx + dx, cy + dy, local_pts):
						solid = false
						break
				if not solid:
					break
			if solid:
				core[(cy + 1) * 66 + (cx + 1)] = 1

	var cleaned := PackedByteArray()
	cleaned.resize(64 * 64)
	for y in 64:
		for x in 64:
			if mask[y * 64 + x] == 0:
				continue
			var has_core := false
			for dy in range(-1, 2):
				for dx in range(-1, 2):
					if core[(y + dy + 1) * 66 + (x + dx + 1)] == 1:
						has_core = true
						break
				if has_core:
					break
			if has_core:
				cleaned[y * 64 + x] = 1
	return cleaned


static func _decompose_mask_to_rects(
	mask: PackedByteArray,
	min_x: int,
	min_y: int,
	max_x: int,
	max_y: int,
	x0: int,
	y0: int
) -> Array[Rect2i]:
	var bw := max_x - min_x + 1
	var bh := max_y - min_y + 1
	var filled := 0
	for y in range(min_y, max_y + 1):
		for x in range(min_x, max_x + 1):
			if mask[y * 64 + x] != 0:
				filled += 1
	if filled >= int(float(bw * bh) * 0.86):
		return [Rect2i(x0 + min_x, y0 + min_y, bw, bh)]

	var work := mask.duplicate()
	var rects: Array[Rect2i] = []
	var heights := PackedInt32Array()
	heights.resize(64)
	for _iter in 12:
		heights.fill(0)
		var best_area := 0
		var best_rect := Rect2i()
		for y in range(min_y, max_y + 1):
			for x in range(min_x, max_x + 1):
				heights[x] = heights[x] + 1 if work[y * 64 + x] != 0 else 0
			for x in range(min_x, max_x + 1):
				var h := heights[x]
				if h <= 0:
					continue
				var min_h := h
				for rx in range(x, min_x - 1, -1):
					min_h = mini(min_h, heights[rx])
					if min_h <= 0:
						break
					var rw := x - rx + 1
					if rw >= 3 and min_h >= 3:
						var area := rw * min_h
						if area > best_area:
							best_area = area
							best_rect = Rect2i(rx, y - min_h + 1, rw, min_h)
		if best_area <= 0:
			break
		rects.append(Rect2i(x0 + best_rect.position.x, y0 + best_rect.position.y, best_rect.size.x, best_rect.size.y))
		for py in range(best_rect.position.y, best_rect.end.y):
			for px in range(best_rect.position.x, best_rect.end.x):
				work[py * 64 + px] = 0
	if rects.is_empty():
		rects.append(Rect2i(x0 + min_x, y0 + min_y, bw, bh))
	return rects


static func _is_building_tile_clear(chunk: ChunkData, x: int, y: int, road_buf: PackedByteArray) -> bool:
	if x < 0 or x >= 64 or y < 0 or y >= 64:
		return false
	if road_buf[y * 64 + x] != 0:
		return false
	if chunk.get_tile(x, y) != LAND_KIND.GRASS:
		return false
	for oy in range(-1, 2):
		var ny := y + oy
		if ny < 0 or ny >= 64:
			continue
		for ox in range(-1, 2):
			if ox == 0 and oy == 0:
				continue
			var nx := x + ox
			if nx < 0 or nx >= 64:
				continue
			var nt := chunk.get_tile(nx, ny)
			if nt == LAND_KIND.WALL or nt == LAND_KIND.FLOOR or nt == LAND_KIND.DOOR_CLOSED or nt == LAND_KIND.DOOR_OPEN:
				return false
	return true


static func rasterize_massed_building_local(
	chunk: ChunkData,
	x0: int,
	y0: int,
	local_pts: Array[Vector2],
	b_id: String,
	meta_info: Dictionary = {},
	road_buffer: PackedByteArray = PackedByteArray()
) -> void:
	if local_pts.size() < 3:
		return
	var metrics := _polygon_metrics(local_pts)
	var min_v: Vector2 = metrics["min"] as Vector2
	var max_v: Vector2 = metrics["max"] as Vector2
	if max_v.x < 0.0 or min_v.x >= 64.0 or max_v.y < 0.0 or min_v.y >= 64.0:
		return

	var buf := road_buffer if road_buffer.size() == 4096 else OsmOnDemandStreamer.build_road_buffer_mask(chunk)
	var poly_area := float(metrics["area"])
	var centroid := metrics["centroid"] as Vector2
	var bw := max_v.x - min_v.x
	var bh := max_v.y - min_v.y
	var poi_role := String(meta_info.get("role", "residential"))
	var btype := String(meta_info.get("btype", "yes"))
	var bname := String(meta_info.get("name", ""))
	var is_explicit_large := (poi_role != "residential") or (btype in [
		"hospital", "clinic", "pharmacy", "supermarket", "mall", "retail", "commercial",
		"industrial", "warehouse", "school", "university", "college", "public", "civic", "government", "military"
	])

	var road_tiles: Array[Vector2i] = []
	for y in 64:
		for x in 64:
			var ct := chunk.get_tile(x, y)
			if ct == LAND_KIND.ROAD or ct == LAND_KIND.BRIDGE:
				road_tiles.append(Vector2i(x, y))

	if not is_explicit_large and poly_area >= 135.0 and (bw > 13.0 or bh > 13.0):
		if Parcelizer._parcelize_residential_block(chunk, x0, y0, local_pts, min_v, max_v, poly_area, b_id, buf, road_tiles):
			return

	var interior_mask := PackedByteArray()
	interior_mask.resize(64 * 64)

	if (not is_explicit_large) or poly_area < 150.0 or (bw <= 13.0 and bh <= 13.0):
		var aspect_w := maxf(1.0, bw)
		var aspect_h := maxf(1.0, bh)
		var max_w := maxi(5, roundi(bw)) if is_explicit_large else mini(9, maxi(5, roundi(bw)))
		var max_h := maxi(5, roundi(bh)) if is_explicit_large else mini(9, maxi(5, roundi(bh)))
		var rw := clampi(roundi(sqrt(maxf(25.0, poly_area) * aspect_w / aspect_h)), 5, max_w)
		var rh := clampi(roundi(sqrt(maxf(25.0, poly_area) * aspect_h / aspect_w)), 5, max_h)
		var rx0 := roundi(centroid.x - float(rw) * 0.5)
		var ry0 := roundi(centroid.y - float(rh) * 0.5)
		var sx0 := maxi(0, rx0)
		var sx1 := mini(63, rx0 + rw - 1)
		var sy0 := maxi(0, ry0)
		var sy1 := mini(63, ry0 + rh - 1)
		for y in range(sy0, sy1 + 1):
			for x in range(sx0, sx1 + 1):
				if _is_building_tile_clear(chunk, x, y, buf):
					interior_mask[y * 64 + x] = 1
	else:
		var cl_min_x := clampi(floori(min_v.x), 0, 63)
		var cl_max_x := clampi(ceili(max_v.x), 0, 63)
		var cl_min_y := clampi(floori(min_v.y), 0, 63)
		var cl_max_y := clampi(ceili(max_v.y), 0, 63)
		var start_wx := floori(float(x0 + cl_min_x) / float(MASS_STEP)) * MASS_STEP
		var end_wx := x0 + cl_max_x
		var start_wy := floori(float(y0 + cl_min_y) / float(MASS_STEP)) * MASS_STEP
		var end_wy := y0 + cl_max_y
		for wy in range(start_wy, end_wy + 1, MASS_STEP):
			var by := wy - y0
			for wx in range(start_wx, end_wx + 1, MASS_STEP):
				var bx := wx - x0
				var hits := 0
				for oy in [1.0, 3.0]:
					for ox in [1.0, 3.0]:
						if Parcelizer._point_in_polygon(Vector2(float(bx) + ox, float(by) + oy), local_pts):
							hits += 1
				var center_hit := Parcelizer._point_in_polygon(Vector2(float(bx) + 2.0, float(by) + 2.0), local_pts)
				if hits >= 2 or (center_hit and hits >= 1):
					for dy in MASS_STEP:
						var ly := by + dy
						if ly < 0 or ly >= 64:
							continue
						for dx in MASS_STEP:
							var lx := bx + dx
							if lx < 0 or lx >= 64:
								continue
							if _is_building_tile_clear(chunk, lx, ly, buf):
								interior_mask[ly * 64 + lx] = 1

	interior_mask = _prune_thin_stubs(interior_mask, local_pts)
	# Remove any isolated 1-tile stubs so stray wall pillars never spawn
	for y in 64:
		for x in 64:
			if interior_mask[y * 64 + x] == 0:
				continue
			var n_cnt := 0
			if x > 0 and interior_mask[y * 64 + x - 1] != 0: n_cnt += 1
			if x < 63 and interior_mask[y * 64 + x + 1] != 0: n_cnt += 1
			if y > 0 and interior_mask[(y - 1) * 64 + x] != 0: n_cnt += 1
			if y < 63 and interior_mask[(y + 1) * 64 + x] != 0: n_cnt += 1
			if n_cnt < 2:
				interior_mask[y * 64 + x] = 0

	var min_bx := 64
	var min_by := 64
	var max_bx := -1
	var max_by := -1
	var filled_count := 0
	for y in 64:
		for x in 64:
			if interior_mask[y * 64 + x] == 0:
				continue
			filled_count += 1
			min_bx = mini(min_bx, x)
			min_by = mini(min_by, y)
			max_bx = maxi(max_bx, x)
			max_by = maxi(max_by, y)

	if max_bx < min_bx or max_by < min_by:
		return
	var bw_i := max_bx - min_bx + 1
	var bh_i := max_by - min_by + 1
	if bw_i < 4 or bh_i < 4 or filled_count < 12:
		return

	var wall_tiles: Array[Vector2i] = []
	for y in range(min_by, max_by + 1):
		for x in range(min_bx, max_bx + 1):
			if interior_mask[y * 64 + x] == 0:
				continue
			var is_edge := (
				x == 0 or x == 63 or y == 0 or y == 63
				or interior_mask[y * 64 + x - 1] == 0
				or interior_mask[y * 64 + x + 1] == 0
				or interior_mask[(y - 1) * 64 + x] == 0
				or interior_mask[(y + 1) * 64 + x] == 0
			)
			if is_edge:
				chunk.set_tile(x, y, LAND_KIND.WALL)
				wall_tiles.append(Vector2i(x, y))
			else:
				chunk.set_tile(x, y, LAND_KIND.FLOOR)

	Parcelizer._subdivide_large_building(chunk, min_bx, min_by, max_bx, max_by, x0, y0, b_id)
	var m_ent := Parcelizer._place_road_facing_door(chunk, wall_tiles, road_tiles, x0, y0, b_id)
	var h_seed := absi(b_id.hash())
	var archetype := Parcelizer._classify_building_archetype(poi_role, btype, bw_i, bh_i, filled_count, h_seed)
	if archetype == "supermarket_vn":
		poi_role = "market"
	var has_levels := bool(meta_info.get("has_levels", false))
	var levels := clampi(int(meta_info.get("levels", 1)), 1, 5)
	if not has_levels:
		if archetype == "townhouse_vn":
			levels = 2 + (h_seed % 3)
		elif archetype == "clinic_vn" and filled_count >= 80:
			levels = 2
		elif archetype == "supermarket_vn":
			levels = 1 if filled_count < 320 else 2
		else:
			levels = 1
	var roof_rects := _decompose_mask_to_rects(interior_mask, min_bx, min_by, max_bx, max_by, x0, y0)
	chunk.add_entity({
		"kind": "building",
		"role": "building",
		"id": b_id,
		"entity_id": b_id,
		"name": bname,
		"poi_role": poi_role,
		"bounds": Rect2i(x0 + min_bx, y0 + min_by, bw_i, bh_i),
		"meta": {
			"levels": levels,
			"inferred_levels": false,
			"poi_role": poi_role,
			"btype": btype,
			"archetype": archetype,
			"roof_rects": roof_rects,
			"entrance_tile": m_ent,
			"portal_building": true,
			"solid_exterior": true,
			"interior_size": Vector2i(20, 28) if archetype == "supermarket_vn" else Vector2i(bw_i, bh_i),
			"style_seed": h_seed,
		},
	})
	HouseGen._furnish_building_interior(chunk, x0, y0, Rect2i(min_bx, min_by, bw_i, bh_i), archetype, h_seed, b_id, false)
	for y in range(min_by, max_by + 1):
		for x in range(min_bx, max_bx + 1):
			if interior_mask[y * 64 + x] != 0:
				chunk.set_tile(x, y, LAND_KIND.WALL)


static func _rasterize_building(chunk: ChunkData, x0: int, y0: int, el: Dictionary, road_buffer: PackedByteArray) -> void:
	var pts: Array = el.get("pts", [])
	if pts.size() < 3:
		return
	var local_pts: Array[Vector2] = []
	local_pts.resize(pts.size())
	for i in pts.size():
		var p: Array = pts[i] as Array
		local_pts[i] = Vector2(float(int(p[0]) - x0), float(int(p[1]) - y0))
	var b_id := "osm:" + str(el.get("id", 0))
	rasterize_massed_building_local(chunk, x0, y0, local_pts, b_id, el, road_buffer)

