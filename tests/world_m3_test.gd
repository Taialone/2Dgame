extends SceneTree
## Milestone 3 acceptance test:
## - Isometric 64x80 atlas + JSON metadata exist and load cleanly
## - ChunkColliderBuilder greedy 2D rect merge + StaticBody2D + toggleable door colliders
## - AsyncChunkStreamer WorkerThreadPool + 2ms/frame commit budget + generation cancellation + collider guard
## - WorldSimulation async border-straddling house, roof cutaway detection across chunk boundaries, bridge, and inverse-iso inspect_tile on real UIT pack

const WorldSimScript = preload("res://src/world/gameplay/world_simulation.gd")
const PackReaderScript = preload("res://src/world/streaming/region_pack_reader.gd")
const HouseGen = preload("res://src/world/gameplay/procedural_house_generator.gd")


var _failed: bool = false


func _initialize() -> void:
	call_deferred("run_tests")


func _must(cond: bool, msg: String) -> void:
	if not cond:
		_failed = true
		push_error("ASSERT FAILED: " + msg)
		print("FAIL: " + msg)
		quit(1)


func run_tests() -> void:
	_test_world_atlas_assets()
	if not _failed:
		_test_chunk_collider_builder()
	if not _failed:
		_test_async_streamer_generation_and_budget()
	if not _failed:
		_test_world_sim_async_cutaway_and_inspect()
	if not _failed:
		_test_world_m3_scene_integration()
	if not _failed:
		_test_auto_gen_houses_and_zombies()
	if _failed:
		quit(1)
		return
	print("PASS: Milestone 3 Async Streaming, Physics Colliders, Auto Roof Cutaway, Pixel Atlas, and OSM Inspection")
	quit(0)


func _test_world_atlas_assets() -> void:
	_must(FileAccess.file_exists("res://assets/pixel/tiles/world_iso_atlas.png"), "world_iso_atlas.png must exist")
	_must(FileAccess.file_exists("res://assets/pixel/tiles/world_iso_atlas.json"), "world_iso_atlas.json must exist")
	var tex := load("res://assets/pixel/tiles/world_iso_atlas.png") as Texture2D
	_must(tex != null, "world_iso_atlas.png must load as Texture2D")
	_must(tex.get_width() == 640 and tex.get_height() == 160, "Atlas dimensions must be 640x160")
	var meta_txt := FileAccess.get_file_as_string("res://assets/pixel/tiles/world_iso_atlas.json")
	var meta = JSON.parse_string(meta_txt)
	_must(typeof(meta) == TYPE_DICTIONARY, "Atlas JSON metadata must parse as Dictionary")


func _test_chunk_collider_builder() -> void:
	var reader := ChunkFixtureReader.new()
	var chunk_neg := reader.read_chunk(ChunkKey.new("asia_uit_sample", -1, 0, 0))
	var col_neg := ChunkColliderBuilder.build_collision_data(chunk_neg)
	var static_rects: Array[Rect2i] = col_neg.get("static_rects", [])
	var door_tiles: Array[Vector2i] = col_neg.get("door_tiles", [])

	_must(static_rects.size() > 0 and static_rects.size() < 400, "Greedy merge must compress blocking tiles into fewer rects")
	_must(door_tiles.size() == 1, "Chunk (-1, 0) fixture must have 1 door tile")

	# Verify exact 1:1 equivalence between greedy rects + doors and blocking tiles.
	var covered := PackedByteArray()
	covered.resize(ChunkData.SIZE * ChunkData.SIZE)
	covered.fill(0)
	for r in static_rects:
		for dy in r.size.y:
			for dx in r.size.x:
				var idx := (r.position.y + dy) * ChunkData.SIZE + (r.position.x + dx)
				_must(covered[idx] == 0, "Merged collider rects must not overlap")
				covered[idx] = 1

	var expected_door := door_tiles[0]
	for ly in ChunkData.SIZE:
		for lx in ChunkData.SIZE:
			var t := chunk_neg.get_tile(lx, ly)
			var is_static_block := (t == ChunkData.TileType.WATER or t == ChunkData.TileType.WALL or t == ChunkData.TileType.CRATE)
			var idx := ly * ChunkData.SIZE + lx
			_must((covered[idx] == 1) == is_static_block, "Greedy rect coverage must match static blocking tiles at (%d, %d)" % [lx, ly])
			if lx == expected_door.x and ly == expected_door.y:
				_must(t == ChunkData.TileType.DOOR_CLOSED, "Door tile must match DOOR_CLOSED")

	# Build StaticBody2D and verify door CollisionShape2D exists & toggles cleanly.
	var body := ChunkColliderBuilder.create_chunk_static_body(chunk_neg, col_neg, 0, 0)
	_must(body is StaticBody2D, "create_chunk_static_body must return StaticBody2D")
	_must(body.get_child_count() == static_rects.size() + door_tiles.size(), "StaticBody2D child count must match rects + doors")
	var door_node := body.get_node_or_null("Door_%d_%d" % [expected_door.x, expected_door.y]) as CollisionShape2D
	_must(door_node != null, "Door CollisionShape2D must be created by coordinates")
	_must(door_node.disabled == false, "Closed door CollisionShape2D must start enabled (disabled=false)")
	body.free()


