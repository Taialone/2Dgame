extends SceneTree
## Bounded OpenGL real-render capture for Milestone 3 (world_m3_map.tscn).
## Run with: Godot_v4.7.2-stable_win64_console.exe --path . --audio-driver Dummy --script tools/capture_m3_preview.gd

const M3Scene = preload("res://scenes/world_m3_map.tscn")


func _initialize() -> void:
	call_deferred("capture")


func capture() -> void:
	root.size = Vector2i(1440, 900)
	var scene := M3Scene.instantiate()
	scene.initial_position = WorldPosition.from_meters("vietnam", 1005.5, 1275.5)
	root.add_child(scene)
	var prefix := "m4" if "--m4" in OS.get_cmdline_user_args() else "m3"

	# 1. Capture real-world UIT / VNU-HCM Isometric view + simulated OSM inspection click
	scene.isometric_mode = true
	scene.zoom_level = 1.0
	for _i in 20:
		await process_frame
	if scene.sim.streamer is AsyncChunkStreamer:
		(scene.sim.streamer as AsyncChunkStreamer).wait_for_all_pending()
	scene._sync_physics_bodies_for_loaded_chunks()
	scene.zombie_mgr.spawn_wave_near_player(scene.sim, 5)
	ProceduralHouseGenerator.spawn_house_near_player(scene.sim)

	# Click on the adjacent UIT campus building to verify inverse-iso OSM picking.
	scene._inspect_at_screen_pos(Vector2(500, 560))
	scene.queue_redraw()
	await process_frame
	await RenderingServer.frame_post_draw

	var uit_img := root.get_texture().get_image()
	assert(uit_img.save_png("res://previews/%s-uit-iso.png" % prefix) == OK)
	print("CAPTURE: UIT ", uit_img.get_size(), " draws=", Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME))

	# 2. Capture M1 Fixture with Auto Roof Cutaway active across cx=-1 / cx=0 border
	scene._load_world_mode(false)
	for _j in 15:
		await process_frame
	if scene.sim.streamer is AsyncChunkStreamer:
		(scene.sim.streamer as AsyncChunkStreamer).wait_for_all_pending()
	scene._sync_physics_bodies_for_loaded_chunks()

	# Open door at (-3, 6) and step inside house_border_01 at (-1.2, 9.5) near chunk border x=0.
	scene.sim.player_pos = WorldPosition.from_meters("asia_uit_sample", -2.5, 5.5, 0)
	scene.sim.interact_nearby()
	scene.sim.player_pos = WorldPosition.from_meters("asia_uit_sample", -0.8, 9.5, 0)
	scene.pawn.pos = scene.sim.player_pos
	scene._focus_camera(scene.pawn.pos)
	scene.active_indoor_building = scene.sim.get_building_at(scene.sim.player_pos)
	scene.roof_mode = scene.RoofMode.AUTO
	scene._inspect_at_screen_pos(Vector2(760, 440))
	scene.queue_redraw()
	await process_frame
	await RenderingServer.frame_post_draw

	var cut_img := root.get_texture().get_image()
	assert(cut_img.save_png("res://previews/%s-cutaway-iso.png" % prefix) == OK)
	print("CAPTURE: cutaway ", cut_img.get_size(), " active_building=", scene.active_indoor_building.get("entity_id", ""))

	scene.queue_free()
	await process_frame
	quit(0)
