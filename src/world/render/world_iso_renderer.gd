class_name WorldIsoRenderer
extends RefCounted
## Renders the isometric 64x80 pixel-art world, Y-sorted actors/structures, auto roof cutaway,
## top-down debug fallback, night lighting/lamps, and viewport-culled colony overlays.

const SCENERY := preload("res://assets/pixel/tiles/world_scenery.png")
const VehicleRenderer = preload("res://src/world/render/world_vehicle_renderer.gd")
const StrategicMapRenderer = preload("res://src/world/render/world_strategic_map_renderer.gd")
const SCENERY_HEIGHT := 256.0
const CELL_W := 64.0
const CELL_H := 80.0
const DIAMOND_ANCHOR_Y := 64.0
const CACHE_MARGIN_PX := 240.0
const TREE_ATLAS_SCALE := 1.52
const TREE_SCENERY_SCALE := 1.40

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
]

const OBJ_RECTS: Array[Rect2] = [
	Rect2(0.0, 80.0, 64.0, 80.0),   # 0: WALL
	Rect2(64.0, 80.0, 64.0, 80.0),  # 1: DOOR_CLOSED
	Rect2(128.0, 80.0, 64.0, 80.0), # 2: DOOR_OPEN
	Rect2(192.0, 80.0, 64.0, 80.0), # 3: CRATE
	Rect2(256.0, 80.0, 64.0, 80.0), # 4: ROOF
	Rect2(320.0, 80.0, 64.0, 80.0), # 5: TREE
]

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
	draw_hud(map, vp, p_ck)
	map.colony_hud.draw_colonist_bar(map, map.font, vp, map.colonists, map.sim_time_scale, map.tactical_paused, map.player_textures)
	map.colony_hud.draw_resource_ledger(map, map.font, map.sim.get_colony_resource_ledger(map.zones), map.scheduler.get_pending_count(), map.power_mgr)
	map.colony_hud.draw_colonist_needs(map, map.font, vp, map.pawn, map.storyteller.get_time_label(), map.storyteller.colony_wealth, map.raid_alert_timer)
	map.colony_hud.draw_architect_bar(map, map.font, vp, map.colonists, map.colony_alert_active)
	map.colony_hud.draw_station_bills(map, map.font, vp, map.bills, map.sim, map.zones)
	map.colony_hud.draw_factions_panel(map, map.font, vp, map.factions_mgr)


static func draw_world(map: Node2D) -> void:
	var vp := map.get_viewport_rect().size
	var center_px := vp * 0.5
	var cam_local: Vector2 = map.sim.floating_origin.world_to_local_meters(map.camera_focus_world_pos)
	var origin_e_m := float(map.sim.floating_origin.origin_east_mm) / 1000.0
	var origin_n_m := float(map.sim.floating_origin.origin_north_mm) / 1000.0
	var p_tile: Vector2i = map.camera_focus_world_pos.to_tile_coords()
	var p_ck: ChunkKey = map.camera_focus_world_pos.to_chunk_key()

	if map.is_strategic_zoom():
		map.ground_layer.visible = false
		draw_strategic_national_map(map, vp, center_px, cam_local, origin_e_m, origin_n_m)
		_draw_hud_overlay(map, vp, p_ck)
		return

	map.ground_layer.visible = map.isometric_mode
	if not map.isometric_mode:
		map.draw_rect(Rect2(Vector2.ZERO, vp), Color("0d1314"))

	if map.isometric_mode and map.atlas_tex != null:
		draw_isometric_atlas(map, vp, center_px, cam_local, origin_e_m, origin_n_m, p_tile)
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
		var ipos := item["pos"] as WorldPosition
		var iscreen: Vector2 = map._screen_pos(ipos)
		var itype := String(item.get("item_type", "wood"))
		var cid_item := "item_food" if itype == "food" else ("item_scrap" if itype == "scrap" else "item_wood")
		if map.isometric_mode and map.colony_atlas_tex != null and COLONY_RECTS.has(cid_item):
			var iscale := float(map.zoom_level) * 0.80
			var idst := Rect2(iscreen - Vector2(32.0, 62.0) * iscale, Vector2(CELL_W, CELL_H) * iscale)
			map.draw_texture_rect_region(map.colony_atlas_tex, idst, COLONY_RECTS[cid_item])
		else:
			map.draw_circle(iscreen, 4.0 * map.zoom_level, Color("d8a962") if itype == "wood" else (Color("9bb6c9") if itype == "scrap" else Color("9ed47b")))
		map.draw_string(map.font, iscreen + Vector2(6.0, -4.0), "x%d" % int(item.get("count", 1)), HORIZONTAL_ALIGNMENT_LEFT, -1, 10, Color("f4f1de"))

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

	if map.storyteller.is_night():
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
	var kind: int = ColonyInputController.tool_to_buildable_kind(map.placement)
	var lines: Array[String] = []
	var tint := Color("63e0e8")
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
				map.draw_texture_rect_region(map.colony_atlas_tex, Rect2(pos - Vector2(32, 64) * map.zoom_level, Vector2(CELL_W, CELL_H) * map.zoom_level), COLONY_RECTS.get(id, COLONY_RECTS["blueprint_frame"]), Color(color, 0.6))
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
	var origin := Vector2(clampf(mouse.x + 20.0, 16.0, vp.x - width - 16.0), clampf(mouse.y + 22.0, 210.0, vp.y - 210.0))
	map.draw_rect(Rect2(origin, Vector2(width, 56.0)), Color(0.03, 0.06, 0.07, 0.96))
	map.draw_rect(Rect2(origin, Vector2(width, 56.0)), tint, false, 1.0)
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


