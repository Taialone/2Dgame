class_name WorldOverlayRenderer
extends RefCounted
## Renders HUD overlays, Fog of War, POI/Adapted Building badges, Direct Control
## vision cone, noise ripples, Zomboid-style Container Inspector, and Colony Progression.

const BuildingRenderer = preload("res://src/world/render/world_building_renderer.gd")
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
