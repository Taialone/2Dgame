class_name WorldStrategicMapRenderer
extends RefCounted
## Renders the Strategic Full-Vietnam National Map (Multi-LOD < 0.35),
## top-down debug fallback, and the core HUD telemetry / inspection overlay.

const Exploration = preload("res://src/colony/director/colony_exploration.gd")

const TOPDOWN_COLORS: Array[Color] = [
	Color("5d6145"), # GRASS (blighted_grass)
	Color("434a4b"), # ROAD
	Color("20475c"), # WATER
	Color("7d6245"), # BRIDGE
	Color("594c3d"), # FLOOR
	Color("25211e"), # WALL
	Color("8c4d2d"), # DOOR_CLOSED
	Color("4a6e4b"), # DOOR_OPEN
	Color("c49743"), # CRATE
]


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


static func draw_topdown_debug(
	map: Node2D,
	vp: Vector2,
	center_px: Vector2,
	cam_local: Vector2,
	origin_e_m: float,
	origin_n_m: float,
	_p_tile: Vector2i
) -> void:
	var tile_px: float = map.px_per_meter_topdown * map.zoom_level
	var origin_screen_x := center_px.x - (origin_e_m + cam_local.x) * tile_px
	var origin_screen_y := center_px.y + (origin_n_m + cam_local.y) * tile_px
	var c0: Vector2i = map._screen_tile(Vector2(-tile_px, -tile_px))
	var c1: Vector2i = map._screen_tile(Vector2(vp.x + tile_px, -tile_px))
	var c2: Vector2i = map._screen_tile(Vector2(vp.x + tile_px, vp.y + tile_px))
	var c3: Vector2i = map._screen_tile(Vector2(-tile_px, vp.y + tile_px))
	var min_tx := mini(mini(c0.x, c1.x), mini(c2.x, c3.x)) - 1
	var max_tx := maxi(maxi(c0.x, c1.x), maxi(c2.x, c3.x)) + 1
	var min_ty := mini(mini(c0.y, c1.y), mini(c2.y, c3.y)) - 1
	var max_ty := maxi(maxi(c0.y, c1.y), maxi(c2.y, c3.y)) + 1

	var min_cx := min_tx >> 6
	var max_cx := max_tx >> 6
	var min_cy := min_ty >> 6
	var max_cy := max_ty >> 6
	var grid_w := max_cx - min_cx + 1
	var chunk_grid := build_chunk_tiles_grid(map, min_cx, max_cx, min_cy, max_cy)
	var tile_sz := Vector2(tile_px + 0.5, tile_px + 0.5)

	for ty in range(max_ty, min_ty - 1, -1):
		var cy_off := ((ty >> 6) - min_cy) * grid_w
		var ly_off := (ty & 63) << 6
		var rect_y := origin_screen_y - float(ty + 1) * tile_px
		for tx in range(min_tx, max_tx + 1):
			var bytes := chunk_grid[cy_off + ((tx >> 6) - min_cx)]
			if bytes.is_empty():
				continue
			var t: int = bytes[ly_off | (tx & 63)]
			var col := TOPDOWN_COLORS[t] if t < TOPDOWN_COLORS.size() else TOPDOWN_COLORS[0]
			if map.camera_rotation == 0:
				map.draw_rect(Rect2(Vector2(origin_screen_x + float(tx) * tile_px, rect_y), tile_sz), col)
			else:
				var tc_scr: Vector2 = map._world_m_to_screen(Vector2(float(tx) + 0.5 - origin_e_m, float(ty) + 0.5 - origin_n_m), cam_local, center_px)
				map.draw_rect(Rect2(tc_scr - tile_sz * 0.5, tile_sz), col)
	for z: Dictionary in map.zombie_mgr.zombies:
		var zpos := z["pos"] as WorldPosition
		if ("exploration" in map) and map.exploration != null and map.exploration.enabled and not map.exploration.is_tile_visible(zpos.to_tile_coords()):
			continue
		var z_local: Vector2 = map.sim.floating_origin.world_to_local_meters(zpos)
		var z_scr: Vector2 = map._world_m_to_screen(z_local, cam_local, center_px)
		map.draw_circle(z_scr, 4.0, Color("d45044") if String(z["state"]) == "chase" else Color("7fb878"))
	for surv: Dictionary in map._collect_visible_unrescued_survivors():
		var spos := WorldPosition.from_meters(map.sim.region_id, float(int(surv["tile_x"])) + 0.5, float(int(surv["tile_y"])) + 0.5, int(surv.get("floor_id", 0)))
		map.draw_circle(map._screen_pos(spos), 4.5, Color("63e0e8"))
	for c_pawn: ColonistPawn in map.colonists:
		map.draw_circle(map._screen_pos(c_pawn.pos), 5.0 if c_pawn.is_selected else 4.2, Color("f5d27a") if c_pawn.is_selected else Color("e8c468"))


