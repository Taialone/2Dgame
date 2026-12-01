class_name WorldOverlayRenderer
extends RefCounted
## Renders HUD overlays, Fog of War, POI/Adapted Building badges, Direct Control
## vision cone, noise ripples, Zomboid-style Container Inspector, and Colony Progression.

const BuildingRenderer = preload("res://src/world/render/world_building_renderer.gd")
const Templates = preload("res://src/colony/building/building_templates.gd")
const IsoConst = preload("res://src/world/render/world_iso_constants.gd")
const StrategicMapRenderer = preload("res://src/world/render/world_strategic_map_renderer.gd")
const Exploration = preload("res://src/colony/director/colony_exploration.gd")
const ContainerUI = preload("res://src/colony/loot/container_inspector.gd")


static func draw_hud_overlay(map: Node2D, vp: Vector2, p_ck: ChunkKey) -> void:
	StrategicMapRenderer.draw_hud(map, vp, p_ck)
	map.colony_hud.draw_colonist_bar(map, map.font, vp, map.colonists, map.sim_time_scale, map.tactical_paused, map.player_textures)
	map.colony_hud.draw_resource_ledger(map, map.font, map.sim.get_colony_resource_ledger(map.zones), map.scheduler.get_pending_count(), map.power_mgr)
	map.colony_hud.draw_colonist_needs(map, map.font, vp, map.pawn, map.storyteller.get_time_label(), map.storyteller.colony_wealth, map.raid_alert_timer)
	map.colony_hud.draw_architect_bar(map, map.font, vp, map.colonists, map.colony_alert_active, map.commander_mode)
	map.colony_hud.draw_station_bills(map, map.font, vp, map.bills, map.sim, map.zones)
	map.colony_hud.draw_factions_panel(map, map.font, vp, map.factions_mgr, map.exploration)
	map.colony_hud.draw_tech_panel(map, map.font, vp, map.power_mgr, map.colonists)
	map.colony_hud.draw_join_request_notification(map, map.font, vp, map.pending_wanderers, map.colonists)
	if "progression" in map and map.progression != null:
		map.progression.draw_tracker(map, map.font, vp)
	ContainerUI.draw_container_panel(map, map.font, vp)
	map.minimap.draw(map, map.font, vp)


static func modern_item_color(itype: String) -> Color:
	match itype:
		"wood":
			return Color("d8a962")
		"scrap":
			return Color("9bb6c9")
		"components":
			return Color("63e0e8")
		"fuel":
			return Color("f29d4b")
		"ammo":
			return Color("f0c674")
		"medkit":
			return Color("e87474")
		"cloth":
			return Color("d4b8e8")
		"food", "meal":
			return Color("9ed47b")
		"area_map":
			return Color("ffe066")
		_:
			return Color("c7dec5")


static func modern_item_short(itype: String) -> String:
	match itype:
		"components":
			return "Comp"
		"fuel":
			return "Fuel"
		"cloth":
			return "Cloth"
		"ammo":
			return "Ammo"
		"medkit":
			return "Med"
		"meal":
			return "Meal"
		"area_map":
			return "Map"
		"wood", "scrap", "food":
			return ""
		_:
			return itype.left(5).capitalize()


