class_name WorldIsoRenderer
extends RefCounted
## Renders the isometric 64x80 pixel-art world, Y-sorted actors/structures, auto roof cutaway,
## top-down debug fallback, night lighting/lamps, and viewport-culled colony overlays.

const SCENERY := preload("res://assets/pixel/tiles/world_scenery.png")
const EXTRA_COLONY_ATLAS := preload("res://assets/pixel/tiles/colony_structures_extra.png")
const INTERIOR_PROPS_ATLAS := preload("res://assets/pixel/tiles/interior_props_2x.png")
const VehicleRenderer = preload("res://src/world/render/world_vehicle_renderer.gd")
const StrategicMapRenderer = preload("res://src/world/render/world_strategic_map_renderer.gd")
const Exploration = preload("res://src/colony/director/colony_exploration.gd")
const Templates = preload("res://src/colony/building/building_templates.gd")
const BuildingRenderer = preload("res://src/world/render/world_building_renderer.gd")
const CountryStyle = preload("res://src/world/render/country_building_style.gd")
const OverlayRenderer = preload("res://src/world/render/world_overlay_renderer.gd")
const SCENERY_HEIGHT := 256.0
const CELL_W := 64.0
const CELL_H := 80.0
const DIAMOND_ANCHOR_Y := 64.0
const CACHE_MARGIN_PX := 240.0
const TREE_ATLAS_SCALE := 1.0
const TREE_SCENERY_SCALE := 1.0
const SUPERMARKET_YARD_PATH := "res://assets/pixel/buildings/supermarket_yard.png"
const SUPERMARKET_BUILDING_PATH := "res://assets/pixel/buildings/supermarket_building.png"
static var _sm_yard_tex: Texture2D = null
static var _sm_yard_loaded: bool = false
static var _sm_bld_tex: Texture2D = null
static var _sm_bld_loaded: bool = false


static func _load_tex_with_fallback(res_path: String) -> Texture2D:
	var tex: Texture2D = null
	if ResourceLoader.exists(res_path):
		tex = load(res_path) as Texture2D
	if tex == null:
		var abs_path := ProjectSettings.globalize_path(res_path)
		if FileAccess.file_exists(abs_path):
			var img := Image.load_from_file(abs_path)
			if img != null and not img.is_empty():
				tex = ImageTexture.create_from_image(img)
	return tex


static func get_supermarket_yard_tex() -> Texture2D:
	if not _sm_yard_loaded:
		_sm_yard_loaded = true
		_sm_yard_tex = _load_tex_with_fallback(SUPERMARKET_YARD_PATH)
	return _sm_yard_tex


static func get_supermarket_building_tex() -> Texture2D:
	if not _sm_bld_loaded:
		_sm_bld_loaded = true
		_sm_bld_tex = _load_tex_with_fallback(SUPERMARKET_BUILDING_PATH)
	return _sm_bld_tex


static func get_supermarket_landmark_tex() -> Texture2D:
	return get_supermarket_yard_tex()

const GROUND_RECTS: Array[Rect2] = [
	Rect2(0.0, 0.0, 64.0, 80.0),
	Rect2(64.0, 0.0, 64.0, 80.0),
	Rect2(128.0, 0.0, 64.0, 80.0),
	Rect2(192.0, 0.0, 64.0, 80.0),
	Rect2(256.0, 0.0, 64.0, 80.0),
	Rect2(320.0, 0.0, 64.0, 80.0),
	Rect2(384.0, 0.0, 64.0, 80.0),
	Rect2(448.0, 0.0, 64.0, 80.0),
	Rect2(512.0, 0.0, 64.0, 80.0),
	Rect2(576.0, 0.0, 64.0, 80.0), # 9: WATER frame 1
]

const OBJ_RECTS: Array[Rect2] = [
	Rect2(0.0, 80.0, 64.0, 80.0),   # 0: WALL
	Rect2(64.0, 80.0, 64.0, 80.0),  # 1: DOOR_CLOSED
	Rect2(128.0, 80.0, 64.0, 80.0), # 2: DOOR_OPEN
	Rect2(192.0, 80.0, 64.0, 80.0), # 3: CRATE
	Rect2(256.0, 80.0, 64.0, 80.0), # 4: ROOF
	Rect2(320.0, 80.0, 64.0, 80.0), # 5: TREE
	Rect2(384.0, 80.0, 64.0, 80.0), # 6: STUMP
	Rect2(448.0, 80.0, 64.0, 80.0), # 7: BUSH
]

const EXTRA_COLONY_RECTS: Dictionary = {
	"generator": Rect2(0.0, 0.0, 64.0, 80.0),
	"fridge": Rect2(64.0, 0.0, 64.0, 80.0),
	"watchtower": Rect2(128.0, 0.0, 64.0, 80.0),
	"gate": Rect2(192.0, 0.0, 64.0, 80.0),
	"spike_trap": Rect2(256.0, 0.0, 64.0, 80.0),
	"lamp": Rect2(320.0, 0.0, 64.0, 80.0),
}

const INTERIOR_PROP_RECTS: Dictionary = {
	"table": Rect2(0.0, 0.0, 64.0, 80.0),
	"shelf": Rect2(64.0, 0.0, 64.0, 80.0),
	"med_cabinet": Rect2(128.0, 0.0, 64.0, 80.0),
	"stove": Rect2(192.0, 0.0, 64.0, 80.0),
	"sofa": Rect2(256.0, 0.0, 64.0, 80.0),
	"counter": Rect2(320.0, 0.0, 64.0, 80.0),
}

const COLONY_RECTS: Dictionary = {
	"blueprint_frame": Rect2(0.0, 0.0, 64.0, 80.0),
	"wood_wall": Rect2(64.0, 0.0, 64.0, 80.0),
	"metal_wall": Rect2(128.0, 0.0, 64.0, 80.0),
	"wood_door_closed": Rect2(192.0, 0.0, 64.0, 80.0),
	"wood_door_open": Rect2(256.0, 0.0, 64.0, 80.0),
	"wood_floor": Rect2(320.0, 0.0, 64.0, 80.0),
	"sandbag": Rect2(384.0, 0.0, 64.0, 80.0),
	"bed": Rect2(448.0, 0.0, 64.0, 80.0),
	"workbench": Rect2(0.0, 80.0, 64.0, 80.0),
	"generator": Rect2(0.0, 80.0, 64.0, 80.0),
	"storage_crate": Rect2(64.0, 80.0, 64.0, 80.0),
	"fridge": Rect2(64.0, 80.0, 64.0, 80.0),
	"crop_0": Rect2(128.0, 80.0, 64.0, 80.0),
	"crop_1": Rect2(192.0, 80.0, 64.0, 80.0),
	"crop_2": Rect2(256.0, 80.0, 64.0, 80.0),
	"item_wood": Rect2(320.0, 80.0, 64.0, 80.0),
	"item_scrap": Rect2(384.0, 80.0, 64.0, 80.0),
	"item_food": Rect2(448.0, 80.0, 64.0, 80.0),
	"watchtower": Rect2(384.0, 0.0, 64.0, 80.0),
	"gate": Rect2(192.0, 0.0, 64.0, 80.0),
}

const TOPDOWN_COLORS := StrategicMapRenderer.TOPDOWN_COLORS


static func compute_visible_tile_bounds(map: Node2D, vp: Vector2) -> Rect2i:
	var corners: Array[Vector2] = [
		Vector2(-96.0, -96.0),
		Vector2(vp.x + 96.0, -96.0),
		Vector2(vp.x + 96.0, vp.y + 96.0),
		Vector2(-96.0, vp.y + 96.0),
	]
	var t0: Vector2i = map._screen_tile(corners[0])
	var min_x := t0.x
	var max_x := t0.x
	var min_y := t0.y
	var max_y := t0.y
	for i in range(1, corners.size()):
		var ti: Vector2i = map._screen_tile(corners[i])
		min_x = mini(min_x, ti.x)
		max_x = maxi(max_x, ti.x)
		min_y = mini(min_y, ti.y)
		max_y = maxi(max_y, ti.y)
	return Rect2i(min_x - 2, min_y - 2, (max_x - min_x) + 5, (max_y - min_y) + 5)


static func _draw_hud_overlay(map: Node2D, vp: Vector2, p_ck: ChunkKey) -> void:
	OverlayRenderer.draw_hud_overlay(map, vp, p_ck)