static func draw_hud(map: Node2D, vp: Vector2, p_ck: ChunkKey) -> void:
	if map.zombie_mgr.hit_flash_timer > 0.0:
		map.draw_rect(Rect2(Vector2.ZERO, vp), Color(0.75, 0.12, 0.10, map.zombie_mgr.hit_flash_timer * 0.9))
	map.draw_rect(Rect2(16, 54, 610, 148), Color(0.04, 0.06, 0.07, 0.88))
	map.draw_rect(Rect2(16, 54, 610, 148), Color(0.85, 0.68, 0.38, 0.45), false, 1.0)
	var pending := (map.sim.streamer as AsyncChunkStreamer).get_pending_count() if map.sim.streamer is AsyncChunkStreamer else 0
	var commit_us := (map.sim.streamer as AsyncChunkStreamer).last_commit_usec if map.sim.streamer is AsyncChunkStreamer else 0
	var indoor_txt := String(map.active_indoor_building.get("entity_id", "OUTDOOR"))
	var roof_labels := ["AUTO", "HIDDEN", "SHOWN"]
	var vn_loc := ""
	if map.use_national_map and map.sim.streamer.reader != null and "metadata" in map.sim.streamer.reader:
		var meta: Dictionary = map.sim.streamer.reader.get("metadata")
		var p_cid: String = map.sim.player_pos.to_chunk_key().to_id()
		if map._hud_prov_chunk_id != p_cid:
			map._hud_prov_chunk_id = p_cid
			map._hud_prov_name = map.Coordinates.get_province_name(map.sim.player_pos, meta)
		var p_gps: String = map.Coordinates.format_google_maps(map.sim.player_pos, meta)
		var p_loc: String = ("%s (%s)" % [map._hud_prov_name, p_gps]) if (map._hud_prov_name != "" and p_gps != "") else p_gps
		var cam_gps: String = map.Coordinates.format_google_maps(map.camera_focus_world_pos, meta)
		if p_loc != "" or cam_gps != "":
			vn_loc = "GLOBAL: %s | Cam GPS: %s" % [p_loc, cam_gps]
	var mode_label := "STRATEGIC WORLD MAP" if map.is_strategic_zoom() else ("ISOMETRIC PIXEL-ART" if map.isometric_mode else "TOP-DOWN DEBUG")
	var lines: Array[String] = [
		"WORLD: %s | %s | Roof: %s | HP: %d" % [
			"Global · Natural Earth + Live OSM" if map.use_national_map else "FIXTURE 128x128",
			mode_label,
			roof_labels[map.roof_mode],
			map.zombie_mgr.player_hp,
		],
		"Pos: (%.2fm, %.2fm) | Chunk (%d,%d) | Bodies: %d | Zombies: %d | Commit: %.2fms" % [
			float(map.sim.player_pos.east_mm) / 1000.0,
			float(map.sim.player_pos.north_mm) / 1000.0,
			p_ck.cx, p_ck.cy, map.chunk_bodies.size(), map.zombie_mgr.zombies.size(), float(commit_us) / 1000.0
		],
		"FloatingOrigin: (%dmm, %dmm) Shifts=%d | Pending: %d | Building: %s" % [
			map.sim.floating_origin.origin_east_mm,
			map.sim.floating_origin.origin_north_mm,
			map.sim.floating_origin.shift_count,
			pending,
			indoor_txt,
		],
		"Inventory (%d): %s" % [map.sim.player_inventory.size(), ", ".join(PackedStringArray(map.sim.player_inventory))],
	]
	if vn_loc != "":
		lines.append(vn_loc)
	for i in lines.size():
		map.draw_string(map.font, Vector2(28, 75 + i * 23), lines[i], HORIZONTAL_ALIGNMENT_LEFT, -1, 13, Color("8bd48b") if i == 4 else (Color("e0dfca") if i > 0 else Color("d8ae62")))

	map.colony_hud._inspect_panel_rect = Rect2()
	if not map.last_inspection.is_empty():
		var ents: Array = map.last_inspection.get("entities", [])
		var ent_str := "None"
		if not ents.is_empty():
			var first := ents[0] as Dictionary
			ent_str = "%s (%s)" % [String(first.get("entity_id", "")), String(first.get("role", first.get("kind", "")))]
		var itile := Vector2i(int(map.last_inspection["tile_x"]), int(map.last_inspection["tile_y"]))
		var fid: int = int(map.last_inspection.get("floor_id", map.pawn.pos.floor_id if map.pawn != null else 0))
		var is_stock: bool = map.zones != null and map.zones.get_zone_at(itile, fid) == ZoneManager.ZoneType.STOCKPILE
		var st_at: Dictionary = map.sim.streamer.get_placed_structure(map.sim.region_id, itile.x, itile.y, fid) if (map.sim != null and map.sim.streamer != null) else {}
		var is_crate: bool = String(st_at.get("id", "")) == "storage_crate"
		var ilines: Array[String] = [
			"INSPECT CLICK",
			"Tile: (%d, %d) [%s]" % [itile.x, itile.y, String(map.last_inspection["tile_name"])],
			"Chunk: %s" % String(map.last_inspection["chunk_key"]),
			"Source: %s" % String(map.last_inspection.get("source_id", "")),
			"Entity: %s" % ent_str,
		]
		if is_stock or is_crate:
			var info: Dictionary = map.zones.get_tile_capacity_info(itile, map.sim, fid)
			var total_stock: Dictionary = map.zones.get_stockpile_capacity(map.sim, fid)
			var kind_str := "Storage Crate" if is_crate else "Stockpile Tile"
			ilines.append("%s · %d/%d (Free: %d)" % [kind_str, info["used"], info["capacity"], info["free"]])
			var items_dict: Dictionary = info.get("items", {}) as Dictionary
			if not items_dict.is_empty():
				var item_parts: PackedStringArray = []
				for it_name in items_dict.keys():
					item_parts.append("%s: %d" % [String(it_name).capitalize(), int(items_dict[it_name])])
				ilines.append("Items: %s" % ", ".join(item_parts))
			else:
				ilines.append("Items: (Empty)")
			ilines.append("Colony Storage: %d/%d (Free: %d)" % [total_stock["used"], total_stock["capacity"], total_stock["free"]])
		if map.use_national_map and map.sim.streamer.reader != null and "metadata" in map.sim.streamer.reader:
			var tile_pos := WorldPosition.from_meters(map.sim.region_id, float(itile.x) + 0.5, float(itile.y) + 0.5, 0)
			var tile_loc: String = map.Coordinates.format_location(tile_pos, map.sim.streamer.reader.get("metadata"))
			if tile_loc != "":
				ilines.append("GPS: %s" % tile_loc)
		var box_h := 32.0 + float(ilines.size()) * 24.0
		var inspect_rect := Rect2(vp.x - 460, 16, 444, box_h)
		map.colony_hud._inspect_panel_rect = inspect_rect
		map.draw_rect(inspect_rect, Color(0.04, 0.06, 0.07, 0.90))
		map.draw_rect(inspect_rect, Color("63e0e8"), false, 1.0)
		for j in ilines.size():
			var col_line: Color = Color("8bd48b") if (ilines[j].begins_with("Storage") or ilines[j].begins_with("Stockpile") or ilines[j].begins_with("Colony") or ilines[j].begins_with("GPS")) else (Color("63e0e8") if j == 0 else Color("e0dfca"))
			map.draw_string(map.font, Vector2(vp.x - 446, 40 + j * 24), ilines[j], HORIZONTAL_ALIGNMENT_LEFT, -1, 13, col_line)

	map.draw_rect(Rect2(16, vp.y - 48, vp.x - 32, 30), Color(0.04, 0.06, 0.07, 0.88))
	map.draw_string(map.font, Vector2(28, vp.y - 28), map.last_event_msg, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color("97aaa4"))
	map.draw_string(map.font, Vector2(28, vp.y - 54), "Left-click: Select · Right-click: Move/Work/Attack · WASD: Camera · L: Leader/Auto · B: Build · Tab: Work · Space: Pause · Q/F: Rotate · E: Enter", HORIZONTAL_ALIGNMENT_LEFT, -1, 13)