static func draw_isometric_atlas(
	map: Node2D,
	vp: Vector2,
	center_px: Vector2,
	cam_local: Vector2,
	origin_e_m: float,
	origin_n_m: float,
	_p_tile: Vector2i
) -> void:
	var cache_key := [vp, map.roof_mode, map.camera_rotation,
			map.sim.streamer.load_count, map.sim.streamer.unload_count, map.sim.floating_origin.shift_count,
			map.sim.nav_revision, map.room_detector.revision]
	var zoom_ratio: float = float(map.zoom_level) / maxf(float(map.cached_zoom_level), 0.0001)
	var cached_rot: Vector2 = map._rotate_local(map.cached_camera_local - cam_local)
	var shift: Vector2 = FloatingOrigin.meters_to_iso(cached_rot) * float(map.zoom_level)
	var need_zoom_rebuild: bool = absf(log(maxf(zoom_ratio, 0.0001))) > 0.10 or (not map._zoom_animating and not is_equal_approx(float(map.zoom_level), float(map.cached_zoom_level)))
	if map.terrain_cache_key != cache_key or need_zoom_rebuild or maxf(absf(shift.x), absf(shift.y)) >= CACHE_MARGIN_PX * 0.55:
		map.cached_camera_local = cam_local
		map.cached_zoom_level = map.zoom_level
		zoom_ratio = 1.0
		shift = Vector2.ZERO
		map.terrain_cache_key = cache_key
		cache_iso_terrain(map, vp, center_px, cam_local, origin_e_m, origin_n_m)
	var layer_offset: Vector2 = center_px * (1.0 - zoom_ratio) + shift
	map.ground_layer.scale = Vector2(zoom_ratio, zoom_ratio)
	map.ground_layer.position = layer_offset
	var size_px: Vector2 = Vector2(CELL_W, CELL_H) * float(map.zoom_level)
	var draw_roofs: bool = map.roof_mode != map.RoofMode.HIDE_ALL
	var need_cutaway_check: bool = map.roof_mode == map.RoofMode.AUTO and (not map.active_indoor_buildings.is_empty() or not map.active_indoor_building.is_empty())

	var actors: Array[Dictionary] = []
	var pawn_occluders: Array[Dictionary] = []
	for c_pawn: ColonistPawn in map.colonists:
		if c_pawn.on_expedition:
			continue
		var c_local: Vector2 = map.sim.floating_origin.world_to_local_meters(c_pawn.pos)
		var c_rot: Vector2 = map._rotate_local(c_local)
		var c_d: float = c_rot.x - c_rot.y
		actors.append({"kind": "colonist", "pawn": c_pawn, "d": c_d})
		if not c_pawn.downed:
			var c_scr: Vector2 = map._world_m_to_screen(c_local, cam_local, center_px)
			if c_scr.x >= -96.0 and c_scr.x <= vp.x + 96.0 and c_scr.y >= -96.0 and c_scr.y <= vp.y + 96.0:
				var rx: float = 34.0 * float(map.zoom_level)
				var h_up: float = 44.0 * float(map.zoom_level)
				pawn_occluders.append({
					"d": c_d,
					"rect": Rect2(c_scr.x - rx, c_scr.y - h_up, rx * 2.0, h_up + 10.0 * float(map.zoom_level)),
				})
	if "pending_wanderers" in map:
		for w_pawn: ColonistPawn in map.pending_wanderers:
			var w_local: Vector2 = map.sim.floating_origin.world_to_local_meters(w_pawn.pos)
			var w_rot: Vector2 = map._rotate_local(w_local)
			var w_d: float = w_rot.x - w_rot.y
			actors.append({"kind": "colonist", "pawn": w_pawn, "d": w_d})
			if not w_pawn.downed:
				var w_scr: Vector2 = map._world_m_to_screen(w_local, cam_local, center_px)
				if w_scr.x >= -96.0 and w_scr.x <= vp.x + 96.0 and w_scr.y >= -96.0 and w_scr.y <= vp.y + 96.0:
					var wrx: float = 34.0 * float(map.zoom_level)
					var wh_up: float = 44.0 * float(map.zoom_level)
					pawn_occluders.append({
						"d": w_d,
						"rect": Rect2(w_scr.x - wrx, w_scr.y - wh_up, wrx * 2.0, wh_up + 10.0 * float(map.zoom_level)),
					})
	for surv: Dictionary in map._collect_visible_unrescued_survivors():
		var spos := WorldPosition.from_meters(map.sim.region_id, float(int(surv["tile_x"])) + 0.5, float(int(surv["tile_y"])) + 0.5, int(surv.get("floor_id", 0)))
		var s_local: Vector2 = map.sim.floating_origin.world_to_local_meters(spos)
		var s_rot: Vector2 = map._rotate_local(s_local)
		var s_scr: Vector2 = map._world_m_to_screen(s_local, cam_local, center_px)
		if s_scr.x < -64.0 or s_scr.x > vp.x + 64.0 or s_scr.y < -64.0 or s_scr.y > vp.y + 80.0:
			continue
		actors.append({"kind": "survivor", "surv": surv, "scr": s_scr, "d": s_rot.x - s_rot.y})
	for zi in map.zombie_mgr.zombies.size():
		var z: Dictionary = map.zombie_mgr.zombies[zi]
		var zpos := z["pos"] as WorldPosition
		var z_local: Vector2 = map.sim.floating_origin.world_to_local_meters(zpos)
		var z_rot: Vector2 = map._rotate_local(z_local)
		var z_scr: Vector2 = map._world_m_to_screen(z_local, cam_local, center_px)
		if z_scr.x < -64.0 or z_scr.x > vp.x + 64.0 or z_scr.y < -64.0 or z_scr.y > vp.y + 80.0:
			continue
		actors.append({
			"kind": "zombie",
			"d": z_rot.x - z_rot.y,
			"scr": z_scr,
			"z": z,
			"idx": zi,
		})
	var vis_bounds := compute_visible_tile_bounds(map, vp)
	for veh: Dictionary in collect_visible_vehicles(map, vis_bounds):
		var wm: Vector2 = veh["world_m"]
		var v_local := Vector2(wm.x - origin_e_m, wm.y - origin_n_m)
		var v_rot: Vector2 = map._rotate_local(v_local)
		var v_scr: Vector2 = map._world_m_to_screen(v_local, cam_local, center_px)
		if v_scr.x < -96.0 or v_scr.x > vp.x + 96.0 or v_scr.y < -96.0 or v_scr.y > vp.y + 96.0:
			continue
		actors.append({
			"kind": "vehicle",
			"d": v_rot.x - v_rot.y,
			"scr": v_scr,
			"tex_id": String(veh["tex_id"]),
			"flip": bool(veh["flip"]),
		})
	actors.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return float(a["d"]) < float(b["d"]))

	var a_idx := 0
	var occ_draws := 0
	var obj_count: int = map.obj_pos.size()
	for i in obj_count:
		var od := float(map.obj_d[i])
		while a_idx < actors.size() and od > float(actors[a_idx]["d"]):
			draw_iso_actor_entry(map, actors[a_idx])
			a_idx += 1
		var obj_base: Vector2 = map.obj_pos[i] * zoom_ratio + layer_offset
		var cid_name: String = map.obj_colony_id[i]
		if map.scenery_cells.has(i):
			var cell: Vector3i = map.scenery_cells[i]
			if cell.z >= 4:
				var tree_w := size_px.x * TREE_SCENERY_SCALE
				var tree_h := SCENERY_HEIGHT * float(map.zoom_level) * TREE_SCENERY_SCALE
				var tpos := obj_base + Vector2((size_px.x - tree_w) * 0.5, size_px.y - tree_h + 6.0 * float(map.zoom_level))
				var tdst_s := Rect2(tpos, Vector2(tree_w, tree_h))
				var ta: float = _occluding_alpha(od, tdst_s, pawn_occluders, 0.36)
				if ta < 1.0:
					occ_draws += 1
				map.draw_texture_rect_region(SCENERY, tdst_s, Rect2(cell.z * CELL_W, 0, CELL_W, SCENERY_HEIGHT), Color(1.0, 1.0, 1.0, ta))
			elif not (need_cutaway_check and map._should_hide_roof_at(cell.x, cell.y)):
				var tall_size := Vector2(size_px.x, SCENERY_HEIGHT * float(map.zoom_level))
				var base: Vector2 = obj_base
				base.y -= 32.0 * map.zoom_level
				var tall_dst := Rect2(base + Vector2(0, size_px.y - tall_size.y), tall_size)
				var ba: float = _occluding_alpha(od, tall_dst, pawn_occluders, 0.24)
				if ba < 1.0:
					occ_draws += 1
				map.draw_texture_rect_region(SCENERY, tall_dst, Rect2(cell.z * CELL_W, 0, CELL_W, SCENERY_HEIGHT), Color(1.0, 1.0, 1.0, ba))
			continue
		if cid_name != "" and map.colony_atlas_tex != null and COLONY_RECTS.has(cid_name):
			var cdst := Rect2(obj_base, size_px)
			var ca := 1.0
			if cid_name == "wood_wall" or cid_name == "metal_wall" or cid_name == "wood_door_closed" or cid_name == "wood_door_open":
				ca = _occluding_alpha(od, cdst, pawn_occluders, 0.28)
				if ca < 1.0:
					occ_draws += 1
			map.draw_texture_rect_region(map.colony_atlas_tex, cdst, COLONY_RECTS[cid_name], Color(1.0, 1.0, 1.0, ca))
		else:
			var col_i: int = map.obj_col_idx[i]
			if col_i == 5:
				var tsize := size_px * TREE_ATLAS_SCALE
				var tdst := Rect2(obj_base + Vector2((size_px.x - tsize.x) * 0.5, size_px.y - tsize.y + 8.0 * float(map.zoom_level)), tsize)
				var ta2: float = _occluding_alpha(od, tdst, pawn_occluders, 0.36)
				if ta2 < 1.0:
					occ_draws += 1
				map.draw_texture_rect_region(map.atlas_tex, tdst, OBJ_RECTS[5], Color(1.0, 1.0, 1.0, ta2))
			else:
				var odst := Rect2(obj_base, size_px)
				var oa := 1.0
				if col_i == 0 or col_i == 1 or col_i == 2:
					oa = _occluding_alpha(od, odst, pawn_occluders, 0.28)
					if oa < 1.0:
						occ_draws += 1
				map.draw_texture_rect_region(map.atlas_tex, odst, OBJ_RECTS[col_i], Color(1.0, 1.0, 1.0, oa))

	while a_idx < actors.size():
		draw_iso_actor_entry(map, actors[a_idx])
		a_idx += 1

	if draw_roofs:
		var roof_rect := OBJ_RECTS[4]
		for i in map.roof_pos.size():
			if need_cutaway_check and map._should_hide_roof_at(map.roof_tx[i], map.roof_ty[i]):
				continue
			var rdst := Rect2(map.roof_pos[i] * zoom_ratio + layer_offset, size_px)
			var rd := float(map.roof_d[i]) if i < map.roof_d.size() else 999999.0
			var ra: float = _occluding_alpha(rd, rdst, pawn_occluders, 0.22)
			if ra < 1.0:
				occ_draws += 1
			map.draw_texture_rect_region(map.atlas_tex, rdst, roof_rect, Color(1.0, 1.0, 1.0, ra))
	map.last_occluding_draw_count = occ_draws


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
		if bool(meta.get("inferred_levels", true)) and min_dim >= 4.0 and max_dim >= 5.0:
			var h_b := absi(roundi(rect.position.x) * 31 + roundi(rect.position.y) * 17)
			levels = clampi(floori(min_dim / 6.0) + 1 + (h_b % 2), 2, 5)
		if levels >= 2:
			result.append({"bounds": rect, "levels": clampi(levels, 2, 5)})
	return result


