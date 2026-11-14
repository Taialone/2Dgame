class_name ProceduralHouseGenerator
extends RefCounted
## Thread-safe deterministic procedural house & interior crate generator.
## Runs inside AsyncChunkStreamer worker threads before collider merging so
## auto-generated houses get full walls, doors, crates, colliders, and roof cutaway.

const LOT_SIZE := 16
const LOOT_POOLS := [
	["Canned Soup", "Water Bottle"],
	["Bandage", "Battery"],
	["Scrap Metal", "Duct Tape"],
	["Ration Pack", "Painkillers"],
]
const SURVIVOR_PROFILES := [
	{"name": "Linh", "role_title": "Medic", "palette_variant": 1, "skills": {"construction": 3, "mining": 2, "farming": 5, "shooting": 4, "melee": 3, "medical": 9}, "work_priorities": {"firefight": 1, "patient": 1, "doctor": 1, "construct": 4, "chop": 3, "plant": 2, "haul": 2, "clean": 2}},
	{"name": "Minh", "role_title": "Builder", "palette_variant": 2, "skills": {"construction": 9, "mining": 6, "farming": 3, "shooting": 4, "melee": 5, "medical": 2}, "work_priorities": {"firefight": 1, "patient": 1, "doctor": 4, "construct": 1, "chop": 2, "plant": 4, "haul": 3, "clean": 3}},
	{"name": "Khoa", "role_title": "Scout", "palette_variant": 3, "skills": {"construction": 4, "mining": 5, "farming": 4, "shooting": 8, "melee": 7, "medical": 3}, "work_priorities": {"firefight": 1, "patient": 1, "doctor": 3, "construct": 3, "chop": 1, "plant": 3, "haul": 1, "clean": 4}},
	{"name": "Thao", "role_title": "Botanist", "palette_variant": 4, "skills": {"construction": 4, "mining": 3, "farming": 9, "shooting": 4, "melee": 4, "medical": 5}, "work_priorities": {"firefight": 1, "patient": 1, "doctor": 2, "construct": 3, "chop": 2, "plant": 1, "haul": 2, "clean": 2}},
	{"name": "Dung", "role_title": "Engineer", "palette_variant": 5, "skills": {"construction": 8, "mining": 7, "farming": 3, "shooting": 6, "melee": 4, "medical": 4}, "work_priorities": {"firefight": 1, "patient": 1, "doctor": 3, "construct": 1, "chop": 2, "plant": 4, "haul": 2, "clean": 3}},
]


static func _hash4(a: int, b: int, c: int, d: int) -> int:
	var h := (a * 374761393 + b * 668265263 + c * 1442695041 + d * 2147483647) & 0x7FFFFFFF
	h = ((h ^ (h >> 13)) * 1274126177) & 0x7FFFFFFF
	return h ^ (h >> 16)