static func draw_world(map: Node2D) -> void:
	var vp := map.get_viewport_rect().size
	var center_px := vp * 0.5
	var cam_local: Vector2 = map.sim.floating_origin.world_to_local_meters(map.camera_focus_world_pos)
	var origin_e_m := float(map.sim.floating_origin.origin_east_mm) / 1000.0
	var origin_n_m := float(map.sim.floating_origin.origin_north_mm) / 1000.0
	var p_tile: Vector2i = map.camera_focus_world_pos.to_tile_coords()
	var p_ck: ChunkKey = map.camera_focus_world_pos.to_chunk_key()

	RenderingServer.set_default_clear_color(Color("0d1314"))
	map.ground_layer.visible = map.isometric_mode
	map.world_obj_layer.visible = map.isometric_mode
	if not map.isometric_mode:
		map.draw_rect(Rect2(Vector2.ZERO, vp), Color("0d1314"))

	var iso_roof_ctx: Dictionary = {}
	if map.isometric_mode and map.atlas_tex != null:
		iso_roof_ctx = draw_isometric_atlas(map, vp, center_px, cam_local, origin_e_m, origin_n_m, p_tile)
	else:
		draw_topdown_debug(map, vp, center_px, cam_local, origin_e_m, origin_n_m, p_tile)
	if map.show_debug_grid:
		var border_col := Color(0.85, 0.72, 0.30, 0.48)
		for cy in range(p_ck.cy - 1, p_ck.cy + 3):
			var wy := float(cy * ChunkData.SIZE) - origin_n_m
			var a: Vector2 = map._world_m_to_screen(Vector2(float(p_ck.cx - 1) * 64.0 - origin_e_m, wy), cam_local, center_px)
			var b: Vector2 = map._world_m_to_screen(Vector2(float(p_ck.cx + 2) * 64.0 - origin_e_m, wy), cam_local, center_px)
			map.draw_line(a, b, border_col, 1.5)
		for cx in range(p_ck.cx - 1, p_ck.cx + 3):
			var wx := float(cx * ChunkData.SIZE) - origin_e_m
			var a: Vector2 = map._world_m_to_screen(Vector2(wx, float(p_ck.cy - 1) * 64.0 - origin_n_m), cam_local, center_px)
			var b: Vector2 = map._world_m_to_screen(Vector2(wx, float(p_ck.cy + 2) * 64.0 - origin_n_m), cam_local, center_px)
			map.draw_line(a, b, border_col, 1.5)

	if not map.last_inspection.is_empty():
		var itx := int(map.last_inspection["tile_x"])
		var ity := int(map.last_inspection["tile_y"])
		var p0: Vector2 = map._world_m_to_screen(Vector2(float(itx) - origin_e_m, float(ity) - origin_n_m), cam_local, center_px)
		var p1: Vector2 = map._world_m_to_screen(Vector2(float(itx + 1) - origin_e_m, float(ity) - origin_n_m), cam_local, center_px)
		var p2: Vector2 = map._world_m_to_screen(Vector2(float(itx + 1) - origin_e_m, float(ity + 1) - origin_n_m), cam_local, center_px)
		var p3: Vector2 = map._world_m_to_screen(Vector2(float(itx) - origin_e_m, float(ity + 1) - origin_n_m), cam_local, center_px)
		map.draw_polyline(PackedVector2Array([p0, p1, p2, p3, p0]), Color("63e0e8"), 2.5)

	# Single-pass viewport tile bounds used to cull Zones, Crops, Structures, Ground Items, and Blueprints
	var vis_bounds := compute_visible_tile_bounds(map, vp)

	for entry: Dictionary in map.zones.tile_zones.values():
		var ztile := entry["tile"] as Vector2i
		if not vis_bounds.has_point(ztile):
			continue
		var ztype := int(entry.get("zone_type", ZoneManager.ZoneType.NONE))
		var ztint := Color(0.23, 0.82, 0.48, 0.25)
		if ztype == ZoneManager.ZoneType.HOME:
			ztint = Color(0.92, 0.72, 0.26, 0.20)
		elif ztype == ZoneManager.ZoneType.GROWING:
			ztint = Color(0.20, 0.76, 0.72, 0.25)
		elif ztype == ZoneManager.ZoneType.FORESTRY:
			ztint = Color(0.86, 0.52, 0.20, 0.26)
		map._draw_designation(ztile, ztint)

	for crop: Dictionary in map.zones.tile_crops.values():
		if not bool(crop.get("planted", false)):
			continue
		var ctile := crop["tile"] as Vector2i
		if not vis_bounds.has_point(ctile):
			continue
		var g := float(crop.get("growth", 0.0))
		var cid_crop := "crop_2" if g >= 1.0 else ("crop_1" if g >= 0.45 else "crop_0")
		var cpos := WorldPosition.from_meters(map.sim.region_id, float(ctile.x) + 0.5, float(ctile.y) + 0.5, int(crop.get("floor_id", 0)))
		var cscr: Vector2 = map._screen_pos(cpos)
		if map.isometric_mode and map.colony_atlas_tex != null and COLONY_RECTS.has(cid_crop):
			var cdst := Rect2(cscr - Vector2(32.0, 64.0) * map.zoom_level, Vector2(CELL_W, CELL_H) * map.zoom_level)
			map.draw_texture_rect_region(map.colony_atlas_tex, cdst, COLONY_RECTS[cid_crop])
		else:
			map.draw_circle(cscr, 4.0 * map.zoom_level, Color("a2df54") if g >= 1.0 else Color("58b86a"))

	for st: Dictionary in map.sim.streamer.placed_structures.values():
		var st_id := String(st.get("id", ""))
		if st_id != "spike_trap" and st_id != "lamp":
			continue
		var st_tile := Vector2i(int(st["tile_x"]), int(st["tile_y"]))
		if not vis_bounds.has_point(st_tile):
			continue
		var st_pos := WorldPosition.from_meters(map.sim.region_id, float(st_tile.x) + 0.5, float(st_tile.y) + 0.5, int(st.get("floor_id", 0)))
		var sscr: Vector2 = map._screen_pos(st_pos)
		if st_id == "spike_trap":
			for sp_off: Vector2 in [Vector2(-8, -3), Vector2(0, -6), Vector2(8, -3), Vector2(0, 2)]:
				var p0: Vector2 = sscr + sp_off * float(map.zoom_level)
				map.draw_line(p0, p0 + Vector2(0, -7.0 * float(map.zoom_level)), Color("c4cfd4"), 2.0 * float(map.zoom_level))
		elif st_id == "lamp":
			map.draw_line(sscr, sscr + Vector2(0, -42.0 * map.zoom_level), Color("4f585c"), 2.5 * map.zoom_level)
			map.draw_circle(sscr + Vector2(0, -43.0 * map.zoom_level), 4.2 * map.zoom_level, Color("ffdd88"))
			if map.storyteller.is_night():
				map.draw_circle(sscr + Vector2(0, -10.0 * map.zoom_level), 76.0 * map.zoom_level, Color(1.0, 0.84, 0.45, 0.14))

	for iid: String in map.sim.streamer.ground_items.keys():
		var item := map.sim.streamer.ground_items[iid] as Dictionary
		var itile := Vector2i(int(item["tile_x"]), int(item["tile_y"]))
		if not vis_bounds.has_point(itile):
			continue
		if map.exploration != null and map.exploration.enabled and map.exploration.get_tile_fog_state(itile) == Exploration.FogState.UNEXPLORED:
			continue
		var ipos := item["pos"] as WorldPosition
		var iscreen: Vector2 = map._screen_pos(ipos)
		var itype := String(item.get("item_type", "wood"))
		var cid_item := "item_food" if (itype == "food" or itype == "meal") else ("item_scrap" if (itype == "scrap" or itype == "components" or itype == "ammo") else "item_wood")
		if map.isometric_mode and map.colony_atlas_tex != null and COLONY_RECTS.has(cid_item) and (itype in ["wood", "scrap", "food"]):
			var iscale := float(map.zoom_level) * 0.80
			var idst := Rect2(iscreen - Vector2(32.0, 62.0) * iscale, Vector2(CELL_W, CELL_H) * iscale)
			map.draw_texture_rect_region(map.colony_atlas_tex, idst, COLONY_RECTS[cid_item])
		else:
			var item_col: Color = _modern_item_color(itype)
			map.draw_circle(iscreen, 5.0 * map.zoom_level, Color(0.06, 0.08, 0.10, 0.9))
			map.draw_circle(iscreen, 4.0 * map.zoom_level, item_col)
		var short_lbl: String = _modern_item_short(itype)
		var cnt_txt: String = ("%s x%d" % [short_lbl, int(item.get("count", 1))]) if short_lbl != "" else ("x%d" % int(item.get("count", 1)))
		map.draw_string(map.font, iscreen + Vector2(6.0, -4.0), cnt_txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 10, Color("f4f1de"))

	for bp: Dictionary in map.blueprints.blueprints.values():
		var btile := bp["tile"] as Vector2i
		if not vis_bounds.has_point(btile):
			continue
		var ready := BlueprintManager.is_materials_ready(bp)
		map._draw_designation(btile, Color(0.32, 0.86, 1.0, 0.50) if ready else Color(0.25, 0.70, 1.0, 0.35))
		if map.isometric_mode and map.colony_atlas_tex != null:
			var bscr: Vector2 = map._screen_pos(bp["pos"] as WorldPosition)
			var bdst := Rect2(bscr - Vector2(32.0, 64.0) * map.zoom_level, Vector2(CELL_W, CELL_H) * map.zoom_level)
			map.draw_texture_rect_region(map.colony_atlas_tex, bdst, COLONY_RECTS["blueprint_frame"], Color(0.55, 0.90, 1.0, 0.85), false)
			var bid := String(bp.get("id", ""))
			if COLONY_RECTS.has(bid):
				map.draw_texture_rect_region(map.colony_atlas_tex, bdst, COLONY_RECTS[bid], Color(0.45, 0.82, 1.0, 0.45), false)
			var total_w := maxf(0.1, float(bp.get("work_total_sec", 1.0)))
			var progress := clampf(1.0 - float(bp.get("work_left_sec", total_w)) / total_w, 0.0, 1.0)
			if progress > 0.01:
				var bw: float = 26.0 * float(map.zoom_level)
				map.draw_rect(Rect2(bscr.x - bw * 0.5, bscr.y - 36.0 * float(map.zoom_level), bw, 3.0 * float(map.zoom_level)), Color(0.08, 0.1, 0.12, 0.85))
				map.draw_rect(Rect2(bscr.x - bw * 0.5, bscr.y - 36.0 * float(map.zoom_level), bw * progress, 3.0 * float(map.zoom_level)), Color("63e0e8"))

	for ticket: JobTicket in map.scheduler.tickets:
		if ticket.status == JobTicket.Status.COMPLETED or ticket.status == JobTicket.Status.CANCELLED:
			continue
		var t_tile := ticket.target_tile
		if not vis_bounds.has_point(t_tile):
			continue
		if ticket.job_type == JobTicket.JobType.CHOP_TREE:
			map._draw_designation(t_tile, Color(0.95, 0.45, 0.15, 0.40))
			var tscr: Vector2 = map._screen_pos(ticket.target_pos)
			var badge_center := Vector2(tscr.x, tscr.y - 42.0 * map.zoom_level)
			map.draw_circle(badge_center, 9.0 * map.zoom_level, Color(0.12, 0.14, 0.16, 0.88))
			map.draw_circle(badge_center, 7.5 * map.zoom_level, Color(0.95, 0.48, 0.18, 0.92))
			map.draw_string(map.font, badge_center + Vector2(-3.5 * map.zoom_level, 4.0 * map.zoom_level), "T", HORIZONTAL_ALIGNMENT_CENTER, -1, int(11.0 * map.zoom_level), Color.WHITE)
			if ticket.status == JobTicket.Status.IN_PROGRESS:
				var chop_prog := clampf(1.0 - float(ticket.work_left_sec) / 2.0, 0.0, 1.0)
				var tbw: float = 24.0 * float(map.zoom_level)
				map.draw_rect(Rect2(tscr.x - tbw * 0.5, badge_center.y - 12.0 * map.zoom_level, tbw, 3.0 * map.zoom_level), Color(0.08, 0.1, 0.12, 0.85))
				map.draw_rect(Rect2(tscr.x - tbw * 0.5, badge_center.y - 12.0 * map.zoom_level, tbw * chop_prog, 3.0 * map.zoom_level), Color("f5a838"))

		elif ticket.job_type == JobTicket.JobType.SALVAGE_VEHICLE or ticket.job_type == JobTicket.JobType.SCAVENGE_BUILDING:
			var is_salv := ticket.job_type == JobTicket.JobType.SALVAGE_VEHICLE
			map._draw_designation(t_tile, Color(0.95, 0.72, 0.22, 0.38) if is_salv else Color(0.32, 0.84, 0.94, 0.38))
			var jscr: Vector2 = map._screen_pos(ticket.target_pos)
			var jc := Vector2(jscr.x, jscr.y - 38.0 * map.zoom_level)
			map.draw_circle(jc, 8.5 * map.zoom_level, Color(0.10, 0.12, 0.14, 0.90))
			map.draw_circle(jc, 7.0 * map.zoom_level, Color("e6a952") if is_salv else Color("63e0e8"))
			map.draw_string(map.font, jc + Vector2(-3.5 * map.zoom_level, 4.0 * map.zoom_level), "S" if is_salv else "L", HORIZONTAL_ALIGNMENT_CENTER, -1, int(11.0 * map.zoom_level), Color.BLACK)

	if not bool(iso_roof_ctx.get("in_supermarket_interior", false)):
		draw_fog_of_war_iso(map, vis_bounds, cam_local, center_px, origin_e_m, origin_n_m)
	if bool(iso_roof_ctx.get("draw_roofs", false)):
		var roof_occ := _draw_unified_roofs_detail(
			map,
			vis_bounds,
			cam_local,
			center_px,
			origin_e_m,
			origin_n_m,
			bool(iso_roof_ctx.get("need_cutaway_check", false)),
			iso_roof_ctx.get("pawn_occluders", []) as Array[Dictionary],
			iso_roof_ctx.get("visible_entries", []) as Array[Dictionary]
		)
		map.last_occluding_draw_count = int(iso_roof_ctx.get("occ_draws", 0)) + roof_occ
	_draw_discovered_poi_badges(map, vis_bounds)
	_draw_adapted_building_badges(map, vis_bounds)
	_draw_direct_vision_and_noise(map, cam_local, center_px, origin_e_m, origin_n_m)

	if map.storyteller.is_night() and not bool(iso_roof_ctx.get("in_supermarket_interior", false)):
		map.draw_rect(Rect2(Vector2.ZERO, vp), Color(0.03, 0.06, 0.16, 0.28))
	for tracer: Dictionary in map.combat_tracers:
		var from_px: Vector2 = map._screen_pos(tracer["from"] as WorldPosition) - Vector2(0.0, 16.0 * map.zoom_level)
		var to_px: Vector2 = map._screen_pos(tracer["to"] as WorldPosition) - Vector2(0.0, 16.0 * map.zoom_level)
		var tcol := Color("f5d27a") if not bool(tracer.get("melee", false)) else Color("ff785a")
		map.draw_line(from_px, to_px, tcol, 2.2)
	draw_orders_and_build_cursor(map, vp)
	if map.selecting and map.placement == "":
		map.draw_rect(Rect2(map.select_start, map.select_end - map.select_start).abs(), Color.AQUAMARINE, false)
	_draw_hud_overlay(map, vp, p_ck)


