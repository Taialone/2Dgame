extends Node2D
## Main colony management scene coordinator (Mốc 1 -> Mốc 7):
## - Coordinates WorldSimulation, AsyncChunkStreamer, ColonistPawns, Storyteller, and ZombieManager
## - Delegates rendering to WorldIsoRenderer
## - Delegates input & UI dialogs to ColonyInputController
## - Delegates world bootstrap & physics body sync to WorldSpawnFinder.

const WorldSimScript = preload("res://src/world/gameplay/world_simulation.gd")
const VietnamReader = preload("res://src/world/streaming/vietnam_world_reader.gd")
const IsoRenderer = preload("res://src/world/render/world_iso_renderer.gd")
const VehicleRenderer = preload("res://src/world/render/world_vehicle_renderer.gd")
const InputController = preload("res://src/colony/ui/colony_input_controller.gd")
const SpawnFinder = preload("res://src/world/streaming/world_spawn_finder.gd")
const ColonistStepper = preload("res://src/colony/pawn/colonist_sim_stepper.gd")
const Navigation = preload("res://src/colony/pawn/colony_navigation.gd")
const Coordinates = preload("res://src/world/core/uit_coordinates.gd")

var initial_position: WorldPosition # Optional deterministic start for UIT tests and captures.

enum RoofMode { AUTO = 0, HIDE_ALL = 1, SHOW_ALL = 2 }

const ATLAS_PATH := "res://assets/pixel/tiles/world_iso_atlas.png"
const COLONY_ATLAS_PATH := "res://assets/pixel/tiles/colony_iso_atlas.png"
const CELL_W := IsoRenderer.CELL_W
const CELL_H := IsoRenderer.CELL_H
const DIAMOND_ANCHOR_Y := IsoRenderer.DIAMOND_ANCHOR_Y
const CACHE_MARGIN_PX := IsoRenderer.CACHE_MARGIN_PX
const GROUND_RECTS := IsoRenderer.GROUND_RECTS
const OBJ_RECTS := IsoRenderer.OBJ_RECTS
const COLONY_RECTS := IsoRenderer.COLONY_RECTS
const STRATEGIC_ZOOM_THRESHOLD := 0.35
const MIN_NATIONAL_ZOOM := 0.0000015
const MIN_LOCAL_ZOOM := 0.35
const MAX_ZOOM := 2.5
const EDGE_SCROLL_MARGIN_PX := 16.0

var pawn: ColonistPawn
var colonists: Array[ColonistPawn] = []
var camera_focus_world_pos: WorldPosition
var camera_rotation: int = 0
var mouse_in_window: bool = true
var window_focused: bool = true
var last_occluding_draw_count: int = 0
var zones := ZoneManager.new()
var blueprints := BlueprintManager.new()
var bills := ProductionBillManager.new()
var power_mgr := PowerResearchManager.new()
var factions_mgr := FactionExpeditionManager.new()
var scheduler := ColonyJobScheduler.new()
var room_detector := EnclosedRoomDetector.new()
var storyteller := ApocalypseStoryteller.new()
var colony_hud := ColonyHud.new()
var active_indoor_buildings: Array[Dictionary] = []
var tactical_paused := false
var colony_alert_active := false
var sim_time_scale := 1.0
var selecting := false
var select_start := Vector2.ZERO
var select_end := Vector2.ZERO
var designation_start_tile := Vector2i.ZERO
var mouse_screen_pos := Vector2(-1000, -1000)
var placement := ""
var attack_target: Dictionary = {}
var combat_tracers: Array[Dictionary] = []
var raid_alert_timer: float = 0.0
var work_menu := PopupMenu.new()
var admin_dialog := AcceptDialog.new()
var admin_input := LineEdit.new()
var admin_pawn := CheckBox.new()
var admin_feedback := Label.new()
var admin_request := 0
var ground_layer := Node2D.new()
var terrain_cache_key: Array = []
var cached_camera_local := Vector2.ZERO
var obj_pos := PackedVector2Array()
var obj_col_idx := PackedInt32Array()
var scenery_cells: Dictionary = {} # object index -> tile and atlas column
var obj_d := PackedInt32Array()
var obj_colony_id: Array[String] = []
var roof_pos := PackedVector2Array()
var roof_tx := PackedInt32Array()
var roof_ty := PackedInt32Array()
var roof_d := PackedInt32Array()
var sim: WorldSimulation
var atlas_tex: Texture2D
var colony_atlas_tex: Texture2D
var player_textures: Dictionary = {}
var zombie_textures: Dictionary = {}
var vehicle_textures: Dictionary = {}
var claimed_vehicles: Dictionary = {} # vehicle_id -> pawn_id
var parked_vehicles: Dictionary = {}  # vehicle_id -> {world_m, tile, tex_id, flip}
var national_map_tex: ImageTexture = null
var national_map_bounds_m: Rect2 = Rect2()
var zombie_mgr: WorldZombieManager = WorldZombieManager.new()
var safe_spawn_pos: WorldPosition
var physics_root: Node2D
var chunk_bodies: Dictionary = {} # cid -> StaticBody2D

