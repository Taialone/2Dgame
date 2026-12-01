class_name ChunkStreamer
extends RefCounted
## Manages Chebyshev chunk windows (sim=2, visible=4, prefetch=6, unload=7)
## and applies persistent ChunkDelta (doors, crates, tile_overrides, cleared_trees,
## built_doors, placed_structures, ground_items) on chunk load.

const SIM_RADIUS := 2
const VISIBLE_RADIUS := 4
const PREFETCH_RADIUS := 6
const UNLOAD_RADIUS := 7

var reader: RefCounted
var loaded_chunks: Dictionary = {} # String (ChunkKey.to_id()) -> ChunkData
var entity_deltas: Dictionary = {} # String (entity_id) -> Dictionary
var tile_overrides: Dictionary = {} # cid -> Dictionary[int (local_idx), int (TileType)]
var cleared_trees: Dictionary = {} # cid -> Dictionary[int (local_idx), bool]
var built_doors: Dictionary = {} # cid -> Array[Dictionary]
var placed_structures: Dictionary = {} # tile_key -> Dictionary
var chunk_structures: Dictionary = {} # cid -> Dictionary[int (local_idx), Dictionary]
var dynamic_survivors: Dictionary = {} # cid -> Array[Dictionary]
var ground_items: Dictionary = {} # item_id -> Dictionary
var load_count: int = 0
var unload_count: int = 0
var active_load_radius: int = PREFETCH_RADIUS


func _init(p_reader: RefCounted = null, p_load_radius: int = PREFETCH_RADIUS) -> void:
	reader = p_reader if p_reader != null else ChunkFixtureReader.new()
	active_load_radius = p_load_radius


static func split_tile(region_id: String, tx: int, ty: int, floor_id: int = 0) -> Dictionary:
	var cx_split := WorldPosition.floor_divmod(tx, ChunkData.SIZE)
	var cy_split := WorldPosition.floor_divmod(ty, ChunkData.SIZE)
	var cx: int = cx_split["q"]
	var cy: int = cy_split["q"]
	var lx: int = cx_split["r"]
	var ly: int = cy_split["r"]
	return {
		"cid": "%s:%d:%d:%d" % [region_id, cx, cy, floor_id],
		"tile_key": "%s:%d:%d:%d" % [region_id, tx, ty, floor_id],
		"cx": cx,
		"cy": cy,
		"lx": lx,
		"ly": ly,
		"local_idx": ly * ChunkData.SIZE + lx,
	}


func update_center(center: ChunkKey) -> void:
	var to_unload: Array[String] = []
	for cid in loaded_chunks.keys():
		var chunk: ChunkData = loaded_chunks[cid]
		if (
			chunk.key.region_id != center.region_id
			or chunk.key.floor_id != center.floor_id
			or chunk.key.chebyshev_distance(center) > maxi(UNLOAD_RADIUS, active_load_radius + 1)
		):
			to_unload.append(cid)

	for cid in to_unload:
		loaded_chunks.erase(cid)
		unload_count += 1

	for dy in range(-active_load_radius, active_load_radius + 1):
		for dx in range(-active_load_radius, active_load_radius + 1):
			var key := ChunkKey.new(center.region_id, center.cx + dx, center.cy + dy, center.floor_id)
			var cid := key.to_id()
			if not loaded_chunks.has(cid):
				var chunk: ChunkData = reader.call("read_chunk", key)
				_apply_deltas_to_chunk(chunk)
				loaded_chunks[cid] = chunk
				load_count += 1


func force_unload_all() -> void:
	unload_count += loaded_chunks.size()
	loaded_chunks.clear()