static func draw_orders_and_build_cursor(map: Node2D, vp: Vector2) -> void:
	for colonist: ColonistPawn in map.colonists:
		if not colonist.is_selected or colonist.nav_path_tiles.is_empty():
			continue
		var points := PackedVector2Array([map._screen_pos(colonist.pos)])
		for i in mini(colonist.nav_path_tiles.size(), 128):
			var path_tile := colonist.nav_path_tiles[i]
			points.append(map._screen_pos(WorldPosition.new(map.sim.region_id, path_tile.x * 1000 + 500, path_tile.y * 1000 + 500, colonist.pos.floor_id)))
		map.draw_polyline(points, Color(0.4, 0.9, 0.85, 0.55), 1.5)
		map.draw_arc(points[points.size() - 1], 7.0, 0.0, TAU, 16, Color("63e0e8"), 1.5)
	var mouse: Vector2 = map.mouse_screen_pos
	if not Rect2(Vector2.ZERO, vp).has_point(mouse) or map.colony_hud.is_pointer_over_ui(mouse, vp) or map.admin_dialog.visible or map.work_menu.visible:
		return
	var tile: Vector2i = map._screen_tile(mouse)
	var floor_id: int = map.pawn.pos.floor_id
	var lines: Array[String] = []
	var tint := Color("63e0e8")
	if Templates.is_template_tool(map.placement):
		var rot_t: int = int(map.template_rotation) if ("template_rotation" in map) else 0
		var tpl: Dictionary = Templates.get_template(map.placement)
		var t_sz: Vector2i = Templates.get_template_size(map.placement, rot_t)
		var chk: Dictionary = Templates.validate_template_placement(map.sim, map.blueprints, map.power_mgr, map.placement, tile, rot_t, floor_id)
		var ok_tpl: bool = bool(chk.get("ok", false))
		var inv_set: Dictionary = {}
		for iv_t: Vector2i in chk.get("invalid_tiles", []):
			inv_set[iv_t] = true
		for item: Dictionary in Templates.get_template_tiles(map.placement, tile, rot_t):
			var ct: Vector2i = item["tile"] as Vector2i
			var is_bad: bool = inv_set.has(ct)
			var tcol := Color(1.0, 0.22, 0.18, 0.55) if is_bad else (Color(0.95, 0.82, 0.30, 0.58) if bool(item.get("is_door", false)) else Color(0.28, 0.88, 0.58, 0.46))
			map._draw_designation(ct, tcol)
			if bool(item.get("is_door", false)):
				var dscr: Vector2 = map._screen_pos(WorldPosition.from_meters(map.sim.region_id, float(ct.x) + 0.5, float(ct.y) + 0.5, floor_id))
				map.draw_string(map.font, dscr + Vector2(-4.0, 4.0), "D", HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color.WHITE)
		var p_a: Vector2 = map._screen_pos(WorldPosition.new(map.sim.region_id, tile.x * 1000, tile.y * 1000, floor_id))
		var p_b: Vector2 = map._screen_pos(WorldPosition.new(map.sim.region_id, (tile.x + t_sz.x) * 1000, tile.y * 1000, floor_id))
		var p_c: Vector2 = map._screen_pos(WorldPosition.new(map.sim.region_id, (tile.x + t_sz.x) * 1000, (tile.y + t_sz.y) * 1000, floor_id))
		var p_d: Vector2 = map._screen_pos(WorldPosition.new(map.sim.region_id, tile.x * 1000, (tile.y + t_sz.y) * 1000, floor_id))
		var out_col := Color("6ee88a") if ok_tpl else Color("ef7163")
		map.draw_polyline(PackedVector2Array([p_a, p_b, p_c, p_d, p_a]), out_col, 2.2)
		var cost_str := Templates.format_cost_short(Templates.get_template_cost(map.placement))
		lines.assign([
			"%s · %dx%d (%d m2) · Facing %s" % [String(tpl.get("label", "")), t_sz.x, t_sz.y, t_sz.x * t_sz.y, Templates.ROT_LABELS[rot_t & 3]],
			"Cost: %s" % cost_str,
			"Click to place · [U] Rotate · Right-Click / Esc: Exit" if ok_tpl else String(chk.get("reason", "Invalid placement")),
		])
		if not ok_tpl:
			tint = Color("ef7163")
	else:
		var kind: int = ColonyInputController.tool_to_buildable_kind(map.placement)
		if kind >= 0:
			var start: Vector2i = map.designation_start_tile if map.selecting else tile
			var tiles := ColonyInputController.get_build_tiles(start, tile, kind)
			var valid := 0
			var reason := ""
			for candidate in tiles:
				var error: String = map.blueprints.get_placement_error(map.sim, candidate, kind, floor_id)
				var color := Color(0.3, 0.9, 0.65, 0.5) if error == "" else Color(1.0, 0.22, 0.18, 0.5)
				map._draw_designation(candidate, color)
				if error == "":
					valid += 1
				else:
					reason = error
				if map.isometric_mode and map.colony_atlas_tex != null:
					var id := String(BlueprintManager.CATALOG[kind]["id"])
					if id == "wood_door":
						id = "wood_door_closed"
					var pos: Vector2 = map._screen_pos(WorldPosition.new(map.sim.region_id, candidate.x * 1000 + 500, candidate.y * 1000 + 500, floor_id))
					var bp_tex: Texture2D = EXTRA_COLONY_ATLAS if EXTRA_COLONY_RECTS.has(id) else map.colony_atlas_tex
					var bp_src: Rect2 = EXTRA_COLONY_RECTS.get(id, COLONY_RECTS.get(id, COLONY_RECTS["blueprint_frame"]))
					map.draw_texture_rect_region(bp_tex, Rect2(pos - Vector2(32, 64) * map.zoom_level, Vector2(CELL_W, CELL_H) * map.zoom_level), bp_src, Color(color, 0.6))
			var costs := PackedStringArray()
			for mat in BlueprintManager.CATALOG[kind]["cost"]:
				costs.append("%d %s" % [int(BlueprintManager.CATALOG[kind]["cost"][mat]) * valid, mat])
			lines.assign(["%s · %d tile(s) · %s" % [BlueprintManager.CATALOG[kind]["label"], valid, ", ".join(costs)], reason if valid == 0 else "Release / click to plan · Right-click: exit tool"])
			if valid == 0:
				tint = Color("ef7163")
		else:
			var bp: Dictionary = map.blueprints.get_blueprint_at(map.sim.region_id, tile, floor_id)
			if map.placement != "":
				var start: Vector2i = map.designation_start_tile if map.selecting else tile
				var min_t := start.min(tile)
				var max_t := start.max(tile)
				var rect_w := max_t.x - min_t.x + 1
				var rect_h := max_t.y - min_t.y + 1
				var area := rect_w * rect_h
				if map.placement == "chop_tree":
					tint = Color("6ee88a")
					var hit_trees: Array[Vector2i] = []
					if map.selecting:
						var drag_box := Rect2(map.select_start, map.select_end - map.select_start).abs()
						hit_trees = ColonyJobScanner.find_trees_in_screen_box(map, drag_box, min_t, max_t, floor_id)
					else:
						hit_trees = ColonyJobScanner.find_trees_near_screen_pos(map, mouse, floor_id)
					for t_t: Vector2i in hit_trees:
						map._draw_designation(t_t, Color(0.35, 0.92, 0.45, 0.55))
					if hit_trees.is_empty():
						map._draw_designation(tile, Color(0.9, 0.7, 0.3, 0.28))
					lines.assign(["Chop Trees [C] · %d tree(s) targeted" % hit_trees.size(), "Click or drag over trees · Right-Click / Esc: Cancel"])
				elif map.placement == "deconstruct" or map.placement == "cancel":
					tint = Color("ef9b52") if map.placement == "deconstruct" else Color("ef7163")
					if area <= 900:
						for ty in range(min_t.y, max_t.y + 1):
							for tx in range(min_t.x, max_t.x + 1):
								map._draw_designation(Vector2i(tx, ty), Color(tint, 0.38))
					var tool_lbl := "Deconstruct [Del]" if map.placement == "deconstruct" else "Cancel Orders"
					lines.assign(["%s · %dx%d (%d tiles)" % [tool_lbl, rect_w, rect_h, area], "Click or drag region · Right-Click / Esc: Exit"])
				elif map.placement.begins_with("zone_"):
					var z_lbl := "Stockpile Zone [P]"
					tint = Color("e6a952")
					if map.placement == "zone_growing":
						z_lbl = "Growing Zone"
						tint = Color("7ad46e")
					elif map.placement == "zone_home":
						z_lbl = "Home Zone [J]"
						tint = Color("63e0e8")
					elif map.placement == "zone_clear":
						z_lbl = "Clear Zone"
						tint = Color("ef7163")
					if area <= 900:
						for ty in range(min_t.y, max_t.y + 1):
							for tx in range(min_t.x, max_t.x + 1):
								map._draw_designation(Vector2i(tx, ty), Color(tint, 0.36))
					lines.assign(["%s · %dx%d (%d tiles)" % [z_lbl, rect_w, rect_h, area], "Click or drag to paint · Right-Click / Esc: Exit"])
				elif map.placement == "salvage_vehicle":
					tint = Color("e6a952")
					map._draw_designation(tile, Color(0.95, 0.72, 0.22, 0.42))
					lines.assign(["Salvage Vehicles [V] · %dx%d" % [rect_w, rect_h], "Click/drag street cars -> Scrap, Components, Fuel"])
				elif map.placement == "scavenge_building":
					tint = Color("63e0e8")
					map._draw_designation(tile, Color(0.38, 0.88, 0.92, 0.42))
					lines.assign(["Scavenge Building", "Click a building to loot modern supplies & Area Maps"])
				elif map.placement == "scout_recon":
					tint = Color("8bd48b")
					map._draw_designation(tile, Color(0.55, 0.84, 0.55, 0.45))
					lines.assign(["Scout Recon [O] -> (%d, %d)" % [tile.x, tile.y], "Click to dispatch Scout to reveal Fog of War"])
			elif not bp.is_empty():
				var missing := PackedStringArray()
				var materials := BlueprintManager.get_missing_materials(bp)
				for mat in materials:
					missing.append("%d %s" % [int(materials[mat]), mat])
				lines.assign([String(bp["label"]) + (" · Needs " + ", ".join(missing) if not missing.is_empty() else " · Materials delivered"), BlueprintManager.get_status(bp, map.scheduler, map.colonists, map.tactical_paused)])
			elif map.pawn != null and not map.pawn.is_drafted:
				var hover_trees: Array[Vector2i] = ColonyJobScanner.find_trees_near_screen_pos(map, mouse, floor_id)
				if not hover_trees.is_empty():
					tint = Color("8bd48b")
					map._draw_designation(hover_trees[0], Color(0.35, 0.92, 0.45, 0.42))
					lines.assign(["Tree (%d, %d)" % [hover_trees[0].x, hover_trees[0].y], "Right-Click to Chop immediately"])
				else:
					var gitems: Array = map.sim.get_ground_items_at_tile(tile, floor_id)
					if not gitems.is_empty():
						tint = Color("f5d27a")
						var it_lbl := "%s (%d)" % [String(gitems[0].get("item_type", "Item")).capitalize(), int(gitems[0].get("count", 1))]
						lines.assign([it_lbl, "Right-Click to Haul to Stockpile [P]"])
	if lines.is_empty():
		return
	var width := 280.0
	for line in lines:
		width = maxf(width, map.font.get_string_size(line, HORIZONTAL_ALIGNMENT_LEFT, -1, 12).x + 24.0)
	var box_h: float = 18.0 + float(lines.size()) * 19.0
	var origin := Vector2(clampf(mouse.x + 20.0, 16.0, vp.x - width - 16.0), clampf(mouse.y + 22.0, 210.0, vp.y - 210.0))
	map.draw_rect(Rect2(origin, Vector2(width, box_h)), Color(0.03, 0.06, 0.07, 0.96))
	map.draw_rect(Rect2(origin, Vector2(width, box_h)), tint, false, 1.0)
	for i in lines.size():
		map.draw_string(map.font, origin + Vector2(10.0, 21.0 + i * 20.0), lines[i], HORIZONTAL_ALIGNMENT_LEFT, -1, 12, tint if i == 0 else Color("e0dfca"))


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