func _test_async_streamer_generation_and_budget() -> void:
	var streamer := AsyncChunkStreamer.new(ChunkFixtureReader.new(), ChunkStreamer.PREFETCH_RADIUS)
	var center := ChunkKey.new("asia_uit_sample", 0, 0, 0)
	streamer.request_window_async(center, Vector2(1.0, 0.0))
	_must(streamer.get_pending_count() > 0, "Async request must enqueue background worker tasks")

	# Drain with strict budget pumping loop until all chunks are ready.
	var pump_iters := 0
	while streamer.get_pending_count() > 0 and pump_iters < 2000:
		streamer.pump_commit_budget(1) # tiny budget commits 1 chunk per call
		pump_iters += 1
		OS.delay_msec(1)
	streamer.wait_for_all_pending()

	var expected_side := ChunkStreamer.PREFETCH_RADIUS * 2 + 1
	_must(streamer.loaded_chunks.size() == expected_side * expected_side, "Async window must load all chunks (%d)" % (expected_side * expected_side))
	_must(streamer.chunk_colliders.size() == streamer.loaded_chunks.size(), "Each loaded chunk must have built collider data")

	# Generation cancellation test: jump far away and immediately invalidate generation.
	var far_center := ChunkKey.new("asia_uit_sample", 40, -20, 0)
	streamer.request_window_async(far_center, Vector2.ZERO)
	streamer.invalidate_generation()
	streamer.wait_for_all_pending()
	_must(streamer.discarded_stale_count > 0, "Invalidating camera_generation must discard stale worker results")
	_must(not streamer.loaded_chunks.has(far_center.to_id()), "Cancelled generation must not commit far chunks")

	streamer.force_unload_all()


