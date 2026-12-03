class_name WorldRoofRenderer
extends RefCounted
## Renders unified building roofs, Auto Roof Cutaway, Supermarket campuses, and isolated interiors.

const IsoConst = preload("res://src/world/render/world_iso_constants.gd")
const BuildingRenderer = preload("res://src/world/render/world_building_renderer.gd")
const CountryStyle = preload("res://src/world/render/country_building_style.gd")
const Exploration = preload("res://src/colony/director/colony_exploration.gd")


static func occluding_alpha(od: float, draw_rect: Rect2, pawn_occluders: Array[Dictionary], fade_alpha: float) -> float:
	for occ: Dictionary in pawn_occluders:
		if od > float(occ["d"]) + 0.05 and (occ["rect"] as Rect2).intersects(draw_rect):
			return fade_alpha
	return 1.0


static func collect_visible_roof_buildings(
	map: Node2D,
	min_cx: int,
	max_cx: int,
	min_cy: int,
	max_cy: int,
	floor_id: int,
	vis_bounds: Rect2i
) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var seen: Dictionary = {}
	var vis_f := Rect2(vis_bounds).grow(4.0)
	for cy in range(min_cy, max_cy + 1):
		for cx in range(min_cx, max_cx + 1):
			var chunk: ChunkData = map.sim.streamer.get_chunk(map.sim.region_id, cx, cy, floor_id)
			if chunk == null:
				continue
			for entity: Dictionary in chunk.entities:
				if entity.get("role", entity.get("kind", "")) != "building":
					continue
				var bounds: Variant = entity.get("bounds")
				var rect := Rect2()
				if bounds is Rect2i:
					rect = Rect2(bounds as Rect2i)
				elif bounds is Rect2:
					rect = bounds as Rect2
				elif bounds is Array and (bounds as Array).size() == 4:
					var b_arr := bounds as Array
					rect = Rect2(float(b_arr[0]), float(b_arr[1]), float(b_arr[2]) - float(b_arr[0]), float(b_arr[3]) - float(b_arr[1]))
				else:
					continue
				if rect.size.x < 2.0 or rect.size.y < 2.0 or not rect.intersects(vis_f):
					continue
				var key: String = String(entity.get("id", "%d:%d:%d:%d" % [roundi(rect.position.x), roundi(rect.position.y), roundi(rect.size.x), roundi(rect.size.y)]))
				if seen.has(key):
					continue
				seen[key] = true
				var meta: Dictionary = entity.get("meta", {})
				var levels := int(meta.get("levels", 1))
				var min_dim := minf(rect.size.x, rect.size.y)
				var max_dim := maxf(rect.size.x, rect.size.y)
				if bool(meta.get("inferred_levels", true)) and min_dim >= 5.0 and max_dim >= 6.0:
					var h_b := absi(roundi(rect.position.x) * 31 + roundi(rect.position.y) * 17)
					levels = clampi(floori(min_dim / 7.0) + 1 + (h_b % 2), 2, 3)
				var style_seed := absi(roundi(rect.position.x) * 73856093 ^ roundi(rect.position.y) * 19349663)
				out.append({
					"bounds": rect,
					"levels": clampi(levels, 1, 3),
					"style_seed": style_seed,
					"is_player": false,
					"forced_style": String(meta.get("roof_style", "")),
				})
	if map.room_detector != null and not map.room_detector.rooms.is_empty():
		for room_var: Variant in map.room_detector.rooms.values():
			var room: Dictionary = room_var as Dictionary
			var bounds_r: Rect2i = room.get("bounds", Rect2i()) as Rect2i
			if bounds_r.size.x <= 0 or bounds_r.size.y <= 0:
				continue
			var rrect := Rect2(bounds_r).grow(1.0)
			if not rrect.intersects(vis_f):
				continue
			var rkey := "room:%d:%d:%d:%d" % [bounds_r.position.x, bounds_r.position.y, bounds_r.size.x, bounds_r.size.y]
			if seen.has(rkey):
				continue
			seen[rkey] = true
			out.append({
				"bounds": rrect,
				"levels": 1,
				"style_seed": absi(bounds_r.position.x * 31 + bounds_r.position.y * 17),
				"is_player": true,
				"forced_style": "",
			})
	return out


