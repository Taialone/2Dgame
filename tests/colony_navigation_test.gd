extends SceneTree

const MapScene = preload("res://scenes/world_m3_map.tscn")
const Navigation = preload("res://src/colony/pawn/colony_navigation.gd")
var failures := 0


func _initialize() -> void:
	call_deferred("run")


func check(condition: bool, message: String) -> void:
	if not condition:
		failures += 1
		push_error(message)


func reset(scene: Node2D) -> void:
	scene._load_world_mode(false)
	scene.set_process(false)
	scene.zombie_mgr.zombies.clear()
	scene.sim.streamer.ground_items.clear()
	for y in range(0, 48):
		for x in range(0, 48):
			scene.sim.streamer.set_tile_override(scene.sim.region_id, x, y, 0, ChunkData.TileType.GRASS)
			scene.sim.streamer.mark_tree_cleared(scene.sim.region_id, x, y, 0)
	scene.pawn.pos = WorldPosition.from_meters(scene.sim.region_id, 18.5, 20.5)
	scene.sim.player_pos = scene.pawn.pos
	scene.pawn.is_drafted = true


func wall(scene: Node2D, tile: Vector2i) -> void:
	scene.sim.streamer.set_tile_override(scene.sim.region_id, tile.x, tile.y, 0, ChunkData.TileType.WALL)


func length_m(path: Array[Vector2i]) -> float:
	var result := 0.0
	for i in range(1, path.size()):
		result += Vector2(path[i] - path[i - 1]).length()
	return result


func walk(scene: Node2D, goal: Vector2i, dt: float = 1.0 / 60.0) -> float:
	check(scene._order_move(goal), "Movement order has a route")
	var distance := 0.0
	var collided := false
	for i in 1800:
		var previous: WorldPosition = scene.pawn.pos.duplicate_pos()
		scene._step_colonist(dt)
		distance += previous.distance_meters_to(scene.pawn.pos)
		collided = collided or not scene.sim._can_stand_at(scene.pawn.pos.east_mm, scene.pawn.pos.north_mm, 0)
		if scene.pawn.nav_path_tiles.is_empty():
			break
	check(scene.pawn.get_tile_coords() == goal, "Colonist reaches the requested tile")
	check(not collided, "Movement never intersects blocking terrain")
	return distance