static func ensure_national_map_texture(map: Node2D) -> void:
	if map.national_map_tex != null or map.sim == null or map.sim.streamer == null:
		return
	var reader: Variant = map.sim.streamer.reader
	if reader == null or not ("metadata" in reader):
		return
	var meta: Dictionary = reader.get("metadata")
	var mb_arr: Array = meta.get("map_bounds_m", [])
	if mb_arr.size() < 4:
		return
	var img_path := "res://data/packs/global_map.png" if FileAccess.file_exists("res://data/packs/global_map.png") else "res://data/packs/asia_map.png"
	var img := Image.load_from_file(ProjectSettings.globalize_path(img_path))
	if img != null and not img.is_empty():
		map.national_map_tex = ImageTexture.create_from_image(img)
	elif ResourceLoader.exists(img_path):
		map.national_map_tex = load(img_path) as Texture2D
	if map.national_map_tex != null:
		var x0 := float(mb_arr[0])
		var y0 := float(mb_arr[1])
		var x1 := float(mb_arr[2])
		var y1 := float(mb_arr[3])
		map.national_map_bounds_m = Rect2(x0, y0, x1 - x0, y1 - y0)


static func _draw_city_marker(
	map: Node2D,
	lat: float,
	lon: float,
	label: String,
	is_major: bool,
	meta: Dictionary,
	view_rect: Rect2,
	placed_rects: Array[Rect2],
	drawn_names: Dictionary,
	dot_col: Color,
	txt_col: Color
) -> void:
	if drawn_names.has(label):
		return
	var wpos: WorldPosition = map.Coordinates._project_wgs84_to_world(lat, lon, meta)
	if wpos == null:
		return
	var pscr: Vector2 = map._screen_pos(wpos)
	if not view_rect.has_point(pscr):
		return
	var lbl_rect := Rect2(pscr + Vector2(-8, -14), Vector2(float(label.length()) * 7.2 + 24.0, 20.0))
	for pr: Rect2 in placed_rects:
		if pr.intersects(lbl_rect):
			return
	placed_rects.append(lbl_rect)
	drawn_names[label] = true
	map.draw_circle(pscr, 4.0 if is_major else 2.5, dot_col)
	map.draw_string(map.font, pscr + Vector2(7.0, 4.0), label, HORIZONTAL_ALIGNMENT_LEFT, -1, 12 if is_major else 11, txt_col)


