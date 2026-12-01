extends SceneTree

const HouseGen = preload("res://src/world/gameplay/procedural_house_generator.gd")
var failures := 0


func _initialize() -> void:
	call_deferred("run")


func check(ok: bool, message: String) -> void:
	if not ok:
		failures += 1
		push_error(message)


func key(scene: Node, code: Key) -> void:
	var event := InputEventKey.new()
	event.physical_keycode = code
	event.pressed = true
	scene._unhandled_key_input(event)


func click(scene: Node, point: Vector2, button: MouseButton, pressed: bool) -> void:
	var event := InputEventMouseButton.new()
	event.position = point
	event.button_index = button
	event.pressed = pressed
	scene._unhandled_input(event)


func run() -> void:
	root.size = Vector2i(1440, 900)
	var scene := (load("res://scenes/world_m3_map.tscn") as PackedScene).instantiate()
	scene.initial_position = WorldPosition.from_meters("vietnam", 1005.5, 1275.5)
	root.add_child(scene)
	scene.sim.streamer.wait_for_all_pending()
	scene.pawn.pos = scene.safe_spawn_pos.duplicate_pos()
	scene.sim.player_pos = scene.pawn.pos
	scene._focus_camera(scene.pawn.pos)
	await process_frame
	await _check_rts_move(scene)
	scene.set_process(false)
	var sim: WorldSimulation = scene.sim
	var stream := sim.streamer as AsyncChunkStreamer
	var start := sim.player_pos.duplicate_pos()
	var reader: Variant = stream.reader
	var meta: Dictionary = reader.get("metadata")
	var gps := "10.870000, 106.797000"
	var utm_check: Vector2 = scene.Coordinates.wgs84_to_utm48_rel(10.870000, 106.797000, 695424.0, 1201152.0)
	check(abs(roundi(utm_check.x * 1000.0) - 1002820) <= 2 and abs(roundi(utm_check.y * 1000.0) - 1034367) <= 2, "UTM conversion vs pyproj")
	var dest: WorldPosition = scene.Coordinates.from_google_maps(gps, meta)
	check(dest != null, "Global Mercator projection succeeds")
	for invalid: String in ["", "106.797, 10.870", "0,0", "10.870, text", "10.870,106.797,0"]:
		check(scene.Coordinates.from_google_maps(invalid, meta) == null, "Invalid coordinates " + invalid)
	key(scene, KEY_SPACE)
	key(scene, KEY_3)
	key(scene, KEY_T)
	check(scene.admin_dialog.visible, "T opens admin panel")
	scene.admin_input.text = gps
	scene._submit_admin()
	check(scene.camera_focus_world_pos.distance_meters_to(dest) == 0 and sim.player_pos.distance_meters_to(start) == 0, "Camera-only admin teleport")
	var pair := _door_pair(stream)
	if pair.is_empty():
		var pt: Vector2i = scene.pawn.get_tile_coords()
		for dy_r in range(-1, 2):
			for dx_r in range(-1, 2):
				var rt := Vector2i(pt.x + 6 + dx_r, pt.y + dy_r)
				if dx_r == 0 and dy_r == 0:
					stream.set_tile_override(sim.region_id, rt.x, rt.y, 0, ChunkData.TileType.FLOOR)
				elif dx_r == 0 and dy_r == 1:
					stream.set_tile_override(sim.region_id, rt.x, rt.y, 0, ChunkData.TileType.DOOR_CLOSED)
				else:
					stream.set_tile_override(sim.region_id, rt.x, rt.y, 0, ChunkData.TileType.WALL)
		stream.set_tile_override(sim.region_id, pt.x + 6, pt.y + 2, 0, ChunkData.TileType.GRASS)
		pair = _door_pair(stream)
	check(not pair.is_empty(), "Building with a door available for navigation")
	if not pair.is_empty():
		var outside: Vector2i = pair[0]
		var inside: Vector2i = pair[1]
		scene.zombie_mgr.zombies.clear()
		scene.pawn.pos = WorldPosition.new(sim.region_id, outside.x * 1000 + 500, outside.y * 1000 + 500)
		sim.player_pos = scene.pawn.pos
		scene._focus_camera(sim.player_pos)
		var point: Vector2 = scene._screen_pos(sim.player_pos)
		click(scene, point - Vector2(32, 50), MOUSE_BUTTON_LEFT, true)
		click(scene, point + Vector2(24, 10), MOUSE_BUTTON_LEFT, false)
		check(scene.pawn.is_selected, "Box select pawn")
		key(scene, KEY_R)
		var goal := WorldPosition.new(sim.region_id, inside.x * 1000 + 500, inside.y * 1000 + 500)
		click(scene, scene._screen_pos(goal), MOUSE_BUTTON_RIGHT, true)
		check(not scene.pawn.nav_path_tiles.is_empty(), "Draft right-click schedules path through UIT door")
		scene._process(0.25)
		check(scene.pawn.get_tile_coords() == outside and scene.sim_time_scale == 3, "Paused pawn keeps orders and speed setting")
		key(scene, KEY_SPACE)
		for i in 120:
			scene._process(1.0 / 60.0)
		check(sim.player_pos.distance_meters_to(goal) == 0, "Pawn reached the real UIT room")
		var door: Vector2i = pair[2]
		check(stream.get_tile_at(sim.region_id, door.x, door.y, 0) == ChunkData.TileType.DOOR_OPEN, "Door opened during travel")
		key(scene, KEY_SPACE)
		key(scene, KEY_R)
		scene.placement = "bp_wood_wall"
		point = scene._screen_pos(goal)
		click(scene, point, MOUSE_BUTTON_LEFT, true)
		click(scene, point, MOUSE_BUTTON_LEFT, false)
		check(scene.scheduler.get_tickets_at_tile(inside).size() == 1, "Blueprint creates work during pause")
		click(scene, point, MOUSE_BUTTON_RIGHT, true)
		check(scene.placement == "", "Right-click exits construction before issuing orders")
		click(scene, point, MOUSE_BUTTON_RIGHT, true)
		scene.work_menu.index_pressed.emit(0)
		scene.work_menu.hide()
		check(scene.pawn.current_job_id != "", "Work assigned during pause")
	var home := Vector2i(1, 1)
	scene.zones.paint_rect(home, home, ZoneManager.ZoneType.HOME)
	var pawn_chunk := scene.pawn.get_chunk_key() as ChunkKey
	scene._pan_camera(Vector2(1200, 1000))
	stream.wait_for_all_pending()
	check(stream.loaded_chunks.has(pawn_chunk.to_id()), "Distant pawn pinned")
	check(stream.get_chunk(sim.region_id, 0, 0, 0) != null, "Off-camera Home pin loaded")
	# Inverse Global Mercator of tile (1005,1275).
	scene.admin_input.text = "10.872160971900, 106.796970507734"
	scene.admin_pawn.button_pressed = true
	scene.set_process(true)
	await scene._submit_admin()
	check(scene.pawn.pos.distance_meters_to(WorldPosition.from_meters("vietnam", 1005.5, 1275.5)) <= 20.0, "Admin pawn teleport onto walkable ground")
	var before := scene.pawn.pos.duplicate_pos() as WorldPosition
	var cam_before := scene.camera_focus_world_pos.duplicate_pos() as WorldPosition
	scene.admin_input.text = "12.00, 112.00"
	await scene._submit_admin()
	check(scene.pawn.pos.distance_meters_to(before) == 0 and scene.camera_focus_world_pos.distance_meters_to(cam_before) == 0, "Out-of-pack ocean teleport rejected without moving pawn or camera")
	scene.free()
	print("M4 ", "PASS" if failures == 0 else "FAIL", " (", failures, " failures)")
	quit(0 if failures == 0 else 1)