var use_national_map: bool = true
var auto_gen_houses: bool = true
var isometric_mode: bool = true
var roof_mode: int = RoofMode.AUTO
var show_debug_grid: bool = true
var zoom_level: float = 1.0
var target_zoom_level: float = 1.0
var cached_zoom_level: float = 1.0
var _zoom_animating: bool = false
var zoom_anchor_screen: Vector2 = Vector2.ZERO
var px_per_meter_topdown: float = 18.0
var facing_dir: Vector2 = Vector2(1.0, 0.0)
var is_walking: bool = false
var elapsed: float = 0.0
var active_indoor_building: Dictionary = {}
var last_inspection: Dictionary = {}
var pending_wanderers: Array[ColonistPawn] = []
var last_event_msg := ""
var font: Font = ThemeDB.fallback_font


func _ready() -> void:
	ground_layer.z_index = -1
	add_child(ground_layer)
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	atlas_tex = load(ATLAS_PATH) as Texture2D
	colony_atlas_tex = load(COLONY_ATLAS_PATH) as Texture2D
	_preload_actor_textures()
	physics_root = Node2D.new()
	physics_root.name = "ChunkPhysicsBodies"
	add_child(physics_root)

	InputController.setup_colony_ui(self)
	_load_world_mode(true)


func _notification(what: int) -> void:
	match what:
		NOTIFICATION_WM_MOUSE_EXIT:
			mouse_in_window = false
		NOTIFICATION_WM_MOUSE_ENTER:
			mouse_in_window = true
		NOTIFICATION_APPLICATION_FOCUS_OUT, NOTIFICATION_WM_WINDOW_FOCUS_OUT:
			window_focused = false
		NOTIFICATION_APPLICATION_FOCUS_IN, NOTIFICATION_WM_WINDOW_FOCUS_IN:
			window_focused = true


func _exit_tree() -> void:
	if sim != null and sim.streamer is AsyncChunkStreamer:
		(sim.streamer as AsyncChunkStreamer).wait_for_all_pending()


func _preload_actor_textures() -> void:
	VehicleRenderer.preload_actor_and_vehicle_textures(player_textures, zombie_textures, vehicle_textures)


