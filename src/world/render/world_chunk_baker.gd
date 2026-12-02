class_name WorldChunkBaker
extends RefCounted
## Bakes static chunk ground/object RenderingServer caches and wall/road/water edge geometry.

const IsoConst = preload("res://src/world/render/world_iso_constants.gd")
const BuildingRenderer = preload("res://src/world/render/world_building_renderer.gd")
const CountryStyle = preload("res://src/world/render/country_building_style.gd")
const Exploration = preload("res://src/colony/director/colony_exploration.gd")
const TurfRenderer = preload("res://src/world/render/world_turf_renderer.gd")


static func build_chunk_tiles_grid(map: Node2D, min_cx: int, max_cx: int, min_cy: int, max_cy: int) -> Array[PackedByteArray]:
	var grid_w := max_cx - min_cx + 1
	var grid_h := max_cy - min_cy + 1
	var chunk_grid: Array[PackedByteArray] = []
	chunk_grid.resize(grid_w * grid_h)
	var empty_bytes := PackedByteArray()
	var floor_id: int = map.sim.player_pos.floor_id
	var loaded: Dictionary = map.sim.streamer.loaded_chunks
	for gcy in range(min_cy, max_cy + 1):
		var row_off := (gcy - min_cy) * grid_w
		for gcx in range(min_cx, max_cx + 1):
			var cid := "%s:%d:%d:%d" % [map.sim.region_id, gcx, gcy, floor_id]
			var chunk := loaded.get(cid, null) as ChunkData
			chunk_grid[row_off + (gcx - min_cx)] = chunk.tiles if chunk != null else empty_bytes
	return chunk_grid


static func unrotate_local_tile(iu: int, iv: int, rot: int) -> Vector2i:
	match rot & 3:
		1:
			return Vector2i(-iv - 1, iu)
		2:
			return Vector2i(-iu - 1, -iv - 1)
		3:
			return Vector2i(iv, -iu - 1)
		_:
			return Vector2i(iu, iv)


static func _rot_tile_depth(lx: int, ly: int, rot: int) -> int:
	match rot & 3:
		1:
			return lx + ly
		2:
			return ly - lx
		3:
			return -(lx + ly)
		_:
			return lx - ly


