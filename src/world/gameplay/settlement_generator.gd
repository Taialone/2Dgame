class_name SettlementGenerator
extends RefCounted
## Stamps physical survivor camp / raider outpost footprints into loaded ChunkData.


static func stamp_settlement_into_chunk(chunk: ChunkData, settlement: Dictionary) -> bool:
	if chunk == null or settlement.is_empty():
		return false
	var center := settlement.get("center_tile", Vector2i.ZERO) as Vector2i
	var trader_tile := settlement.get("trader_tile", center + Vector2i(0, 1)) as Vector2i
	var radius := clampi(int(settlement.get("radius_m", 7)), 4, 10)
	var base_x := chunk.key.cx * ChunkData.SIZE
	var base_y := chunk.key.cy * ChunkData.SIZE
	var touched := false

	for dy in range(-radius, radius + 1):
		for dx in range(-radius, radius + 1):
			var wx := center.x + dx
			var wy := center.y + dy
			var lx := wx - base_x
			var ly := wy - base_y
			if lx < 0 or lx >= ChunkData.SIZE or ly < 0 or ly >= ChunkData.SIZE:
				continue
			var is_border: bool = (absi(dx) == radius or absi(dy) == radius)
			if is_border:
				if (dx == 0 and dy == -radius) or (dx == 0 and dy == radius):
					chunk.set_tile(lx, ly, ChunkData.TileType.DOOR_OPEN)
				else:
					chunk.set_tile(lx, ly, ChunkData.TileType.WALL)
			else:
				# Two small 3x3 interior huts at NW and NE corners inside compound
				var in_nw_hut: bool = dx >= -radius + 2 and dx <= -radius + 4 and dy >= -radius + 2 and dy <= -radius + 4
				var in_ne_hut: bool = dx >= radius - 4 and dx <= radius - 2 and dy >= -radius + 2 and dy <= -radius + 4
				if in_nw_hut and (dx == -radius + 2 or dx == -radius + 4 or dy == -radius + 2 or dy == -radius + 4):
					if dx == -radius + 3 and dy == -radius + 4:
						chunk.set_tile(lx, ly, ChunkData.TileType.DOOR_OPEN)
					else:
						chunk.set_tile(lx, ly, ChunkData.TileType.WALL)
				elif in_ne_hut and (dx == radius - 4 or dx == radius - 2 or dy == -radius + 2 or dy == -radius + 4):
					if dx == radius - 3 and dy == -radius + 4:
						chunk.set_tile(lx, ly, ChunkData.TileType.DOOR_OPEN)
					else:
						chunk.set_tile(lx, ly, ChunkData.TileType.WALL)
				else:
					chunk.set_tile(lx, ly, ChunkData.TileType.FLOOR)
			touched = true

	var tlx := trader_tile.x - base_x
	var tly := trader_tile.y - base_y
	if tlx >= 0 and tlx < ChunkData.SIZE and tly >= 0 and tly < ChunkData.SIZE:
		chunk.set_tile(tlx, tly, ChunkData.TileType.CRATE)
		touched = true

	if touched:
		var sid := String(settlement.get("id", "camp"))
		chunk.add_entity({
			"entity_id": "settlement_" + sid,
			"kind": "settlement_camp",
			"settlement_id": sid,
			"name": String(settlement.get("name", "Survivor Camp")),
			"hostile": bool(settlement.get("hostile", false)),
			"tile_x": center.x,
			"tile_y": center.y,
			"trader_x": trader_tile.x,
			"trader_y": trader_tile.y,
		})
		for g_idx in 2:
			var gx := center.x + (-2 if g_idx == 0 else 2)
			var gy := center.y + radius - 2
			chunk.add_entity({
				"entity_id": "guard_%s_%d" % [sid, g_idx],
				"kind": "settlement_guard",
				"settlement_id": sid,
				"hostile": bool(settlement.get("hostile", false)),
				"tile_x": gx,
				"tile_y": gy,
			})
	return touched