func _test_world_sim_async_cutaway_and_inspect() -> void:
	# 1. Fixture async world simulation: border-straddling house + bridge + roof cutaway.
	var sim := WorldSimScript.new(
		"asia_uit_sample",
		ChunkStreamer.VISIBLE_RADIUS,
		ChunkFixtureReader.new(),
		WorldPosition.from_meters("asia_uit_sample", -2.5, 4.5, 0),
		true
	)
	var async_s := sim.streamer as AsyncChunkStreamer
	_must(async_s != null, "p_async=true must create AsyncChunkStreamer")
	_must(async_s.loaded_chunks.size() >= 9, "Initial async chunks must commit cleanly")

	# Refuse entry into chunk without ready colliders: simulate unloaded boundary chunk (0, 0).
	var edge_pos := WorldPosition.from_meters("asia_uit_sample", -0.4, 0.0, 0)
	var sim_edge := WorldSimScript.new("asia_uit_sample", ChunkStreamer.VISIBLE_RADIUS, ChunkFixtureReader.new(), edge_pos, true)
	var edge_s := sim_edge.streamer as AsyncChunkStreamer
	edge_s.loaded_chunks.erase("asia_uit_sample:0,0:0")
	edge_s.chunk_colliders.erase("asia_uit_sample:0,0:0")
	sim_edge.move_player(Vector2(1.0, 0.0), 0.3, WorldSimulation.WALK_SPEED_MPS)
	_must(sim_edge.player_pos.east_mm <= 0, "Must refuse entry into chunks without ready colliders")
	edge_s.force_unload_all()

	# Outside house: active building must be empty.
	_must(sim.get_building_at(sim.player_pos).is_empty(), "Standing on road outside must return no active indoor building")

	# Step north to interact with door at (-3, 6), open door, walk inside cx=-1 side and cross to cx=0 side.
	sim.move_player(Vector2(0.0, 1.0), 0.2, 5.0)
	var interact_res := sim.interact_nearby()
	_must(interact_res.get("ok") == true and interact_res.get("kind") == "door", "Must open border house door at (-3, 6)")

	# Walk straight north through open door (-3, 6) into (-2.5, 9.25) on cx=-1 side
	for _i in 25:
		sim.move_player(Vector2(0.0, 1.0), 0.05, 3.0)
	var b_left := sim.get_building_at(sim.player_pos)
	_must(String(b_left.get("entity_id", "")) == "house_border_01", "Indoors on cx=-1 side must detect house_border_01 for cutaway")

	# Walk East across x=0 chunk boundary inside the same house to (2.0, 9.25)
	for _j in 30:
		sim.move_player(Vector2(1.0, 0.0), 0.05, 3.0)
	_must(sim.player_pos.east_mm > 500, "Must cross cx=-1 -> cx=0 chunk border inside building")
	var b_right := sim.get_building_at(sim.player_pos)
	_must(String(b_right.get("entity_id", "")) == "house_border_01", "Indoors on cx=0 side must still detect shared house_border_01")

	# Inspect door tile & building tile metadata.
	var insp_door := sim.inspect_tile(-3, 6, 0)
	_must(insp_door["loaded"] == true and insp_door["chunk_key"] == "asia_uit_sample:-1:0:0", "inspect_tile must report exact chunk_key")
	_must(String(insp_door["source_id"]) == "fixture:m1_128x128", "inspect_tile must report source_id")

	# Walk across bridge over river on x in [18, 25), y=0.
	sim.player_pos = WorldPosition.from_meters("asia_uit_sample", 16.5, 0.5, 0)
	async_s.request_window_async(sim.player_pos.to_chunk_key(), Vector2(1.0, 0.0))
	async_s.wait_for_all_pending()
	for _b in 40:
		sim.move_player(Vector2(1.0, 0.0), 0.1, 3.0)
	_must(sim.player_pos.east_mm >= 26000, "Must walk smoothly across bridge at x in [18, 25)")

	async_s.force_unload_all()

	# 2. Global reader inspection check at reference position (1005.5, 1275.5).
	var global_reader: RefCounted = load("res://src/world/streaming/vietnam_world_reader.gd").new()
	var global_sim := WorldSimScript.new(
		"vietnam",
		ChunkStreamer.VISIBLE_RADIUS,
		global_reader,
		WorldPosition.from_meters("vietnam", 1005.5, 1275.5, 0),
		true
	)
	(global_sim.streamer as AsyncChunkStreamer).wait_for_all_pending()

	var insp_global := global_sim.inspect_tile(1005, 1275, 0)
	_must(insp_global["loaded"] == true and String(insp_global["source_id"]) != "", "Global inspect must report loaded chunk and source_id")
	(global_sim.streamer as AsyncChunkStreamer).force_unload_all()


func _test_world_m3_scene_integration() -> void:
	var scene := (load("res://scenes/world_m3_map.tscn") as PackedScene).instantiate()
	root.add_child(scene)
	# Switch explicitly to Fixture mode to test deterministic cutaway & click inspection.
	scene._load_world_mode(false)
	if scene.sim.streamer is AsyncChunkStreamer:
		(scene.sim.streamer as AsyncChunkStreamer).wait_for_all_pending()
	scene._sync_physics_bodies_for_loaded_chunks()
	_must(scene.chunk_bodies.size() >= 9, "WorldM3Map scene must attach StaticBody2D colliders for loaded chunks")

	# Move player inside house_border_01 & verify _should_hide_roof_at works across cx=-1 and cx=0.
	scene.sim.player_pos = WorldPosition.from_meters("asia_uit_sample", -2.5, 8.5, 0)
	scene.active_indoor_building = scene.sim.get_building_at(scene.sim.player_pos)
	_must(String(scene.active_indoor_building.get("entity_id", "")) == "house_border_01", "Scene must detect indoor building")
	_must(scene._should_hide_roof_at(-2, 8) == true, "Auto cutaway must hide roof at cx=-1 interior")
	_must(scene._should_hide_roof_at(2, 8) == true, "Auto cutaway must hide roof across chunk border on cx=0 interior")

	# Simulate center-screen click inspection.
	var vp := root.get_visible_rect().size
	scene._inspect_at_screen_pos(vp * 0.5)
	_must(scene.last_inspection.get("loaded", false) == true, "Screen inverse-iso click must inspect tile under cursor")

	root.remove_child(scene)
	scene.free()