static func _occluding_alpha(od: float, draw_rect: Rect2, pawn_occluders: Array[Dictionary], fade_alpha: float) -> float:
	for occ: Dictionary in pawn_occluders:
		if od > float(occ["d"]) + 0.05 and (occ["rect"] as Rect2).intersects(draw_rect):
			return fade_alpha
	return 1.0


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


static func _bake_chunk_gpu_cache(map: Node2D, chunk: ChunkData, rot: int, rev: int) -> Dictionary:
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
	var tile_size := Vector2(CELL_W, CELL_H)
	var offset_anchor := Vector2(32.0, DIAMOND_ANCHOR_Y)

	var ground_atlas_rects: Array[Rect2] = []
	var ground_atlas_src: Array[Rect2] = []
	var ground_colony_rects: Array[Rect2] = []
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
				if sid == "wood_floor" and map.colony_atlas_tex != null:
					ground_colony_rects.append(dst)
				else:
					ground_atlas_rects.append(dst)
					ground_atlas_src.append(GROUND_RECTS[g_idx])
				if sid == "wood_door" or sid == "gate" or BuildingRenderer.is_wall_like(t, sid):
					var wmask := _wall_mask_from_grid(grid_chunks, chunk.key.cx - 1, chunk.key.cx + 1, chunk.key.cy - 1, chunk.key.cy + 1, 3, tx, ty)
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
				elif sid != "wood_floor" and EXTRA_COLONY_RECTS.has(sid):
					obj_extra_draws.append({"dst": dst, "src": EXTRA_COLONY_RECTS[sid]})
				elif sid != "wood_floor" and COLONY_RECTS.has(sid) and map.colony_atlas_tex != null:
					obj_colony_draws.append({"dst": dst, "src": COLONY_RECTS[sid]})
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

			if t == ChunkData.TileType.FLOOR and map.colony_atlas_tex != null and c_overrides.has(local_idx):
				ground_colony_rects.append(dst)
			else:
				ground_atlas_rects.append(dst)
				ground_atlas_src.append(GROUND_RECTS[g_idx])
				if t == ChunkData.TileType.GRASS and not tree_here and not stump_here and (tile_h % 13) == 0:
					ground_atlas_rects.append(dst)
					ground_atlas_src.append(OBJ_RECTS[7])
				elif t == ChunkData.TileType.ROAD:
					_append_road_curbs_batched(ground_detail_batch, grid_chunks, chunk.key.cx - 1, chunk.key.cx + 1, chunk.key.cy - 1, chunk.key.cy + 1, 3, float(lx), float(ly), tx, ty, rot)
				elif t == ChunkData.TileType.WATER:
					_append_water_shore_batched(ground_detail_batch, grid_chunks, chunk.key.cx - 1, chunk.key.cx + 1, chunk.key.cy - 1, chunk.key.cy + 1, 3, float(lx), float(ly), tx, ty, rot)

			if tree_here:
				var species: int = (tile_h >> 8) % 3
				if species > 0:
					var tw := CELL_W * TREE_SCENERY_SCALE
					var th := SCENERY_HEIGHT * TREE_SCENERY_SCALE
					var tdst_s := Rect2(dst_pos + Vector2((CELL_W - tw) * 0.5, CELL_H - th), Vector2(tw, th))
					obj_scenery_draws.append({"dst": tdst_s, "src": Rect2((3 + species) * CELL_W, 0, CELL_W, SCENERY_HEIGHT)})
					occluders[Vector2i(tx, ty)] = {"tx": tx, "ty": ty, "lx": lx, "ly": ly, "kind": "tree_scenery", "species": 3 + species}
				else:
					var tsize := tile_size * TREE_ATLAS_SCALE
					var tdst := Rect2(dst_pos + Vector2((CELL_W - tsize.x) * 0.5, CELL_H - tsize.y), tsize)
					obj_atlas_draws.append({"dst": tdst, "src": OBJ_RECTS[5]})
					occluders[Vector2i(tx, ty)] = {"tx": tx, "ty": ty, "lx": lx, "ly": ly, "kind": "tree_atlas"}
			elif stump_here:
				obj_atlas_draws.append({"dst": dst, "src": OBJ_RECTS[6]})
			elif t == ChunkData.TileType.WALL or t == ChunkData.TileType.DOOR_CLOSED or t == ChunkData.TileType.DOOR_OPEN:
				var wmask := _wall_mask_from_grid(grid_chunks, chunk.key.cx - 1, chunk.key.cx + 1, chunk.key.cy - 1, chunk.key.cy + 1, 3, tx, ty)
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
				obj_atlas_draws.append({"dst": dst, "src": OBJ_RECTS[3]})

	var atlas_rid: RID = map.atlas_tex.get_rid()
	for gi in ground_atlas_rects.size():
		RenderingServer.canvas_item_add_texture_rect_region(ground_rid, ground_atlas_rects[gi], atlas_rid, ground_atlas_src[gi])
	if map.colony_atlas_tex != null and not ground_colony_rects.is_empty():
		var col_rid: RID = map.colony_atlas_tex.get_rid()
		var wf_src: Rect2 = COLONY_RECTS["wood_floor"]
		for gcr: Rect2 in ground_colony_rects:
			RenderingServer.canvas_item_add_texture_rect_region(ground_rid, gcr, col_rid, wf_src)
	BuildingRenderer.flush_batch(ground_rid, true, ground_detail_batch)

	BuildingRenderer.flush_batch(obj_rid, true, wall_batch, CountryStyle.get_atlas_rid(style_id))
	if not obj_extra_draws.is_empty():
		var ext_rid: RID = EXTRA_COLONY_ATLAS.get_rid()
		for od_e: Dictionary in obj_extra_draws:
			RenderingServer.canvas_item_add_texture_rect_region(obj_rid, od_e["dst"], ext_rid, od_e["src"])
	if map.colony_atlas_tex != null and not obj_colony_draws.is_empty():
		var col_rid2: RID = map.colony_atlas_tex.get_rid()
		for od_c: Dictionary in obj_colony_draws:
			RenderingServer.canvas_item_add_texture_rect_region(obj_rid, od_c["dst"], col_rid2, od_c["src"])
	for od_a: Dictionary in obj_atlas_draws:
		RenderingServer.canvas_item_add_texture_rect_region(obj_rid, od_a["dst"], atlas_rid, od_a["src"])
	if not obj_scenery_draws.is_empty():
		var scen_rid: RID = SCENERY.get_rid()
		for od_s: Dictionary in obj_scenery_draws:
			RenderingServer.canvas_item_add_texture_rect_region(obj_rid, od_s["dst"], scen_rid, od_s["src"])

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
					if INTERIOR_PROP_RECTS.has(pid):
						furn_prop_draws.append({"dst": f_dst, "src": INTERIOR_PROP_RECTS[pid]})
					elif EXTRA_COLONY_RECTS.has(pid):
						furn_extra_draws.append({"dst": f_dst, "src": EXTRA_COLONY_RECTS[pid]})
					elif COLONY_RECTS.has(pid) and map.colony_atlas_tex != null:
						furn_colony_draws.append({"dst": f_dst, "src": COLONY_RECTS[pid]})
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
		var prop_rid: RID = INTERIOR_PROPS_ATLAS.get_rid()
		for fd_p: Dictionary in furn_prop_draws:
			RenderingServer.canvas_item_add_texture_rect_region(obj_rid, fd_p["dst"], prop_rid, fd_p["src"])
	if not furn_extra_draws.is_empty():
		var ext_rid2: RID = EXTRA_COLONY_ATLAS.get_rid()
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


