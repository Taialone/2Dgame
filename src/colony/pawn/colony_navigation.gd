extends RefCounted

const MAX_SEARCH_DIST_TILES := 512
const FALLBACK_GROW_TILES := 48


static func _is_tile_navigable(sim: WorldSimulation, tile: Vector2i, floor_id: int) -> bool:
	var t := sim.streamer.get_tile_at(sim.region_id, tile.x, tile.y, floor_id)
	return t >= 0 and (t == ChunkData.TileType.DOOR_CLOSED or not ChunkData.is_blocking_tile(t)) and not sim.is_structure_blocking_tile(sim.region_id, tile.x, tile.y, floor_id)


static func _has_any_open_neighbor(sim: WorldSimulation, tile: Vector2i, floor_id: int) -> bool:
	for dir: Vector2i in [Vector2i.UP, Vector2i.DOWN, Vector2i.LEFT, Vector2i.RIGHT, Vector2i(1, 1), Vector2i(1, -1), Vector2i(-1, 1), Vector2i(-1, -1)]:
		if _is_tile_navigable(sim, tile + dir, floor_id):
			return true
	return false


# Search the connected, loaded chunks. Distant Home pins must never enlarge the grid.
static func find_path(sim: WorldSimulation, start: Vector2i, goal: Vector2i, requested_floor: int = -1) -> Array[Vector2i]:
	if absi(goal.x - start.x) > MAX_SEARCH_DIST_TILES or absi(goal.y - start.y) > MAX_SEARCH_DIST_TILES:
		return []
	var streamer := sim.streamer
	var floor_id := sim.player_pos.floor_id if requested_floor < 0 else requested_floor
	var tile := streamer.get_tile_at(sim.region_id, goal.x, goal.y, floor_id)
	if tile < 0 or (ChunkData.is_blocking_tile(tile) and tile != ChunkData.TileType.DOOR_CLOSED) or sim.is_structure_blocking_tile(sim.region_id, goal.x, goal.y, floor_id):
		return []
	var first := WorldPosition.new(sim.region_id, start.x * 1000 + 500, start.y * 1000 + 500, floor_id).to_chunk_key()
	var bounds := Rect2i(Vector2i(first.cx, first.cy) * ChunkData.SIZE, Vector2i.ONE * ChunkData.SIZE)
	var queue: Array[ChunkKey] = [first]
	var visited := {first.to_id(): true}
	var chunks: Array[ChunkData] = []
	while not queue.is_empty():
		var key: ChunkKey = queue.pop_back()
		var chunk := streamer.get_chunk(key.region_id, key.cx, key.cy, key.floor_id)
		if chunk == null:
			continue
		chunks.append(chunk)
		bounds = bounds.merge(Rect2i(Vector2i(key.cx, key.cy) * ChunkData.SIZE, Vector2i.ONE * ChunkData.SIZE))
		for dir: Vector2i in [Vector2i.LEFT, Vector2i.RIGHT, Vector2i.UP, Vector2i.DOWN]:
			var neighbor := ChunkKey.new(key.region_id, key.cx + dir.x, key.cy + dir.y, key.floor_id)
			if not visited.has(neighbor.to_id()):
				visited[neighbor.to_id()] = true
				queue.append(neighbor)
	if not bounds.has_point(goal):
		return []
	var local := Rect2i(start, Vector2i.ONE).expand(goal).grow(12).intersection(bounds)
	var result := _search(sim, chunks, local, start, goal)
	if result.is_empty() and start != goal and (not _has_any_open_neighbor(sim, goal, floor_id) or not _has_any_open_neighbor(sim, start, floor_id)):
		return []
	var expanded := Rect2i(start, Vector2i.ONE).expand(goal).grow(FALLBACK_GROW_TILES).intersection(bounds)
	if local != expanded and (result.is_empty() or _could_improve_outside(local, start, goal, path_length(result))):
		return _search(sim, chunks, expanded, start, goal)
	return result


static func path_length(path: Array[Vector2i]) -> float:
	var distance := 0.0
	for i in range(1, path.size()):
		distance += Vector2(path[i] - path[i - 1]).length()
	return distance


static func _lower_bound(a: Vector2i, b: Vector2i) -> float:
	var delta := (a - b).abs()
	return float(maxi(delta.x, delta.y)) + (sqrt(2.0) - 1.0) * float(mini(delta.x, delta.y))


static func _could_improve_outside(area: Rect2i, start: Vector2i, goal: Vector2i, cost: float) -> bool:
	# Every route leaving the local box crosses its perimeter. Expand only when
	# the obstacle-free lower bound through a perimeter tile can beat this route.
	for x in range(area.position.x, area.end.x):
		for y in [area.position.y, area.end.y - 1]:
			var border := Vector2i(x, y)
			if _lower_bound(start, border) + _lower_bound(border, goal) < cost - 0.0001:
				return true
	for y in range(area.position.y + 1, area.end.y - 1):
		for x in [area.position.x, area.end.x - 1]:
			var border := Vector2i(x, y)
			if _lower_bound(start, border) + _lower_bound(border, goal) < cost - 0.0001:
				return true
	return false