func _load_world_mode(national_mode: bool) -> void:
	admin_request += 1
	terrain_cache_key.clear()
	_clear_all_physics_bodies()
	if sim != null and sim.streamer is AsyncChunkStreamer:
		(sim.streamer as AsyncChunkStreamer).wait_for_all_pending()
	zombie_mgr.reset()

	use_national_map = national_mode
	if not use_national_map and zoom_level < MIN_LOCAL_ZOOM:
		zoom_level = 1.0
		target_zoom_level = 1.0
		_zoom_animating = false
	var init_res := SpawnFinder.create_world_simulation(use_national_map, initial_position, auto_gen_houses)
	sim = init_res["sim"] as WorldSimulation
	last_event_msg = String(init_res["msg"])

	pawn = ColonistPawn.new("colonist_01", "Alex", sim.player_pos, 0)
	pawn.role_title = "Founder"
	sim.player_pos = pawn.pos
	pawn.is_selected = true
	colonists.assign([pawn])
	sim.active_colonists = colonists
	camera_focus_world_pos = pawn.pos.duplicate_pos()
	camera_rotation = 0
	last_occluding_draw_count = 0
	attack_target = {}
	placement = ""
	selecting = false
	zones.clear()
	zones.region_id = sim.region_id
	scheduler.clear()
	blueprints.clear()
	bills.clear()
	power_mgr.clear()
	factions_mgr.reset()
	room_detector.clear()
	storyteller.reset()
	colony_hud.active_category = ColonyHud.ArchitectCategory.NONE
	colony_hud.selected_tool_id = ""
	colony_hud.show_work_tab = false
	colony_hud.close_station_bills()
	colony_alert_active = false
	combat_tracers.clear()
	claimed_vehicles.clear()
	parked_vehicles.clear()
	raid_alert_timer = 0.0
	pending_wanderers.clear()
	SpawnFinder.spawn_starter_colony_supplies(sim, pawn)
	_ensure_starter_stockpile()
	_refresh_window()
	safe_spawn_pos = sim.player_pos.duplicate_pos()
	last_inspection.clear()
	_sync_physics_bodies_for_loaded_chunks()
	zombie_mgr.sync_with_loaded_chunks(sim, safe_spawn_pos)
	active_indoor_building = _get_active_indoor_room_or_building()
	_sync_all_indoor_buildings()
	queue_redraw()


func _invalidate_terrain_cache() -> void:
	terrain_cache_key.clear()
	queue_redraw()


func _get_active_indoor_room_or_building(target_pawn: ColonistPawn = null) -> Dictionary:
	var p := target_pawn if target_pawn != null else pawn
	if p == null:
		return {}
	var b := sim.get_building_at(p.pos)
	if not b.is_empty():
		return b
	return room_detector.get_room_at(p.get_tile_coords())


func _sync_all_indoor_buildings() -> void:
	active_indoor_buildings.clear()
	for c_pawn in colonists:
		var b := _get_active_indoor_room_or_building(c_pawn)
		if not b.is_empty():
			active_indoor_buildings.append(b)
	active_indoor_building = _get_active_indoor_room_or_building(pawn)


func _collect_visible_unrescued_survivors() -> Array[Dictionary]:
	return SpawnFinder.collect_visible_unrescued_survivors(sim)


func recruit_survivor(profile: Dictionary, at_tile: Vector2i = Vector2i(2147483647, 2147483647)) -> ColonistPawn:
	var eid := String(profile.get("entity_id", ""))
	if eid != "":
		for existing in colonists:
			if existing.pawn_id == eid:
				return existing
		sim.streamer.set_entity_delta(eid, {"rescued": true})
	var tile := at_tile if at_tile.x != 2147483647 else Vector2i(int(profile.get("tile_x", pawn.get_tile_coords().x)), int(profile.get("tile_y", pawn.get_tile_coords().y)))
	var floor_id := int(profile.get("floor_id", pawn.pos.floor_id))
	var spawn_pos := WorldPosition.from_meters(sim.region_id, float(tile.x) + 0.5, float(tile.y) + 0.5, floor_id)
	var new_pawn := storyteller.build_colonist_from_profile(profile, spawn_pos, colonists.size() + 1)
	colonists.append(new_pawn)
	_refresh_window()
	last_event_msg = "%s (%s) joined the colony! (Total: %d)" % [new_pawn.display_name, new_pawn.role_title, colonists.size()]
	queue_redraw()
	return new_pawn


func trigger_storyteller_distress() -> Dictionary:
	var ev := storyteller.trigger_radio_distress(sim, pawn.pos)
	if ev.has("survivor"):
		var surv := ev["survivor"] as Dictionary
		ColonyJobRunner.designate_rescue_survivor(sim, scheduler, surv, pawn.pos.floor_id)
		last_event_msg = String(ev.get("message", ""))
		queue_redraw()
	return ev


