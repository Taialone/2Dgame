extends SceneTree

const MapScript := preload("res://scripts/world/world_m3_map.gd")
const JobRunner := preload("res://src/colony/jobs/colony_job_runner.gd")


func _fail(msg: String) -> void:
	push_error("CRAFTING TEST FAILED: " + msg)
	quit(1)


func _assert(cond: bool, msg: String) -> void:
	if not cond:
		_fail(msg)


func _find_clear_patch(sim: WorldSimulation, origin: Vector2i, size: Vector2i) -> Vector2i:
	for dy in range(-18, 22):
		for dx in range(-18, 22):
			var base: Vector2i = origin + Vector2i(dx, dy)
			var ok: bool = true
			for py in range(-1, size.y + 1):
				for px in range(-1, size.x + 1):
					var c: Vector2i = base + Vector2i(px, py)
					var t: int = sim.streamer.get_tile_at(sim.region_id, c.x, c.y, 0)
					if t != ChunkData.TileType.GRASS or JobRunner.has_tree_at(sim, c, 0):
						ok = false
						break
				if not ok:
					break
			if ok:
				return base
	return origin + Vector2i(3, 3)


func _step_world(scene: Node2D, steps: int, dt: float = 0.1) -> void:
	for _i in steps:
		scene._step_colonist(dt)
		scene.sim.player_pos = scene.pawn.pos