func reload_osm_block(region_id: String, bkey: Vector2i, block_chunks: int = 8) -> Array[String]:
	var reloaded: Array[String] = []
	if reader == null:
		return reloaded
	for cid: String in loaded_chunks.keys():
		var chunk: ChunkData = loaded_chunks[cid]
		if chunk.key.region_id != region_id:
			continue
		if floori(float(chunk.key.cx) / float(block_chunks)) == bkey.x and floori(float(chunk.key.cy) / float(block_chunks)) == bkey.y:
			var fresh: ChunkData = reader.read_chunk(chunk.key)
			if fresh != null:
				_apply_deltas_to_chunk(fresh)
				loaded_chunks[cid] = fresh
				reloaded.append(cid)
	return reloaded


func get_chunk(region_id: String, cx: int, cy: int, floor_id: int = 0) -> ChunkData:
	var cid := "%s:%d:%d:%d" % [region_id, cx, cy, floor_id]
	return loaded_chunks.get(cid, null) as ChunkData


func has_chunk_for_position(pos: WorldPosition) -> bool:
	var key := pos.to_chunk_key()
	return loaded_chunks.has(key.to_id())


func get_tile_at(region_id: String, tile_x: int, tile_y: int, floor_id: int = 0) -> int:
	var cx_split := WorldPosition.floor_divmod(tile_x, ChunkData.SIZE)
	var cy_split := WorldPosition.floor_divmod(tile_y, ChunkData.SIZE)
	var chunk := get_chunk(region_id, cx_split["q"], cy_split["q"], floor_id)
	if chunk == null:
		return -1
	return chunk.get_tile(cx_split["r"], cy_split["r"])


func set_tile_override(region_id: String, tx: int, ty: int, floor_id: int, tile_type: int) -> String:
	var info := split_tile(region_id, tx, ty, floor_id)
	var cid := String(info["cid"])
	var lidx := int(info["local_idx"])
	var bucket: Dictionary = tile_overrides.get(cid, {})
	bucket[lidx] = tile_type
	tile_overrides[cid] = bucket
	var chunk := loaded_chunks.get(cid, null) as ChunkData
	if chunk != null:
		chunk.set_tile(int(info["lx"]), int(info["ly"]), tile_type)
	return cid


func clear_tile_override(region_id: String, tx: int, ty: int, floor_id: int) -> String:
	var info := split_tile(region_id, tx, ty, floor_id)
	var cid := String(info["cid"])
	var lidx := int(info["local_idx"])
	if tile_overrides.has(cid):
		var bucket: Dictionary = tile_overrides[cid]
		bucket.erase(lidx)
		if bucket.is_empty():
			tile_overrides.erase(cid)
	return cid


func mark_tree_cleared(region_id: String, tx: int, ty: int, floor_id: int = 0) -> String:
	var info := split_tile(region_id, tx, ty, floor_id)
	var cid := String(info["cid"])
	var lidx := int(info["local_idx"])
	var bucket: Dictionary = cleared_trees.get(cid, {})
	bucket[lidx] = true
	cleared_trees[cid] = bucket
	return cid


func is_tree_cleared(region_id: String, tx: int, ty: int, floor_id: int = 0) -> bool:
	var info := split_tile(region_id, tx, ty, floor_id)
	var cid := String(info["cid"])
	if not cleared_trees.has(cid):
		return false
	return bool((cleared_trees[cid] as Dictionary).get(int(info["local_idx"]), false))


func add_built_door(region_id: String, tx: int, ty: int, floor_id: int, entity_id: String) -> String:
	var info := split_tile(region_id, tx, ty, floor_id)
	var cid := String(info["cid"])
	var list: Array = built_doors.get(cid, [])
	for d in list:
		if String((d as Dictionary).get("entity_id", "")) == entity_id:
			return cid
	var door_ent := {
		"kind": "door",
		"entity_id": entity_id,
		"tile_x": tx,
		"tile_y": ty,
		"default_open": false,
		"player_built": true,
	}
	list.append(door_ent)
	built_doors[cid] = list
	var chunk := loaded_chunks.get(cid, null) as ChunkData
	if chunk != null:
		chunk.add_entity(door_ent.duplicate(true))
	return cid


