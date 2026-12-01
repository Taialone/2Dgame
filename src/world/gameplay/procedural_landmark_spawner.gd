class_name ProceduralLandmarkSpawner
extends RefCounted
## Interactive/event spawners for procedural houses, supermarkets, and rescue encounters.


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
				if ProceduralHouseGenerator._is_area_grass(chunk, lx0 - 1, ly0 - 1, w + 2, h_len + 2):
					var hid := "player_gen_house_%d_%d" % [base_tx + lx0, base_ty + ly0]
					ProceduralHouseGenerator._stamp_house(chunk, base_tx, base_ty, lx0, ly0, w, h_len, absi(lx0 * 31 + ly0 * 17), hid)
					if streamer != null and streamer.get("chunk_colliders") is Dictionary:
						(streamer.get("chunk_colliders") as Dictionary)[ck.to_id()] = ChunkColliderBuilder.build_collision_data(chunk)
					return {"ok": true, "entity_id": hid, "chunk_id": ck.to_id(), "wx": base_tx + lx0, "wy": base_ty + ly0}

	return {"ok": false, "reason": "no_open_grass_in_chunk"}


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
					if not ProceduralHouseGenerator._is_area_grass(chunk, lx0 - 2, ly0 - 2, campus_w + 4, campus_h + 4):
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
		prof = (ProceduralHouseGenerator.SURVIVOR_PROFILES[absi(chosen.x * 17 + chosen.y * 31) % ProceduralHouseGenerator.SURVIVOR_PROFILES.size()] as Dictionary).duplicate(true)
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

