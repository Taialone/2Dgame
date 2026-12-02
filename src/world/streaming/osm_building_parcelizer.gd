class_name OsmBuildingParcelizer
extends RefCounted
## Subdivides large OSM residential blocks into compact Vietnamese houses and places doors.

const LAND_KIND := ChunkData.TileType
const MASS_STEP := 4
const HouseGen = preload("res://src/world/gameplay/procedural_house_generator.gd")


static func _subdivide_large_building(
	chunk: ChunkData,
	min_bx: int,
	min_by: int,
	max_bx: int,
	max_by: int,
	x0: int,
	y0: int,
	b_id: String
) -> void:
	var span_x := max_bx - min_bx + 1
	var span_y := max_by - min_by + 1
	if span_x < 14 and span_y < 14:
		return
	var do_both := span_x >= 18 and span_y >= 18
	var split_vert := span_x >= span_y
	if split_vert or do_both:
		var mid_x := (min_bx + max_bx) >> 1
		var run_start := -1
		for y in range(min_by + 1, max_by + 1):
			var valid := (
				y < max_by
				and mid_x > 0 and mid_x < 63
				and chunk.get_tile(mid_x, y) == LAND_KIND.FLOOR
				and chunk.get_tile(mid_x - 1, y) == LAND_KIND.FLOOR
				and chunk.get_tile(mid_x + 1, y) == LAND_KIND.FLOOR
			)
			if valid:
				if run_start < 0:
					run_start = y
			elif run_start >= 0:
				var run_len := y - run_start
				if run_len >= 3:
					var door_y := run_start + (run_len >> 1)
					for py in range(run_start, y):
						chunk.set_tile(mid_x, py, LAND_KIND.DOOR_CLOSED if py == door_y else LAND_KIND.WALL)
					chunk.add_entity({
						"kind": "door",
						"entity_id": "%s/int_door_%d_%d" % [b_id, mid_x, door_y],
						"tile_x": x0 + mid_x,
						"tile_y": y0 + door_y,
						"default_open": false,
					})
				run_start = -1
	if (not split_vert) or do_both:
		var mid_y := (min_by + max_by) >> 1
		var run_start := -1
		for x in range(min_bx + 1, max_bx + 1):
			var valid := (
				x < max_bx
				and mid_y > 0 and mid_y < 63
				and chunk.get_tile(x, mid_y) == LAND_KIND.FLOOR
				and chunk.get_tile(x, mid_y - 1) == LAND_KIND.FLOOR
				and chunk.get_tile(x, mid_y + 1) == LAND_KIND.FLOOR
			)
			if valid:
				if run_start < 0:
					run_start = x
			elif run_start >= 0:
				var run_len := x - run_start
				if run_len >= 3:
					var door_x := run_start + (run_len >> 1)
					for px in range(run_start, x):
						chunk.set_tile(px, mid_y, LAND_KIND.DOOR_CLOSED if px == door_x else LAND_KIND.WALL)
					chunk.add_entity({
						"kind": "door",
						"entity_id": "%s/int_door_%d_%d" % [b_id, door_x, mid_y],
						"tile_x": x0 + door_x,
						"tile_y": y0 + mid_y,
						"default_open": false,
					})
				run_start = -1


static func _is_walkable_outside(tile_type: int) -> bool:
	return tile_type == LAND_KIND.GRASS or tile_type == LAND_KIND.ROAD or tile_type == LAND_KIND.BRIDGE


