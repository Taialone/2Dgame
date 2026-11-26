extends SceneTree
## Automated verification for the complete wood & storage loop:
## Chop Tree -> Wood Drop -> Haul to Stockpile -> Storage Limits & Info -> Population Control.

const WorldM3Map = preload("res://scripts/world/world_m3_map.gd")
const JobScanner = preload("res://src/colony/jobs/colony_job_scanner.gd")
const JobRunner = preload("res://src/colony/jobs/colony_job_runner.gd")

var _failed := 0


func _fail(msg: String) -> void:
	_failed += 1
	push_error("TEST FAILED: " + msg)


func _assert(cond: bool, msg: String) -> void:
	if not cond:
		_fail(msg)
	else:
		print("  ✓ " + msg)


func _step_world(scene: Node2D, steps: int, dt: float = 0.1) -> void:
	for _i in steps:
		scene._step_colonist(dt)
		scene.sim.player_pos = scene.pawn.pos
		scene.active_indoor_building = scene._get_active_indoor_room_or_building()


func _find_nearby_tree(sim: WorldSimulation, origin: Vector2i) -> Vector2i:
	for r in range(1, 24):
		for dy in range(-r, r + 1):
			for dx in range(-r, r + 1):
				var c := origin + Vector2i(dx, dy)
				if JobScanner.has_tree_at(sim, c, 0):
					return c
	return Vector2i(2147483647, 2147483647)


func _init() -> void:
	call_deferred("_run")


