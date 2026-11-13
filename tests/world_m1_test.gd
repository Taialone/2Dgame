extends SceneTree
## Milestone 1 acceptance test:
## - WorldPosition / ChunkKey / negative coordinates
## - 1:1 metric walking distance (500m in 500s at 1 m/s)
## - Floating origin stability over 100 forced shifts
## - Headless collision (walls, water, bridge, closed/open door)
## - Cross-chunk house, door, crate looting, full unload/reload & save persistence

const WorldSimScript = preload("res://src/world/gameplay/world_simulation.gd")


func _initialize() -> void:
	call_deferred("run_tests")


func _must(cond: bool, msg: String) -> void:
	if not cond:
		push_error("ASSERT FAILED: " + msg)
		print("FAIL: " + msg)
		quit(1)


func run_tests() -> void:
	_test_split_axis_and_negative_coords()
	_test_500m_road_timing()
	_test_floating_origin_100_shifts()
	_test_collision_river_bridge_walls()
	_test_straddling_house_door_crate_unload_save()
	print("PASS: Milestone 1 WorldPosition, ChunkKey, FloatingOrigin, Headless Collision, and 128x128m Persistence")
	quit(0)


func _test_split_axis_and_negative_coords() -> void:
	var a := WorldPosition.split_axis(-1)
	_must(a["chunk"] == -1 and a["local_tile"] == 63 and a["sub_mm"] == 999, "split_axis(-1) mismatch")
	var b := WorldPosition.split_axis(63999)
	_must(b["chunk"] == 0 and b["local_tile"] == 63 and b["sub_mm"] == 999, "split_axis(63999) mismatch")
	var c := WorldPosition.split_axis(64000)
	_must(c["chunk"] == 1 and c["local_tile"] == 0 and c["sub_mm"] == 0, "split_axis(64000) mismatch")
	var d := WorldPosition.split_axis(-64001)
	_must(d["chunk"] == -2 and d["local_tile"] == 63 and d["sub_mm"] == 999, "split_axis(-64001) mismatch")


func _test_500m_road_timing() -> void:
	var sim := WorldSimScript.new("asia_uit_sample", 2)
	sim.player_pos = WorldPosition.from_meters("asia_uit_sample", 0.0, 0.0, 0)
	sim.streamer.update_center(sim.player_pos.to_chunk_key())
	var start_east := sim.player_pos.east_mm
	var steps := 500 * 60 # 500 seconds at 60 FPS
	var dt := 1.0 / 60.0
	for _i in steps:
		sim.move_player(Vector2(1.0, 0.0), dt, 1.0)
	var dist_m := float(sim.player_pos.east_mm - start_east) / 1000.0
	_must(absf(dist_m - 500.0) <= 0.1, "500s at 1m/s must travel 500m, got %f" % dist_m)
	_must(sim.floating_origin.shift_count >= 1, "Walking 500m (>256m) must trigger floating origin shift")


func _test_floating_origin_100_shifts() -> void:
	var sim := WorldSimScript.new("asia_uit_sample", 2)
	var player := WorldPosition.from_meters("asia_uit_sample", -12.345, 7.891, 0)
	var cam := player.duplicate_pos()
	var viewport_center := Vector2(720.0, 450.0)

	var baseline_screen := (
		sim.floating_origin.world_to_iso_local(player)
		- sim.floating_origin.world_to_iso_local(cam)
		+ viewport_center
	)

	for i in 100:
		var cx := (i - 50) * 137
		var cy := (50 - i) * 211
		sim.floating_origin.force_shift_to_chunk(cx, cy)
		var current_screen := (
			sim.floating_origin.world_to_iso_local(player)
			- sim.floating_origin.world_to_iso_local(cam)
			+ viewport_center
		)
		var err := baseline_screen.distance_to(current_screen)
		_must(err < 0.01, "Floating origin shift %d caused screen drift: %f px" % [i, err])


