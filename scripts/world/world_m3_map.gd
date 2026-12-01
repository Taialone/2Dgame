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
const SaveManager = preload("res://src/colony/save/colony_save_manager.gd")
const ColonyMinimap = preload("res://src/colony/ui/colony_minimap.gd")
const SpawnFinder = preload("res://src/world/streaming/world_spawn_finder.gd")
const ColonistStepper = preload("res://src/colony/pawn/colonist_sim_stepper.gd")
const Navigation = preload("res://src/colony/pawn/colony_navigation.gd")
const Coordinates = preload("res://src/world/core/uit_coordinates.gd")
const Leadership = preload("res://src/colony/pawn/colony_leadership.gd")
const Tactics = preload("res://src/colony/combat/colony_tactics.gd")
const Exploration = preload("res://src/colony/director/colony_exploration.gd")
const ProgressionScript = preload("res://src/colony/director/colony_progression.gd")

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
const MIN_NATIONAL_ZOOM := 0.50
const MIN_LOCAL_ZOOM := 0.50
const MAX_ZOOM := 2.5
const EDGE_SCROLL_MARGIN_PX := 16.0
const EXPLORE_CELLS_PER_SURVIVOR_OFFER := 24

var pawn: ColonistPawn
var colonists: Array[ColonistPawn] = []
var prisoners: Array[ColonistPawn] = []
var control_groups: Dictionary = {}
var last_group_tap_slot: int = 0
var last_group_tap_ms: int = 0
var active_formation: int = Tactics.Formation.LINE
var tactical_cursor_order: String = ""
var leader_name: String = "Leader"
var commander_mode: bool = false
var direct_control_pawn_id: String = ""
var leader_dialog := AcceptDialog.new()
var leader_name_input := LineEdit.new()
var leader_continue_btn := Button.new()
var _autosave_accum: float = 0.0
var autosave_enabled: bool = true
var last_renown_day: int = 1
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
var minimap := ColonyMinimap.new()
var exploration := Exploration.new()
var progression := ProgressionScript.new()
var _fog_refresh_accum: float = 0.0
var _explored_for_survivor_accum: int = 0
var _pending_newly_explored: int = 0
var _frame_unrescued_survivors: Array[Dictionary] = []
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
var noise_ripples: Array[Dictionary] = []
var raid_alert_timer: float = 0.0
var work_menu := PopupMenu.new()
var admin_dialog := AcceptDialog.new()
var admin_input := LineEdit.new()
var admin_pawn := CheckBox.new()
var admin_feedback := Label.new()
var admin_request := 0
var ground_layer := Node2D.new()
var world_obj_layer := Node2D.new()
var chunk_render_cache: Dictionary = {} # cid -> {ground_rid, obj_rid, rot, rev, occluders, roofs}
var chunk_cache_rev: int = 0
var terrain_cache_key: Array = []
var _roof_cache_sig: Array = []
var _roof_mesh_visible: ArrayMesh = null
var _roof_mesh_explored: ArrayMesh = null
var _roof_mesh_unexplored: ArrayMesh = null
var _roof_mesh_occluded: ArrayMesh = null
var _roof_supermarket_sprites: Array[Dictionary] = []
var _sm_interior_mesh: ArrayMesh = null
var _sm_interior_sig: Array = []
var supermarket_interior: Dictionary = {}
var _roof_cached_occ_count: int = 0
var _fog_cache_sig: Array = []
var _fog_mesh: ArrayMesh = null
var _hud_prov_chunk_id: String = ""
var _hud_prov_name: String = ""
var cached_camera_local := Vector2.ZERO
var obj_pos := PackedVector2Array()
var obj_col_idx := PackedInt32Array()
var scenery_cells: Dictionary = {} # object index -> tile and atlas column
var obj_d := PackedInt32Array()
var obj_colony_id: Array[String] = []
var obj_tx := PackedInt32Array()
var obj_ty := PackedInt32Array()
var obj_mask := PackedInt32Array()
var cached_overview_mode: bool = false
var template_rotation: int = 0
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
var auto_gen_houses: bool = false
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
	ground_layer.z_index = -2
	add_child(ground_layer)
	world_obj_layer.z_index = -1
	add_child(world_obj_layer)
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	atlas_tex = load(ATLAS_PATH) as Texture2D
	colony_atlas_tex = load(COLONY_ATLAS_PATH) as Texture2D
	_preload_actor_textures()
	physics_root = Node2D.new()
	physics_root.name = "ChunkPhysicsBodies"
	add_child(physics_root)

	InputController.setup_colony_ui(self)
	_load_world_mode(true)
	if get_tree().current_scene == self:
		InputController.open_leader_dialog(self)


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
	_clear_chunk_render_cache()
	if sim != null and sim.streamer is AsyncChunkStreamer:
		(sim.streamer as AsyncChunkStreamer).wait_for_all_pending()


