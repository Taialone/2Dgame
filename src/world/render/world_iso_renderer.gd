class_name WorldIsoRenderer
extends RefCounted
## Coordinates isometric 64x80 world rendering, Y-sorted actors, roofs, and overlays.

const IsoConst = preload("res://src/world/render/world_iso_constants.gd")
const SM_PROP_TEXTURES := {
	"sm_shelf_food": preload("res://assets/pixel/props/supermarket/sm_shelf_food.png"),
	"sm_shelf_supplies": preload("res://assets/pixel/props/supermarket/sm_shelf_supplies.png"),
	"sm_fridge": preload("res://assets/pixel/props/supermarket/sm_fridge.png"),
	"sm_checkout": preload("res://assets/pixel/props/supermarket/sm_checkout.png"),
	"sm_cart": preload("res://assets/pixel/props/supermarket/sm_cart.png"),
	"sm_crate_pallet": preload("res://assets/pixel/props/supermarket/sm_crate_pallet.png"),
}
const ChunkBaker = preload("res://src/world/render/world_chunk_baker.gd")
const RoofRenderer = preload("res://src/world/render/world_roof_renderer.gd")
const TerrainCache = preload("res://src/world/render/world_terrain_cache.gd")
const VehicleRenderer = preload("res://src/world/render/world_vehicle_renderer.gd")
const StrategicMapRenderer = preload("res://src/world/render/world_strategic_map_renderer.gd")
const Exploration = preload("res://src/colony/director/colony_exploration.gd")
const BuildingRenderer = preload("res://src/world/render/world_building_renderer.gd")
const OverlayRenderer = preload("res://src/world/render/world_overlay_renderer.gd")