static func bake_chunk_gpu_cache(map: Node2D, chunk: ChunkData, rot: int, rev: int) -> Dictionary:
	var cid: String = chunk.key.to_id()
	var entry: Dictionary = map.chunk_render_cache.get(cid, {}) as Dictionary
	var ground_rid: RID = entry.get("ground_rid", RID()) as RID
	var obj_rid: RID = entry.get("obj_rid", RID()) as RID
	if not ground_rid.is_valid():
		ground_rid = RenderingServer.canvas_item_create()
		RenderingServer.canvas_item_set_parent(ground_rid, map.ground_layer.get_canvas_item())
	else:
		RenderingServer.canvas_item_clear(ground_rid)
	if not obj_rid.is_valid():
		obj_rid = RenderingServer.canvas_item_create()
		RenderingServer.canvas_item_set_parent(obj_rid, map.world_obj_layer.get_canvas_item())
	else:
		RenderingServer.canvas_item_clear(obj_rid)

	var base_tx: int = chunk.key.cx * ChunkData.SIZE
	var base_ty: int = chunk.key.cy * ChunkData.SIZE
	var floor_id: int = chunk.key.floor_id
	var cid_k := "%s:%d:%d:%d" % [map.sim.region_id, chunk.key.cx, chunk.key.cy, floor_id]
	var c_structs: Dictionary = map.sim.streamer.chunk_structures.get(cid_k, {}) as Dictionary
	var c_overrides: Dictionary = map.sim.streamer.tile_overrides.get(cid_k, {}) as Dictionary
	var c_cleared: Dictionary = map.sim.streamer.cleared_trees.get(cid_k, {}) as Dictionary
	var bytes: PackedByteArray = chunk.tiles
	var tile_size := Vector2(IsoConst.CELL_W, IsoConst.CELL_H)
	var offset_anchor := Vector2(32.0, IsoConst.DIAMOND_ANCHOR_Y)

	var ground_atlas_rects: Array[Rect2] = []
	var ground_atlas_src: Array[Rect2] = []
	var ground_colony_rects: Array[Rect2] = []
	var turf_batch := TurfRenderer.new_batch()
	var ground_detail_batch := BuildingRenderer.new_batch()
	var wall_batch := BuildingRenderer.new_batch()
	var style_id := CountryStyle.resolve_country_code(chunk.source_id)
	var b_footprints: Array[Dictionary] = []
	for entity: Dictionary in chunk.entities:
		if String(entity.get("kind", entity.get("role", ""))) == "building" and entity.has("bounds"):
			var b_rect: Rect2 = entity["bounds"]
			var b_meta: Dictionary = entity.get("meta", {}) as Dictionary
			b_footprints.append({
				"rect": Rect2i(roundi(b_rect.position.x), roundi(b_rect.position.y), roundi(b_rect.size.x), roundi(b_rect.size.y)),
				"seed": absi(roundi(b_rect.position.x) * 73856093 ^ roundi(b_rect.position.y) * 19349663),
				"arch": String(b_meta.get("archetype", "")),
			})
	var obj_colony_draws: Array[Dictionary] = []
	var obj_extra_draws: Array[Dictionary] = []
	var obj_atlas_draws: Array[Dictionary] = []
	var obj_scenery_draws: Array[Dictionary] = []
	var obj_evergreen_draws: Array[Dictionary] = []
	var obj_berry_draws: Array[Dictionary] = []
	var obj_boulder_draws: Array[Dictionary] = []
	var evergreen_tex: Texture2D = IsoConst.get_evergreen_tree_tex()
	var berry_tex: Texture2D = IsoConst.get_berry_bush_tex()
	var boulder_tex: Texture2D = IsoConst.get_boulder_tex()
	var occluders: Dictionary = {}
	var has_water := false

	# Neighbor chunks for fast chunk-boundary wall connection
	var grid_chunks: Array[PackedByteArray] = []
	grid_chunks.resize(9)
	for dy_c in range(-1, 2):
		for dx_c in range(-1, 2):
			var nc: ChunkData = chunk if (dx_c == 0 and dy_c == 0) else map.sim.streamer.get_chunk(map.sim.region_id, chunk.key.cx + dx_c, chunk.key.cy + dy_c, floor_id)
			grid_chunks[(dy_c + 1) * 3 + (dx_c + 1)] = nc.tiles if nc != null else PackedByteArray()

	var rd_min := 0 if rot == 1 else (-126 if rot == 3 else -63)
	var rd_max := 126 if rot == 1 else (0 if rot == 3 else 63)
	for rd in range(rd_min, rd_max + 1):
		var i_min := maxi(0, rd - 63) if rot == 1 else (maxi(0, -rd - 63) if rot == 3 else maxi(0, rd))
		var i_max := mini(63, rd) if rot == 1 else (mini(63, -rd) if rot == 3 else mini(63, 63 + rd))
		for idx_a in range(i_min, i_max + 1):
			var lx: int
			var ly: int
			match rot & 3:
				1:
					lx = idx_a
					ly = rd - idx_a
				2:
					ly = idx_a
					lx = idx_a - rd
				3:
					lx = idx_a
					ly = -rd - idx_a
				_:
					lx = idx_a
					ly = idx_a - rd

			var local_idx := (ly << 6) | lx
			var t: int = bytes[local_idx]
			var tx := base_tx + lx
			var ty := base_ty + ly
			var dst_pos := BuildingRenderer.proj_canon(float(lx) + 0.5, float(ly) + 0.5, rot) - offset_anchor
			var dst := Rect2(dst_pos, tile_size)
			var st: Dictionary = c_structs.get(local_idx, {}) as Dictionary
			var sid := String(st.get("id", ""))

			var g_idx := 8
			if sid != "":
				g_idx = 0
				if sid == "wood_floor":
					if not TurfRenderer.append_tile(turf_batch, TurfRenderer.ZONE_WOOD_FLOOR, lx, ly, tx, ty, rot):
						if map.colony_atlas_tex != null:
							ground_colony_rects.append(dst)
						else:
							ground_atlas_rects.append(dst)
							ground_atlas_src.append(IsoConst.GROUND_RECTS[g_idx])
				else:
					ground_atlas_rects.append(dst)
					ground_atlas_src.append(IsoConst.GROUND_RECTS[g_idx])
				if sid == "wood_door" or sid == "gate" or BuildingRenderer.is_wall_like(t, sid):
					var wmask := wall_mask_from_grid(grid_chunks, chunk.key.cx - 1, chunk.key.cx + 1, chunk.key.cy - 1, chunk.key.cy + 1, 3, tx, ty)
					var is_door := (sid == "wood_door" or sid == "gate")
					if is_door:
						BuildingRenderer.append_connected_door_tile(wall_batch, float(lx), float(ly), t == ChunkData.TileType.DOOR_OPEN, sid, wmask, rot, 1.0, style_id)
					else:
						BuildingRenderer.append_connected_wall_tile(wall_batch, float(lx), float(ly), tx, ty, sid, wmask, rot, 1.0, style_id)
					occluders[Vector2i(tx, ty)] = {
						"tx": tx, "ty": ty, "lx": lx, "ly": ly,
						"kind": "door" if is_door else "wall",
						"sid": sid, "open": t == ChunkData.TileType.DOOR_OPEN, "mask": wmask,
					}
				elif sid != "wood_floor" and IsoConst.EXTRA_COLONY_RECTS.has(sid):
					obj_extra_draws.append({"dst": dst, "src": IsoConst.EXTRA_COLONY_RECTS[sid]})
				elif sid != "wood_floor" and IsoConst.COLONY_RECTS.has(sid) and map.colony_atlas_tex != null:
					obj_colony_draws.append({"dst": dst, "src": IsoConst.COLONY_RECTS[sid]})
				continue

			var tree_here := false
			var stump_here := false
			var tile_h := (tx * 374761393 + ty * 668265263) & 0x7FFFFFFF
			tile_h = ((tile_h ^ (tile_h >> 13)) * 1274126177) & 0x7FFFFFFF
			tile_h = tile_h ^ (tile_h >> 16)
			match t:
				ChunkData.TileType.GRASS:
					g_idx = tile_h % 4
					if (tile_h % 97) == 0 or (tile_h % 31) == 0:
						if c_cleared.has(local_idx):
							stump_here = true
						else:
							tree_here = true
				ChunkData.TileType.ROAD:
					g_idx = 5 if (tile_h % 7 == 0) else 4
				ChunkData.TileType.WATER:
					g_idx = 6
					has_water = true
				ChunkData.TileType.BRIDGE:
					g_idx = 7

			if t == ChunkData.TileType.FLOOR:
				if not TurfRenderer.append_tile(turf_batch, TurfRenderer.ZONE_WOOD_FLOOR, lx, ly, tx, ty, rot):
					if map.colony_atlas_tex != null and c_overrides.has(local_idx):
						ground_colony_rects.append(dst)
					else:
						ground_atlas_rects.append(dst)
						ground_atlas_src.append(IsoConst.GROUND_RECTS[g_idx])
			elif t == ChunkData.TileType.GRASS:
				var t_zone := TurfRenderer.classify_zone(grid_chunks, chunk.key.cx - 1, chunk.key.cx + 1, chunk.key.cy - 1, chunk.key.cy + 1, 3, tx, ty)
				if t_zone == TurfRenderer.ZONE_CONCRETE:
					tree_here = false
				if TurfRenderer.append_tile(turf_batch, t_zone, lx, ly, tx, ty, rot):
					if not tree_here and not stump_here and t_zone != TurfRenderer.ZONE_CONCRETE:
						if (tile_h % 19) == 0:
							if berry_tex != null:
								var bw := 56.0
								var bh := 47.0
								var bdst := Rect2(dst_pos + Vector2((IsoConst.CELL_W - bw) * 0.5, IsoConst.DIAMOND_ANCHOR_Y + 8.0 - bh), Vector2(bw, bh))
								obj_berry_draws.append({"dst": bdst})
							else:
								ground_atlas_rects.append(dst)
								ground_atlas_src.append(IsoConst.OBJ_RECTS[7])
						elif (tile_h % 43) == 0 and boulder_tex != null:
							var rw := 66.0
							var rh := 53.0
							var rdst := Rect2(dst_pos + Vector2((IsoConst.CELL_W - rw) * 0.5, IsoConst.DIAMOND_ANCHOR_Y + 8.0 - rh), Vector2(rw, rh))
							obj_boulder_draws.append({"dst": rdst})
			elif t == ChunkData.TileType.ROAD and TurfRenderer.append_road_tile(turf_batch, grid_chunks, chunk.key.cx - 1, chunk.key.cx + 1, chunk.key.cy - 1, chunk.key.cy + 1, 3, lx, ly, tx, ty, rot):
				_append_road_curbs_batched(ground_detail_batch, grid_chunks, chunk.key.cx - 1, chunk.key.cx + 1, chunk.key.cy - 1, chunk.key.cy + 1, 3, float(lx), float(ly), tx, ty, rot)
			else:
				ground_atlas_rects.append(dst)
				ground_atlas_src.append(IsoConst.GROUND_RECTS[g_idx])
				if t == ChunkData.TileType.GRASS and not tree_here and not stump_here and (tile_h % 13) == 0:
					ground_atlas_rects.append(dst)
					ground_atlas_src.append(IsoConst.OBJ_RECTS[7])
				elif t == ChunkData.TileType.ROAD:
					_append_road_curbs_batched(ground_detail_batch, grid_chunks, chunk.key.cx - 1, chunk.key.cx + 1, chunk.key.cy - 1, chunk.key.cy + 1, 3, float(lx), float(ly), tx, ty, rot)
				elif t == ChunkData.TileType.WATER:
					_append_water_shore_batched(ground_detail_batch, grid_chunks, chunk.key.cx - 1, chunk.key.cx + 1, chunk.key.cy - 1, chunk.key.cy + 1, 3, float(lx), float(ly), tx, ty, rot)

			if tree_here:
				if evergreen_tex != null:
					var scale_var := 0.88 + float((tile_h >> 4) % 25) * 0.01
					var tw := 96.0 * scale_var
					var th := 169.0 * scale_var
					var tdst_e := Rect2(dst_pos + Vector2((IsoConst.CELL_W - tw) * 0.5, IsoConst.DIAMOND_ANCHOR_Y + 6.0 - th), Vector2(tw, th))
					obj_evergreen_draws.append({"dst": tdst_e})
					occluders[Vector2i(tx, ty)] = {"tx": tx, "ty": ty, "lx": lx, "ly": ly, "kind": "tree_evergreen", "scale": scale_var}
				else:
					var species: int = (tile_h >> 8) % 3
					if species > 0:
						var tw := IsoConst.CELL_W * IsoConst.TREE_SCENERY_SCALE
						var th := IsoConst.SCENERY_HEIGHT * IsoConst.TREE_SCENERY_SCALE
						var tdst_s := Rect2(dst_pos + Vector2((IsoConst.CELL_W - tw) * 0.5, IsoConst.CELL_H - th), Vector2(tw, th))
						obj_scenery_draws.append({"dst": tdst_s, "src": Rect2((3 + species) * IsoConst.CELL_W, 0, IsoConst.CELL_W, IsoConst.SCENERY_HEIGHT)})
						occluders[Vector2i(tx, ty)] = {"tx": tx, "ty": ty, "lx": lx, "ly": ly, "kind": "tree_scenery", "species": 3 + species}
					else:
						var tsize := tile_size * IsoConst.TREE_ATLAS_SCALE
						var tdst := Rect2(dst_pos + Vector2((IsoConst.CELL_W - tsize.x) * 0.5, IsoConst.CELL_H - tsize.y), tsize)
						obj_atlas_draws.append({"dst": tdst, "src": IsoConst.OBJ_RECTS[5]})
						occluders[Vector2i(tx, ty)] = {"tx": tx, "ty": ty, "lx": lx, "ly": ly, "kind": "tree_atlas"}
			elif stump_here:
				obj_atlas_draws.append({"dst": dst, "src": IsoConst.OBJ_RECTS[6]})
			elif t == ChunkData.TileType.WALL or t == ChunkData.TileType.DOOR_CLOSED or t == ChunkData.TileType.DOOR_OPEN:
				var wmask := wall_mask_from_grid(grid_chunks, chunk.key.cx - 1, chunk.key.cx + 1, chunk.key.cy - 1, chunk.key.cy + 1, 3, tx, ty)
				if t == ChunkData.TileType.WALL:
					var b_seed := -1
					var b_arch := ""
					var tp := Vector2i(tx, ty)
					for fp: Dictionary in b_footprints:
						if (fp["rect"] as Rect2i).has_point(tp):
							b_seed = int(fp["seed"])
							b_arch = String(fp["arch"])
							break
					if b_arch != "supermarket_vn":
						BuildingRenderer.append_connected_wall_tile(wall_batch, float(lx), float(ly), tx, ty, "", wmask, rot, 1.0, style_id, b_seed, b_arch)
						occluders[Vector2i(tx, ty)] = {"tx": tx, "ty": ty, "lx": lx, "ly": ly, "kind": "wall", "sid": "", "open": false, "mask": wmask}
				else:
					BuildingRenderer.append_connected_door_tile(wall_batch, float(lx), float(ly), t == ChunkData.TileType.DOOR_OPEN, "", wmask, rot, 1.0, style_id)
					occluders[Vector2i(tx, ty)] = {"tx": tx, "ty": ty, "lx": lx, "ly": ly, "kind": "door", "sid": "", "open": t == ChunkData.TileType.DOOR_OPEN, "mask": wmask}
			elif t == ChunkData.TileType.CRATE:
				obj_atlas_draws.append({"dst": dst, "src": IsoConst.OBJ_RECTS[3]})

	TurfRenderer.flush_batch(ground_rid, turf_batch)
	var atlas_rid: RID = map.atlas_tex.get_rid()
	for gi in ground_atlas_rects.size():
		RenderingServer.canvas_item_add_texture_rect_region(ground_rid, ground_atlas_rects[gi], atlas_rid, ground_atlas_src[gi])
	if map.colony_atlas_tex != null and not ground_colony_rects.is_empty():
		var col_rid: RID = map.colony_atlas_tex.get_rid()
		var wf_src: Rect2 = IsoConst.COLONY_RECTS["wood_floor"]
		for gcr: Rect2 in ground_colony_rects:
			RenderingServer.canvas_item_add_texture_rect_region(ground_rid, gcr, col_rid, wf_src)
	BuildingRenderer.flush_batch(ground_rid, true, ground_detail_batch)

	BuildingRenderer.flush_batch(obj_rid, true, wall_batch, CountryStyle.get_atlas_rid(style_id))
	if not obj_extra_draws.is_empty():
		var ext_rid: RID = IsoConst.EXTRA_COLONY_ATLAS.get_rid()
		for od_e: Dictionary in obj_extra_draws:
			RenderingServer.canvas_item_add_texture_rect_region(obj_rid, od_e["dst"], ext_rid, od_e["src"])
	if map.colony_atlas_tex != null and not obj_colony_draws.is_empty():
		var col_rid2: RID = map.colony_atlas_tex.get_rid()
		for od_c: Dictionary in obj_colony_draws:
			RenderingServer.canvas_item_add_texture_rect_region(obj_rid, od_c["dst"], col_rid2, od_c["src"])
	for od_a: Dictionary in obj_atlas_draws:
		RenderingServer.canvas_item_add_texture_rect_region(obj_rid, od_a["dst"], atlas_rid, od_a["src"])
	if not obj_scenery_draws.is_empty():
		var scen_rid: RID = IsoConst.SCENERY.get_rid()
		for od_s: Dictionary in obj_scenery_draws:
			RenderingServer.canvas_item_add_texture_rect_region(obj_rid, od_s["dst"], scen_rid, od_s["src"])
	if evergreen_tex != null and not obj_evergreen_draws.is_empty():
		var eg_rid: RID = evergreen_tex.get_rid()
		for od_eg: Dictionary in obj_evergreen_draws:
			RenderingServer.canvas_item_add_texture_rect(obj_rid, od_eg["dst"], eg_rid)
	if berry_tex != null and not obj_berry_draws.is_empty():
		var br_rid: RID = berry_tex.get_rid()
		for od_br: Dictionary in obj_berry_draws:
			RenderingServer.canvas_item_add_texture_rect(obj_rid, od_br["dst"], br_rid)
	if boulder_tex != null and not obj_boulder_draws.is_empty():
		var bd_rid: RID = boulder_tex.get_rid()
		for od_bd: Dictionary in obj_boulder_draws:
			RenderingServer.canvas_item_add_texture_rect(obj_rid, od_bd["dst"], bd_rid)

	var furn_prop_draws: Array[Dictionary] = []
	var furn_extra_draws: Array[Dictionary] = []
	var furn_colony_draws: Array[Dictionary] = []
	var roofs: Array[Dictionary] = []
	for entity: Dictionary in chunk.entities:
		if String(entity.get("kind", "")) == "furniture":
			var f_tx := int(entity.get("tile_x", 0)) - base_tx
			var f_ty := int(entity.get("tile_y", 0)) - base_ty
			if f_tx >= 0 and f_tx < ChunkData.SIZE and f_ty >= 0 and f_ty < ChunkData.SIZE:
				var f_idx := (f_ty << 6) | f_tx
				if bytes[f_idx] == ChunkData.TileType.FLOOR and not c_structs.has(f_idx):
					var f_pos := BuildingRenderer.proj_canon(float(f_tx) + 0.5, float(f_ty) + 0.5, rot) - offset_anchor
					var f_dst := Rect2(f_pos, tile_size)
					var pid := String(entity.get("prop_id", "table"))
					if IsoConst.INTERIOR_PROP_RECTS.has(pid):
						furn_prop_draws.append({"dst": f_dst, "src": IsoConst.INTERIOR_PROP_RECTS[pid]})
					elif IsoConst.EXTRA_COLONY_RECTS.has(pid):
						furn_extra_draws.append({"dst": f_dst, "src": IsoConst.EXTRA_COLONY_RECTS[pid]})
					elif IsoConst.COLONY_RECTS.has(pid) and map.colony_atlas_tex != null:
						furn_colony_draws.append({"dst": f_dst, "src": IsoConst.COLONY_RECTS[pid]})
			continue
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
		if rect.size.x < 2.0 or rect.size.y < 2.0:
			continue
		var meta: Dictionary = entity.get("meta", {})
		var levels := int(meta.get("levels", 1))
		var min_dim := minf(rect.size.x, rect.size.y)
		var max_dim := maxf(rect.size.x, rect.size.y)
		var poi_role := String(meta.get("poi_role", entity.get("poi_role", "residential")))
		if bool(meta.get("inferred_levels", true)) and min_dim >= 5.0 and max_dim >= 6.0:
			var h_b := absi(roundi(rect.position.x) * 31 + roundi(rect.position.y) * 17)
			var max_lv := 2 if poi_role == "residential" else 3
			levels = clampi(floori(min_dim / 7.0) + 1 + (h_b % 2), 1, max_lv)
		var style_seed := absi(roundi(rect.position.x) * 73856093 ^ roundi(rect.position.y) * 19349663)
		var key: String = String(entity.get("id", "%d:%d:%d:%d" % [roundi(rect.position.x), roundi(rect.position.y), roundi(rect.size.x), roundi(rect.size.y)]))
		var clamped_lv := clampi(levels, 1, 3)
		var arch := String(meta.get("archetype", ""))
		var f_style := String(meta.get("roof_style", ""))
		var sub_rects: Array = meta.get("roof_rects", []) as Array
		var rb := BuildingRenderer.new_batch()
		if sub_rects.is_empty():
			var local_r := Rect2i(roundi(rect.position.x) - base_tx, roundi(rect.position.y) - base_ty, roundi(rect.size.x), roundi(rect.size.y))
			BuildingRenderer.append_vietnamese_house_roof(rb, null, local_r, clamped_lv, style_seed, false, Vector2.ZERO, Vector2.ZERO, 0.0, 0.0, 1.0, 1.0, f_style, 1.0, arch, rot, style_id)
		else:
			for sr_raw: Variant in sub_rects:
				if sr_raw is Rect2i:
					var sr := sr_raw as Rect2i
					var local_sr := Rect2i(sr.position.x - base_tx, sr.position.y - base_ty, sr.size.x, sr.size.y)
					BuildingRenderer.append_vietnamese_house_roof(rb, null, local_sr, clamped_lv, style_seed, false, Vector2.ZERO, Vector2.ZERO, 0.0, 0.0, 1.0, 1.0, f_style, 1.0, arch, rot, style_id)
		var campus_v: Variant = meta.get("campus_bounds")
		var campus_r := rect
		if campus_v is Rect2i:
			campus_r = Rect2(campus_v as Rect2i)
		elif campus_v is Rect2:
			campus_r = campus_v as Rect2
		roofs.append({
			"key": key,
			"bounds": rect,
			"campus_bounds": campus_r,
			"entrance_tile": meta.get("entrance_tile", Vector2i(-999999, -999999)),
			"portal_building": bool(meta.get("portal_building", false)) or meta.has("entrance_tile"),
			"roof_rects": sub_rects,
			"archetype": arch,
			"levels": clamped_lv,
			"style_seed": style_seed,
			"is_player": false,
			"forced_style": f_style,
			"base_tx": base_tx,
			"base_ty": base_ty,
			"verts": rb.verts,
			"cols": rb.cols,
			"uvs": rb.uvs,
		})

	if not furn_prop_draws.is_empty():
		var prop_rid: RID = IsoConst.INTERIOR_PROPS_ATLAS.get_rid()
		for fd_p: Dictionary in furn_prop_draws:
			RenderingServer.canvas_item_add_texture_rect_region(obj_rid, fd_p["dst"], prop_rid, fd_p["src"])
	if not furn_extra_draws.is_empty():
		var ext_rid2: RID = IsoConst.EXTRA_COLONY_ATLAS.get_rid()
		for fd_e: Dictionary in furn_extra_draws:
			RenderingServer.canvas_item_add_texture_rect_region(obj_rid, fd_e["dst"], ext_rid2, fd_e["src"])
	if map.colony_atlas_tex != null and not furn_colony_draws.is_empty():
		var col_rid3: RID = map.colony_atlas_tex.get_rid()
		for fd_c: Dictionary in furn_colony_draws:
			RenderingServer.canvas_item_add_texture_rect_region(obj_rid, fd_c["dst"], col_rid3, fd_c["src"])

	var new_entry := {
		"cid": cid,
		"ground_rid": ground_rid,
		"obj_rid": obj_rid,
		"rot": rot,
		"rev": rev,
		"has_water": has_water,
		"occluders": occluders,
		"roofs": roofs,
	}
	map.chunk_render_cache[cid] = new_entry
	return new_entry