func _run() -> void:
	print("--- BEGIN COLONY WOOD & STORAGE CYCLE TEST ---")

	var packed := load("res://scenes/world_m3_map.tscn") as PackedScene
	var scene := packed.instantiate() as Node2D
	root.add_child(scene)
	await process_frame
	scene._load_world_mode(false)
	await process_frame

	var origin: Vector2i = scene.pawn.get_tile_coords()

	# -------------------------------------------------------------
	# 1. VERIFY NO PRE-SET STARTER ZONES & TEST PLAYER STOCKPILE CAPACITIES
	# -------------------------------------------------------------
	print("\n[Step 1: Blank Starter Zones & Player-Placed Stockpile Capacities]")
	_assert(scene.zones.get_tiles_of_type(ZoneManager.ZoneType.STOCKPILE, 0).is_empty(), "New game starts without pre-set Stockpile zone")
	_assert(scene.zones.get_tiles_of_type(ZoneManager.ZoneType.HOME, 0).is_empty(), "New game starts without pre-set Home zone")
	scene.zones.paint_rect(origin + Vector2i(2, 0), origin + Vector2i(3, 1), ZoneManager.ZoneType.STOCKPILE, 0)
	var stock_tiles: Array[Vector2i] = scene.zones.get_tiles_of_type(ZoneManager.ZoneType.STOCKPILE, 0)
	_assert(stock_tiles.size() >= 4, "Player can paint 2x2 Stockpile zone (at least 4 tiles)")

	var cap_info: Dictionary = scene.zones.get_stockpile_capacity(scene.sim, 0)
	_assert(int(cap_info["capacity"]) >= 100, "Starter stockpile has capacity of at least 100 units (4 tiles x 25)")
	_assert(ColonistPawn.MAX_CARRY_CAPACITY == 25, "NPC carry capacity is defined as 25 units")
	_assert(ZoneManager.TILE_CAPACITY == 25, "Stockpile tile capacity is 25 units/tile")
	_assert(ZoneManager.CRATE_CAPACITY == 50, "Storage crate capacity is 50 units")

	# Save and reload doesn't duplicate
	var saved_dict: Dictionary = scene.sim.save_state_dict(scene.zones)
	var zones_copy := ZoneManager.new()
	zones_copy.from_dict(saved_dict.get("zones", {}))
	_assert(zones_copy.get_tiles_of_type(ZoneManager.ZoneType.STOCKPILE, 0).size() == stock_tiles.size(), "Save and reload preserves exact stockpile zones without duplication")

	# -------------------------------------------------------------
	# 2. TEST TREE CHOPPING FROM UI & DESIGNATION (Requirement 1)
	# -------------------------------------------------------------
	print("\n[Step 2: Tree Chopping via UI / Screen Pos & Designation]")
	var tree_tile := _find_nearby_tree(scene.sim, origin)
	_assert(tree_tile.x != 2147483647, "Found nearby tree to chop")

	# Simulate clicking the tree in isometric screen space
	var tree_wpos := WorldPosition.from_meters(scene.sim.region_id, float(tree_tile.x) + 0.5, float(tree_tile.y) + 0.5, 0)
	var tree_scr: Vector2 = scene._screen_pos(tree_wpos)
	var found_trees := JobScanner.find_trees_near_screen_pos(scene, tree_scr - Vector2(0.0, 30.0), 0)
	_assert(found_trees.has(tree_tile), "find_trees_near_screen_pos detects tree when clicking foliage/trunk")

	var tickets_created := JobRunner.designate_chop_rect(scene.sim, scene.scheduler, tree_tile, tree_tile, 0)
	_assert(tickets_created == 1, "CHOP_TREE ticket created for tree")
	var chop_t: JobTicket = scene.scheduler.get_tickets_at_tile(tree_tile)[0]
	_assert(chop_t != null and chop_t.job_type == JobTicket.JobType.CHOP_TREE, "Job ticket is CHOP_TREE")

	# Step world until tree is chopped
	_step_world(scene, 180, 0.1)
	_assert(scene.sim.streamer.is_tree_cleared(scene.sim.region_id, tree_tile.x, tree_tile.y, 0), "Tree is marked cleared in ChunkDelta")
	var ground_items_at_tree: Array = scene.sim.get_ground_items_at_tile(tree_tile, 0)
	var stock_wood: int = int(scene.sim.get_colony_resource_ledger(scene.zones)["stockpile"].get("wood", 0))
	_assert(not ground_items_at_tree.is_empty() or scene.pawn.carrying_item_id == "wood" or stock_wood >= 10, "Wood dropped, carried, or delivered to stockpile upon tree chop")

	# Direct 1-click Right-Click on another tree auto-creates CHOP_TREE & assigns colonist immediately
	var tree_tile_2 := _find_nearby_tree(scene.sim, origin)
	if tree_tile_2.x != 2147483647:
		scene.pawn.is_selected = true
		scene.pawn.is_drafted = false
		var rclick := InputEventMouseButton.new()
		rclick.button_index = MOUSE_BUTTON_RIGHT
		rclick.pressed = true
		rclick.position = scene._screen_pos(WorldPosition.from_meters(scene.sim.region_id, float(tree_tile_2.x) + 0.5, float(tree_tile_2.y) + 0.5, 0)) - Vector2(0.0, 24.0)
		scene._unhandled_input(rclick)
		var rc_tickets: Array[JobTicket] = scene.scheduler.get_tickets_at_tile(tree_tile_2)
		_assert(not rc_tickets.is_empty() and rc_tickets[0].job_type == JobTicket.JobType.CHOP_TREE, "Direct right-click on tree auto-creates CHOP_TREE ticket")
		_assert(scene.pawn.current_job_id == rc_tickets[0].ticket_id, "Direct right-click immediately assigns CHOP_TREE to selected colonist")

	# -------------------------------------------------------------
	# 3. TEST HAULING & CARRY CAPACITY (Requirement 3 & 4)
	# -------------------------------------------------------------
	print("\n[Step 3: Autonomous Hauling & Capacity Constraints]")
	# Test stack splitting: spawn large stack of 60 wood far from stockpile
	var far_tile := origin + Vector2i(-5, -5)
	scene.sim.spawn_ground_item("wood", 60, far_tile, 0)
	var queued_haul := JobScanner.queue_missing_haul_jobs(scene.sim, scene.zones, scene.scheduler)
	_assert(queued_haul >= 1, "queue_missing_haul_jobs creates ticket for loose ground wood")

	# Ensure colonist does not carry more than MAX_CARRY_CAPACITY
	_step_world(scene, 80, 0.1)
	if scene.pawn.carrying_item_id == "wood":
		_assert(scene.pawn.carrying_count <= ColonistPawn.MAX_CARRY_CAPACITY, "Colonist carrying load is capped at MAX_CARRY_CAPACITY (25)")

	# -------------------------------------------------------------
	# 4. TEST STORAGE INSPECTION & HUD LEDGER (Requirement 4)
	# -------------------------------------------------------------
	print("\n[Step 4: Inspection Info & Stockpile Resource Ledger]")
	var cur_stock_tiles: Array[Vector2i] = scene.zones.get_tiles_of_type(ZoneManager.ZoneType.STOCKPILE, 0)
	var stock_tile_0: Vector2i = cur_stock_tiles[0] if not cur_stock_tiles.is_empty() else origin
	var tile_info: Dictionary = scene.zones.get_tile_capacity_info(stock_tile_0, scene.sim, 0)
	_assert(int(tile_info["capacity"]) == 25, "Tile capacity is 25")
	_assert(int(tile_info["free"]) >= 0 and int(tile_info["free"]) <= 25, "Tile free space is between 0 and 25")

	var ledger: Dictionary = scene.sim.get_colony_resource_ledger(scene.zones)
	_assert(ledger.has("stockpile") and ledger.has("total") and ledger.has("capacity"), "Colony ledger contains stockpile, total, and capacity")
	_assert(int(ledger["capacity"]) >= 100, "Colony ledger reports total stockpile capacity (>= 100)")

	# Building a storage crate adds 50 capacity
	var crate_tile := origin + Vector2i(0, -3)
	scene.sim.streamer.set_placed_structure(scene.sim.region_id, crate_tile.x, crate_tile.y, 0, {"id": "storage_crate", "rot": 0})
	var updated_cap: Dictionary = scene.zones.get_stockpile_capacity(scene.sim, 0)
	_assert(int(updated_cap["capacity"]) == int(cap_info["capacity"]) + 50, "Adding storage crate increases total colony storage capacity by +50")

	# -------------------------------------------------------------
	# 5. TEST POPULATION CONTROLS & WANDERER CONSENT (Requirement 5)
	# -------------------------------------------------------------
	print("\n[Step 5: Survivor Appearance vs Joining & Event Cooldowns]")
	_assert(scene.colonists.size() == 1, "New game starts with exactly 1 colonist (Alex)")
	_assert(ApocalypseStoryteller.FIRST_EVENT_DELAY_SEC == 180.0, "FIRST_EVENT_DELAY_SEC is 180.0 seconds (3 min sim time)")
	_assert(ApocalypseStoryteller.EVENT_INTERVAL_SEC == 240.0, "EVENT_INTERVAL_SEC is 240.0 seconds (4 min sim time)")

	# Storyteller step wanderer does NOT auto-join without player acceptance
	var wanderer_ev: Dictionary = scene.storyteller.trigger_wanderer_joins(scene.sim, scene.pawn.pos, scene.colonists.size() + 1, true)
	_assert(wanderer_ev.has("wanderer") and not wanderer_ev.has("colonist"), "Wanderer arriving in background arrives as candidate, not auto-colonist")

	var cand: ColonistPawn = wanderer_ev["wanderer"] as ColonistPawn
	scene.pending_wanderers.append(cand)
	_assert(scene.colonists.size() == 1, "Colonist count remains 1 before player acceptance")
	_assert(scene.pending_wanderers.has(cand), "Wanderer is held in pending_wanderers")

	# Player cannot accept wanderer before meeting persuasion conditions
	scene.accept_wanderer(cand)
	_assert(scene.colonists.size() == 1 and scene.pending_wanderers.has(cand), "Persuasion requires meeting renown/item conditions before joining")

	# Grant required renown & item and persuade wanderer
	var req: Dictionary = cand.recruit_requirement
	scene.pawn.renown = maxi(scene.pawn.renown, int(req.get("renown", 0)))
	var req_item: String = String(req.get("item_type", ""))
	var req_cnt: int = int(req.get("item_count", 0))
	if req_item != "" and req_cnt > 0:
		scene.sim.spawn_ground_item(req_item, req_cnt, origin + Vector2i(2, 0), 0)
	scene.accept_wanderer(cand)
	_assert(scene.colonists.size() == 2, "Colonist count increases to 2 upon conditional persuasion")
	_assert(scene.pending_wanderers.is_empty(), "pending_wanderers cleared after persuasion")

	print("\n--- ALL TESTS COMPLETED ---")
	if _failed == 0:
		print("ALL CHECKS PASSED (0 failures)!")
		quit(0)
	else:
		push_error("FAILED with %d error(s)" % _failed)
		quit(1)
