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
	{"name": "Elena", "role_title": "Medic", "palette_variant": 1, "skills": {"construction": 3, "mining": 2, "farming": 5, "shooting": 4, "melee": 3, "medical": 9}, "work_priorities": {"firefight": 1, "patient": 1, "doctor": 1, "construct": 4, "chop": 3, "plant": 2, "haul": 2, "clean": 2}},
	{"name": "Lucas", "role_title": "Builder", "palette_variant": 2, "skills": {"construction": 9, "mining": 6, "farming": 3, "shooting": 4, "melee": 5, "medical": 2}, "work_priorities": {"firefight": 1, "patient": 1, "doctor": 4, "construct": 1, "chop": 2, "plant": 4, "haul": 3, "clean": 3}},
	{"name": "Nadia", "role_title": "Scout", "palette_variant": 3, "skills": {"construction": 4, "mining": 5, "farming": 4, "shooting": 8, "melee": 7, "medical": 3}, "work_priorities": {"firefight": 1, "patient": 1, "doctor": 3, "construct": 3, "chop": 1, "plant": 3, "haul": 1, "clean": 4}},
	{"name": "Hana", "role_title": "Botanist", "palette_variant": 4, "skills": {"construction": 4, "mining": 3, "farming": 9, "shooting": 4, "melee": 4, "medical": 5}, "work_priorities": {"firefight": 1, "patient": 1, "doctor": 2, "construct": 3, "chop": 2, "plant": 1, "haul": 2, "clean": 2}},
	{"name": "Marcus", "role_title": "Engineer", "palette_variant": 5, "skills": {"construction": 8, "mining": 7, "farming": 3, "shooting": 6, "melee": 4, "medical": 4}, "work_priorities": {"firefight": 1, "patient": 1, "doctor": 3, "construct": 1, "chop": 2, "plant": 4, "haul": 2, "clean": 3}},
]
const InteriorBuilder = preload("res://src/world/gameplay/procedural_interior_builder.gd")
const LandmarkSpawner = preload("res://src/world/gameplay/procedural_landmark_spawner.gd")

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

			var arch_roll := (h >> 12) % 100
			var arch := "cottage_vn"
			var role := "residential"
			var w := 6 + (h % 3)         # 6..8m
			var h_len := 6 + ((h >> 3) % 2) # 6..7m
			var levels := 1
			if arch_roll < 40:
				arch = "cottage_vn"
				role = "residential"
				levels = 1
			elif arch_roll < 65:
				arch = "townhouse_vn"
				role = "residential"
				w = 5 + (h % 2)             # 5..6m
				h_len = 7 + ((h >> 3) % 3)  # 7..9m
				levels = 2
			elif arch_roll < 79:
				arch = "minimart_vn"
				role = "market"
				w = 7 + (h % 3)             # 7..9m
				h_len = 6 + ((h >> 3) % 2)  # 6..7m
				levels = 1
			elif arch_roll < 89:
				arch = "clinic_vn"
				role = "medical"
				w = 7 + (h % 2)             # 7..8m
				h_len = 6 + ((h >> 3) % 2)  # 6..7m
				levels = 1 if (h & 1) == 0 else 2
			elif arch_roll < 92:
				arch = "workshop_vn"
				role = "industrial"
				w = 8 + (h % 2)             # 8..9m
				h_len = 7 + ((h >> 3) % 2)  # 7..8m
				levels = 1
			else:
				arch = "supermarket_vn"
				role = "market"
				w = 12
				h_len = 10
				levels = 1
			var lx0 := ox + 2 + ((h >> 5) % maxi(1, LOT_SIZE - 4 - w))
			var ly0 := oy + 2 + ((h >> 8) % maxi(1, LOT_SIZE - 4 - h_len))
			_stamp_house(chunk, base_tx, base_ty, lx0, ly0, w, h_len, h, "auto_house_%d_%d_%d_%d" % [cx, cy, sx, sy], -1, levels, false, arch, role)

	# 3. Scatter safe interior crates & Project Zomboid-style furniture inside large OSM buildings.
	_scatter_osm_building_crates(chunk, base_tx, base_ty)
	_furnish_osm_buildings(chunk, base_tx, base_ty)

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
	sparse_survivor: bool = false,
	archetype: String = "cottage_vn",
	poi_role: String = "residential"
) -> void:
	for dy in h_len:
		for dx in w:
			var is_edge := (dx == 0 or dx == w - 1 or dy == 0 or dy == h_len - 1)
			chunk.set_tile(lx0 + dx, ly0 + dy, ChunkData.TileType.WALL if is_edge else ChunkData.TileType.FLOOR)

	# Pick door side: 0=South, 1=North, 2=West, 3=East (default 3=+X to match build-construction portal orientation).
	var resolved_side := door_side if door_side >= 0 else 3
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
	var ent_wx := door_wx
	var ent_wy := door_wy
	match resolved_side:
		0:
			ent_wy -= 1
		1:
			ent_wy += 1
		2:
			ent_wx -= 1
		3:
			ent_wx += 1
	var entrance_tile := Vector2i(ent_wx, ent_wy)
	chunk.add_entity({
		"entity_id": "%s_door" % house_id,
		"kind": "door",
		"tile_x": door_wx,
		"tile_y": door_wy,
		"default_open": false,
	})

	# Place 1 or 2 loot crates safely away from the doorway inside the house (skip for empty supermarket interior).
	var crate_positions: Array[Vector2i] = []
	if archetype != "supermarket_vn":
		crate_positions.append(Vector2i(lx0 + 2, ly0 + h_len - 3))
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
		"poi_role": poi_role,
		"bounds": Rect2i(base_tx + lx0, base_ty + ly0, w, h_len),
		"meta": {
			"levels": clampi(levels, 1, 3),
			"inferred_levels": false,
			"archetype": archetype,
			"poi_role": poi_role,
			"entrance_tile": entrance_tile,
			"portal_building": true,
			"solid_exterior": true,
			"interior_size": Vector2i(w, h_len),
			"style_seed": house_seed,
		},
	}
	chunk.add_entity(b_ent)
	if archetype != "supermarket_vn":
		_furnish_building_interior(chunk, base_tx, base_ty, Rect2i(lx0, ly0, w, h_len), archetype, house_seed, house_id, true)

	# Build-construction rule: exterior footprint is solid WALL on floor_id=0; entry is exclusively via [E] portal to floor_id=1.
	for dy_w in h_len:
		for dx_w in w:
			chunk.set_tile(lx0 + dx_w, ly0 + dy_w, ChunkData.TileType.WALL)
	chunk.set_tile(ent_wx - base_tx, ent_wy - base_ty, ChunkData.TileType.GRASS)

	# Deterministic trapped Survivor Encounter placed just outside entrance if solid exterior.
	var surv_mod := 15 if sparse_survivor else 5
	if archetype != "supermarket_vn" and (house_seed % surv_mod) < 2:
		var surv_lx := ent_wx - base_tx
		var surv_ly := ent_wy - base_ty
		if surv_lx >= 0 and surv_lx < ChunkData.SIZE and surv_ly >= 0 and surv_ly < ChunkData.SIZE:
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
	var is_urban_chunk := false
	for ent: Dictionary in chunk.entities:
		if ent.get("kind", "") == "building":
			is_urban_chunk = true
			break
	var cx := chunk.key.cx
	var cy := chunk.key.cy
	for ly0 in range(2, ChunkData.SIZE - 10, 6):
		for lx0 in range(2, ChunkData.SIZE - 10, 6):
			var h := _hash4(cx, cy, lx0, ly0)
			if (h % 10) >= (7 if is_urban_chunk else 4):
				continue
			var w := 4 + (h % 3)         # 4..6m
			var h_len := 5 + ((h >> 3) % 3) # 5..7m
			if lx0 + w >= ChunkData.SIZE - 1 or ly0 + h_len >= ChunkData.SIZE - 1:
				continue
			if not _is_area_grass(chunk, lx0 - 1, ly0 - 1, w + 2, h_len + 2):
				continue
			var road_side := _find_adjacent_road_side(chunk, lx0, ly0, w, h_len)
			if road_side < 0:
				continue
			var levels := (2 + ((h >> 6) & 1)) if is_urban_chunk else 1
			var r_arch := "townhouse_vn" if is_urban_chunk else ("minimart_vn" if (h % 6) == 0 else "cottage_vn")
			if is_urban_chunk and (h % 5) == 0:
				r_arch = "minimart_vn"
				levels = 1
			var r_role := "market" if r_arch == "minimart_vn" else "residential"
			var hid := "vn_rowhouse_%d_%d_%d_%d" % [cx, cy, lx0, ly0]
			_stamp_house(chunk, base_tx, base_ty, lx0, ly0, w, h_len, h, hid, road_side, levels, true, r_arch, r_role)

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
	return LandmarkSpawner.spawn_house_near_player(sim)

