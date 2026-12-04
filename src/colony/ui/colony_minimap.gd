class_name ColonyMinimap
extends RefCounted
## Interactive bottom-right tactical minimap (192m x 192m North-up neighborhood radar).

const Exploration = preload("res://src/colony/director/colony_exploration.gd")
const NeedsPanelRenderer = preload("res://scripts/ui/needs_panel_renderer.gd")

const WIDTH_PX := 236.0
const HEIGHT_PX := 180.0
const HEADER_H := 20.0
const TEX_RES := 96
const METERS_PER_PX := 2.0 # 96 * 2.0 = 192m x 192m coverage

var dragging: bool = false
var _tex: ImageTexture = null
var _img: Image = null
var _cache_key: Array = []
var _dirty: bool = true
var _cached_center_tile: Vector2i = Vector2i.ZERO
var _last_rebuild_msec: int = -1000


func mark_dirty() -> void:
	_dirty = true


func get_rect(vp: Vector2) -> Rect2:
	var bottom_margin := 52.0 if vp.x < 1380.0 else 16.0
	return Rect2(vp.x - WIDTH_PX - 16.0, vp.y - HEIGHT_PX - bottom_margin, WIDTH_PX, HEIGHT_PX)


func get_map_rect(vp: Vector2) -> Rect2:
	var r := get_rect(vp)
	return Rect2(
		r.position.x + r.size.x * 0.074,
		r.position.y + r.size.y * 0.305,
		r.size.x * 0.852,
		r.size.y * 0.625
	)


func screen_to_world_pos(point: Vector2, map: Node2D, vp: Vector2) -> WorldPosition:
	var mr := get_map_rect(vp)
	var u := clampf((point.x - mr.position.x) / maxf(mr.size.x, 1.0), 0.0, 1.0) - 0.5
	var v := clampf((point.y - mr.position.y) / maxf(mr.size.y, 1.0), 0.0, 1.0) - 0.5
	var span_m := float(TEX_RES) * METERS_PER_PX
	var wx_m := float(_cached_center_tile.x) + 0.5 + u * span_m
	var wy_m := float(_cached_center_tile.y) + 0.5 - v * span_m
	var fid: int = map.camera_focus_world_pos.floor_id if map.camera_focus_world_pos != null else 0
	return WorldPosition.from_meters(map.sim.region_id, wx_m, wy_m, fid)


func _world_m_to_minimap(wx_m: float, wy_m: float, mr: Rect2) -> Vector2:
	var span_m := float(TEX_RES) * METERS_PER_PX
	var u := (wx_m - (float(_cached_center_tile.x) + 0.5)) / span_m + 0.5
	var v := 0.5 - (wy_m - (float(_cached_center_tile.y) + 0.5)) / span_m
	return Vector2(mr.position.x + u * mr.size.x, mr.position.y + v * mr.size.y)


func _ensure_texture(map: Node2D) -> void:
	if map == null or map.sim == null or map.sim.streamer == null:
		return
	var cam_t: Vector2i = map.camera_focus_world_pos.to_tile_coords()
	var snap := Vector2i(floori(float(cam_t.x) / 16.0) * 16, floori(float(cam_t.y) / 16.0) * 16)
	var fog_rev: int = map.exploration.fog_revision if map.exploration != null else 0
	var key := [
		snap,
		map.sim.streamer.load_count,
		map.sim.streamer.unload_count,
		map.sim.nav_revision,
		fog_rev,
		map.camera_focus_world_pos.floor_id,
	]
	if not _dirty and _tex != null and _cache_key == key:
		return
	var now_ms := Time.get_ticks_msec()
	if not _dirty and _tex != null and snap == _cached_center_tile and (now_ms - _last_rebuild_msec) < 200:
		return
	_dirty = false
	_last_rebuild_msec = now_ms
	_cache_key = key
	_cached_center_tile = snap
	if _img == null:
		_img = Image.create(TEX_RES, TEX_RES, false, Image.FORMAT_RGBA8)
	var half_span := int(float(TEX_RES) * METERS_PER_PX * 0.5)
	var step_m := int(METERS_PER_PX)
	var fid: int = map.camera_focus_world_pos.floor_id
	var expl: Exploration = map.exploration
	var use_fog: bool = expl != null and expl.enabled
	var min_tx := snap.x - half_span
	var max_tx := snap.x - half_span + (TEX_RES - 1) * step_m
	var min_ty := snap.y + half_span - (TEX_RES - 1) * step_m
	var max_ty := snap.y + half_span
	var min_cx := min_tx >> 6
	var max_cx := max_tx >> 6
	var min_cy := min_ty >> 6
	var max_cy := max_ty >> 6
	var grid_w := max_cx - min_cx + 1
	var chunk_grid: Array[PackedByteArray] = WorldIsoRenderer.build_chunk_tiles_grid(map, min_cx, max_cx, min_cy, max_cy)
	for py in TEX_RES:
		var ty := snap.y + half_span - py * step_m
		var cy_off := ((ty >> 6) - min_cy) * grid_w
		var ly_off := (ty & 63) << 6
		for px in TEX_RES:
			var tx := snap.x - half_span + px * step_m
			var tile := Vector2i(tx, ty)
			var col := Color("0f171a")
			if use_fog and expl.get_tile_fog_state(tile) == Exploration.FogState.UNEXPLORED:
				col = Color("080c0f")
			else:
				var bytes := chunk_grid[cy_off + ((tx >> 6) - min_cx)]
				var tt: int = bytes[ly_off | (tx & 63)] if not bytes.is_empty() else -1
				match tt:
					ChunkData.TileType.GRASS:
						col = Color("26422b")
					ChunkData.TileType.ROAD:
						col = Color("464e54")
					ChunkData.TileType.WATER:
						col = Color("1f4c6e")
					ChunkData.TileType.BRIDGE:
						col = Color("7b5d3f")
					ChunkData.TileType.FLOOR:
						col = Color("6b5944")
					ChunkData.TileType.WALL:
						col = Color("b6aa92")
					ChunkData.TileType.DOOR_CLOSED, ChunkData.TileType.DOOR_OPEN:
						col = Color("d89b52")
					ChunkData.TileType.CRATE:
						col = Color("c28f48")
				if use_fog and not expl.is_tile_visible(tile):
					col = col.darkened(0.35)
			_img.set_pixel(px, py, col)
	if _tex == null:
		_tex = ImageTexture.create_from_image(_img)
	else:
		_tex.update(_img)


