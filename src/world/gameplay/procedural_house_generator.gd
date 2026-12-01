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
		},
	}
	chunk.add_entity(b_ent)
	if archetype != "supermarket_vn":
		_furnish_building_interior(chunk, base_tx, base_ty, Rect2i(lx0, ly0, w, h_len), archetype, house_seed, house_id, true)

	# Deterministic trapped Survivor Encounter inside procedural houses.
	var surv_mod := 15 if sparse_survivor else 5
	if archetype != "supermarket_vn" and (house_seed % surv_mod) < 2:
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
			var w := 4 + (h % 3)         # 4..6m
			var h_len := 5 + ((h >> 3) % 3) # 5..7m
			if lx0 + w >= ChunkData.SIZE - 1 or ly0 + h_len >= ChunkData.SIZE - 1:
				continue
			if not _is_area_grass(chunk, lx0 - 1, ly0 - 1, w + 2, h_len + 2):
				continue
			var road_side := _find_adjacent_road_side(chunk, lx0, ly0, w, h_len)
			if road_side < 0:
				continue
			var levels := 1 + ((h >> 6) & 1) # 1..2 stories
			var r_arch := "townhouse_vn" if levels >= 2 else ("minimart_vn" if (h % 5) == 0 else "cottage_vn")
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


static func _has_overlapping_entity(chunk: ChunkData, world_rect: Rect2i) -> bool:
	for ent: Dictionary in chunk.entities:
		var bounds: Variant = ent.get("bounds")
		if bounds is Rect2i:
			if (bounds as Rect2i).intersects(world_rect):
				return true
		elif bounds is Rect2:
			var r := bounds as Rect2
			if Rect2i(floori(r.position.x), floori(r.position.y), ceili(r.size.x), ceili(r.size.y)).intersects(world_rect):
				return true
		elif bounds is Array and (bounds as Array).size() == 4:
			var ba := bounds as Array
			var br := Rect2i(int(ba[0]), int(ba[1]), int(ba[2]) - int(ba[0]), int(ba[3]) - int(ba[1]))
			if br.intersects(world_rect):
				return true
		elif ent.has("tile_x") and ent.has("tile_y"):
			if world_rect.has_point(Vector2i(int(ent["tile_x"]), int(ent["tile_y"]))):
				return true
	return false


static func _stamp_solid_supermarket(
	chunk: ChunkData,
	base_tx: int,
	base_ty: int,
	lx0: int,
	ly0: int,
	bld_lx: int,
	bld_ly: int,
	bld_w: int,
	bld_h: int,
	campus_w: int,
	campus_h: int,
	house_id: String,
	streamer: ChunkStreamer = null,
	cid: String = ""
) -> void:
	# Clear all procedural trees inside the 20x24 supermarket campus (+3 tile border so canopies never poke in).
	if streamer != null and cid != "":
		var bucket: Dictionary = streamer.cleared_trees.get(cid, {}) as Dictionary
		var ty_min := maxi(0, ly0 - 3)
		var ty_max := mini(ChunkData.SIZE, ly0 + campus_h + 3)
		var tx_min := maxi(0, lx0 - 3)
		var tx_max := mini(ChunkData.SIZE, lx0 + campus_w + 3)
		for cy_t in range(ty_min, ty_max):
			for cx_t in range(tx_min, tx_max):
				bucket[cy_t * ChunkData.SIZE + cx_t] = true
		streamer.cleared_trees[cid] = bucket

	# Solid WALL block matching the building footprint in supermarket_building.png.
	for dy in bld_h:
		for dx in bld_w:
			chunk.set_tile(bld_lx + dx, bld_ly + dy, ChunkData.TileType.WALL)
	var ent_lx := bld_lx + bld_w + 1
	var ent_ly := ly0 + 14
	chunk.set_tile(ent_lx, ent_ly, ChunkData.TileType.GRASS)
	var entrance_tile := Vector2i(base_tx + ent_lx, base_ty + ent_ly)
	chunk.add_entity({
		"entity_id": house_id,
		"kind": "building",
		"role": "building",
		"poi_role": "market",
		"bounds": Rect2i(base_tx + bld_lx, base_ty + bld_ly, bld_w, bld_h),
		"meta": {
			"levels": 1,
			"inferred_levels": false,
			"archetype": "supermarket_vn",
			"poi_role": "market",
			"campus_bounds": Rect2i(base_tx + lx0, base_ty + ly0, campus_w, campus_h),
			"entrance_tile": entrance_tile,
			"interior_size": Vector2i(20, 28),
			"interior_zoom": 0.90,
			"solid_exterior": true,
			"empty_interior": true,
		},
	})


