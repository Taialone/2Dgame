class_name EnclosedRoomDetector
extends RefCounted
## Flood-fill enclosed room detector for player-built rooms (Mốc 5).
## Detects closed rooms bounded by WALL / DOOR_CLOSED / DOOR_OPEN so newly
## constructed rooms automatically receive roof tiles and Auto Roof Cutaway.

const MAX_ROOM_TILES := 400
const SEARCH_MARGIN := 24

var rooms: Dictionary = {} # room_id -> {"entity_id": String, "tiles": Dictionary[Vector2i, true], "bounds": Rect2i}
var tile_to_room_id: Dictionary = {} # Vector2i -> String
var revision: int = 0


func clear() -> void:
	rooms.clear()
	tile_to_room_id.clear()
	revision += 1


func has_roof_at(tile: Vector2i) -> bool:
	return tile_to_room_id.has(tile)


func get_room_at(tile: Vector2i) -> Dictionary:
	var rid := String(tile_to_room_id.get(tile, ""))
	if rid == "":
		return {}
	return rooms.get(rid, {}) as Dictionary


static func _is_wall_or_door(tile_type: int) -> bool:
	return (
		tile_type == ChunkData.TileType.WALL
		or tile_type == ChunkData.TileType.DOOR_CLOSED
		or tile_type == ChunkData.TileType.DOOR_OPEN
	)


func recompute_rooms_around(sim: WorldSimulation, center_tile: Vector2i, floor_id: int = 0) -> Array[Dictionary]:
	if sim == null or sim.streamer == null:
		return []

	# Clear existing rooms overlapping the local recompute box before re-flooding.
	var local_box := Rect2i(center_tile - Vector2i(SEARCH_MARGIN, SEARCH_MARGIN), Vector2i(SEARCH_MARGIN * 2 + 1, SEARCH_MARGIN * 2 + 1))
	var remove_ids: Array[String] = []
	for rid in rooms.keys():
		var r := rooms[rid] as Dictionary
		var rb := r["bounds"] as Rect2i
		if rb.intersects(local_box):
			remove_ids.append(rid)
	for rid in remove_ids:
		var r := rooms[rid] as Dictionary
		var rtiles := r["tiles"] as Dictionary
		for rt in rtiles.keys():
			tile_to_room_id.erase(rt)
		rooms.erase(rid)

	var visited_outside: Dictionary = {}
	var discovered: Array[Dictionary] = []

	# Seed flood fills from cardinal neighbors of walls/doors in the local box
	# that belong to player-built structures (or any newly enclosed interior).
	var seeds: Array[Vector2i] = []
	for tkey in sim.streamer.placed_structures.keys():
		var st := sim.streamer.placed_structures[tkey] as Dictionary
		if int(st.get("floor_id", 0)) != floor_id or not bool(st.get("encloses_room", false)):
			continue
		var st_tile := Vector2i(int(st["tile_x"]), int(st["tile_y"]))
		if local_box.has_point(st_tile):
			for dir: Vector2i in [Vector2i.UP, Vector2i.DOWN, Vector2i.LEFT, Vector2i.RIGHT]:
				seeds.append(st_tile + dir)

	for seed_tile in seeds:
		if tile_to_room_id.has(seed_tile) or visited_outside.has(seed_tile):
			continue
		var t := sim.streamer.get_tile_at(sim.region_id, seed_tile.x, seed_tile.y, floor_id)
		var st_seed := sim.streamer.get_placed_structure(sim.region_id, seed_tile.x, seed_tile.y, floor_id)
		if t < 0 or _is_wall_or_door(t) or bool(st_seed.get("encloses_room", false)) or t == ChunkData.TileType.WATER:
			continue
		var room := _flood_room(sim, seed_tile, floor_id, visited_outside)
		if not room.is_empty():
			var rid := String(room["entity_id"])
			rooms[rid] = room
			for rt in (room["tiles"] as Dictionary).keys():
				tile_to_room_id[rt] = rid
			discovered.append(room)

	revision += 1
	return discovered


func _flood_room(sim: WorldSimulation, seed_tile: Vector2i, floor_id: int, visited_outside: Dictionary) -> Dictionary:
	var limit_box := Rect2i(seed_tile - Vector2i(SEARCH_MARGIN, SEARCH_MARGIN), Vector2i(SEARCH_MARGIN * 2 + 1, SEARCH_MARGIN * 2 + 1))
	var queue: Array[Vector2i] = [seed_tile]
	var visited: Dictionary = {seed_tile: true}
	var enclosed := true
	var min_x := seed_tile.x
	var max_x := seed_tile.x
	var min_y := seed_tile.y
	var max_y := seed_tile.y
	var has_player_boundary := false

	while not queue.is_empty():
		var cur: Vector2i = queue.pop_back()
		if visited.size() > MAX_ROOM_TILES:
			enclosed = false
			break
		if cur.x <= limit_box.position.x or cur.x >= limit_box.end.x - 1 or cur.y <= limit_box.position.y or cur.y >= limit_box.end.y - 1:
			enclosed = false
			break
		min_x = mini(min_x, cur.x)
		max_x = maxi(max_x, cur.x)
		min_y = mini(min_y, cur.y)
		max_y = maxi(max_y, cur.y)

		for dir: Vector2i in [Vector2i.UP, Vector2i.DOWN, Vector2i.LEFT, Vector2i.RIGHT]:
			var nxt := cur + dir
			var nt := sim.streamer.get_tile_at(sim.region_id, nxt.x, nxt.y, floor_id)
			if nt < 0 or nt == ChunkData.TileType.WATER:
				enclosed = false
				break
			var pst := sim.streamer.get_placed_structure(sim.region_id, nxt.x, nxt.y, floor_id)
			if _is_wall_or_door(nt) or bool(pst.get("encloses_room", false)):
				if not pst.is_empty() and bool(pst.get("encloses_room", false)):
					has_player_boundary = true
				continue
			if not visited.has(nxt):
				visited[nxt] = true
				queue.append(nxt)
		if not enclosed:
			break

	if not enclosed or not has_player_boundary:
		for vt in visited.keys():
			visited_outside[vt] = true
		return {}

	var rid := "player_room:%d:%d:%d" % [min_x, min_y, floor_id]
	return {
		"kind": "building",
		"entity_id": rid,
		"player_room": true,
		"tiles": visited,
		"bounds": Rect2i(min_x, min_y, max_x - min_x + 1, max_y - min_y + 1),
	}