static func draw_strategic_national_map(
	map: Node2D,
	vp: Vector2,
	center_px: Vector2,
	cam_local: Vector2,
	origin_e_m: float,
	origin_n_m: float
) -> void:
	map.draw_rect(Rect2(Vector2.ZERO, vp), Color("0a1e2e"))
	ensure_national_map_texture(map)
	if map.national_map_tex != null:
		var mb: Rect2 = map.national_map_bounds_m
		var tl_local := Vector2(mb.position.x - origin_e_m, mb.end.y - origin_n_m)
		var br_local := Vector2(mb.end.x - origin_e_m, mb.position.y - origin_n_m)
		var tl_scr: Vector2 = map._world_m_to_screen(tl_local, cam_local, center_px)
		var br_scr: Vector2 = map._world_m_to_screen(br_local, cam_local, center_px)
		map.draw_texture_rect(map.national_map_tex, Rect2(tl_scr, br_scr - tl_scr), false)

	var reader: Variant = map.sim.streamer.reader
	if reader == null or not ("metadata" in reader):
		return
	var meta: Dictionary = reader.get("metadata")
	var px_per_m := 32.0 * float(map.zoom_level)

	var border_col := Color(0.55, 0.75, 0.65, 0.34 if px_per_m < 0.0005 else 0.55)
	var vp_pad := Rect2(Vector2(-320, -320), vp + Vector2(640, 640))
	for poly_var: Variant in meta.get("borders", []):
		if not (poly_var is Array):
			continue
		var poly := poly_var as Array
		if poly.size() < 2:
			continue
		var pts := PackedVector2Array()
		var any_in_vp := false
		for pt_var: Variant in poly:
			var pt := pt_var as Array
			var s: Vector2 = map._world_m_to_screen(Vector2(float(pt[0]) - origin_e_m, float(pt[1]) - origin_n_m), cam_local, center_px)
			if not any_in_vp and vp_pad.has_point(s):
				any_in_vp = true
			pts.append(s)
		if any_in_vp and pts.size() >= 2:
			map.draw_polyline(pts, border_col, 1.0, false)

	var step_m := 2000000.0 if px_per_m < 0.0002 else (1000000.0 if px_per_m < 0.0006 else (200000.0 if px_per_m < 0.003 else (50000.0 if px_per_m < 0.015 else 10000.0)))
	var cam_e_m := origin_e_m + cam_local.x
	var cam_n_m := origin_n_m + cam_local.y
	var half_w_m := (vp.x * 0.5) / maxf(px_per_m, 0.0000001)
	var half_h_m := (vp.y * 0.5) / maxf(px_per_m, 0.0000001)
	var gx_start := floori((cam_e_m - half_w_m) / step_m) * step_m
	var gx_end := cam_e_m + half_w_m
	var grid_col := Color(0.25, 0.48, 0.58, 0.20)
	var gx := gx_start
	while gx <= gx_end:
		var sx: float = map._world_m_to_screen(Vector2(gx - origin_e_m, cam_local.y), cam_local, center_px).x
		map.draw_line(Vector2(sx, 0.0), Vector2(sx, vp.y), grid_col, 1.0)
		gx += step_m
	var gy_start := floori((cam_n_m - half_h_m) / step_m) * step_m
	var gy_end := cam_n_m + half_h_m
	var gy := gy_start
	while gy <= gy_end:
		var sy: float = map._world_m_to_screen(Vector2(cam_local.x, gy - origin_n_m), cam_local, center_px).y
		map.draw_line(Vector2(0.0, sy), Vector2(vp.x, sy), grid_col, 1.0)
		gy += step_m

	var placed_rects: Array[Rect2] = []
	var drawn_names: Dictionary = {}
	var view_rect := Rect2(Vector2(60, 120), vp - Vector2(120, 200))

	for c_var: Variant in meta.get("countries", []):
		if not (c_var is Dictionary):
			continue
		var c := c_var as Dictionary
		if float(c.get("area_deg", 0.0)) < 6.0 and px_per_m < 0.0006:
			continue
		var lm: Array = c.get("label_m", [])
		if lm.size() < 2:
			continue
		var cscr: Vector2 = map._world_m_to_screen(Vector2(float(lm[0]) - origin_e_m, float(lm[1]) - origin_n_m), cam_local, center_px)
		if not view_rect.has_point(cscr):
			continue
		var cname := String(c.get("name", ""))
		var crect := Rect2(cscr + Vector2(-float(cname.length()) * 3.8, -10), Vector2(float(cname.length()) * 7.6 + 12.0, 18.0))
		var col_ok := true
		for pr: Rect2 in placed_rects:
			if pr.intersects(crect):
				col_ok = false
				break
		if col_ok and px_per_m < 0.003:
			placed_rects.append(crect)
			map.draw_string(map.font, cscr - Vector2(float(cname.length()) * 3.5, 0), cname.to_upper(), HORIZONTAL_ALIGNMENT_LEFT, -1, 11, Color(0.68, 0.84, 0.74, 0.72))

	var city_list: Array = meta.get("cities", map.Coordinates.ASIA_CITIES)
	for city_var: Variant in city_list:
		if not (city_var is Array):
			continue
		var city_entry := city_var as Array
		var tier := int(city_entry[4])
		if tier > 1 and px_per_m < 0.00035:
			continue
		_draw_city_marker(
			map, float(city_entry[0]), float(city_entry[1]), String(city_entry[2]), tier == 1,
			meta, view_rect, placed_rects, drawn_names,
			Color("f5d27a") if tier == 1 else Color("c7dec5"),
			Color("fff0b8") if tier == 1 else Color("c7dec5")
		)

	if px_per_m >= 0.00035:
		for island_entry: Array in [
			[16.50, 112.00, "Quần đảo Hoàng Sa (Đà Nẵng)"],
			[9.50, 113.50, "Quần đảo Trường Sa (Khánh Hòa)"],
		]:
			var iwpos: WorldPosition = map.Coordinates._project_wgs84_to_world(float(island_entry[0]), float(island_entry[1]), meta)
			if iwpos != null:
				var iscr: Vector2 = map._screen_pos(iwpos)
				if Rect2(Vector2(-120, -40), vp + Vector2(240, 80)).has_point(iscr):
					map.draw_circle(iscr, 3.0, Color("7cc6d8"))
					map.draw_string(map.font, iscr + Vector2(6.0, 4.0), String(island_entry[2]), HORIZONTAL_ALIGNMENT_LEFT, -1, 11, Color("8fd6e8"))

		for entry: Array in map.Coordinates.PROVINCES:
			var pname := String(entry[2])
			var is_major := pname in ["Hà Nội", "TP. Hồ Chí Minh", "Đà Nẵng", "Hải Phòng", "Cần Thơ", "Thừa Thiên Huế"]
			_draw_city_marker(
				map, float(entry[0]), float(entry[1]), pname, is_major,
				meta, view_rect, placed_rects, drawn_names,
				Color("f5d27a") if is_major else Color("c7dec5"),
				Color("fff0b8") if is_major else Color("c7dec5")
			)

	for c_pawn: ColonistPawn in map.colonists:
		var cscr: Vector2 = map._screen_pos(c_pawn.pos)
		map.draw_arc(cscr, 10.0, 0.0, TAU, 24, Color("f5d27a"), 2.0)
		map.draw_circle(cscr, 4.0, Color("f5d27a"))
		if c_pawn == map.pawn:
			map.draw_string(map.font, cscr + Vector2(12.0, -6.0), "CURRENT POS (%s)" % c_pawn.display_name, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color("f5d27a"))

	if ("exploration" in map) and map.exploration != null:
		for poi_var: Variant in (map.exploration as Exploration).discovered_pois.values():
			var poi := poi_var as Dictionary
			var ptile: Vector2i = poi.get("tile", Vector2i.ZERO) as Vector2i
			var ppos := WorldPosition.from_meters(map.sim.region_id, float(ptile.x) + 0.5, float(ptile.y) + 0.5, int(poi.get("floor_id", 0)))
			var pscr: Vector2 = map._screen_pos(ppos)
			if not Rect2(Vector2(-80, -80), vp + Vector2(160, 160)).has_point(pscr):
				continue
			var looted := bool(poi.get("looted", false))
			var role := String(poi.get("poi_role", "residential"))
			var pcol := Color("657472") if looted else Exploration.get_poi_color(role)
			map.draw_circle(pscr, 4.5, pcol)
			map.draw_string(map.font, pscr + Vector2(7.0, 4.0), "[%s]" % Exploration.get_poi_short_tag(role), HORIZONTAL_ALIGNMENT_LEFT, -1, 10, pcol)

	if ("factions_mgr" in map) and map.factions_mgr != null:
		for car: Dictionary in map.factions_mgr.active_caravans:
			var bt: Vector2i = car.get("base_tile", Vector2i.ZERO) as Vector2i
			var tt: Vector2i = car.get("target_tile", Vector2i.ZERO) as Vector2i
			var fl: int = int(car.get("floor_id", 0))
			var bscr: Vector2 = map._screen_pos(WorldPosition.from_meters(map.sim.region_id, float(bt.x) + 0.5, float(bt.y) + 0.5, fl))
			var tscr: Vector2 = map._screen_pos(WorldPosition.from_meters(map.sim.region_id, float(tt.x) + 0.5, float(tt.y) + 0.5, fl))
			map.draw_line(bscr, tscr, Color("63e0e8"), 2.0)

	var bar_target_px := 140.0
	var bar_m := bar_target_px / maxf(px_per_m, 0.0000001)
	var nice_m := 200000.0
	for cand_m: float in [2000000.0, 1000000.0, 500000.0, 200000.0, 100000.0, 50000.0, 20000.0, 10000.0, 5000.0, 2000.0, 1000.0, 500.0, 200.0, 100.0]:
		if cand_m <= bar_m * 1.4:
			nice_m = cand_m
			break
	var bar_w := nice_m * px_per_m
	var bar_pos := Vector2(vp.x - bar_w - 36.0, vp.y - 110.0)
	map.draw_rect(Rect2(bar_pos - Vector2(12, 24), Vector2(bar_w + 24, 36)), Color(0.04, 0.06, 0.07, 0.85))
	map.draw_line(bar_pos, bar_pos + Vector2(bar_w, 0), Color("e0dfca"), 2.5)
	map.draw_line(bar_pos + Vector2(0, -5), bar_pos + Vector2(0, 5), Color("e0dfca"), 2.0)
	map.draw_line(bar_pos + Vector2(bar_w, -5), bar_pos + Vector2(bar_w, 5), Color("e0dfca"), 2.0)
	var bar_label := "%d km" % roundi(nice_m / 1000.0) if nice_m >= 1000.0 else "%d m" % roundi(nice_m)
	map.draw_string(map.font, bar_pos + Vector2(0, -8), bar_label, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color("e0dfca"))
	map.draw_string(map.font, Vector2(vp.x * 0.5 - 235.0, vp.y - 112.0), "Scroll Up: Zoom to Street View · Drag: Pan World Map · [T] GPS", HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color("8fd6e8"))
