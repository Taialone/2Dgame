extends SceneTree

const MapScene = preload("res://scenes/world_m3_map.tscn")
const Navigation = preload("res://src/colony/pawn/colony_navigation.gd")

var failures := 0


func _initialize() -> void:
	call_deferred("run")


func check(ok: bool, msg: String) -> void:
	if not ok:
		failures += 1
		push_error("ASSERT FAILED: " + msg)
		print("FAIL: " + msg)


func _key_event(keycode: Key) -> InputEventKey:
	var ev := InputEventKey.new()
	ev.physical_keycode = keycode
	ev.keycode = keycode
	ev.pressed = true
	return ev


func _mouse_btn(pos: Vector2, button: MouseButton, pressed: bool, shift: bool = false, alt: bool = false) -> InputEventMouseButton:
	var ev := InputEventMouseButton.new()
	ev.position = pos
	ev.global_position = pos
	ev.button_index = button
	ev.pressed = pressed
	ev.shift_pressed = shift
	ev.alt_pressed = alt
	return ev


func _mouse_motion(pos: Vector2, mask: int = 0) -> InputEventMouseMotion:
	var ev := InputEventMouseMotion.new()
	ev.position = pos
	ev.global_position = pos
	ev.button_mask = mask
	return ev


func _tile_screen(scene: Node2D, tile: Vector2i) -> Vector2:
	return scene._screen_pos(WorldPosition.new(scene.sim.region_id, tile.x * 1000 + 500, tile.y * 1000 + 500, scene.pawn.pos.floor_id))