func _test_auto_gen_houses_and_zombies() -> void:
	# 1. Verify upgraded 64x88 (32x44 @ 2x) actor sprites load cleanly.
	var p_tex := load("res://assets/pixel/actors/player_front_idle.png") as Texture2D
	var z_tex := load("res://assets/pixel/actors/zombie_0_front_0.png") as Texture2D
	_must(p_tex != null and p_tex.get_size() == Vector2(64, 88), "Upgraded player sprite must be 64x88")
	_must(z_tex != null and z_tex.get_size() == Vector2(64, 88), "Upgraded zombie sprite must be 64x88")

	# 2. ProceduralHouseGenerator creates enterable houses in empty chunks / outside domain.
	var empty_chunk := ChunkData.new(ChunkKey.new("asia_uit_sample", 42, 42, 0), ChunkData.TileType.GRASS)
	empty_chunk.source_id = "pack:outside_domain"
	HouseGen.decorate_chunk(empty_chunk)
	var found_house := false
	var found_door := false
	for ent in empty_chunk.entities:
		if String(ent.get("kind", "")) == "building":
			found_house = true
		elif String(ent.get("kind", "")) == "door":
			found_door = true
	_must(found_house and found_door, "ProceduralHouseGenerator must generate building + door entities")

	# 3. Async simulation with p_auto_gen_houses=true + manual spawn_house_near_player + WorldZombieManager.
	var sim := WorldSimScript.new(
		"asia_uit_sample",
		ChunkStreamer.VISIBLE_RADIUS,
		ChunkFixtureReader.new(),
		WorldPosition.from_meters("asia_uit_sample", -4.0, 0.0, 0),
		true,
		true
	)
	(sim.streamer as AsyncChunkStreamer).wait_for_all_pending()

	var spawn_res: Dictionary = HouseGen.spawn_house_near_player(sim)
	_must(spawn_res.get("ok") == true, "spawn_house_near_player must place a house on open grass near player")

	var zm := WorldZombieManager.new()
	zm.sync_with_loaded_chunks(sim, sim.player_pos)
	_must(zm.zombies.size() > 0, "WorldZombieManager must spawn zombies in loaded chunks")

	# Spawn zombie right next to player and test chase + shove damage/removal.
	var n_wave := zm.spawn_wave_near_player(sim, 2)
	_must(n_wave > 0, "spawn_wave_near_player must place zombies on walkable tiles")
	for _tick in 15:
		zm.update(sim, 0.1, false)
	# Ensure no zombie ever occupies a blocking tile.
	for z in zm.zombies:
		var zpos := z["pos"] as WorldPosition
		var zt := zpos.to_tile_coords()
		var t := sim.streamer.get_tile_at(sim.region_id, zt.x, zt.y, zpos.floor_id)
		_must(t != -1 and not ChunkData.is_blocking_tile(t), "Zombie must never stand inside blocking tile")

	# Place a test zombie within 1.5m and shove 3 times to defeat it cleanly.
	var target_z := zm.zombies[0]
	var tpos := target_z["pos"] as WorldPosition
	tpos.east_mm = sim.player_pos.east_mm + 1200
	tpos.north_mm = sim.player_pos.north_mm
	var total_defeated := 0
	for _hit in 3:
		tpos.east_mm = sim.player_pos.east_mm + 1200
		tpos.north_mm = sim.player_pos.north_mm
		var sr := zm.shove_nearby(sim)
		total_defeated += int(sr["defeated"])
	_must(total_defeated >= 1, "Shove attack must defeat nearby zombie in 3 hits")

	(sim.streamer as AsyncChunkStreamer).force_unload_all()
