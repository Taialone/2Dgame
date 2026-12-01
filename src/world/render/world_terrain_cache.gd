class_name WorldTerrainCache
extends RefCounted
## Legacy software terrain cache helper for isometric fallback/viewport baking.

const IsoConst = preload("res://src/world/render/world_iso_constants.gd")
const BuildingRenderer = preload("res://src/world/render/world_building_renderer.gd")
const RoofRenderer = preload("res://src/world/render/world_roof_renderer.gd")
const ChunkBaker = preload("res://src/world/render/world_chunk_baker.gd")


static func cache_iso_terrain(
	map: Node2D,
	vp: Vector2,
	center_px: Vector2,
	cam_local: Vector2,
	origin_e_m: float,
	origin_n_m: float
) -> void:
	var is_overview: bool = float(map.zoom_level) < 0.65
	var margin_px: float = 110.0 if is_overview else IsoConst.CACHE_MARGIN_PX
	var layer: RID = map.ground_layer.get_canvas_item()
	RenderingServer.canvas_item_clear(layer)
	RenderingServer.canvas_item_add_rect(layer, Rect2(Vector2.ZERO, vp).grow(margin_px), Color("0d1314"))
	var size_w: float = IsoConst.CELL_W * map.zoom_level
	var size_h: float = IsoConst.CELL_H * map.zoom_level
	var size_px := Vector2(size_w, size_h)
	var anchor_y: float = IsoConst.DIAMOND_ANCHOR_Y * map.zoom_level
	var step_x: float = 32.0 * map.zoom_level
	var step_y: float = 16.0 * map.zoom_level

	var cam_rot: Vector2 = map._rotate_local(cam_local)
	var iso_c_x := (cam_rot.x + cam_rot.y) * 32.0
	var iso_c_y := (cam_rot.x - cam_rot.y) * 16.0
	var base_x: float = center_px.x - iso_c_x * map.zoom_level
	var base_y: float = center_px.y - iso_c_y * map.zoom_level

	var min_d := floori((-base_y - step_y - margin_px) / step_y) - 1
	var max_d := ceili((vp.y - base_y + IsoConst.SCENERY_HEIGHT * map.zoom_level + margin_px) / step_y) + 1
	var min_s := floori((-base_x - size_w - margin_px) / step_x) - 1
	var max_s := ceili((vp.x - base_x + margin_px) / step_x) + 1

	var rot: int = int(map.camera_rotation) & 3
	var orig_tx := roundi(origin_e_m)
	var orig_ty := roundi(origin_n_m)
	var orig_vec := Vector2i(orig_tx, orig_ty)
	var iu_a := (min_s + min_d) >> 1
	var iu_b := (max_s + max_d) >> 1
	var iu_c := (min_s + max_d) >> 1
	var iu_d := (max_s + min_d) >> 1
	var iv_a := (min_s - max_d) >> 1
	var iv_b := (max_s - min_d) >> 1
	var iv_c := (min_s - min_d) >> 1
	var iv_d := (max_s - max_d) >> 1
	var w_a := ChunkBaker.unrotate_local_tile(iu_a, iv_a, rot) + orig_vec
	var w_b := ChunkBaker.unrotate_local_tile(iu_b, iv_b, rot) + orig_vec
	var w_c := ChunkBaker.unrotate_local_tile(iu_c, iv_c, rot) + orig_vec
	var w_d := ChunkBaker.unrotate_local_tile(iu_d, iv_d, rot) + orig_vec
	var min_cx := (mini(mini(w_a.x, w_b.x), mini(w_c.x, w_d.x)) >> 6) - 1
	var max_cx := (maxi(maxi(w_a.x, w_b.x), maxi(w_c.x, w_d.x)) >> 6) + 1
	var min_cy := (mini(mini(w_a.y, w_b.y), mini(w_c.y, w_d.y)) >> 6) - 1
	var max_cy := (maxi(maxi(w_a.y, w_b.y), maxi(w_c.y, w_d.y)) >> 6) + 1

	var grid_w := max_cx - min_cx + 1
	var chunk_grid := ChunkBaker.build_chunk_tiles_grid(map, min_cx, max_cx, min_cy, max_cy)
	var floor_id: int = map.sim.player_pos.floor_id
	var chunk_structs: Array[Dictionary] = []
	var chunk_overrides: Array[Dictionary] = []
	chunk_structs.resize(chunk_grid.size())
	chunk_overrides.resize(chunk_grid.size())
	for cy_i in range(min_cy, max_cy + 1):
		for cx_i in range(min_cx, max_cx + 1):
			var c_idx := (cy_i - min_cy) * grid_w + (cx_i - min_cx)
			var cid_k := "%s:%d:%d:%d" % [map.sim.region_id, cx_i, cy_i, floor_id]
			chunk_structs[c_idx] = map.sim.streamer.chunk_structures.get(cid_k, {}) as Dictionary
			chunk_overrides[c_idx] = map.sim.streamer.tile_overrides.get(cid_k, {}) as Dictionary

	map.scenery_cells.clear()
	map.obj_pos.clear()
	map.obj_col_idx.clear()
	map.obj_d.clear()
	map.obj_colony_id.clear()
	map.obj_tx.clear()
	map.obj_ty.clear()
	map.obj_mask.clear()
	map.roof_pos.clear()
	map.roof_tx.clear()
	map.roof_ty.clear()
	map.roof_d.clear()
	map.cached_overview_mode = is_overview
	var draw_roofs: bool = map.roof_mode != map.RoofMode.HIDE_ALL

	for d in range(min_d, max_d + 1):
		var scr_y := base_y + float(d) * step_y - anchor_y
		var s_start := min_s + ((min_s ^ d) & 1)
		for s in range(s_start, max_s + 1, 2):
			var iu := (s + d) >> 1
			var iv := (s - d) >> 1
			var w_tile := ChunkBaker.unrotate_local_tile(iu, iv, rot)
			var tx := w_tile.x + orig_tx
			var ty := w_tile.y + orig_ty
			var cx := tx >> 6
			var cy := ty >> 6
			if cx < min_cx or cx > max_cx or cy < min_cy or cy > max_cy:
				continue
			var c_idx := (cy - min_cy) * grid_w + (cx - min_cx)
			var bytes := chunk_grid[c_idx]
			if bytes.is_empty():
				continue
			var local_idx := ((ty & 63) << 6) | (tx & 63)
			var t: int = bytes[local_idx]
			var scr_x := base_x + float(s) * step_x
			var dst := Rect2(Vector2(scr_x, scr_y), size_px)
			var st: Dictionary = chunk_structs[c_idx].get(local_idx, {}) as Dictionary
			var sid := String(st.get("id", ""))

			var g_idx := 8
			if sid != "":
				g_idx = 0
				if sid == "wood_floor" and map.colony_atlas_tex != null:
					RenderingServer.canvas_item_add_texture_rect_region(layer, dst, map.colony_atlas_tex.get_rid(), IsoConst.COLONY_RECTS["wood_floor"])
				else:
					RenderingServer.canvas_item_add_texture_rect_region(layer, dst, map.atlas_tex.get_rid(), IsoConst.GROUND_RECTS[g_idx])
				if sid == "wood_door" or sid == "gate" or BuildingRenderer.is_wall_like(t, sid):
					var wmask := ChunkBaker.wall_mask_from_grid(chunk_grid, min_cx, max_cx, min_cy, max_cy, grid_w, tx, ty)
					if is_overview:
						if sid == "wood_door" or sid == "gate":
							BuildingRenderer.draw_connected_door_tile(layer, true, map, tx, ty, t == ChunkData.TileType.DOOR_OPEN, sid, wmask, cam_local, center_px, origin_e_m, origin_n_m, float(map.zoom_level), 1.0)
						else:
							BuildingRenderer.draw_connected_wall_tile(layer, true, map, tx, ty, sid, wmask, cam_local, center_px, origin_e_m, origin_n_m, float(map.zoom_level), 1.0)
					else:
						var d_id := ("wood_door_open" if t == ChunkData.TileType.DOOR_OPEN else "wood_door_closed") if sid == "wood_door" else sid
						var col_i_s := 0
						if sid == "wood_door" or sid == "gate":
							col_i_s = 2 if t == ChunkData.TileType.DOOR_OPEN else 1
						map.obj_pos.append(dst.position)
						map.obj_col_idx.append(col_i_s)
						map.obj_d.append(d)
						map.obj_colony_id.append(d_id)
						map.obj_tx.append(tx)
						map.obj_ty.append(ty)
						map.obj_mask.append(wmask)
				elif sid != "wood_floor" and (IsoConst.EXTRA_COLONY_RECTS.has(sid) or (IsoConst.COLONY_RECTS.has(sid) and map.colony_atlas_tex != null)):
					if is_overview:
						if IsoConst.EXTRA_COLONY_RECTS.has(sid):
							RenderingServer.canvas_item_add_texture_rect_region(layer, dst, IsoConst.EXTRA_COLONY_ATLAS.get_rid(), IsoConst.EXTRA_COLONY_RECTS[sid])
						else:
							RenderingServer.canvas_item_add_texture_rect_region(layer, dst, map.colony_atlas_tex.get_rid(), IsoConst.COLONY_RECTS[sid])
					else:
						map.obj_pos.append(dst.position)
						map.obj_col_idx.append(0)
						map.obj_d.append(d)
						map.obj_colony_id.append(sid)
						map.obj_tx.append(tx)
						map.obj_ty.append(ty)
						map.obj_mask.append(0)
				continue

			var tree_here := false
			match t:
				ChunkData.TileType.GRASS:
					g_idx = map._tile_hash(tx, ty) % 4
					tree_here = map._has_tree_prop(tx, ty, t) and not map.sim.streamer.is_tree_cleared(map.sim.region_id, tx, ty, floor_id)
				ChunkData.TileType.ROAD:
					g_idx = 5 if (map._tile_hash(tx, ty) % 7 == 0) else 4
				ChunkData.TileType.WATER:
					g_idx = 6
				ChunkData.TileType.BRIDGE:
					g_idx = 7

			var has_floor_override: bool = chunk_overrides[c_idx].has(local_idx)
			if t == ChunkData.TileType.FLOOR and map.colony_atlas_tex != null and has_floor_override:
				RenderingServer.canvas_item_add_texture_rect_region(layer, dst, map.colony_atlas_tex.get_rid(), IsoConst.COLONY_RECTS["wood_floor"])
			else:
				RenderingServer.canvas_item_add_texture_rect_region(layer, dst, map.atlas_tex.get_rid(), IsoConst.GROUND_RECTS[g_idx])

			if tree_here:
				if is_overview:
					var tsize := size_px * IsoConst.TREE_ATLAS_SCALE
					var tdst := Rect2(dst.position + Vector2((size_px.x - tsize.x) * 0.5, size_px.y - tsize.y + 8.0 * float(map.zoom_level)), tsize)
					RenderingServer.canvas_item_add_texture_rect_region(layer, tdst, map.atlas_tex.get_rid(), IsoConst.OBJ_RECTS[5])
				else:
					map.obj_pos.append(dst.position)
					var species: int = (map._tile_hash(tx, ty) >> 8) % 3
					if species > 0:
						map.scenery_cells[map.obj_pos.size() - 1] = Vector3i(tx, ty, 3 + species)
					map.obj_col_idx.append(5)
					map.obj_d.append(d)
					map.obj_colony_id.append("")
					map.obj_tx.append(tx)
					map.obj_ty.append(ty)
					map.obj_mask.append(0)
			elif t == ChunkData.TileType.WALL or t == ChunkData.TileType.DOOR_CLOSED or t == ChunkData.TileType.DOOR_OPEN:
				var wmask := ChunkBaker.wall_mask_from_grid(chunk_grid, min_cx, max_cx, min_cy, max_cy, grid_w, tx, ty)
				if is_overview:
					if t == ChunkData.TileType.WALL:
						BuildingRenderer.draw_connected_wall_tile(layer, true, map, tx, ty, "", wmask, cam_local, center_px, origin_e_m, origin_n_m, float(map.zoom_level), 1.0)
					else:
						BuildingRenderer.draw_connected_door_tile(layer, true, map, tx, ty, t == ChunkData.TileType.DOOR_OPEN, "", wmask, cam_local, center_px, origin_e_m, origin_n_m, float(map.zoom_level), 1.0)
				else:
					var w_col := 0 if t == ChunkData.TileType.WALL else (1 if t == ChunkData.TileType.DOOR_CLOSED else 2)
					map.obj_pos.append(dst.position)
					map.obj_col_idx.append(w_col)
					map.obj_d.append(d)
					map.obj_colony_id.append("")
					map.obj_tx.append(tx)
					map.obj_ty.append(ty)
					map.obj_mask.append(wmask)
			elif t == ChunkData.TileType.CRATE:
				if is_overview:
					RenderingServer.canvas_item_add_texture_rect_region(layer, dst, map.atlas_tex.get_rid(), IsoConst.OBJ_RECTS[3])
				else:
					map.obj_pos.append(dst.position)
					map.obj_col_idx.append(3)
					map.obj_d.append(d)
					map.obj_colony_id.append("")
					map.obj_tx.append(tx)
					map.obj_ty.append(ty)
					map.obj_mask.append(0)

	if is_overview and draw_roofs:
		var vis_ov := Rect2i(
			mini(mini(w_a.x, w_b.x), mini(w_c.x, w_d.x)),
			mini(mini(w_a.y, w_b.y), mini(w_c.y, w_d.y)),
			maxi(maxi(w_a.x, w_b.x), maxi(w_c.x, w_d.x)) - mini(mini(w_a.x, w_b.x), mini(w_c.x, w_d.x)) + 1,
			maxi(maxi(w_a.y, w_b.y), maxi(w_c.y, w_d.y)) - mini(mini(w_a.y, w_b.y), mini(w_c.y, w_d.y)) + 1
		)
		var ov_buildings := RoofRenderer.collect_visible_roof_buildings(map, min_cx, max_cx, min_cy, max_cy, floor_id, vis_ov)
		for ob: Dictionary in ov_buildings:
			BuildingRenderer.draw_vietnamese_house_roof(
				layer,
				true,
				map,
				ob["bounds"],
				int(ob.get("levels", 1)),
				int(ob.get("style_seed", 0)),
				bool(ob.get("is_player", false)),
				cam_local,
				center_px,
				origin_e_m,
				origin_n_m,
				float(map.zoom_level),
				1.0,
				String(ob.get("forced_style", ""))
			)