func run() -> void:
	root.size = Vector2i(1440, 900)
	var scene := MapScene.instantiate() as Node2D
	scene.initial_position = WorldPosition.from_meters("vietnam", 1005.5, 1275.5)
	root.add_child(scene)
	scene._load_world_mode(false)
	scene.zombie_mgr.zombies.clear()
	scene.tactical_paused = true
	await process_frame

	var vp := scene.get_viewport_rect().size
	var center_px := vp * 0.5

	# ------------------------------------------------------------------
	# 1. Edge scrolling + Pause panning + HUD priority + Focus/Exit stop
	# ------------------------------------------------------------------
	scene._focus_camera(WorldPosition.from_meters(scene.sim.region_id, 20.5, 20.5))
	var cam_before := scene.camera_focus_world_pos.duplicate_pos() as WorldPosition
	scene.mouse_in_window = true
	scene.window_focused = true
	scene.mouse_screen_pos = Vector2(4.0, vp.y * 0.5) # Left edge
	var left_dir: Vector2 = scene.compute_edge_scroll_dir(scene.mouse_screen_pos, vp)
	check(left_dir == Vector2(-1, 0), "Left edge scroll vector detected")
	var corner_dir: Vector2 = scene.compute_edge_scroll_dir(Vector2(vp.x - 4.0, 4.0), vp)
	check(corner_dir == Vector2(1, -1), "Top-right corner produces diagonal scroll vector")
	check(scene.compute_edge_scroll_dir(center_px, vp) == Vector2.ZERO, "Center of screen produces zero edge scroll")
	check(scene.compute_edge_scroll_dir(Vector2(18.0, 18.0), vp) == Vector2.ZERO, "HUD top-left box suppresses edge scroll")
	check(scene.compute_edge_scroll_dir(Vector2(300.0, vp.y - 36.0), vp) == Vector2.ZERO, "Bottom HUD strip suppresses edge scroll")
	check(scene.compute_edge_scroll_dir(Vector2(300.0, vp.y - 4.0), vp) == Vector2(0, 1), "Outer 18px bottom edge scrolls downward cleanly")

	# Edge pan while tactical_paused == true
	scene._unhandled_input(_mouse_motion(Vector2(vp.x - 4.0, vp.y * 0.5)))
	for _i in 10:
		scene._process(0.05)
	check(scene.camera_focus_world_pos.distance_meters_to(cam_before) > 1.0, "Edge scroll pans camera smoothly even while paused")

	# Window mouse exit & focus loss stop edge scrolling immediately
	var cam_mid := scene.camera_focus_world_pos.duplicate_pos() as WorldPosition
	scene._notification(Node.NOTIFICATION_WM_MOUSE_EXIT)
	scene._process(0.1)
	check(scene.camera_focus_world_pos.distance_meters_to(cam_mid) == 0.0, "Cursor leaving window stops edge scrolling")
	scene._notification(Node.NOTIFICATION_WM_MOUSE_ENTER)
	scene._notification(Node.NOTIFICATION_APPLICATION_FOCUS_OUT)
	scene._process(0.1)
	check(scene.camera_focus_world_pos.distance_meters_to(cam_mid) == 0.0, "Window focus loss stops edge scrolling")
	scene._notification(Node.NOTIFICATION_APPLICATION_FOCUS_IN)
	scene.mouse_screen_pos = center_px

	# ------------------------------------------------------------------
	# 2. Q / E 90° isometric rotation + tile cursor + blueprint parity
	# ------------------------------------------------------------------
	scene.camera_rotation = 0
	var focus_tile := Vector2i(20, 20)
	scene._focus_camera(WorldPosition.new(scene.sim.region_id, focus_tile.x * 1000 + 500, focus_tile.y * 1000 + 500, 0))
	for step_rot in [1, 2, 3, 0]:
		scene._unhandled_key_input(_key_event(KEY_E))
		check(scene.camera_rotation == step_rot, "KEY_E rotates right 90° step -> %d" % step_rot)
		check(scene._screen_tile(center_px) == focus_tile, "Center screen tile remains pinned after E rotation %d" % step_rot)
	scene._unhandled_key_input(_key_event(KEY_Q))
	check(scene.camera_rotation == 3, "KEY_Q rotates left 90° (0 -> 3)")
	scene._unhandled_key_input(_key_event(KEY_E))
	check(scene.camera_rotation == 0, "KEY_E returns 3 -> 0")

	# Prepare clear 16x16 yard and built house with closed door
	for y in range(10, 32):
		for x in range(10, 32):
			scene.sim.streamer.set_tile_override(scene.sim.region_id, x, y, 0, ChunkData.TileType.GRASS)
			scene.sim.streamer.mark_tree_cleared(scene.sim.region_id, x, y, 0)
	# House walls (18..24, 14..20), door at (21, 20), interior floor (19..23, 15..19)
	for x in range(18, 25):
		scene.sim.streamer.set_tile_override(scene.sim.region_id, x, 14, 0, ChunkData.TileType.WALL)
		scene.sim.streamer.set_tile_override(scene.sim.region_id, x, 20, 0, ChunkData.TileType.WALL)
	for y in range(15, 20):
		scene.sim.streamer.set_tile_override(scene.sim.region_id, 18, y, 0, ChunkData.TileType.WALL)
		scene.sim.streamer.set_tile_override(scene.sim.region_id, 24, y, 0, ChunkData.TileType.WALL)
	for y in range(15, 20):
		for x in range(19, 24):
			scene.sim.streamer.set_tile_override(scene.sim.region_id, x, y, 0, ChunkData.TileType.FLOOR)
	var bp_door: Dictionary = scene.blueprints.place_blueprint(scene.sim.region_id, Vector2i(21, 20), BlueprintManager.BuildableKind.WOOD_DOOR, 0)
	scene.blueprints.complete_blueprint(bp_door, scene.sim)
	var house_ck := WorldPosition.new(scene.sim.region_id, 21500, 17500, 0).to_chunk_key()
	ChunkColliderBuilder.rebuild_chunk_collider_and_nav(scene.sim, house_ck, scene.physics_root, scene.chunk_bodies)
	scene.room_detector.recompute_rooms_around(scene.sim, Vector2i(21, 17), 0)
	check(scene.room_detector.has_roof_at(Vector2i(21, 17)), "Enclosed house detected with interior roof")

	# Verify mouse pick, Alt+Inspect, and Blueprint placement at ALL 4 rotations
	var probe_tiles: Array[Vector2i] = [Vector2i(21, 21), Vector2i(22, 19), Vector2i(17, 17), Vector2i(25, 18)]
	for rot_i in 4:
		scene.camera_rotation = rot_i
		var probe: Vector2i = probe_tiles[rot_i]
		var probe_scr := _tile_screen(scene, probe)
		check(scene._screen_tile(probe_scr) == probe, "Mouse screen-to-tile roundtrip matches at rot=%d" % rot_i)
		scene._unhandled_input(_mouse_btn(probe_scr, MOUSE_BUTTON_LEFT, true, false, true))
		scene._unhandled_input(_mouse_btn(probe_scr, MOUSE_BUTTON_LEFT, false, false, true))
		check(Vector2i(int(scene.last_inspection.get("tile_x", -99)), int(scene.last_inspection.get("tile_y", -99))) == probe, "Alt+Click inspection matches rotated tile at rot=%d" % rot_i)
		# Place a wood floor blueprint via mouse at this rotation
		var bp_tile := Vector2i(14 + rot_i, 22)
		var bp_scr := _tile_screen(scene, bp_tile)
		scene.placement = "bp_wood_floor"
		scene.colony_hud.selected_tool_id = "bp_wood_floor"
		scene._unhandled_input(_mouse_btn(bp_scr, MOUSE_BUTTON_LEFT, true))
		scene._unhandled_input(_mouse_btn(bp_scr, MOUSE_BUTTON_LEFT, false))
		check(scene.blueprints.has_blueprint_at(scene.sim.region_id, bp_tile, 0), "Mouse blueprint placed on exact tile at rot=%d" % rot_i)
		scene.blueprints.cancel_blueprint(scene.sim, bp_tile, 0)
	scene.placement = ""
	scene.colony_hud.selected_tool_id = ""
	scene.camera_rotation = 0

	# ------------------------------------------------------------------
	# 3. AoE Multi-Select Outside -> Draft Group Move Through Door -> Rotations
	#    + Undraft Auto Haul Wood Through Door + Unreachable Reason Feedback
	# ------------------------------------------------------------------
	scene.pawn.pos = WorldPosition.from_meters(scene.sim.region_id, 20.5, 22.5)
	scene.sim.player_pos = scene.pawn.pos
	scene.pawn.is_selected = false
	var second := scene.recruit_survivor({"entity_id": "test_mai", "display_name": "Mai"}, Vector2i(22, 22)) as ColonistPawn
	second.is_selected = false
	scene._focus_camera(WorldPosition.from_meters(scene.sim.region_id, 21.5, 19.5))

	# Box-select BOTH colonists outside in one drag gesture
	var s1: Vector2 = scene._screen_pos(scene.pawn.pos)
	var s2: Vector2 = scene._screen_pos(second.pos)
	var box_min := Vector2(minf(s1.x, s2.x) - 24.0, minf(s1.y, s2.y) - 48.0)
	var box_max := Vector2(maxf(s1.x, s2.x) + 24.0, maxf(s1.y, s2.y) + 16.0)
	scene._unhandled_input(_mouse_btn(box_min, MOUSE_BUTTON_LEFT, true))
	scene._unhandled_input(_mouse_motion(box_max, MOUSE_BUTTON_MASK_LEFT))
	scene._unhandled_input(_mouse_btn(box_max, MOUSE_BUTTON_LEFT, false))
	check(scene.pawn.is_selected and second.is_selected, "AoE drag box selects both colonists outside the house")

	# Toggle Draft on group via KEY_R and right-click inside room (21, 17)
	scene._unhandled_key_input(_key_event(KEY_R))
	check(scene.pawn.is_drafted and second.is_drafted, "KEY_R drafts all selected colonists")
	scene.tactical_paused = false
	var inside_goal := Vector2i(21, 17)
	scene._unhandled_input(_mouse_btn(_tile_screen(scene, inside_goal), MOUSE_BUTTON_RIGHT, true))
	scene._unhandled_input(_mouse_btn(_tile_screen(scene, inside_goal), MOUSE_BUTTON_RIGHT, false))
	check(not scene.pawn.nav_path_tiles.is_empty() and not second.nav_path_tiles.is_empty(), "Drafted group receives paths inside the room")

	for _step_i in 180:
		scene._step_colonist(0.1)
		if scene.room_detector.has_roof_at(scene.pawn.get_tile_coords()) and scene.room_detector.has_roof_at(second.get_tile_coords()):
			if scene.pawn.nav_path_tiles.is_empty() and second.nav_path_tiles.is_empty():
				break
	check(scene.sim.streamer.get_tile_at(scene.sim.region_id, 21, 20, 0) == ChunkData.TileType.DOOR_OPEN, "Door opened automatically without pressing E")
	check(scene.room_detector.has_roof_at(scene.pawn.get_tile_coords()) and scene.room_detector.has_roof_at(second.get_tile_coords()), "Both drafted colonists walked through door into the room")

	# Check roof cutaway hides interior roof & selectable on ALL 4 rotations
	scene._sync_all_indoor_buildings()
	for rot_i in 4:
		scene.camera_rotation = rot_i
		check(scene._should_hide_roof_at(21, 17), "Indoor roof cutaway active at rot=%d" % rot_i)
		scene.pawn.is_selected = false
		second.is_selected = false
		scene._unhandled_input(_mouse_btn(scene._screen_pos(scene.pawn.pos) - Vector2(0, 22), MOUSE_BUTTON_LEFT, true))
		scene._unhandled_input(_mouse_btn(scene._screen_pos(scene.pawn.pos) - Vector2(0, 22), MOUSE_BUTTON_LEFT, false))
		check(scene.pawn.is_selected, "Colonist #1 remains clickable inside room at rot=%d" % rot_i)
		scene._unhandled_input(_mouse_btn(scene._screen_pos(second.pos) - Vector2(0, 22), MOUSE_BUTTON_LEFT, true, true))
		scene._unhandled_input(_mouse_btn(scene._screen_pos(second.pos) - Vector2(0, 22), MOUSE_BUTTON_LEFT, false, true))
		check(second.is_selected, "Colonist #2 remains clickable inside room at rot=%d" % rot_i)
	scene.camera_rotation = 0

	# Un-draft via KEY_R, close door again, place Stockpile inside house & Wood outside -> autonomous haul through door
	scene._unhandled_key_input(_key_event(KEY_R))
	check(not scene.pawn.is_drafted and not second.is_drafted, "Un-drafting restores autonomous schedule & work mode")
	scene.sim.streamer.set_tile_override(scene.sim.region_id, 21, 20, 0, ChunkData.TileType.DOOR_CLOSED)
	ChunkColliderBuilder.rebuild_chunk_collider_and_nav(scene.sim, house_ck, scene.physics_root, scene.chunk_bodies)
	var stock_tile := Vector2i(21, 16)
	scene.zones.paint_rect(stock_tile, stock_tile, ZoneManager.ZoneType.STOCKPILE, 0)
	var wood_tile := Vector2i(21, 23)
	scene.sim.spawn_ground_item("wood", 12, wood_tile, 0)
	for _h in 240:
		scene._step_colonist(0.1)
		if int(scene.sim.get_colony_resource_ledger(scene.zones)["stockpile"].get("wood", 0)) >= 12:
			break
	check(int(scene.sim.get_colony_resource_ledger(scene.zones)["stockpile"].get("wood", 0)) >= 12, "Undrafted colonist hauled outdoor wood through closed door into indoor stockpile")
	check(scene.sim.streamer.get_tile_at(scene.sim.region_id, 21, 20, 0) == ChunkData.TileType.DOOR_OPEN, "Door opened automatically during autonomous work haul")

	# Combat LOS & collision invariant check: wall still blocks LOS even when cutaway/faded
	var los_a := WorldPosition.from_meters(scene.sim.region_id, 21.5, 13.5, 0)
	var los_b := WorldPosition.from_meters(scene.sim.region_id, 21.5, 16.5, 0)
	check(not ColonyCombatResolver.has_line_of_sight(scene.sim, los_a, los_b), "Wall still blocks combat LOS when cutaway/occlusion visual is active")

	# Unreachable destination feedback & clean completion
	var sealed_center := Vector2i(28, 28)
	for dy in range(-1, 2):
		for dx in range(-1, 2):
			if dx != 0 or dy != 0:
				scene.sim.streamer.set_tile_override(scene.sim.region_id, sealed_center.x + dx, sealed_center.y + dy, 0, ChunkData.TileType.WALL)
	scene.pawn.is_selected = true
	second.is_selected = false
	scene.pawn.is_drafted = true
	scene._unhandled_input(_mouse_btn(_tile_screen(scene, sealed_center), MOUSE_BUTTON_RIGHT, true))
	scene._unhandled_input(_mouse_btn(_tile_screen(scene, sealed_center), MOUSE_BUTTON_RIGHT, false))
	check(scene.pawn.nav_path_tiles.is_empty() and scene.pawn.state == ColonistPawn.State.IDLE, "Unreachable move target terminates cleanly without getting stuck")
	check(scene.last_event_msg.contains("Không có đường tới"), "Unreachable target shows clear Vietnamese reason to player")

	# ------------------------------------------------------------------
	# 4. P1/P2 Regression Checks + Right-Click Crate Looting Without E
	# ------------------------------------------------------------------
	var first_pawn: ColonistPawn = scene.colonists[0]
	# P1: Attack target belongs strictly to ordered pawn, never stolen on selection change
	first_pawn.clear_navigation()
	second.clear_navigation()
	first_pawn.pos = WorldPosition.from_meters(scene.sim.region_id, 12.5, 24.5)
	second.pos = WorldPosition.from_meters(scene.sim.region_id, 18.5, 24.5)
	first_pawn.is_drafted = true
	second.is_drafted = true
	first_pawn.is_selected = true
	second.is_selected = false
	scene.pawn = first_pawn
	scene._focus_camera(WorldPosition.from_meters(scene.sim.region_id, 14.5, 24.5))
	scene.zombie_mgr.zombies.clear()
	var z_target := {
		"id": "p1_z",
		"pos": WorldPosition.from_meters(scene.sim.region_id, 15.5, 24.5),
		"facing": Vector2(-1, 0),
		"state": "wander",
		"hp": 40,
		"max_hp": 40,
		"hit_cd": 5.0,
		"trap_cd": 0.0,
		"wander_timer": 5.0,
		"wander_dir": Vector2.ZERO,
		"variant": 0,
	}
	scene.zombie_mgr.zombies.append(z_target)
	var z_scr: Vector2 = _tile_screen(scene, Vector2i(15, 24))
	scene._unhandled_input(_mouse_btn(z_scr, MOUSE_BUTTON_RIGHT, true))
	scene._unhandled_input(_mouse_btn(z_scr, MOUSE_BUTTON_RIGHT, false))
	check(first_pawn.attack_target.get("id", "") == "p1_z", "P1: Ordered pawn A receives attack_target on click")
	check(second.attack_target.is_empty(), "P1: Unselected drafted pawn B does not receive A's attack_target")
	# Switch selection & map.pawn to B without issuing an attack order to B
	first_pawn.is_selected = false
	second.is_selected = true
	scene.pawn = second
	scene._step_colonist(0.1)
	check(second.attack_target.is_empty() and second.nav_path_tiles.is_empty(), "P1: Switching map.pawn to B does not hijack A's attack order")
	check(first_pawn.attack_target.get("id", "") == "p1_z", "P1: Pawn A keeps its own attack target after deselection")

	# P2 (Expedition): on_expedition pawn does not block construction at old tile
	second.on_expedition = true
	var exp_tile := second.get_tile_coords()
	check(not scene._construction_site_occupied(exp_tile, second.pos.floor_id), "P2: Pawn away on expedition does not block construction site")
	second.on_expedition = false

	# P2 (Cross-floor zombies): Zombie on floor 0 cannot target/damage colonists on floor 1
	first_pawn.pos = WorldPosition.from_meters(scene.sim.region_id, 10.5, 10.5, 1)
	second.pos = WorldPosition.from_meters(scene.sim.region_id, 10.5, 11.5, 1)
	var z_floor := {
		"id": "p2_floor_z",
		"pos": WorldPosition.from_meters(scene.sim.region_id, 10.5, 10.5, 0),
		"facing": Vector2(1, 0),
		"state": "wander",
		"hp": 40,
		"max_hp": 40,
		"hit_cd": 0.0,
		"trap_cd": 0.0,
		"wander_timer": 5.0,
		"wander_dir": Vector2.ZERO,
		"variant": 0,
	}
	scene.zombie_mgr.zombies.clear()
	scene.zombie_mgr.zombies.append(z_floor)
	scene.zombie_mgr.update_colony(scene.sim, 1.0, [first_pawn, second], scene.room_detector, scene.physics_root, scene.chunk_bodies)
	check(first_pawn.hp == 100 and second.hp == 100 and not first_pawn.downed, "P2: Floor-0 zombie cannot target or damage colonists on floor 1")

	# Crate looting via right-click (without pressing E)
	scene.zombie_mgr.zombies.clear()
	first_pawn.pos = WorldPosition.from_meters(scene.sim.region_id, 0.5, 8.5, 0)
	first_pawn.is_drafted = false
	first_pawn.is_selected = true
	second.is_selected = false
	scene.pawn = first_pawn
	var crate_tile := Vector2i(-999, -999)
	for ent: Dictionary in scene.sim.streamer.find_entities_near(first_pawn.pos, 40.0):
		if String(ent.get("kind", "")) == "crate" and not bool(ent.get("looted", false)):
			crate_tile = Vector2i(int(ent["tile_x"]), int(ent["tile_y"]))
			break
	if crate_tile.x != -999:
		first_pawn.clear_navigation()
		first_pawn.pos = WorldPosition.from_meters(scene.sim.region_id, float(crate_tile.x) - 0.5, float(crate_tile.y) + 0.5, 0)
		scene._focus_camera(first_pawn.pos)
		var prev_inv: int = scene.sim.player_inventory.size()
		var c_scr: Vector2 = _tile_screen(scene, crate_tile)
		scene._unhandled_input(_mouse_btn(c_scr, MOUSE_BUTTON_RIGHT, true))
		scene._unhandled_input(_mouse_btn(c_scr, MOUSE_BUTTON_RIGHT, false))
		for _lc in 30:
			if scene.sim.player_inventory.size() > prev_inv:
				break
			scene._step_colonist(0.1)
		check(scene.sim.player_inventory.size() > prev_inv, "Right-clicking crate loots items into inventory without pressing E")

	scene.free()
	print("RIMWORLD_AOE_CONTROLS ", "PASS" if failures == 0 else "FAIL", " (", failures, " failures)")
	quit(0 if failures == 0 else 1)