static func tall_buildings(chunk: ChunkData) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	if chunk == null:
		return result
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
		var meta: Dictionary = entity.get("meta", {})
		var levels := int(meta.get("levels", 1))
		var min_dim := minf(rect.size.x, rect.size.y)
		var max_dim := maxf(rect.size.x, rect.size.y)
		if bool(meta.get("inferred_levels", true)) and min_dim >= 5.0 and max_dim >= 6.0:
			var h_b := absi(roundi(rect.position.x) * 31 + roundi(rect.position.y) * 17)
			levels = clampi(floori(min_dim / 7.0) + 1 + (h_b % 2), 2, 3)
		if levels >= 2:
			result.append({"bounds": rect, "levels": clampi(levels, 2, 3)})
	return result


static func _tile_from_grid(chunk_grid: Array[PackedByteArray], min_cx: int, max_cx: int, min_cy: int, max_cy: int, grid_w: int, tx: int, ty: int) -> int:
	var cx := tx >> 6
	var cy := ty >> 6
	if cx < min_cx or cx > max_cx or cy < min_cy or cy > max_cy:
		return -1
	var bytes := chunk_grid[(cy - min_cy) * grid_w + (cx - min_cx)]
	if bytes.is_empty():
		return -1
	return bytes[((ty & 63) << 6) | (tx & 63)]


