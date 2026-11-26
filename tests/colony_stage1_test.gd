extends SceneTree

const MapScript := preload("res://scripts/world/world_m3_map.gd")
const Controls := preload("res://src/colony/ui/colony_input_controller.gd")
const Stepper := preload("res://src/colony/pawn/colonist_sim_stepper.gd")
const SaveManager := preload("res://src/colony/save/colony_save_manager.gd")

var failures: Array[String] = []


func _assert(cond: bool, msg: String) -> void:
	if not cond:
		failures.append(msg)
		printerr("FAILED: ", msg)


func _init() -> void:
	call_deferred("_run")


func _at(scene: Node2D, tile: Vector2i) -> WorldPosition:
	return WorldPosition.from_meters(scene.sim.region_id, float(tile.x) + 0.5, float(tile.y) + 0.5, 0)


func _run() -> void:
	var scene := MapScript.new()
	root.add_child(scene)
	await process_frame
	scene._load_world_mode(false)
	await process_frame
	scene.set_process(false)
	scene.leader_dialog.hide()
	scene.autosave_enabled = false
	scene.zombie_mgr.zombies.clear()
	scene.zones.clear()
	scene.scheduler.clear()
	scene.sim.streamer.ground_items.clear()

	var sim: WorldSimulation = scene.sim
	var leader: ColonistPawn = scene.pawn
	var origin := Vector2i(0, 8)
	for dy in range(-2, 10):
		for dx in range(-4, 14):
			sim.streamer.set_tile_override(sim.region_id, origin.x + dx, origin.y + dy, 0, ChunkData.TileType.GRASS)
			sim.streamer.mark_tree_cleared(sim.region_id, origin.x + dx, origin.y + dy, 0)
	leader.pos = _at(scene, origin)
	leader.hunger = 95.0
	leader.rest = 95.0

	# ------------------------------------------------------------------
	# 1. Stockpile-only consumption + personal ammo when exploring far
	# ------------------------------------------------------------------
	var stock_tile := origin + Vector2i(2, 0)
	var loose_tile := origin + Vector2i(7, 0)
	scene.zones.paint_rect(stock_tile, stock_tile, ZoneManager.ZoneType.STOCKPILE, 0)
	sim.spawn_ground_item("wood", 10, loose_tile, 0)
	sim.spawn_ground_item("ammo", 5, loose_tile, 0)
	sim.spawn_ground_item("area_map", 1, loose_tile, 0)

	_assert(sim.consume_colony_item("wood", 5) == 0, "Loose wood outside Stockpile must NOT be consumed by colony")
	var tr_fail: Dictionary = scene.factions_mgr.trade_with_faction("tram_yte_thu_duc", "wood", 5, "medkit", 1, sim, stock_tile, 0)
	_assert(not bool(tr_fail.get("ok", true)), "Trade should fail when wood is only loose outside Stockpile")
	var map_fail: Dictionary = scene.exploration.use_area_map(sim, origin, 64.0, 0)
	_assert(not bool(map_fail.get("ok", true)), "Area map outside Stockpile and not carried must NOT be consumed")

	sim.spawn_ground_item("wood", 5, stock_tile, 0)
	sim.spawn_ground_item("ammo", 5, stock_tile, 0)
	var tr_ok: Dictionary = scene.factions_mgr.trade_with_faction("tram_yte_thu_duc", "wood", 5, "medkit", 1, sim, stock_tile, 0)
	_assert(bool(tr_ok.get("ok", false)), "Trade should succeed when wood is in Stockpile")

	# Far exploring leader with rifle: stockpile ammo is out of reach; personal ammo_count works
	leader.equip_item("weapon", "rifle")
	leader.ammo_count = 0
	var far_pos := _at(scene, origin + Vector2i(36, 0))
	leader.pos = far_pos
	var far_z := {"id": "z_far_stage1", "chunk_id": far_pos.to_chunk_key().to_id(), "pos": _at(scene, origin + Vector2i(40, 0)), "hp": 10, "variant": 0, "facing": Vector2.LEFT}
	scene.zombie_mgr.zombies.append(far_z)
	var no_ammo := scene.zombie_mgr.colonist_attack_nearest(sim, leader, far_z, 14.0)
	_assert(not bool(no_ammo.get("hit", true)) and bool(no_ammo.get("out_of_ammo", false)), "Exploring leader far from Stockpile cannot draw colony ammo")
	leader.ammo_count = 2
	leader.attack_cooldown_sec = 0.0
	var has_ammo := scene.zombie_mgr.colonist_attack_nearest(sim, leader, far_z, 14.0)
	_assert(bool(has_ammo.get("hit", false)) and leader.ammo_count == 1, "Exploring leader uses personal ammo_count")
	scene.zombie_mgr.zombies.clear()
	leader.equip_item("weapon", "")
	leader.pos = _at(scene, origin)

	# ------------------------------------------------------------------
	# 2. Direct Control Mode (L): WASD move + cam follow, LMB attack, E interact, coworker keeps working
	# ------------------------------------------------------------------
	var coworker: ColonistPawn = scene.recruit_survivor({"entity_id": "s1_worker", "display_name": "Binh"}, origin + Vector2i(4, 2))
	_assert(coworker != null, "Recruited coworker for Stage 1 test")
	coworker.hunger = 95.0
	coworker.rest = 95.0
	sim.spawn_ground_item("wood", 8, origin + Vector2i(4, 3), 0)
	ColonyJobRunner.queue_missing_haul_jobs(sim, scene.zones, scene.scheduler)

	Controls.toggle_commander_mode(scene)
	_assert(scene.commander_mode and leader.player_controlled, "L enters Direct Control mode")
	var start_pos := leader.pos.duplicate_pos()
	var moved := Stepper.move_pawn_direct(scene, leader, Vector2(1.0, 0.0), 0.5, false)
	_assert(moved and leader.pos.east_mm > start_pos.east_mm, "WASD Direct Control moves Leader")
	_assert(scene.camera_focus_world_pos.distance_meters_to(leader.pos) < 0.05, "Camera follows Leader in Direct Control")

	# Coworker keeps working autonomously while Leader is in Direct Control
	for _i in range(60):
		scene._step_colonist(0.1)
	var sp_wood := int(sim.get_colony_resource_ledger(scene.zones).get("stockpile", {}).get("wood", 0))
	_assert(sp_wood >= 8, "Coworker continues autonomous hauling while Leader is in Direct Control")

	# Direct LMB attack
	var z_direct := {"id": "z_direct_1", "chunk_id": leader.get_chunk_key().to_id(), "pos": _at(scene, leader.get_tile_coords() + Vector2i(1, 0)), "hp": 10, "variant": 0, "facing": Vector2.LEFT}
	scene.zombie_mgr.zombies.append(z_direct)
	leader.attack_cooldown_sec = 0.0
	var atk_res := Stepper.direct_attack_toward(scene, leader, scene._screen_pos(z_direct["pos"]), z_direct["pos"])
	_assert(bool(atk_res.get("hit", false)) and int(z_direct["hp"]) < 10, "Direct Control LMB attack hits nearby zombie")
	scene.zombie_mgr.zombies.clear()

	# Direct E interact: closed built door, ground item pickup, and ammo pickup
	var door_tile := leader.get_tile_coords() + Vector2i(1, 0)
	sim.streamer.set_tile_override(sim.region_id, door_tile.x, door_tile.y, 0, ChunkData.TileType.DOOR_CLOSED)
	var door_res := Stepper.direct_interact_nearby(scene, leader)
	_assert(bool(door_res.get("ok", false)) and sim.streamer.get_tile_at(sim.region_id, door_tile.x, door_tile.y, 0) == ChunkData.TileType.DOOR_OPEN, "Direct Control E opens nearby closed door")
	sim.streamer.set_tile_override(sim.region_id, door_tile.x, door_tile.y, 0, ChunkData.TileType.GRASS)

	sim.spawn_ground_item("scrap", 6, leader.get_tile_coords(), 0)
	var pick_res := Stepper.direct_interact_nearby(scene, leader)
	_assert(bool(pick_res.get("ok", false)) and leader.get_inventory_count("scrap") == 6, "Direct Control E picks up nearby ground item into 100/type inventory")

	# Exit Direct Control preserves carried cargo without losing/duplicating
	Controls.toggle_commander_mode(scene)
	_assert(not scene.commander_mode and not leader.player_controlled, "L again exits Direct Control to Management Mode")
	_assert(leader.get_inventory_count("scrap") == 6, "Exiting Direct Control preserves inventory without loss or duplication")

	# ------------------------------------------------------------------
	# 3. Full-Game Save / Load + Autosave Backup Fallback
	# ------------------------------------------------------------------
	var save_path := "user://test_stage1_save.json"
	var bak_path := "user://test_stage1_save.bak.json"
	for p_clean: String in [save_path, bak_path]:
		if FileAccess.file_exists(p_clean):
			DirAccess.remove_absolute(ProjectSettings.globalize_path(p_clean))

	# Set up mid-haul cargo (12 wood) + injured colonist + blueprint + bill + research + zombie + fog
	coworker.carrying_item_id = "wood"
	coworker.carrying_count = 12
	coworker.hp = 55
	coworker.add_injury("leg_wound", "Leg Wound", "leg", 2.5, 0.65)
	var bp_tile := origin + Vector2i(0, 4)
	var bp := scene.blueprints.place_blueprint(sim.region_id, bp_tile, BlueprintManager.BuildableKind.WOOD_WALL, 0)
	BlueprintManager.deliver_material(bp, "wood", 3)
	scene.bills.add_bill("cook_meal", origin + Vector2i(1, 4), 0, ProductionBillManager.BillMode.DO_X_TIMES, 5)
	scene.power_mgr.set_active_research("power_basics", scene.colonists)
	scene.storyteller.survival_days = 4
	scene.storyteller.colony_wealth = 420.0
	scene.exploration.reveal_circle(origin, 18.0, false)
	scene.zombie_mgr.killed_ids["z_dead_persist"] = true
	scene.zombie_mgr.zombies.append({"id": "z_live_persist", "chunk_id": leader.get_chunk_key().to_id(), "pos": _at(scene, origin + Vector2i(8, 5)), "hp": 18, "variant": 1, "facing": Vector2.LEFT, "state": "wander", "wander_dir": Vector2.LEFT, "wander_timer": 1.0, "hit_cd": 0.0, "trap_cd": 0.0})

	var total_wood_before := int(sim.get_colony_resource_ledger(scene.zones).get("total", {}).get("wood", 0))
	var s1 := SaveManager.save_to_file(scene, save_path, bak_path)
	var s2 := SaveManager.save_to_file(scene, save_path, bak_path)
	_assert(bool(s1.get("ok", false)) and bool(s2.get("ok", false)), "SaveManager writes primary and rolling backup")
	_assert(FileAccess.file_exists(save_path) and FileAccess.file_exists(bak_path), "Both save and backup files exist")

	# Load into a completely fresh scene instance
	var scene2 := MapScript.new()
	root.add_child(scene2)
	await process_frame
	scene2.leader_dialog.hide()
	scene2.autosave_enabled = false
	var l1 := SaveManager.load_from_file(scene2, save_path, bak_path)
	_assert(bool(l1.get("ok", false)) and not bool(l1.get("used_backup", true)), "Load from primary save succeeds")
	_assert(scene2.colonists.size() == 2, "Loaded colonists count matches (2)")
	var cw2: ColonistPawn = scene2.colonists[1]
	_assert(cw2.carrying_item_id == "wood" and cw2.carrying_count == 12, "Mid-haul wood cargo preserved without loss or duplication")
	_assert(cw2.hp == 55 and cw2.has_untreated_injury(), "Injured colonist HP and leg wound preserved")
	var total_wood_after := int(scene2.sim.get_colony_resource_ledger(scene2.zones).get("total", {}).get("wood", 0))
	_assert(total_wood_after == total_wood_before, "Total wood across stockpile + carried matches exactly after load (%d == %d)" % [total_wood_after, total_wood_before])
	var bp2 := scene2.blueprints.get_blueprint_at(scene2.sim.region_id, bp_tile, 0)
	_assert(not bp2.is_empty() and int((bp2.get("delivered_materials", {}) as Dictionary).get("wood", 0)) == 3, "Blueprint partial delivered materials preserved")
	_assert(scene2.bills.bills.size() == 1, "Production bills preserved")
	_assert(scene2.power_mgr.active_research_id == "power_basics", "Active research preserved")
	_assert(scene2.storyteller.survival_days == 4 and int(scene2.storyteller.colony_wealth) == 420, "Storyteller day and wealth preserved")
	_assert(scene2.zombie_mgr.killed_ids.has("z_dead_persist") and scene2.zombie_mgr.zombies.size() == 1, "Zombie killed list and live zombies preserved")

	# Corrupt primary save and verify automatic fallback to backup
	var cf := FileAccess.open(save_path, FileAccess.WRITE)
	cf.store_string("{corrupted_json")
	cf.close()
	var l_bak := SaveManager.load_from_file(scene2, save_path, bak_path)
	_assert(bool(l_bak.get("ok", false)) and bool(l_bak.get("used_backup", false)), "Corrupted primary save automatically falls back to backup")

	for p_clean: String in [save_path, bak_path]:
		if FileAccess.file_exists(p_clean):
			DirAccess.remove_absolute(ProjectSettings.globalize_path(p_clean))

	scene2.queue_free()
	scene.queue_free()
	await process_frame
	if failures.is_empty():
		print("ALL STAGE 1 TESTS PASSED")
		quit(0)
	else:
		quit(1)
