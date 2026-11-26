extends SceneTree

const MapScript := preload("res://scripts/world/world_m3_map.gd")
const JobRunner := preload("res://src/colony/jobs/colony_job_runner.gd")
const Leadership := preload("res://src/colony/pawn/colony_leadership.gd")


func _fail(msg: String) -> void:
	push_error("TASK 2 TEST FAILED: " + msg)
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
	scene._load_world_mode(false)
	await process_frame
	scene.zombie_mgr.zombies.clear()

	var sim: WorldSimulation = scene.sim
	var leader: ColonistPawn = scene.pawn
	var patch: Vector2i = _find_clear_patch(sim, leader.get_tile_coords(), Vector2i(8, 8))
	leader.pos = WorldPosition.from_meters(sim.region_id, float(patch.x) + 1.5, float(patch.y) + 1.5, 0)
	leader.hunger = 95.0
	leader.rest = 95.0

	# 1. All 5 modern professions exist in SURVIVOR_ARCHETYPES
	var profs_seen: Dictionary = {}
	for i in range(5):
		var arch: Dictionary = scene.storyteller.generate_survivor_profile(i)
		profs_seen[String(arch.get("profession", ""))] = true
	for expected_p: String in ["medic", "engineer", "soldier", "scout", "botanist_cook"]:
		_assert(profs_seen.has(expected_p), "Modern profession '%s' exists in SURVIVOR_ARCHETYPES" % expected_p)

	# 2. SOS Rescue blocked while guard zombies are alive, succeeds once cleared
	var initial_unrescued: Array[Dictionary] = scene._collect_visible_unrescued_survivors()
	for ent in initial_unrescued:
		scene.sim.streamer.set_entity_delta(String(ent["entity_id"]), {"rescued": true})
	var sos_ev: Dictionary = scene.trigger_storyteller_distress(true)
	_assert(sos_ev.has("survivor"), "Guarded SOS distress spawns survivor encounter")
	var surv: Dictionary = sos_ev["survivor"] as Dictionary
	var surv_eid: String = String(surv.get("entity_id", ""))
	_assert(scene.zombie_mgr.zombies.size() >= 1, "Guarded SOS distress spawns guard zombies around survivor")

	var start_count: int = scene.colonists.size()
	for _i in range(40):
		leader.hunger = 95.0
		leader.rest = 95.0
		scene._step_colonist(0.1)
	_assert(scene.colonists.size() == start_count and not bool(sim.streamer.get_entity_delta(surv_eid).get("rescued", false)), "SOS rescue stays blocked until guard zombies are cleared")

	scene.zombie_mgr.zombies.clear()
	for _i in range(400):
		leader.hunger = 95.0
		leader.rest = 95.0
		scene._step_colonist(0.1)
		if scene.colonists.size() > start_count:
			break
	_assert(scene.colonists.size() == start_count + 1, "SOS survivor rescued once guard zombies are cleared")

	# 3. Conditional persuasion (Path 2) rejects without items/renown & consumes items on success
	leader.renown = 0
	var wev: Dictionary = scene.storyteller.trigger_wanderer_joins(sim, leader.pos, scene.colonists.size() + 1, true)
	var cand: ColonistPawn = wev.get("wanderer") as ColonistPawn
	_assert(cand != null and not cand.recruit_requirement.is_empty(), "Wanderer candidate carries conditional recruit_requirement")
	scene.pending_wanderers.append(cand)
	var fail_res: Dictionary = scene.persuade_wanderer(cand)
	_assert(not bool(fail_res.get("ok", true)) and scene.pending_wanderers.has(cand), "Persuade fails when renown/items are missing")

	leader.renown = maxi(leader.renown, int(cand.recruit_requirement.get("renown", 0)))
	var req_item: String = String(cand.recruit_requirement.get("item_type", ""))
	var req_cnt: int = int(cand.recruit_requirement.get("item_count", 0))
	if req_item != "" and req_cnt > 0:
		scene.zones.paint_rect(patch + Vector2i(2, 2), patch + Vector2i(2, 2), ZoneManager.ZoneType.STOCKPILE, 0)
		sim.spawn_ground_item(req_item, req_cnt, patch + Vector2i(2, 2), 0)
	var before_item_cnt: int = int(sim.get_colony_resource_ledger(scene.zones)["total"].get(req_item, 0))
	var ok_res: Dictionary = scene.persuade_wanderer(cand)
	_assert(bool(ok_res.get("ok", false)) and scene.colonists.has(cand) and not scene.pending_wanderers.has(cand), "Persuade succeeds when requirements are met")
	if req_item != "" and req_cnt > 0:
		var after_item_cnt: int = int(sim.get_colony_resource_ledger(scene.zones)["total"].get(req_item, 0))
		_assert(after_item_cnt == before_item_cnt - req_cnt, "Persuade consumes required items from colony")

	# 4. Prisoner capture & conversion (Path 3)
	leader.renown = 50
	var raider: ColonistPawn = scene.storyteller.spawn_capturable_raider(sim, leader.pos, 99)
	_assert(raider != null and scene.capture_prisoner(raider), "Capturable raider can be captured into prisoners")
	_assert(scene.prisoners.has(raider) and raider.is_prisoner, "Prisoner tracked in scene.prisoners")
	var pre_prison_cols: int = scene.colonists.size()
	for _s in range(40):
		leader.hunger = 95.0
		leader.rest = 95.0
		scene._step_colonist(0.5)
		if not raider.is_prisoner:
			break
	_assert(not raider.is_prisoner and scene.colonists.has(raider) and scene.colonists.size() == pre_prison_cols + 1, "Prisoner converts into full colonist over time")

	# 5. Loyalty: strike (<30), desertion (<=10), and leader immunity
	var rebel: ColonistPawn = cand
	rebel.loyalty = 29.0
	rebel.hunger = 10.0
	rebel.morale = 20.0
	rebel.rest = 10.0
	var dummy_t: JobTicket = scene.scheduler.create_ticket(JobTicket.JobType.CHOP_TREE, leader.pos.duplicate_pos(), 3.0, {"tile": patch + Vector2i(3, 3), "floor_id": 0})
	dummy_t.reserve_for(rebel.pawn_id)
	rebel.current_job_id = dummy_t.ticket_id
	scene._step_colonist(0.2)
	_assert(rebel.is_on_strike and rebel.current_job_id == "", "Low loyalty (<30) triggers strike and stops work")

	rebel.loyalty = 10.2
	rebel.hunger = 5.0
	rebel.morale = 10.0
	rebel.rest = 5.0
	for _d in range(10):
		scene._step_colonist(0.5)
		if not scene.colonists.has(rebel):
			break
	_assert(not scene.colonists.has(rebel), "Loyalty <= 10 causes follower desertion")

	leader.hunger = 5.0
	leader.morale = 10.0
	leader.loyalty = 50.0
	scene._step_colonist(0.5)
	_assert(is_equal_approx(leader.loyalty, 100.0) and not leader.is_on_strike and scene.colonists.has(leader), "Leader loyalty stays 100 and never strikes/deserts")

	# 6. Leader Skill Tree & Specialist-gated Tech Tree
	leader.renown = 45
	leader.leader_skills.clear()
	_assert(Leadership.available_skill_points(leader) == 3, "45 Renown provides 3 Leader Skill points")
	_assert(bool(Leadership.unlock_leader_skill(leader, "charisma").get("ok", false)), "Unlocking charisma succeeds")
	_assert(Leadership.get_command_cap(leader) == 6, "Charisma increases Command Cap (+2 over renown cap)")
	_assert(bool(Leadership.unlock_leader_skill(leader, "quartermaster").get("ok", false)), "Unlocking quartermaster succeeds")
	_assert(rebel.get_carry_capacity(Leadership.get_colony_carry_bonus(scene.colonists)) == 35, "Quartermaster adds +10 carry capacity")

	scene.power_mgr.clear()
	var sold := ColonistPawn.new("spec_sold", "Nam", leader.pos.duplicate_pos(), 3)
	sold.profession = "soldier"
	scene.colonists.assign([leader, sold])
	var blocked_ballistics: Dictionary = scene.power_mgr.set_active_research("ballistics_arms", scene.colonists)
	_assert(not bool(blocked_ballistics.get("ok", true)), "ballistics_arms stays locked without Tactician leader skill")

	_assert(bool(Leadership.unlock_leader_skill(leader, "tactician").get("ok", false)), "Unlocking tactician succeeds")
	var no_sold_cols: Array[ColonistPawn] = [leader]
	var missing_sold: Dictionary = scene.power_mgr.set_active_research("ballistics_arms", no_sold_cols)
	_assert(not bool(missing_sold.get("ok", true)), "ballistics_arms stays locked without Soldier specialist")

	var ready_ballistics: Dictionary = scene.power_mgr.set_active_research("ballistics_arms", scene.colonists)
	_assert(bool(ready_ballistics.get("ok", false)), "ballistics_arms unlocks for research once both Tactician + Soldier are present")

	for _r in range(30):
		var r_out: Dictionary = scene.power_mgr.add_research_points(2.0, scene.colonists)
		if bool(r_out.get("completed", false)):
			break
	_assert(scene.power_mgr.is_buildable_unlocked("watchtower"), "Completing ballistics_arms unlocks watchtower")
	_assert(not scene.power_mgr.is_buildable_unlocked("gate"), "gate stays locked before engineering_forts")

	scene.queue_free()
	await process_frame
	print("COLONY TASK 2 TEST PASSED: 5 professions, 3 recruit paths, loyalty/strike/desertion, leader skills & specialist tech tree verified.")
	quit(0)