static func decorate_chunk(chunk: ChunkData) -> void:
	if chunk == null:
		return
	var cx := chunk.key.cx
	var cy := chunk.key.cy
	var base_tx := cx * ChunkData.SIZE
	var base_ty := cy * ChunkData.SIZE
	if chunk.source_id == "vn:outside" or chunk.source_id == "asia:outside":
		return
	var lot_chance := 58
	if chunk.source_id.begins_with("vn:osm:"):
		# Preserve mapped settlements; boost rural clusters where OSM has no vectors yet.
		lot_chance = 12 if chunk.entities.is_empty() else 0
	elif chunk.source_id.begins_with("asia:proc:"):
		if chunk.source_id.contains(":urban:"):
			lot_chance = 82
		elif chunk.source_id.contains(":town:"):
			lot_chance = 58
		else:
			lot_chance = 12

	# 1. Outside compiled GIS pack domain: synthesize infinite rural roads + houses.
	if chunk.source_id == "pack:outside_domain":
		chunk.source_id = "proc:suburb:%d:%d" % [cx, cy]
		if (cx & 1) == 0:
			for ly in ChunkData.SIZE:
				for lx in range(29, 33):
					chunk.set_tile(lx, ly, ChunkData.TileType.ROAD)
		if (cy & 1) == 0:
			for ly in range(29, 33):
				for lx in ChunkData.SIZE:
					chunk.set_tile(lx, ly, ChunkData.TileType.ROAD)

	# 2. Populate empty 16x16 GRASS lots with deterministic enterable houses.
	for sy in 4:
		var oy := sy * LOT_SIZE
		for sx in 4:
			var ox := sx * LOT_SIZE
			var h := _hash4(cx, cy, sx, sy)
			if (h % 100) >= lot_chance or not _is_lot_all_grass(chunk, ox, oy):
				continue

			var w := 9 + (h % 4)         # 9..12 tiles wide
			var h_len := 8 + ((h >> 3) % 3) # 8..10 tiles tall
			var lx0 := ox + 2 + ((h >> 5) % maxi(1, LOT_SIZE - 4 - w))
			var ly0 := oy + 2 + ((h >> 8) % maxi(1, LOT_SIZE - 4 - h_len))
			_stamp_house(chunk, base_tx, base_ty, lx0, ly0, w, h_len, h, "auto_house_%d_%d_%d_%d" % [cx, cy, sx, sy])

	# 3. Scatter safe interior crates inside large OSM buildings that have open floor.
	_scatter_osm_building_crates(chunk, base_tx, base_ty)

	# 4. Fill unmapped Vietnamese roadside shophouses along OSM streets without blocking roads.
	if chunk.source_id.begins_with("vn:osm:"):
		_populate_vietnam_roadside_houses(chunk, base_tx, base_ty)


static func _is_lot_all_grass(chunk: ChunkData, ox: int, oy: int) -> bool:
	for ly in range(oy, oy + LOT_SIZE):
		var row := ly * ChunkData.SIZE
		for lx in range(ox, ox + LOT_SIZE):
			if chunk.tiles[row + lx] != ChunkData.TileType.GRASS:
				return false
	return true


static func _stamp_house(
	chunk: ChunkData,
	base_tx: int,
	base_ty: int,
	lx0: int,
	ly0: int,
	w: int,
	h_len: int,
	house_seed: int,
	house_id: String,
	door_side: int = -1,
	levels: int = 1,
	sparse_survivor: bool = false
) -> void:
	for dy in h_len:
		for dx in w:
			var is_edge := (dx == 0 or dx == w - 1 or dy == 0 or dy == h_len - 1)
			chunk.set_tile(lx0 + dx, ly0 + dy, ChunkData.TileType.WALL if is_edge else ChunkData.TileType.FLOOR)

	# Pick door side: 0=South, 1=North, 2=West, 3=East.
	var resolved_side := door_side if door_side >= 0 else ((house_seed >> 11) & 1)
	var half_w := floori(float(w) / 2.0)
	var half_h := floori(float(h_len) / 2.0)
	var door_lx := lx0 + half_w
	var door_ly := ly0
	match resolved_side:
		1:
			door_lx = lx0 + half_w
			door_ly = ly0 + h_len - 1
		2:
			door_lx = lx0
			door_ly = ly0 + half_h
		3:
			door_lx = lx0 + w - 1
			door_ly = ly0 + half_h
	chunk.set_tile(door_lx, door_ly, ChunkData.TileType.DOOR_CLOSED)

	var door_wx := base_tx + door_lx
	var door_wy := base_ty + door_ly
	chunk.add_entity({
		"entity_id": "%s_door" % house_id,
		"kind": "door",
		"tile_x": door_wx,
		"tile_y": door_wy,
		"default_open": false,
	})

	# Place 1 or 2 loot crates safely away from the doorway inside the house.
	var crate_positions: Array[Vector2i] = [Vector2i(lx0 + 2, ly0 + h_len - 3)]
	if w >= 11:
		crate_positions.append(Vector2i(lx0 + w - 3, ly0 + 2))

	for ci in crate_positions.size():
		var cp := crate_positions[ci]
		if absi(cp.x - door_lx) <= 1 and absi(cp.y - door_ly) <= 1:
			continue
		if chunk.get_tile(cp.x, cp.y) == ChunkData.TileType.FLOOR:
			chunk.set_tile(cp.x, cp.y, ChunkData.TileType.CRATE)
			var loot: Array = LOOT_POOLS[(house_seed + ci) % LOOT_POOLS.size()]
			chunk.add_entity({
				"entity_id": "%s_crate_%d" % [house_id, ci],
				"kind": "crate",
				"tile_x": base_tx + cp.x,
				"tile_y": base_ty + cp.y,
				"items": loot.duplicate(),
			})

	var b_ent := {
		"entity_id": house_id,
		"kind": "building",
		"role": "building",
		"bounds": Rect2i(base_tx + lx0, base_ty + ly0, w, h_len),
	}
	if levels > 1:
		b_ent["meta"] = {"levels": clampi(levels, 1, 5), "inferred_levels": false}
	chunk.add_entity(b_ent)

	# Deterministic trapped Survivor Encounter inside procedural houses.
	var surv_mod := 15 if sparse_survivor else 5
	if (house_seed % surv_mod) < 2:
		var surv_lx := lx0 + floori(float(w) / 2.0)
		var surv_ly := ly0 + floori(float(h_len) / 2.0)
		if chunk.get_tile(surv_lx, surv_ly) == ChunkData.TileType.FLOOR:
			var prof: Dictionary = (SURVIVOR_PROFILES[absi(house_seed) % SURVIVOR_PROFILES.size()] as Dictionary).duplicate(true)
			chunk.add_entity({
				"entity_id": "%s_survivor" % house_id,
				"kind": "survivor",
				"tile_x": base_tx + surv_lx,
				"tile_y": base_ty + surv_ly,
				"display_name": String(prof["name"]),
				"role_title": String(prof["role_title"]),
				"palette_variant": int(prof["palette_variant"]),
				"hp": 70,
				"rescued": false,
				"skills": prof["skills"],
				"work_priorities": prof["work_priorities"],
			})