func _clear_chunk_render_cache() -> void:
	for entry_var: Variant in chunk_render_cache.values():
		var entry := entry_var as Dictionary
		if entry.has("ground_rid"):
			RenderingServer.free_rid(entry["ground_rid"] as RID)
		if entry.has("obj_rid"):
			RenderingServer.free_rid(entry["obj_rid"] as RID)
	chunk_render_cache.clear()
	_roof_cache_sig.clear()
	_roof_mesh_visible = null
	_roof_mesh_explored = null
	_roof_mesh_unexplored = null
	_roof_mesh_occluded = null
	_roof_supermarket_sprites.clear()
	_sm_interior_mesh = null
	_sm_interior_sig.clear()
	_roof_cached_occ_count = 0
	_fog_cache_sig.clear()
	_fog_mesh = null
	_hud_prov_chunk_id = ""
	_hud_prov_name = ""


func _preload_actor_textures() -> void:
	VehicleRenderer.preload_actor_and_vehicle_textures(player_textures, zombie_textures, vehicle_textures)


func _load_world_mode(national_mode: bool) -> void:
	admin_request += 1
	terrain_cache_key.clear()
	_clear_chunk_render_cache()
	chunk_cache_rev += 1
	minimap.mark_dirty()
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
	sim.zones_ref = zones
	last_event_msg = String(init_res["msg"])

	pawn = ColonistPawn.new("colonist_01", leader_name, sim.player_pos, 0)
	pawn.role_title = "Leader"
	pawn.profession = "leader"
	pawn.is_leader = true
	pawn.loyalty = 100.0
	commander_mode = false
	direct_control_pawn_id = ""
	sim.player_pos = pawn.pos
	pawn.is_selected = true
	colonists.assign([pawn])
	prisoners.clear()
	control_groups.clear()
	last_group_tap_slot = 0
	last_group_tap_ms = 0
	active_formation = Tactics.Formation.LINE
	tactical_cursor_order = ""
	sim.active_colonists = colonists
	camera_focus_world_pos = pawn.pos.duplicate_pos()
	camera_rotation = 0
	last_occluding_draw_count = 0
	attack_target = {}
	placement = ""
	template_rotation = 0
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
	exploration.clear()
	_fog_refresh_accum = 0.0
	_explored_for_survivor_accum = 0
	_pending_newly_explored = 0
	_frame_unrescued_survivors.clear()
	progression = ProgressionScript.new()
	last_renown_day = storyteller.survival_days
	colony_hud.active_category = ColonyHud.ArchitectCategory.NONE
	colony_hud.selected_tool_id = ""
	colony_hud.show_work_tab = false
	colony_hud.show_tech_tab = false
	colony_hud.close_station_bills()
	colony_alert_active = false
	combat_tracers.clear()
	noise_ripples.clear()
	claimed_vehicles.clear()
	parked_vehicles.clear()
	raid_alert_timer = 0.0
	pending_wanderers.clear()
	SpawnFinder.spawn_starter_colony_supplies(sim, pawn)
	_refresh_window()
	safe_spawn_pos = sim.player_pos.duplicate_pos()
	last_inspection.clear()
	_sync_physics_bodies_for_loaded_chunks()
	zombie_mgr.sync_with_loaded_chunks(sim, safe_spawn_pos)
	active_indoor_building = _get_active_indoor_room_or_building()
	_sync_all_indoor_buildings()
	exploration.refresh_visibility(sim, colonists)
	queue_redraw()