func run() -> void:
	var scene := MapScene.instantiate() as Node2D
	scene.initial_position = WorldPosition.from_meters("vietnam", 1005.5, 1275.5)
	root.add_child(scene)
	reset(scene)
	var goal := Vector2i(26, 24)
	var direct_distance := Vector2(goal - scene.pawn.get_tile_coords()).length()
	var actual := walk(scene, goal)
	print("Open ground distance: ", actual, " m; straight line: ", direct_distance, " m")
	check(actual <= direct_distance + 0.04, "Open terrain follows a straight line instead of alternating grid directions")

	reset(scene)
	scene.pawn.pos.east_mm = 18850
	check(scene._order_move(Vector2i(26, 20)), "Mid-tile move can be ordered")
	scene._step_colonist(0.05)
	check(scene.pawn.pos.east_mm > 18850, "New order does not turn back to the current tile center")

	# A reachable detour inside the small search box can still be globally too long.
	reset(scene)
	var start := Vector2i(20, 20)
	goal = Vector2i(24, 20)
	var reference := AStarGrid2D.new()
	reference.region = Rect2i(0, 0, 48, 48)
	reference.diagonal_mode = AStarGrid2D.DIAGONAL_MODE_ONLY_IF_NO_OBSTACLES
	reference.default_compute_heuristic = AStarGrid2D.HEURISTIC_OCTILE
	reference.default_estimate_heuristic = AStarGrid2D.HEURISTIC_OCTILE
	reference.update()
	for y in range(7, 29):
		wall(scene, Vector2i(22, y))
		reference.set_point_solid(Vector2i(22, y))
	for x in range(9, 35):
		wall(scene, Vector2i(x, 28))
		reference.set_point_solid(Vector2i(x, 28))
	var chosen := Navigation.find_path(scene.sim, start, goal)
	var optimum := length_m(reference.get_id_path(start, goal))
	print("Detour distance: ", length_m(chosen), " m; full-grid optimum: ", optimum, " m")
	check(not chosen.is_empty() and absf(length_m(chosen) - optimum) < 0.001, "Search considers a shorter route outside the initial local box")

	# The geometrically nearest work side sits inside a U-shaped wall.
	reset(scene)
	start = Vector2i(10, 20)
	goal = Vector2i(20, 20)
	for y in range(17, 24):
		wall(scene, Vector2i(18, y))
	for x in range(18, 21):
		wall(scene, Vector2i(x, 17))
		wall(scene, Vector2i(x, 23))
	chosen = Navigation.find_path_to_work_tile(scene.sim, start, goal, true)
	optimum = INF
	for direction: Vector2i in [Vector2i.UP, Vector2i.DOWN, Vector2i.LEFT, Vector2i.RIGHT]:
		var candidate := Navigation.find_path(scene.sim, start, goal + direction)
		if not candidate.is_empty():
			optimum = minf(optimum, length_m(candidate))
	print("Work approach distance: ", length_m(chosen), " m; cheapest side: ", optimum, " m")
	check(not chosen.is_empty() and absf(length_m(chosen) - optimum) < 0.001, "Work approaches use actual route cost instead of nearest-looking side")

	# A clear center line is not enough: the colonist's body must clear wall corners.
	reset(scene)
	scene.pawn.pos = WorldPosition.from_meters(scene.sim.region_id, 18.5, 20.5)
	wall(scene, Vector2i(20, 20))
	var corner_goal := WorldPosition.from_meters(scene.sim.region_id, 22.5, 18.5)
	check(not Navigation.can_travel_straight(scene.sim, scene.pawn.pos, corner_goal), "Shortcut rejects a wall corner grazed by the body")
	walk(scene, Vector2i(22, 18), 0.3)

	# Closed doors remain waypoints so the existing door-opening code can run.
	reset(scene)
	scene.sim.streamer.set_tile_override(scene.sim.region_id, 20, 20, 0, ChunkData.TileType.DOOR_CLOSED)
	check(not Navigation.can_travel_straight(scene.sim, scene.pawn.pos, WorldPosition.from_meters(scene.sim.region_id, 22.5, 20.5)), "Shortcut does not skip a closed door")

	# Shortcut waypoints still pin the chunks between their endpoints.
	reset(scene)
	scene.pawn.nav_path_tiles.assign([Vector2i(194, 20)])
	scene._refresh_window()
	var stream := scene.sim.streamer as AsyncChunkStreamer
	for cx in range(0, 4):
		check(stream.anchored_chunks.has(ChunkKey.new(scene.sim.region_id, cx, 0, 0).to_id()), "Sparse route pins intermediate chunk %d" % cx)
	scene.pawn.pos = WorldPosition.from_meters(scene.sim.region_id, 63.5, 63.5)
	scene.pawn.nav_path_tiles.assign([Vector2i(64, 64)])
	scene._refresh_window()
	for cx in range(0, 2):
		for cy in range(0, 2):
			check(stream.anchored_chunks.has(ChunkKey.new(scene.sim.region_id, cx, cy, 0).to_id()), "Diagonal shortcut pins every chunk touched by the body (%d, %d)" % [cx, cy])

	# Chunk traversal uses integer world coordinates even far from the origin.
	var far_start := WorldPosition.new(scene.sim.region_id, -200000000500, 300000000500)
	var far_end := WorldPosition.new(scene.sim.region_id, far_start.east_mm + 2000, far_start.north_mm + 1000)
	var cells := Navigation.segment_cells(far_start, far_end)
	check(cells[0] == far_start.to_tile_coords() and cells.back() == far_end.to_tile_coords() and cells.size() == 4, "Segment traversal preserves large signed millimeter coordinates")

	scene.free()
	print("Navigation ", "PASS" if failures == 0 else "FAIL", " (", failures, " failures)")
	quit(0 if failures == 0 else 1)