func _viewport_click(point: Vector2, button: MouseButton) -> void:
	for pressed: bool in [true, false]:
		var event := InputEventMouseButton.new()
		event.position = point
		event.global_position = point
		event.button_index = button
		event.pressed = pressed
		root.push_input(event, true)


func _check_rts_move(scene: Node) -> void:
	var start: Vector2i = scene.pawn.get_tile_coords()
	if not scene.sim._can_stand_at(start.x * 1000 + 500, start.y * 1000 + 500, 0):
		for dy: int in range(-4, 5):
			var moved := false
			for dx: int in range(-4, 5):
				var cand := start + Vector2i(dx, dy)
				if scene.sim._can_stand_at(cand.x * 1000 + 500, cand.y * 1000 + 500, 0):
					scene.pawn.pos = WorldPosition.new(scene.sim.region_id, cand.x * 1000 + 500, cand.y * 1000 + 500, 0)
					scene.sim.player_pos = scene.pawn.pos
					scene._focus_camera(scene.pawn.pos)
					await process_frame
					start = cand
					moved = true
					break
			if moved:
				break
	var goal := start
	for radius: int in range(1, 7):
		for dy: int in range(-radius, radius + 1):
			for dx: int in range(-radius, radius + 1):
				if absi(dx) + absi(dy) != radius:
					continue
				var next := start + Vector2i(dx, dy)
				var next_pos := WorldPosition.new(scene.sim.region_id, next.x * 1000 + 500, next.y * 1000 + 500)
				if scene.sim._can_stand_at(next.x * 1000 + 500, next.y * 1000 + 500, 0) and scene.scheduler.get_tickets_at_tile(next).is_empty() and scene.VehicleRenderer.find_vehicle_at(scene, scene._screen_pos(next_pos), next).is_empty():
					if not scene.Navigation.find_path(scene.sim, start, next, 0).is_empty():
						goal = next
						break
			if goal != start:
				break
		if goal != start:
			break
	check(goal != start, "Walkable destination beside spawn")
	scene.pawn.is_selected = false
	_viewport_click(scene._screen_pos(scene.pawn.pos) - Vector2(0, 26), MOUSE_BUTTON_LEFT)
	check(scene.pawn.is_selected, "Click on Alex's upper body selects him")
	var destination := WorldPosition.new(scene.sim.region_id, goal.x * 1000 + 500, goal.y * 1000 + 500)
	_viewport_click(scene._screen_pos(destination), MOUSE_BUTTON_RIGHT)
	check(not scene.pawn.nav_path_tiles.is_empty(), "Right-click ground queues movement without Draft")
	var timeout := create_timer(3.0)
	while timeout.time_left > 0:
		await process_frame
		if scene.pawn.pos.distance_meters_to(destination) == 0:
			break
	check(scene.pawn.pos.distance_meters_to(destination) == 0 and not scene.pawn.is_drafted, "Undrafted Alex arrives through normal frame updates")