func _init() -> void:
	var scene: Node2D = MapScript.new()
	get_root().add_child(scene)
	await process_frame

	var sim: WorldSimulation = scene.sim
	var origin: Vector2i = scene.pawn.get_tile_coords()
	var patch: Vector2i = _find_clear_patch(sim, origin, Vector2i(6, 6))
	var wb_tile: Vector2i = patch + Vector2i(2, 2)
	var stock_tile: Vector2i = patch + Vector2i(0, 2)

	# Place colonist nearby with full needs so needs don't interrupt crafting tests
	scene.pawn.pos = WorldPosition.from_meters(sim.region_id, float(patch.x) + 1.5, float(patch.y) + 2.5, 0)
	scene.pawn.hunger = 95.0
	scene.pawn.rest = 95.0

	# Place a built Workbench
	sim.streamer.set_placed_structure(sim.region_id, wb_tile.x, wb_tile.y, 0, {
		"id": "workbench",
		"label": "Workbench",
		"tile_x": wb_tile.x,
		"tile_y": wb_tile.y,
		"floor_id": 0,
		"blocks_movement": true,
		"cost": {"wood": 10, "scrap": 5},
	})
	var ck: ChunkKey = WorldPosition.from_meters(sim.region_id, float(wb_tile.x) + 0.5, float(wb_tile.y) + 0.5, 0).to_chunk_key()
	ChunkColliderBuilder.rebuild_chunk_collider_and_nav(sim, ck, scene.physics_root, scene.chunk_bodies)

	# Paint a Stockpile Zone and spawn 10 raw Food + 4 Wood
	scene.zones.paint_rect(stock_tile, stock_tile + Vector2i(1, 1), ZoneManager.ZoneType.STOCKPILE, 0)
	sim.spawn_ground_item("food", 10, stock_tile, 0)
	sim.spawn_ground_item("wood", 4, stock_tile + Vector2i(1, 0), 0)
	var before_cook: Dictionary = sim.get_colony_resource_ledger(scene.zones).get("total", {}) as Dictionary
	var food_before: int = int(before_cook.get("food", 0))

	# 1. Add "Maintain 10 Meals" bill on the workbench
	var cook_bill: Dictionary = scene.bills.add_bill("cook_meal", wb_tile, 0, ProductionBillManager.BillMode.MAINTAIN_COUNT, 10)
	_assert(not cook_bill.is_empty(), "Should create cook_meal bill")

	# Step until colonist cooks 10 meals (5 cycles * 2 meals = 10 meals)
	for _s in range(450):
		_step_world(scene, 1, 0.1)
		scene.pawn.hunger = 95.0
		scene.pawn.rest = 95.0
		var ledger: Dictionary = sim.get_colony_resource_ledger(scene.zones).get("total", {}) as Dictionary
		if int(ledger.get("meal", 0)) >= 10:
			break

	var total_after_cook: Dictionary = sim.get_colony_resource_ledger(scene.zones).get("total", {}) as Dictionary
	_assert(int(total_after_cook.get("meal", 0)) == 10, "Maintain 10 bill should produce 10 meals, got %d" % int(total_after_cook.get("meal", 0)))
	_assert(int(total_after_cook.get("food", 0)) == food_before - 5, "Cooking 5 cycles should consume 5 raw food (%d -> %d), got %d" % [food_before, food_before - 5, int(total_after_cook.get("food", 0))])
	_assert(not scene.bills.is_bill_active(cook_bill, sim, scene.zones), "Maintain 10 bill should pause automatically when meals == 10")

	# 2. Drop meals from 10 to 9 -> bill must reactivate and cook back up (>= 10)
	var meal_id: String = ""
	for iid: String in sim.streamer.ground_items.keys():
		var item: Dictionary = sim.streamer.ground_items[iid] as Dictionary
		if String(item.get("item_type", "")) == "meal":
			meal_id = iid
			break
	_assert(meal_id != "", "Should find spawned meal item on ground")
	sim.consume_ground_item(meal_id, 1)
	_assert(scene.bills.is_bill_active(cook_bill, sim, scene.zones), "Maintain 10 bill should reactivate when meals drop to 9")

	for _s in range(150):
		_step_world(scene, 1, 0.1)
		scene.pawn.hunger = 95.0
		scene.pawn.rest = 95.0
		var ledger2: Dictionary = sim.get_colony_resource_ledger(scene.zones).get("total", {}) as Dictionary
		if int(ledger2.get("meal", 0)) >= 10:
			break

	var total_after_refill: Dictionary = sim.get_colony_resource_ledger(scene.zones).get("total", {}) as Dictionary
	_assert(int(total_after_refill.get("meal", 0)) >= 10, "Cook should replenish meals back to >= 10, got %d" % int(total_after_refill.get("meal", 0)))

	# 3. Test DO_X_TIMES bill (Craft 1 Medkit)
	var med_bill: Dictionary = scene.bills.add_bill("craft_medkit", wb_tile, 0, ProductionBillManager.BillMode.DO_X_TIMES, 1)
	var med_bid: String = String(med_bill.get("bill_id", ""))
	for _s in range(250):
		_step_world(scene, 1, 0.1)
		scene.pawn.hunger = 95.0
		scene.pawn.rest = 95.0
		if scene.bills.get_bill(med_bid).is_empty():
			break
	var total_after_med: Dictionary = sim.get_colony_resource_ledger(scene.zones).get("total", {}) as Dictionary
	_assert(int(total_after_med.get("medkit", 0)) == 1, "Do 1x bill should craft 1 medkit, got %d" % int(total_after_med.get("medkit", 0)))
	_assert(scene.bills.get_bill(med_bid).is_empty(), "Completed Do 1x bill should be removed")

	# 4. Test ColonistNeeds eating a cooked meal
	scene.pawn.hunger = 25.0
	scene.pawn.morale = 60.0
	for _s in range(120):
		_step_world(scene, 1, 0.1)
		if scene.pawn.hunger >= 70.0:
			break
	_assert(scene.pawn.hunger >= 70.0, "Hungry colonist should eat cooked meal and restore hunger >= 70, got %.1f" % scene.pawn.hunger)
	_assert(scene.pawn.morale >= 68.0, "Eating cooked meal should boost morale, got %.1f" % scene.pawn.morale)

	# 5. Test ProductionBillManager serialization round-trip
	var saved: Dictionary = scene.bills.to_dict()
	var restored: ProductionBillManager = ProductionBillManager.new()
	restored.from_dict(saved)
	_assert(restored.bills.size() == scene.bills.bills.size(), "Bill serialization should preserve bill count")
	_assert(String(restored.bills[0].get("recipe_id", "")) == "cook_meal", "Restored bill should preserve recipe_id")

	print("COLONY CRAFTING TEST PASSED: Maintain 10 meals, replenish from 9, Do-X medkit, meal nutrition & bill serialization verified.")
	quit(0)