## Finds a path directly onto target_tile if walkable, otherwise to the closest reachable cardinal neighbor.
static func find_path_to_work_tile(sim: WorldSimulation, start: Vector2i, target_tile: Vector2i, require_adjacent: bool = false, floor_id: int = -1) -> Array[Vector2i]:
	if absi(target_tile.x - start.x) > MAX_SEARCH_DIST_TILES or absi(target_tile.y - start.y) > MAX_SEARCH_DIST_TILES:
		return []
	if not require_adjacent:
		var direct := find_path(sim, start, target_tile, floor_id)
		if not direct.is_empty() or start == target_tile:
			return direct

	var candidates: Array[Vector2i] = [target_tile + Vector2i.UP, target_tile + Vector2i.DOWN, target_tile + Vector2i.LEFT, target_tile + Vector2i.RIGHT]
	candidates.sort_custom(func(a: Vector2i, b: Vector2i) -> bool: return _lower_bound(start, a) < _lower_bound(start, b))
	var best: Array[Vector2i] = []
	var best_cost := INF
	for adj in candidates:
		if start == adj:
			return [adj]
		if _lower_bound(start, adj) >= best_cost - 0.0001:
			continue
		var candidate := find_path(sim, start, adj, floor_id)
		if not candidate.is_empty():
			var cost := path_length(candidate)
			if cost < best_cost:
				best = candidate
				best_cost = cost
	return best


static func segment_cells(start: WorldPosition, end: WorldPosition, cell_mm: int = 1000, padding_mm: int = 0) -> Array[Vector2i]:
	# DDA in integer-world coordinates; float values describe only local offsets.
	var cell := Vector2i(int(WorldPosition.floor_divmod(start.east_mm, cell_mm)["q"]), int(WorldPosition.floor_divmod(start.north_mm, cell_mm)["q"]))
	var last := Vector2i(int(WorldPosition.floor_divmod(end.east_mm, cell_mm)["q"]), int(WorldPosition.floor_divmod(end.north_mm, cell_mm)["q"]))
	var delta := Vector2(end.east_mm - start.east_mm, end.north_mm - start.north_mm)
	var direction := Vector2i(signi(end.east_mm - start.east_mm), signi(end.north_mm - start.north_mm))
	var next_x := float((cell.x + (1 if direction.x > 0 else 0)) * cell_mm - start.east_mm) / delta.x if direction.x != 0 else INF
	var next_y := float((cell.y + (1 if direction.y > 0 else 0)) * cell_mm - start.north_mm) / delta.y if direction.y != 0 else INF
	var step_x := float(cell_mm) / absf(delta.x) if direction.x != 0 else INF
	var step_y := float(cell_mm) / absf(delta.y) if direction.y != 0 else INF
	var cells: Array[Vector2i] = [cell]
	while cell != last:
		if next_x < next_y:
			cell.x += direction.x
			next_x += step_x
		else:
			cell.y += direction.y
			next_y += step_y
		cells.append(cell)
	if padding_mm > 0:
		var swept: Dictionary = {}
		for center in cells:
			for y in range(center.y - 1, center.y + 2):
				for x in range(center.x - 1, center.x + 2):
					var neighbor := Vector2i(x, y)
					if swept.has(neighbor):
						continue
					var low := Vector2(x * cell_mm - start.east_mm - padding_mm, y * cell_mm - start.north_mm - padding_mm)
					if _segment_hits_box(delta, low, low + Vector2.ONE * (cell_mm + padding_mm * 2)):
						swept[neighbor] = true
		cells.assign(swept.keys())
	return cells


static func can_travel_straight(sim: WorldSimulation, start: WorldPosition, end: WorldPosition) -> bool:
	if start.region_id != end.region_id or start.floor_id != end.floor_id:
		return false
	var delta := Vector2(end.east_mm - start.east_mm, end.north_mm - start.north_mm)
	var checked: Dictionary = {}
	# Sweep the same square body used by WorldSimulation, with a 1 mm margin.
	var radius := WorldSimulation.PLAYER_RADIUS_MM + 1
	for cell in segment_cells(start, end):
		for y in range(cell.y - 1, cell.y + 2):
			for x in range(cell.x - 1, cell.x + 2):
				var tile := Vector2i(x, y)
				if checked.has(tile):
					continue
				checked[tile] = true
				var ground := sim.streamer.get_tile_at(start.region_id, x, y, start.floor_id)
				if ground >= 0 and not ChunkData.is_blocking_tile(ground) and not sim.is_structure_blocking_tile(start.region_id, x, y, start.floor_id):
					continue
				var low := Vector2(x * 1000 - start.east_mm - radius, y * 1000 - start.north_mm - radius)
				var high := low + Vector2.ONE * (1000 + radius * 2)
				if _segment_hits_box(delta, low, high):
					return false
	return true