static func draw_supermarket_exterior_campuses(
	map: Node2D,
	visible_entries: Array[Dictionary],
	expl: Exploration,
	cam_local: Vector2,
	center_px: Vector2,
	origin_e_m: float,
	origin_n_m: float,
	rot: int,
	zoom: float
) -> Array[Dictionary]:
	var bld_overlays: Array[Dictionary] = []
	var yard_tex := IsoConst.get_supermarket_yard_tex()
	var bld_tex := IsoConst.get_supermarket_building_tex()
	if yard_tex == null:
		return bld_overlays
	var tex_sz := yard_tex.get_size()
	var yard_rid := yard_tex.get_rid()
	var canvas_rid := map.get_canvas_item()
	var xform := Transform2D(0.0, Vector2(zoom, zoom), 0.0, center_px - FloatingOrigin.meters_to_iso(map._rotate_local(cam_local)) * zoom)
	var seen: Dictionary = {}
	for ce: Dictionary in visible_entries:
		var ce_cid := String(ce.get("cid", ""))
		for b_raw: Variant in ce.get("roofs", []):
			var b := b_raw as Dictionary
			if bool(b.get("is_player", false)):
				continue
			var k := "%s|%s" % [ce_cid, String(b.get("key", ""))]
			if seen.has(k):
				continue
			seen[k] = true
			if String(b.get("archetype", "")) != "supermarket_vn":
				if zoom >= 0.70 and bool(b.get("portal_building", false)):
					var p_et_raw: Variant = b.get("entrance_tile")
					if p_et_raw is Vector2i:
						var p_et := p_et_raw as Vector2i
						if p_et.x > -900000:
							if expl == null or not expl.enabled or expl.get_tile_fog_state(p_et) != Exploration.FogState.UNEXPLORED:
								map._draw_designation(p_et, Color(0.25, 0.92, 0.95, 0.42))
								var pes_pos: Vector2 = map._world_m_to_screen(Vector2(float(p_et.x) + 0.5 - origin_e_m, float(p_et.y) + 0.5 - origin_n_m), cam_local, center_px)
								if map.font != null:
									map.draw_string(map.font, pes_pos + Vector2(-8.0, -8.0), "[E]", HORIZONTAL_ALIGNMENT_LEFT, -1, 10, Color("63e0e8"))
				continue
			var campus_r: Rect2 = b.get("campus_bounds", b["bounds"]) as Rect2
			var bld_r: Rect2 = b["bounds"] as Rect2
			var mod_col := Color.WHITE
			if expl != null and expl.enabled:
				var cx_m := floori((campus_r.position.x + campus_r.end.x) * 0.5)
				var cy_m := floori((campus_r.position.y + campus_r.end.y) * 0.5)
				var st := expl.get_tile_fog_state(Vector2i(cx_m, cy_m))
				if st == Exploration.FogState.UNEXPLORED:
					mod_col = Color(0.14, 0.15, 0.18, 1.0)
				elif st == Exploration.FogState.EXPLORED:
					mod_col = Color(0.58, 0.58, 0.58, 1.0)
			var p00 := BuildingRenderer.proj_canon(campus_r.position.x - origin_e_m, campus_r.position.y - origin_n_m, rot)
			var p10 := BuildingRenderer.proj_canon(campus_r.end.x - origin_e_m, campus_r.position.y - origin_n_m, rot)
			var p11 := BuildingRenderer.proj_canon(campus_r.end.x - origin_e_m, campus_r.end.y - origin_n_m, rot)
			var p01 := BuildingRenderer.proj_canon(campus_r.position.x - origin_e_m, campus_r.end.y - origin_n_m, rot)
			var iso_box := Rect2(p00, Vector2.ZERO).expand(p10).expand(p11).expand(p01)
			var draw_w := iso_box.size.x * 1.04
			var draw_h := draw_w * (tex_sz.y / maxf(tex_sz.x, 1.0))
			var canon_dst := Rect2(Vector2(iso_box.position.x + (iso_box.size.x - draw_w) * 0.5, iso_box.position.y + (iso_box.size.y - draw_h) * 0.5 - 10.0), Vector2(draw_w, draw_h))
			var screen_dst := Rect2(xform * canon_dst.position, canon_dst.size * zoom)
			RenderingServer.canvas_item_add_texture_rect(canvas_rid, screen_dst, yard_rid, false, mod_col)
			if bld_tex != null:
				var r_min_x := 1e9
				var r_max_x := -1e9
				var r_min_y := 1e9
				var r_max_y := -1e9
				for rc: Vector2 in [
					Vector2(bld_r.position.x - origin_e_m, bld_r.position.y - origin_n_m),
					Vector2(bld_r.end.x - origin_e_m, bld_r.position.y - origin_n_m),
					Vector2(bld_r.end.x - origin_e_m, bld_r.end.y - origin_n_m),
					Vector2(bld_r.position.x - origin_e_m, bld_r.end.y - origin_n_m),
				]:
					var rr: Vector2 = map._rotate_local(rc)
					r_min_x = minf(r_min_x, rr.x)
					r_max_x = maxf(r_max_x, rr.x)
					r_min_y = minf(r_min_y, rr.y)
					r_max_y = maxf(r_max_y, rr.y)
				bld_overlays.append({
					"tex": bld_tex,
					"screen_rect": screen_dst,
					"mod": mod_col,
					"rot_min_x": r_min_x,
					"rot_max_x": r_max_x,
					"rot_min_y": r_min_y,
					"rot_max_y": r_max_y,
					"occluded": false,
				})
			var et_raw: Variant = b.get("entrance_tile")
			if et_raw is Vector2i:
				var et := et_raw as Vector2i
				if et.x > -900000:
					map._draw_designation(et, Color(0.25, 0.92, 0.95, 0.55))
					var es_pos: Vector2 = map._world_m_to_screen(Vector2(float(et.x) + 0.5 - origin_e_m, float(et.y) + 0.5 - origin_n_m), cam_local, center_px)
					if map.font != null:
						map.draw_string(map.font, es_pos + Vector2(-18.0, -10.0), "[E] Market", HORIZONTAL_ALIGNMENT_LEFT, -1, 11, Color("63e0e8"))
	return bld_overlays