static func draw_fog_of_war_iso(
	map: Node2D,
	vis_bounds: Rect2i,
	cam_local: Vector2,
	center_px: Vector2,
	origin_e_m: float,
	origin_n_m: float
) -> void:
	var expl: Exploration = map.exploration if ("exploration" in map) else null
	if expl == null or not expl.enabled:
		return
	var cs: int = Exploration.CELL_M
	var raw_min_cx: int = floori(float(vis_bounds.position.x) / float(cs)) - 1
	var raw_max_cx: int = ceili(float(vis_bounds.end.x) / float(cs)) + 1
	var raw_min_cy: int = floori(float(vis_bounds.position.y) / float(cs)) - 1
	var raw_max_cy: int = ceili(float(vis_bounds.end.y) / float(cs)) + 1
	var min_cx: int = floori(float(raw_min_cx) / 8.0) * 8
	var max_cx: int = ceili(float(raw_max_cx) / 8.0) * 8
	var min_cy: int = floori(float(raw_min_cy) / 8.0) * 8
	var max_cy: int = ceili(float(raw_max_cy) / 8.0) * 8
	var rot: int = int(map.camera_rotation) & 3
	var sig: Array = [rot, origin_e_m, origin_n_m, expl.fog_revision, min_cx, max_cx, min_cy, max_cy]
	if sig != map._fog_cache_sig:
		var fog_batch := BuildingRenderer.new_batch()
		for cy in range(min_cy, max_cy + 1):
			var ty0: int = cy * cs
			var cx := min_cx
			while cx <= max_cx:
				var cell := Vector2i(cx, cy)
				if expl.visible_cells.has(cell):
					cx += 1
					continue
				var is_expl: bool = expl.explored_cells.has(cell)
				var run_end := cx + 1
				while run_end <= max_cx:
					var ncell := Vector2i(run_end, cy)
					if expl.visible_cells.has(ncell) or expl.explored_cells.has(ncell) != is_expl:
						break
					run_end += 1
				var col := Color(0.03, 0.06, 0.09, 0.40) if is_expl else Color(0.02, 0.03, 0.05, 0.86)
				var tx0: int = cx * cs
				var tx1: int = run_end * cs
				var p0: Vector2 = BuildingRenderer.proj_canon(float(tx0) - origin_e_m, float(ty0) - origin_n_m, rot)
				var p1: Vector2 = BuildingRenderer.proj_canon(float(tx1) - origin_e_m, float(ty0) - origin_n_m, rot)
				var p2: Vector2 = BuildingRenderer.proj_canon(float(tx1) - origin_e_m, float(ty0 + cs) - origin_n_m, rot)
				var p3: Vector2 = BuildingRenderer.proj_canon(float(tx0) - origin_e_m, float(ty0 + cs) - origin_n_m, rot)
				BuildingRenderer._push_quad(fog_batch, p0, p1, p2, p3, col)
				cx = run_end
		map._fog_mesh = BuildingRenderer.build_array_mesh(fog_batch.verts, fog_batch.cols)
		map._fog_cache_sig = sig
	if map._fog_mesh != null:
		var zoom: float = float(map.zoom_level)
		var xform := Transform2D(0.0, Vector2(zoom, zoom), 0.0, center_px - FloatingOrigin.meters_to_iso(map._rotate_local(cam_local)) * zoom)
		RenderingServer.canvas_item_add_mesh(map.get_canvas_item(), map._fog_mesh.get_rid(), xform, Color.WHITE)


static func draw_discovered_poi_badges(map: Node2D, vis_bounds: Rect2i) -> void:
	var expl: Exploration = map.exploration if ("exploration" in map) else null
	if expl == null:
		return
	var badges: Array[Dictionary] = []
	for poi_var: Variant in expl.discovered_pois.values():
		var poi := poi_var as Dictionary
		var ptile: Vector2i = poi.get("tile", Vector2i.ZERO) as Vector2i
		if not vis_bounds.has_point(ptile):
			continue
		var ppos := WorldPosition.from_meters(map.sim.region_id, float(ptile.x) + 0.5, float(ptile.y) + 0.5, int(poi.get("floor_id", 0)))
		var pscr: Vector2 = map._screen_pos(ppos) - Vector2(0.0, 56.0 * float(map.zoom_level))
		var looted := bool(poi.get("looted", false))
		var role := String(poi.get("poi_role", "residential"))
		var tag := Exploration.get_poi_short_tag(role)
		var col := Color("768684") if looted else Exploration.get_poi_color(role)
		var lbl := "[%s%s]" % [tag, " OK" if looted else ""]
		badges.append({"scr": pscr, "rect": Rect2(pscr - Vector2(22.0, 12.0), Vector2(46.0 + (16.0 if looted else 0.0), 15.0)), "lbl": lbl, "col": col})
	for bd: Dictionary in badges:
		map.draw_rect(bd["rect"] as Rect2, Color(0.04, 0.06, 0.08, 0.84))
	for bd: Dictionary in badges:
		map.draw_string(map.font, (bd["scr"] as Vector2) + Vector2(-18.0, 0.0), String(bd["lbl"]), HORIZONTAL_ALIGNMENT_LEFT, -1, 10, bd["col"] as Color)