static func spawn_supermarket_near_player(sim: RefCounted, center_pos: WorldPosition = null) -> Dictionary:
	## Interactive helper ([Ctrl+Shift+G]): places a 4x-area (20x24m) supermarket campus
	## with walkable exterior courtyard, solid impassable building block, and 1 front entrance portal.
	if sim == null:
		return {"ok": false, "reason": "no_sim"}
	var p_pos: WorldPosition = center_pos if center_pos != null else (sim.get("player_pos") as WorldPosition)
	var streamer: ChunkStreamer = sim.get("streamer") as ChunkStreamer
	if p_pos == null or streamer == null:
		return {"ok": false, "reason": "uninitialized"}
	var region_id: String = String(sim.get("region_id"))
	var p_tile: Vector2i = p_pos.to_tile_coords()
	var ck: ChunkKey = p_pos.to_chunk_key()
	var campus_w := 20
	var campus_h := 24
	var bld_w := 7
	var bld_h := 17

	var offsets: Array[Vector2i] = [Vector2i.ZERO]
	for ring in range(1, 3):
		for dy_c in range(-ring, ring + 1):
			for dx_c in range(-ring, ring + 1):
				if absi(dx_c) == ring or absi(dy_c) == ring:
					offsets.append(Vector2i(dx_c, dy_c))

	for off in offsets:
		var cand_ck := ChunkKey.new(region_id, ck.cx + off.x, ck.cy + off.y, ck.floor_id)
		var chunk: ChunkData = streamer.get_chunk(region_id, cand_ck.cx, cand_ck.cy, cand_ck.floor_id)
		if chunk == null:
			continue
		var base_tx: int = cand_ck.cx * ChunkData.SIZE
		var base_ty: int = cand_ck.cy * ChunkData.SIZE
		var plx: int = clampi(p_tile.x - base_tx, 1, ChunkData.SIZE - campus_w - 1)
		var ply: int = clampi(p_tile.y - base_ty, 1, ChunkData.SIZE - campus_h - 1)
		for radius in range(2, 58, 2):
			for dy in range(-radius, radius + 1, 2):
				for dx in range(-radius, radius + 1, 2):
					var lx0: int = plx + dx
					var ly0: int = ply + dy
					if lx0 < 2 or ly0 < 2 or lx0 + campus_w + 2 > ChunkData.SIZE or ly0 + campus_h + 2 > ChunkData.SIZE:
						continue
					if not _is_area_grass(chunk, lx0 - 2, ly0 - 2, campus_w + 4, campus_h + 4):
						continue
					var check_rect := Rect2i(base_tx + lx0 - 4, base_ty + ly0 - 4, campus_w + 8, campus_h + 8)
					if _has_overlapping_entity(chunk, check_rect):
						continue
					var bld_lx := lx0
					var bld_ly := ly0 + 7
					var hid := "player_gen_supermarket_%d_%d" % [base_tx + lx0, base_ty + ly0]
					var cand_cid := cand_ck.to_id()
					_stamp_solid_supermarket(chunk, base_tx, base_ty, lx0, ly0, bld_lx, bld_ly, bld_w, bld_h, campus_w, campus_h, hid, streamer, cand_cid)
					if streamer.get("chunk_colliders") is Dictionary:
						(streamer.get("chunk_colliders") as Dictionary)[cand_cid] = ChunkColliderBuilder.build_collision_data(chunk)
					return {"ok": true, "entity_id": hid, "chunk_id": cand_cid, "wx": base_tx + lx0, "wy": base_ty + ly0}

	return {"ok": false, "reason": "no_open_space_nearby"}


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


static func _tile_near_door(chunk: ChunkData, lx: int, ly: int) -> bool:
	for dy in range(-1, 2):
		for dx in range(-1, 2):
			var t := chunk.get_tile(lx + dx, ly + dy)
			if t == ChunkData.TileType.DOOR_CLOSED or t == ChunkData.TileType.DOOR_OPEN:
				return true
	return false


static func _furnish_loot_for_prop(prop_id: String) -> Array[String]:
	match prop_id:
		"fridge":
			return ["food", "Water Bottle"]
		"stove":
			return ["Canned Soup", "food"]
		"med_cabinet":
			return ["medkit", "Bandage"]
		"workbench":
			return ["scrap", "components"]
		"shelf":
			return ["food", "scrap"]
		"counter":
			return ["food", "cloth"]
		"bed":
			return ["cloth", "Bandage"]
		_:
			return ["wood", "food"]