func _invalidate_terrain_cache() -> void:
	chunk_cache_rev += 1
	terrain_cache_key.clear()
	minimap.mark_dirty()
	queue_redraw()


func _invalidate_chunk_cache(cid: String) -> void:
	if chunk_render_cache.has(cid):
		(chunk_render_cache[cid] as Dictionary)["rev"] = -1
	var parts := cid.split(":")
	if parts.size() == 4:
		var reg := parts[0]
		var cx := int(parts[1])
		var cy := int(parts[2])
		var fid := int(parts[3])
		for d: Vector2i in [Vector2i.UP, Vector2i.DOWN, Vector2i.LEFT, Vector2i.RIGHT]:
			var ncid := "%s:%d:%d:%d" % [reg, cx + d.x, cy + d.y, fid]
			if chunk_render_cache.has(ncid):
				(chunk_render_cache[ncid] as Dictionary)["rev"] = -1
	terrain_cache_key.clear()
	minimap.mark_dirty()
	queue_redraw()


func is_in_supermarket_interior() -> bool:
	return not supermarket_interior.is_empty()


func _ensure_supermarket_interior_chunk(w: int, h: int) -> ChunkData:
	var rid := String(sim.region_id)
	var int_ck := ChunkKey.new(rid, 0, 0, 1)
	var cid := int_ck.to_id()
	var ch := ChunkData.new(int_ck, ChunkData.TileType.WALL)
	for ty in range(1, h - 1):
		for tx in range(1, w - 1):
			ch.set_tile(tx, ty, ChunkData.TileType.FLOOR)
	var exit_y := floori(float(h) * 0.5)
	ch.set_tile(w - 1, exit_y, ChunkData.TileType.DOOR_OPEN)
	sim.streamer.loaded_chunks[cid] = ch
	return ch


func _find_nearby_supermarket_entrance(pawn_ref: ColonistPawn) -> Dictionary:
	if pawn_ref == null or sim == null or sim.streamer == null:
		return {}
	var pt := pawn_ref.get_tile_coords()
	var best_ent: Dictionary = {}
	var best_d := 2.4
	for ch_raw: Variant in sim.streamer.loaded_chunks.values():
		var ch := ch_raw as ChunkData
		if ch == null or ch.key.floor_id != 0:
			continue
		for ent: Dictionary in ch.entities:
			if String(ent.get("role", ent.get("kind", ""))) != "building":
				continue
			var meta: Dictionary = ent.get("meta", {}) as Dictionary
			if String(meta.get("archetype", "")) != "supermarket_vn" or not meta.has("entrance_tile"):
				continue
			var et := meta["entrance_tile"] as Vector2i
			var d := Vector2(pt).distance_to(Vector2(et))
			if d <= best_d:
				best_d = d
				best_ent = ent
	return best_ent