static func cache_iso_terrain(
	map: Node2D,
	vp: Vector2,
	center_px: Vector2,
	cam_local: Vector2,
	origin_e_m: float,
	origin_n_m: float
) -> void:
	var layer: RID = map.ground_layer.get_canvas_item()
	RenderingServer.canvas_item_clear(layer)
	RenderingServer.canvas_item_add_rect(layer, Rect2(Vector2.ZERO, vp).grow(CACHE_MARGIN_PX), Color("0d1314"))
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

	var min_d := floori((-base_y - step_y - CACHE_MARGIN_PX) / step_y) - 1
	var max_d := ceili((vp.y - base_y + SCENERY_HEIGHT * map.zoom_level + CACHE_MARGIN_PX) / step_y) + 1
	var min_s := floori((-base_x - size_w - CACHE_MARGIN_PX) / step_x) - 1
	var max_s := ceili((vp.x - base_x + CACHE_MARGIN_PX) / step_x) + 1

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

	map.scenery_cells.clear()
	map.obj_pos.clear()
	map.obj_col_idx.clear()
	map.obj_d.clear()
	map.obj_colony_id.clear()
	map.roof_pos.clear()
	map.roof_tx.clear()
	map.roof_ty.clear()
	map.roof_d.clear()
	var draw_roofs: bool = map.roof_mode != map.RoofMode.HIDE_ALL
	var floor_id: int = map.sim.player_pos.floor_id

	var buildings_by_chunk: Dictionary = {}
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
			var bytes := chunk_grid[(cy - min_cy) * grid_w + (cx - min_cx)]
			if bytes.is_empty():
				continue
			var t: int = bytes[((ty & 63) << 6) | (tx & 63)]
			var scr_x := base_x + float(s) * step_x
			var dst := Rect2(Vector2(scr_x, scr_y), size_px)
			var st: Dictionary = map.sim.streamer.get_placed_structure(map.sim.region_id, tx, ty, floor_id)
			var sid := String(st.get("id", ""))

			var g_idx := 8
			if sid != "":
				g_idx = 0
				if sid == "wood_floor":
					RenderingServer.canvas_item_add_texture_rect_region(layer, dst, map.colony_atlas_tex.get_rid(), COLONY_RECTS["wood_floor"])
				elif sid == "wood_door":
					var d_id := "wood_door_open" if t == ChunkData.TileType.DOOR_OPEN else "wood_door_closed"
					map.obj_pos.append(dst.position)
					map.obj_col_idx.append(0)
					map.obj_d.append(d)
					map.obj_colony_id.append(d_id)
				elif COLONY_RECTS.has(sid):
					map.obj_pos.append(dst.position)
					map.obj_col_idx.append(0)
					map.obj_d.append(d)
					map.obj_colony_id.append(sid)
				if sid != "wood_floor":
					RenderingServer.canvas_item_add_texture_rect_region(layer, dst, map.atlas_tex.get_rid(), GROUND_RECTS[g_idx])
				if draw_roofs and (t == ChunkData.TileType.FLOOR or t == ChunkData.TileType.CRATE or map.room_detector.has_roof_at(Vector2i(tx, ty))):
					map.roof_pos.append(dst.position)
					map.roof_tx.append(tx)
					map.roof_ty.append(ty)
					map.roof_d.append(d)
				continue

			var upper_column := -1
			if draw_roofs and t in [ChunkData.TileType.FLOOR, ChunkData.TileType.WALL, ChunkData.TileType.DOOR_CLOSED, ChunkData.TileType.DOOR_OPEN, ChunkData.TileType.CRATE]:
				var chunk_xy := Vector2i(tx >> 6, ty >> 6)
				if not buildings_by_chunk.has(chunk_xy):
					var chunk: ChunkData = map.sim.streamer.get_chunk(map.sim.region_id, chunk_xy.x, chunk_xy.y, floor_id)
					buildings_by_chunk[chunk_xy] = tall_buildings(chunk)
				for building: Dictionary in buildings_by_chunk[chunk_xy]:
					if not (building["bounds"] as Rect2).has_point(Vector2(tx + 0.5, ty + 0.5)):
						continue
					upper_column = int(building["levels"]) - 2
					break
			match t:
				ChunkData.TileType.GRASS:
					g_idx = map._tile_hash(tx, ty) % 4
					if map._has_tree_prop(tx, ty, t) and not map.sim.streamer.is_tree_cleared(map.sim.region_id, tx, ty, floor_id):
						map.obj_pos.append(dst.position)
						var species: int = (map._tile_hash(tx, ty) >> 8) % 3
						if species > 0:
							map.scenery_cells[map.obj_pos.size() - 1] = Vector3i(tx, ty, 3 + species)
						map.obj_col_idx.append(5)
						map.obj_d.append(d)
						map.obj_colony_id.append("")
				ChunkData.TileType.ROAD:
					g_idx = 5 if (map._tile_hash(tx, ty) % 7 == 0) else 4
				ChunkData.TileType.WATER:
					g_idx = 6
				ChunkData.TileType.BRIDGE:
					g_idx = 7
				ChunkData.TileType.WALL:
					map.obj_pos.append(dst.position)
					map.obj_col_idx.append(0)
					map.obj_d.append(d)
					map.obj_colony_id.append("")
				ChunkData.TileType.DOOR_CLOSED:
					map.obj_pos.append(dst.position)
					map.obj_col_idx.append(1)
					map.obj_d.append(d)
					map.obj_colony_id.append("")
				ChunkData.TileType.DOOR_OPEN:
					map.obj_pos.append(dst.position)
					map.obj_col_idx.append(2)
					map.obj_d.append(d)
					map.obj_colony_id.append("")
				ChunkData.TileType.CRATE:
					map.obj_pos.append(dst.position)
					map.obj_col_idx.append(3)
					map.obj_d.append(d)
					map.obj_colony_id.append("")
					if draw_roofs and upper_column < 0:
						map.roof_pos.append(dst.position)
						map.roof_tx.append(tx)
						map.roof_ty.append(ty)
						map.roof_d.append(d)
				ChunkData.TileType.FLOOR:
					if draw_roofs and upper_column < 0:
						map.roof_pos.append(dst.position)
						map.roof_tx.append(tx)
						map.roof_ty.append(ty)
						map.roof_d.append(d)

			if upper_column >= 0:
				map.scenery_cells[map.obj_pos.size()] = Vector3i(tx, ty, upper_column)
				map.obj_pos.append(dst.position)
				map.obj_col_idx.append(0)
				map.obj_d.append(d)
				map.obj_colony_id.append("")
			var local_idx := ((ty & 63) << 6) | (tx & 63)
			var cid_key := "%s:%d:%d:%d" % [map.sim.region_id, tx >> 6, ty >> 6, floor_id]
			var has_floor_override := (map.sim.streamer.tile_overrides.get(cid_key, {}) as Dictionary).has(local_idx)
			if t == ChunkData.TileType.FLOOR and map.colony_atlas_tex != null and has_floor_override:
				RenderingServer.canvas_item_add_texture_rect_region(layer, dst, map.colony_atlas_tex.get_rid(), COLONY_RECTS["wood_floor"])
			else:
				RenderingServer.canvas_item_add_texture_rect_region(layer, dst, map.atlas_tex.get_rid(), GROUND_RECTS[g_idx])
			if draw_roofs and t != ChunkData.TileType.FLOOR and t != ChunkData.TileType.CRATE and map.room_detector.has_roof_at(Vector2i(tx, ty)):
				map.roof_pos.append(dst.position)
				map.roof_tx.append(tx)
				map.roof_ty.append(ty)
				map.roof_d.append(d)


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
