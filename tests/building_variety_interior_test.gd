extends SceneTree

const OsmStreamer := preload("res://src/world/streaming/osm_on_demand_streamer.gd")
const HouseGen := preload("res://src/world/gameplay/procedural_house_generator.gd")

var failures: Array[String] = []


func _assert(cond: bool, msg: String) -> void:
	if not cond:
		failures.append(msg)
		printerr("FAILED: ", msg)


func _init() -> void:
	call_deferred("_run")


func _run() -> void:
	# 1. Non-rectangular L-shaped OSM building decomposes into roof_rects with zero overhang
	var l_chunk := ChunkData.new(ChunkKey.new("vietnam", 0, 0, 0), ChunkData.TileType.GRASS)
	var l_pts: Array[Vector2] = [
		Vector2(8, 8), Vector2(28, 8), Vector2(28, 16),
		Vector2(16, 16), Vector2(16, 28), Vector2(8, 28),
	]
	OsmStreamer.rasterize_massed_building_local(l_chunk, 0, 0, l_pts, "osm:l_test", {"role": "medical", "btype": "hospital"})
	var l_bldg: Dictionary = {}
	for ent: Dictionary in l_chunk.entities:
		if String(ent.get("entity_id", "")) == "osm:l_test":
			l_bldg = ent
			break
	_assert(not l_bldg.is_empty(), "L-shaped OSM building entity created")
	var l_meta: Dictionary = l_bldg.get("meta", {}) as Dictionary
	var roof_rects: Array = l_meta.get("roof_rects", []) as Array
	_assert(roof_rects.size() >= 2, "L-shaped building decomposed into >=2 roof_rects (got %d)" % roof_rects.size())
	for rr_raw: Variant in roof_rects:
		var rr := rr_raw as Rect2i
		for ty in range(rr.position.y, rr.end.y):
			for tx in range(rr.position.x, rr.end.x):
				var t := l_chunk.get_tile(tx, ty)
				_assert(t != ChunkData.TileType.GRASS, "roof_rect tile (%d,%d) must not overhang onto GRASS" % [tx, ty])

	# 2. Giant OSM building (>= 20x20) classifies as supermarket_vn and gets shelves/fridges/counters
	var sm_chunk := ChunkData.new(ChunkKey.new("vietnam", 1, 0, 0), ChunkData.TileType.GRASS)
	var sm_pts: Array[Vector2] = [Vector2(8, 8), Vector2(36, 8), Vector2(36, 32), Vector2(8, 32)]
	OsmStreamer.rasterize_massed_building_local(sm_chunk, 64, 0, sm_pts, "osm:mall_test", {"role": "market", "btype": "supermarket"})
	HouseGen.decorate_chunk(sm_chunk)
	var sm_bldg: Dictionary = {}
	var sm_props: Array[String] = []
	for ent: Dictionary in sm_chunk.entities:
		if String(ent.get("entity_id", "")) == "osm:mall_test":
			sm_bldg = ent
		elif String(ent.get("kind", "")) == "furniture":
			sm_props.append(String(ent.get("prop_id", "")))
	var sm_arch := String((sm_bldg.get("meta", {}) as Dictionary).get("archetype", ""))
	_assert(sm_arch == "supermarket_vn", "Giant OSM footprint classifies as supermarket_vn (got %s)" % sm_arch)
	_assert(sm_props.has("shelf") and sm_props.has("fridge"), "Supermarket interior populated with shelves and fridges")

	# 3. ProceduralHouseGenerator produces multiple 1-2 story archetypes with furnished interiors & clear doors
	var arch_seen: Dictionary = {}
	var furn_count := 0
	var door_blocked := false
	for ci in range(10, 18):
		var ch := ChunkData.new(ChunkKey.new("asia_proc", ci, 3, 0), ChunkData.TileType.GRASS)
		ch.source_id = "asia:proc:urban:test"
		HouseGen.decorate_chunk(ch)
		for ent: Dictionary in ch.entities:
			var k := String(ent.get("kind", ""))
			if k == "building":
				var m: Dictionary = ent.get("meta", {}) as Dictionary
				arch_seen[String(m.get("archetype", ""))] = true
				_assert(int(m.get("levels", 1)) <= 2, "Residential/commercial archetype capped at <=2 levels")
			elif k == "furniture":
				furn_count += 1
				var lx := int(ent.get("tile_x", 0)) - ci * ChunkData.SIZE
				var ly := int(ent.get("tile_y", 0)) - 3 * ChunkData.SIZE
				if HouseGen._tile_near_door(ch, lx, ly):
					door_blocked = true
	_assert(arch_seen.size() >= 3, "Procedural houses generate >=3 distinct archetypes (got %s)" % str(arch_seen.keys()))
	_assert(furn_count >= 10, "Procedural houses contain >=10 interior furniture props (got %d)" % furn_count)
	_assert(not door_blocked, "Interior furniture never spawns adjacent to doors")

	# 4. Adjacent/overlapping OSM buildings must not overwrite each other's walls or fuse
	var ov_chunk := ChunkData.new(ChunkKey.new("vietnam", 2, 0, 0), ChunkData.TileType.GRASS)
	var b1_pts: Array[Vector2] = [Vector2(10, 10), Vector2(18, 10), Vector2(18, 18), Vector2(10, 18)]
	OsmStreamer.rasterize_massed_building_local(ov_chunk, 128, 0, b1_pts, "osm:ov_1", {"role": "residential", "btype": "house"})
	var b1_walls: Array[Vector2i] = []
	for py in range(8, 22):
		for px in range(8, 22):
			var t := ov_chunk.get_tile(px, py)
			if t == ChunkData.TileType.WALL or t == ChunkData.TileType.DOOR_CLOSED:
				b1_walls.append(Vector2i(px, py))
	_assert(b1_walls.size() >= 16, "First OSM building has intact perimeter walls")

	var b2_pts: Array[Vector2] = [Vector2(17, 10), Vector2(28, 10), Vector2(28, 18), Vector2(17, 18)]
	OsmStreamer.rasterize_massed_building_local(ov_chunk, 128, 0, b2_pts, "osm:ov_2", {"role": "residential", "btype": "house"})
	var b1_intact := true
	for wp: Vector2i in b1_walls:
		var wt := ov_chunk.get_tile(wp.x, wp.y)
		if wt != ChunkData.TileType.WALL and wt != ChunkData.TileType.DOOR_CLOSED:
			b1_intact = false
			break
	_assert(b1_intact, "Overlapping second OSM building does not overwrite first building's walls")
	var b2_ent: Dictionary = {}
	for ent: Dictionary in ov_chunk.entities:
		if String(ent.get("id", "")) == "osm:ov_2":
			b2_ent = ent
			break
	if not b2_ent.is_empty():
		var b2_r: Rect2 = b2_ent["bounds"]
		_assert(roundi(b2_r.position.x) - 128 >= 19, "Adjacent second building keeps >=1m alley separation from first building (got x=%d)" % (roundi(b2_r.position.x) - 128))

	if failures.is_empty():
		print("ALL BUILDING VARIETY & INTERIOR TESTS PASSED")
		quit(0)
	else:
		quit(1)