func try_toggle_supermarket_portal(pawn_ref: ColonistPawn) -> bool:
	if pawn_ref == null or pawn_ref.downed or sim == null or sim.streamer == null:
		return false
	if is_in_supermarket_interior():
		var exit_t: Vector2i = supermarket_interior.get("exit_tile", Vector2i(12, 10)) as Vector2i
		if Vector2(pawn_ref.get_tile_coords()).distance_to(Vector2(exit_t)) <= 2.4:
			var ret_pos := supermarket_interior.get("return_pos") as WorldPosition
			var prev_zoom := float(supermarket_interior.get("prev_zoom", 1.0))
			supermarket_interior.clear()
			zoom_level = prev_zoom
			target_zoom_level = prev_zoom
			_zoom_animating = false
			if ret_pos != null:
				pawn_ref.pos = ret_pos.duplicate_pos()
				pawn_ref.clear_navigation()
				pawn_ref.set_meta("facing_metric", Vector2(1.0, 0.0))
				pawn_ref.facing = FloatingOrigin.meters_to_iso(_rotate_local(Vector2(1.0, 0.0))).normalized()
				if pawn_ref == pawn:
					facing_dir = pawn_ref.facing
				sim.player_pos = ret_pos.duplicate_pos()
				camera_focus_world_pos = ret_pos.duplicate_pos()
			_sm_interior_mesh = null
			_sm_interior_sig.clear()
			last_event_msg = "Exited Supermarket"
			_refresh_window()
			queue_redraw()
			return true
		return false

	var b_ent := _find_nearby_supermarket_entrance(pawn_ref)
	if b_ent.is_empty():
		return false
	var meta: Dictionary = b_ent.get("meta", {}) as Dictionary
	var sz: Vector2i = meta.get("interior_size", Vector2i(14, 20)) as Vector2i
	var int_zoom: float = float(meta.get("interior_zoom", 1.15))
	_ensure_supermarket_interior_chunk(sz.x, sz.y)
	var exit_y := floori(float(sz.y) * 0.5)
	var exit_tile := Vector2i(sz.x - 2, exit_y)
	var door_tile := Vector2i(sz.x - 1, exit_y)
	var center_pos := WorldPosition.from_meters(sim.region_id, float(sz.x) * 0.5, float(sz.y) * 0.5, 1)
	supermarket_interior = {
		"entity_id": String(b_ent.get("entity_id", "")),
		"size": sz,
		"zoom": int_zoom,
		"prev_zoom": zoom_level,
		"center_pos": center_pos,
		"exit_tile": exit_tile,
		"door_tile": door_tile,
		"return_pos": pawn_ref.pos.duplicate_pos(),
		"floor_id": 1,
	}
	pawn_ref.pos = WorldPosition.from_meters(sim.region_id, float(exit_tile.x) + 0.5, float(exit_tile.y) + 0.5, 1)
	pawn_ref.clear_navigation()
	pawn_ref.set_meta("facing_metric", Vector2(-1.0, 0.0))
	pawn_ref.facing = FloatingOrigin.meters_to_iso(_rotate_local(Vector2(-1.0, 0.0))).normalized()
	if pawn_ref == pawn:
		facing_dir = pawn_ref.facing
	sim.player_pos = pawn_ref.pos.duplicate_pos()
	camera_focus_world_pos = center_pos.duplicate_pos()
	zoom_level = int_zoom
	target_zoom_level = int_zoom
	_zoom_animating = false
	_sm_interior_mesh = null
	_sm_interior_sig.clear()
	last_event_msg = "Entered Supermarket (%dx%dm) · Press [E] at exit door to leave" % [sz.x, sz.y]
	queue_redraw()
	return true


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


func rename_leader(new_name: String) -> void:
	var cleaned := new_name.strip_edges().left(20)
	if cleaned.is_empty():
		cleaned = "Leader"
	leader_name = cleaned
	var leader := Leadership.find_leader(colonists)
	if leader != null:
		leader.display_name = leader_name
	last_event_msg = "%s leads the survivors · %s" % [leader_name, Leadership.get_command_label(colonists)]
	queue_redraw()


func save_game(is_auto: bool = false, path: String = "") -> Dictionary:
	var target := path if path != "" else SaveManager.DEFAULT_SAVE_PATH
	var res := SaveManager.save_to_file(self, target)
	if bool(res.get("ok", false)):
		last_event_msg = "Autosaved colony progress." if is_auto else "Saved colony progress [F5]."
	else:
		last_event_msg = "Save failed: %s" % String(res.get("reason", "unknown"))
	queue_redraw()
	return res