static func draw_supermarket_isolated_interior(
	map: Node2D,
	indoor_rect: Rect2,
	cam_local: Vector2,
	center_px: Vector2,
	origin_e_m: float,
	origin_n_m: float,
	rot: int,
	zoom: float,
	floor_id: int,
	style_id: String
) -> void:
	var x0 := floori(indoor_rect.position.x)
	var y0 := floori(indoor_rect.position.y)
	var x1 := ceili(indoor_rect.end.x)
	var y1 := ceili(indoor_rect.end.y)
	var streamer: ChunkStreamer = map.sim.streamer
	var rid: String = String(map.sim.region_id)

	var int_arch := String(map.supermarket_interior.get("archetype", "supermarket_vn")) if ("supermarket_interior" in map) else "supermarket_vn"
	var int_seed := int(map.supermarket_interior.get("style_seed", 0)) if ("supermarket_interior" in map) else 0
	var is_sm_apoc := (int_arch == "supermarket_vn")
	var use_cool_floor := (int_arch == "clinic_vn")
	var fcol_a := Color("8a8d86") if is_sm_apoc else (Color("e4e9ee") if use_cool_floor else Color("d8d0c2"))
	var fcol_b := Color("7d8179") if is_sm_apoc else (Color("d6dde4") if use_cool_floor else Color("cec5b5"))

	# Draw clean interior floor tiles inside the isolated building room (including under walls so no void gap shows)
	var wood_tex: Texture2D = IsoConst.get_dst_wood_planks_tex()
	for ty in range(y0, y1):
		for tx in range(x0, x1):
			var t := streamer.get_tile_at(rid, tx, ty, floor_id)
			var is_door := (t == ChunkData.TileType.DOOR_OPEN or t == ChunkData.TileType.DOOR_CLOSED)
			if t == ChunkData.TileType.FLOOR or t == ChunkData.TileType.CRATE or is_door:
				var p0: Vector2 = map._world_m_to_screen(Vector2(float(tx) - origin_e_m, float(ty) - origin_n_m), cam_local, center_px)
				var p1: Vector2 = map._world_m_to_screen(Vector2(float(tx + 1) - origin_e_m, float(ty) - origin_n_m), cam_local, center_px)
				var p2: Vector2 = map._world_m_to_screen(Vector2(float(tx + 1) - origin_e_m, float(ty + 1) - origin_n_m), cam_local, center_px)
				var p3: Vector2 = map._world_m_to_screen(Vector2(float(tx) - origin_e_m, float(ty + 1) - origin_n_m), cam_local, center_px)
				if is_door and not is_sm_apoc:
					map.draw_colored_polygon(PackedVector2Array([p0, p1, p2, p3]), Color("757168"))
				elif wood_tex != null and not is_sm_apoc and not use_cool_floor:
					var qx := float(tx & 3) * 0.25
					var qy := float(3 - (ty & 3)) * 0.25
					var u0 := qx
					var u1 := qx + 0.25
					var v0 := qy + 0.25
					var v1 := qy
					map.draw_polygon(
						PackedVector2Array([p0, p1, p2, p3]),
						PackedColorArray([Color.WHITE, Color.WHITE, Color.WHITE, Color.WHITE]),
						PackedVector2Array([Vector2(u0, v0), Vector2(u1, v0), Vector2(u1, v1), Vector2(u0, v1)]),
						wood_tex
					)
				else:
					var is_damp := is_sm_apoc and (tx <= 2 or ty <= 2 or ty >= y1 - 3) and ((tx * 7 + ty * 13) % 7 == 0)
					var fcol := Color("6c7068") if is_damp else (fcol_a if ((tx + ty) & 1) == 0 else fcol_b)
					map.draw_colored_polygon(PackedVector2Array([p0, p1, p2, p3]), fcol)

	if is_sm_apoc:
		var back_walls: Array[Vector2i] = []
		for ty in range(y0, y1):
			for tx in range(x0, x1):
				if (tx == x0 or ty == y1 - 1) and streamer.get_tile_at(rid, tx, ty, floor_id) == ChunkData.TileType.WALL:
					back_walls.append(Vector2i(tx, ty))
		back_walls.sort_custom(func(a: Vector2i, b: Vector2i) -> bool: return (a.x - a.y) < (b.x - b.y))
		for wt: Vector2i in back_walls:
			_draw_sm_concrete_wall(map, wt.x, wt.y, cam_local, center_px, origin_e_m, origin_n_m, zoom, 38.0 * zoom, true)
	else:
		# Draw back perimeter walls & doors cached in ArrayMesh (sorted back-to-front by iso Y)
		var center_m := Vector2(float(x0 + x1) * 0.5, float(y0 + y1) * 0.5)
		var sig := [x0, y0, x1, y1, rot, origin_e_m, origin_n_m, map.chunk_cache_rev, int_arch, int_seed]
		if ("_sm_interior_sig" in map) and sig != map._sm_interior_sig:
			var wb := BuildingRenderer.new_batch()
			var back_tiles: Array[Dictionary] = []
			for ty in range(y0, y1):
				for tx in range(x0, x1):
					var t := streamer.get_tile_at(rid, tx, ty, floor_id)
					if t != ChunkData.TileType.WALL and t != ChunkData.TileType.DOOR_CLOSED and t != ChunkData.TileType.DOOR_OPEN:
						continue
					var iso_p := FloatingOrigin.meters_to_iso(map._rotate_local(Vector2(float(tx) + 0.5, float(ty) + 0.5) - center_m))
					if iso_p.y < -0.1:
						back_tiles.append({"tx": tx, "ty": ty, "t": t, "y": iso_p.y})
			back_tiles.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return float(a["y"]) < float(b["y"]))
			for wt: Dictionary in back_tiles:
				var tx := int(wt["tx"])
				var ty := int(wt["ty"])
				var t := int(wt["t"])
				if t == ChunkData.TileType.WALL:
					var wmask := 0
					if streamer.get_tile_at(rid, tx, ty - 1, floor_id) in [ChunkData.TileType.WALL, ChunkData.TileType.DOOR_CLOSED, ChunkData.TileType.DOOR_OPEN]:
						wmask |= 1
					if streamer.get_tile_at(rid, tx + 1, ty, floor_id) in [ChunkData.TileType.WALL, ChunkData.TileType.DOOR_CLOSED, ChunkData.TileType.DOOR_OPEN]:
						wmask |= 2
					if streamer.get_tile_at(rid, tx, ty + 1, floor_id) in [ChunkData.TileType.WALL, ChunkData.TileType.DOOR_CLOSED, ChunkData.TileType.DOOR_OPEN]:
						wmask |= 4
					if streamer.get_tile_at(rid, tx - 1, ty, floor_id) in [ChunkData.TileType.WALL, ChunkData.TileType.DOOR_CLOSED, ChunkData.TileType.DOOR_OPEN]:
						wmask |= 8
					BuildingRenderer.append_connected_wall_tile(wb, float(tx) - origin_e_m, float(ty) - origin_n_m, tx, ty, "", wmask, rot, 1.0, style_id, int_seed, int_arch)
				else:
					var dmask := 0
					if streamer.get_tile_at(rid, tx, ty - 1, floor_id) == ChunkData.TileType.WALL:
						dmask |= 1
					if streamer.get_tile_at(rid, tx + 1, ty, floor_id) == ChunkData.TileType.WALL:
						dmask |= 2
					if streamer.get_tile_at(rid, tx, ty + 1, floor_id) == ChunkData.TileType.WALL:
						dmask |= 4
					if streamer.get_tile_at(rid, tx - 1, ty, floor_id) == ChunkData.TileType.WALL:
						dmask |= 8
					BuildingRenderer.append_connected_door_tile(wb, float(tx) - origin_e_m, float(ty) - origin_n_m, t == ChunkData.TileType.DOOR_OPEN, "", dmask, rot, 1.0, style_id)
			map._sm_interior_mesh = BuildingRenderer.build_array_mesh(wb.verts, wb.cols, wb.uvs)
			map._sm_interior_sig = sig

		if ("_sm_interior_mesh" in map) and map._sm_interior_mesh != null:
			var xform := Transform2D(0.0, Vector2(zoom, zoom), 0.0, center_px - FloatingOrigin.meters_to_iso(map._rotate_local(cam_local)) * zoom)
			RenderingServer.canvas_item_add_mesh(map.get_canvas_item(), map._sm_interior_mesh.get_rid(), xform, Color.WHITE, CountryStyle.get_atlas_rid("vn"))

	# Draw interior furniture & crates mirrored into floor_id = 1
	var int_ch: ChunkData = streamer.get_chunk(rid, 0, 0, floor_id)
	if int_ch != null and not int_ch.entities.is_empty():
		var prop_size := Vector2(IsoConst.CELL_W, IsoConst.CELL_H) * zoom
		var prop_off := Vector2(32.0, IsoConst.DIAMOND_ANCHOR_Y) * zoom
		for ent: Dictionary in int_ch.entities:
			var k := String(ent.get("kind", ""))
			if k != "furniture" and k != "crate":
				continue
			var ftx := int(ent.get("tile_x", 0))
			var fty := int(ent.get("tile_y", 0))
			var f_scr: Vector2 = map._world_m_to_screen(Vector2(float(ftx) + 0.5 - origin_e_m, float(fty) + 0.5 - origin_n_m), cam_local, center_px)
			var f_dst := Rect2(f_scr - prop_off, prop_size)
			if k == "crate":
				map.draw_texture_rect_region(map.atlas_tex, f_dst, IsoConst.OBJ_RECTS[3])
			else:
				var ftype := String(ent.get("furniture_type", "table"))
				if IsoConst.INTERIOR_PROP_RECTS.has(ftype):
					map.draw_texture_rect_region(IsoConst.INTERIOR_PROPS_ATLAS, f_dst, IsoConst.INTERIOR_PROP_RECTS[ftype])
				elif IsoConst.EXTRA_COLONY_RECTS.has(ftype):
					map.draw_texture_rect_region(IsoConst.EXTRA_COLONY_ATLAS, f_dst, IsoConst.EXTRA_COLONY_RECTS[ftype])
				elif map.colony_atlas_tex != null and IsoConst.COLONY_RECTS.has(ftype):
					map.draw_texture_rect_region(map.colony_atlas_tex, f_dst, IsoConst.COLONY_RECTS[ftype])
	if ("supermarket_interior" in map) and map.supermarket_interior.has("exit_tile"):
		var ex_t := map.supermarket_interior["exit_tile"] as Vector2i
		map._draw_designation(ex_t, Color(0.95, 0.78, 0.25, 0.55))
		var ex_pos: Vector2 = map._world_m_to_screen(Vector2(float(ex_t.x) + 0.5 - origin_e_m, float(ex_t.y) + 0.5 - origin_n_m), cam_local, center_px)
		if map.font != null:
			map.draw_string(map.font, ex_pos + Vector2(-16.0, -10.0), "[E] Exit", HORIZONTAL_ALIGNMENT_LEFT, -1, 11, Color("f5d26b"))


