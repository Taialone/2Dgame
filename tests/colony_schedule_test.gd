extends SceneTree

const MapScript := preload("res://scripts/world/world_m3_map.gd")
const JobRunner := preload("res://src/colony/jobs/colony_job_runner.gd")


func _fail(msg: String) -> void:
	push_error("SCHEDULE TEST FAILED: " + msg)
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
	var patch: Vector2i = _find_clear_patch(sim, origin, Vector2i(8, 8))
	for py in range(8):
		for px in range(8):
			sim.streamer.set_tile_override(sim.region_id, patch.x + px, patch.y + py, 0, ChunkData.TileType.GRASS)
			sim.streamer.mark_tree_cleared(sim.region_id, patch.x + px, patch.y + py, 0)

	# 1. Stockpile Filters
	var food_stock: Vector2i = patch + Vector2i(0, 0)
	var mat_stock: Vector2i = patch + Vector2i(3, 0)
	scene.zones.paint_rect(food_stock, food_stock, ZoneManager.ZoneType.STOCKPILE, 0)
	scene.zones.paint_rect(mat_stock, mat_stock, ZoneManager.ZoneType.STOCKPILE, 0)
	scene.zones.set_stockpile_filter(food_stock, ["food", "meal"], 0)
	scene.zones.set_stockpile_filter(mat_stock, ["wood", "scrap"], 0)

	var wood_dest: Vector2i = scene.zones.find_nearest_stockpile_tile(food_stock, sim, "wood", 0)
	var meal_dest: Vector2i = scene.zones.find_nearest_stockpile_tile(mat_stock, sim, "meal", 0)
	_assert(wood_dest == mat_stock, "Filtered stockpile should route wood to mat_stock, got %s" % wood_dest)
	_assert(meal_dest == food_stock, "Filtered stockpile should route meal to food_stock, got %s" % meal_dest)

	# 2. Schedule (Sleep & Recreation)
	var civ: ColonistPawn = scene.pawn
	civ.hunger = 95.0
	civ.rest = 80.0
	civ.pos = WorldPosition.from_meters(sim.region_id, float(patch.x) + 5.5, float(patch.y) + 2.5, 0)
	var bed_tile: Vector2i = patch + Vector2i(1, 2)
	sim.streamer.set_placed_structure(sim.region_id, bed_tile.x, bed_tile.y, 0, {
		"id": "bed", "label": "Bed", "tile_x": bed_tile.x, "tile_y": bed_tile.y, "floor_id": 0, "blocks_movement": false
	})
	var sleep_res: Dictionary = ColonyNeeds.step_pawn_needs(civ, 0.1, sim, scene.zones, scene.room_detector, scene.scheduler, false, scene.colonists, 23)
	_assert(bool(sleep_res.get("override_work", false)) and civ.active_need_goal == "sleep", "Scheduled SLEEP hour (23:00) should trigger sleep even at 80% rest")
	civ.active_need_goal = ""
	civ.clear_navigation()
	civ.rest = 95.0
	var rec_res: Dictionary = ColonyNeeds.step_pawn_needs(civ, 0.1, sim, scene.zones, scene.room_detector, scene.scheduler, false, scene.colonists, 19)
	_assert(bool(rec_res.get("override_work", false)), "Scheduled RECREATION hour (19:00) should pause starting new work")

	# 3. Colony Alert: Civilians shelter indoors, Defenders keep working outside
	var safe_tile: Vector2i = patch + Vector2i(1, 1)
	var outside_tile: Vector2i = patch + Vector2i(6, 2)
	scene.room_detector.tile_to_room_id[safe_tile] = "room_test"
	scene.zones.paint_rect(safe_tile, safe_tile, ZoneManager.ZoneType.HOME, 0)

	var def_pos: WorldPosition = WorldPosition.from_meters(sim.region_id, float(outside_tile.x) + 0.5, float(outside_tile.y) + 0.5, 0)
	var defender: ColonistPawn = ColonistPawn.new("colonist_02", "Bao", def_pos, 2)
	defender.is_defender = true
	defender.hunger = 95.0
	defender.rest = 95.0
	scene.colonists.append(defender)

	scene.colony_alert_active = true
	_assert(not ColonySchedule.is_tile_allowed(civ, outside_tile, 0, scene.zones, scene.room_detector, true), "Alert should forbid civilian from outside tile")
	_assert(ColonySchedule.is_tile_allowed(civ, safe_tile, 0, scene.zones, scene.room_detector, true), "Alert should allow civilian on roofed shelter tile")
	_assert(ColonySchedule.is_tile_allowed(defender, outside_tile, 0, scene.zones, scene.room_detector, true), "Alert should still allow defender outside")

	# Set hour to WORK (10:00) via storyteller and step until civilian reaches safe_tile
	scene.storyteller.elapsed_day_sec = 4.0 / 24.0 * ApocalypseStoryteller.SECONDS_PER_DAY
	for _s in range(120):
		scene._step_colonist(0.1)
		civ.hunger = 95.0
		civ.rest = 95.0
		if civ.get_tile_coords() == safe_tile:
			break
	_assert(civ.get_tile_coords() == safe_tile, "Under Alert, civilian should shelter at %s, got %s" % [safe_tile, civ.get_tile_coords()])

	# 4. Serialization
	var saved: Dictionary = defender.to_dict()
	var restored: ColonistPawn = ColonistPawn.from_dict(saved)
	_assert(restored.is_defender, "is_defender should survive serialization")
	_assert(restored.schedule.size() == 24, "24h schedule should survive serialization")

	print("COLONY SCHEDULE TEST PASSED: Stockpile filters, 24h schedule, Shelter Alert & Defender rules verified.")
	quit(0)