func remove_built_door(region_id: String, tx: int, ty: int, floor_id: int) -> void:
	var info := split_tile(region_id, tx, ty, floor_id)
	var cid := String(info["cid"])
	if built_doors.has(cid):
		var list: Array = built_doors[cid]
		for i in range(list.size() - 1, -1, -1):
			var d := list[i] as Dictionary
			if int(d.get("tile_x", 0)) == tx and int(d.get("tile_y", 0)) == ty:
				entity_deltas.erase(String(d.get("entity_id", "")))
				list.remove_at(i)
		if list.is_empty():
			built_doors.erase(cid)
	var chunk := loaded_chunks.get(cid, null) as ChunkData
	if chunk != null:
		for i in range(chunk.entities.size() - 1, -1, -1):
			var ent := chunk.entities[i] as Dictionary
			if String(ent.get("kind", "")) == "door" and int(ent.get("tile_x", -999999)) == tx and int(ent.get("tile_y", -999999)) == ty:
				chunk.entities.remove_at(i)


func add_dynamic_survivor(region_id: String, tx: int, ty: int, floor_id: int, ent: Dictionary) -> String:
	var info := split_tile(region_id, tx, ty, floor_id)
	var cid := String(info["cid"])
	var list: Array = dynamic_survivors.get(cid, [])
	var eid := String(ent.get("entity_id", ""))
	for item in list:
		if String((item as Dictionary).get("entity_id", "")) == eid:
			return cid
	var record := ent.duplicate(true)
	list.append(record)
	dynamic_survivors[cid] = list
	var chunk := loaded_chunks.get(cid, null) as ChunkData
	if chunk != null:
		chunk.add_entity(record.duplicate(true))
	return cid


func set_placed_structure(region_id: String, tx: int, ty: int, floor_id: int, structure: Dictionary) -> String:
	var info := split_tile(region_id, tx, ty, floor_id)
	var cid := String(info["cid"])
	var tkey := String(info["tile_key"])
	var lidx := int(info["local_idx"])
	var record := structure.duplicate(true)
	record["region_id"] = region_id
	record["tile_x"] = tx
	record["tile_y"] = ty
	record["floor_id"] = floor_id
	placed_structures[tkey] = record
	var cbucket: Dictionary = chunk_structures.get(cid, {})
	cbucket[lidx] = record
	chunk_structures[cid] = cbucket
	return cid


func remove_placed_structure(region_id: String, tx: int, ty: int, floor_id: int) -> Dictionary:
	var info := split_tile(region_id, tx, ty, floor_id)
	var cid := String(info["cid"])
	var tkey := String(info["tile_key"])
	var lidx := int(info["local_idx"])
	var removed: Dictionary = placed_structures.get(tkey, {})
	placed_structures.erase(tkey)
	if chunk_structures.has(cid):
		var cbucket: Dictionary = chunk_structures[cid]
		cbucket.erase(lidx)
		if cbucket.is_empty():
			chunk_structures.erase(cid)
	return removed


func get_placed_structure(region_id: String, tx: int, ty: int, floor_id: int = 0) -> Dictionary:
	var tkey := "%s:%d:%d:%d" % [region_id, tx, ty, floor_id]
	return placed_structures.get(tkey, {}) as Dictionary


func get_chunk_blocking_locals(cid: String) -> Dictionary:
	var blocked: Dictionary = {}
	if not chunk_structures.has(cid):
		return blocked
	var cbucket: Dictionary = chunk_structures[cid]
	for lidx in cbucket.keys():
		var st := cbucket[lidx] as Dictionary
		if bool(st.get("blocks_movement", false)):
			blocked[int(lidx)] = true
	return blocked


func has_chunk_deltas(cid: String) -> bool:
	return (
		tile_overrides.has(cid)
		or built_doors.has(cid)
		or chunk_structures.has(cid)
	)


func set_entity_delta(entity_id: String, delta: Dictionary) -> void:
	var existing: Dictionary = entity_deltas.get(entity_id, {})
	for k in delta.keys():
		existing[k] = delta[k]
	entity_deltas[entity_id] = existing

	for chunk: ChunkData in loaded_chunks.values():
		_apply_single_entity_delta_to_chunk(chunk, entity_id, existing)