static func draw_supermarket_front_cutaway_walls(map: Node2D, indoor_rect: Rect2, cam_local: Vector2, center_px: Vector2, origin_e_m: float, origin_n_m: float, zoom: float, floor_id: int) -> void:
	var x0 := floori(indoor_rect.position.x)
	var y0 := floori(indoor_rect.position.y)
	var x1 := ceili(indoor_rect.end.x)
	var y1 := ceili(indoor_rect.end.y)
	var streamer: ChunkStreamer = map.sim.streamer
	var rid: String = String(map.sim.region_id)
	var int_arch := String(map.supermarket_interior.get("archetype", "supermarket_vn")) if ("supermarket_interior" in map) else "supermarket_vn"
	if int_arch == "supermarket_vn":
		var front_walls: Array[Vector2i] = []
		for ty in range(y0, y1):
			for tx in range(x0, x1):
				if (tx == x1 - 1 or ty == y0) and not (tx == x0 or ty == y1 - 1):
					if streamer.get_tile_at(rid, tx, ty, floor_id) == ChunkData.TileType.WALL:
						front_walls.append(Vector2i(tx, ty))
		front_walls.sort_custom(func(a: Vector2i, b: Vector2i) -> bool: return (a.x - a.y) < (b.x - b.y))
		for wt: Vector2i in front_walls:
			_draw_sm_concrete_wall(map, wt.x, wt.y, cam_local, center_px, origin_e_m, origin_n_m, zoom, 15.0 * zoom, false)
		return
	var rot: int = int(map.camera_rotation) & 3
	var int_seed := int(map.supermarket_interior.get("style_seed", 0)) if ("supermarket_interior" in map) else 0
	var center_m := Vector2(float(x0 + x1) * 0.5, float(y0 + y1) * 0.5)
	var front_tiles: Array[Dictionary] = []
	for ty in range(y0, y1):
		for tx in range(x0, x1):
			var t := streamer.get_tile_at(rid, tx, ty, floor_id)
			if t != ChunkData.TileType.WALL and t != ChunkData.TileType.DOOR_CLOSED and t != ChunkData.TileType.DOOR_OPEN:
				continue
			var iso_p := FloatingOrigin.meters_to_iso(map._rotate_local(Vector2(float(tx) + 0.5, float(ty) + 0.5) - center_m))
			if iso_p.y >= -0.1:
				front_tiles.append({"tx": tx, "ty": ty, "t": t, "y": iso_p.y})
	front_tiles.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return float(a["y"]) < float(b["y"]))
	var wb := BuildingRenderer.new_batch()
	for wt: Dictionary in front_tiles:
		var tx := int(wt["tx"])
		var ty := int(wt["ty"])
		var t := int(wt["t"])
		if t == ChunkData.TileType.WALL:
			var wmask := 0
			if streamer.get_tile_at(rid, tx, ty - 1, floor_id) in [ChunkData.TileType.WALL, ChunkData.TileType.DOOR_CLOSED, ChunkData.TileType.DOOR_OPEN]:
				wmask |= 1
			if streamer.get_tile_at(rid, tx + 1, ty, floor_id) in [ChunkData.TileType.WALL, ChunkData.TileType.DOOR_CLOSED, ChunkData.TileType.DOOR_OPEN]:
				wmask |= 2
			if streamer.get_tile_at(rid, tx, ty + 1, floor_id) in [ChunkData.TileType.WALL, ChunkData.TileType.DOOR_CLOSED, ChunkData.TileType.DOOR_OPEN]:
				wmask |= 4
			if streamer.get_tile_at(rid, tx - 1, ty, floor_id) in [ChunkData.TileType.WALL, ChunkData.TileType.DOOR_CLOSED, ChunkData.TileType.DOOR_OPEN]:
				wmask |= 8
			BuildingRenderer.append_connected_wall_tile(wb, float(tx) - origin_e_m, float(ty) - origin_n_m, tx, ty, "", wmask, rot, 0.35, "vn", int_seed, int_arch)
		else:
			var dmask := 0
			if streamer.get_tile_at(rid, tx, ty - 1, floor_id) == ChunkData.TileType.WALL:
				dmask |= 1
			if streamer.get_tile_at(rid, tx + 1, ty, floor_id) == ChunkData.TileType.WALL:
				dmask |= 2
			if streamer.get_tile_at(rid, tx, ty + 1, floor_id) == ChunkData.TileType.WALL:
				dmask |= 4
			if streamer.get_tile_at(rid, tx - 1, ty, floor_id) == ChunkData.TileType.WALL:
				dmask |= 8
			BuildingRenderer.append_connected_door_tile(wb, float(tx) - origin_e_m, float(ty) - origin_n_m, t == ChunkData.TileType.DOOR_OPEN, "", dmask, rot, 0.45, "vn")
	var mesh := BuildingRenderer.build_array_mesh(wb.verts, wb.cols, wb.uvs)
	map.set_meta("_sm_front_mesh", mesh)
	if mesh != null:
		var xform := Transform2D(0.0, Vector2(zoom, zoom), 0.0, center_px - FloatingOrigin.meters_to_iso(map._rotate_local(cam_local)) * zoom)
		RenderingServer.canvas_item_add_mesh(map.get_canvas_item(), mesh.get_rid(), xform, Color.WHITE, CountryStyle.get_atlas_rid("vn"))