static func draw_isometric_atlas(
	map: Node2D,
	vp: Vector2,
	center_px: Vector2,
	cam_local: Vector2,
	origin_e_m: float,
	origin_n_m: float,
	_p_tile: Vector2i
) -> Dictionary:
	var zoom: float = float(map.zoom_level)
	var rot: int = int(map.camera_rotation) & 3
	var in_supermarket_interior: bool = ("is_in_supermarket_interior" in map or map.has_method("is_in_supermarket_interior")) and bool(map.is_in_supermarket_interior())
	var floor_id: int = int(map.supermarket_interior.get("floor_id", 1)) if in_supermarket_interior else map.sim.player_pos.floor_id
	map.ground_layer.position = center_px
	map.ground_layer.scale = Vector2(zoom, zoom)
	map.world_obj_layer.position = center_px
	map.world_obj_layer.scale = Vector2(zoom, zoom)
	map.cached_overview_mode = zoom < 0.65
	if not map.obj_pos.is_empty():
		map.obj_pos.clear()
		map.obj_col_idx.clear()
		map.obj_d.clear()
		map.obj_colony_id.clear()
		map.obj_tx.clear()
		map.obj_ty.clear()
		map.obj_mask.clear()
		map.scenery_cells.clear()

	# Prune unloaded chunks from GPU cache
	var loaded: Dictionary = map.sim.streamer.loaded_chunks
	for cid_old: String in map.chunk_render_cache.keys():
		if not loaded.has(cid_old):
			var old_e := map.chunk_render_cache[cid_old] as Dictionary
			if old_e.has("ground_rid"):
				RenderingServer.free_rid(old_e["ground_rid"] as RID)
			if old_e.has("obj_rid"):
				RenderingServer.free_rid(old_e["obj_rid"] as RID)
			map.chunk_render_cache.erase(cid_old)
		else:
			var hide_e := map.chunk_render_cache[cid_old] as Dictionary
			if hide_e.has("ground_rid"):
				RenderingServer.canvas_item_set_visible(hide_e["ground_rid"] as RID, false)
			if hide_e.has("obj_rid"):
				RenderingServer.canvas_item_set_visible(hide_e["obj_rid"] as RID, false)

	var vis_bounds := compute_visible_tile_bounds(map, vp)
	var min_cx: int = (vis_bounds.position.x - 4) >> 6
	var max_cx: int = (vis_bounds.end.x + 4) >> 6
	var min_cy: int = (vis_bounds.position.y - 4) >> 6
	var max_cy: int = (vis_bounds.end.y + 4) >> 6

	var vis_chunks: Array[Dictionary] = []
	for cy in range(min_cy, max_cy + 1):
		for cx in range(min_cx, max_cx + 1):
			var chunk: ChunkData = map.sim.streamer.get_chunk(map.sim.region_id, cx, cy, floor_id)
			if chunk == null:
				continue
			var cr: Vector2 = map._rotate_local(Vector2(float(cx * ChunkData.SIZE) + 32.0 - origin_e_m, float(cy * ChunkData.SIZE) + 32.0 - origin_n_m))
			vis_chunks.append({"chunk": chunk, "cx": cx, "cy": cy, "d": cr.x - cr.y})
	vis_chunks.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return float(a["d"]) < float(b["d"]))

	var indoor_rect := Rect2()
	if in_supermarket_interior:
		var sm_sz: Vector2i = map.supermarket_interior.get("size", Vector2i(20, 14)) as Vector2i
		indoor_rect = Rect2(Vector2.ZERO, Vector2(sm_sz.x, sm_sz.y))

	var visible_entries: Array[Dictionary] = []
	var can_defer_bake: bool = (map.get_tree() != null and map.get_tree().current_scene == map and not map.chunk_render_cache.is_empty())
	var baked_this_frame := 0
	var bake_t0 := Time.get_ticks_usec()
	for d_idx in vis_chunks.size():
		var vc: Dictionary = vis_chunks[d_idx]
		var ch := vc["chunk"] as ChunkData
		var cid: String = ch.key.to_id()
		var entry: Dictionary = map.chunk_render_cache.get(cid, {}) as Dictionary
		if entry.is_empty() or int(entry.get("rot", -1)) != rot or int(entry.get("rev", -1)) != map.chunk_cache_rev:
			if can_defer_bake and baked_this_frame >= 1 and (Time.get_ticks_usec() - bake_t0) >= 6000:
				map.queue_redraw()
				if entry.is_empty():
					continue
			else:
				entry = _bake_chunk_gpu_cache(map, ch, rot, map.chunk_cache_rev)
				baked_this_frame += 1
		visible_entries.append(entry)
		var chunk_local_m := Vector2(float(int(vc["cx"]) * ChunkData.SIZE) - origin_e_m, float(int(vc["cy"]) * ChunkData.SIZE) - origin_n_m) - cam_local
		var xform := Transform2D(0.0, FloatingOrigin.meters_to_iso(map._rotate_local(chunk_local_m)))
		var g_rid := entry["ground_rid"] as RID
		var o_rid := entry["obj_rid"] as RID
		RenderingServer.canvas_item_set_visible(g_rid, not in_supermarket_interior)
		RenderingServer.canvas_item_set_visible(o_rid, not in_supermarket_interior)
		RenderingServer.canvas_item_set_draw_index(g_rid, d_idx)
		RenderingServer.canvas_item_set_draw_index(o_rid, d_idx)
		RenderingServer.canvas_item_set_transform(g_rid, xform)
		RenderingServer.canvas_item_set_transform(o_rid, xform)

	var size_px: Vector2 = Vector2(CELL_W, CELL_H) * zoom
	var draw_roofs: bool = (not in_supermarket_interior) and (map.roof_mode != map.RoofMode.HIDE_ALL)
	var need_cutaway_check: bool = map.roof_mode == map.RoofMode.AUTO and (not map.active_indoor_buildings.is_empty() or not map.active_indoor_building.is_empty())

	if in_supermarket_interior:
		map.draw_rect(Rect2(Vector2.ZERO, vp), Color("080b0e"))
		_draw_supermarket_isolated_interior(map, indoor_rect, cam_local, center_px, origin_e_m, origin_n_m, rot, zoom, floor_id, "vn")
	elif map.zoom_level >= 0.65:
		var any_water := false
		for ve: Dictionary in visible_entries:
			if bool(ve.get("has_water", false)):
				any_water = true
				break
		if any_water:
			var phase := int(map.elapsed * 2.0) & 1
			var step_w := 2
			for vc_w: Dictionary in vis_chunks:
				var ch_w := vc_w["chunk"] as ChunkData
				var ce_w := map.chunk_render_cache.get(ch_w.key.to_id(), {}) as Dictionary
				if not bool(ce_w.get("has_water", false)):
					continue
				var b_tx := ch_w.key.cx * ChunkData.SIZE
				var b_ty := ch_w.key.cy * ChunkData.SIZE
				var x0 := maxi(vis_bounds.position.x, b_tx)
				var x1 := mini(vis_bounds.end.x - 1, b_tx + ChunkData.SIZE - 1)
				var y0 := maxi(vis_bounds.position.y, b_ty)
				var y1 := mini(vis_bounds.end.y - 1, b_ty + ChunkData.SIZE - 1)
				if x0 > x1 or y0 > y1:
					continue
				var w_bytes := ch_w.tiles
				for wy in range(y0 + (y0 & 1), y1 + 1, step_w):
					var row_off := (wy & 63) << 6
					for wx in range(x0 + (((x0 ^ wy ^ phase) & 1)), x1 + 1, step_w):
						if ((wx + wy + phase) % 3) != 0:
							continue
						if w_bytes[row_off | (wx & 63)] == ChunkData.TileType.WATER:
							var wpos: Vector2 = map._screen_pos(WorldPosition.from_meters(map.sim.region_id, float(wx) + 0.5, float(wy) + 0.5, floor_id))
							map.draw_texture_rect_region(map.atlas_tex, Rect2(wpos - Vector2(32.0, DIAMOND_ANCHOR_Y) * zoom, size_px), GROUND_RECTS[9], Color(1.0, 1.0, 1.0, 0.55))

	var expl: Exploration = map.exploration if ("exploration" in map) else null
	var sm_bld_overlays: Array[Dictionary] = []
	if not in_supermarket_interior:
		sm_bld_overlays = _draw_supermarket_exterior_campuses(map, visible_entries, expl, cam_local, center_px, origin_e_m, origin_n_m, rot, zoom)

	var actors: Array[Dictionary] = []
	var pawn_occluders: Array[Dictionary] = []
	var indoor_filter := indoor_rect.grow(0.8) if in_supermarket_interior else Rect2()
	for c_pawn: ColonistPawn in map.colonists:
		if c_pawn.on_expedition:
			continue
		if in_supermarket_interior:
			var pm := Vector2(float(c_pawn.pos.east_mm) * 0.001, float(c_pawn.pos.north_mm) * 0.001)
			if not indoor_filter.has_point(pm):
				continue
		var c_local: Vector2 = map.sim.floating_origin.world_to_local_meters(c_pawn.pos)
		var c_rot: Vector2 = map._rotate_local(c_local)
		var c_d: float = c_rot.x - c_rot.y
		actors.append({"kind": "colonist", "pawn": c_pawn, "d": c_d, "rot_m": c_rot})
		if not c_pawn.downed:
			var c_scr: Vector2 = map._world_m_to_screen(c_local, cam_local, center_px)
			if c_scr.x >= -96.0 and c_scr.x <= vp.x + 96.0 and c_scr.y >= -96.0 and c_scr.y <= vp.y + 96.0:
				var rx: float = 34.0 * zoom
				var h_up: float = 44.0 * zoom
				pawn_occluders.append({
					"d": c_d,
					"tile": c_pawn.get_tile_coords(),
					"rect": Rect2(c_scr.x - rx, c_scr.y - h_up, rx * 2.0, h_up + 10.0 * zoom),
				})
	if not in_supermarket_interior and "pending_wanderers" in map:
		for w_pawn: ColonistPawn in map.pending_wanderers:
			var w_local: Vector2 = map.sim.floating_origin.world_to_local_meters(w_pawn.pos)
			var w_rot: Vector2 = map._rotate_local(w_local)
			var w_d: float = w_rot.x - w_rot.y
			actors.append({"kind": "colonist", "pawn": w_pawn, "d": w_d, "rot_m": w_rot})
			if not w_pawn.downed:
				var w_scr: Vector2 = map._world_m_to_screen(w_local, cam_local, center_px)
				if w_scr.x >= -96.0 and w_scr.x <= vp.x + 96.0 and w_scr.y >= -96.0 and w_scr.y <= vp.y + 96.0:
					var wrx: float = 34.0 * zoom
					var wh_up: float = 44.0 * zoom
					pawn_occluders.append({
						"d": w_d,
						"tile": w_pawn.get_tile_coords(),
						"rect": Rect2(w_scr.x - wrx, w_scr.y - wh_up, wrx * 2.0, wh_up + 10.0 * zoom),
					})
	var unrescued_surv: Array[Dictionary] = []
	if not in_supermarket_interior:
		unrescued_surv = map._collect_visible_unrescued_survivors()
	map._frame_unrescued_survivors = unrescued_surv
	for surv: Dictionary in unrescued_surv:
		var stile := Vector2i(int(surv["tile_x"]), int(surv["tile_y"]))
		if expl != null and expl.enabled and expl.get_tile_fog_state(stile) == Exploration.FogState.UNEXPLORED:
			continue
		var spos := WorldPosition.from_meters(map.sim.region_id, float(stile.x) + 0.5, float(stile.y) + 0.5, int(surv.get("floor_id", 0)))
		var s_local: Vector2 = map.sim.floating_origin.world_to_local_meters(spos)
		var s_rot: Vector2 = map._rotate_local(s_local)
		var s_scr: Vector2 = map._world_m_to_screen(s_local, cam_local, center_px)
		if s_scr.x < -64.0 or s_scr.x > vp.x + 64.0 or s_scr.y < -64.0 or s_scr.y > vp.y + 80.0:
			continue
		actors.append({"kind": "survivor", "surv": surv, "scr": s_scr, "d": s_rot.x - s_rot.y, "rot_m": s_rot})
	for zi in map.zombie_mgr.zombies.size():
		if in_supermarket_interior:
			break
		var z: Dictionary = map.zombie_mgr.zombies[zi]
		var zpos := z["pos"] as WorldPosition
		if expl != null and expl.enabled and not expl.is_tile_visible(zpos.to_tile_coords()):
			continue
		var z_local: Vector2 = map.sim.floating_origin.world_to_local_meters(zpos)
		var z_rot: Vector2 = map._rotate_local(z_local)
		var z_scr: Vector2 = map._world_m_to_screen(z_local, cam_local, center_px)
		if z_scr.x < -64.0 or z_scr.x > vp.x + 64.0 or z_scr.y < -64.0 or z_scr.y > vp.y + 80.0:
			continue
		actors.append({
			"kind": "zombie",
			"d": z_rot.x - z_rot.y,
			"rot_m": z_rot,
			"scr": z_scr,
			"z": z,
			"idx": zi,
		})
	actors.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return float(a["d"]) < float(b["d"]))
	if sm_bld_overlays.is_empty():
		for act_e: Dictionary in actors:
			draw_iso_actor_entry(map, act_e)
	else:
		var front_actors: Array[Dictionary] = []
		for act_e: Dictionary in actors:
			var a_rot: Vector2 = act_e.get("rot_m", Vector2.ZERO) as Vector2
			var behind_any := false
			for sm_ov: Dictionary in sm_bld_overlays:
				if a_rot.x < float(sm_ov["rot_max_x"]) and a_rot.y > float(sm_ov["rot_min_y"]):
					behind_any = true
					if String(act_e.get("kind", "")) == "colonist":
						if a_rot.x >= float(sm_ov["rot_min_x"]) - 4.5 and a_rot.y <= float(sm_ov["rot_max_y"]) + 4.5:
							sm_ov["occluded"] = true
			if behind_any:
				draw_iso_actor_entry(map, act_e)
			else:
				front_actors.append(act_e)
		var canvas_rid_sm := map.get_canvas_item()
		for sm_ov: Dictionary in sm_bld_overlays:
			var btex := sm_ov["tex"] as Texture2D
			var draw_col := sm_ov["mod"] as Color
			if bool(sm_ov.get("occluded", false)):
				draw_col.a = 0.36
			RenderingServer.canvas_item_add_texture_rect(canvas_rid_sm, sm_ov["screen_rect"] as Rect2, btex.get_rid(), false, draw_col)
		for act_f: Dictionary in front_actors:
			draw_iso_actor_entry(map, act_f)

	# Local occluder cutaway pass (only 5x5 tiles around visible pawns)
	var occ_draws := 0
	if (not in_supermarket_interior) and not pawn_occluders.is_empty():
		var drawn_occ: Dictionary = {}
		for occ: Dictionary in pawn_occluders:
			var ptile: Vector2i = occ["tile"] as Vector2i
			var pd := float(occ["d"])
			var prect: Rect2 = occ["rect"] as Rect2
			for dy in range(-2, 3):
				for dx in range(-2, 3):
					var ot := Vector2i(ptile.x + dx, ptile.y + dy)
					if drawn_occ.has(ot):
						continue
					var ocid := "%s:%d:%d:%d" % [map.sim.region_id, ot.x >> 6, ot.y >> 6, floor_id]
					var ce: Dictionary = map.chunk_render_cache.get(ocid, {}) as Dictionary
					if ce.is_empty():
						continue
					var o_info: Dictionary = (ce.get("occluders", {}) as Dictionary).get(ot, {}) as Dictionary
					if o_info.is_empty():
						continue
					var o_rot: Vector2 = map._rotate_local(Vector2(float(ot.x) + 0.5 - origin_e_m, float(ot.y) + 0.5 - origin_n_m))
					var od: float = o_rot.x - o_rot.y
					if od <= pd + 0.05:
						continue
					var o_scr: Vector2 = map._world_m_to_screen(Vector2(float(ot.x) + 0.5 - origin_e_m, float(ot.y) + 0.5 - origin_n_m), cam_local, center_px)
					var o_rect := Rect2(o_scr - Vector2(32.0, DIAMOND_ANCHOR_Y) * zoom, size_px)
					if not prect.intersects(o_rect):
						continue
					drawn_occ[ot] = true
					occ_draws += 1
					var okind := String(o_info.get("kind", ""))
					if okind == "wall":
						BuildingRenderer.draw_connected_wall_tile(map, false, map, ot.x, ot.y, String(o_info["sid"]), int(o_info["mask"]), cam_local, center_px, origin_e_m, origin_n_m, zoom, 0.28)
					elif okind == "door":
						BuildingRenderer.draw_connected_door_tile(map, false, map, ot.x, ot.y, bool(o_info["open"]), String(o_info["sid"]), int(o_info["mask"]), cam_local, center_px, origin_e_m, origin_n_m, zoom, 0.28)
					elif okind == "tree_scenery":
						var tree_w := size_px.x * TREE_SCENERY_SCALE
						var tree_h := SCENERY_HEIGHT * zoom * TREE_SCENERY_SCALE
						var tdst_s := Rect2(o_rect.position + Vector2((size_px.x - tree_w) * 0.5, size_px.y - tree_h), Vector2(tree_w, tree_h))
						map.draw_texture_rect_region(SCENERY, tdst_s, Rect2(int(o_info["species"]) * CELL_W, 0, CELL_W, SCENERY_HEIGHT), Color(1.0, 1.0, 1.0, 0.36))
					elif okind == "tree_atlas":
						var tsize := size_px * TREE_ATLAS_SCALE
						var tdst := Rect2(o_rect.position + Vector2((size_px.x - tsize.x) * 0.5, size_px.y - tsize.y), tsize)
						map.draw_texture_rect_region(map.atlas_tex, tdst, OBJ_RECTS[5], Color(1.0, 1.0, 1.0, 0.36))

	map.last_occluding_draw_count = occ_draws
	return {
		"occ_draws": occ_draws,
		"draw_roofs": draw_roofs,
		"in_supermarket_interior": in_supermarket_interior,
		"need_cutaway_check": need_cutaway_check,
		"pawn_occluders": pawn_occluders,
		"visible_entries": visible_entries,
	}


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
			_append_edge_band(batch, lx, ly, di, rot, 0.0, 0.07, Color("151c20"))
			_append_edge_band(batch, lx, ly, di, rot, 0.07, 0.16, Color("7d847d"))