func get_entity_delta(entity_id: String) -> Dictionary:
	return entity_deltas.get(entity_id, {})


func find_entities_near(pos: WorldPosition, max_dist_m: float) -> Array[Dictionary]:
	var results: Array[Dictionary] = []
	var seen_ids: Dictionary = {}
	var center_key := pos.to_chunk_key()
	var px := float(pos.east_mm) / float(WorldPosition.TILE_MM)
	var py := float(pos.north_mm) / float(WorldPosition.TILE_MM)

	for dy in range(-1, 2):
		for dx in range(-1, 2):
			var chunk := get_chunk(center_key.region_id, center_key.cx + dx, center_key.cy + dy, center_key.floor_id)
			if chunk == null:
				continue
			for ent in chunk.entities:
				var eid := String(ent.get("entity_id", ""))
				if eid == "" or seen_ids.has(eid):
					continue
				if ent.has("tile_x") and ent.has("tile_y"):
					var tx := float(ent["tile_x"]) + 0.5
					var ty := float(ent["tile_y"]) + 0.5
					var dist := Vector2(px - tx, py - ty).length()
					if dist <= max_dist_m:
						seen_ids[eid] = true
						var merged := ent.duplicate(true)
						var delta := get_entity_delta(eid)
						for k in delta.keys():
							merged[k] = delta[k]
						merged["distance_m"] = dist
						results.append(merged)
	return results


func _apply_deltas_to_chunk(chunk: ChunkData) -> bool:
	var cid := chunk.key.to_id()
	var tiles_changed := false
	if built_doors.has(cid):
		for d in built_doors[cid]:
			var dent := (d as Dictionary).duplicate(true)
			var eid := String(dent.get("entity_id", ""))
			var already := false
			for existing in chunk.entities:
				if String(existing.get("entity_id", "")) == eid:
					already = true
					break
			if not already:
				chunk.add_entity(dent)
	if dynamic_survivors.has(cid):
		for s in dynamic_survivors[cid]:
			var sent := (s as Dictionary).duplicate(true)
			var seid := String(sent.get("entity_id", ""))
			var s_already := false
			for existing in chunk.entities:
				if String(existing.get("entity_id", "")) == seid:
					s_already = true
					break
			if not s_already:
				chunk.add_entity(sent)

	if tile_overrides.has(cid):
		var bucket: Dictionary = tile_overrides[cid]
		if not bucket.is_empty():
			tiles_changed = true
		for lidx in bucket.keys():
			var idx := int(lidx)
			var lx := idx % ChunkData.SIZE
			@warning_ignore("integer_division")
			var ly := idx / ChunkData.SIZE
			chunk.set_tile(lx, ly, int(bucket[lidx]))

	for ent in chunk.entities:
		var eid := String(ent.get("entity_id", ""))
		if eid != "" and entity_deltas.has(eid):
			if _apply_single_entity_delta_to_chunk(chunk, eid, entity_deltas[eid]):
				tiles_changed = true
	return tiles_changed


func _apply_single_entity_delta_to_chunk(chunk: ChunkData, entity_id: String, delta: Dictionary) -> bool:
	var changed := false
	for ent in chunk.entities:
		if String(ent.get("entity_id", "")) != entity_id:
			continue
		if String(ent.get("kind", "")) == "door" and delta.has("open"):
			var tx := int(ent["tile_x"])
			var ty := int(ent["tile_y"])
			var lx := int(WorldPosition.floor_divmod(tx, ChunkData.SIZE)["r"])
			var ly := int(WorldPosition.floor_divmod(ty, ChunkData.SIZE)["r"])
			var is_open := bool(delta["open"])
			chunk.set_tile(lx, ly, ChunkData.TileType.DOOR_OPEN if is_open else ChunkData.TileType.DOOR_CLOSED)
			changed = true
	return changed