func _ensure_starter_stockpile() -> void:
	if not zones.get_tiles_of_type(ZoneManager.ZoneType.STOCKPILE).is_empty():
		return
	var origin := pawn.get_tile_coords()
	var fid := pawn.pos.floor_id
	var offsets: Array[Vector2i] = [
		Vector2i(2, 0), Vector2i(2, 2), Vector2i(-3, 0), Vector2i(0, 2),
		Vector2i(-3, -3), Vector2i(3, -2), Vector2i(1, 3), Vector2i(-2, 2)
	]
	var chosen_start := Vector2i(2147483647, 2147483647)
	for off: Vector2i in offsets:
		var base: Vector2i = origin + off
		var valid := true
		for dy in 2:
			for dx in 2:
				var t: Vector2i = base + Vector2i(dx, dy)
				if not sim.is_tile_walkable(t.x, t.y, fid) or ColonyJobScanner.has_tree_at(sim, t, fid):
					valid = false
					break
			if not valid:
				break
		if valid:
			chosen_start = base
			break
	if chosen_start.x == 2147483647:
		chosen_start = origin + Vector2i(2, 0)
	var min_t := chosen_start
	var max_t := chosen_start + Vector2i(1, 1)
	zones.paint_rect(origin - Vector2i(3, 3), origin + Vector2i(3, 3), ZoneManager.ZoneType.HOME, fid)
	zones.paint_rect(min_t, max_t, ZoneManager.ZoneType.STOCKPILE, fid)
	ColonyJobRunner.queue_missing_haul_jobs(sim, zones, scheduler)
	_refresh_window()


func accept_wanderer(candidate: ColonistPawn) -> void:
	if candidate == null or not pending_wanderers.has(candidate):
		return
	pending_wanderers.erase(candidate)
	colonists.append(candidate)
	_refresh_window()
	last_event_msg = "%s (%s) đã gia nhập căn cứ! (Tổng: %d người)" % [candidate.display_name, candidate.role_title, colonists.size()]
	queue_redraw()


func trigger_storyteller_wanderer(auto_accept: bool = true) -> ColonistPawn:
	var ev := storyteller.trigger_wanderer_joins(sim, pawn.pos, colonists.size() + 1, false)
	if ev.has("colonist") or ev.has("wanderer"):
		var np: ColonistPawn = (ev["colonist"] if ev.has("colonist") else ev["wanderer"]) as ColonistPawn
		if auto_accept:
			colonists.append(np)
			_refresh_window()
			last_event_msg = String(ev.get("message", ""))
		else:
			if not pending_wanderers.has(np):
				pending_wanderers.append(np)
			last_event_msg = "%s (%s) đang xin gia nhập!" % [np.display_name, np.role_title]
		queue_redraw()
		return np
	return null


func trigger_storyteller_raid(count_override: int = -1) -> Dictionary:
	var ev := storyteller.trigger_zombie_raid(sim, pawn.pos, colonists.size(), zombie_mgr, count_override)
	if not ev.is_empty():
		raid_alert_timer = 12.0
		last_event_msg = String(ev.get("message", ""))
		queue_redraw()
	return ev


func _clear_all_physics_bodies() -> void:
	for b in chunk_bodies.values():
		if is_instance_valid(b):
			b.queue_free()
	chunk_bodies.clear()


func _sync_physics_bodies_for_loaded_chunks() -> void:
	SpawnFinder.sync_physics_bodies_for_loaded_chunks(sim, physics_root, chunk_bodies)


func _reposition_physics_bodies_after_origin_shift() -> void:
	SpawnFinder.reposition_physics_bodies_after_origin_shift(sim, chunk_bodies)


func _update_door_physics_shape(entity_id: String, is_open: bool) -> void:
	terrain_cache_key.clear()
	SpawnFinder.update_door_physics_shape(sim, chunk_bodies, entity_id, is_open)


func is_strategic_zoom() -> bool:
	return use_national_map and zoom_level < STRATEGIC_ZOOM_THRESHOLD


func set_zoom_target(new_target: float, anchor_px: Vector2) -> void:
	var min_z := MIN_NATIONAL_ZOOM if use_national_map else MIN_LOCAL_ZOOM
	target_zoom_level = clampf(new_target, min_z, MAX_ZOOM)
	zoom_anchor_screen = anchor_px
	_zoom_animating = true
	queue_redraw()