static func _stamp_solid_supermarket(chunk: ChunkData, base_tx: int, base_ty: int, lx0: int, ly0: int, bld_lx: int, bld_ly: int, bld_w: int, bld_h: int, campus_w: int, campus_h: int, house_id: String, streamer: ChunkStreamer = null, cid: String = "") -> void:
	LandmarkSpawner._stamp_solid_supermarket(chunk, base_tx, base_ty, lx0, ly0, bld_lx, bld_ly, bld_w, bld_h, campus_w, campus_h, house_id, streamer, cid)

static func spawn_supermarket_near_player(sim: RefCounted, center_pos: WorldPosition = null) -> Dictionary:
	return LandmarkSpawner.spawn_supermarket_near_player(sim, center_pos)

static func spawn_rescue_encounter_near(sim: RefCounted, center_pos: WorldPosition, profile: Dictionary = {}) -> Dictionary:
	return LandmarkSpawner.spawn_rescue_encounter_near(sim, center_pos, profile)

static func _is_area_grass(chunk: ChunkData, lx0: int, ly0: int, w: int, h_len: int) -> bool:
	for ly in range(ly0, ly0 + h_len):
		for lx in range(lx0, lx0 + w):
			if chunk.get_tile(lx, ly) != ChunkData.TileType.GRASS:
				return false
	return true

static func _tile_near_door(chunk: ChunkData, lx: int, ly: int) -> bool:
	return InteriorBuilder._tile_near_door(chunk, lx, ly)

static func _furnish_building_interior(chunk: ChunkData, base_tx: int, base_ty: int, local_rect: Rect2i, archetype: String, seed_val: int, b_id: String, force_bed: bool = false) -> void:
	InteriorBuilder._furnish_building_interior(chunk, base_tx, base_ty, local_rect, archetype, seed_val, b_id, force_bed)

static func _furnish_osm_buildings(chunk: ChunkData, base_tx: int, base_ty: int) -> void:
	InteriorBuilder._furnish_osm_buildings(chunk, base_tx, base_ty)