static func _draw_sm_concrete_wall(map: Node2D, tx: int, ty: int, cam_local: Vector2, center_px: Vector2, origin_e_m: float, origin_n_m: float, zoom: float, wall_h: float, show_moss: bool) -> void:
	var p0: Vector2 = map._world_m_to_screen(Vector2(float(tx) - origin_e_m, float(ty) - origin_n_m), cam_local, center_px)
	var p1: Vector2 = map._world_m_to_screen(Vector2(float(tx + 1) - origin_e_m, float(ty) - origin_n_m), cam_local, center_px)
	var p2: Vector2 = map._world_m_to_screen(Vector2(float(tx + 1) - origin_e_m, float(ty + 1) - origin_n_m), cam_local, center_px)
	var p3: Vector2 = map._world_m_to_screen(Vector2(float(tx) - origin_e_m, float(ty + 1) - origin_n_m), cam_local, center_px)
	var up := Vector2(0.0, -wall_h)
	var t0 := p0 + up
	var t1 := p1 + up
	var t2 := p2 + up
	var t3 := p3 + up
	var rust := ((tx * 11 + ty * 17) % 9 == 0)
	map.draw_colored_polygon(PackedVector2Array([p0, p1, t1, t0]), Color("7a523e") if rust else Color("8a8d86"))
	map.draw_colored_polygon(PackedVector2Array([p1, p2, t2, t1]), Color("5a4236") if rust else Color("6c7068"))
	if show_moss and ((tx + ty) % 3 != 0):
		var m_up := Vector2(0.0, -wall_h * 0.28)
		map.draw_colored_polygon(PackedVector2Array([p0, p1, p1 + m_up, p0 + m_up]), Color("4e6346"))
		map.draw_colored_polygon(PackedVector2Array([p1, p2, p2 + m_up, p1 + m_up]), Color("4e6346"))
	map.draw_colored_polygon(PackedVector2Array([t0, t1, t2, t3]), Color("4d524c"))
	var out_col := Color("23211e")
	var lw := maxf(1.0, 1.1 * zoom)
	map.draw_polyline(PackedVector2Array([t0, t1, t2, t3, t0]), out_col, lw)
	map.draw_line(p0, t0, out_col, lw)
	map.draw_line(p1, t1, out_col, lw)
	map.draw_line(p2, t2, out_col, lw)
	map.draw_line(p0, p1, out_col, lw)
	map.draw_line(p1, p2, out_col, lw)