func load_game(path: String = "") -> Dictionary:
	var target := path if path != "" else SaveManager.DEFAULT_SAVE_PATH
	var res := SaveManager.load_from_file(self, target)
	if bool(res.get("ok", false)):
		_autosave_accum = 0.0
		last_event_msg = "Loaded backup save!" if bool(res.get("used_backup", false)) else "Loaded saved colony [F9]."
	else:
		last_event_msg = "Load failed: %s" % String(res.get("reason", "no save"))
	queue_redraw()
	return res


func emit_noise_ripple(wpos: WorldPosition, radius_m: float) -> void:
	if wpos == null or radius_m <= 0.0:
		return
	noise_ripples.append({"pos": wpos.duplicate_pos(), "radius_m": radius_m, "ttl": 0.85, "max_ttl": 0.85})


func get_direct_controlled_pawn() -> ColonistPawn:
	if direct_control_pawn_id != "":
		for cp: ColonistPawn in colonists:
			if cp != null and cp.pawn_id == direct_control_pawn_id and not cp.downed and not cp.on_expedition:
				return cp
	if pawn != null and not pawn.downed and not pawn.on_expedition:
		return pawn
	return Leadership.find_leader(colonists)


func _validate_commander_mode() -> void:
	if not commander_mode:
		return
	var target := get_direct_controlled_pawn()
	if target == null or target.downed or target.on_expedition:
		if target != null:
			target.player_controlled = false
		commander_mode = false
		direct_control_pawn_id = ""
		last_event_msg = "Controlled survivor unavailable · Management Mode"


func recruit_survivor(profile: Dictionary, at_tile: Vector2i = Vector2i(2147483647, 2147483647)) -> ColonistPawn:
	var eid := String(profile.get("entity_id", ""))
	if eid != "":
		for existing in colonists:
			if existing.pawn_id == eid:
				return existing
	if not Leadership.can_recruit(colonists):
		var leader := Leadership.find_leader(colonists)
		last_event_msg = "Command Cap reached (%d/%d) · Earn Renown to lead more survivors" % [Leadership.follower_count(colonists), Leadership.get_command_cap(leader)]
		return null
	if eid != "":
		sim.streamer.set_entity_delta(eid, {"rescued": true})
	var tile := at_tile if at_tile.x != 2147483647 else Vector2i(int(profile.get("tile_x", pawn.get_tile_coords().x)), int(profile.get("tile_y", pawn.get_tile_coords().y)))
	var floor_id := int(profile.get("floor_id", pawn.pos.floor_id))
	var spawn_pos := WorldPosition.from_meters(sim.region_id, float(tile.x) + 0.5, float(tile.y) + 0.5, floor_id)
	var new_pawn := storyteller.build_colonist_from_profile(profile, spawn_pos, colonists.size() + 1)
	new_pawn.loyalty = 85.0
	colonists.append(new_pawn)
	Leadership.add_renown(colonists, Leadership.RENOWN_RESCUE)
	_refresh_window()
	last_event_msg = "%s (%s) joined the colony! (Total: %d)" % [new_pawn.display_name, new_pawn.role_title, colonists.size()]
	queue_redraw()
	return new_pawn


func trigger_storyteller_distress(with_guards: bool = false) -> Dictionary:
	var ev := storyteller.trigger_radio_distress(sim, pawn.pos, zombie_mgr if with_guards else null)
	if ev.has("survivor"):
		var surv := ev["survivor"] as Dictionary
		if with_guards:
			surv["guarded"] = true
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


