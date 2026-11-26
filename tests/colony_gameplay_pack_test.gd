extends SceneTree

const MapScript := preload("res://scripts/world/world_m3_map.gd")
const VietnamReader := preload("res://src/world/streaming/vietnam_world_reader.gd")
const Stepper := preload("res://src/colony/pawn/colonist_sim_stepper.gd")
const SaveManager := preload("res://src/colony/save/colony_save_manager.gd")

var failures: Array[String] = []


func _assert(cond: bool, msg: String) -> void:
	if not cond:
		failures.append(msg)
		printerr("FAILED: ", msg)


func _init() -> void:
	call_deferred("_run")


func _run() -> void:
	# 1. Major Vietnamese City spawn
	var reader := VietnamReader.new()
	var rng := RandomNumberGenerator.new()
	rng.seed = 4242
	for _i in 4:
		var city_pos: WorldPosition = reader.spawn_in_major_city(rng, false, "VNM")
		var ck := city_pos.to_chunk_key()
		_assert(reader.is_land_chunk(ck.cx, ck.cy) and reader.get_country_iso_at_chunk(ck.cx, ck.cy) == "VNM", "Major city spawn stays on VNM land")
		var ch := reader.read_chunk(ck)
		var tc := city_pos.to_tile_coords()
		var t := ch.get_tile(tc.x & 63, tc.y & 63)
		_assert(t in [ChunkData.TileType.ROAD, ChunkData.TileType.GRASS, ChunkData.TileType.BRIDGE], "Major city spawn lands on walkable tile")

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
	leader.pos = WorldPosition.from_meters(sim.region_id, float(origin.x) + 0.5, float(origin.y) + 0.5, 0)

	# 2. Multi-resource 100/type pawn inventory + [E] pickup & stockpile deposit + save round-trip
	_assert(leader.add_inventory_item("wood", 120) == 100 and leader.get_inventory_count("wood") == 100, "Pawn inventory caps wood at 100")
	_assert(leader.add_inventory_item("scrap", 100) == 100 and leader.get_inventory_count("scrap") == 100, "Pawn inventory holds 100 scrap simultaneously")
	_assert(leader.add_inventory_item("food", 40) == 40 and leader.get_inventory_count("food") == 40, "Pawn inventory holds 40 food simultaneously")
	var tot_inv: Dictionary = sim.get_colony_resource_ledger(scene.zones).get("total", {}) as Dictionary
	var sp_inv: Dictionary = sim.get_colony_resource_ledger(scene.zones).get("stockpile", {}) as Dictionary
	_assert(int(tot_inv.get("wood", 0)) >= 100 and int(sp_inv.get("wood", 0)) == 0, "Inventory counts in total ledger, not stockpile")

	var save_path := "user://test_gameplay_pack.json"
	var bak_path := "user://test_gameplay_pack.bak.json"
	SaveManager.save_to_file(scene, save_path, bak_path)
	var load_res := SaveManager.load_from_file(scene, save_path, bak_path)
	_assert(bool(load_res.get("ok", false)) and scene.pawn.get_inventory_count("wood") == 100 and scene.pawn.get_inventory_count("scrap") == 100, "Save/load preserves 100/type pawn inventory")
	for p_clean: String in [save_path, bak_path]:
		if FileAccess.file_exists(p_clean):
			DirAccess.remove_absolute(ProjectSettings.globalize_path(p_clean))

	leader = scene.pawn
	var stock_t := origin + Vector2i(1, 0)
	scene.zones.paint_rect(stock_t, stock_t, ZoneManager.ZoneType.STOCKPILE, 0)
	var dep_res := Stepper.direct_interact_nearby(scene, leader)
	_assert(bool(dep_res.get("ok", false)) and leader.inventory.is_empty(), "Pressing E near Stockpile deposits bag items")
	var sp_after_dep: Dictionary = sim.get_colony_resource_ledger(scene.zones).get("stockpile", {}) as Dictionary
	_assert(int(sp_after_dep.get("wood", 0)) == 100 and int(sp_after_dep.get("scrap", 0)) == 100, "Deposited bag items appear in Stockpile")

	# 3. Logging Zone (ZoneType.FORESTRY) queues CHOP_TREE automatically
	var tree_tile := Vector2i(2147483647, 2147483647)
	for dy in range(10, 28):
		for dx in range(-12, 16):
			var cand_t := origin + Vector2i(dx, dy)
			if ColonyJobScanner.has_tree_at(sim, cand_t, 0):
				tree_tile = cand_t
				break
		if tree_tile.x != 2147483647:
			break
	_assert(tree_tile.x != 2147483647, "Found tree tile for Logging Zone test")
	if tree_tile.x != 2147483647:
		scene.zones.paint_rect(tree_tile - Vector2i(1, 1), tree_tile + Vector2i(1, 1), ZoneManager.ZoneType.FORESTRY, 0)
		var q_cnt := ColonyJobRunner.queue_forestry_jobs(sim, scene.zones, scene.scheduler, 0)
		_assert(q_cnt >= 1 and not scene.scheduler.get_tickets_at_tile(tree_tile).is_empty(), "Logging Zone queues CHOP_TREE ticket for trees inside zone")

	# 4. Exploration survivor join request notification (Accept / Decline)
	scene.pending_wanderers.clear()
	var offer: ColonistPawn = scene.check_exploration_survivor_offer(30)
	_assert(offer != null and scene.pending_wanderers.has(offer), "Exploring new area triggers survivor join request notification")
	scene.decline_wanderer(offer)
	_assert(not scene.pending_wanderers.has(offer) and scene.colonists.size() == 1, "Declining join request removes candidate without recruiting")

	var offer2: ColonistPawn = scene.check_exploration_survivor_offer(30)
	_assert(offer2 != null, "Second exploration wave triggers another join request")
	if offer2 != null:
		offer2.recruit_requirement = {}
		scene.accept_wanderer(offer2)
		_assert(scene.colonists.size() == 2 and scene.pending_wanderers.is_empty(), "Accepting join request recruits survivor")

	scene.queue_free()
	await process_frame
	if failures.is_empty():
		print("ALL GAMEPLAY PACK TESTS PASSED")
		quit(0)
	else:
		quit(1)
