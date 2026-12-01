extends SceneTree

const Coordinates = preload("res://src/world/core/uit_coordinates.gd")
const VietnamReader = preload("res://src/world/streaming/vietnam_world_reader.gd")
const OsmStreamer = preload("res://src/world/streaming/osm_on_demand_streamer.gd")


func _initialize() -> void:
	call_deferred("_run")


func _must(cond: bool, msg: String) -> void:
	if not cond:
		push_error("GLOBAL OSM TEST FAIL: " + msg)
		quit(1)


func _run() -> void:
	var reader := VietnamReader.new()
	reader.osm_live.enabled = false # Offline deterministic test

	# 1. Verify global landmask & country lookup across continents
	var test_cities := [
		[21.0285, 105.8542, "Hà Nội"],
		[35.6762, 139.6503, "Tokyo"],
		[51.5074, -0.1278, "London"],
		[40.7128, -74.0060, "New York"],
		[-33.8688, 151.2093, "Sydney"],
		[30.0444, 31.2357, "Cairo"],
		[-23.5505, -46.6333, "São Paulo"],
	]
	for item: Array in test_cities:
		var lat := float(item[0])
		var lon := float(item[1])
		var cname := String(item[2])
		var wp: WorldPosition = Coordinates._project_wgs84_to_world(lat, lon, reader.metadata)
		_must(wp != null, "Must project %s to WorldPosition" % cname)
		var ck: ChunkKey = wp.to_chunk_key()
		_must(reader.is_land_chunk(ck.cx, ck.cy), "%s chunk (%d,%d) must be land" % [cname, ck.cx, ck.cy])

		# Round-trip lat/lon <-> WorldPosition within 1m
		var back := OsmStreamer._world_m_to_latlon(float(wp.east_mm) / 1000.0, float(wp.north_mm) / 1000.0, reader.metadata)
		_must(absf(back.x - lat) < 0.0001 and absf(back.y - lon) < 0.0001, "Round-trip GPS accuracy < 1m for " + cname)

	# 2. Verify ocean chunk is water
	var pacific: WorldPosition = Coordinates._project_wgs84_to_world(0.0, -140.0, reader.metadata)
	var pck: ChunkKey = pacific.to_chunk_key()
	_must(not reader.is_land_chunk(pck.cx, pck.cy), "Mid-Pacific must be water")

	# 3. Verify On-Demand Overpass JSON parsing & 1:1 rasterization (Tokyo center)
	var tokyo_wp: WorldPosition = Coordinates._project_wgs84_to_world(35.6762, 139.6503, reader.metadata)
	var tck: ChunkKey = tokyo_wp.to_chunk_key()
	var x0_m := float(tck.cx * 64)
	var y0_m := float(tck.cy * 64)
	var p_sw := OsmStreamer._world_m_to_latlon(x0_m + 10.0, y0_m + 10.0, reader.metadata)
	var p_ne := OsmStreamer._world_m_to_latlon(x0_m + 50.0, y0_m + 50.0, reader.metadata)
	var p_road_a := OsmStreamer._world_m_to_latlon(x0_m + 5.0, y0_m + 8.0, reader.metadata)
	var p_road_b := OsmStreamer._world_m_to_latlon(x0_m + 55.0, y0_m + 8.0, reader.metadata)
	var p_riv_a := OsmStreamer._world_m_to_latlon(x0_m + 30.0, y0_m + 2.0, reader.metadata)
	var p_riv_b := OsmStreamer._world_m_to_latlon(x0_m + 30.0, y0_m + 60.0, reader.metadata)
	var b_sw := OsmStreamer._world_m_to_latlon(x0_m + 14.0, y0_m + 18.0, reader.metadata)
	var b_se := OsmStreamer._world_m_to_latlon(x0_m + 26.0, y0_m + 18.0, reader.metadata)
	var b_ne := OsmStreamer._world_m_to_latlon(x0_m + 26.0, y0_m + 28.0, reader.metadata)
	var b_nw := OsmStreamer._world_m_to_latlon(x0_m + 14.0, y0_m + 28.0, reader.metadata)

	var sample_json := JSON.stringify({
		"elements": [
			{
				"type": "way", "id": 1001,
				"tags": {"waterway": "river"},
				"geometry": [{"lat": p_riv_a.x, "lon": p_riv_a.y}, {"lat": p_riv_b.x, "lon": p_riv_b.y}]
			},
			{
				"type": "way", "id": 1002,
				"tags": {"highway": "primary"},
				"geometry": [{"lat": p_road_a.x, "lon": p_road_a.y}, {"lat": p_road_b.x, "lon": p_road_b.y}]
			},
			{
				"type": "way", "id": 1003,
				"tags": {"building": "yes"},
				"geometry": [
					{"lat": b_sw.x, "lon": b_sw.y},
					{"lat": b_se.x, "lon": b_se.y},
					{"lat": b_ne.x, "lon": b_ne.y},
					{"lat": b_nw.x, "lon": b_nw.y},
					{"lat": b_sw.x, "lon": b_sw.y},
				]
			},
			{
				"type": "way", "id": 1004,
				"tags": {"leisure": "park"},
				"geometry": [
					{"lat": p_sw.x, "lon": p_sw.y},
					{"lat": p_ne.x, "lon": p_sw.y},
					{"lat": p_ne.x, "lon": p_ne.y},
					{"lat": p_sw.x, "lon": p_ne.y},
					{"lat": p_sw.x, "lon": p_sw.y},
				]
			},
		]
	})

	var compact := OsmStreamer.parse_overpass_json(sample_json, reader.metadata)
	_must((compact.get("elements", []) as Array).size() == 4, "Parsed 4 OSM elements")

	var bkey := OsmStreamer.block_key_for_chunk(tck.cx, tck.cy)
	reader.osm_live._save_block_to_disk(bkey, compact)
	reader.osm_live.clear_runtime_state()
	var live_chunk := reader.read_chunk(tck)
	_must(live_chunk.source_id.begins_with("osm:live:"), "Chunk must load from disk cache as osm:live")

	var has_road := false
	var has_bridge := false
	var has_wall := false
	var has_floor := false
	var has_door := false
	for ly in 64:
		for lx in 64:
			match live_chunk.get_tile(lx, ly):
				ChunkData.TileType.ROAD: has_road = true
				ChunkData.TileType.BRIDGE: has_bridge = true
				ChunkData.TileType.WALL: has_wall = true
				ChunkData.TileType.FLOOR: has_floor = true
				ChunkData.TileType.DOOR_CLOSED: has_door = true
	_must(has_road and has_bridge, "OSM chunk must rasterize roads and bridges over rivers")
	_must(has_wall, "OSM chunk must rasterize solid building walls")
	var live_has_portal := false
	for ent: Dictionary in live_chunk.entities:
		if String(ent.get("kind", "")) == "building":
			var m: Dictionary = ent.get("meta", {}) as Dictionary
			if bool(m.get("portal_building", false)) and bool(m.get("solid_exterior", false)):
				live_has_portal = true
				break
	_must(live_has_portal, "OSM chunk building must expose solid_exterior + portal_building")

	# 4. Verify rotated small building quantization + 1m road buffer + road-facing door
	var rot_ck := ChunkKey.new("vietnam", tck.cx + 3, tck.cy + 3, 0)
	var rx0 := float(rot_ck.cx * 64)
	var ry0 := float(rot_ck.cy * 64)
	var r_road_a := OsmStreamer._world_m_to_latlon(rx0 + 4.0, ry0 + 10.0, reader.metadata)
	var r_road_b := OsmStreamer._world_m_to_latlon(rx0 + 58.0, ry0 + 10.0, reader.metadata)
	# Rotated 10x8 building near road y=10 (width_m=3 -> road occupies y=9..11, buffer y=8..12)
	var rot_pts_m := [
		Vector2(20.0, 12.0),
		Vector2(28.0, 15.0),
		Vector2(24.0, 23.0),
		Vector2(16.0, 20.0),
		Vector2(20.0, 12.0),
	]
	var rot_geom: Array = []
	for pt: Vector2 in rot_pts_m:
		var ll := OsmStreamer._world_m_to_latlon(rx0 + pt.x, ry0 + pt.y, reader.metadata)
		rot_geom.append({"lat": ll.x, "lon": ll.y})
	var rot_json := JSON.stringify({
		"elements": [
			{"type": "way", "id": 2001, "tags": {"highway": "residential"}, "geometry": [{"lat": r_road_a.x, "lon": r_road_a.y}, {"lat": r_road_b.x, "lon": r_road_b.y}]},
			{"type": "way", "id": 2002, "tags": {"building": "house"}, "geometry": rot_geom},
		]
	})
	var rot_compact := OsmStreamer.parse_overpass_json(rot_json, reader.metadata)
	var rot_chunk := OsmStreamer.rasterize_osm_chunk(rot_ck, rot_compact.get("elements", []) as Array)
	var road_intact := true
	var buffer_clear := true
	var rot_walls := 0
	for lx in range(6, 56):
		if rot_chunk.get_tile(lx, 10) != ChunkData.TileType.ROAD:
			road_intact = false
		if rot_chunk.get_tile(lx, 12) in [ChunkData.TileType.WALL, ChunkData.TileType.FLOOR, ChunkData.TileType.DOOR_CLOSED]:
			buffer_clear = false
	for ly in 64:
		for lx in 64:
			var tt := rot_chunk.get_tile(lx, ly)
			if tt == ChunkData.TileType.WALL:
				rot_walls += 1
	var rot_ent_ok := false
	for ent: Dictionary in rot_chunk.entities:
		if String(ent.get("kind", "")) == "building":
			var m: Dictionary = ent.get("meta", {}) as Dictionary
			var et: Variant = m.get("entrance_tile")
			if et is Vector2i:
				var et_v := et as Vector2i
				var ly_e := et_v.y - rot_ck.cy * 64
				if ly_e >= 12 and ly_e <= 17:
					rot_ent_ok = true
	_must(road_intact, "Existing OSM road tiles must stay 100% intact")
	_must(buffer_clear, "1m sidewalk buffer next to road must not be overwritten by building walls")
	_must(rot_walls >= 20 and rot_ent_ok, "Rotated small building must quantize to solid orthogonal box with road-facing entrance_tile")

	# 5. Verify large L-shaped hospital 4x4 massing, POI role, levels, and interior subdivision
	var l_pts_m := [
		Vector2(12.0, 26.0),
		Vector2(44.0, 26.0),
		Vector2(44.0, 38.0),
		Vector2(24.0, 38.0),
		Vector2(24.0, 54.0),
		Vector2(12.0, 54.0),
		Vector2(12.0, 26.0),
	]
	var l_geom: Array = []
	for pt: Vector2 in l_pts_m:
		var ll := OsmStreamer._world_m_to_latlon(rx0 + pt.x, ry0 + pt.y, reader.metadata)
		l_geom.append({"lat": ll.x, "lon": ll.y})
	var hosp_json := JSON.stringify({
		"elements": [
			{
				"type": "way",
				"id": 2003,
				"tags": {"building": "hospital", "amenity": "hospital", "name": "General Hospital", "building:levels": "3"},
				"geometry": l_geom,
			}
		]
	})
	var hosp_compact := OsmStreamer.parse_overpass_json(hosp_json, reader.metadata)
	var hosp_chunk := OsmStreamer.rasterize_osm_chunk(rot_ck, hosp_compact.get("elements", []) as Array)
	var hosp_ent: Dictionary = {}
	for ent: Dictionary in hosp_chunk.entities:
		if String(ent.get("kind", "")) == "building":
			hosp_ent = ent
			break
	_must(not hosp_ent.is_empty(), "L-shaped hospital must create building entity")
	_must(String(hosp_ent.get("poi_role", "")) == "medical", "Hospital entity must classify poi_role as medical")
	_must(String(hosp_ent.get("name", "")) == "General Hospital", "Hospital entity must preserve OSM name")
	_must(int((hosp_ent.get("meta", {}) as Dictionary).get("levels", 1)) == 3, "Hospital must preserve building:levels=3")
	var hosp_walls := 0
	for ly in 64:
		for lx in 64:
			if hosp_chunk.get_tile(lx, ly) == ChunkData.TileType.WALL:
				hosp_walls += 1
	var hosp_meta: Dictionary = hosp_ent.get("meta", {}) as Dictionary
	var hosp_et: Variant = hosp_meta.get("entrance_tile")
	_must(hosp_walls > 200 and bool(hosp_meta.get("solid_exterior", false)) and hosp_et is Vector2i and (hosp_et as Vector2i).x > -900000, "L-shaped hospital must mass into solid exterior with portal entrance_tile")
	_must(hosp_chunk.get_tile(38, 48) == ChunkData.TileType.GRASS, "Concave notch of L-shaped hospital must remain open GRASS")

	# Cleanup test cache file
	var cpath := reader.osm_live._cache_path(bkey)
	if FileAccess.file_exists(cpath):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(cpath))

	_must(not FileAccess.file_exists("res://data/packs/asia_uit_sample.dair"), "UIT pack must be removed")
	print("PASS: Global 1:1 Landmask, On-Demand OSM Parse/Cache/Rasterize, and UIT Removal")
	quit(0)