func _step_smooth_zoom(delta: float) -> void:
	if not _zoom_animating:
		return
	var center_px := get_viewport_rect().size * 0.5
	var anchor := zoom_anchor_screen if zoom_anchor_screen != Vector2.ZERO else center_px
	var was_strategic := is_strategic_zoom()
	var anchor_m_before := _screen_delta(anchor - center_px)
	var log_cur := log(maxf(zoom_level, 0.000001))
	var log_tgt := log(maxf(target_zoom_level, 0.000001))
	var t := clampf(delta * 16.0, 0.0, 1.0)
	zoom_level = exp(lerpf(log_cur, log_tgt, t))
	if absf(log_cur - log_tgt) < 0.002 or is_equal_approx(zoom_level, target_zoom_level):
		zoom_level = target_zoom_level
		_zoom_animating = false
	var now_strategic := is_strategic_zoom()
	if was_strategic == now_strategic:
		var anchor_m_after := _screen_delta(anchor - center_px)
		var shift_m := anchor_m_before - anchor_m_after
		if shift_m.length_squared() > 0.000001:
			_pan_camera(shift_m)
	else:
		if not now_strategic:
			_refresh_window()
		_invalidate_terrain_cache()
	queue_redraw()


func compute_edge_scroll_dir(pos: Vector2, vp: Vector2) -> Vector2:
	if not window_focused or not mouse_in_window:
		return Vector2.ZERO
	if not Rect2(Vector2.ZERO, vp).has_point(pos):
		return Vector2.ZERO
	if colony_hud.is_pointer_over_ui(pos, vp):
		return Vector2.ZERO
	var edge := Vector2.ZERO
	if pos.x <= EDGE_SCROLL_MARGIN_PX:
		edge.x -= 1.0
	elif pos.x >= vp.x - EDGE_SCROLL_MARGIN_PX:
		edge.x += 1.0
	if pos.y <= EDGE_SCROLL_MARGIN_PX:
		edge.y -= 1.0
	elif pos.y >= vp.y - EDGE_SCROLL_MARGIN_PX:
		edge.y += 1.0
	return edge


