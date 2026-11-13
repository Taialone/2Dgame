extends SceneTree

const MapScript := preload("res://scripts/world/world_m3_map.gd")
const JobRunner := preload("res://src/colony/jobs/colony_job_runner.gd")


func _fail(msg: String) -> void:
	push_error("POWER TEST FAILED: " + msg)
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


func _init() -> void:
	var scene: Node2D = MapScript.new()
	get_root().add_child(scene)
	await process_frame

	var sim: WorldSimulation = scene.sim
	var origin: Vector2i = scene.pawn.get_tile_coords()
	var patch: Vector2i = _find_clear_patch(sim, origin, Vector2i(6, 6))
	var wb_tile: Vector2i = patch + Vector2i(1, 1)
	var gen_tile: Vector2i = patch + Vector2i(3, 1)
	var fridge_tile: Vector2i = patch + Vector2i(4, 1)
	var food_tile: Vector2i = patch + Vector2i(4, 2)

	scene.pawn.pos = WorldPosition.from_meters(sim.region_id, float(patch.x) + 0.5, float(patch.y) + 1.5, 0)
	scene.pawn.hunger = 95.0
	scene.pawn.rest = 95.0

	# 1. Tech unlocks via RESEARCH job at Workbench
	_assert(not scene.power_mgr.is_buildable_unlocked("generator"), "Generator should be locked before research")
	_assert(not scene.power_mgr.is_buildable_unlocked("fridge"), "Fridge should be locked before research")
	sim.streamer.set_placed_structure(sim.region_id, wb_tile.x, wb_tile.y, 0, {
		"id": "workbench", "label": "Workbench", "tile_x": wb_tile.x, "tile_y": wb_tile.y, "floor_id": 0, "blocks_movement": true
	})

	for _s in range(500):
		scene._step_colonist(0.1)
		scene.pawn.hunger = 95.0
		scene.pawn.rest = 95.0
		if scene.power_mgr.is_buildable_unlocked("fridge"):
			break

	_assert(scene.power_mgr.is_buildable_unlocked("generator"), "Research should unlock generator")
	_assert(scene.power_mgr.is_buildable_unlocked("fridge"), "Research should unlock fridge")

	# 2. Power grid & refrigeration preserve food
	var gen_st: Dictionary = {
		"id": "generator", "label": "Generator", "tile_x": gen_tile.x, "tile_y": gen_tile.y, "floor_id": 0, "blocks_movement": true, "fuel_sec": 45.0
	}
	var fridge_st: Dictionary = {
		"id": "fridge", "label": "Fridge", "tile_x": fridge_tile.x, "tile_y": fridge_tile.y, "floor_id": 0, "blocks_movement": true
	}
	sim.streamer.set_placed_structure(sim.region_id, gen_tile.x, gen_tile.y, 0, gen_st)
	sim.streamer.set_placed_structure(sim.region_id, fridge_tile.x, fridge_tile.y, 0, fridge_st)
	var food_rec: Dictionary = sim.spawn_ground_item("food", 3, food_tile, 0)
	var food_id: String = String(food_rec["item_id"])

	scene.power_mgr.step_power_and_spoilage(sim, 10.0)
	_assert(scene.power_mgr.grid_powered, "Grid should be powered with active generator")
	_assert(bool(sim.streamer.get_placed_structure(sim.region_id, fridge_tile.x, fridge_tile.y, 0).get("powered", false)), "Fridge should be powered")
	_assert(is_equal_approx(float((sim.streamer.ground_items[food_id] as Dictionary).get("freshness", 0.0)), 1.0), "Food next to powered fridge should stay at 1.0 freshness")

	# 3. Blackout & food spoilage
	var live_gen: Dictionary = sim.streamer.get_placed_structure(sim.region_id, gen_tile.x, gen_tile.y, 0)
	live_gen["fuel_sec"] = 0.5
	var blk_res: Dictionary = scene.power_mgr.step_power_and_spoilage(sim, 1.0)
	_assert(bool(blk_res.get("blackout", false)), "Draining generator fuel should trigger blackout")
	_assert(not scene.power_mgr.grid_powered, "Grid should be unpowered during blackout")

	var spoil_res: Dictionary = scene.power_mgr.step_power_and_spoilage(sim, 200.0)
	_assert(int(spoil_res.get("spoiled_count", 0)) >= 3, "Unrefrigerated food should spoil during blackout")
	_assert(not sim.streamer.ground_items.has(food_id), "Spoiled food item should be removed")

	# 4. Colonist automatically refuels Generator with Wood
	sim.spawn_ground_item("wood", 4, patch + Vector2i(2, 2), 0)
	for _s in range(250):
		scene._step_colonist(0.1)
		scene.pawn.hunger = 95.0
		scene.pawn.rest = 95.0
		if float(sim.streamer.get_placed_structure(sim.region_id, gen_tile.x, gen_tile.y, 0).get("fuel_sec", 0.0)) >= 100.0:
			break
	_assert(float(sim.streamer.get_placed_structure(sim.region_id, gen_tile.x, gen_tile.y, 0).get("fuel_sec", 0.0)) >= 100.0, "Colonist should refuel generator with wood")

	# 5. Serialization
	var saved: Dictionary = scene.power_mgr.to_dict()
	var restored: PowerResearchManager = PowerResearchManager.new()
	restored.from_dict(saved)
	_assert(restored.is_buildable_unlocked("fridge"), "PowerResearchManager serialization should preserve unlocked techs")

	print("COLONY POWER TEST PASSED: Research unlocks, generator/fridge grid, blackout spoilage & wood refuel verified.")
	quit(0)
