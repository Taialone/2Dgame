extends SceneTree

const MapScene = preload("res://scenes/world_m3_map.tscn")
const Navigation = preload("res://src/colony/pawn/colony_navigation.gd")
var failures := 0


func _initialize() -> void:
	call_deferred("run")


func check(ok: bool, message: String) -> void:
	if not ok:
		failures += 1
		push_error(message)


func point(scene: Node2D, tile: Vector2i) -> Vector2:
	return scene._screen_pos(WorldPosition.new(scene.sim.region_id, tile.x * 1000 + 500, tile.y * 1000 + 500))


func click(scene: Node2D, at: Vector2, button: MouseButton, pressed: bool, additive: bool = false) -> void:
	var event := InputEventMouseButton.new()
	event.position = at
	event.button_index = button
	event.pressed = pressed
	event.shift_pressed = additive
	scene._unhandled_input(event)


func reset(scene: Node2D) -> void:
	scene._load_world_mode(false)
	scene.set_process(false)
	scene.tactical_paused = true
	scene.zombie_mgr.zombies.clear()
	scene.sim.streamer.ground_items.clear()
	for y in range(12, 29):
		for x in range(12, 32):
			scene.sim.streamer.set_tile_override(scene.sim.region_id, x, y, 0, ChunkData.TileType.GRASS)
			scene.sim.streamer.mark_tree_cleared(scene.sim.region_id, x, y, 0)
	scene.pawn.pos = WorldPosition.from_meters(scene.sim.region_id, 18.5, 20.5)
	scene.sim.player_pos = scene.pawn.pos
	scene._focus_camera(scene.pawn.pos)


func wall_plan(scene: Node2D, tile: Vector2i) -> Dictionary:
	var bp: Dictionary = scene.blueprints.place_blueprint(scene.sim.region_id, tile, BlueprintManager.BuildableKind.WOOD_WALL)
	scene.scheduler.create_ticket(JobTicket.JobType.CONSTRUCT_BLUEPRINT, bp["pos"])
	return bp


func enclose(scene: Node2D, tile: Vector2i) -> void:
	for dir: Vector2i in [Vector2i.UP, Vector2i.DOWN, Vector2i.LEFT, Vector2i.RIGHT]:
		var t := tile + dir
		scene.sim.streamer.set_tile_override(scene.sim.region_id, t.x, t.y, 0, ChunkData.TileType.WALL)


func step(scene: Node2D, count: int) -> void:
	for i in count:
		scene._step_colonist(0.1)