func _door_pair(stream: AsyncChunkStreamer) -> Array[Vector2i]:
	for chunk: ChunkData in stream.loaded_chunks.values():
		for ent in chunk.entities:
			if ent.get("kind") != "door":
				continue
			var door := Vector2i(ent["tile_x"], ent["tile_y"])
			for dir: Vector2i in [Vector2i.UP, Vector2i.DOWN, Vector2i.LEFT, Vector2i.RIGHT]:
				var inside := door + dir
				var outside := door - dir
				if stream.get_tile_at(chunk.key.region_id, inside.x, inside.y, 0) == ChunkData.TileType.FLOOR and stream.get_tile_at(chunk.key.region_id, outside.x, outside.y, 0) in [ChunkData.TileType.GRASS, ChunkData.TileType.ROAD]:
					return [outside, inside, door]
		for ly in ChunkData.SIZE:
			for lx in ChunkData.SIZE:
				if chunk.get_tile(lx, ly) == ChunkData.TileType.DOOR_CLOSED:
					var door := Vector2i(chunk.key.cx * ChunkData.SIZE + lx, chunk.key.cy * ChunkData.SIZE + ly)
					for dir: Vector2i in [Vector2i.UP, Vector2i.DOWN, Vector2i.LEFT, Vector2i.RIGHT]:
						var inside := door + dir
						var outside := door - dir
						if stream.get_tile_at(chunk.key.region_id, inside.x, inside.y, 0) == ChunkData.TileType.FLOOR and stream.get_tile_at(chunk.key.region_id, outside.x, outside.y, 0) in [ChunkData.TileType.GRASS, ChunkData.TileType.ROAD]:
							return [outside, inside, door]
	return []
	return []
