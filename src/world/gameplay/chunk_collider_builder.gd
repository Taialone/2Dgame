class_name ChunkColliderBuilder
extends RefCounted
## Greedy 2D rectangle merger for 64x64 chunk collision shapes.
## Pure data computation is thread-safe and runs on background workers.

const PHYSICS_SCALE := 64.0 # 1 meter = 64 Godot physics units


static func build_collision_data(chunk: ChunkData, extra_blocking_locals: Dictionary = {}) -> Dictionary:
	var visited := PackedByteArray()
	visited.resize(ChunkData.SIZE * ChunkData.SIZE)
	visited.fill(0)

	var static_rects: Array[Rect2i] = []
	var door_tiles: Array[Vector2i] = []

	for ly in ChunkData.SIZE:
		for lx in ChunkData.SIZE:
			var t := chunk.get_tile(lx, ly)
			if t == ChunkData.TileType.DOOR_CLOSED or t == ChunkData.TileType.DOOR_OPEN:
				door_tiles.append(Vector2i(lx, ly))
				continue
			var idx := ly * ChunkData.SIZE + lx
			if not _is_tile_or_extra_blocking(t, idx, extra_blocking_locals):
				continue
			if visited[idx] != 0:
				continue

			# Greedy expand X
			var w := 1
			while lx + w < ChunkData.SIZE:
				var nx := lx + w
				var nidx := ly * ChunkData.SIZE + nx
				if visited[nidx] == 0 and _is_tile_or_extra_blocking(chunk.get_tile(nx, ly), nidx, extra_blocking_locals):
					w += 1
				else:
					break

			# Greedy expand Y
			var h := 1
			while ly + h < ChunkData.SIZE:
				var row_ok := true
				var ny := ly + h
				for dx in w:
					var cidx := ny * ChunkData.SIZE + (lx + dx)
					if visited[cidx] != 0 or not _is_tile_or_extra_blocking(chunk.get_tile(lx + dx, ny), cidx, extra_blocking_locals):
						row_ok = false
						break
				if row_ok:
					h += 1
				else:
					break

			for dy in h:
				for dx in w:
					visited[(ly + dy) * ChunkData.SIZE + (lx + dx)] = 1

			static_rects.append(Rect2i(lx, ly, w, h))

	return {
		"static_rects": static_rects,
		"door_tiles": door_tiles,
	}


static func _is_tile_or_extra_blocking(tile_type: int, local_idx: int, extra_blocking_locals: Dictionary) -> bool:
	return _is_static_blocking(tile_type) or extra_blocking_locals.has(local_idx)


static func _is_static_blocking(tile_type: int) -> bool:
	return (
		tile_type == ChunkData.TileType.WATER
		or tile_type == ChunkData.TileType.WALL
		or tile_type == ChunkData.TileType.CRATE
	)


static func create_chunk_static_body(
	chunk: ChunkData,
	collision_data: Dictionary,
	origin_east_mm: int,
	origin_north_mm: int
) -> StaticBody2D:
	var body := StaticBody2D.new()
	body.name = "ChunkBody_%d_%d" % [chunk.key.cx, chunk.key.cy]
	var base_east_m := float(chunk.key.origin_east_mm() - origin_east_mm) / 1000.0
	var base_north_m := float(chunk.key.origin_north_mm() - origin_north_mm) / 1000.0
	body.position = Vector2(base_east_m * PHYSICS_SCALE, base_north_m * PHYSICS_SCALE)
	body.set_meta("chunk_id", chunk.key.to_id())

	var static_rects: Array[Rect2i] = collision_data.get("static_rects", [])
	for r in static_rects:
		var shape := RectangleShape2D.new()
		shape.size = Vector2(float(r.size.x) * PHYSICS_SCALE, float(r.size.y) * PHYSICS_SCALE)
		var cs := CollisionShape2D.new()
		cs.shape = shape
		cs.position = Vector2(
			(float(r.position.x) + float(r.size.x) * 0.5) * PHYSICS_SCALE,
			(float(r.position.y) + float(r.size.y) * 0.5) * PHYSICS_SCALE
		)
		body.add_child(cs)

	var door_tiles: Array[Vector2i] = collision_data.get("door_tiles", [])
	for dt in door_tiles:
		var shape := RectangleShape2D.new()
		shape.size = Vector2(PHYSICS_SCALE, PHYSICS_SCALE)
		var cs := CollisionShape2D.new()
		cs.name = "Door_%d_%d" % [dt.x, dt.y]
		cs.shape = shape
		cs.position = Vector2((float(dt.x) + 0.5) * PHYSICS_SCALE, (float(dt.y) + 0.5) * PHYSICS_SCALE)
		cs.disabled = (chunk.get_tile(dt.x, dt.y) == ChunkData.TileType.DOOR_OPEN)
		body.add_child(cs)

	return body


## Locally rebuilds collider data + StaticBody2D and increments navigation revision
## whenever a wall/door/blocking structure is constructed or deconstructed.
static func rebuild_chunk_collider_and_nav(
	sim: RefCounted,
	chunk_key: ChunkKey,
	physics_root: Node2D = null,
	chunk_bodies: Dictionary = {}
) -> bool:
	var streamer: ChunkStreamer = sim.get("streamer") as ChunkStreamer if sim != null else null
	if sim == null or streamer == null or chunk_key == null:
		return false
	var cid := chunk_key.to_id()
	var chunk: ChunkData = streamer.get_chunk(chunk_key.region_id, chunk_key.cx, chunk_key.cy, chunk_key.floor_id)
	if chunk == null:
		return false

	var col_data := build_collision_data(chunk, streamer.get_chunk_blocking_locals(cid))
	if streamer.get("chunk_colliders") is Dictionary:
		(streamer.get("chunk_colliders") as Dictionary)[cid] = col_data

	if physics_root != null:
		if chunk_bodies.has(cid):
			var old_body := chunk_bodies[cid] as Node
			if is_instance_valid(old_body):
				old_body.queue_free()
			chunk_bodies.erase(cid)
		var fo: FloatingOrigin = sim.get("floating_origin") as FloatingOrigin
		var new_body := create_chunk_static_body(
			chunk,
			col_data,
			fo.origin_east_mm,
			fo.origin_north_mm
		)
		physics_root.add_child(new_body)
		chunk_bodies[cid] = new_body

	sim.set("nav_revision", int(sim.get("nav_revision")) + 1)
	return true