static func _append_water_shore_batched(batch: BuildingRenderer.DrawBatch, chunk_grid: Array[PackedByteArray], min_cx: int, max_cx: int, min_cy: int, max_cy: int, grid_w: int, lx: float, ly: float, tx: int, ty: int, rot: int) -> void:
	for di in 4:
		var nt := _tile_from_grid(chunk_grid, min_cx, max_cx, min_cy, max_cy, grid_w, tx + CARDINAL_DIRS[di].x, ty + CARDINAL_DIRS[di].y)
		if nt >= 0 and nt != ChunkData.TileType.WATER:
			_append_edge_band(batch, lx, ly, di, rot, 0.0, 0.09, Color("4c4639"))
			_append_edge_band(batch, lx, ly, di, rot, 0.09, 0.16, Color("6b9699"))
			_append_edge_band(batch, lx, ly, di, rot, 0.16, 0.25, Color("315d6b"))


static func _is_wall_conn_tile(t: int) -> bool:
	return t == ChunkData.TileType.WALL or t == ChunkData.TileType.DOOR_CLOSED or t == ChunkData.TileType.DOOR_OPEN


static func _wall_mask_from_grid(chunk_grid: Array[PackedByteArray], min_cx: int, max_cx: int, min_cy: int, max_cy: int, grid_w: int, tx: int, ty: int) -> int:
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


