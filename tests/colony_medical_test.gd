extends SceneTree

const MapScript := preload("res://scripts/world/world_m3_map.gd")
const JobRunner := preload("res://src/colony/jobs/colony_job_runner.gd")


func _fail(msg: String) -> void:
	push_error("MEDICAL TEST FAILED: " + msg)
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
	for py in range(6):
		for px in range(6):
			sim.streamer.set_tile_override(sim.region_id, patch.x + px, patch.y + py, 0, ChunkData.TileType.GRASS)
			sim.streamer.mark_tree_cleared(sim.region_id, patch.x + px, patch.y + py, 0)
	var bed_tile: Vector2i = patch + Vector2i(4, 2)
	var medkit_tile: Vector2i = patch + Vector2i(2, 1)

	var doctor: ColonistPawn = scene.pawn
	doctor.pos = WorldPosition.from_meters(sim.region_id, float(patch.x) + 0.5, float(patch.y) + 2.5, 0)
	doctor.work_priorities["doctor"] = 1
	doctor.skills["medical"] = 6
	doctor.hunger = 95.0
	doctor.rest = 95.0

	var patient_pos: WorldPosition = WorldPosition.from_meters(sim.region_id, float(patch.x) + 1.5, float(patch.y) + 2.5, 0)
	var patient: ColonistPawn = ColonistPawn.new("colonist_02", "Mai", patient_pos, 1)
	patient.hunger = 90.0
	patient.rest = 90.0
	patient.take_damage(100)
	patient.add_injury("leg_wound", "Leg Wound", "leg", 2.0, 0.65)
	scene.colonists.append(patient)

	_assert(patient.downed, "Patient should be downed after 100 damage")
	_assert(patient.get_move_speed_multiplier() < 0.7, "Leg wound should slow movement multiplier (< 0.7), got %.2f" % patient.get_move_speed_multiplier())

	# Place a Bed and a Medkit
	sim.streamer.set_placed_structure(sim.region_id, bed_tile.x, bed_tile.y, 0, {
		"id": "bed",
		"label": "Bed",
		"tile_x": bed_tile.x,
		"tile_y": bed_tile.y,
		"floor_id": 0,
		"blocks_movement": false,
		"cost": {"wood": 8},
	})
	sim.spawn_ground_item("medkit", 1, medkit_tile, 0)

	# Step simulation until patient is carried to bed, treated with medkit, and revived
	var saw_carried_to_bed: bool = false
	for _s in range(300):
		scene._step_colonist(0.1)
		doctor.hunger = 95.0
		doctor.rest = 95.0
		if patient.get_tile_coords() == bed_tile:
			saw_carried_to_bed = true
		if saw_carried_to_bed and not patient.downed and not patient.has_untreated_injury():
			break

	_assert(saw_carried_to_bed, "Doctor should carry downed patient onto the bed tile %s, patient at %s" % [bed_tile, patient.get_tile_coords()])
	_assert(not patient.has_untreated_injury(), "Doctor should treat patient's leg wound")
	_assert(not patient.downed and patient.hp >= 25, "Medkit treatment should revive patient (downed=%s, hp=%d)" % [str(patient.downed), patient.hp])
	var ledger_after: Dictionary = sim.get_colony_resource_ledger(scene.zones).get("total", {}) as Dictionary
	_assert(int(ledger_after.get("medkit", 0)) == 0, "Doctor should consume 1 medkit during treatment")

	# Verify leg injury slows movement until healed over days
	_assert(patient.get_move_speed_multiplier() < 0.7, "Treated leg wound still slows movement until healed")
	var saved_patient: Dictionary = patient.to_dict()
	var restored_patient: ColonistPawn = ColonistPawn.from_dict(saved_patient)
	_assert(restored_patient.injuries.size() == patient.injuries.size(), "ColonistPawn serialization should preserve injuries")

	for _step in range(300):
		patient.step_injuries(1.0, true)
	_assert(patient.injuries.is_empty(), "Leg wound should heal completely after rest in bed")
	_assert(is_equal_approx(patient.get_move_speed_multiplier(), 1.0), "Move speed should return to 1.0 after injury heals")

	print("COLONY MEDICAL TEST PASSED: Carry to bed, doctor medkit treatment, revive, leg speed penalty & injury healing verified.")
	quit(0)
