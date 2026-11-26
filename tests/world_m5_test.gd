extends SceneTree

const MapScript := preload("res://scripts/world/world_m3_map.gd")
const WorldSimScript := preload("res://src/world/gameplay/world_simulation.gd")
const Navigation := preload("res://src/colony/pawn/colony_navigation.gd")
const JobRunner := preload("res://src/colony/jobs/colony_job_runner.gd")


func _fail(msg: String) -> void:
	push_error("M5 TEST FAILED: " + msg)
	quit(1)


func _assert(cond: bool, msg: String) -> void:
	if not cond:
		_fail(msg)


func _key_event(keycode: Key) -> InputEventKey:
	var ev := InputEventKey.new()
	ev.pressed = true
	ev.physical_keycode = keycode
	return ev


func _click_event(pos: Vector2, button: MouseButton = MOUSE_BUTTON_LEFT, pressed: bool = true) -> InputEventMouseButton:
	var ev := InputEventMouseButton.new()
	ev.button_index = button
	ev.pressed = pressed
	ev.position = pos
	return ev


func _step_world(scene: Node2D, steps: int, dt: float = 0.1) -> void:
	for _i in steps:
		scene._step_colonist(dt)
		scene.sim.player_pos = scene.pawn.pos
		scene.active_indoor_building = scene._get_active_indoor_room_or_building()


func _find_clear_patch(sim: WorldSimulation, origin: Vector2i, size: Vector2i) -> Vector2i:
	for dy in range(-18, 22):
		for dx in range(-18, 22):
			var base := origin + Vector2i(dx, dy)
			var ok := true
			for py in range(-1, size.y + 1):
				for px in range(-1, size.x + 1):
					var c := base + Vector2i(px, py)
					var t := sim.streamer.get_tile_at(sim.region_id, c.x, c.y, 0)
					if t != ChunkData.TileType.GRASS or JobRunner.has_tree_at(sim, c, 0):
						ok = false
						break
				if not ok:
					break
			if ok:
				return base
	return Vector2i(2147483647, 2147483647)


func _find_nearby_tree(sim: WorldSimulation, origin: Vector2i) -> Vector2i:
	for r in range(2, 40):
		for dy in range(-r, r + 1):
			for dx in range(-r, r + 1):
				var c := origin + Vector2i(dx, dy)
				if JobRunner.has_tree_at(sim, c, 0) and not Navigation.find_path_to_work_tile(sim, origin, c, true).is_empty():
					return c
	return Vector2i(2147483647, 2147483647)


func _init() -> void:
	call_deferred("_run")