func _process(delta: float) -> void:
	if sim == null or sim.streamer == null:
		return
	var stream := sim.streamer as AsyncChunkStreamer
	var committed := stream.pump_commit_budget()
	if not committed.is_empty() or chunk_bodies.size() != stream.loaded_chunks.size():
		_sync_physics_bodies_for_loaded_chunks()
		zombie_mgr.sync_with_loaded_chunks(sim, safe_spawn_pos)
		queue_redraw()
	if use_national_map and not is_strategic_zoom() and stream.reader is VietnamReader:
		var vn_reader := stream.reader as VietnamReader
		var cam_key := camera_focus_world_pos.to_chunk_key()
		var osm_blocks := vn_reader.osm_live.step_network(self, cam_key.cx, cam_key.cy, vn_reader.metadata)
		if not osm_blocks.is_empty():
			var any_reloaded := false
			for bkey: Vector2i in osm_blocks:
				var reloaded_cids := stream.reload_osm_block(sim.region_id, bkey, vn_reader.osm_live.BLOCK_CHUNKS)
				for cid: String in reloaded_cids:
					if stream.loaded_chunks.has(cid):
						ChunkColliderBuilder.rebuild_chunk_collider_and_nav(sim, stream.loaded_chunks[cid].key, physics_root, chunk_bodies)
						any_reloaded = true
			if any_reloaded:
				terrain_cache_key = []
				queue_redraw()
	_step_smooth_zoom(delta)
	if not admin_dialog.visible and not work_menu.visible:
		var dir := Input.get_vector("ui_left", "ui_right", "ui_up", "ui_down")
		dir += Vector2(int(Input.is_physical_key_pressed(KEY_D)) - int(Input.is_physical_key_pressed(KEY_A)),
				int(Input.is_physical_key_pressed(KEY_S)) - int(Input.is_physical_key_pressed(KEY_W)))
		var vp := get_viewport_rect().size
		dir += compute_edge_scroll_dir(mouse_screen_pos, vp)
		if dir != Vector2.ZERO:
			if is_strategic_zoom():
				_pan_camera(_screen_delta(dir.normalized() * delta * (900.0 if Input.is_key_pressed(KEY_SHIFT) else 420.0)))
			else:
				_pan_camera(_screen_delta(dir.normalized() * delta * (1400.0 if Input.is_key_pressed(KEY_SHIFT) else 520.0)))
	if not tactical_paused:
		var dt := delta * sim_time_scale
		elapsed += dt
		if raid_alert_timer > 0.0:
			raid_alert_timer = maxf(0.0, raid_alert_timer - dt)
		for ti in range(combat_tracers.size() - 1, -1, -1):
			combat_tracers[ti]["ttl"] = float(combat_tracers[ti]["ttl"]) - delta
			if float(combat_tracers[ti]["ttl"]) <= 0.0:
				combat_tracers.remove_at(ti)
		zones.step_crops(dt)
		_step_colonist(dt)
		sim.player_pos = pawn.pos
		_sync_all_indoor_buildings()
		var st_ev := storyteller.step(dt, sim, colonists, zones, sim.streamer.placed_structures.size(), zombie_mgr)
		if st_ev.has("survivor"):
			var surv := st_ev["survivor"] as Dictionary
			ColonyJobRunner.designate_rescue_survivor(sim, scheduler, surv, pawn.pos.floor_id)
			last_event_msg = String(st_ev.get("message", ""))
		elif st_ev.has("wanderer"):
			var wp := st_ev["wanderer"] as ColonistPawn
			if not pending_wanderers.has(wp):
				pending_wanderers.append(wp)
			_refresh_window()
			last_event_msg = String(st_ev.get("message", ""))
		elif st_ev.has("colonist"):
			colonists.append(st_ev["colonist"] as ColonistPawn)
			_refresh_window()
			last_event_msg = String(st_ev.get("message", ""))
		elif int(st_ev.get("type", -1)) == ApocalypseStoryteller.EventType.ZOMBIE_RAID:
			raid_alert_timer = 12.0
			last_event_msg = String(st_ev.get("message", ""))
		var z_res := zombie_mgr.update_colony(sim, dt, colonists, room_detector, physics_root, chunk_bodies)
		if bool(z_res.get("world_changed", false)):
			_invalidate_terrain_cache()
			_sync_all_indoor_buildings()
		var z_events := z_res.get("events", []) as Array
		if not z_events.is_empty():
			last_event_msg = String(z_events[0])
		queue_redraw()


func _inspect_at_screen_pos(click_px: Vector2) -> void:
	var wpos := screen_to_world_pos(click_px)
	var east_m := float(wpos.east_mm) / 1000.0
	var north_m := float(wpos.north_mm) / 1000.0
	var t := wpos.to_tile_coords()
	last_inspection = sim.inspect_tile(t.x, t.y, sim.player_pos.floor_id)
	last_inspection["east_m"] = east_m
	last_inspection["north_m"] = north_m


func _unhandled_key_input(event: InputEvent) -> void:
	InputController.handle_key_input(self, event)


func _unhandled_input(event: InputEvent) -> void:
	InputController.handle_mouse_input(self, event)


func rotate_camera(step_delta: int) -> void:
	var next_rot := (camera_rotation + step_delta) & 3
	if next_rot == camera_rotation:
		return
	camera_rotation = next_rot
	terrain_cache_key.clear()
	queue_redraw()


func _rotate_local(v: Vector2) -> Vector2:
	match camera_rotation & 3:
		1:
			return Vector2(v.y, -v.x)
		2:
			return Vector2(-v.x, -v.y)
		3:
			return Vector2(-v.y, v.x)
		_:
			return v


func _unrotate_local(v: Vector2) -> Vector2:
	match camera_rotation & 3:
		1:
			return Vector2(-v.y, v.x)
		2:
			return Vector2(-v.x, -v.y)
		3:
			return Vector2(v.y, -v.x)
		_:
			return v


