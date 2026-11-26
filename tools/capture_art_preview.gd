extends SceneTree
## Real OpenGL acceptance views of actor alignment, roof materials and rotation.


func _initialize() -> void:
	call_deferred("capture")


func capture() -> void:
	var pixel_actors := "--pixel-actors" in OS.get_cmdline_user_args()
	var output_dir := "res://previews/pixel_direction" if pixel_actors else "res://previews"
	root.size = Vector2i(1440, 900)
	var scene := (load("res://scenes/world_m3_map.tscn") as PackedScene).instantiate()
	root.add_child(scene)
	await process_frame
	scene._load_world_mode(false)
	for _i in 15:
		await process_frame
	if scene.sim.streamer is AsyncChunkStreamer:
		(scene.sim.streamer as AsyncChunkStreamer).wait_for_all_pending()
	scene.tactical_paused = true
	scene.set_process(false)
	scene.pawn.pos = WorldPosition.from_meters(scene.sim.region_id, -3.5, 9.5, 0)
	scene.pawn.facing = Vector2.DOWN
	scene.facing_dir = Vector2.DOWN
	scene.pawn.palette_variant = 0
	# This staged art fixture needs capacity for all six palette variants.
	scene.pawn.renown = 1000
	scene.pawn.is_selected = true
	for i in range(1, 6):
		var tile := Vector2i(-4 + i % 3, 8 + (i / 3) * 2)
		var pawn: ColonistPawn = scene.recruit_survivor({
			"entity_id": "art_preview_%d" % i, "display_name": "Survivor %d" % i,
			"palette_variant": i,
		}, tile)
		if pawn == null:
			push_error("Art fixture could not recruit palette %d" % i)
			quit(1)
			return
		pawn.facing = [Vector2.DOWN, Vector2.UP, Vector2.RIGHT][i % 3]
		pawn.is_selected = false
	scene._focus_camera(WorldPosition.from_meters(scene.sim.region_id, -1.5, 9.5, 0))
	scene.zoom_level = 2.0
	scene.roof_mode = scene.RoofMode.AUTO
	scene._sync_all_indoor_buildings()
	if pixel_actors:
		# Use the clear road so the current building renderer cannot hide the actors under a roof.
		for i in scene.colonists.size():
			scene.colonists[i].pos = WorldPosition.from_meters(scene.sim.region_id, -16.0 + (i % 3) * 2.0, -1.0 + floori(float(i) / 3.0) * 2.0, 0)
		scene.sim.player_pos = scene.pawn.pos
		scene._focus_camera(WorldPosition.from_meters(scene.sim.region_id, -13.0, 0.0, 0))
		scene._refresh_window()
		(scene.sim.streamer as AsyncChunkStreamer).wait_for_all_pending()
		scene.zoom_level = 2.5
		scene._sync_all_indoor_buildings()
		scene.zombie_mgr.zombies.clear()
		for variant in 3:
			var zpos := WorldPosition.from_meters(scene.sim.region_id, -9.0, -1.0 + variant, 0)
			scene.zombie_mgr.zombies.append({
				"id": "pixel_preview_%d" % variant, "chunk_id": zpos.to_chunk_key().to_id(),
				"pos": zpos, "variant": variant, "hp": WorldZombieManager.ZOMBIE_MAX_HP,
				"facing": [Vector2(1, 1), Vector2(-1, -1), Vector2(1, -1)][variant],
				"state": "wander", "wander_dir": Vector2.ZERO, "wander_timer": 1.0, "hit_cd": 0.0,
			})
		scene.exploration.refresh_visibility(scene.sim, scene.colonists)
	for rotation in [0, 1, 2, 3]:
		scene.camera_rotation = rotation
		scene._invalidate_terrain_cache()
		scene.queue_redraw()
		await process_frame
		await RenderingServer.frame_post_draw
		assert(root.get_texture().get_image().save_png(output_dir + "/art-colony-rotation-%d.png" % rotation) == OK)
	if pixel_actors:
		scene.camera_rotation = 0
		scene.is_walking = true
		for pawn: ColonistPawn in scene.colonists:
			pawn.state = ColonistPawn.State.MOVING
		for frame in 2:
			scene.elapsed = float(frame) / 8.0
			scene._invalidate_terrain_cache()
			scene.queue_redraw()
			await process_frame
			await RenderingServer.frame_post_draw
			assert(root.get_texture().get_image().save_png(output_dir + "/art-walk-%d.png" % frame) == OK)
		scene.is_walking = false
		for pawn: ColonistPawn in scene.colonists:
			pawn.state = ColonistPawn.State.IDLE
	scene.roof_mode = scene.RoofMode.SHOW_ALL
	# Move the staged occupants in front of the house so occlusion cannot mask the roof.
	if not pixel_actors:
		for i in scene.colonists.size():
			scene.colonists[i].pos = WorldPosition.from_meters(scene.sim.region_id, 3.5 + i * 0.8, 4.5, 0)
	scene._sync_all_indoor_buildings()
	scene.camera_rotation = 0
	scene._invalidate_terrain_cache()
	scene.queue_redraw()
	await process_frame
	await RenderingServer.frame_post_draw
	assert(root.get_texture().get_image().save_png(output_dir + "/art-colony-roof.png") == OK)
	for zoom in [0.75, 1.25]:
		scene.zoom_level = zoom
		scene._invalidate_terrain_cache()
		scene.queue_redraw()
		await process_frame
		await RenderingServer.frame_post_draw
		assert(root.get_texture().get_image().save_png(output_dir + "/art-roof-zoom-%.2f.png" % zoom) == OK)
	if pixel_actors:
		print("PASS: pixel actors OpenGL captures: 6 colonists, 3 zombies, 4 rotations, 2 walking poses and fractional zoom")
	else:
		print("PASS: art OpenGL captures: 6 colonists, 4 rotations, auto cutaway, closed roof and fractional zoom")
	scene.queue_free()
	await process_frame
	quit(0)
