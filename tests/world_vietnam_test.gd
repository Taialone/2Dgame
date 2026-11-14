extends SceneTree

const Reader = preload("res://src/world/streaming/vietnam_world_reader.gd")
const Coordinates = preload("res://src/world/core/uit_coordinates.gd")
const HouseGen = preload("res://src/world/gameplay/procedural_house_generator.gd")
var failures := 0


func check(ok: bool, message: String) -> void:
	if not ok:
		failures += 1
		push_error(message)


func _initialize() -> void:
	call_deferred("run")


func run() -> void:
	var reader := Reader.new()
	var rng := RandomNumberGenerator.new()
	rng.seed = 20261112
	var chunks := {}
	var far_north := false
	var far_south := false
	var far_west := false
	var far_east := false
	for i in 80:
		var pos := reader.random_spawn(rng, true)
		var key := pos.to_chunk_key()
		var chunk := reader.read_chunk(key)
		HouseGen.decorate_chunk(chunk)
		var coord := pos.to_local_tile()
		check(reader.is_land_chunk(key.cx,key.cy) and not ChunkData.is_blocking_tile(chunk.get_tile(coord.x,coord.y)), "Spawn needs walkable land")
		chunks[key.to_id()] = true
		far_north = far_north or key.cy > 40000
		far_south = far_south or key.cy < 15000
		far_west = far_west or key.cx < -40000
		far_east = far_east or key.cx > 25000
	check(chunks.size() > 75 and far_north and far_south and far_west and far_east, "Random spawns cover distant regions across Asia")
	for gps in ["21.0285,105.8542", "16.0677,108.2208", "10.7758,106.7010"]:
		var pos := Coordinates.from_google_maps(gps,reader.metadata)
		var key := pos.to_chunk_key()
		check(reader.is_land_chunk(key.cx,key.cy), "Vietnam city is on map: " + gps)
		var road_tiles := 0
		var buildings := 0
		for dy in range(-2,3):
			for dx in range(-2,3):
				var chunk := reader.read_chunk(ChunkKey.new("vietnam",key.cx+dx,key.cy+dy,0))
				road_tiles += chunk.tiles.count(ChunkData.TileType.ROAD)
				buildings += chunk.tiles.count(ChunkData.TileType.FLOOR)
		check(road_tiles > 0 and buildings > 0, "OSM roads and buildings near " + gps)
	for asia_gps in ["13.7563,100.5018", "35.6762,139.6503", "37.5665,126.9780", "28.6139,77.2090", "-6.2088,106.8456", "24.7136,46.6753", "39.9334,32.8597"]:
		var apos := Coordinates.from_google_maps(asia_gps, reader.metadata)
		var akey := apos.to_chunk_key()
		check(reader.is_land_chunk(akey.cx, akey.cy), "Asian city is playable land: " + asia_gps)
		var proc_roads := 0
		var proc_floors := 0
		for dy in range(-2, 3):
			for dx in range(-2, 3):
				var achunk := reader.read_chunk(ChunkKey.new("vietnam", akey.cx + dx, akey.cy + dy, 0))
				HouseGen.decorate_chunk(achunk)
				proc_roads += achunk.tiles.count(ChunkData.TileType.ROAD)
				proc_floors += achunk.tiles.count(ChunkData.TileType.FLOOR)
		check(proc_roads > 0 and proc_floors > 0, "Procedural roads and buildings near Asian city " + asia_gps)
	for sea_gps in ["12.00,112.00", "15.00,90.00", "40.00,135.00"]:
		var key := Coordinates.from_google_maps(sea_gps, reader.metadata).to_chunk_key()
		check(not reader.is_land_chunk(key.cx, key.cy), "Open sea outside land: " + sea_gps)
		check(reader.read_chunk(key).tiles.count(ChunkData.TileType.WATER) == 4096, "Open sea chunks block walking")
	var island := Coordinates.from_google_maps("10.225,103.967",reader.metadata).to_chunk_key()
	check(reader.is_land_chunk(island.cx,island.cy), "Phu Quoc is playable")
	var vn_chunk := reader.read_chunk(ChunkKey.new("vietnam", 15, 16))
	check(vn_chunk.source_id.begins_with("vn:osm:") or vn_chunk.source_id.begins_with("osm:live:") or vn_chunk.source_id.begins_with("asia:proc:"), "Vietnam chunk loads valid layer")
	var scene := (load("res://scenes/world_m3_map.tscn") as PackedScene).instantiate()
	root.add_child(scene)
	var original: ChunkKey = scene.pawn.get_chunk_key()
	check(scene.pawn.pos.region_id == "vietnam" and reader.is_land_chunk(original.cx, original.cy), "F5 opens the national map")
	check(reader.get_country_iso_at_chunk(original.cx, original.cy) == "VNM", "Default F5 spawn stays inside Vietnam (VNM), got %s" % reader.get_country_iso_at_chunk(original.cx, original.cy))
	check(scene.zones.get_tiles_of_type(ZoneManager.ZoneType.STOCKPILE, 0).is_empty() and scene.zones.get_tiles_of_type(ZoneManager.ZoneType.HOME, 0).is_empty(), "New game has no pre-set base zones")
	check(not scene.auto_gen_houses, "Default map disables fake procedural house generation")
	for _vn_s in 12:
		var vpos := reader.random_spawn(rng, false, "VNM")
		var vck := vpos.to_chunk_key()
		check(reader.get_country_iso_at_chunk(vck.cx, vck.cy) == "VNM" and reader.is_land_chunk(vck.cx, vck.cy), "VNM random_spawn stays inside Vietnam land")
	scene.admin_input.text = "21.0285,105.8542"
	scene._submit_admin()
	scene.sim.streamer.wait_for_all_pending()
	var target := Coordinates.from_google_maps(scene.admin_input.text, reader.metadata)
	check(scene.camera_focus_world_pos.distance_meters_to(target) == 0, "Admin camera reaches Hanoi")
	check(scene.pawn.get_chunk_key().equals(original) and scene.sim.streamer.loaded_chunks.has(original.to_id()), "Distant pawn remains pinned")
	check(scene.sim.streamer.loaded_chunks.size() <= 50, "Streaming stays local after nationwide teleport")

	# Verify Google Maps URL, DMS, space-separated decimal, short-link rejection, and inverse GPS round-trip.
	var url_pos := Coordinates.from_google_maps("https://www.google.com/maps/place/UIT/@10.869800,106.802000,17z/data=!3m1!4b1!8m2!3d10.870012!4d106.803054", reader.metadata)
	var exact_pin := Coordinates.from_google_maps("10.870012, 106.803054", reader.metadata)
	check(url_pos != null and url_pos.distance_meters_to(exact_pin) == 0, "Google Maps URL extracts exact !3d/!4d pin")
	var at_url_pos := Coordinates.from_google_maps("https://www.google.com/maps/@16.067700,108.220800,16z", reader.metadata)
	check(at_url_pos != null and at_url_pos.distance_meters_to(Coordinates.from_google_maps("16.067700, 108.220800", reader.metadata)) == 0, "Google Maps @lat,lon URL supported")
	var dms_pos := Coordinates.from_google_maps("10°52'12.0\"N 106°47'49.2\"E", reader.metadata)
	check(dms_pos != null and dms_pos.distance_meters_to(Coordinates.from_google_maps("10.870000, 106.797000", reader.metadata)) < 1.5, "Google Maps DMS format supported")
	var space_pos := Coordinates.from_google_maps("10.7758 106.7010", reader.metadata)
	check(space_pos != null and space_pos.distance_meters_to(Coordinates.from_google_maps("10.7758, 106.7010", reader.metadata)) == 0, "Space-separated coordinates supported")
	var short_res := Coordinates.parse_google_maps("https://maps.app.goo.gl/abc123", reader.metadata)
	check(not bool(short_res.get("ok", false)) and String(short_res.get("error", "")).contains("goo.gl"), "Shortened link gives clear offline guidance")
	for gps in ["21.028500, 105.854200", "16.067700, 108.220800", "10.870012, 106.803054", "10.225000, 103.967000", "35.676200, 139.650300", "39.933400, 32.859700", "-6.208800, 106.845600", "55.008400, 82.935700"]:
		var p := Coordinates.from_google_maps(gps, reader.metadata)
		var rev := Coordinates.to_google_maps(p, reader.metadata)
		var back := Coordinates.from_google_maps("%.6f, %.6f" % [float(rev["lat"]), float(rev["lon"])], reader.metadata)
		check(back != null and p.distance_meters_to(back) < 1.0, "Round-trip GPS accuracy < 1m for " + gps)
	for prov_case: Array in [
		["21.0285, 105.8542", "Hà Nội"],
		["16.0677, 108.2208", "Đà Nẵng"],
		["10.7758, 106.7010", "TP. Hồ Chí Minh"],
		["10.2250, 103.9670", "Kiên Giang"],
		["35.6762, 139.6503", "Tokyo · Nhật Bản"],
		["13.7563, 100.5018", "Bangkok · Thái Lan"],
	]:
		var pp := Coordinates.from_google_maps(String(prov_case[0]), reader.metadata)
		check(Coordinates.get_province_name(pp, reader.metadata) == String(prov_case[1]), "Location match: " + String(prov_case[1]))

	# Verify KEY_T opens Teleport with pawn teleport enabled, teleports across Asia (Tokyo), and snaps onto walkable tile.
	var key_t := InputEventKey.new()
	key_t.pressed = true
	key_t.physical_keycode = KEY_T
	scene._unhandled_key_input(key_t)
	check(scene.admin_dialog.visible and scene.admin_pawn.button_pressed, "KEY_T opens GPS Teleport with colonist teleport enabled")
	scene.admin_input.text = "https://www.google.com/maps/@35.676200,139.650300,17z"
	scene._submit_admin()
	for _f in 120:
		scene.sim.streamer.wait_for_all_pending()
		await process_frame
		if not scene.admin_dialog.visible:
			break
	var tokyo := Coordinates.from_google_maps("35.676200, 139.650300", reader.metadata)
	check(not scene.admin_dialog.visible, "Teleport dialog closes after colonist teleport completes")
	check(scene.pawn.pos.distance_meters_to(tokyo) <= 25.0, "Colonist arrives at Tokyo GPS location")
	check(scene.sim._can_stand_at(scene.pawn.pos.east_mm, scene.pawn.pos.north_mm, scene.pawn.pos.floor_id), "Colonist snapped to walkable tile at Tokyo")

	# Verify Full-Asia strategic zoom out & texture generation.
	scene.set_zoom_target(scene.MIN_NATIONAL_ZOOM, Vector2(960, 540))
	scene.zoom_level = scene.MIN_NATIONAL_ZOOM
	check(scene.is_strategic_zoom(), "Continental zoom enters strategic Asia map mode")
	WorldIsoRenderer.ensure_national_map_texture(scene)
	check(scene.national_map_tex != null and scene.national_map_tex.get_width() > 2000 and scene.national_map_tex.get_height() >= 1800, "Strategic world overview texture covers the globe")

	# Verify roadside Vietnamese rowhouses on OSM road chunks + multi-story tall_buildings detection.
	var road_chunk := ChunkData.new(ChunkKey.new("vietnam", 500, 500, 0))
	road_chunk.source_id = "vn:osm:500:500"
	for rx in range(28, 34):
		for ry in ChunkData.SIZE:
			road_chunk.set_tile(rx, ry, ChunkData.TileType.ROAD)
	HouseGen.decorate_chunk(road_chunk)
	var rowhouse_count := 0
	for ent: Dictionary in road_chunk.entities:
		if String(ent.get("entity_id", "")).begins_with("vn_rowhouse_"):
			rowhouse_count += 1
	var tall_list := WorldIsoRenderer.tall_buildings(road_chunk)
	check(rowhouse_count >= 2, "Roadside shophouses populate along vn:osm roads (got %d)" % rowhouse_count)
	check(not tall_list.is_empty(), "Multi-story buildings detected on procedural rowhouses")

	# Verify abandoned vehicles stay stationary on road tiles and can be mounted/dismounted.
	scene.zoom_level = 1.0
	var bt_tile := tokyo.to_tile_coords()
	var vis_rect := Rect2i(bt_tile - Vector2i(96, 96), Vector2i(192, 192))
	var vehicles := WorldIsoRenderer.collect_visible_vehicles(scene, vis_rect)
	check(not vehicles.is_empty(), "Abandoned cars and motorbikes spawn on visible city road tiles")
	if not vehicles.is_empty():
		var first_v: Dictionary = vehicles[0]
		scene.elapsed = 12.5
		var vehicles_later := WorldIsoRenderer.collect_visible_vehicles(scene, vis_rect)
		check(not vehicles_later.is_empty() and (vehicles_later[0]["world_m"] as Vector2) == (first_v["world_m"] as Vector2), "Abandoned vehicles do not move on their own")
		ColonistSimStepper.mount_pawn_to_vehicle(scene, scene.pawn, first_v)
		check(scene.pawn.is_mounted() and scene.claimed_vehicles.has(String(first_v["vehicle_id"])), "Colonist can mount abandoned vehicle")
		ColonistSimStepper.dismount_pawn(scene, scene.pawn)
		check(not scene.pawn.is_mounted() and scene.parked_vehicles.size() == 1, "Dismounting leaves vehicle parked at colonist position")
	check(scene.vehicle_textures.has("grave_tombstone"), "Grave tombstone texture is preloaded for dead colonists")

	scene.free()
	print("Asia ", "PASS" if failures == 0 else "FAIL", " · distinct spawn chunks ", chunks.size())
	quit(0 if failures == 0 else 1)