func _world_m_to_screen(local_m: Vector2, cam_local_m: Vector2, center_px: Vector2) -> Vector2:
	if is_strategic_zoom():
		var delta_s := local_m - cam_local_m
		return center_px + Vector2(delta_s.x, -delta_s.y) * (32.0 * zoom_level)
	if isometric_mode:
		var rot_delta := _rotate_local(local_m - cam_local_m)
		return center_px + FloatingOrigin.meters_to_iso(rot_delta) * zoom_level
	var delta_m := _rotate_local(local_m - cam_local_m)
	return center_px + Vector2(delta_m.x, -delta_m.y) * px_per_meter_topdown * zoom_level


func _tile_hash(tx: int, ty: int) -> int:
	var h := (tx * 374761393 + ty * 668265263) & 0x7FFFFFFF
	h = ((h ^ (h >> 13)) * 1274126177) & 0x7FFFFFFF
	return h ^ (h >> 16)


func _has_tree_prop(tx: int, ty: int, tile_type: int) -> bool:
	if tile_type != ChunkData.TileType.GRASS:
		return false
	return ColonyJobScanner.tree_seed_matches(tx, ty)


func _should_hide_roof_at(tx: int, ty: int) -> bool:
	if roof_mode == RoofMode.HIDE_ALL:
		return true
	if roof_mode == RoofMode.SHOW_ALL:
		return false
	for b in active_indoor_buildings:
		if bool(b.get("player_room", false)):
			if (b.get("tiles", {}) as Dictionary).has(Vector2i(tx, ty)):
				return true
		elif sim._point_matches_entity_bounds(float(tx) + 0.5, float(ty) + 0.5, b):
			return true
	if active_indoor_building.is_empty():
		return false
	if bool(active_indoor_building.get("player_room", false)):
		return (active_indoor_building.get("tiles", {}) as Dictionary).has(Vector2i(tx, ty))
	return sim._point_matches_entity_bounds(float(tx) + 0.5, float(ty) + 0.5, active_indoor_building)


func _draw() -> void:
	IsoRenderer.draw_world(self)


func _draw_designation(tile: Vector2i, tint: Color) -> void:
	var corners := PackedVector2Array()
	for corner: Vector2i in [tile, tile + Vector2i.RIGHT, tile + Vector2i.ONE, tile + Vector2i.DOWN]:
		corners.append(_screen_pos(WorldPosition.new(sim.region_id, corner.x * 1000, corner.y * 1000)))
	draw_colored_polygon(corners, tint)


func _screen_delta(offset: Vector2) -> Vector2:
	if is_strategic_zoom():
		return Vector2(offset.x, -offset.y) / (32.0 * zoom_level)
	if isometric_mode:
		return _unrotate_local(FloatingOrigin.iso_to_meters(offset / zoom_level))
	return _unrotate_local(Vector2(offset.x, -offset.y) / (px_per_meter_topdown * zoom_level))


func screen_to_world_pos(point: Vector2) -> WorldPosition:
	var pos := camera_focus_world_pos.duplicate_pos()
	var meters := _screen_delta(point - get_viewport_rect().size * 0.5)
	pos.east_mm += roundi(meters.x * 1000)
	pos.north_mm += roundi(meters.y * 1000)
	return pos


func _screen_tile(point: Vector2) -> Vector2i:
	return screen_to_world_pos(point).to_tile_coords()


func _screen_pos(pos: WorldPosition) -> Vector2:
	return _world_m_to_screen(sim.floating_origin.world_to_local_meters(pos),
			sim.floating_origin.world_to_local_meters(camera_focus_world_pos), get_viewport_rect().size * 0.5)


func _pan_camera(meters: Vector2) -> void:
	queue_redraw()
	var previous := camera_focus_world_pos.to_chunk_key().to_id()
	camera_focus_world_pos.east_mm += roundi(meters.x * 1000)
	camera_focus_world_pos.north_mm += roundi(meters.y * 1000)
	if not is_strategic_zoom() and camera_focus_world_pos.to_chunk_key().to_id() != previous:
		_refresh_window()
	if sim.floating_origin.update_for_camera(camera_focus_world_pos):
		_reposition_physics_bodies_after_origin_shift()


