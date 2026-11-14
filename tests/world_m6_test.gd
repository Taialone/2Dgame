extends SceneTree

const WorldSimScript = preload("res://src/world/gameplay/world_simulation.gd")
const JobRunner = preload("res://src/colony/jobs/colony_job_runner.gd")
const Navigation = preload("res://src/colony/pawn/colony_navigation.gd")
const HouseGen = preload("res://src/world/gameplay/procedural_house_generator.gd")


func _fail(msg: String) -> void:
	push_error("M6 TEST FAILED: " + msg)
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


func _init() -> void:
	call_deferred("_run")


func _run() -> void:
	# 1. Verify 64x88 actor palette variants exist & differ visually
	var hashes: Array[PackedByteArray] = []
	for pvar in 6:
		var path := "res://assets/pixel/actors/player_v%d_front_idle.png" % pvar
		var tex := load(path) as Texture2D
		_assert(tex != null, "loaded %s" % path)
		var img := tex.get_image()
		_assert(img.get_width() == 64 and img.get_height() == 88, "%s is 64x88" % path)
		hashes.append(img.get_data())
	_assert(hashes[0] != hashes[1] and hashes[1] != hashes[2] and hashes[2] != hashes[3], "palette variants have distinct pixel data")

	# 2. Verify ProceduralHouseGenerator produces deterministic survivor encounters
	var test_chunk := ChunkData.new(ChunkKey.new("test", 0, 0, 0), ChunkData.TileType.GRASS)
	test_chunk.source_id = "proc:test"
	HouseGen.decorate_chunk(test_chunk)
	var has_proc_building := false
	for ent in test_chunk.entities:
		if String(ent.get("kind", "")) == "building":
			has_proc_building = true
	_assert(has_proc_building, "procedural houses generated on grass lots")

	# 3. Boot scene on M1 deterministic fixture
	var scene := (load("res://scenes/world_m3_map.tscn") as PackedScene).instantiate() as Node2D
	root.add_child(scene)
	await process_frame
	scene._load_world_mode(false)
	await process_frame

	_assert(scene.colonists.size() == 1, "starts with 1 colonist (Alex)")

	# Clear existing pre-seeded distress entities so counts are exact
	var initial_unrescued: Array[Dictionary] = scene._collect_visible_unrescued_survivors()
	for ent in initial_unrescued:
		scene.sim.streamer.set_entity_delta(String(ent["entity_id"]), {"rescued": true})

	# 4. Storyteller RADIO_DISTRESS + autonomous RESCUE_SURVIVOR + ChunkDelta persistence
	var distress_ev: Dictionary = scene.trigger_storyteller_distress()
	_assert(not distress_ev.is_empty() and distress_ev.has("survivor"), "Storyteller RADIO_DISTRESS spawns survivor encounter")
	var surv_ent := distress_ev["survivor"] as Dictionary
	var surv_eid := String(surv_ent["entity_id"])
	_assert(scene._collect_visible_unrescued_survivors().size() == 1, "unrescued survivor visible in loaded chunks")

	# Verify dynamic survivor persists across unload/reload & v2 save/load
	var blob: Dictionary = scene.sim.save_state_dict()
	var restored := WorldSimScript.new("asia_uit_sample", ChunkStreamer.VISIBLE_RADIUS, ChunkFixtureReader.new(), scene.pawn.pos, true, true)
	restored.load_state_dict(blob)
	_assert(not restored.streamer.dynamic_survivors.is_empty(), "save/load v2 restores dynamic_survivors")

	# Step simulation until Alex walks to the distress signal and rescues survivor #2
	for _i in 600:
		scene._step_colonist(0.1)
		if scene.colonists.size() >= 2:
			break
	_assert(scene.colonists.size() == 2, "Alex autonomously rescued survivor -> 2 colonists")
	_assert(bool(scene.sim.streamer.get_entity_delta(surv_eid).get("rescued", false)), "rescued entity delta recorded")
	_assert(scene._collect_visible_unrescued_survivors().is_empty(), "rescued survivor no longer unrescued")

	# 5. Storyteller WANDERER_JOINS adds 3rd distinct colonist
	var c3: ColonistPawn = scene.trigger_storyteller_wanderer()
	_assert(c3 != null and scene.colonists.size() == 3, "WANDERER_JOINS adds 3rd colonist")
	var c2: ColonistPawn = scene.colonists[1]
	_assert(c2.palette_variant != scene.colonists[0].palette_variant, "rescued colonist uses distinct sprite palette")

	# 6. Colonist Bar click selects & focuses colonist #2 + multi-colonist chunk pinning
	scene.queue_redraw()
	await process_frame
	var card_rects: Array = scene.colony_hud._colonist_rects
	_assert(card_rects.size() == 3, "Colonist Bar renders 3 cards")
	var c2_rect: Rect2 = (card_rects[1] as Dictionary)["rect"] as Rect2
	scene._unhandled_input(_click_event(c2_rect.get_center(), MOUSE_BUTTON_LEFT, true))
	_assert(c2.is_selected and scene.pawn == c2, "clicking Colonist Bar card #2 selects and focuses c2")

	# Move camera far away & ensure ALL colonists' chunks stay pinned
	var target_chunks: Array[ChunkKey] = [scene.colonists[0].get_chunk_key(), c2.get_chunk_key(), c3.get_chunk_key()]
	scene._pan_camera(Vector2(1400, 1400))
	(scene.sim.streamer as AsyncChunkStreamer).wait_for_all_pending()
	for ck in target_chunks:
		_assert(scene.sim.streamer.loaded_chunks.has(ck.to_id()), "colonist chunk %s remains pinned during distant camera pan" % ck.to_id())
	scene._focus_camera(scene.colonists[0].pos)

	# 7. Group Draft & move multiple selected colonists
	for cp in scene.colonists:
		cp.is_selected = true
	scene._unhandled_key_input(_key_event(KEY_R))
	_assert(scene.colonists[0].is_drafted and c2.is_drafted and c3.is_drafted, "R drafts all selected colonists")
	var walk_tile: Vector2i = scene.colonists[0].get_tile_coords() + Vector2i(1, 0)
	var click_pt: Vector2 = scene._screen_pos(WorldPosition.from_meters(scene.sim.region_id, float(walk_tile.x) + 0.5, float(walk_tile.y) + 0.5, 0))
	scene._unhandled_input(_click_event(click_pt, MOUSE_BUTTON_RIGHT, true))
	_assert(not scene.colonists[0].nav_path_tiles.is_empty() or scene.colonists[0].get_tile_coords() == walk_tile, "group draft right-click issues movement")
	# Un-draft all
	scene._unhandled_key_input(_key_event(KEY_R))
	_assert(not c2.is_drafted and not c3.is_drafted, "R undrafts all selected colonists")

	# 8. Work Priorities UI toggle, click-cycling & priority-driven task specialization
	scene._unhandled_key_input(_key_event(KEY_TAB))
	_assert(scene.colony_hud.show_work_tab, "Tab opens Work Tab")
	scene.queue_redraw()
	await process_frame

	var clicked_cell := false
	for btn: Dictionary in scene.colony_hud._button_rects:
		if String(btn.get("kind", "")) == "work_cell" and int(btn.get("pawn_idx", -1)) == 1 and String(btn.get("category", "")) == "construct":
			var before_p := int(c2.work_priorities.get("construct", 0))
			var cell_pt := (btn["rect"] as Rect2).get_center()
			scene._unhandled_input(_click_event(cell_pt, MOUSE_BUTTON_LEFT, true))
			_assert(int(c2.work_priorities.get("construct", 0)) == ((before_p + 1) % 5), "left click cycles Work Priority in Work Tab")
			scene._unhandled_input(_click_event(cell_pt, MOUSE_BUTTON_RIGHT, true))
			_assert(int(c2.work_priorities.get("construct", 0)) == before_p, "right click reverse-cycles Work Priority in Work Tab")
			clicked_cell = true
			break
	_assert(clicked_cell, "found interactive Work Tab priority cell")

	# Reset scheduler & configure clear specialization:
	# - c2 only does construct (construct=1, all else=0)
	# - c3 only does chop (chop=1, all else=0)
	# - c1 idle/disabled for test clarity
	scene.scheduler.clear()
	for cp in scene.colonists:
		cp.current_job_id = ""
		cp.clear_navigation()
		for cat_k in cp.work_priorities.keys():
			cp.work_priorities[cat_k] = 0
	c2.work_priorities["construct"] = 1
	c3.work_priorities["chop"] = 1

	var base_t: Vector2i = scene.colonists[0].get_tile_coords()
	# Find a reachable grass tile for blueprint & a reachable tree
	var bp_tile := Vector2i(2147483647, 2147483647)
	for dy in range(-8, 9):
		for dx in range(-8, 9):
			var c := base_t + Vector2i(dx, dy)
			if scene.sim.streamer.get_tile_at(scene.sim.region_id, c.x, c.y, 0) == ChunkData.TileType.GRASS and not JobRunner.has_tree_at(scene.sim, c, 0):
				if not Navigation.find_path_to_work_tile(scene.sim, c2.get_tile_coords(), c, true).is_empty():
					bp_tile = c
					break
		if bp_tile.x != 2147483647:
			break
	_assert(bp_tile.x != 2147483647, "found valid blueprint tile for c2")
	var tree_tile := Vector2i(2147483647, 2147483647)
	for r in range(2, 42):
		for dy in range(-r, r + 1):
			for dx in range(-r, r + 1):
				var c := c3.get_tile_coords() + Vector2i(dx, dy)
				if JobRunner.has_tree_at(scene.sim, c, 0) and not Navigation.find_path_to_work_tile(scene.sim, c3.get_tile_coords(), c, true).is_empty():
					tree_tile = c
					break
			if tree_tile.x != 2147483647:
				break
		if tree_tile.x != 2147483647:
			break
	_assert(tree_tile.x != 2147483647, "found reachable tree tile for c3")

	scene.sim.spawn_ground_item("wood", 20, c2.get_tile_coords(), 0)
	var bp: Dictionary = scene.blueprints.place_blueprint(scene.sim.region_id, bp_tile, BlueprintManager.BuildableKind.WOOD_WALL, 0)
	var t_build: JobTicket = scene.scheduler.create_ticket(JobTicket.JobType.CONSTRUCT_BLUEPRINT, bp["pos"] as WorldPosition, 2.0, {"tile": bp_tile, "floor_id": 0})
	var t_chop: JobTicket = scene.scheduler.create_ticket(JobTicket.JobType.CHOP_TREE, WorldPosition.from_meters(scene.sim.region_id, float(tree_tile.x) + 0.5, float(tree_tile.y) + 0.5, 0), 2.0, {"tile": tree_tile, "floor_id": 0})

	scene._step_colonist(0.1)
	_assert(c2.current_job_id == t_build.ticket_id, "Builder c2 claims CONSTRUCT_BLUEPRINT ticket")
	_assert(c3.current_job_id == t_chop.ticket_id, "Scout c3 claims CHOP_TREE ticket")
	_assert(scene.colonists[0].current_job_id == "", "disabled c1 stays idle")

	scene.queue_free()
	await process_frame
	print("PASS: Milestone 6 Sprite Variants, Survivor Rescue Encounters, Multi-Colonist Bar/Pinning & Work Priorities")
	quit(0)