static func _place_road_facing_door(
	chunk: ChunkData,
	wall_tiles: Array[Vector2i],
	road_tiles: Array[Vector2i],
	x0: int,
	y0: int,
	b_id: String,
	solid_exterior: bool = true
) -> Vector2i:
	if wall_tiles.is_empty():
		return Vector2i(-999999, -999999)
	var straight_candidates: Array[Vector2i] = []
	var fallback_candidates: Array[Vector2i] = []
	for wt: Vector2i in wall_tiles:
		if wt.x <= 0 or wt.x >= 63 or wt.y <= 0 or wt.y >= 63:
			continue
		var t_l := chunk.get_tile(wt.x - 1, wt.y)
		var t_r := chunk.get_tile(wt.x + 1, wt.y)
		var t_u := chunk.get_tile(wt.x, wt.y - 1)
		var t_d := chunk.get_tile(wt.x, wt.y + 1)
		var horiz_straight := (
			t_l == LAND_KIND.WALL and t_r == LAND_KIND.WALL
			and ((t_u == LAND_KIND.FLOOR and _is_walkable_outside(t_d)) or (t_d == LAND_KIND.FLOOR and _is_walkable_outside(t_u)))
		)
		var vert_straight := (
			t_u == LAND_KIND.WALL and t_d == LAND_KIND.WALL
			and ((t_l == LAND_KIND.FLOOR and _is_walkable_outside(t_r)) or (t_r == LAND_KIND.FLOOR and _is_walkable_outside(t_l)))
		)
		if horiz_straight or vert_straight:
			straight_candidates.append(wt)
		elif (t_l == LAND_KIND.FLOOR or t_r == LAND_KIND.FLOOR or t_u == LAND_KIND.FLOOR or t_d == LAND_KIND.FLOOR) and (_is_walkable_outside(t_l) or _is_walkable_outside(t_r) or _is_walkable_outside(t_u) or _is_walkable_outside(t_d)):
			fallback_candidates.append(wt)

	var candidates := straight_candidates if not straight_candidates.is_empty() else fallback_candidates
	if candidates.is_empty():
		return Vector2i(-999999, -999999)

	var chosen := candidates[0]
	if not road_tiles.is_empty():
		var best_d2 := 2147483647
		for cand: Vector2i in candidates:
			for rt: Vector2i in road_tiles:
				var dx := cand.x - rt.x
				var dy := cand.y - rt.y
				var d2 := dx * dx + dy * dy
				if d2 < best_d2:
					best_d2 = d2
					chosen = cand
	else:
		for cand: Vector2i in candidates:
			if cand.y < chosen.y or (cand.y == chosen.y and cand.x < chosen.x):
				chosen = cand

	if not solid_exterior:
		chunk.set_tile(chosen.x, chosen.y, LAND_KIND.DOOR_CLOSED)
		chunk.add_entity({
			"kind": "door",
			"entity_id": "%s/door" % b_id,
			"tile_x": x0 + chosen.x,
			"tile_y": y0 + chosen.y,
			"default_open": false,
		})
	for d_off: Vector2i in [Vector2i(0, -1), Vector2i(0, 1), Vector2i(-1, 0), Vector2i(1, 0)]:
		var nx := chosen.x + d_off.x
		var ny := chosen.y + d_off.y
		if nx >= 0 and nx < 64 and ny >= 0 and ny < 64 and _is_walkable_outside(chunk.get_tile(nx, ny)):
			return Vector2i(x0 + nx, y0 + ny)
	return Vector2i(x0 + chosen.x, y0 + chosen.y)


static func _classify_building_archetype(
	poi_role: String,
	btype: String,
	bw: int,
	bh: int,
	filled: int,
	h_seed: int
) -> String:
	if poi_role == "medical":
		return "clinic_vn"
	if poi_role == "industrial":
		return "workshop_vn"
	if poi_role in ["education", "security"]:
		return "townhouse_vn"
	if filled >= 220 or (bw >= 18 and bh >= 18):
		return "supermarket_vn"
	if poi_role == "market":
		return "minimart_vn"
	if btype in ["supermarket", "mall", "commercial", "retail"]:
		return "supermarket_vn" if filled >= 140 else "minimart_vn"
	if (bw <= 7 or bh <= 7) and (h_seed % 4) != 0:
		return "townhouse_vn"
	return "townhouse_vn" if (h_seed % 4) != 0 else "cottage_vn"