static func _furnish_building_interior(
	chunk: ChunkData,
	base_tx: int,
	base_ty: int,
	local_rect: Rect2i,
	archetype: String,
	seed_val: int,
	house_id: String,
	allow_partition: bool = false
) -> void:
	var lx0 := local_rect.position.x
	var ly0 := local_rect.position.y
	var w := local_rect.size.x
	var h_len := local_rect.size.y
	if w < 4 or h_len < 4:
		return

	# Optional interior partition wall with a doorway on medium/large houses
	if allow_partition and w >= 7 and h_len >= 6 and (seed_val & 1) == 0:
		var split_y := ly0 + (h_len >> 1)
		if chunk.get_tile(lx0, split_y) == ChunkData.TileType.WALL and chunk.get_tile(lx0 + w - 1, split_y) == ChunkData.TileType.WALL:
			var door_x := lx0 + (w >> 1)
			var safe_row := true
			for px in range(lx0 + 1, lx0 + w - 1):
				if chunk.get_tile(px, split_y) != ChunkData.TileType.FLOOR or _tile_near_door(chunk, px, split_y):
					safe_row = false
					break
			if safe_row:
				for px in range(lx0 + 1, lx0 + w - 1):
					chunk.set_tile(px, split_y, ChunkData.TileType.DOOR_CLOSED if px == door_x else ChunkData.TileType.WALL)
				chunk.add_entity({
					"entity_id": "%s_int_door" % house_id,
					"kind": "door",
					"tile_x": base_tx + door_x,
					"tile_y": base_ty + split_y,
					"default_open": false,
				})

	var prop_list: Array[String] = ["table", "bed", "fridge", "stove", "sofa"]
	if archetype == "minimart_vn":
		prop_list = ["counter", "shelf", "fridge", "shelf", "table"]
	elif archetype == "supermarket_vn":
		prop_list = ["shelf", "shelf", "fridge", "counter", "shelf", "shelf"]
	elif archetype == "clinic_vn":
		prop_list = ["med_cabinet", "bed", "table", "med_cabinet", "sofa"]
	elif archetype == "workshop_vn":
		prop_list = ["workbench", "shelf", "storage_crate", "table", "workbench"]

	var used: Dictionary = {}
	var placed := 0
	var max_props := 14 if archetype == "supermarket_vn" else 5
	var step_x := 3 if archetype == "supermarket_vn" else 2
	var step_y := 3 if archetype == "supermarket_vn" else 2
	for ly in range(ly0 + 1, ly0 + h_len - 1, step_y):
		for lx in range(lx0 + 1, lx0 + w - 1, step_x):
			if placed >= max_props:
				return
			if chunk.get_tile(lx, ly) != ChunkData.TileType.FLOOR:
				continue
			if _tile_near_door(chunk, lx, ly) or used.has(Vector2i(lx, ly)):
				continue
			used[Vector2i(lx, ly)] = true
			var pid := prop_list[placed % prop_list.size()]
			chunk.add_entity({
				"entity_id": "%s_prop_%d" % [house_id, placed],
				"kind": "furniture",
				"prop_id": pid,
				"tile_x": base_tx + lx,
				"tile_y": base_ty + ly,
				"lootable": true,
				"looted": false,
				"items": _furnish_loot_for_prop(pid),
			})
			placed += 1


static func _furnish_osm_buildings(chunk: ChunkData, base_tx: int, base_ty: int) -> void:
	var furnished_prefixes: Dictionary = {}
	for f_ent: Dictionary in chunk.entities:
		if String(f_ent.get("kind", "")) == "furniture":
			var fid := String(f_ent.get("entity_id", ""))
			var p_idx := fid.rfind("_prop_")
			if p_idx > 0:
				furnished_prefixes[fid.substr(0, p_idx)] = true
	for ent: Dictionary in chunk.entities:
		if String(ent.get("kind", ent.get("role", ""))) != "building":
			continue
		var eid := String(ent.get("entity_id", ent.get("id", "")))
		if (not eid.begins_with("osm:") and not eid.begins_with("way/")) or furnished_prefixes.has(eid):
			continue
		var b: Variant = ent.get("bounds")
		if not (b is Rect2i):
			continue
		var br := b as Rect2i
		var local_rect := Rect2i(br.position.x - base_tx, br.position.y - base_ty, br.size.x, br.size.y)
		var meta: Dictionary = ent.get("meta", {}) as Dictionary
		var arch := String(meta.get("archetype", "cottage_vn"))
		_furnish_building_interior(chunk, base_tx, base_ty, local_rect, arch, absi(eid.hash()), eid, false)
