class_name ChunkFixtureReader
extends RefCounted
## Deterministic M1 fixture chunk reader covering negative & positive chunks,
## a 128x128m test scene with road, river, bridge, lake+island, and a border-straddling house.


func read_chunk(key: ChunkKey) -> ChunkData:
	var chunk := ChunkData.new(key, ChunkData.TileType.GRASS)
	chunk.source_id = "fixture:m1_128x128"

	# Fast path: all fixture roads, river, lake, and buildings sit in cy in [-1, 0].
	if key.cy != -1 and key.cy != 0:
		return chunk

	var base_x := key.cx * ChunkData.SIZE
	var base_y := key.cy * ChunkData.SIZE

	for ly in ChunkData.SIZE:
		var wx := 0
		var wy := base_y + ly
		for lx in ChunkData.SIZE:
			wx = base_x + lx
			var tile := _sample_fixture_tile(wx, wy)
			if tile != ChunkData.TileType.GRASS:
				chunk.set_tile(lx, ly, tile)

	_attach_fixture_entities(chunk, base_x, base_y)
	return chunk


func _sample_fixture_tile(wx: int, wy: int) -> int:
	# 1. Main East-West road (unobstructed centerline at wy = 0 for 500m+ walk checks).
	var on_ew_road := (wy >= -3 and wy < 3)
	# 2. North-South crossroad in negative X (chunk cx=-1).
	var on_ns_road := (wx >= -24 and wx < -20 and wy >= -64 and wy < 64)

	# 3. River running North-South across chunks (0, -1) and (0, 0).
	if wx >= 18 and wx < 25 and wy >= -64 and wy < 64:
		if on_ew_road:
			return ChunkData.TileType.BRIDGE
		return ChunkData.TileType.WATER

	if on_ew_road or on_ns_road:
		return ChunkData.TileType.ROAD

	# 4. Lake with island in chunk (-1, -1).
	if wx >= -45 and wx < -28 and wy >= -40 and wy < -24:
		if wx >= -39 and wx < -34 and wy >= -34 and wy < -29:
			return ChunkData.TileType.GRASS
		return ChunkData.TileType.WATER

	# 5. Border-straddling house: east in [-6, 6), north in [6, 16) (crosses x=0 between cx=-1 and cx=0).
	if wx >= -6 and wx < 6 and wy >= 6 and wy < 16:
		# Door at (-3, 6) on the cx=-1 side.
		if wx == -3 and wy == 6:
			return ChunkData.TileType.DOOR_CLOSED
		# Crate at (3, 11) on the cx=0 side.
		if wx == 3 and wy == 11:
			return ChunkData.TileType.CRATE
		var is_perimeter := (wx == -6 or wx == 5 or wy == 6 or wy == 15)
		if is_perimeter:
			return ChunkData.TileType.WALL
		return ChunkData.TileType.FLOOR

	return ChunkData.TileType.GRASS


func _attach_fixture_entities(chunk: ChunkData, base_x: int, base_y: int) -> void:
	var min_x := base_x
	var max_x := base_x + ChunkData.SIZE
	var min_y := base_y
	var max_y := base_y + ChunkData.SIZE

	# Shared building entity spanning (-6..5, 6..15), owned by chunk (-1, 0) but referenced by both (-1, 0) and (0, 0).
	if _rect_intersects(min_x, max_x, min_y, max_y, -6, 6, 6, 16):
		chunk.add_entity({
			"entity_id": "house_border_01",
			"kind": "building",
			"owner_chunk": "-1,0",
			"bounds": Rect2i(-6, 6, 12, 10),
		})

	# Door on the cx=-1 side (-3, 6).
	if _point_in_chunk(-3, 6, min_x, max_x, min_y, max_y):
		chunk.add_entity({
			"entity_id": "door_border_01",
			"kind": "door",
			"tile_x": -3,
			"tile_y": 6,
			"default_open": false,
		})

	# Crate on the cx=0 side (3, 11).
	if _point_in_chunk(3, 11, min_x, max_x, min_y, max_y):
		chunk.add_entity({
			"entity_id": "crate_border_01",
			"kind": "crate",
			"tile_x": 3,
			"tile_y": 11,
			"default_items": ["First-Aid Kit", "Canned Beans", "Water Bottle"],
		})


func _point_in_chunk(wx: int, wy: int, min_x: int, max_x: int, min_y: int, max_y: int) -> bool:
	return wx >= min_x and wx < max_x and wy >= min_y and wy < max_y


func _rect_intersects(ax0: int, ax1: int, ay0: int, ay1: int, bx0: int, bx1: int, by0: int, by1: int) -> bool:
	return ax0 < bx1 and ax1 > bx0 and ay0 < by1 and ay1 > by0
