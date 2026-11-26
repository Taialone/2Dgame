extends SceneTree

const MapScript := preload("res://scripts/world/world_m3_map.gd")
const JobRunner := preload("res://src/colony/jobs/colony_job_runner.gd")
const Leadership := preload("res://src/colony/pawn/colony_leadership.gd")
const InputController := preload("res://src/colony/ui/colony_input_controller.gd")
const ColonistStepper := preload("res://src/colony/pawn/colonist_sim_stepper.gd")
const CombatResolver := preload("res://src/colony/combat/colony_combat_resolver.gd")


func _fail(msg: String) -> void:
	push_error("LEADER TEST FAILED: " + msg)
	quit(1)


func _assert(cond: bool, msg: String) -> void:
	if not cond:
		_fail(msg)


func _find_clear_patch(sim: WorldSimulation, origin: Vector2i, size: Vector2i) -> Vector2i:
	for dy in range(-22, 24):
		for dx in range(-22, 24):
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
	call_deferred("_run")


func _run() -> void:
	var scene: Node2D = MapScript.new()
	get_root().add_child(scene)
	await process_frame

	# 1. Leader identity, default name & leader naming dialog
	_assert(scene.pawn != null and scene.pawn.is_leader, "Starting pawn should be marked is_leader")
	_assert(scene.pawn.display_name == scene.leader_name, "Leader display_name matches scene.leader_name")
	_assert(scene.pawn.display_name != "Alex", "Leader default name should not be hardcoded 'Alex'")

	scene.leader_name_input.text = "  Hung  "
	InputController.confirm_leader_name(scene)
	_assert(scene.leader_name == "Hung" and scene.pawn.display_name == "Hung", "confirm_leader_name trims and renames leader to 'Hung'")

	scene.leader_name_input.text = "   "
	InputController.confirm_leader_name(scene)
	_assert(scene.leader_name == "Leader" and scene.pawn.display_name == "Leader", "Blank leader name falls back to 'Leader'")

	scene.leader_name_input.text = "  Hung  "
	InputController.confirm_leader_name(scene)

	scene._load_world_mode(false)
	await process_frame
	scene.zombie_mgr.zombies.clear()
	_assert(scene.pawn.is_leader and scene.pawn.display_name == "Hung", "_load_world_mode preserves leader_name and is_leader")

	# 2. Serialization preserves is_leader & renown
	var leader: ColonistPawn = scene.pawn
	leader.renown = 30
	var saved: Dictionary = leader.to_dict()
	var restored: ColonistPawn = ColonistPawn.from_dict(saved)
	_assert(restored.is_leader and restored.renown == 30, "to_dict/from_dict preserves is_leader and renown")
	leader.renown = 0

	var sim: WorldSimulation = scene.sim
	var origin: Vector2i = leader.get_tile_coords()
	var patch: Vector2i = _find_clear_patch(sim, origin, Vector2i(6, 6))
	leader.pos = WorldPosition.from_meters(sim.region_id, float(patch.x) + 2.5, float(patch.y) + 2.5, 0)
	leader.hunger = 95.0
	leader.rest = 95.0

	# 3. Command Aura (range, work speed, mood, combat cooldown, morale damage)
	var near_pos := WorldPosition.new(sim.region_id, leader.pos.east_mm + 3000, leader.pos.north_mm, 0)
	var far_pos := WorldPosition.new(sim.region_id, leader.pos.east_mm + 20000, leader.pos.north_mm, 0)
	var near := ColonistPawn.new("aura_near", "Near", near_pos, 1)
	var far := ColonistPawn.new("aura_far", "Far", far_pos, 2)
	near.hunger = 95.0
	near.rest = 95.0
	far.hunger = 95.0
	far.rest = 95.0
	scene.colonists.append(near)
	scene.colonists.append(far)
	scene._step_colonist(0.1)

	_assert(near.in_command_aura and not far.in_command_aura and not leader.in_command_aura, "Command Aura applies to followers within 8m only")
	_assert(is_equal_approx(Leadership.get_work_dt(near, 1.0), 1.25), "Command Aura boosts work dt by 1.25x")

	var mood_with: Dictionary = ColonyPsychology.compute_mood_breakdown(near, scene.colonists, false, false)
	near.in_command_aura = false
	var mood_without: Dictionary = ColonyPsychology.compute_mood_breakdown(near, scene.colonists, false, false)
	near.in_command_aura = true
	_assert(is_equal_approx(float(mood_with["target"]) - float(mood_without["target"]), 8.0), "Command Aura grants +8 mood target")

	near.attack_cooldown_sec = 0.0
	var z_pos := WorldPosition.new(sim.region_id, near.pos.east_mm + 1000, near.pos.north_mm, 0)
	var z_arr: Array[Dictionary] = [{"id": "zt", "pos": z_pos, "hp": 5, "state": "idle"}]
	var atk_res: Dictionary = CombatResolver.colonist_attack_nearest(sim, z_arr, {}, near, {}, 7.5)
	_assert(bool(atk_res.get("hit", false)) and is_equal_approx(near.attack_cooldown_sec, 0.52), "Command Aura reduces melee cooldown to 0.52s")

	near.morale = 80.0
	near.in_command_aura = true
	near.take_damage(5)
	var aura_loss := 80.0 - near.morale
	far.morale = 80.0
	far.in_command_aura = false
	far.take_damage(5)
	var plain_loss := 80.0 - far.morale
	_assert(is_equal_approx(aura_loss, 1.75) and is_equal_approx(plain_loss, 3.5), "Command Aura halves morale loss on damage (1.75 vs 3.5)")

	# 4. Command Cap & Renown
	scene.colonists.assign([leader])
	leader.renown = 0
	scene.pending_wanderers.clear()
	scene.zombie_mgr.zombies.clear()
	_assert(Leadership.get_command_cap(leader) == 3, "Base Command Cap is 3 at 0 Renown")
	for fi in range(3):
		scene.colonists.append(ColonistPawn.new("cap_f_%d" % fi, "F%d" % fi, leader.pos.duplicate_pos(), 1))
	_assert(not Leadership.can_recruit(scene.colonists), "can_recruit becomes false when followers reach cap 3")
	var blocked_recruit: ColonistPawn = scene.recruit_survivor({"entity_id": "cap_blocked", "display_name": "Blocked"}, patch + Vector2i(1, 1))
	_assert(blocked_recruit == null, "recruit_survivor refuses recruitment at Command Cap")

	var w_cand := ColonistPawn.new("w_cap", "Minh", leader.pos.duplicate_pos(), 2)
	scene.pending_wanderers.append(w_cand)
	scene.accept_wanderer(w_cand)
	_assert(scene.pending_wanderers.has(w_cand) and scene.colonists.size() == 4, "accept_wanderer keeps candidate pending at Command Cap")

	Leadership.add_renown(scene.colonists, 25)
	_assert(Leadership.get_command_cap(leader) == 4, "25 Renown increases Command Cap to 4")
	scene.accept_wanderer(w_cand)
	_assert(not scene.pending_wanderers.has(w_cand) and scene.colonists.size() == 5, "accept_wanderer succeeds once Renown expands Command Cap")

	# 5. Downed leader protection & preemption
	var protector := ColonistPawn.new("protector_01", "Bao", WorldPosition.from_meters(sim.region_id, float(patch.x) + 1.5, float(patch.y) + 2.5, 0), 1)
	protector.work_priorities["doctor"] = 0
	protector.hunger = 95.0
	protector.rest = 95.0
	leader.pos = WorldPosition.from_meters(sim.region_id, float(patch.x) + 2.5, float(patch.y) + 2.5, 0)
	leader.hunger = 95.0
	leader.rest = 95.0
	scene.colonists.assign([leader, protector])
	scene.zombie_mgr.zombies.clear()

	var bed_tile: Vector2i = patch + Vector2i(4, 2)
	sim.streamer.set_placed_structure(sim.region_id, bed_tile.x, bed_tile.y, 0, {
		"id": "bed",
		"label": "Bed",
		"tile_x": bed_tile.x,
		"tile_y": bed_tile.y,
		"floor_id": 0,
		"blocks_movement": false,
		"cost": {"wood": 8},
	})
	scene.scheduler.clear()
	var dummy_t: JobTicket = scene.scheduler.create_ticket(
		JobTicket.JobType.HAUL_ITEM,
		WorldPosition.from_meters(sim.region_id, float(patch.x) + 1.5, float(patch.y) + 4.5, 0),
		5.0,
		{"tile": patch + Vector2i(1, 4), "floor_id": 0}
	)
	dummy_t.reserve_for(protector.pawn_id)
	protector.current_job_id = dummy_t.ticket_id

	leader.take_damage(100)
	_assert(leader.downed, "Leader becomes downed after lethal damage")
	scene._step_colonist(0.1)
	var cur_t: JobTicket = scene.scheduler.get_ticket(protector.current_job_id)
	_assert(cur_t != null and cur_t.job_type == JobTicket.JobType.CARRY_TO_BED and bool(cur_t.payload.get("leader", false)), "Follower preempts current job to carry downed leader even with doctor=0")

	for _s in range(300):
		protector.hunger = 95.0
		protector.rest = 95.0
		scene._step_colonist(0.1)
		if leader.get_tile_coords() == bed_tile:
			break
	_assert(leader.get_tile_coords() == bed_tile, "Follower carries downed leader onto bed tile %s (at %s)" % [bed_tile, leader.get_tile_coords()])

	# 6. Leader mouse control, path movement & downed auto-exit
	leader.heal(100)
	leader.injuries.clear()
	leader.downed = false
	leader.pos = WorldPosition.from_meters(sim.region_id, float(patch.x) + 2.5, float(patch.y) + 2.5, 0)
	scene.colonists.assign([leader])
	scene.commander_mode = false

	InputController.toggle_commander_mode(scene)
	_assert(scene.commander_mode and leader.player_controlled and not leader.is_drafted and scene.pawn == leader, "Leader control waits for mouse orders without forcing combat")

	var start_pos: WorldPosition = leader.pos.duplicate_pos()
	InputController.order_group_move(scene, [leader], leader.get_tile_coords() + Vector2i(1, 0))
	for _i in 10:
		ColonistStepper.step_single_colonist(scene, leader, 0.1)
	_assert(start_pos.distance_meters_to(leader.pos) >= 0.5, "Leader follows clicked destination without WASD")

	InputController.toggle_commander_mode(scene)
	_assert(not scene.commander_mode and not leader.is_drafted, "toggle_commander_mode exits Commander Mode and undrafts leader")

	InputController.toggle_commander_mode(scene)
	_assert(scene.commander_mode, "Re-entering Commander Mode succeeds")
	leader.take_damage(100)
	scene._validate_commander_mode()
	_assert(not scene.commander_mode, "_validate_commander_mode exits Commander Mode when leader is downed")

	scene.queue_free()
	await process_frame
	print("COLONY LEADER TEST PASSED: Leader dialog/identity, Command Aura, Renown/Cap, leader protection & Commander Mode verified.")
	quit(0)
