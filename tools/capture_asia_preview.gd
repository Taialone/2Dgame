extends SceneTree
## Bounded OpenGL real-render capture for the Pan-Asia map & procedural Asian cities.

const M3Scene = preload("res://scenes/world_m3_map.tscn")
const Coordinates = preload("res://src/world/core/uit_coordinates.gd")


func _initialize() -> void:
	call_deferred("capture")


func capture() -> void:
	root.size = Vector2i(1440, 900)
	var scene := M3Scene.instantiate()
	scene.initial_position = WorldPosition.from_meters("vietnam", 1005.5, 1275.5)
	root.add_child(scene)

	for _i in 20:
		await process_frame
	if scene.sim.streamer is AsyncChunkStreamer:
		(scene.sim.streamer as AsyncChunkStreamer).wait_for_all_pending()

	var reader := scene.sim.streamer.reader as RegionPackReader

	# 1. Full Asia Continental Strategic View (centered near western China / central Asia)
	var asia_center := Coordinates.from_google_maps("34.0, 96.0", reader.metadata)
	scene._focus_camera(asia_center)
	scene.zoom_level = 0.0000032
	scene.target_zoom_level = 0.0000032
	scene.queue_redraw()
	await process_frame
	await RenderingServer.frame_post_draw
	var img_cont := root.get_texture().get_image()
	assert(img_cont.save_png("res://previews/asia-strategic-continent.png") == OK)
	print("CAPTURE: Asia Continent ", img_cont.get_size())

	# 2. East / Southeast Asia Regional Strategic View
	var se_center := Coordinates.from_google_maps("18.5, 108.0", reader.metadata)
	scene._focus_camera(se_center)
	scene.zoom_level = 0.000022
	scene.target_zoom_level = 0.000022
	scene.queue_redraw()
	await process_frame
	await RenderingServer.frame_post_draw
	var img_reg := root.get_texture().get_image()
	assert(img_reg.save_png("res://previews/asia-strategic-seasia.png") == OK)
	print("CAPTURE: SE Asia Regional ", img_reg.get_size())

	# 3. Teleport Colonist to Tokyo & capture Isometric street-level view
	scene.zoom_level = 1.0
	scene.target_zoom_level = 1.0
	scene.admin_pawn.button_pressed = true
	scene.admin_input.text = "35.6762, 139.6503"
	await scene._submit_admin()
	for _j in 30:
		scene.sim.streamer.wait_for_all_pending()
		await process_frame
	scene._sync_physics_bodies_for_loaded_chunks()
	scene.queue_redraw()
	await process_frame
	await RenderingServer.frame_post_draw
	var img_tokyo := root.get_texture().get_image()
	assert(img_tokyo.save_png("res://previews/asia-tokyo-iso.png") == OK)
	print("CAPTURE: Tokyo Iso ", img_tokyo.get_size(), " pawn=", scene.pawn.pos.to_tile_coords())

	scene.queue_free()
	await process_frame
	quit(0)