static func _collect_visible_roof_buildings(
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


static func _draw_supermarket_exterior_campuses(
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
	var yard_tex := get_supermarket_yard_tex()
	var bld_tex := get_supermarket_building_tex()
	if yard_tex == null:
		return bld_overlays
	var tex_sz := yard_tex.get_size()
	var yard_rid := yard_tex.get_rid()
	var canvas_rid := map.get_canvas_item()
	var xform := Transform2D(0.0, Vector2(zoom, zoom), 0.0, center_px - FloatingOrigin.meters_to_iso(map._rotate_local(cam_local)) * zoom)
	var seen: Dictionary = {}
	for ce: Dictionary in visible_entries:
		for b_raw: Variant in ce.get("roofs", []):
			var b := b_raw as Dictionary
			if bool(b.get("is_player", false)) or String(b.get("archetype", "")) != "supermarket_vn":
				continue
			var k := String(b.get("key", ""))
			if seen.has(k):
				continue
			seen[k] = true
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


static func _draw_supermarket_isolated_interior(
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

	# Draw clean empty room floor tiles inside the isolated supermarket room
	for ty in range(y0, y1):
		for tx in range(x0, x1):
			var t := streamer.get_tile_at(rid, tx, ty, floor_id)
			if t == ChunkData.TileType.FLOOR or t == ChunkData.TileType.DOOR_OPEN or t == ChunkData.TileType.DOOR_CLOSED:
				var p0: Vector2 = map._world_m_to_screen(Vector2(float(tx) - origin_e_m, float(ty) - origin_n_m), cam_local, center_px)
				var p1: Vector2 = map._world_m_to_screen(Vector2(float(tx + 1) - origin_e_m, float(ty) - origin_n_m), cam_local, center_px)
				var p2: Vector2 = map._world_m_to_screen(Vector2(float(tx + 1) - origin_e_m, float(ty + 1) - origin_n_m), cam_local, center_px)
				var p3: Vector2 = map._world_m_to_screen(Vector2(float(tx) - origin_e_m, float(ty + 1) - origin_n_m), cam_local, center_px)
				var fcol := Color("e4e9ee") if ((tx + ty) & 1) == 0 else Color("d6dde4")
				map.draw_colored_polygon(PackedVector2Array([p0, p1, p2, p3]), fcol)

	# Draw perimeter walls & doors cached in ArrayMesh
	var sig := [x0, y0, x1, y1, rot, origin_e_m, origin_n_m, map.chunk_cache_rev]
	if ("_sm_interior_sig" in map) and sig != map._sm_interior_sig:
		var wb := BuildingRenderer.new_batch()
		for ty in range(y0, y1):
			for tx in range(x0, x1):
				var t := streamer.get_tile_at(rid, tx, ty, floor_id)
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
					BuildingRenderer.append_connected_wall_tile(wb, float(tx) - origin_e_m, float(ty) - origin_n_m, tx, ty, "", wmask, rot, 1.0, style_id, 0, "supermarket_vn")
				elif t == ChunkData.TileType.DOOR_CLOSED or t == ChunkData.TileType.DOOR_OPEN:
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
	if ("supermarket_interior" in map) and map.supermarket_interior.has("exit_tile"):
		var ex_t := map.supermarket_interior["exit_tile"] as Vector2i
		map._draw_designation(ex_t, Color(0.95, 0.78, 0.25, 0.55))
		var ex_pos: Vector2 = map._world_m_to_screen(Vector2(float(ex_t.x) + 0.5 - origin_e_m, float(ex_t.y) + 0.5 - origin_n_m), cam_local, center_px)
		if map.font != null:
			map.draw_string(map.font, ex_pos + Vector2(-16.0, -10.0), "[E] Exit", HORIZONTAL_ALIGNMENT_LEFT, -1, 11, Color("f5d26b"))


static func _draw_unified_roofs_detail(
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
	for cp: ColonistPawn in map.colonists:
		if cp.on_expedition:
			continue
		var pm := Vector2(float(cp.pos.east_mm) * 0.001, float(cp.pos.north_mm) * 0.001)
		active_pawn_m.append(pm)
		active_pawn_tiles.append(Vector2i(floori(pm.x), floori(pm.y)))
		if not cp.downed and not pawn_occluders.is_empty():
			var c_local: Vector2 = map.sim.floating_origin.world_to_local_meters(cp.pos)
			var c_rot: Vector2 = map._rotate_local(c_local)
			var c_iso: Vector2 = FloatingOrigin.meters_to_iso(c_rot)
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
		for b_raw: Variant in ce.get("roofs", []):
			var b := b_raw as Dictionary
			var k := String(b["key"])
			if seen.has(k):
				continue
			seen[k] = true
			var rect: Rect2 = b["bounds"] as Rect2
			var cut_here := false
			if need_cutaway_check:
				var grow_r := rect.grow(0.5)
				for pi in active_pawn_m.size():
					if grow_r.has_point(active_pawn_m[pi]):
						cut_here = true
						break
			if cut_here:
				cutaway_keys.append(k)
				continue
			var is_occ := false
			if has_canon_occ:
				var p0 := BuildingRenderer.proj_canon(rect.position.x - origin_e_m, rect.position.y - origin_n_m, rot)
				var p2 := BuildingRenderer.proj_canon(rect.end.x - origin_e_m, rect.end.y - origin_n_m, rot)
				var r_iso := Rect2(p0, Vector2.ZERO).expand(p2).grow(18.0)
				var r_mid: Vector2 = map._rotate_local(Vector2((rect.position.x + rect.end.x) * 0.5 - origin_e_m, (rect.position.y + rect.end.y) * 0.5 - origin_n_m))
				if _occluding_alpha(r_mid.x - r_mid.y + 2.0, r_iso, canon_occluders, 0.22) < 1.0:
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
				if _occluding_alpha(r_mid.x - r_mid.y + 2.0, r_iso, canon_occluders, 0.22) < 1.0:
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
		var sm_tex := get_supermarket_landmark_tex()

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
	var sm_draw_tex := get_supermarket_landmark_tex()
	if sm_draw_tex != null and ("_roof_supermarket_sprites" in map) and not map._roof_supermarket_sprites.is_empty():
		var sm_rid := sm_draw_tex.get_rid()
		for sm_item: Dictionary in map._roof_supermarket_sprites:
			var c_dst: Rect2 = sm_item["dst"] as Rect2
			RenderingServer.canvas_item_add_texture_rect(canvas_rid, Rect2(xform * c_dst.position, c_dst.size * zoom), sm_rid, false, sm_item["mod"] as Color)
	return map._roof_cached_occ_count


static func cache_iso_terrain(
	map: Node2D,
	vp: Vector2,
	center_px: Vector2,
	cam_local: Vector2,
	origin_e_m: float,
	origin_n_m: float
) -> void:
	var is_overview: bool = float(map.zoom_level) < 0.65
	var margin_px: float = 110.0 if is_overview else CACHE_MARGIN_PX
	var layer: RID = map.ground_layer.get_canvas_item()
	RenderingServer.canvas_item_clear(layer)
	RenderingServer.canvas_item_add_rect(layer, Rect2(Vector2.ZERO, vp).grow(margin_px), Color("0d1314"))
	var size_w: float = CELL_W * map.zoom_level
	var size_h: float = CELL_H * map.zoom_level
	var size_px := Vector2(size_w, size_h)
	var anchor_y: float = DIAMOND_ANCHOR_Y * map.zoom_level
	var step_x: float = 32.0 * map.zoom_level
	var step_y: float = 16.0 * map.zoom_level

	var cam_rot: Vector2 = map._rotate_local(cam_local)
	var iso_c_x := (cam_rot.x + cam_rot.y) * 32.0
	var iso_c_y := (cam_rot.x - cam_rot.y) * 16.0
	var base_x: float = center_px.x - iso_c_x * map.zoom_level
	var base_y: float = center_px.y - iso_c_y * map.zoom_level

	var min_d := floori((-base_y - step_y - margin_px) / step_y) - 1
	var max_d := ceili((vp.y - base_y + SCENERY_HEIGHT * map.zoom_level + margin_px) / step_y) + 1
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
	var w_a := unrotate_local_tile(iu_a, iv_a, rot) + orig_vec
	var w_b := unrotate_local_tile(iu_b, iv_b, rot) + orig_vec
	var w_c := unrotate_local_tile(iu_c, iv_c, rot) + orig_vec
	var w_d := unrotate_local_tile(iu_d, iv_d, rot) + orig_vec
	var min_cx := (mini(mini(w_a.x, w_b.x), mini(w_c.x, w_d.x)) >> 6) - 1
	var max_cx := (maxi(maxi(w_a.x, w_b.x), maxi(w_c.x, w_d.x)) >> 6) + 1
	var min_cy := (mini(mini(w_a.y, w_b.y), mini(w_c.y, w_d.y)) >> 6) - 1
	var max_cy := (maxi(maxi(w_a.y, w_b.y), maxi(w_c.y, w_d.y)) >> 6) + 1

	var grid_w := max_cx - min_cx + 1
	var chunk_grid := build_chunk_tiles_grid(map, min_cx, max_cx, min_cy, max_cy)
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
			var w_tile := unrotate_local_tile(iu, iv, rot)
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
					RenderingServer.canvas_item_add_texture_rect_region(layer, dst, map.colony_atlas_tex.get_rid(), COLONY_RECTS["wood_floor"])
				else:
					RenderingServer.canvas_item_add_texture_rect_region(layer, dst, map.atlas_tex.get_rid(), GROUND_RECTS[g_idx])
				if sid == "wood_door" or sid == "gate" or BuildingRenderer.is_wall_like(t, sid):
					var wmask := _wall_mask_from_grid(chunk_grid, min_cx, max_cx, min_cy, max_cy, grid_w, tx, ty)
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
				elif sid != "wood_floor" and (EXTRA_COLONY_RECTS.has(sid) or (COLONY_RECTS.has(sid) and map.colony_atlas_tex != null)):
					if is_overview:
						if EXTRA_COLONY_RECTS.has(sid):
							RenderingServer.canvas_item_add_texture_rect_region(layer, dst, EXTRA_COLONY_ATLAS.get_rid(), EXTRA_COLONY_RECTS[sid])
						else:
							RenderingServer.canvas_item_add_texture_rect_region(layer, dst, map.colony_atlas_tex.get_rid(), COLONY_RECTS[sid])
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
				RenderingServer.canvas_item_add_texture_rect_region(layer, dst, map.colony_atlas_tex.get_rid(), COLONY_RECTS["wood_floor"])
			else:
				RenderingServer.canvas_item_add_texture_rect_region(layer, dst, map.atlas_tex.get_rid(), GROUND_RECTS[g_idx])

			if tree_here:
				if is_overview:
					var tsize := size_px * TREE_ATLAS_SCALE
					var tdst := Rect2(dst.position + Vector2((size_px.x - tsize.x) * 0.5, size_px.y - tsize.y + 8.0 * float(map.zoom_level)), tsize)
					RenderingServer.canvas_item_add_texture_rect_region(layer, tdst, map.atlas_tex.get_rid(), OBJ_RECTS[5])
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
				var wmask := _wall_mask_from_grid(chunk_grid, min_cx, max_cx, min_cy, max_cy, grid_w, tx, ty)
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
					RenderingServer.canvas_item_add_texture_rect_region(layer, dst, map.atlas_tex.get_rid(), OBJ_RECTS[3])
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
		var ov_buildings := _collect_visible_roof_buildings(map, min_cx, max_cx, min_cy, max_cy, floor_id, vis_ov)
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


static func draw_iso_actor_entry(map: Node2D, entry: Dictionary) -> void:
	VehicleRenderer.draw_iso_actor_entry(map, entry)


static func draw_flipped_actor_tex(map: Node2D, tex: Texture2D, base_scr: Vector2, flip: bool, modulate: Color = Color.WHITE) -> void:
	VehicleRenderer.draw_flipped_actor_tex(map, tex, base_scr, flip, modulate)


static func draw_iso_colonist(map: Node2D, c_pawn: ColonistPawn) -> void:
	VehicleRenderer.draw_iso_colonist(map, c_pawn)


static func draw_topdown_debug(
	map: Node2D,
	vp: Vector2,
	center_px: Vector2,
	cam_local: Vector2,
	origin_e_m: float,
	origin_n_m: float,
	p_tile: Vector2i
) -> void:
	StrategicMapRenderer.draw_topdown_debug(map, vp, center_px, cam_local, origin_e_m, origin_n_m, p_tile)


static func draw_hud(map: Node2D, vp: Vector2, p_ck: ChunkKey) -> void:
	StrategicMapRenderer.draw_hud(map, vp, p_ck)


static func collect_visible_vehicles(map: Node2D, vis_bounds: Rect2i) -> Array[Dictionary]:
	return VehicleRenderer.collect_visible_vehicles(map, vis_bounds)


static func ensure_national_map_texture(map: Node2D) -> void:
	StrategicMapRenderer.ensure_national_map_texture(map)


static func draw_strategic_national_map(
	map: Node2D,
	vp: Vector2,
	center_px: Vector2,
	cam_local: Vector2,
	origin_e_m: float,
	origin_n_m: float
) -> void:
	StrategicMapRenderer.draw_strategic_national_map(map, vp, center_px, cam_local, origin_e_m, origin_n_m)


static func _modern_item_color(itype: String) -> Color:
	return OverlayRenderer.modern_item_color(itype)


static func _modern_item_short(itype: String) -> String:
	return OverlayRenderer.modern_item_short(itype)


static func draw_fog_of_war_iso(map: Node2D, vis_bounds: Rect2i, cam_local: Vector2, center_px: Vector2, origin_e_m: float, origin_n_m: float) -> void:
	OverlayRenderer.draw_fog_of_war_iso(map, vis_bounds, cam_local, center_px, origin_e_m, origin_n_m)


static func _draw_discovered_poi_badges(map: Node2D, vis_bounds: Rect2i) -> void:
	OverlayRenderer.draw_discovered_poi_badges(map, vis_bounds)


static func _draw_adapted_building_badges(map: Node2D, vis_bounds: Rect2i) -> void:
	OverlayRenderer.draw_adapted_building_badges(map, vis_bounds)


static func _draw_direct_vision_and_noise(map: Node2D, cam_local: Vector2, center_px: Vector2, origin_e_m: float, origin_n_m: float) -> void:
	OverlayRenderer.draw_direct_vision_and_noise(map, cam_local, center_px, origin_e_m, origin_n_m)