static func _populate_vietnam_roadside_houses(chunk: ChunkData, base_tx: int, base_ty: int) -> void:
	## Places dense Vietnamese roadside shophouses ("nhà ống / nhà phố") along mapped roads
	## while keeping 1m sidewalks/alleys and never touching mapped roads or existing OSM buildings.
	if not chunk.tiles.has(ChunkData.TileType.ROAD):
		return
	var cx := chunk.key.cx
	var cy := chunk.key.cy
	for ly0 in range(2, ChunkData.SIZE - 10, 6):
		for lx0 in range(2, ChunkData.SIZE - 10, 6):
			var h := _hash4(cx, cy, lx0, ly0)
			if (h % 10) >= 8:
				continue
			var w := 5 + (h % 4)         # 5..8m
			var h_len := 6 + ((h >> 3) % 4) # 6..9m
			if lx0 + w >= ChunkData.SIZE - 1 or ly0 + h_len >= ChunkData.SIZE - 1:
				continue
			if not _is_area_grass(chunk, lx0 - 1, ly0 - 1, w + 2, h_len + 2):
				continue
			var road_side := _find_adjacent_road_side(chunk, lx0, ly0, w, h_len)
			if road_side < 0:
				continue
			var levels := 1 + ((h >> 6) % 4) # 1..4 stories
			var hid := "vn_rowhouse_%d_%d_%d_%d" % [cx, cy, lx0, ly0]
			_stamp_house(chunk, base_tx, base_ty, lx0, ly0, w, h_len, h, hid, road_side, levels, true)


static func _find_adjacent_road_side(chunk: ChunkData, lx0: int, ly0: int, w: int, h_len: int) -> int:
	# Check 2..3 tiles past the 1m sidewalk buffer along South(0), North(1), West(2), East(3).
	var xs: Array[int] = [lx0 + floori(float(w) / 2.0), lx0, lx0 + w - 1]
	var ys: Array[int] = [ly0 + floori(float(h_len) / 2.0), ly0, ly0 + h_len - 1]
	for dist in range(2, 4):
		for sx: int in xs:
			if ly0 - dist >= 0 and chunk.get_tile(sx, ly0 - dist) == ChunkData.TileType.ROAD:
				return 0
			if ly0 + h_len - 1 + dist < ChunkData.SIZE and chunk.get_tile(sx, ly0 + h_len - 1 + dist) == ChunkData.TileType.ROAD:
				return 1
		for sy: int in ys:
			if lx0 - dist >= 0 and chunk.get_tile(lx0 - dist, sy) == ChunkData.TileType.ROAD:
				return 2
			if lx0 + w - 1 + dist < ChunkData.SIZE and chunk.get_tile(lx0 + w - 1 + dist, sy) == ChunkData.TileType.ROAD:
				return 3
	return -1


