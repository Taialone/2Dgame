extends SceneTree
## Reproducible OpenGL proof of placement, autonomous construction, status, and routes.

const MapScene = preload("res://scenes/world_m3_map.tscn")


func _initialize() -> void:
	call_deferred("run")


func point(scene: Node2D, tile: Vector2i) -> Vector2:
	return scene._screen_pos(WorldPosition.new(scene.sim.region_id, tile.x * 1000 + 500, tile.y * 1000 + 500))


func click(scene: Node2D, tile: Vector2i, pressed: bool) -> void:
	var event := InputEventMouseButton.new()
	event.position = point(scene, tile)
	event.button_index = MOUSE_BUTTON_LEFT
	event.pressed = pressed
	scene._unhandled_input(event)


func capture(scene: Node2D, name: String) -> void:
	scene.queue_redraw()
	await process_frame
	await RenderingServer.frame_post_draw
	var path := ProjectSettings.globalize_path("res://.integration/controls_%s.png" % name)
	var error := root.get_texture().get_image().save_png(path)
	if error != OK:
		push_error("Capture failed: " + path)
		quit(1)
	print("SAVED: ", path)


func run() -> void:
	root.size = Vector2i(1440, 900)
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("res://.integration"))
	var scene := MapScene.instantiate() as Node2D
	scene.initial_position = WorldPosition.from_meters("vietnam", 1005.5, 1275.5)
	root.add_child(scene)
	scene._load_world_mode(false)
	scene.set_process(false)
	scene.set_process_unhandled_input(false)
	scene.set_process_unhandled_key_input(false)
	scene.tactical_paused = true
	scene.show_debug_grid = false
	scene.zombie_mgr.zombies.clear()
	scene.sim.streamer.ground_items.clear()
	for y in range(10, 32):
		for x in range(10, 34):
			scene.sim.streamer.set_tile_override(scene.sim.region_id, x, y, 0, ChunkData.TileType.GRASS)
			scene.sim.streamer.mark_tree_cleared(scene.sim.region_id, x, y, 0)
	scene.pawn.pos = WorldPosition.from_meters(scene.sim.region_id, 19.5, 21.5)
	scene.sim.player_pos = scene.pawn.pos
	scene._focus_camera(WorldPosition.from_meters(scene.sim.region_id, 22.5, 20.5))
	scene.sim.spawn_ground_item("wood", 25, Vector2i(18, 21))
	scene._invalidate_terrain_cache()
	scene.colony_hud.active_category = ColonyHud.ArchitectCategory.STRUCTURE
	scene.colony_hud.selected_tool_id = "bp_wood_wall"
	scene.placement = "bp_wood_wall"
	await process_frame
	click(scene, Vector2i(20, 18), true)
	scene.mouse_screen_pos = point(scene, Vector2i(24, 18))
	scene.last_event_msg = "Drag a wall line · Green: valid · Right-click / Esc: exit tool"
	await capture(scene, "placement")
	click(scene, Vector2i(24, 18), false)
	scene.placement = ""
	scene.colony_hud.selected_tool_id = ""
	scene.mouse_screen_pos = point(scene, Vector2i(22, 18))
	await capture(scene, "paused_blueprints")
	scene.tactical_paused = false
	for i in 400:
		scene._step_colonist(0.1)
	var built := 0
	for x in range(20, 25):
		if scene.sim.streamer.get_tile_at(scene.sim.region_id, x, 18, 0) == ChunkData.TileType.WALL:
			built += 1
	if built != 5:
		push_error("Expected five autonomously built walls, got %d" % built)
		scene.free()
		quit(1)
		return
	# Leave one unfunded plan to expose the actual waiting reason on hover.
	scene.placement = "bp_wood_wall"
	click(scene, Vector2i(25, 18), true)
	click(scene, Vector2i(25, 18), false)
	scene.placement = ""
	scene._step_colonist(0.1)
	scene._order_move(Vector2i(24, 23))
	scene.last_event_msg = "5 walls built automatically · Selected colonist route shown in cyan"
	await capture(scene, "built_and_route")
	scene.sim.streamer.set_tile_override(scene.sim.region_id, 23, 22, 0, ChunkData.TileType.WATER)
	scene._invalidate_terrain_cache()
	scene.placement = "bp_wood_wall"
	scene.mouse_screen_pos = point(scene, Vector2i(23, 22))
	await capture(scene, "blocked_placement")
	scene.free()
	print("Controls OpenGL PASS: five walls built through normal jobs")
	quit(0)