func persuade_wanderer(candidate: ColonistPawn) -> Dictionary:
	if candidate == null or not pending_wanderers.has(candidate):
		return {"ok": false, "reason": "No candidate"}
	if not Leadership.can_recruit(colonists):
		var leader_cap := Leadership.find_leader(colonists)
		last_event_msg = "Command Cap reached (%d/%d) · Earn Renown to lead more survivors" % [Leadership.follower_count(colonists), Leadership.get_command_cap(leader_cap)]
		return {"ok": false, "reason": last_event_msg}
	var req: Dictionary = candidate.recruit_requirement
	if not req.is_empty():
		var leader := Leadership.find_leader(colonists)
		var req_renown := int(req.get("renown", 0))
		var leader_ren := leader.renown if leader != null else 0
		if leader_ren < req_renown:
			last_event_msg = "%s requires %d Renown to join (have %d)" % [candidate.display_name, req_renown, leader_ren]
			return {"ok": false, "reason": last_event_msg}
		var req_item := String(req.get("item_type", ""))
		var req_cnt := int(req.get("item_count", 0))
		if req_item != "" and req_cnt > 0:
			var sp := sim.get_colony_resource_ledger(zones).get("stockpile", {}) as Dictionary
			var have_cnt := int(sp.get(req_item, 0))
			if have_cnt < req_cnt:
				last_event_msg = "%s requires %d %s in stockpile to join (have %d)" % [candidate.display_name, req_cnt, req_item, have_cnt]
				return {"ok": false, "reason": last_event_msg}
			sim.consume_colony_item(req_item, req_cnt, zones)
	pending_wanderers.erase(candidate)
	candidate.loyalty = 75.0
	colonists.append(candidate)
	_refresh_window()
	last_event_msg = "%s (%s) joined the colony! (Total: %d)" % [candidate.display_name, candidate.role_title, colonists.size()]
	queue_redraw()
	return {"ok": true, "reason": ""}


func accept_wanderer(candidate: ColonistPawn) -> void:
	persuade_wanderer(candidate)


func decline_wanderer(candidate: ColonistPawn) -> void:
	if candidate == null:
		return
	pending_wanderers.erase(candidate)
	last_event_msg = "Declined %s · They moved on." % candidate.display_name
	queue_redraw()


func check_exploration_survivor_offer(newly_explored: int) -> ColonistPawn:
	if newly_explored <= 0 or sim == null or pawn == null:
		return null
	_explored_for_survivor_accum += newly_explored
	if _explored_for_survivor_accum < EXPLORE_CELLS_PER_SURVIVOR_OFFER:
		return null
	if not pending_wanderers.is_empty() or colonists.size() >= ApocalypseStoryteller.MAX_AUTO_COLONISTS:
		return null
	_explored_for_survivor_accum = 0
	var ev := storyteller.trigger_wanderer_joins(sim, pawn.pos, colonists.size() + 1, false)
	var np: ColonistPawn = (ev["wanderer"] if ev.has("wanderer") else ev.get("colonist")) as ColonistPawn
	if np != null:
		if not pending_wanderers.has(np):
			pending_wanderers.append(np)
		last_event_msg = "Survivor discovered while exploring: %s (%s) requests to join!" % [np.display_name, np.role_title]
		queue_redraw()
	return np


func capture_prisoner(raider: ColonistPawn) -> bool:
	if raider == null or prisoners.has(raider):
		return false
	raider.is_prisoner = true
	raider.downed = false
	raider.is_drafted = false
	raider.recruit_progress = 0.0
	raider.loyalty = 35.0
	prisoners.append(raider)
	_refresh_window()
	last_event_msg = "Captured %s (%s) · Guard/convert over time" % [raider.display_name, raider.role_title]
	queue_redraw()
	return true