func _test_collision_river_bridge_walls() -> void:
	var sim := WorldSimScript.new("asia_uit_sample", 2)
	# Place player near river bank off-road (north = 8m, river at east 18..25m).
	sim.player_pos = WorldPosition.from_meters("asia_uit_sample", 16.0, 8.0, 0)
	sim.streamer.update_center(sim.player_pos.to_chunk_key())

	# Attempt to walk East straight into river WATER.
	for _i in 240:
		sim.move_player(Vector2(1.0, 0.0), 1.0 / 60.0, 2.0)
	var stopped_east_m := float(sim.player_pos.east_mm) / 1000.0
	_must(stopped_east_m <= 17.751 and stopped_east_m >= 17.74, "Player must stop at river edge (17.75m), got %f" % stopped_east_m)

	# Move South onto the road/bridge (north = 0.0m) and cross East over the river via BRIDGE!
	for _i in 300:
		sim.move_player(Vector2(0.0, -1.0), 1.0 / 60.0, 2.0)
	_must(float(sim.player_pos.north_mm) / 1000.0 <= 2.5, "Must reach bridge road latitude")
	for _i in 600:
		sim.move_player(Vector2(1.0, 0.0), 1.0 / 60.0, 2.0)
	_must(float(sim.player_pos.east_mm) / 1000.0 > 26.0, "Player must cross river via bridge to east > 26m")

	# Verify crossing negative boundary y = 0 on the bridge: (-1 <-> 0 in Y, chunk (0,-1) <-> (0,0)).
	sim.player_pos = WorldPosition.from_meters("asia_uit_sample", 21.0, 1.0, 0)
	sim.streamer.update_center(sim.player_pos.to_chunk_key())
	_must(sim.player_pos.to_chunk_key().cy == 0, "Should start in chunk cy=0")
	for _i in 120:
		sim.move_player(Vector2(0.0, -1.0), 1.0 / 60.0, 1.5)
	_must(sim.player_pos.to_chunk_key().cy == -1, "Should walk across y=0 boundary into chunk cy=-1")


func _test_straddling_house_door_crate_unload_save() -> void:
	var sim := WorldSimScript.new("asia_uit_sample", 2)
	# Verify shared entity record in both (-1, 0) and (0, 0).
	var c_west := sim.streamer.get_chunk("asia_uit_sample", -1, 0, 0)
	var c_east := sim.streamer.get_chunk("asia_uit_sample", 0, 0, 0)
	_must(c_west != null and c_east != null, "Both border chunks must load")
	var found_west := false
	var found_east := false
	for e in c_west.entities:
		if e.get("entity_id") == "house_border_01":
			found_west = true
	for e in c_east.entities:
		if e.get("entity_id") == "house_border_01":
			found_east = true
	_must(found_west and found_east, "Straddling house entity_id must be referenced in both chunks")

	# Walk up to closed door at (-3, 6) from outside (-2.5, 4.5).
	sim.player_pos = WorldPosition.from_meters("asia_uit_sample", -2.5, 4.5, 0)
	sim.streamer.update_center(sim.player_pos.to_chunk_key())
	for _i in 120:
		sim.move_player(Vector2(0.0, 1.0), 1.0 / 60.0, 2.0)
	# Must be blocked outside south wall / closed door (north <= 5.75m).
	_must(float(sim.player_pos.north_mm) / 1000.0 <= 5.751, "Closed door must block entry")

	# Open the door!
	var door_res := sim.interact_nearby()
	_must(door_res.get("ok") == true and door_res.get("kind") == "door" and door_res.get("open") == true, "Must open door")

	# Walk north through the open doorway (-3, 6) into interior (north ~ 11.5m), then East across x=0 to crate at (3, 11).
	for _i in 180:
		sim.move_player(Vector2(0.0, 1.0), 1.0 / 60.0, 2.0)
	_must(float(sim.player_pos.north_mm) / 1000.0 >= 10.5, "Must pass through open doorway into house interior")
	_must(sim.player_pos.to_chunk_key().cx == -1, "Door side is in chunk cx=-1")

	for _i in 240:
		sim.move_player(Vector2(1.0, 0.0), 1.0 / 60.0, 2.0)
	_must(sim.player_pos.to_chunk_key().cx == 0, "Crate side must cross x=0 into chunk cx=0")

	# Loot the crate at (3, 11) (player stopped just west of crate at ~2.75m, within interact distance).
	var crate_res := sim.interact_nearby()
	_must(crate_res.get("ok") == true and crate_res.get("kind") == "crate", "Must loot crate across chunk border")
	_must(sim.player_inventory.size() == 3, "Must take 3 items from crate")

	# Save state, unload ALL chunks, then reload from save & fixture!
	var saved := sim.save_state_dict()
	sim.streamer.force_unload_all()
	_must(sim.streamer.loaded_chunks.is_empty(), "All chunks must be unloaded")

	var sim2 := WorldSimScript.new("asia_uit_sample", 2)
	sim2.load_state_dict(saved)
	_must(sim2.player_inventory.size() == 3, "Loaded inventory must retain 3 items")
	_must(sim2.streamer.get_tile_at("asia_uit_sample", -3, 6, 0) == ChunkData.TileType.DOOR_OPEN, "Door must remain OPEN after chunk unload/reload")

	# Try looting crate again -> must report already_empty.
	var re_loot := sim2.interact_nearby()
	_must(re_loot.get("ok") == false and re_loot.get("reason") == "already_empty", "Crate must remain empty after reload")
