extends SceneTree

func _initialize() -> void:
	call_deferred("capture")

func capture() -> void:
	root.size = Vector2i(1440, 900)
	var scene = load("res://scenes/world_m1_debug.tscn").instantiate()
	root.add_child(scene)
	await process_frame
	await process_frame
	await RenderingServer.frame_post_draw
	assert(root.get_texture().get_image().save_png("res://previews/m1-topdown.png") == OK)
	print("CAPTURE M1 TOPDOWN OK")
	scene.top_down_mode = false
	scene.queue_redraw()
	await process_frame
	await RenderingServer.frame_post_draw
	assert(root.get_texture().get_image().save_png("res://previews/m1-iso.png") == OK)
	print("CAPTURE M1 ISO OK")
	scene._load_mode(true)
	var campus_safe: Vector2i = scene._find_nearest_walkable(1015, 1265)
	scene.sim.player_pos = WorldPosition.from_meters("asia_uit_sample", float(campus_safe.x) + 0.5, float(campus_safe.y) + 0.5, 0)
	scene.sim.streamer.update_center(scene.sim.player_pos.to_chunk_key())
	scene.top_down_mode = true
	scene.zoom_level = 0.65
	scene.queue_redraw()
	await process_frame
	await RenderingServer.frame_post_draw
	assert(root.get_texture().get_image().save_png("res://previews/m2-uit-topdown.png") == OK)
	print("CAPTURE M2 UIT TOPDOWN OK")
	scene.top_down_mode = false
	scene.zoom_level = 0.85
	scene.queue_redraw()
	await process_frame
	await RenderingServer.frame_post_draw
	assert(root.get_texture().get_image().save_png("res://previews/m2-uit-iso.png") == OK)
	print("CAPTURE M2 UIT ISO OK")
	scene.queue_free()
	await process_frame
	quit(0)