static func _append_edge_band(batch: BuildingRenderer.DrawBatch, lx: float, ly: float, dir_idx: int, rot: int, inset_out: float, inset_in: float, col: Color) -> void:
	var x0 := lx
	var y0 := ly
	var x1 := lx + 1.0
	var y1 := ly + 1.0
	match dir_idx:
		0: # N (ty - 1): y = ly
			y0 = ly + inset_out
			y1 = ly + inset_in
		1: # E (tx + 1): x = lx + 1
			x0 = lx + 1.0 - inset_in
			x1 = lx + 1.0 - inset_out
		2: # S (ty + 1): y = ly + 1
			y0 = ly + 1.0 - inset_in
			y1 = ly + 1.0 - inset_out
		3: # W (tx - 1): x = lx
			x0 = lx + inset_out
			x1 = lx + inset_in
	var p0 := BuildingRenderer.proj_canon(x0, y0, rot)
	var p1 := BuildingRenderer.proj_canon(x1, y0, rot)
	var p2 := BuildingRenderer.proj_canon(x1, y1, rot)
	var p3 := BuildingRenderer.proj_canon(x0, y1, rot)
	BuildingRenderer._push_quad(batch, p0, p1, p2, p3, col)


const CARDINAL_DIRS: Array[Vector2i] = [Vector2i(0, -1), Vector2i(1, 0), Vector2i(0, 1), Vector2i(-1, 0)]