func draw(map: Node2D, font: Font, vp: Vector2) -> void:
	if map == null or map.sim == null:
		return
	_ensure_texture(map)
	var r := get_rect(vp)
	var mr := get_map_rect(vp)
	NeedsPanelRenderer.draw_minimap_frame(map, r)
	var zoom_txt := "MINIMAP · %.1fx" % float(map.zoom_level)
	map.draw_string(font, r.position + Vector2(r.size.x * 0.145, r.size.y * 0.258), zoom_txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 9, Color("c7dec5"))
	if _tex != null:
		map.draw_texture_rect(_tex, mr, false)

	# Discovered POIs
	if map.exploration != null:
		for poi_var: Variant in map.exploration.discovered_pois.values():
			var poi := poi_var as Dictionary
			var pt: Vector2i = poi.get("tile", Vector2i.ZERO) as Vector2i
			var mp := _world_m_to_minimap(float(pt.x) + 0.5, float(pt.y) + 0.5, mr)
			if mr.has_point(mp):
				map.draw_rect(Rect2(mp - Vector2(2, 2), Vector2(4, 4)), Color("e6a952"))

	# Physical survivor settlements & raider camps
	if "settlement_mgr" in map and map.settlement_mgr != null:
		for s_var: Variant in map.settlement_mgr.settlements.values():
			var s := s_var as Dictionary
			var ct := s.get("center_tile", Vector2i.ZERO) as Vector2i
			var mp := _world_m_to_minimap(float(ct.x) + 0.5, float(ct.y) + 0.5, mr)
			if mr.has_point(mp):
				var scol := Color(String(s.get("color_hex", "5cd68d")))
				map.draw_rect(Rect2(mp - Vector2(3, 3), Vector2(6, 6)), scol)

	# Unrescued survivors
	var surv_list: Array[Dictionary] = map._frame_unrescued_survivors if map.isometric_mode else map._collect_visible_unrescued_survivors()
	for surv: Dictionary in surv_list:
		var st := Vector2i(int(surv.get("tile_x", 0)), int(surv.get("tile_y", 0)))
		var mp := _world_m_to_minimap(float(st.x) + 0.5, float(st.y) + 0.5, mr)
		if mr.has_point(mp):
			map.draw_circle(mp, 2.5, Color("63e084"))

	# Visible zombies
	for z: Dictionary in map.zombie_mgr.zombies:
		var zp := z.get("pos") as WorldPosition
		if zp == null:
			continue
		if map.exploration != null and map.exploration.enabled and not map.exploration.is_tile_visible(zp.to_tile_coords()):
			continue
		var mp := _world_m_to_minimap(float(zp.east_mm) * 0.001, float(zp.north_mm) * 0.001, mr)
		if mr.has_point(mp):
			map.draw_circle(mp, 2.2, Color("e05a47"))

	# Colonists (Leader gold, followers cyan)
	for cp: ColonistPawn in map.colonists:
		if cp == null or cp.on_expedition:
			continue
		var mp := _world_m_to_minimap(float(cp.pos.east_mm) * 0.001, float(cp.pos.north_mm) * 0.001, mr)
		if mr.has_point(mp):
			map.draw_circle(mp, 3.2 if cp.is_leader else 2.5, Color("ffd34d") if cp.is_leader else Color("63e0e8"))

	# Camera viewport outline
	var corners: Array[Vector2] = [Vector2.ZERO, Vector2(vp.x, 0.0), vp, Vector2(0.0, vp.y)]
	var poly := PackedVector2Array()
	for cpx: Vector2 in corners:
		var wp: WorldPosition = map.screen_to_world_pos(cpx)
		var mp := _world_m_to_minimap(float(wp.east_mm) * 0.001, float(wp.north_mm) * 0.001, mr)
		poly.append(Vector2(clampf(mp.x, mr.position.x, mr.end.x), clampf(mp.y, mr.position.y, mr.end.y)))
	if poly.size() == 4:
		poly.append(poly[0])
		map.draw_polyline(poly, Color("e8f3ef"), 1.2)