const SCENERY := IsoConst.SCENERY
const CELL_W := IsoConst.CELL_W
const CELL_H := IsoConst.CELL_H
const DIAMOND_ANCHOR_Y := IsoConst.DIAMOND_ANCHOR_Y
const CACHE_MARGIN_PX := IsoConst.CACHE_MARGIN_PX
const GROUND_RECTS := IsoConst.GROUND_RECTS
const OBJ_RECTS := IsoConst.OBJ_RECTS
const COLONY_RECTS := IsoConst.COLONY_RECTS
const TOPDOWN_COLORS := IsoConst.TOPDOWN_COLORS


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

	var in_isolated_interior: bool = bool(iso_roof_ctx.get("in_supermarket_interior", false))
	if not in_isolated_interior and not map.last_inspection.is_empty():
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
		if in_isolated_interior:
			break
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
		if in_isolated_interior:
			break
		if not bool(crop.get("planted", false)):
			continue
		var ctile := crop["tile"] as Vector2i
		if not vis_bounds.has_point(ctile):
			continue
		var g := float(crop.get("growth", 0.0))
		var cid_crop := "crop_2" if g >= 1.0 else ("crop_1" if g >= 0.45 else "crop_0")
		var cpos := WorldPosition.from_meters(map.sim.region_id, float(ctile.x) + 0.5, float(ctile.y) + 0.5, int(crop.get("floor_id", 0)))
		var cscr: Vector2 = map._screen_pos(cpos)
		if map.isometric_mode and map.colony_atlas_tex != null and IsoConst.COLONY_RECTS.has(cid_crop):
			var cdst := Rect2(cscr - Vector2(32.0, 64.0) * map.zoom_level, Vector2(IsoConst.CELL_W, IsoConst.CELL_H) * map.zoom_level)
			map.draw_texture_rect_region(map.colony_atlas_tex, cdst, IsoConst.COLONY_RECTS[cid_crop])
		else:
			map.draw_circle(cscr, 4.0 * map.zoom_level, Color("a2df54") if g >= 1.0 else Color("58b86a"))

	for st: Dictionary in map.sim.streamer.placed_structures.values():
		if in_isolated_interior and int(st.get("floor_id", 0)) != 1:
			continue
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
		if in_isolated_interior and int((item["pos"] as WorldPosition).floor_id) != 1:
			continue
		var itile := Vector2i(int(item["tile_x"]), int(item["tile_y"]))
		if not vis_bounds.has_point(itile):
			continue
		if map.exploration != null and map.exploration.enabled and map.exploration.get_tile_fog_state(itile) == Exploration.FogState.UNEXPLORED:
			continue
		var ipos := item["pos"] as WorldPosition
		var iscreen: Vector2 = map._screen_pos(ipos)
		var itype := String(item.get("item_type", "wood"))
		var cid_item := "item_food" if (itype == "food" or itype == "meal") else ("item_scrap" if (itype == "scrap" or itype == "components" or itype == "ammo") else "item_wood")
		if map.isometric_mode and map.colony_atlas_tex != null and IsoConst.COLONY_RECTS.has(cid_item) and (itype in ["wood", "scrap", "food"]):
			var iscale := float(map.zoom_level) * 0.80
			var idst := Rect2(iscreen - Vector2(32.0, 62.0) * iscale, Vector2(IsoConst.CELL_W, IsoConst.CELL_H) * iscale)
			map.draw_texture_rect_region(map.colony_atlas_tex, idst, IsoConst.COLONY_RECTS[cid_item])
		else:
			var item_col: Color = _modern_item_color(itype)
			map.draw_circle(iscreen, 5.0 * map.zoom_level, Color(0.06, 0.08, 0.10, 0.9))
			map.draw_circle(iscreen, 4.0 * map.zoom_level, item_col)
		var short_lbl: String = _modern_item_short(itype)
		var cnt_txt: String = ("%s x%d" % [short_lbl, int(item.get("count", 1))]) if short_lbl != "" else ("x%d" % int(item.get("count", 1)))
		map.draw_string(map.font, iscreen + Vector2(6.0, -4.0), cnt_txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 10, Color("f4f1de"))

	for bp: Dictionary in map.blueprints.blueprints.values():
		if in_isolated_interior:
			break
		var btile := bp["tile"] as Vector2i
		if not vis_bounds.has_point(btile):
			continue
		var ready := BlueprintManager.is_materials_ready(bp)
		map._draw_designation(btile, Color(0.32, 0.86, 1.0, 0.50) if ready else Color(0.25, 0.70, 1.0, 0.35))
		if map.isometric_mode and map.colony_atlas_tex != null:
			var bscr: Vector2 = map._screen_pos(bp["pos"] as WorldPosition)
			var bdst := Rect2(bscr - Vector2(32.0, 64.0) * map.zoom_level, Vector2(IsoConst.CELL_W, IsoConst.CELL_H) * map.zoom_level)
			map.draw_texture_rect_region(map.colony_atlas_tex, bdst, IsoConst.COLONY_RECTS["blueprint_frame"], Color(0.55, 0.90, 1.0, 0.85), false)
			var bid := String(bp.get("id", ""))
			if IsoConst.COLONY_RECTS.has(bid):
				map.draw_texture_rect_region(map.colony_atlas_tex, bdst, IsoConst.COLONY_RECTS[bid], Color(0.45, 0.82, 1.0, 0.45), false)
			var total_w := maxf(0.1, float(bp.get("work_total_sec", 1.0)))
			var progress := clampf(1.0 - float(bp.get("work_left_sec", total_w)) / total_w, 0.0, 1.0)
			if progress > 0.01:
				var bw: float = 26.0 * float(map.zoom_level)
				map.draw_rect(Rect2(bscr.x - bw * 0.5, bscr.y - 36.0 * float(map.zoom_level), bw, 3.0 * float(map.zoom_level)), Color(0.08, 0.1, 0.12, 0.85))
				map.draw_rect(Rect2(bscr.x - bw * 0.5, bscr.y - 36.0 * float(map.zoom_level), bw * progress, 3.0 * float(map.zoom_level)), Color("63e0e8"))

	for ticket: JobTicket in map.scheduler.tickets:
		if in_isolated_interior and int(ticket.target_pos.floor_id) != 1:
			continue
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
		var roof_occ := RoofRenderer.draw_unified_roofs_detail(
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
		if map.has_meta("_occluded_pawns"):
			for occ_cp_raw: Variant in (map.get_meta("_occluded_pawns") as Array):
				VehicleRenderer.draw_iso_colonist_silhouette(map, occ_cp_raw as ColonistPawn)
	_draw_discovered_poi_badges(map, vis_bounds)
	_draw_adapted_building_badges(map, vis_bounds)
	_draw_direct_vision_and_noise(map, cam_local, center_px, origin_e_m, origin_n_m)

	if map.storyteller.is_night() and not bool(iso_roof_ctx.get("in_supermarket_interior", false)):
		map.draw_rect(Rect2(Vector2.ZERO, vp), Color(0.03, 0.06, 0.16, 0.28))
	for tracer: Dictionary in map.combat_tracers:
		var from_px: Vector2 = map._screen_pos(tracer["from"] as WorldPosition) - Vector2(0.0, 16.0 * map.zoom_level)
		var to_px: Vector2 = map._screen_pos(tracer["to"] as WorldPosition) - Vector2(0.0, 16.0 * map.zoom_level)
		if bool(tracer.get("melee", false)):
			var ang := (to_px - from_px).angle()
			var r_arc := clampf(from_px.distance_to(to_px) * 0.75, 16.0 * map.zoom_level, 34.0 * map.zoom_level)
			var alpha := clampf(float(tracer.get("ttl", 0.16)) / 0.16, 0.0, 1.0)
			map.draw_arc(from_px, r_arc, ang - 0.85, ang + 0.85, 10, Color(0.96, 0.90, 0.72, 0.85 * alpha), 3.0 * map.zoom_level)
			map.draw_circle(to_px, 4.5 * map.zoom_level * alpha, Color(1.0, 0.65, 0.35, 0.75 * alpha))
		else:
			map.draw_line(from_px, to_px, Color("f5d27a"), 2.2)
	OverlayRenderer.draw_orders_and_build_cursor(map, vp)
	if map.selecting and map.placement == "":
		map.draw_rect(Rect2(map.select_start, map.select_end - map.select_start).abs(), Color.AQUAMARINE, false)
	_draw_hud_overlay(map, vp, p_ck)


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
		var rot_mismatch := int(entry.get("rot", -1)) != rot
		if entry.is_empty() or rot_mismatch or int(entry.get("rev", -1)) != map.chunk_cache_rev:
			if can_defer_bake and not rot_mismatch and baked_this_frame >= 1 and (Time.get_ticks_usec() - bake_t0) >= 6000:
				map.queue_redraw()
				if entry.is_empty():
					continue
			else:
				entry = ChunkBaker.bake_chunk_gpu_cache(map, ch, rot, map.chunk_cache_rev)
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

	var size_px: Vector2 = Vector2(IsoConst.CELL_W, IsoConst.CELL_H) * zoom
	var draw_roofs: bool = (not in_supermarket_interior) and (map.roof_mode != map.RoofMode.HIDE_ALL)
	var need_cutaway_check: bool = map.roof_mode == map.RoofMode.AUTO and (not map.active_indoor_buildings.is_empty() or not map.active_indoor_building.is_empty())

	if in_supermarket_interior:
		map.draw_rect(Rect2(Vector2.ZERO, vp), Color("080b0e"))
		RoofRenderer.draw_supermarket_isolated_interior(map, indoor_rect, cam_local, center_px, origin_e_m, origin_n_m, rot, zoom, floor_id, "vn")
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
							map.draw_texture_rect_region(map.atlas_tex, Rect2(wpos - Vector2(32.0, IsoConst.DIAMOND_ANCHOR_Y) * zoom, size_px), IsoConst.GROUND_RECTS[9], Color(1.0, 1.0, 1.0, 0.55))

	var expl: Exploration = map.exploration if ("exploration" in map) else null
	var sm_bld_overlays: Array[Dictionary] = []
	if not in_supermarket_interior:
		sm_bld_overlays = RoofRenderer.draw_supermarket_exterior_campuses(map, visible_entries, expl, cam_local, center_px, origin_e_m, origin_n_m, rot, zoom)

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
	if in_supermarket_interior and ("supermarket_interior" in map):
		for pr_var: Variant in map.supermarket_interior.get("props", []):
			var pr: Dictionary = pr_var as Dictionary
			var ptile := pr.get("tile", Vector2i.ZERO) as Vector2i
			var ptex := SM_PROP_TEXTURES.get(String(pr.get("prop_id", "")), null) as Texture2D
			if ptex == null:
				continue
			var cm := pr.get("center_m", Vector2(float(ptile.x) + 0.5, float(ptile.y) + 0.5)) as Vector2
			var p_local := Vector2(cm.x - origin_e_m, cm.y - origin_n_m)
			var p_rot: Vector2 = map._rotate_local(p_local)
			var p_scr: Vector2 = map._world_m_to_screen(p_local, cam_local, center_px)
			actors.append({
				"kind": "sm_prop",
				"tex": ptex,
				"scr": p_scr,
				"scale": float(pr.get("scale", 1.0)),
				"foot_drop": float(pr.get("foot_drop", 14.0)),
				"flip": bool(pr.get("flip", false)),
				"d": p_rot.x - p_rot.y,
				"rot_m": p_rot,
			})
	for zi in map.zombie_mgr.zombies.size():
		var z: Dictionary = map.zombie_mgr.zombies[zi]
		var zpos := z["pos"] as WorldPosition
		if in_supermarket_interior:
			if zpos.floor_id != floor_id or not bool(z.get("is_boss", false)):
				continue
			if String(z.get("boss_id", "")) != String(map.supermarket_interior.get("entity_id", "")):
				continue
		else:
			if zpos.floor_id != floor_id:
				continue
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

	if in_supermarket_interior:
		RoofRenderer.draw_supermarket_front_cutaway_walls(map, indoor_rect, cam_local, center_px, origin_e_m, origin_n_m, zoom, floor_id)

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
					var o_rect := Rect2(o_scr - Vector2(32.0, IsoConst.DIAMOND_ANCHOR_Y) * zoom, size_px)
					if not prect.intersects(o_rect):
						continue
					drawn_occ[ot] = true
					occ_draws += 1
					var okind := String(o_info.get("kind", ""))
					if okind == "wall":
						BuildingRenderer.draw_connected_wall_tile(map, false, map, ot.x, ot.y, String(o_info["sid"]), int(o_info["mask"]), cam_local, center_px, origin_e_m, origin_n_m, zoom, 0.28)
					elif okind == "door":
						BuildingRenderer.draw_connected_door_tile(map, false, map, ot.x, ot.y, bool(o_info["open"]), String(o_info["sid"]), int(o_info["mask"]), cam_local, center_px, origin_e_m, origin_n_m, zoom, 0.28)
					elif okind == "tree_evergreen":
						var eg_tex := IsoConst.get_evergreen_tree_tex()
						if eg_tex != null:
							var scale_var := float(o_info.get("scale", 1.0))
							var tw := 96.0 * zoom * scale_var
							var th := 169.0 * zoom * scale_var
							var tdst_e := Rect2(o_rect.position + Vector2((size_px.x - tw) * 0.5, (IsoConst.DIAMOND_ANCHOR_Y + 6.0) * zoom - th), Vector2(tw, th))
							map.draw_texture_rect(eg_tex, tdst_e, false, Color(1.0, 1.0, 1.0, 0.36))
					elif okind == "tree_scenery":
						var tree_w := size_px.x * IsoConst.TREE_SCENERY_SCALE
						var tree_h := IsoConst.SCENERY_HEIGHT * zoom * IsoConst.TREE_SCENERY_SCALE
						var tdst_s := Rect2(o_rect.position + Vector2((size_px.x - tree_w) * 0.5, size_px.y - tree_h), Vector2(tree_w, tree_h))
						map.draw_texture_rect_region(IsoConst.SCENERY, tdst_s, Rect2(int(o_info["species"]) * IsoConst.CELL_W, 0, IsoConst.CELL_W, IsoConst.SCENERY_HEIGHT), Color(1.0, 1.0, 1.0, 0.36))
					elif okind == "tree_atlas":
						var tsize := size_px * IsoConst.TREE_ATLAS_SCALE
						var tdst := Rect2(o_rect.position + Vector2((size_px.x - tsize.x) * 0.5, size_px.y - tsize.y), tsize)
						map.draw_texture_rect_region(map.atlas_tex, tdst, IsoConst.OBJ_RECTS[5], Color(1.0, 1.0, 1.0, 0.36))

	map.last_occluding_draw_count = occ_draws
	return {
		"occ_draws": occ_draws,
		"draw_roofs": draw_roofs,
		"in_supermarket_interior": in_supermarket_interior,
		"need_cutaway_check": need_cutaway_check,
		"pawn_occluders": pawn_occluders,
		"visible_entries": visible_entries,
	}


static func build_chunk_tiles_grid(map: Node2D, min_cx: int, max_cx: int, min_cy: int, max_cy: int) -> Array[PackedByteArray]:
	return ChunkBaker.build_chunk_tiles_grid(map, min_cx, max_cx, min_cy, max_cy)


static func tall_buildings(chunk: ChunkData) -> Array[Dictionary]:
	return ChunkBaker.tall_buildings(chunk)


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