func _run() -> void:
	# 1. Verify Atlas dimensions & Mốc 3 backwards compatibility
	var world_img := Image.new()
	_assert(world_img.load("res://assets/pixel/tiles/world_iso_atlas.png") == OK, "load world_iso_atlas.png")
	_assert(world_img.get_width() == 640 and world_img.get_height() == 160, "world_iso_atlas stays 640x160")

	var colony_img := Image.new()
	_assert(colony_img.load("res://assets/pixel/tiles/colony_iso_atlas.png") == OK, "load colony_iso_atlas.png")
	_assert(colony_img.get_width() == 512 and colony_img.get_height() == 160, "colony_iso_atlas is 512x160")

	# 2. Boot scene on M1 deterministic fixture
	var packed := load("res://scenes/world_m3_map.tscn") as PackedScene
	var scene := packed.instantiate() as Node2D
	root.add_child(scene)
	await process_frame
	scene._load_world_mode(false)
	await process_frame

	var vp: Vector2 = scene.get_viewport_rect().size
	_assert(scene.sim.region_id == "asia_uit_sample", "fixture region active")
	_assert(scene.blueprints != null and scene.room_detector != null and scene.colony_hud != null, "colony M5 subsystems initialized")

	# 3. Pause + Architect HUD selection works even while Tactical Paused
	scene._unhandled_key_input(_key_event(KEY_SPACE))
	_assert(scene.tactical_paused, "Space toggles Tactical Pause")
	scene.queue_redraw()
	await process_frame
	var struct_btn := Vector2(16.0 + 2.0 * (98.0 + 6.0) + 20.0, vp.y - 102.0 + 14.0)
	scene._unhandled_input(_click_event(struct_btn, MOUSE_BUTTON_LEFT, true))
	_assert(scene.colony_hud.active_category == ColonyHud.ArchitectCategory.STRUCTURE, "clicking Architect Structure opens tools while paused")
	scene.queue_redraw()
	await process_frame
	var wall_btn := Vector2(16.0 + 20.0, vp.y - 102.0 - 34.0 + 14.0)
	scene._unhandled_input(_click_event(wall_btn, MOUSE_BUTTON_LEFT, true))
	_assert(scene.placement == "tpl_cap4_small", "clicking Architect tool selects tpl_cap4_small while paused")
	scene._unhandled_key_input(_key_event(KEY_ESCAPE))
	_assert(scene.placement == "", "Escape clears tool selection")

	# Resume simulation for autonomous pawn steps
	scene._unhandled_key_input(_key_event(KEY_SPACE))
	_assert(not scene.tactical_paused, "Space resumes simulation")

	# 4. Stockpile Zone + Chop Tree + Haul Item -> Resource Ledger
	var origin_tile: Vector2i = scene.pawn.get_tile_coords()
	var patch := _find_clear_patch(scene.sim, origin_tile, Vector2i(6, 6))
	_assert(patch.x != 2147483647, "found 6x6 clear grass patch near spawn")

	var stock_min := patch + Vector2i(0, 4)
	var stock_max := patch + Vector2i(2, 5)
	scene.zones.paint_rect(stock_min, stock_max, ZoneManager.ZoneType.STOCKPILE, 0)

	# Ensure enough wood + clear any blocking scrap blueprints first
	var start_wood := int(scene.sim.get_colony_resource_ledger(scene.zones)["total"].get("wood", 0))
	var tree_tile := _find_nearby_tree(scene.sim, origin_tile)
	_assert(tree_tile.x != 2147483647, "found reachable tree tile on fixture")
	var chop_count := JobRunner.designate_chop_rect(scene.sim, scene.scheduler, tree_tile, tree_tile, 0)
	_assert(chop_count == 1, "CHOP_TREE ticket created")

	_step_world(scene, 350, 0.1)
	_assert(scene.sim.streamer.is_tree_cleared(scene.sim.region_id, tree_tile.x, tree_tile.y, 0), "tree marked cleared in ChunkDelta")
	var ledger: Dictionary = scene.sim.get_colony_resource_ledger(scene.zones)
	_assert(int((ledger["total"] as Dictionary).get("wood", 0)) >= start_wood + 10, "tree drop +10 wood recorded")
	_assert(int((ledger["stockpile"] as Dictionary).get("wood", 0)) > 0, "HAUL_ITEM moved wood into Stockpile zone")

	# Add extra wood stack in stockpile for building the full enclosed room + bed
	scene.sim.spawn_ground_item("wood", 80, stock_min, 0)

	# 5. Place enclosed 3x3 room (walls + wood_door + bed) & verify pawn skips unbuildable blueprint
	var r0 := patch
	var room_interior := r0 + Vector2i(1, 1)
	var door_tile := r0 + Vector2i(1, 2)
	var wall_tiles := [
		r0 + Vector2i(0, 0), r0 + Vector2i(1, 0), r0 + Vector2i(2, 0),
		r0 + Vector2i(0, 1),                      r0 + Vector2i(2, 1),
		r0 + Vector2i(0, 2),                      r0 + Vector2i(2, 2),
	]
	for wt in wall_tiles:
		var bp: Dictionary = scene.blueprints.place_blueprint(scene.sim.region_id, wt, BlueprintManager.BuildableKind.WOOD_WALL, 0)
		scene.scheduler.create_ticket(JobTicket.JobType.CONSTRUCT_BLUEPRINT, bp["pos"], 2.0, {"tile": wt, "floor_id": 0})
	var dbp: Dictionary = scene.blueprints.place_blueprint(scene.sim.region_id, door_tile, BlueprintManager.BuildableKind.WOOD_DOOR, 0)
	scene.scheduler.create_ticket(JobTicket.JobType.CONSTRUCT_BLUEPRINT, dbp["pos"], 1.5, {"tile": door_tile, "floor_id": 0})

	# Place unbuildable metal wall far off with 0 scrap anywhere (including pawn hands) to prove non-deadlock skipping
	if scene.pawn.carrying_item_id == "scrap":
		scene.pawn.carrying_item_id = ""
		scene.pawn.carrying_count = 0
		scene.pawn.current_job_id = ""
	for iid in scene.sim.streamer.ground_items.keys():
		var item := scene.sim.streamer.ground_items[iid] as Dictionary
		if String(item.get("item_type", "")) == "scrap":
			scene.sim.streamer.ground_items.erase(iid)
	var unbuildable_tile := r0 + Vector2i(4, 0)
	var ubp: Dictionary = scene.blueprints.place_blueprint(scene.sim.region_id, unbuildable_tile, BlueprintManager.BuildableKind.METAL_WALL, 0)
	scene.scheduler.create_ticket(JobTicket.JobType.CONSTRUCT_BLUEPRINT, ubp["pos"], 2.0, {"tile": unbuildable_tile, "floor_id": 0})

	_step_world(scene, 1400, 0.1)

	_assert(scene.blueprints.has_blueprint_at(scene.sim.region_id, unbuildable_tile, 0), "unbuildable metal blueprint stays pending without blocking wood construction")
	for wt in wall_tiles:
		_assert(not scene.blueprints.has_blueprint_at(scene.sim.region_id, wt, 0), "wall blueprint completed at %s" % wt)
		_assert(scene.sim.streamer.get_tile_at(scene.sim.region_id, wt.x, wt.y, 0) == ChunkData.TileType.WALL, "wall tile override active at %s" % wt)
	_assert(not scene.sim.streamer.get_placed_structure(scene.sim.region_id, door_tile.x, door_tile.y, 0).is_empty(), "wood_door structure placed")

	# Now place a BED inside the enclosed room and verify pawn routes through the door to build it
	var bbp: Dictionary = scene.blueprints.place_blueprint(scene.sim.region_id, room_interior, BlueprintManager.BuildableKind.BED, 0)
	scene.scheduler.create_ticket(JobTicket.JobType.CONSTRUCT_BLUEPRINT, bbp["pos"], 1.5, {"tile": room_interior, "floor_id": 0})
	_step_world(scene, 450, 0.1)
	_assert(String(scene.sim.streamer.get_placed_structure(scene.sim.region_id, room_interior.x, room_interior.y, 0).get("id", "")) == "bed", "bed completed inside room")

	# 6. Verify Navigation & Physics Collider updated + Enclosed Room Detector roof + Auto Roof Cutaway
	var solid_wall := wall_tiles[0] as Vector2i
	_assert(not scene.sim._can_stand_at(solid_wall.x * 1000 + 500, solid_wall.y * 1000 + 500, 0), "built wall blocks simulation standing check")
	_assert(scene.room_detector.has_roof_at(room_interior), "EnclosedRoomDetector creates roof over enclosed room")
	_assert(not scene._should_hide_roof_at(room_interior.x, room_interior.y), "roof stays visible when pawn is outside")

	# Order pawn inside room through door_tile
	scene.pawn.is_drafted = true
	_assert(scene._order_move(room_interior), "pawn can pathfind through built wood door into enclosed room")
	_step_world(scene, 180, 0.1)
	_assert(scene.pawn.get_tile_coords() == room_interior, "pawn reached inside of player-built room")
	_assert(bool(scene.active_indoor_building.get("player_room", false)), "active_indoor_building detects player_room")
	_assert(scene._should_hide_roof_at(room_interior.x, room_interior.y), "Auto Roof Cutaway hides roof when pawn enters player room")
	scene.pawn.is_drafted = false

	# Move outside before deconstructing
	scene.pawn.is_drafted = true
	scene._order_move(stock_min)
	_step_world(scene, 150, 0.1)
	scene.pawn.is_drafted = false

	# 7. Deconstruct one built wall -> room unroofs & material refunds
	var wood_before_dec := int((scene.sim.get_colony_resource_ledger(scene.zones)["total"] as Dictionary).get("wood", 0))
	var breach_wall := wall_tiles[1] as Vector2i
	var dec_n := JobRunner.designate_deconstruct_rect(scene.sim, scene.blueprints, scene.scheduler, breach_wall, breach_wall, 0)
	_assert(dec_n == 1, "DECONSTRUCT ticket created")
	_step_world(scene, 300, 0.1)
	_assert(scene.sim.streamer.get_tile_at(scene.sim.region_id, breach_wall.x, breach_wall.y, 0) == ChunkData.TileType.GRASS, "deconstructed wall reverted to GRASS")
	_assert(not scene.room_detector.has_roof_at(room_interior), "room roof removed when wall breached")
	var wood_after_dec := int((scene.sim.get_colony_resource_ledger(scene.zones)["total"] as Dictionary).get("wood", 0))
	_assert(wood_after_dec > wood_before_dec, "deconstruct refunded wood drop")

	# 8. ChunkDelta persistence across chunk unload/reload & save/load v2
	var save_blob: Dictionary = scene.sim.save_state_dict()
	var persist_wall := wall_tiles[0] as Vector2i
	scene.sim.streamer.force_unload_all()
	_assert(scene.sim.streamer.get_tile_at(scene.sim.region_id, persist_wall.x, persist_wall.y, 0) == -1, "chunk unloaded cleanly")
	scene.sim.streamer.update_center(scene.pawn.pos.to_chunk_key())
	_assert(scene.sim.streamer.get_tile_at(scene.sim.region_id, persist_wall.x, persist_wall.y, 0) == ChunkData.TileType.WALL, "tile_override persists across unload/reload")
	_assert(scene.sim.streamer.is_tree_cleared(scene.sim.region_id, tree_tile.x, tree_tile.y, 0), "cleared_tree persists across unload/reload")
	_assert(String(scene.sim.streamer.get_placed_structure(scene.sim.region_id, room_interior.x, room_interior.y, 0).get("id", "")) == "bed", "placed_structure persists across unload/reload")

	var restored := WorldSimScript.new("asia_uit_sample", ChunkStreamer.VISIBLE_RADIUS, ChunkFixtureReader.new(), scene.pawn.pos, true, true)
	restored.load_state_dict(save_blob)
	_assert(restored.streamer.get_tile_at("asia_uit_sample", persist_wall.x, persist_wall.y, 0) == ChunkData.TileType.WALL, "save/load v2 restores tile_overrides")
	_assert(String(restored.streamer.get_placed_structure("asia_uit_sample", room_interior.x, room_interior.y, 0).get("id", "")) == "bed", "save/load v2 restores placed_structures")
	_assert(not restored.streamer.ground_items.is_empty(), "save/load v2 restores ground_items")

	scene.queue_free()
	await process_frame
	print("PASS: Milestone 5 ChunkDelta Persistence, Architect UI, Chop/Haul, Autonomous Room Build, Nav Rebuild & Roof Cutaway")
	quit(0)