func run() -> void:
	root.size = Vector2i(1440, 900)
	var scene := MapScene.instantiate() as Node2D
	scene.initial_position = WorldPosition.from_meters("vietnam", 1005.5, 1275.5)
	root.add_child(scene)
	reset(scene)

	# Construction must choose reachable wood, even when an inaccessible stockpile is closer.
	var trapped := Vector2i(21, 20)
	enclose(scene, trapped)
	scene.zones.paint_rect(trapped, trapped, ZoneManager.ZoneType.STOCKPILE)
	scene.sim.spawn_ground_item("wood", 10, trapped)
	scene.sim.spawn_ground_item("wood", 10, Vector2i(15, 20))
	var target := Vector2i(18, 23)
	wall_plan(scene, target)
	step(scene, 180)
	check(scene.sim.streamer.get_tile_at(scene.sim.region_id, target.x, target.y, 0) == ChunkData.TileType.WALL, "Build uses reachable wood instead of retrying inaccessible stockpile forever")

	# An inaccessible, higher-ranked blueprint must not starve useful work.
	reset(scene)
	trapped = Vector2i(20, 20)
	for y in range(18, 23):
		for x in range(18, 23):
			if x == 18 or x == 22 or y == 18 or y == 22:
				scene.sim.streamer.set_tile_override(scene.sim.region_id, x, y, 0, ChunkData.TileType.WALL)
	scene.pawn.pos = WorldPosition.from_meters(scene.sim.region_id, 16.5, 20.5)
	scene.sim.spawn_ground_item("wood", 20, Vector2i(15, 20))
	wall_plan(scene, trapped)
	target = Vector2i(16, 26)
	wall_plan(scene, target)
	step(scene, 220)
	check(scene.sim.streamer.get_tile_at(scene.sim.region_id, target.x, target.y, 0) == ChunkData.TileType.WALL, "Unreachable blueprint does not starve reachable construction")

	# Movement retains its destination and reroutes after the world changes.
	reset(scene)
	scene.pawn.is_drafted = true
	target = Vector2i(25, 20)
	check(scene._order_move(target), "Initial movement path exists")
	scene.sim.streamer.set_tile_override(scene.sim.region_id, 21, 20, 0, ChunkData.TileType.WALL)
	step(scene, 100)
	check(scene.pawn.get_tile_coords() == target, "Move order reroutes around a newly built wall")

	reset(scene)
	await process_frame
	scene.placement = "bp_wood_wall"
	scene.colony_hud.selected_tool_id = scene.placement
	click(scene, point(scene, Vector2i(22, 20)), MOUSE_BUTTON_RIGHT, true)
	check(scene.placement == "" and scene.pawn.nav_path_tiles.is_empty(), "Right-click exits build mode without moving colonists")

	# A HUD panel is not world space, including its non-button background.
	scene.placement = "bp_wood_wall"
	scene.colony_hud.selected_tool_id = scene.placement
	click(scene, Vector2(40, 230), MOUSE_BUTTON_LEFT, true)
	click(scene, Vector2(40, 230), MOUSE_BUTTON_LEFT, false)
	check(scene.blueprints.blueprints.is_empty(), "HUD clicks never place hidden blueprints")

	reset(scene)
	var second := scene.recruit_survivor({"entity_id": "controls_second", "display_name": "Mai"}, Vector2i(18, 23)) as ColonistPawn
	scene.zombie_mgr.zombies.clear()
	await process_frame
	click(scene, scene._screen_pos(second.pos) - Vector2(0, 40), MOUSE_BUTTON_LEFT, true, true)
	click(scene, scene._screen_pos(second.pos) - Vector2(0, 40), MOUSE_BUTTON_LEFT, false, true)
	check(scene.colonists[0].is_selected and second.is_selected, "Shift-click adds a colonist to selection")
	for p: ColonistPawn in scene.colonists:
		p.is_selected = true
	click(scene, point(scene, Vector2i(25, 23)), MOUSE_BUTTON_RIGHT, true)
	check(not scene.colonists[0].nav_path_tiles.is_empty() and not second.nav_path_tiles.is_empty(), "Undrafted group move orders move every selected colonist")
	check(scene.colonists[0].nav_path_tiles.back() != second.nav_path_tiles.back(), "Group members receive distinct destinations")

	# A wall must not materialize around the worker or another colonist.
	reset(scene)
	target = scene.pawn.get_tile_coords()
	var bp := wall_plan(scene, target)
	BlueprintManager.deliver_material(bp, "wood", 5)
	var before: WorldPosition = scene.pawn.pos.duplicate_pos()
	step(scene, 1)
	check(scene.pawn.pos.distance_meters_to(before) <= 0.166, "Builder walks off the construction tile instead of teleporting")
	step(scene, 50)
	check(scene.sim.streamer.get_tile_at(scene.sim.region_id, target.x, target.y, 0) == ChunkData.TileType.WALL, "Builder completes wall after walking clear")
	check(scene.sim._can_stand_at(scene.pawn.pos.east_mm, scene.pawn.pos.north_mm, 0), "Completed wall does not overlap builder")

	reset(scene)
	target = Vector2i(19, 20)
	second = scene.recruit_survivor({"entity_id": "controls_occupant", "display_name": "Mai"}, target) as ColonistPawn
	second.is_drafted = true
	scene.zombie_mgr.zombies.clear()
	bp = wall_plan(scene, target)
	BlueprintManager.deliver_material(bp, "wood", 5)
	step(scene, 40)
	check(scene.blueprints.has_blueprint_at(scene.sim.region_id, target), "Construction waits for an occupied tile")
	check(String(bp.get("waiting_reason", "")).contains("colonist"), "Occupied construction explains its blocked status")
	second.pos = WorldPosition.from_meters(scene.sim.region_id, 23.5, 23.5)
	step(scene, 80)
	check(not scene.blueprints.has_blueprint_at(scene.sim.region_id, target), "Construction resumes when occupant leaves")

	# Cancellation refunds delivered materials exactly once.
	reset(scene)
	target = Vector2i(22, 20)
	bp = wall_plan(scene, target)
	BlueprintManager.deliver_material(bp, "wood", 3)
	scene.placement = "cancel"
	click(scene, point(scene, target), MOUSE_BUTTON_LEFT, true)
	click(scene, point(scene, target), MOUSE_BUTTON_LEFT, false)
	var refunded := 0
	for item: Dictionary in scene.sim.streamer.ground_items.values():
		if item["item_type"] == "wood":
			refunded += int(item["count"])
	check(refunded == 3 and scene.scheduler.get_tickets_at_tile(target).is_empty(), "Cancel refunds delivered wood and removes work")
	check(not scene.blueprints.cancel_blueprint(scene.sim, target), "Repeated cancellation cannot duplicate materials")

	# Drag endpoints stay in world tiles when camera moves during a gesture.
	reset(scene)
	scene.placement = "bp_wood_wall"
	click(scene, point(scene, Vector2i(20, 20)), MOUSE_BUTTON_LEFT, true)
	scene._pan_camera(Vector2(2, 0))
	click(scene, point(scene, Vector2i(24, 22)), MOUSE_BUTTON_LEFT, false)
	check(scene.blueprints.blueprints.size() == 5, "Wall drag remains one straight five-tile line after camera pan")
	check(scene.blueprints.has_blueprint_at(scene.sim.region_id, Vector2i(20, 20)) and scene.blueprints.has_blueprint_at(scene.sim.region_id, Vector2i(24, 20)), "Wall drag retains original world anchor")
	check(ColonyInputController.get_build_tiles(Vector2i(20, 20), Vector2i(22, 22), BlueprintManager.BuildableKind.WOOD_FLOOR).size() == 9, "Floors still paint rectangular areas")
	check(ColonyInputController.get_build_tiles(Vector2i(20, 20), Vector2i(22, 22), BlueprintManager.BuildableKind.BED).size() == 1, "Furniture places only one item per gesture")

	reset(scene)
	target = Vector2i(22, 20)
	scene.sim.streamer.set_tile_override(scene.sim.region_id, target.x, target.y, 0, ChunkData.TileType.WATER)
	check(scene.blueprints.get_placement_error(scene.sim, target, BlueprintManager.BuildableKind.WOOD_WALL) != "", "Placement preview rejects water")
	scene.placement = "bp_wood_wall"
	click(scene, point(scene, target), MOUSE_BUTTON_LEFT, true)
	click(scene, point(scene, target), MOUSE_BUTTON_LEFT, false)
	check(scene.blueprints.blueprints.is_empty(), "Rejected placement creates no blueprint")
	scene.sim.streamer.set_tile_override(scene.sim.region_id, target.x, target.y, 0, ChunkData.TileType.WALL)
	check(scene.blueprints.get_placement_error(scene.sim, target, BlueprintManager.BuildableKind.WOOD_DOOR) == "", "Doors can replace existing walls")

	# Diagonal paths cannot cut through a sealed corner.
	reset(scene)
	scene.sim.streamer.set_tile_override(scene.sim.region_id, 19, 20, 0, ChunkData.TileType.WALL)
	scene.sim.streamer.set_tile_override(scene.sim.region_id, 18, 21, 0, ChunkData.TileType.WALL)
	var path := Navigation.find_path(scene.sim, Vector2i(18, 20), Vector2i(19, 21))
	check(path.size() > 2, "Diagonal routing goes around blocked corners")
	scene.pawn.is_drafted = true
	check(scene._order_move(Vector2i(19, 21)), "Corner detour has a valid route")
	step(scene, 80)
	check(scene.pawn.get_tile_coords() == Vector2i(19, 21), "Colonist completes corner detour without collision stalls")

	reset(scene)
	second = scene.recruit_survivor({"entity_id": "controls_owner", "display_name": "Mai"}, Vector2i(18, 23)) as ColonistPawn
	wall_plan(scene, Vector2i(22, 20))
	var ticket: JobTicket = scene.scheduler.tickets[0]
	check(scene.scheduler.force_assign_ticket(scene.colonists[0], ticket), "First colonist reserves priority work")
	check(not scene.scheduler.force_assign_ticket(second, ticket) and ticket.assigned_pawn_id == scene.colonists[0].pawn_id, "Priority orders cannot steal another colonist's active work")

	scene.free()
	print("Colony controls ", "PASS" if failures == 0 else "FAIL", " (", failures, " failures)")
	quit(0 if failures == 0 else 1)
