extends SceneTree

const MapScene := preload("res://scenes/world_m3_map.tscn")
const JobRunner := preload("res://src/colony/jobs/colony_job_runner.gd")

var failures: int = 0


func _fail(msg: String) -> void:
	failures += 1
	push_error("M7 TEST FAILED: %s" % msg)


func _assert(cond: bool, msg: String) -> void:
	if not cond:
		_fail(msg)


func _init() -> void:
	call_deferred("_run")


func _find_open_patch(sim: WorldSimulation, origin: Vector2i, w: int = 6, h: int = 6) -> Vector2i:
	for r in range(1, 20):
		for dy in range(-r, r + 1):
			for dx in range(-r, r + 1):
				var base := origin + Vector2i(dx, dy)
				var ok := true
				for py in range(h):
					for px in range(w):
						var c := base + Vector2i(px, py)
						if sim.streamer.get_tile_at(sim.region_id, c.x, c.y, 0) != ChunkData.TileType.GRASS or JobRunner.has_tree_at(sim, c, 0):
							ok = false
							break
					if not ok:
						break
				if ok:
					return base
	return origin + Vector2i(2, 2)


func _run() -> void:
	var scene := MapScene.instantiate() as Node2D
	root.add_child(scene)
	await process_frame
	scene._load_world_mode(false)
	await process_frame

	var pawn: ColonistPawn = scene.pawn
	var sim: WorldSimulation = scene.sim
	var patch := _find_open_patch(sim, pawn.get_tile_coords(), 7, 7)

	# Move Alex onto clean grass patch & clear nearby zombies first for deterministic Needs & Farming checks
	pawn.pos = WorldPosition.from_meters(sim.region_id, float(patch.x) + 0.5, float(patch.y) + 0.5, 0)
	sim.player_pos = pawn.pos
	scene.zombie_mgr.zombies.clear()

	# 1. Autonomous Food Seeking & Hunger Recovery
	var stock_tile := patch + Vector2i(3, 0)
	scene.zones.paint_rect(stock_tile, stock_tile, ZoneManager.ZoneType.STOCKPILE, 0)
	var before_food := int(sim.get_colony_resource_ledger(scene.zones)["total"].get("food", 0))
	var food_rec := sim.spawn_ground_item("food", 2, stock_tile, 0)
	var food_iid := String(food_rec["item_id"])
	pawn.hunger = 18.0
	pawn.morale = 55.0
	for _i in 120:
		scene._step_colonist(0.1)
		if pawn.hunger > 70.0:
			break
	_assert(pawn.hunger > 70.0, "hungry colonist autonomously eats food from Stockpile")
	_assert(pawn.morale > 55.0, "eating food raises colonist morale")
	var after_food := int(sim.get_colony_resource_ledger(scene.zones)["total"].get("food", 0))
	_assert(after_food == before_food + 1, "eating food consumes exactly 1 food item (%s)" % food_iid)

	# 2. Night Cycle + Bed Sleep + Healing
	var bed_tile := patch + Vector2i(1, 2)
	var door_tile := patch + Vector2i(1, 3)
	for wt: Vector2i in [
		patch + Vector2i(0, 1), patch + Vector2i(1, 1), patch + Vector2i(2, 1),
		patch + Vector2i(0, 2),                         patch + Vector2i(2, 2),
		patch + Vector2i(0, 3),                         patch + Vector2i(2, 3),
	]:
		var bp_w: Dictionary = scene.blueprints.place_blueprint(sim.region_id, wt, BlueprintManager.BuildableKind.WOOD_WALL, 0)
		scene.blueprints.complete_blueprint(bp_w, sim)
	var bp_fl: Dictionary = scene.blueprints.place_blueprint(sim.region_id, bed_tile, BlueprintManager.BuildableKind.WOOD_FLOOR, 0)
	scene.blueprints.complete_blueprint(bp_fl, sim)
	var bp_bed: Dictionary = scene.blueprints.place_blueprint(sim.region_id, bed_tile, BlueprintManager.BuildableKind.BED, 0)
	scene.blueprints.complete_blueprint(bp_bed, sim)
	var bp_door: Dictionary = scene.blueprints.place_blueprint(sim.region_id, door_tile, BlueprintManager.BuildableKind.WOOD_DOOR, 0)
	scene.blueprints.complete_blueprint(bp_door, sim)
	var ck: ChunkKey = pawn.pos.to_chunk_key()
	ChunkColliderBuilder.rebuild_chunk_collider_and_nav(sim, ck, scene.physics_root, scene.chunk_bodies)
	scene.room_detector.recompute_rooms_around(sim, bed_tile, 0)

	scene.storyteller.elapsed_day_sec = ApocalypseStoryteller.SECONDS_PER_DAY * 0.75
	_assert(scene.storyteller.is_night(), "Storyteller enters Night cycle after dusk")
	pawn.rest = 24.0
	pawn.hp = 85
	var entered_sleep := false
	for _i in 220:
		scene._step_colonist(0.1)
		if pawn.state == ColonistPawn.State.SLEEPING:
			entered_sleep = true
		if entered_sleep and pawn.rest >= 95.0:
			break
	_assert(entered_sleep, "tired colonist navigates into bedroom and enters SLEEPING state")
	_assert(pawn.rest >= 95.0, "sleeping in bed restores rest")
	_assert(pawn.hp > 85, "sleeping in bed heals wounded HP")

	# Back to morning for daytime farming test
	scene.storyteller.elapsed_day_sec = 0.0
	pawn.hunger = 95.0
	pawn.rest = 95.0
	pawn.state = ColonistPawn.State.IDLE
	pawn.active_need_goal = ""

	# 3. Growing Zone Plant -> Grow -> Harvest Food Loop
	var farm_tile := patch + Vector2i(4, 1)
	scene.zones.paint_rect(farm_tile, farm_tile, ZoneManager.ZoneType.GROWING, 0)
	var planted_q := JobRunner.queue_growing_jobs(sim, scene.zones, scene.scheduler)
	_assert(planted_q == 1, "Growing Zone queues PLANT_CROP job")
	var crop_key := ZoneManager.make_tile_key(sim.region_id, farm_tile, 0)
	for _i in 150:
		scene._step_colonist(0.1)
		if bool((scene.zones.tile_crops.get(crop_key, {}) as Dictionary).get("planted", false)):
			break
	_assert(bool((scene.zones.tile_crops.get(crop_key, {}) as Dictionary).get("planted", false)), "colonist autonomously plants crop in Growing Zone")
	scene.zones.step_crops(30.0)
	_assert(float((scene.zones.tile_crops[crop_key] as Dictionary)["growth"]) >= 1.0, "crops grow to harvestable maturity")
	var food_pre_harvest := int(sim.get_colony_resource_ledger(scene.zones)["total"].get("food", 0))
	for _i in 150:
		scene._step_colonist(0.1)
		if int(sim.get_colony_resource_ledger(scene.zones)["total"].get("food", 0)) > food_pre_harvest:
			break
	_assert(int(sim.get_colony_resource_ledger(scene.zones)["total"].get("food", 0)) == food_pre_harvest + 4, "harvesting ripe crop yields +4 Food")

	# 4. Storyteller ZOMBIE_RAID + Spike Trap + Door Breaching + Sandbag Cover + Drafted Combat
	scene.zombie_mgr.zombies.clear()
	var raid_ev: Dictionary = scene.trigger_storyteller_raid(3)
	_assert(int(raid_ev.get("type", -1)) == ApocalypseStoryteller.EventType.ZOMBIE_RAID, "trigger_storyteller_raid emits ZOMBIE_RAID event")
	_assert(scene.zombie_mgr.zombies.size() >= 3 and scene.raid_alert_timer > 0.0, "ZOMBIE_RAID spawns raider zombies and sets alert timer")

	# 4a. Spike Trap damages zombie stepping onto trap tile
	scene.zombie_mgr.zombies.clear()
	var trap_tile := patch + Vector2i(5, 2)
	var bp_trap: Dictionary = scene.blueprints.place_blueprint(sim.region_id, trap_tile, BlueprintManager.BuildableKind.SPIKE_TRAP, 0)
	scene.blueprints.complete_blueprint(bp_trap, sim)
	pawn.pos = WorldPosition.from_meters(sim.region_id, float(patch.x + 5) + 0.5, float(patch.y + 5) + 0.5, 0)
	scene.zombie_mgr.zombies.append({
		"id": "z_trap_test",
		"chunk_id": ck.to_id(),
		"pos": WorldPosition.from_meters(sim.region_id, float(trap_tile.x) + 0.5, float(trap_tile.y) + 0.5, 0),
		"variant": 0,
		"hp": 3,
		"facing": Vector2(0, 1),
		"state": "chase",
		"is_raider": true,
		"hit_cd": 0.0,
		"trap_cd": 0.0,
	})
	var trap_res: Dictionary = scene.zombie_mgr.update_colony(sim, 0.05, scene.colonists, scene.room_detector, scene.physics_root, scene.chunk_bodies)
	_assert(int(scene.zombie_mgr.zombies[0]["hp"]) == 1, "Spike Trap deals 2 damage to stepping zombie")
	_assert(not (trap_res.get("events", []) as Array).is_empty(), "Spike Trap emits combat log event")

	# 4b. Zombie breaches locked/closed Wood Door blocking path to colonist inside bedroom
	scene.zombie_mgr.zombies.clear()
	sim.streamer.set_tile_override(sim.region_id, door_tile.x, door_tile.y, 0, ChunkData.TileType.DOOR_CLOSED)
	ChunkColliderBuilder.rebuild_chunk_collider_and_nav(sim, ck, scene.physics_root, scene.chunk_bodies)
	pawn.pos = WorldPosition.from_meters(sim.region_id, float(bed_tile.x) + 0.5, float(bed_tile.y) + 0.5, 0)
	pawn.hp = 100
	scene.zombie_mgr.zombies.append({
		"id": "z_breach_test",
		"chunk_id": ck.to_id(),
		"pos": WorldPosition.from_meters(sim.region_id, float(door_tile.x) + 0.5, float(door_tile.y + 1) + 0.2, 0),
		"variant": 1,
		"hp": 3,
		"facing": Vector2(0, -1),
		"state": "chase",
		"is_raider": true,
		"hit_cd": 0.0,
		"trap_cd": 0.0,
	})
	var breached := false
	for _i in 120:
		var ures: Dictionary = scene.zombie_mgr.update_colony(sim, 0.25, scene.colonists, scene.room_detector, scene.physics_root, scene.chunk_bodies)
		if bool(ures.get("world_changed", false)):
			breached = true
			break
	_assert(breached, "chasing zombie bashes and breaches blocking Wood Door")
	_assert(sim.streamer.get_tile_at(sim.region_id, door_tile.x, door_tile.y, 0) == ChunkData.TileType.GRASS, "breached door tile resets to walkable GRASS")

	# 4c. Sandbag cover mitigation & Drafted Colonist Ranged Defense
	scene.zombie_mgr.zombies.clear()
	var sb_tile := patch + Vector2i(5, 4)
	var bp_sb: Dictionary = scene.blueprints.place_blueprint(sim.region_id, sb_tile, BlueprintManager.BuildableKind.SANDBAG, 0)
	scene.blueprints.complete_blueprint(bp_sb, sim)
	pawn.pos = WorldPosition.from_meters(sim.region_id, float(sb_tile.x) + 0.5, float(sb_tile.y + 1) + 0.5, 0)
	pawn.hp = 100
	pawn.downed = false
	pawn.attack_cooldown_sec = 0.0
	pawn.set_drafted(true)
	scene.zombie_mgr.zombies.append({
		"id": "z_melee_cover",
		"chunk_id": ck.to_id(),
		"pos": WorldPosition.from_meters(sim.region_id, float(sb_tile.x) + 0.5, float(sb_tile.y + 1) + 0.1, 0),
		"variant": 2,
		"hp": 3,
		"facing": Vector2(0, 1),
		"state": "chase",
		"is_raider": true,
		"hit_cd": 0.0,
		"trap_cd": 0.0,
	})
	scene.zombie_mgr.update_colony(sim, 0.05, scene.colonists, scene.room_detector, scene.physics_root, scene.chunk_bodies)
	_assert(pawn.hp == 92, "Sandbag cover mitigates zombie melee hit from 12 to 8 damage")

	# Now spawn zombie 4m away & step drafted colonist -> shoots & defeats zombie with tracer
	scene.zombie_mgr.zombies.clear()
	scene.zombie_mgr.zombies.append({
		"id": "z_ranged_target",
		"chunk_id": ck.to_id(),
		"pos": WorldPosition.from_meters(sim.region_id, float(sb_tile.x) + 0.5, float(sb_tile.y + 5) + 0.5, 0),
		"variant": 0,
		"hp": 3,
		"facing": Vector2(0, -1),
		"state": "chase",
		"is_raider": true,
		"hit_cd": 0.0,
		"trap_cd": 0.0,
	})
	for _i in 60:
		scene._step_colonist(0.1)
		if scene.zombie_mgr.zombies.is_empty():
			break
	_assert(scene.zombie_mgr.zombies.is_empty(), "drafted colonist eliminates incoming raider with ranged fire")
	_assert(not scene.combat_tracers.is_empty(), "drafted ranged fire records visible combat tracers")

	# 5. ColonistPawn serialization preserves Mốc 7 Needs/Downed state & HUD renders cleanly
	pawn.downed = true
	var roundtrip := ColonistPawn.from_dict(pawn.to_dict())
	_assert(roundtrip.downed and is_equal_approx(roundtrip.hunger, pawn.hunger), "ColonistPawn to_dict/from_dict preserves downed & needs")
	pawn.downed = false
	pawn.hp = 82
	scene.queue_redraw()
	await process_frame

	if failures == 0:
		print("PASS: Milestone 7 Survival Needs, Bed/Food/Crop Loops, Zombie Raids, Traps, Breaching & Drafted Defense")
	scene.queue_free()
	await process_frame
	quit(0 if failures == 0 else 1)