static func _scatter_osm_building_crates(chunk: ChunkData, base_tx: int, base_ty: int) -> void:
	var placed := 0
	for ly in range(4, ChunkData.SIZE - 4, 8):
		for lx in range(4, ChunkData.SIZE - 4, 8):
			if placed >= 3:
				return
			if chunk.get_tile(lx, ly) != ChunkData.TileType.FLOOR:
				continue
			# Require all 8 neighbors to be FLOOR so doorways/corridors are never blocked.
			var open_around := true
			for oy in range(-1, 2):
				for ox in range(-1, 2):
					if chunk.get_tile(lx + ox, ly + oy) != ChunkData.TileType.FLOOR:
						open_around = false
						break
				if not open_around:
					break
			if not open_around:
				continue
			var h := _hash4(chunk.key.cx, chunk.key.cy, lx, ly)
			if (h % 4) != 0:
				continue
			chunk.set_tile(lx, ly, ChunkData.TileType.CRATE)
			var loot: Array = LOOT_POOLS[h % LOOT_POOLS.size()]
			chunk.add_entity({
				"entity_id": "osm_crate_%d_%d" % [base_tx + lx, base_ty + ly],
				"kind": "crate",
				"tile_x": base_tx + lx,
				"tile_y": base_ty + ly,
				"items": loot.duplicate(),
			})
			placed += 1

	# Also seed up to 1 trapped Survivor Encounter inside an open OSM building floor.
	for ly in range(8, ChunkData.SIZE - 8, 12):
		for lx in range(8, ChunkData.SIZE - 8, 12):
			if chunk.get_tile(lx, ly) != ChunkData.TileType.FLOOR:
				continue
			var clear_floor := true
			for oy in range(-1, 2):
				for ox in range(-1, 2):
					if chunk.get_tile(lx + ox, ly + oy) != ChunkData.TileType.FLOOR:
						clear_floor = false
						break
				if not clear_floor:
					break
			if not clear_floor:
				continue
			var h_s := _hash4(chunk.key.cx, chunk.key.cy, lx + 13, ly + 29)
			if (h_s % 3) != 0:
				continue
			var prof_s: Dictionary = (SURVIVOR_PROFILES[h_s % SURVIVOR_PROFILES.size()] as Dictionary).duplicate(true)
			chunk.add_entity({
				"entity_id": "osm_survivor_%d_%d" % [base_tx + lx, base_ty + ly],
				"kind": "survivor",
				"tile_x": base_tx + lx,
				"tile_y": base_ty + ly,
				"display_name": String(prof_s["name"]),
				"role_title": String(prof_s["role_title"]),
				"palette_variant": int(prof_s["palette_variant"]),
				"hp": 65,
				"rescued": false,
				"skills": prof_s["skills"],
				"work_priorities": prof_s["work_priorities"],
			})
			return