func trigger_storyteller_wanderer(auto_accept: bool = true) -> ColonistPawn:
	var ev := storyteller.trigger_wanderer_joins(sim, pawn.pos, colonists.size() + 1, false)
	if ev.has("colonist") or ev.has("wanderer"):
		var np: ColonistPawn = (ev["colonist"] if ev.has("colonist") else ev["wanderer"]) as ColonistPawn
		if auto_accept and Leadership.can_recruit(colonists):
			colonists.append(np)
			_refresh_window()
			last_event_msg = String(ev.get("message", ""))
		else:
			if not pending_wanderers.has(np):
				pending_wanderers.append(np)
			if auto_accept:
				var leader := Leadership.find_leader(colonists)
				last_event_msg = "Command Cap reached (%d/%d) · %s waits outside" % [Leadership.follower_count(colonists), Leadership.get_command_cap(leader), np.display_name]
			else:
				last_event_msg = "%s (%s) wants to join the colony!" % [np.display_name, np.role_title]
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
	return false


func set_zoom_target(new_target: float, anchor_px: Vector2) -> void:
	if is_in_supermarket_interior():
		var locked_z := float(supermarket_interior.get("zoom", 1.15))
		zoom_level = locked_z
		target_zoom_level = locked_z
		_zoom_animating = false
		return
	target_zoom_level = clampf(new_target, MIN_LOCAL_ZOOM, MAX_ZOOM)
	zoom_anchor_screen = anchor_px
	_zoom_animating = true
	queue_redraw()


func _step_smooth_zoom(delta: float) -> void:
	if is_in_supermarket_interior():
		var locked_z := float(supermarket_interior.get("zoom", 1.15))
		zoom_level = locked_z
		target_zoom_level = locked_z
		_zoom_animating = false
		return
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
	if colony_hud.is_pointer_over_ui(pos, vp) or minimap.get_rect(vp).has_point(pos):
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
						_invalidate_chunk_cache(cid)
						any_reloaded = true
			if any_reloaded:
				terrain_cache_key.clear()
				queue_redraw()
	_step_smooth_zoom(delta)
	if window_focused and not admin_dialog.visible and not work_menu.visible and not leader_dialog.visible:
		var dir := Input.get_vector("ui_left", "ui_right", "ui_up", "ui_down")
		dir += Vector2(int(Input.is_physical_key_pressed(KEY_D)) - int(Input.is_physical_key_pressed(KEY_A)),
				int(Input.is_physical_key_pressed(KEY_S)) - int(Input.is_physical_key_pressed(KEY_W)))
		if commander_mode and not tactical_paused:
			var ctrl_pawn := get_direct_controlled_pawn()
			if ctrl_pawn != null and not ctrl_pawn.downed and not ctrl_pawn.on_expedition:
				if dir != Vector2.ZERO:
					ctrl_pawn.clear_navigation()
					var move_m := _screen_delta(dir)
					ColonistStepper.move_pawn_direct(self, ctrl_pawn, move_m, delta * sim_time_scale, Input.is_key_pressed(KEY_SHIFT))
				else:
					if ctrl_pawn.state == ColonistPawn.State.MOVING and ctrl_pawn.nav_path_tiles.is_empty():
						ctrl_pawn.state = ColonistPawn.State.IDLE
					if camera_focus_world_pos.distance_meters_to(ctrl_pawn.pos) > 0.01:
						_focus_camera(ctrl_pawn.pos)
		else:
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
		if autosave_enabled and get_tree() != null and get_tree().current_scene == self:
			_autosave_accum += delta
			if _autosave_accum >= SaveManager.AUTOSAVE_INTERVAL_SEC:
				_autosave_accum = 0.0
				save_game(true)
		if raid_alert_timer > 0.0:
			raid_alert_timer = maxf(0.0, raid_alert_timer - dt)
		for ti in range(combat_tracers.size() - 1, -1, -1):
			combat_tracers[ti]["ttl"] = float(combat_tracers[ti]["ttl"]) - delta
			if float(combat_tracers[ti]["ttl"]) <= 0.0:
				combat_tracers.remove_at(ti)
		for ri in range(noise_ripples.size() - 1, -1, -1):
			noise_ripples[ri]["ttl"] = float(noise_ripples[ri]["ttl"]) - delta
			if float(noise_ripples[ri]["ttl"]) <= 0.0:
				noise_ripples.remove_at(ri)
		zones.step_crops(dt)
		_step_colonist(dt)
		var car_msgs: Array[String] = factions_mgr.step_caravans(dt, sim, colonists, exploration, power_mgr, zombie_mgr)
		if not car_msgs.is_empty():
			last_event_msg = car_msgs[car_msgs.size() - 1]
		_fog_refresh_accum += dt
		if _fog_refresh_accum >= 0.2:
			_fog_refresh_accum = 0.0
			var newly_exp: int = _pending_newly_explored
			_pending_newly_explored = 0
			if elapsed > 1.0 and newly_exp > 0:
				check_exploration_survivor_offer(newly_exp)
			progression.evaluate(self)
		_validate_commander_mode()
		sim.player_pos = pawn.pos
		_sync_all_indoor_buildings()
		var st_ev := storyteller.step(dt, sim, colonists, zones, sim.streamer.placed_structures.size(), zombie_mgr)
		if storyteller.survival_days > last_renown_day:
			Leadership.add_renown(colonists, Leadership.RENOWN_NEW_DAY * (storyteller.survival_days - last_renown_day))
			last_renown_day = storyteller.survival_days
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
			var new_c := st_ev["colonist"] as ColonistPawn
			if Leadership.can_recruit(colonists):
				colonists.append(new_c)
				last_event_msg = String(st_ev.get("message", ""))
			else:
				if not pending_wanderers.has(new_c):
					pending_wanderers.append(new_c)
				var leader := Leadership.find_leader(colonists)
				last_event_msg = "Command Cap reached (%d/%d) · %s waits outside" % [Leadership.follower_count(colonists), Leadership.get_command_cap(leader), new_c.display_name]
			_refresh_window()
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
	if is_in_supermarket_interior():
		return
	queue_redraw()
	var previous := camera_focus_world_pos.to_chunk_key().to_id()
	camera_focus_world_pos.east_mm += roundi(meters.x * 1000)
	camera_focus_world_pos.north_mm += roundi(meters.y * 1000)
	if not is_strategic_zoom() and camera_focus_world_pos.to_chunk_key().to_id() != previous:
		_refresh_window()
	if sim.floating_origin.update_for_camera(camera_focus_world_pos):
		_reposition_physics_bodies_after_origin_shift()