static func draw_adapted_building_badges(map: Node2D, vis_bounds: Rect2i) -> void:
	if map.sim == null or map.sim.streamer == null or map.sim.streamer.entity_deltas.is_empty():
		return
	var has_adapted := false
	for d_var: Variant in map.sim.streamer.entity_deltas.values():
		if d_var is Dictionary and String((d_var as Dictionary).get("adapted_badge", "")) != "":
			has_adapted = true
			break
	if not has_adapted:
		return
	var floor_id: int = map.sim.player_pos.floor_id if map.sim.player_pos != null else 0
	var min_cx := (vis_bounds.position.x - 4) >> 6
	var max_cx := (vis_bounds.end.x + 4) >> 6
	var min_cy := (vis_bounds.position.y - 4) >> 6
	var max_cy := (vis_bounds.end.y + 4) >> 6
	var drawn: Dictionary = {}
	for cy in range(min_cy, max_cy + 1):
		for cx in range(min_cx, max_cx + 1):
			var chunk: ChunkData = map.sim.streamer.get_chunk(map.sim.region_id, cx, cy, floor_id)
			if chunk == null:
				continue
			for ent: Dictionary in chunk.entities:
				if ent.get("role", ent.get("kind", "")) != "building":
					continue
				var eid := String(ent.get("entity_id", ""))
				if eid == "" or drawn.has(eid):
					continue
				var delta: Dictionary = map.sim.streamer.get_entity_delta(eid)
				var badge := String(delta.get("adapted_badge", ""))
				if badge == "":
					continue
				var b: Variant = ent.get("bounds")
				var center_t := Vector2i.ZERO
				if b is Rect2i:
					var r := b as Rect2i
					center_t = r.position + r.size / 2
				elif b is Array and (b as Array).size() == 4:
					var a := b as Array
					center_t = Vector2i((int(a[0]) + int(a[2])) / 2, (int(a[1]) + int(a[3])) / 2)
				else:
					continue
				if not vis_bounds.has_point(center_t):
					continue
				drawn[eid] = true
				var bpos := WorldPosition.from_meters(map.sim.region_id, float(center_t.x) + 0.5, float(center_t.y) + 0.5, 0)
				var bscr: Vector2 = map._screen_pos(bpos) - Vector2(0.0, 46.0 * float(map.zoom_level))
				var tw := float(badge.length() + 2) * 6.5
				map.draw_rect(Rect2(bscr - Vector2(tw * 0.5, 12.0), Vector2(tw, 15.0)), Color(0.05, 0.12, 0.10, 0.90))
				map.draw_string(map.font, bscr + Vector2(-tw * 0.5 + 4.0, 0.0), "[%s]" % badge, HORIZONTAL_ALIGNMENT_LEFT, -1, 10, Color("63e084"))


static func draw_direct_vision_and_noise(
	map: Node2D,
	cam_local: Vector2,
	center_px: Vector2,
	origin_e_m: float,
	origin_n_m: float
) -> void:
	if map.commander_mode and map.has_method("get_direct_controlled_pawn"):
		var dp: ColonistPawn = map.get_direct_controlled_pawn()
		if dp != null and not dp.downed:
			var f_m := dp.get_meta("facing_metric", Vector2(1.0, 0.0)) as Vector2
			if f_m.length_squared() <= 0.0001:
				f_m = Vector2(1.0, 0.0)
			var base_ang := f_m.angle()
			var origin_m := Vector2(float(dp.pos.east_mm) * 0.001 - origin_e_m, float(dp.pos.north_mm) * 0.001 - origin_n_m)
			var p_origin: Vector2 = map._world_m_to_screen(origin_m, cam_local, center_px)
			var cone_batch := BuildingRenderer.new_batch()
			var cone_col := Color(0.95, 0.90, 0.55, 0.12)
			var segs := 8
			var half_fov := deg_to_rad(35.0)
			var reach_m := 10.0
			var prev_pt: Vector2 = map._world_m_to_screen(origin_m + Vector2.from_angle(base_ang - half_fov) * reach_m, cam_local, center_px)
			for si in range(1, segs + 1):
				var ang := base_ang - half_fov + (2.0 * half_fov) * (float(si) / float(segs))
				var nxt_pt: Vector2 = map._world_m_to_screen(origin_m + Vector2.from_angle(ang) * reach_m, cam_local, center_px)
				BuildingRenderer._push_tri(cone_batch, p_origin, prev_pt, nxt_pt, cone_col)
				prev_pt = nxt_pt
			BuildingRenderer.flush_batch(map, false, cone_batch)

	if "noise_ripples" in map:
		for rip: Dictionary in map.noise_ripples:
			var rpos := rip.get("pos") as WorldPosition
			if rpos == null:
				continue
			var max_ttl := maxf(0.01, float(rip.get("max_ttl", 0.85)))
			var ratio := 1.0 - clampf(float(rip.get("ttl", 0.0)) / max_ttl, 0.0, 1.0)
			var rad := float(rip.get("radius_m", 6.0)) * (0.25 + 0.75 * ratio)
			var alpha := (1.0 - ratio) * 0.65
			var cm := Vector2(float(rpos.east_mm) * 0.001 - origin_e_m, float(rpos.north_mm) * 0.001 - origin_n_m)
			var ring := PackedVector2Array()
			for ri in 17:
				var a := TAU * float(ri) / 16.0
				ring.append(map._world_m_to_screen(cm + Vector2(cos(a) * rad, sin(a) * rad), cam_local, center_px))
			map.draw_polyline(ring, Color(0.95, 0.55, 0.25, alpha), 1.5)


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
					var bp_tex: Texture2D = IsoConst.EXTRA_COLONY_ATLAS if IsoConst.EXTRA_COLONY_RECTS.has(id) else map.colony_atlas_tex
					var bp_src: Rect2 = IsoConst.EXTRA_COLONY_RECTS.get(id, IsoConst.COLONY_RECTS.get(id, IsoConst.COLONY_RECTS["blueprint_frame"]))
					map.draw_texture_rect_region(bp_tex, Rect2(pos - Vector2(32, 64) * map.zoom_level, Vector2(IsoConst.CELL_W, IsoConst.CELL_H) * map.zoom_level), bp_src, Color(color, 0.6))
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

