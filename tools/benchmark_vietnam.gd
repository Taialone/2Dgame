extends SceneTree
## OpenGL frame intervals (ms). Pass -- --uit to compare at the original spawn.


func _initialize() -> void:
	call_deferred("run")


func run() -> void:
	root.size = Vector2i(1440,900)
	var scene := preload("res://scenes/world_m3_map.tscn").instantiate()
	if "--uit" in OS.get_cmdline_user_args():
		scene.initial_position = WorldPosition.from_meters("vietnam",1005.5,1275.5)
	elif "--hanoi" in OS.get_cmdline_user_args():
		# Near Hoan Kiem; repeatable city viewport for rendering comparisons.
		scene.initial_position = WorldPosition.from_meters("vietnam",-106662.5,1124387.5)
	var start := Time.get_ticks_msec()
	root.add_child(scene)
	print("Startup ms ",Time.get_ticks_msec()-start," tile ",scene.pawn.get_tile_coords())
	for mode in ["active","pan","paused"]:
		scene.tactical_paused = mode == "paused"
		var samples: Array[float] = []
		for i in 150:
			var t := Time.get_ticks_usec()
			if mode == "pan":
				scene._pan_camera(Vector2(0.18,0.06))
			await process_frame
			if i >= 30:
				samples.append((Time.get_ticks_usec()-t)/1000.0)
		samples.sort()
		print(mode," median ",samples[60]," p95 ",samples[114]," draws ",Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)," chunks ",scene.sim.streamer.loaded_chunks.size())
	if "--capture" in OS.get_cmdline_user_args():
		scene._focus_camera(scene.pawn.pos)
		scene.tactical_paused = false
		await process_frame
		await RenderingServer.frame_post_draw
		root.get_texture().get_image().save_png("res://previews/vietnam-spawn.png")
	scene.free()
	quit()