func _focus_camera(pos: WorldPosition) -> void:
	if is_in_supermarket_interior():
		var cpos := supermarket_interior.get("center_pos") as WorldPosition
		if cpos != null:
			camera_focus_world_pos = cpos.duplicate_pos()
		return
	if camera_focus_world_pos != null and sim != null and sim.streamer is AsyncChunkStreamer:
		if camera_focus_world_pos.to_chunk_key().chebyshev_distance(pos.to_chunk_key()) > 4:
			(sim.streamer as AsyncChunkStreamer).invalidate_generation()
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


func _on_vehicle_salvaged(vid: String) -> void:
	parked_vehicles.erase(vid)
	claimed_vehicles.erase(vid)
	queue_redraw()


func _refresh_window() -> void:
	if is_in_supermarket_interior():
		return
	var stream := sim.streamer as AsyncChunkStreamer
	stream.anchored_chunks.clear()
	var keys := zones.get_anchored_chunk_keys()
	for pr_pawn in prisoners:
		if pr_pawn != null:
			keys.append(pr_pawn.get_chunk_key())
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
	for c_r: ColonistPawn in colonists:
		if c_r != null and c_r.has_meta("recon_target_tile"):
			Exploration.step_scout_recon_continuation(self, c_r)
	_pending_newly_explored += exploration.refresh_visibility(sim, colonists)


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