static func _append_road_curbs_batched(batch: BuildingRenderer.DrawBatch, chunk_grid: Array[PackedByteArray], min_cx: int, max_cx: int, min_cy: int, max_cy: int, grid_w: int, lx: float, ly: float, tx: int, ty: int, rot: int) -> void:
	for di in 4:
		var nt := _tile_from_grid(chunk_grid, min_cx, max_cx, min_cy, max_cy, grid_w, tx + CARDINAL_DIRS[di].x, ty + CARDINAL_DIRS[di].y)
		if nt >= 0 and nt != ChunkData.TileType.ROAD and nt != ChunkData.TileType.BRIDGE:
			_append_edge_band(batch, lx, ly, di, rot, 0.0, 0.06, Color("151c20"))
			_append_edge_band(batch, lx, ly, di, rot, 0.06, 0.18, Color("9ea59d"))
			_append_edge_band(batch, lx, ly, di, rot, 0.22, 0.28, Color("d4d0bc"))


static func _append_water_shore_batched(batch: BuildingRenderer.DrawBatch, chunk_grid: Array[PackedByteArray], min_cx: int, max_cx: int, min_cy: int, max_cy: int, grid_w: int, lx: float, ly: float, tx: int, ty: int, rot: int) -> void:
	for di in 4:
		var nt := _tile_from_grid(chunk_grid, min_cx, max_cx, min_cy, max_cy, grid_w, tx + CARDINAL_DIRS[di].x, ty + CARDINAL_DIRS[di].y)
		if nt >= 0 and nt != ChunkData.TileType.WATER:
			_append_edge_band(batch, lx, ly, di, rot, 0.0, 0.09, Color("4c4639"))
			_append_edge_band(batch, lx, ly, di, rot, 0.09, 0.16, Color("6b9699"))
			_append_edge_band(batch, lx, ly, di, rot, 0.16, 0.25, Color("315d6b"))


static func _is_wall_conn_tile(t: int) -> bool:
	return t == ChunkData.TileType.WALL or t == ChunkData.TileType.DOOR_CLOSED or t == ChunkData.TileType.DOOR_OPEN


static func wall_mask_from_grid(chunk_grid: Array[PackedByteArray], min_cx: int, max_cx: int, min_cy: int, max_cy: int, grid_w: int, tx: int, ty: int) -> int:
	var m := 0
	if _is_wall_conn_tile(_tile_from_grid(chunk_grid, min_cx, max_cx, min_cy, max_cy, grid_w, tx, ty - 1)):
		m |= 1
	if _is_wall_conn_tile(_tile_from_grid(chunk_grid, min_cx, max_cx, min_cy, max_cy, grid_w, tx + 1, ty)):
		m |= 2
	if _is_wall_conn_tile(_tile_from_grid(chunk_grid, min_cx, max_cx, min_cy, max_cy, grid_w, tx, ty + 1)):
		m |= 4
	if _is_wall_conn_tile(_tile_from_grid(chunk_grid, min_cx, max_cx, min_cy, max_cy, grid_w, tx - 1, ty)):
		m |= 8
	return m