static func _segment_hits_box(delta: Vector2, low: Vector2, high: Vector2) -> bool:
	var enter := 0.0
	var leave := 1.0
	for axis in 2:
		if is_zero_approx(delta[axis]):
			if low[axis] > 0.0 or high[axis] < 0.0:
				return false
		else:
			var first := low[axis] / delta[axis]
			var last := high[axis] / delta[axis]
			enter = maxf(enter, minf(first, last))
			leave = minf(leave, maxf(first, last))
			if enter > leave:
				return false
	return true


static func steering_index(sim: WorldSimulation, start: WorldPosition, path: Array[Vector2i]) -> int:
	if path.size() < 2:
		return 0
	var goal: Vector2i = path.back()
	if can_travel_straight(sim, start, WorldPosition.new(start.region_id, goal.x * 1000 + 500, goal.y * 1000 + 500, start.floor_id)):
		return path.size() - 1
	var visible := 0
	for i in range(1, path.size() - 1):
		var tile := path[i]
		if not can_travel_straight(sim, start, WorldPosition.new(start.region_id, tile.x * 1000 + 500, tile.y * 1000 + 500, start.floor_id)):
			break
		visible = i
	return visible


static func is_adjacent_or_on(a: Vector2i, b: Vector2i) -> bool:
	return absi(a.x - b.x) + absi(a.y - b.y) <= 1


static func _search(sim: WorldSimulation, chunks: Array[ChunkData], bounds: Rect2i, start: Vector2i, goal: Vector2i) -> Array[Vector2i]:
	var grid := AStarGrid2D.new()
	grid.region = bounds
	grid.diagonal_mode = AStarGrid2D.DIAGONAL_MODE_ONLY_IF_NO_OBSTACLES
	grid.default_estimate_heuristic = AStarGrid2D.HEURISTIC_OCTILE
	grid.default_compute_heuristic = AStarGrid2D.HEURISTIC_OCTILE
	grid.update()
	grid.fill_solid_region(bounds)
	for chunk in chunks:
		var origin := Vector2i(chunk.key.cx, chunk.key.cy) * ChunkData.SIZE
		var area := bounds.intersection(Rect2i(origin, Vector2i.ONE * ChunkData.SIZE))
		var blocked_locals := sim.streamer.get_chunk_blocking_locals(chunk.key.to_id())
		for y in range(area.position.y, area.end.y):
			for x in range(area.position.x, area.end.x):
				var lx := x - origin.x
				var ly := y - origin.y
				var lidx := ly * ChunkData.SIZE + lx
				if blocked_locals.has(lidx):
					continue
				var tile := chunk.get_tile(lx, ly)
				if tile == ChunkData.TileType.DOOR_CLOSED or not ChunkData.is_blocking_tile(tile):
					grid.set_point_solid(Vector2i(x, y), false)
	if grid.is_point_solid(start) or grid.is_point_solid(goal):
		return []
	return grid.get_id_path(start, goal)


## Returns a human-readable reason why no path exists from start to goal.
static func explain_unreachable(sim: WorldSimulation, start: Vector2i, goal: Vector2i, requested_floor: int = -1) -> String:
	var floor_id := sim.player_pos.floor_id if requested_floor < 0 else requested_floor
	var tile := sim.streamer.get_tile_at(sim.region_id, goal.x, goal.y, floor_id)
	if tile < 0:
		return "Mục tiêu (%d, %d) nằm ngoài vùng bản đồ đã nạp." % [goal.x, goal.y]
	if tile == ChunkData.TileType.WATER:
		return "Không thể đi tới (%d, %d): bị vùng nước sâu chặn." % [goal.x, goal.y]
	if ChunkData.is_blocking_tile(tile) and tile != ChunkData.TileType.DOOR_CLOSED:
		return "Không thể đi tới (%d, %d): ô đích bị tường hoặc vật cản chặn." % [goal.x, goal.y]
	if sim.is_structure_blocking_tile(sim.region_id, goal.x, goal.y, floor_id):
		return "Không thể đi tới (%d, %d): có công trình chắn tại ô đích." % [goal.x, goal.y]
	var g_ck := WorldPosition.new(sim.region_id, goal.x * 1000 + 500, goal.y * 1000 + 500, floor_id).to_chunk_key()
	if sim.streamer.get_chunk(sim.region_id, g_ck.cx, g_ck.cy, floor_id) == null:
		return "Mục tiêu (%d, %d) nằm trong vùng chưa tải xong." % [goal.x, goal.y]
	return "Không có đường tới (%d, %d) (start %s): lối đi bị tường kín hoặc vật cản chặn." % [goal.x, goal.y, start]