func _focus_camera(pos: WorldPosition) -> void:
	terrain_cache_key.clear()
	queue_redraw()
	camera_focus_world_pos = pos.duplicate_pos()
	if sim.floating_origin.update_for_camera(camera_focus_world_pos):
		_reposition_physics_bodies_after_origin_shift()
	_refresh_window()


func _get_selected_colonists() -> Array[ColonistPawn]:
	var sel: Array[ColonistPawn] = []
	for c_pawn in colonists:
		if c_pawn != null and c_pawn.is_selected:
			sel.append(c_pawn)
	return sel


func _find_unrescued_survivor_at(tile: Vector2i) -> Dictionary:
	for surv in _collect_visible_unrescued_survivors():
		if Vector2i(int(surv.get("tile_x", -999999)), int(surv.get("tile_y", -999999))) == tile:
			return surv
	return {}


func _on_survivor_rescued(surv: Dictionary, tile: Vector2i) -> void:
	recruit_survivor(surv, tile)


func _refresh_window() -> void:
	var stream := sim.streamer as AsyncChunkStreamer
	stream.anchored_chunks.clear()
	var keys := zones.get_anchored_chunk_keys()
	for c_pawn in colonists:
		keys.append(c_pawn.get_chunk_key())
		var segment_start := c_pawn.pos
		for tile in c_pawn.nav_path_tiles:
			var segment_end := WorldPosition.new(c_pawn.pos.region_id, tile.x * 1000 + 500, tile.y * 1000 + 500, c_pawn.pos.floor_id)
			for cell in Navigation.segment_cells(segment_start, segment_end, ChunkData.SIZE * 1000, ColonistPawn.DEFAULT_RADIUS_MM):
				var key := ChunkKey.new(c_pawn.pos.region_id, cell.x, cell.y, c_pawn.pos.floor_id)
				stream.anchored_chunks[key.to_id()] = key
			segment_start = segment_end
	for key in keys:
		stream.anchored_chunks[key.to_id()] = key
	stream.request_window_async(camera_focus_world_pos.to_chunk_key())


func _order_move(tile: Vector2i) -> bool:
	return _order_move_pawn(pawn, tile)


func _order_move_pawn(target_pawn: ColonistPawn, tile: Vector2i) -> bool:
	return ColonistStepper.order_move_pawn(self, target_pawn, tile)


func _step_colonist(dt: float) -> void:
	var p_res: Dictionary = power_mgr.step_power_and_spoilage(sim, dt)
	if String(p_res.get("event_msg", "")) != "":
		last_event_msg = String(p_res["event_msg"])
	var f_res: Dictionary = factions_mgr.step_expeditions(dt, sim, colonists)
	if String(f_res.get("event_msg", "")) != "":
		last_event_msg = String(f_res["event_msg"])
	ColonistStepper.step_colonists(self, dt)


func _step_single_colonist(c_pawn: ColonistPawn, dt: float) -> void:
	ColonistStepper.step_single_colonist(self, c_pawn, dt)


func _construction_site_occupied(tile: Vector2i, floor_id: int) -> bool:
	return ColonistStepper.construction_site_occupied(self, tile, floor_id)


func _designate(tile: Vector2i) -> void:
	InputController.designate_rect(self, tile)


func _open_work_menu(tile: Vector2i, point: Vector2) -> void:
	InputController.open_work_menu(self, tile, point)


func _find_walkable_tile_near(center: Vector2i, floor_id: int, used: Dictionary, max_r: int = 24) -> Dictionary:
	return SpawnFinder.find_walkable_tile_near(sim, center, floor_id, used, max_r)


func _is_near_vietnam_land(reader: VietnamReader, cx: int, cy: int) -> bool:
	return SpawnFinder.is_near_vietnam_land(reader, cx, cy)


func _submit_admin() -> void:
	await SpawnFinder.submit_admin(self)


func _complete_colonist_teleport(request: int, dest: WorldPosition, lat: float, lon: float, prov: String) -> void:
	await SpawnFinder.complete_colonist_teleport(self, request, dest, lat, lon, prov)