static func draw_unified_roofs_detail(
	map: Node2D,
	vis_bounds: Rect2i,
	cam_local: Vector2,
	center_px: Vector2,
	origin_e_m: float,
	origin_n_m: float,
	need_cutaway_check: bool,
	pawn_occluders: Array[Dictionary],
	visible_entries: Array[Dictionary] = []
) -> int:
	var rot: int = int(map.camera_rotation) & 3
	var zoom: float = float(map.zoom_level)
	var xform := Transform2D(0.0, Vector2(zoom, zoom), 0.0, center_px - FloatingOrigin.meters_to_iso(map._rotate_local(cam_local)) * zoom)
	var expl: Exploration = map.exploration if ("exploration" in map) else null
	var has_fog: bool = expl != null and expl.enabled
	var fog_rev: int = expl.fog_revision if expl != null else 0
	var room_rev: int = map.room_detector.revision if map.room_detector != null else 0

	var vis_cids: Array[String] = []
	for ce: Dictionary in visible_entries:
		vis_cids.append(String(ce.get("cid", "")))

	var active_pawn_m: Array[Vector2] = []
	var active_pawn_tiles: Array[Vector2i] = []
	var canon_occluders: Array[Dictionary] = []
	var pawn_occ_checks: Array[Dictionary] = []
	for cp: ColonistPawn in map.colonists:
		if cp.on_expedition:
			continue
		var pm := Vector2(float(cp.pos.east_mm) * 0.001, float(cp.pos.north_mm) * 0.001)
		active_pawn_m.append(pm)
		active_pawn_tiles.append(Vector2i(floori(pm.x), floori(pm.y)))
		if not cp.downed:
			var c_local: Vector2 = map.sim.floating_origin.world_to_local_meters(cp.pos)
			var c_rot: Vector2 = map._rotate_local(c_local)
			var c_iso: Vector2 = FloatingOrigin.meters_to_iso(c_rot)
			pawn_occ_checks.append({
				"pawn": cp,
				"rot": c_rot,
				"rect": Rect2(c_iso - Vector2(22.0, 44.0), Vector2(44.0, 50.0)),
			})
			if not pawn_occluders.is_empty():
				canon_occluders.append({
					"d": c_rot.x - c_rot.y,
					"rect": Rect2(c_iso - Vector2(34.0, 44.0), Vector2(68.0, 54.0)),
				})
	if active_pawn_m.is_empty():
		var player_m := Vector2(float(map.sim.player_pos.east_mm) * 0.001, float(map.sim.player_pos.north_mm) * 0.001)
		active_pawn_m.append(player_m)
		active_pawn_tiles.append(Vector2i(floori(player_m.x), floori(player_m.y)))

	var cutaway_keys: Array[String] = []
	var occ_keys: Array[String] = []
	var seen: Dictionary = {}
	var buildings: Array[Dictionary] = []
	var has_canon_occ := not canon_occluders.is_empty()

	for ce: Dictionary in visible_entries:
		var ce_cid := String(ce.get("cid", ""))
		for b_raw: Variant in ce.get("roofs", []):
			var b := b_raw as Dictionary
			var k := "%s|%s" % [ce_cid, String(b["key"])]
			if seen.has(k):
				continue
			var b_eid := String(b["key"])
			if map.sim != null and map.sim.streamer != null and bool((map.sim.streamer.entity_deltas.get(b_eid, {}) as Dictionary).get("demolished", false)):
				continue
			seen[k] = true
			var rect: Rect2 = b["bounds"] as Rect2
			var cut_here := false
			if need_cutaway_check and not bool(b.get("portal_building", false)):
				var grow_r := rect.grow(0.5)
				for pi in active_pawn_m.size():
					if grow_r.has_point(active_pawn_m[pi]):
						cut_here = true
						break
			if cut_here:
				cutaway_keys.append(k)
				continue
			var is_occ := false
			if has_canon_occ and not bool(b.get("portal_building", false)):
				var p0 := BuildingRenderer.proj_canon(rect.position.x - origin_e_m, rect.position.y - origin_n_m, rot)
				var p2 := BuildingRenderer.proj_canon(rect.end.x - origin_e_m, rect.end.y - origin_n_m, rot)
				var r_iso := Rect2(p0, Vector2.ZERO).expand(p2).grow(18.0)
				var r_mid: Vector2 = map._rotate_local(Vector2((rect.position.x + rect.end.x) * 0.5 - origin_e_m, (rect.position.y + rect.end.y) * 0.5 - origin_n_m))
				if occluding_alpha(r_mid.x - r_mid.y + 2.0, r_iso, canon_occluders, 0.22) < 1.0:
					is_occ = true
					occ_keys.append(k)
			b["_occ"] = is_occ
			buildings.append(b)

	if map.room_detector != null and not map.room_detector.rooms.is_empty():
		for room_var: Variant in map.room_detector.rooms.values():
			var room: Dictionary = room_var as Dictionary
			var bounds_r: Rect2i = room.get("bounds", Rect2i()) as Rect2i
			if bounds_r.size.x <= 0 or bounds_r.size.y <= 0:
				continue
			var rrect := Rect2(bounds_r).grow(1.0)
			var rkey := "room:%d:%d:%d:%d" % [bounds_r.position.x, bounds_r.position.y, bounds_r.size.x, bounds_r.size.y]
			if seen.has(rkey):
				continue
			seen[rkey] = true
			var cut_here := false
			if need_cutaway_check:
				var grow_r := rrect.grow(0.5)
				for pi in active_pawn_m.size():
					if grow_r.has_point(active_pawn_m[pi]) or map.room_detector.has_roof_at(active_pawn_tiles[pi]):
						cut_here = true
						break
			if cut_here:
				cutaway_keys.append(rkey)
				continue
			var is_occ := false
			if has_canon_occ:
				var p0 := BuildingRenderer.proj_canon(rrect.position.x - origin_e_m, rrect.position.y - origin_n_m, rot)
				var p2 := BuildingRenderer.proj_canon(rrect.end.x - origin_e_m, rrect.end.y - origin_n_m, rot)
				var r_iso := Rect2(p0, Vector2.ZERO).expand(p2).grow(18.0)
				var r_mid: Vector2 = map._rotate_local(Vector2((rrect.position.x + rrect.end.x) * 0.5 - origin_e_m, (rrect.position.y + rrect.end.y) * 0.5 - origin_n_m))
				if occluding_alpha(r_mid.x - r_mid.y + 2.0, r_iso, canon_occluders, 0.22) < 1.0:
					is_occ = true
					occ_keys.append(rkey)
			buildings.append({
				"key": rkey,
				"bounds": rrect,
				"levels": 1,
				"style_seed": absi(bounds_r.position.x * 31 + bounds_r.position.y * 17),
				"is_player": true,
				"forced_style": "",
				"_occ": is_occ,
			})

	var occluded_pawns: Array[ColonistPawn] = []
	var occ_pawn_seen: Dictionary = {}
	if not pawn_occ_checks.is_empty():
		for b: Dictionary in buildings:
			var rect: Rect2 = b["bounds"] as Rect2
			var lx0 := rect.position.x - origin_e_m
			var ly0 := rect.position.y - origin_n_m
			var lx1 := rect.end.x - origin_e_m
			var ly1 := rect.end.y - origin_n_m
			var c00: Vector2 = map._rotate_local(Vector2(lx0, ly0))
			var c10: Vector2 = map._rotate_local(Vector2(lx1, ly0))
			var c01: Vector2 = map._rotate_local(Vector2(lx0, ly1))
			var c11: Vector2 = map._rotate_local(Vector2(lx1, ly1))
			var max_rx := maxf(maxf(c00.x, c10.x), maxf(c01.x, c11.x))
			var max_ry := maxf(maxf(c00.y, c10.y), maxf(c01.y, c11.y))
			var i00 := FloatingOrigin.meters_to_iso(c00)
			var i10 := FloatingOrigin.meters_to_iso(c10)
			var i01 := FloatingOrigin.meters_to_iso(c01)
			var i11 := FloatingOrigin.meters_to_iso(c11)
			var b_iso := Rect2(i00, Vector2.ZERO).expand(i10).expand(i01).expand(i11)
			b_iso.position.y -= 56.0
			b_iso.size.y += 64.0
			for pc: Dictionary in pawn_occ_checks:
				var cp := pc["pawn"] as ColonistPawn
				if occ_pawn_seen.has(cp):
					continue
				var c_rot := pc["rot"] as Vector2
				if c_rot.x < max_rx - 0.15 and c_rot.y < max_ry - 0.15 and b_iso.intersects(pc["rect"] as Rect2):
					occ_pawn_seen[cp] = true
					occluded_pawns.append(cp)
	map.set_meta("_occluded_pawns", occluded_pawns)

	var sig: Array = [rot, map.chunk_cache_rev, origin_e_m, origin_n_m, fog_rev, room_rev, vis_cids, cutaway_keys, occ_keys]
	if sig != map._roof_cache_sig:
		var vis_verts := PackedVector2Array()
		var vis_cols := PackedColorArray()
		var vis_uvs := PackedVector2Array()
		var exp_verts := PackedVector2Array()
		var exp_cols := PackedColorArray()
		var exp_uvs := PackedVector2Array()
		var unexp_verts := PackedVector2Array()
		var unexp_cols := PackedColorArray()
		var unexp_uvs := PackedVector2Array()
		var occ_verts := PackedVector2Array()
		var occ_cols := PackedColorArray()
		var occ_uvs := PackedVector2Array()
		var player_vis_batch := BuildingRenderer.new_batch()
		var player_exp_batch := BuildingRenderer.new_batch()
		var player_unexp_batch := BuildingRenderer.new_batch()
		var player_occ_batch := BuildingRenderer.new_batch()
		var occ_count := 0
		var sm_sprites: Array[Dictionary] = []
		var sm_tex := IsoConst.get_supermarket_landmark_tex()

		for b: Dictionary in buildings:
			var rect: Rect2 = b["bounds"]
			var is_vis := true
			var is_unexp := false
			if has_fog:
				var any_vis := false
				var any_exp := false
				var step_x := maxi(2, int(rect.size.x) / 3)
				var step_y := maxi(2, int(rect.size.y) / 3)
				var sx0 := floori(rect.position.x)
				var sy0 := floori(rect.position.y)
				var sx1 := ceili(rect.end.x) - 1
				var sy1 := ceili(rect.end.y) - 1
				var sample_xs: Array[int] = [sx0, sx1, (sx0 + sx1) / 2]
				var sample_ys: Array[int] = [sy0, sy1, (sy0 + sy1) / 2]
				for gx in range(sx0, sx1 + 1, step_x):
					sample_xs.append(gx)
				for gy in range(sy0, sy1 + 1, step_y):
					sample_ys.append(gy)
				for sy in sample_ys:
					for sx in sample_xs:
						var st := expl.get_tile_fog_state(Vector2i(sx, sy))
						if st == Exploration.FogState.VISIBLE:
							any_vis = true
							break
						elif st == Exploration.FogState.EXPLORED:
							any_exp = true
					if any_vis:
						break
				if not any_vis and not any_exp:
					is_unexp = true
					is_vis = false
				else:
					is_vis = any_vis

			var is_occ := bool(b.get("_occ", false))
			if is_occ:
				occ_count += 1

			if not bool(b.get("is_player", false)) and String(b.get("archetype", "")) == "supermarket_vn":
				continue

			if bool(b.get("is_player", false)):
				var p_batch := player_occ_batch if is_occ else (player_vis_batch if is_vis else (player_unexp_batch if is_unexp else player_exp_batch))
				var local_b := Rect2i(roundi(rect.position.x - origin_e_m), roundi(rect.position.y - origin_n_m), roundi(rect.size.x), roundi(rect.size.y))
				BuildingRenderer.append_vietnamese_house_roof(p_batch, null, local_b, 1, int(b.get("style_seed", 0)), true, Vector2.ZERO, Vector2.ZERO, 0.0, 0.0, 1.0, 1.0, "", 1.0, "", rot)
			elif b.has("verts"):
				var b_verts := b["verts"] as PackedVector2Array
				if b_verts.is_empty():
					continue
				var b_cols := b["cols"] as PackedColorArray
				var b_uvs := b.get("uvs", PackedVector2Array()) as PackedVector2Array
				var off_iso := FloatingOrigin.meters_to_iso(map._rotate_local(Vector2(float(int(b["base_tx"])) - origin_e_m, float(int(b["base_ty"])) - origin_n_m)))
				var dst_v := occ_verts if is_occ else (vis_verts if is_vis else (unexp_verts if is_unexp else exp_verts))
				var dst_c := occ_cols if is_occ else (vis_cols if is_vis else (unexp_cols if is_unexp else exp_cols))
				var dst_u := occ_uvs if is_occ else (vis_uvs if is_vis else (unexp_uvs if is_unexp else exp_uvs))
				var start_i := dst_v.size()
				dst_v.resize(start_i + b_verts.size())
				for vi in b_verts.size():
					dst_v[start_i + vi] = b_verts[vi] + off_iso
				dst_c.append_array(b_cols)
				if b_uvs.size() == b_verts.size():
					dst_u.append_array(b_uvs)
				if is_occ:
					occ_verts = dst_v
					occ_cols = dst_c
					occ_uvs = dst_u
				elif is_vis:
					vis_verts = dst_v
					vis_cols = dst_c
					vis_uvs = dst_u
				elif is_unexp:
					unexp_verts = dst_v
					unexp_cols = dst_c
					unexp_uvs = dst_u
				else:
					exp_verts = dst_v
					exp_cols = dst_c
					exp_uvs = dst_u

		if not player_vis_batch.verts.is_empty():
			vis_verts.append_array(player_vis_batch.verts)
			vis_cols.append_array(player_vis_batch.cols)
			vis_uvs.append_array(player_vis_batch.uvs)
		if not player_exp_batch.verts.is_empty():
			exp_verts.append_array(player_exp_batch.verts)
			exp_cols.append_array(player_exp_batch.cols)
			exp_uvs.append_array(player_exp_batch.uvs)
		if not player_unexp_batch.verts.is_empty():
			unexp_verts.append_array(player_unexp_batch.verts)
			unexp_cols.append_array(player_unexp_batch.cols)
			unexp_uvs.append_array(player_unexp_batch.uvs)
		if not player_occ_batch.verts.is_empty():
			occ_verts.append_array(player_occ_batch.verts)
			occ_cols.append_array(player_occ_batch.cols)
			occ_uvs.append_array(player_occ_batch.uvs)

		map._roof_mesh_visible = BuildingRenderer.build_array_mesh(vis_verts, vis_cols, vis_uvs)
		map._roof_mesh_explored = BuildingRenderer.build_array_mesh(exp_verts, exp_cols, exp_uvs)
		map._roof_mesh_unexplored = BuildingRenderer.build_array_mesh(unexp_verts, unexp_cols, unexp_uvs)
		map._roof_mesh_occluded = BuildingRenderer.build_array_mesh(occ_verts, occ_cols, occ_uvs)
		if "_roof_supermarket_sprites" in map:
			map._roof_supermarket_sprites = sm_sprites
		map._roof_cache_sig = sig
		map._roof_cached_occ_count = occ_count

	var canvas_rid := map.get_canvas_item()
	var roof_tex_rid := CountryStyle.get_atlas_rid("vn")
	if map._roof_mesh_visible != null:
		RenderingServer.canvas_item_add_mesh(canvas_rid, map._roof_mesh_visible.get_rid(), xform, Color.WHITE, roof_tex_rid)
	if map._roof_mesh_explored != null:
		RenderingServer.canvas_item_add_mesh(canvas_rid, map._roof_mesh_explored.get_rid(), xform, Color(0.58, 0.58, 0.58, 1.0), roof_tex_rid)
	if map._roof_mesh_unexplored != null:
		RenderingServer.canvas_item_add_mesh(canvas_rid, map._roof_mesh_unexplored.get_rid(), xform, Color(0.14, 0.15, 0.18, 1.0), roof_tex_rid)
	if map._roof_mesh_occluded != null:
		RenderingServer.canvas_item_add_mesh(canvas_rid, map._roof_mesh_occluded.get_rid(), xform, Color(1.0, 1.0, 1.0, 0.22), roof_tex_rid)
	var sm_draw_tex := IsoConst.get_supermarket_landmark_tex()
	if sm_draw_tex != null and ("_roof_supermarket_sprites" in map) and not map._roof_supermarket_sprites.is_empty():
		var sm_rid := sm_draw_tex.get_rid()
		for sm_item: Dictionary in map._roof_supermarket_sprites:
			var c_dst: Rect2 = sm_item["dst"] as Rect2
			RenderingServer.canvas_item_add_texture_rect(canvas_rid, Rect2(xform * c_dst.position, c_dst.size * zoom), sm_rid, false, sm_item["mod"] as Color)
	return map._roof_cached_occ_count

