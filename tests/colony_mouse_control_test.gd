extends SceneTree
const MapScript = preload("res://scripts/world/world_m3_map.gd")
const Controls = preload("res://src/colony/ui/colony_input_controller.gd")
const Stepper = preload("res://src/colony/pawn/colonist_sim_stepper.gd")
var failures := 0


func _initialize() -> void:
	call_deferred("run_tests")


func check(ok: bool, message: String) -> void:
	if not ok:
		failures += 1
		push_error("MOUSE CONTROL FAIL: " + message)


func at(scene: Node2D, tile: Vector2i) -> WorldPosition:
	return WorldPosition.from_meters(scene.sim.region_id, tile.x + 0.5, tile.y + 0.5, 0)


func count_at(scene: Node2D, tile: Vector2i, kind: String) -> int:
	var count := 0
	for item in scene.sim.get_ground_items_at_tile(tile, 0):
		if item.get("item_type") == kind:
			count += int(item["count"])
	return count


func right_click(scene: Node2D, tile: Vector2i) -> void:
	var event := InputEventMouseButton.new()
	event.button_index = MOUSE_BUTTON_RIGHT
	event.pressed = true
	event.position = scene._screen_pos(at(scene, tile))
	Controls.handle_mouse_input(scene, event)


func run_tests() -> void:
	create_timer(40).timeout.connect(func(): push_error("Mouse control test timed out"); quit(1))
	root.size = Vector2i(1440, 900)
	var scene := MapScript.new()
	root.add_child(scene)
	await process_frame
	scene._load_world_mode(false)
	await process_frame
	scene.set_process(false)
	scene.leader_dialog.hide()
	scene.exploration.enabled = false
	scene.zombie_mgr.zombies.clear()
	scene.zones.clear()
	scene.scheduler.clear()
	scene.sim.streamer.ground_items.clear()
	var leader: ColonistPawn = scene.pawn
	leader.pos = at(scene, Vector2i(-2, 9))
	leader.hunger = 95
	leader.rest = 95
	var worker: ColonistPawn = scene.recruit_survivor({"entity_id": "mouse_worker", "display_name": "Mai"}, Vector2i(0, 9))
	check(worker != null, "fixture recruits coworker")
	worker.is_selected = false
	leader.is_selected = true
	scene._focus_camera(at(scene, Vector2i(-1, 9)))
	check(not scene.commander_mode and not leader.is_drafted, "starts in colony management")
	right_click(scene, Vector2i(-3, 8))
	check(leader.player_controlled and not scene.commander_mode and not leader.is_drafted, "right-click leader movement takes mouse control in Management Mode without draft")
	for i in 35:
		scene._step_colonist(0.1)
	check(leader.get_tile_coords() == Vector2i(-3, 8), "leader reaches clicked destination")
	var start := leader.pos.duplicate_pos()
	scene.zones.paint_rect(Vector2i(0, 10), Vector2i(0, 10), ZoneManager.ZoneType.STOCKPILE, 0)
	scene.sim.spawn_ground_item("wood", 10, leader.get_tile_coords(), 0)
	ColonyJobRunner.queue_missing_haul_jobs(scene.sim, scene.zones, scene.scheduler)
	for i in 120:
		scene._step_colonist(0.1)
	check(leader.pos.distance_meters_to(start) < 0.001 and leader.current_job_id == "", "leader waits for player after reaching destination")
	check(count_at(scene, Vector2i(0, 10), "wood") == 10, "coworker autonomously hauls while leader waits")

	# A contextual mouse order works without a separate Draft toggle.
	scene.sim.spawn_ground_item("wood", 7, leader.get_tile_coords(), 0)
	right_click(scene, leader.get_tile_coords())
	scene._validate_commander_mode()
	check(leader.player_controlled and leader.current_job_id != "", "right-click work keeps mouse control")
	Stepper.step_single_colonist(scene, leader, 0.01)
	check(leader.carrying_count == 7, "chosen job picks up real cargo")
	var free_reserved: int = scene.zones.get_tile_capacity_free(Vector2i(0, 10), scene.sim, 0)
	var drop_tile := leader.get_tile_coords()
	right_click(scene, Vector2i(-1, 8))
	check(leader.current_job_id == "" and leader.carrying_count == 0, "new move safely interrupts work")
	check(scene.zones.get_tile_capacity_free(Vector2i(0, 10), scene.sim, 0) == free_reserved + 7, "interruption frees stockpile space")
	check(count_at(scene, drop_tile, "wood") == 7, "interrupted cargo remains in world")
	for i in 45:
		Stepper.step_single_colonist(scene, leader, 0.1)
	check(leader.get_tile_coords() == Vector2i(-1, 8), "replacement order reaches destination")
	var zombie := {"pos": at(scene, Vector2i(0, 8)), "hp": 30, "variant": 0, "facing": Vector2.LEFT}
	scene.zombie_mgr.zombies.append(zombie)
	right_click(scene, Vector2i(0, 8))
	check(leader.is_drafted and leader.attack_target == zombie, "right-click zombie orders attack without prior draft")
	leader.attack_cooldown_sec = 0.0
	Stepper.step_single_colonist(scene, leader, 0.1)
	check(int(zombie["hp"]) < 30, "mouse attack inflicts damage")
	scene.zombie_mgr.zombies.clear()
	right_click(scene, Vector2i(-2, 8))
	check(not leader.is_drafted and leader.attack_target.is_empty(), "ordinary leader order leaves attack stance")
	scene.tactical_paused = true
	scene.window_focused = true
	scene.mouse_in_window = false
	var paused_pos := leader.pos.duplicate_pos()
	var camera_before: WorldPosition = scene.camera_focus_world_pos.duplicate_pos()
	Input.action_press("ui_right")
	scene._process(0.1)
	Input.action_release("ui_right")
	check(scene.camera_focus_world_pos.distance_meters_to(camera_before) > 0.01, "camera pans independently while controlling leader")
	check(leader.pos.distance_meters_to(paused_pos) < 0.001, "tactical pause holds leader despite queued mouse order")
	scene.tactical_paused = false

	worker.hunger = 15
	worker.rest = 90
	scene.sim.spawn_ground_item("meal", 1, worker.get_tile_coords(), 0)
	Stepper.step_single_colonist(scene, worker, 0.1)
	check(worker.hunger > 50, "coworker still eats automatically")
	worker.rest = 10
	Stepper.step_single_colonist(scene, worker, 0.1)
	check(worker.state == ColonistPawn.State.SLEEPING, "coworker still satisfies sleep needs")
	Controls.toggle_commander_mode(scene)
	check(scene.commander_mode and leader.player_controlled, "L enters Direct Control mode")
	Controls.toggle_commander_mode(scene)
	check(not scene.commander_mode and not leader.player_controlled and not leader.is_drafted, "L again exits Direct Control and returns leader to autonomous colony work")
	for i in 100:
		Stepper.step_single_colonist(scene, leader, 0.1)
	check(count_at(scene, Vector2i(0, 10), "wood") == 17, "released leader resumes automatic hauling")
	if DisplayServer.get_name() != "headless":
		Controls.toggle_commander_mode(scene)
		scene._focus_camera(at(scene, Vector2i(-1, 9)))
		scene.zoom_level = 2.0
		scene._invalidate_terrain_cache()
		scene.queue_redraw()
		await process_frame
		await RenderingServer.frame_post_draw
		check(root.get_texture().get_image().save_png("res://previews/colony-mouse-control.png") == OK, "OpenGL preview saved")
	scene.queue_free()
	await process_frame
	print("MOUSE COLONY CONTROL: %s (%d failures)" % ["PASS" if failures == 0 else "FAIL", failures])
	quit(0 if failures == 0 else 1)
