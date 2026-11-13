extends SceneTree
## OpenGL real-renderer acceptance capture for:
## 1) Two colonists outdoors -> drafted into a house through closed door -> rotated across Q/E (0/90/180/270 deg)
## 2) Wall & tall-building occlusion fading when colonists stand behind front walls / tall facades, and restoring when clear.

const M3Scene = preload("res://scenes/world_m3_map.tscn")


func _initialize() -> void:
	call_deferred("capture")


func _render_frames(scene: Node2D, count: int = 1) -> void:
	for _i in count:
		scene.queue_redraw()
		await process_frame
		await RenderingServer.frame_post_draw


func capture() -> void:
	root.size = Vector2i(1440, 900)
	var scene := M3Scene.instantiate() as Node2D
	scene.initial_position = WorldPosition.from_meters("vietnam", 1005.5, 1275.5)
	root.add_child(scene)

	scene.isometric_mode = true
	scene.zoom_level = 1.0
	for _i in 20:
		await process_frame
	if scene.sim.streamer is AsyncChunkStreamer:
		(scene.sim.streamer as AsyncChunkStreamer).wait_for_all_pending()
	scene._sync_physics_bodies_for_loaded_chunks()

	# 1. Place two colonists on the far/north side of a tall multi-story UIT building
	# so the building facade draws directly in front of them at rot=0.
	# Find a UIT building tile with clear sidewalk just to its North-West / South-West
	scene.tactical_paused = true
	var mai := scene.recruit_survivor({"entity_id": "occ_mai", "display_name": "Mai"}, Vector2i(1005, 1276)) as ColonistPawn
	scene.pawn.is_selected = true
	mai.is_selected = true
	# Clear sidewalk just north-west of building at (1000, 1270) in UIT pack if walkable, or inspect fixture house
	# First verify OpenGL occlusion behind the M1 fixture house_border_01 + UIT tall building
	scene._load_world_mode(false)
	for _j in 15:
		await process_frame
	if scene.sim.streamer is AsyncChunkStreamer:
		(scene.sim.streamer as AsyncChunkStreamer).wait_for_all_pending()
	scene._sync_physics_bodies_for_loaded_chunks()
	scene.tactical_paused = true

	# Add second colonist near Alex outdoors on the north-west back exterior wall of house_border_01
	# house_border_01 covers x in [-5..2], y in [6..12], walls around perimeter, door at (-3, 6).
	# Notice: At rot=0, camera sees +d = +(x - y) as front/closer! So tiles at x > px or y < py are IN FRONT!
	# Put two colonists right OUTSIDE the north-west exterior wall at (-6.5, 9.5) and (-6.5, 10.5)
	# -> no wait: tiles inside house_border_01 at x=-5..2 have HIGHER x than x=-6.5 -> d = x - y is larger!
	# And put them right at (-1.5, 13.5) and (-0.5, 13.5) -> LOWER y, or wait: smaller y means LARGER (x - y)!
	# Wait: x - y is MAXIMIZED at (+x, -y) (bottom of screen!).
	# So tiles with SMALLER (x - y) are BEHIND (top of screen), and house_border_01 (higher x - y) is IN FRONT!
	# Specifically x = -6.2, y = 8.5 gives (x - y) = -14.7, while wall at x = -5, y = 8.5 has (x - y) = -13.5 (1.2 tiles IN FRONT!).
	var p2 := scene.recruit_survivor({"entity_id": "accept_mai", "display_name": "Mai"}, Vector2i(-6, 9)) as ColonistPawn
	scene.pawn.pos = WorldPosition.from_meters("asia_uit_sample", -5.8, 8.8, 0)
	p2.pos = WorldPosition.from_meters("asia_uit_sample", -5.8, 10.2, 0)
	scene.pawn.is_selected = true
	p2.is_selected = true
	scene._focus_camera(WorldPosition.from_meters("asia_uit_sample", -2.0, 9.5, 0))
	scene.camera_rotation = 0
	scene.roof_mode = scene.RoofMode.AUTO
	await _render_frames(scene, 2)
	var occ_behind := int(scene.last_occluding_draw_count)
	print("CAPTURE OCCLUSION behind west wall rot=0: occ_draws=", occ_behind)
	assert(occ_behind > 0, "Front wall/facade must fade (last_occluding_draw_count > 0) when colonist is behind it")
	assert(root.get_texture().get_image().save_png("res://previews/accept-occluded-rot0.png") == OK)

	# 2. Rotate 180 deg (rot=2): check clear-road view AND check that previously faded west wall is now BEHIND colonists!
	scene.rotate_camera(2)
	await _render_frames(scene, 2)
	var occ_rot2 := int(scene.last_occluding_draw_count)
	print("CAPTURE OCCLUSION after Q/E rotate 180° rot=2: occ_draws=", occ_rot2)
	assert(root.get_texture().get_image().save_png("res://previews/accept-clear-rot2.png") == OK)

	# 3. Put both drafted colonists outdoors south-west of door (-3, 5), walk them into house_border_01 -> inspect all 4 rotations!
	scene.rotate_camera(2) # back to 0
	scene.pawn.pos = WorldPosition.from_meters("asia_uit_sample", -3.5, 4.5, 0)
	p2.pos = WorldPosition.from_meters("asia_uit_sample", -2.5, 4.5, 0)
	scene.pawn.is_drafted = true
	p2.is_drafted = true
	scene.tactical_paused = false
	ColonyInputController.order_group_move(scene, [scene.pawn, p2], Vector2i(-1, 9))
	for _s in 160:
		scene._step_colonist(0.08)
		if not scene.sim.get_building_at(scene.pawn.pos).is_empty() and not scene.sim.get_building_at(p2.pos).is_empty():
			if scene.pawn.nav_path_tiles.is_empty() and p2.nav_path_tiles.is_empty():
				break
	scene._sync_all_indoor_buildings()
	assert(not scene.sim.get_building_at(scene.pawn.pos).is_empty() and not scene.sim.get_building_at(p2.pos).is_empty(), "Both drafted colonists walked through door inside house_border_01")

	# Move Alex near the south-east front interior wall (-0.2, 6.8) so front wall fades cleanly in front of Alex at rot=0 while Mai stays in middle
	scene.pawn.pos = WorldPosition.from_meters("asia_uit_sample", -1.2, 6.8, 0)
	p2.pos = WorldPosition.from_meters("asia_uit_sample", -1.5, 9.5, 0)
	scene._focus_camera(WorldPosition.from_meters("asia_uit_sample", -1.5, 9.0, 0))
	for r in 4:
		scene.camera_rotation = r
		scene.terrain_cache_key.clear()
		await _render_frames(scene, 2)
		var img := root.get_texture().get_image()
		assert(img.save_png("res://previews/accept-inside-rot%d.png" % r) == OK)
		print("CAPTURE INSIDE rot=", r, " occ_draws=", scene.last_occluding_draw_count)

	# 4. Also verify real UIT tall 4-story building occlusion in Vietnam/Asia map!
	scene._load_world_mode(true)
	for _k in 20:
		await process_frame
	if scene.sim.streamer is AsyncChunkStreamer:
		(scene.sim.streamer as AsyncChunkStreamer).wait_for_all_pending()
	scene._sync_physics_bodies_for_loaded_chunks()
	# Find a loaded tall building in UIT and place colonist right behind its north-west edge (x = rect.x - 0.5, y = center)
	var b_rect := Rect2()
	for ck: ChunkData in scene.sim.streamer.loaded_chunks.values():
		var talls := WorldIsoRenderer.tall_buildings(ck)
		if not talls.is_empty():
			b_rect = talls[0]["bounds"] as Rect2
			break
	assert(b_rect.size.x > 0.0, "Found tall UIT building for facade occlusion verification")
	var behind_pos := WorldPosition.from_meters("vietnam", b_rect.position.x - 0.6, b_rect.position.y + b_rect.size.y * 0.5, 0)
	scene.pawn.pos = behind_pos
	scene._focus_camera(behind_pos)
	scene._sync_all_indoor_buildings()
	await _render_frames(scene, 2)
	print("CAPTURE TALL BUILDING behind_facade occ_draws=", scene.last_occluding_draw_count)
	assert(scene.last_occluding_draw_count > 0, "Tall multi-story facade must fade when colonist stands behind it")
	assert(root.get_texture().get_image().save_png("res://previews/accept-uit-tall-occ.png") == OK)

	# Verify moving back onto open walkable plaza restores full opacity (occ_draws == 0)
	var open_tile: Dictionary = scene._find_walkable_tile_near(Vector2i(roundi(b_rect.position.x) - 4, roundi(b_rect.position.y) - 4), 0, {}, 8)
	if bool(open_tile.get("found", false)):
		var ot: Vector2i = open_tile["tile"]
		scene.pawn.pos = WorldPosition.from_meters("vietnam", float(ot.x) + 0.5, float(ot.y) + 0.5, 0)
		scene._focus_camera(scene.pawn.pos)
		scene._sync_all_indoor_buildings()
		await _render_frames(scene, 1)
		print("CAPTURE OPEN RESTORED occ_draws=", scene.last_occluding_draw_count)

	scene.queue_free()
	await process_frame
	quit(0)