static func _parcelize_residential_block(
	chunk: ChunkData,
	x0: int,
	y0: int,
	local_pts: Array[Vector2],
	min_v: Vector2,
	max_v: Vector2,
	poly_area: float,
	b_id: String,
	buf: PackedByteArray,
	road_tiles: Array[Vector2i]
) -> bool:
	var h_base := absi(b_id.hash())
	# Occasionally place 1 compact neighborhood supermarket on huge blocks (>= 420 m^2)
	if poly_area >= 420.0 and (h_base % 4) == 0:
		var sm_w := clampi(roundi((max_v.x - min_v.x) * 0.55), 14, 18)
		var sm_h := clampi(roundi((max_v.y - min_v.y) * 0.55), 12, 16)
		var cx_m := roundi((min_v.x + max_v.x) * 0.5 - float(sm_w) * 0.5)
		var cy_m := roundi((min_v.y + max_v.y) * 0.5 - float(sm_h) * 0.5)
		if cx_m >= 1 and cy_m >= 1 and cx_m + sm_w <= 62 and cy_m + sm_h <= 62:
			var ok_sm := true
			for py in range(cy_m - 1, cy_m + sm_h + 1):
				for px in range(cx_m - 1, cx_m + sm_w + 1):
					if px < 0 or px >= 64 or py < 0 or py >= 64 or buf[py * 64 + px] != 0:
						ok_sm = false
						break
					var ct := chunk.get_tile(px, py)
					if ct != LAND_KIND.GRASS:
						ok_sm = false
						break
				if not ok_sm:
					break
			if ok_sm:
				var w_tiles: Array[Vector2i] = []
				for py in range(cy_m, cy_m + sm_h):
					for px in range(cx_m, cx_m + sm_w):
						var edge := (px == cx_m or px == cx_m + sm_w - 1 or py == cy_m or py == cy_m + sm_h - 1)
						chunk.set_tile(px, py, LAND_KIND.WALL if edge else LAND_KIND.FLOOR)
						if edge:
							w_tiles.append(Vector2i(px, py))
				_subdivide_large_building(chunk, cx_m, cy_m, cx_m + sm_w - 1, cy_m + sm_h - 1, x0, y0, b_id)
				var sm_ent := _place_road_facing_door(chunk, w_tiles, road_tiles, x0, y0, b_id)
				chunk.add_entity({
					"kind": "building", "role": "building", "id": b_id, "entity_id": b_id,
					"name": "Neighborhood Supermarket", "poi_role": "market",
					"bounds": Rect2i(x0 + cx_m, y0 + cy_m, sm_w, sm_h),
					"meta": {"levels": 1, "inferred_levels": false, "poi_role": "market", "btype": "supermarket", "archetype": "supermarket_vn", "roof_rects": [Rect2i(x0 + cx_m, y0 + cy_m, sm_w, sm_h)], "entrance_tile": sm_ent, "portal_building": true, "solid_exterior": true, "interior_size": Vector2i(sm_w, sm_h), "style_seed": h_base},
				})
				HouseGen._furnish_building_interior(chunk, x0, y0, Rect2i(cx_m, cy_m, sm_w, sm_h), "supermarket_vn", h_base, b_id, false)
				for py in range(cy_m, cy_m + sm_h):
					for px in range(cx_m, cx_m + sm_w):
						chunk.set_tile(px, py, LAND_KIND.WALL)
				return true

	# Otherwise parcelize into varied 2-4 story Vietnamese urban shophouses/nhà ống along blocks
	var sx_start := maxi(1, floori(min_v.x))
	var sy_start := maxi(1, floori(min_v.y))
	var sx_end := mini(56, ceili(max_v.x) - 5)
	var sy_end := mini(56, ceili(max_v.y) - 5)
	var stamped := 0
	for ly0 in range(sy_start, sy_end + 1, 8):
		for lx0 in range(sx_start, sx_end + 1, 7):
			var lh := HouseGen._hash4(x0 + lx0, y0 + ly0, h_base, stamped)
			var lw := 4 + (lh % 3) if ((lh >> 2) & 1) == 0 else 5 + (lh % 3)
			var l_h := 6 + ((lh >> 3) % 3) if lw <= 5 else 5 + ((lh >> 3) % 3)
			if lx0 + lw >= 63 or ly0 + l_h >= 63:
				continue
			var center_ok := _point_in_polygon(Vector2(float(lx0) + float(lw) * 0.5, float(ly0) + float(l_h) * 0.5), local_pts)
			if not center_ok:
				continue
			var corner_hits := 0
			for cpt: Vector2 in [
				Vector2(float(lx0) + 0.5, float(ly0) + 0.5),
				Vector2(float(lx0 + lw) - 0.5, float(ly0) + 0.5),
				Vector2(float(lx0) + 0.5, float(ly0 + l_h) - 0.5),
				Vector2(float(lx0 + lw) - 0.5, float(ly0 + l_h) - 0.5),
			]:
				if _point_in_polygon(cpt, local_pts):
					corner_hits += 1
			if corner_hits < 3:
				continue
			var clear := true
			for py in range(ly0 - 1, ly0 + l_h + 1):
				for px in range(lx0 - 1, lx0 + lw + 1):
					if px < 0 or px >= 64 or py < 0 or py >= 64 or buf[py * 64 + px] != 0 or chunk.get_tile(px, py) != LAND_KIND.GRASS:
						clear = false
						break
				if not clear:
					break
			if not clear:
				continue

			var arch_roll := (lh >> 10) % 100
			var arch := "townhouse_vn"
			var role := "residential"
			var lvs := 2 + ((lh >> 6) % 3)
			if arch_roll < 65:
				arch = "townhouse_vn"
			elif arch_roll < 85:
				arch = "minimart_vn"
				role = "market"
				lvs = 1
			elif arch_roll < 93:
				arch = "clinic_vn"
				role = "medical"
				lvs = 2
			else:
				arch = "workshop_vn"
				role = "industrial"
				lvs = 1
			var sub_id := "%s_p%d" % [b_id, stamped]
			var w_tiles: Array[Vector2i] = []
			for py in range(ly0, ly0 + l_h):
				for px in range(lx0, lx0 + lw):
					var edge := (px == lx0 or px == lx0 + lw - 1 or py == ly0 or py == ly0 + l_h - 1)
					chunk.set_tile(px, py, LAND_KIND.WALL if edge else LAND_KIND.FLOOR)
					if edge:
						w_tiles.append(Vector2i(px, py))
			var p_ent := _place_road_facing_door(chunk, w_tiles, road_tiles, x0, y0, sub_id)
			chunk.add_entity({
				"kind": "building", "role": "building", "id": sub_id, "entity_id": sub_id,
				"name": "", "poi_role": role,
				"bounds": Rect2i(x0 + lx0, y0 + ly0, lw, l_h),
				"meta": {"levels": lvs, "inferred_levels": false, "poi_role": role, "btype": "house", "archetype": arch, "roof_rects": [Rect2i(x0 + lx0, y0 + ly0, lw, l_h)], "entrance_tile": p_ent, "portal_building": true, "solid_exterior": true, "interior_size": Vector2i(lw, l_h), "style_seed": lh},
			})
			HouseGen._furnish_building_interior(chunk, x0, y0, Rect2i(lx0, ly0, lw, l_h), arch, lh, sub_id, lw >= 7 and l_h >= 6)
			for py in range(ly0, ly0 + l_h):
				for px in range(lx0, lx0 + lw):
					chunk.set_tile(px, py, LAND_KIND.WALL)
			stamped += 1
	return stamped > 0


static func _point_in_polygon(pt: Vector2, pts: Array[Vector2]) -> bool:
	var inside := false
	var n := pts.size()
	for i in n:
		var a := pts[i]
		var b := pts[(i + 1) % n]
		if (a.y > pt.y) != (b.y > pt.y):
			var ix := a.x + (pt.y - a.y) * (b.x - a.x) / (b.y - a.y)
			if pt.x < ix:
				inside = not inside
	return inside