static func spawn_house_near_player(sim: RefCounted) -> Dictionary:
	## Interactive helper ([G] key): places a procedural house on nearby open grass tiles
	## inside the player's current chunk and rebuilds the chunk collider data.
	var p_pos: WorldPosition = sim.get("player_pos") as WorldPosition
	var streamer: ChunkStreamer = sim.get("streamer") as ChunkStreamer
	var region_id: String = String(sim.get("region_id"))
	var p_tile: Vector2i = p_pos.to_tile_coords()
	var ck: ChunkKey = p_pos.to_chunk_key()
	var chunk: ChunkData = streamer.get_chunk(region_id, ck.cx, ck.cy, ck.floor_id)
	if chunk == null:
		return {"ok": false, "reason": "chunk_unloaded"}

	var base_tx: int = ck.cx * ChunkData.SIZE
	var base_ty: int = ck.cy * ChunkData.SIZE
	var plx: int = p_tile.x - base_tx
	var ply: int = p_tile.y - base_ty
	var w := 9
	var h_len := 7

	for radius in range(3, 24):
		for dy in range(-radius, radius + 1, 2):
			for dx in range(-radius, radius + 1, 2):
				var lx0: int = plx + dx
				var ly0: int = ply + dy
				if lx0 < 1 or ly0 < 1 or lx0 + w >= ChunkData.SIZE - 1 or ly0 + h_len >= ChunkData.SIZE - 1:
					continue
				if _is_area_grass(chunk, lx0 - 1, ly0 - 1, w + 2, h_len + 2):
					var hid := "player_gen_house_%d_%d" % [base_tx + lx0, base_ty + ly0]
					_stamp_house(chunk, base_tx, base_ty, lx0, ly0, w, h_len, absi(lx0 * 31 + ly0 * 17), hid)
					if streamer != null and streamer.get("chunk_colliders") is Dictionary:
						(streamer.get("chunk_colliders") as Dictionary)[ck.to_id()] = ChunkColliderBuilder.build_collision_data(chunk)
					return {"ok": true, "entity_id": hid, "chunk_id": ck.to_id(), "wx": base_tx + lx0, "wy": base_ty + ly0}

	return {"ok": false, "reason": "no_open_grass_in_chunk"}


static func spawn_rescue_encounter_near(
	sim: RefCounted,
	center_pos: WorldPosition,
	profile: Dictionary = {}
) -> Dictionary:
	var streamer: ChunkStreamer = sim.get("streamer") as ChunkStreamer if sim != null else null
	if sim == null or streamer == null or center_pos == null:
		return {}
	var region_id: String = String(sim.get("region_id"))
	var base := center_pos.to_tile_coords()
	var floor_id := center_pos.floor_id
	var chosen := Vector2i(2147483647, 2147483647)

	# Prefer an interior FLOOR tile inside a loaded building 4..26m away, else open GRASS.
	for ring in [true, false]:
		for r in range(4, 28, 2):
			for dy in range(-r, r + 1, 2):
				for dx in range(-r, r + 1, 2):
					if absi(dx) < r and absi(dy) < r:
						continue
					var cand := base + Vector2i(dx, dy)
					var t: int = streamer.get_tile_at(region_id, cand.x, cand.y, floor_id)
					if ring and t != ChunkData.TileType.FLOOR:
						continue
					if not ring and t != ChunkData.TileType.GRASS:
						continue
					if sim.call("is_structure_blocking_tile", region_id, cand.x, cand.y, floor_id):
						continue
					chosen = cand
					break
				if chosen.x != 2147483647:
					break
			if chosen.x != 2147483647:
				break
		if chosen.x != 2147483647:
			break

	if chosen.x == 2147483647:
		return {}

	var prof := profile.duplicate(true)
	if prof.is_empty():
		prof = (SURVIVOR_PROFILES[absi(chosen.x * 17 + chosen.y * 31) % SURVIVOR_PROFILES.size()] as Dictionary).duplicate(true)
	var eid := String(prof.get("entity_id", "distress_%d_%d_%d" % [chosen.x, chosen.y, floor_id]))
	var ent := {
		"entity_id": eid,
		"kind": "survivor",
		"tile_x": chosen.x,
		"tile_y": chosen.y,
		"floor_id": floor_id,
		"display_name": String(prof.get("display_name", prof.get("name", "Survivor"))),
		"role_title": String(prof.get("role_title", "Survivor")),
		"palette_variant": int(prof.get("palette_variant", 1)),
		"hp": int(prof.get("hp", 70)),
		"rescued": false,
		"skills": (prof.get("skills", {}) as Dictionary).duplicate(true),
		"work_priorities": (prof.get("work_priorities", {}) as Dictionary).duplicate(true),
	}
	streamer.add_dynamic_survivor(region_id, chosen.x, chosen.y, floor_id, ent)
	return ent


static func _is_area_grass(chunk: ChunkData, lx0: int, ly0: int, w: int, h_len: int) -> bool:
	for ly in range(ly0, ly0 + h_len):
		for lx in range(lx0, lx0 + w):
			if chunk.get_tile(lx, ly) != ChunkData.TileType.GRASS:
				return false
	return true
