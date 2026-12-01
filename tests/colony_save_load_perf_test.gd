extends SceneTree

const MapScene := preload("res://scenes/world_m3_map.tscn")
const SaveManager := preload("res://src/colony/save/colony_save_manager.gd")

var _failed := 0


func _assert(cond: bool, msg: String) -> void:
	if not cond:
		_failed += 1
		push_error("FAIL: " + msg)


func _initialize() -> void:
	call_deferred("run")


func run() -> void:
	var scene := MapScene.instantiate() as Node2D
	root.add_child(scene)
	scene.set_process(false)
	scene._load_world_mode(false)
	if scene.leader_dialog.visible:
		scene.leader_dialog.hide()

	var origin: Vector2i = scene.pawn.get_tile_coords()
	var sim: WorldSimulation = scene.sim

	# Clear trees and set tile overrides (tests JSON int-key preservation)
	var tree_tile := origin + Vector2i(3, 3)
	sim.streamer.mark_tree_cleared(sim.region_id, tree_tile.x, tree_tile.y, 0)
	var floor_tile := origin + Vector2i(4, 3)
	sim.streamer.set_tile_override(sim.region_id, floor_tile.x, floor_tile.y, 0, ChunkData.TileType.FLOOR)

	# Build a 5x5 enclosed room (20 perimeter walls/door)
	var room_origin := origin + Vector2i(6, -2)
	for dy in range(5):
		for dx in range(5):
			var t := room_origin + Vector2i(dx, dy)
			if dx == 0 or dx == 4 or dy == 0 or dy == 4:
				var is_door := (dx == 2 and dy == 0)
				sim.streamer.set_tile_override(sim.region_id, t.x, t.y, 0, ChunkData.TileType.DOOR_CLOSED if is_door else ChunkData.TileType.WALL)
				sim.streamer.set_placed_structure(sim.region_id, t.x, t.y, 0, {
					"id": "wood_door" if is_door else "wood_wall",
					"encloses_room": true,
					"blocks_movement": not is_door,
				})
			else:
				sim.streamer.set_tile_override(sim.region_id, t.x, t.y, 0, ChunkData.TileType.FLOOR)

	# Cross-map distant stockpile (simulating post-teleport old base) + distant chop tickets
	var distant_origin := origin + Vector2i(-20000, 20000)
	scene.zones.paint_rect(distant_origin, distant_origin + Vector2i(6, 5), ZoneManager.ZoneType.STOCKPILE, 0)
	for i in range(6):
		var dt := distant_origin + Vector2i(i, -2)
		var dpos := WorldPosition.from_meters(sim.region_id, float(dt.x) + 0.5, float(dt.y) + 0.5, 0)
		scene.scheduler.create_ticket(JobTicket.JobType.CHOP_TREE, dpos, 2.0, {"tile": dt, "floor_id": 0})

	# Local ground items (16 items) that must NOT enter an infinite pickup/drop/pathfind loop
	for i in range(16):
		var it := origin + Vector2i((i % 4) - 2, 2 + (i / 4))
		sim.spawn_ground_item("wood", 5, it, 0)

	# Add second colonist, entity_deltas, and exploration state
	var c2 := ColonistPawn.new("colonist_02", "Linh", WorldPosition.from_meters(sim.region_id, float(origin.x) + 1.5, float(origin.y) + 0.5, 0), 1)
	scene.colonists.append(c2)
	sim.streamer.set_entity_delta("test_door_01", {"open": true})
	scene.exploration.reveal_circle(origin, 24.0, true)
	scene.exploration.discovered_pois["test_poi_1"] = {
		"building_id": "test_poi_1", "name": "Clinic", "poi_role": "medical",
		"tile": origin + Vector2i(10, 0), "bounds": Rect2i(origin.x + 8, origin.y - 2, 4, 4),
		"floor_id": 0, "looted": false,
	}

	var sp := "user://test_perf_save.json"
	var bp := "user://test_perf_save.bak.json"
	var sr := SaveManager.save_to_file(scene, sp, bp)
	_assert(bool(sr.get("ok", false)), "Save should succeed")

	var scene2 := MapScene.instantiate() as Node2D
	root.add_child(scene2)
	scene2.set_process(false)
	scene2._load_world_mode(false)
	if scene2.leader_dialog.visible:
		scene2.leader_dialog.hide()

	var t0 := Time.get_ticks_msec()
	var lr := SaveManager.load_from_file(scene2, sp, bp)
	var load_ms := Time.get_ticks_msec() - t0
	_assert(bool(lr.get("ok", false)), "Load should succeed")
	print("Perf save/load time ms: ", load_ms)

	# 1. JSON int-key preservation
	_assert(scene2.sim.streamer.is_tree_cleared(scene2.sim.region_id, tree_tile.x, tree_tile.y, 0), "Cleared tree int key preserved after load")
	_assert(scene2.sim.streamer.get_tile_at(scene2.sim.region_id, floor_tile.x, floor_tile.y, 0) == ChunkData.TileType.FLOOR, "Tile override int key preserved after load")

	# 2. Room detector reconstructed enclosed room
	_assert(scene2.room_detector.has_roof_at(room_origin + Vector2i(2, 2)), "Enclosed room roof detected after load")

	# 3. Exploration short-circuit when colonists have not moved cells
	var rev_before: int = scene2.exploration.fog_revision
	var newly: int = scene2.exploration.refresh_visibility(scene2.sim, scene2.colonists)
	_assert(newly == 0 and scene2.exploration.fog_revision == rev_before, "Exploration refresh_visibility short-circuits when stationary")

	# 4. Step 60 ticks and verify no infinite haul/item respawn loop and fast execution
	var item_ids_before: Array = scene2.sim.streamer.ground_items.keys().duplicate()
	var step_t0 := Time.get_ticks_msec()
	for _i in range(60):
		scene2._step_colonist(0.05)
	var step_ms := Time.get_ticks_msec() - step_t0
	print("60 colonist steps ms: ", step_ms)
	_assert(step_ms < 500, "60 colonist steps with distant stockpile + 16 items must complete in < 500 ms (got %d ms)" % step_ms)
	var haul_tickets := 0
	for t: JobTicket in scene2.scheduler.tickets:
		if t.job_type == JobTicket.JobType.HAUL_ITEM and t.status != JobTicket.Status.CANCELLED and t.status != JobTicket.Status.COMPLETED:
			haul_tickets += 1
	_assert(haul_tickets == 0, "Distant unreachable stockpile must not spawn active HAUL_ITEM tickets")
	_assert(scene2.sim.streamer.ground_items.keys() == item_ids_before, "Ground item IDs must not churn in pickup/drop loop")

	# 5. AsyncChunkStreamer reuses worker collision_data on unmodified chunks even with entity_deltas non-empty
	var stream2 := scene2.sim.streamer as AsyncChunkStreamer
	var unmod_cid := ""
	for cid in stream2.loaded_chunks.keys():
		if not stream2.has_chunk_deltas(cid):
			unmod_cid = cid
			break
	_assert(unmod_cid != "", "Should have at least one unmodified loaded chunk")
	_assert(stream2.chunk_colliders.has(unmod_cid), "Unmodified chunk must have collider data")

	# Cleanup temp save files
	for p_rm in [sp, bp]:
		if FileAccess.file_exists(p_rm):
			DirAccess.remove_absolute(ProjectSettings.globalize_path(p_rm))

	scene.free()
	scene2.free()
	if _failed > 0:
		push_error("PERF TEST FAILED: %d assertions" % _failed)
		quit(1)
	else:
		print("ALL SAVE/LOAD PERF TESTS PASSED")
		quit(0)
