extends SceneTree

const MapScript := preload("res://scripts/world/world_m3_map.gd")


func _fail(msg: String) -> void:
	push_error("FACTIONS TEST FAILED: " + msg)
	quit(1)


func _assert(cond: bool, msg: String) -> void:
	if not cond:
		_fail(msg)


func _init() -> void:
	var scene: Node2D = MapScript.new()
	get_root().add_child(scene)
	await process_frame

	var sim: WorldSimulation = scene.sim
	var base_tile: Vector2i = scene.pawn.get_tile_coords()

	# Add 2 more colonists (total 3)
	var p2: ColonistPawn = ColonistPawn.new("colonist_02", "Mai", scene.pawn.pos.duplicate_pos(), 1)
	var p3: ColonistPawn = ColonistPawn.new("colonist_03", "Bao", scene.pawn.pos.duplicate_pos(), 2)
	scene.colonists.append(p2)
	scene.colonists.append(p3)

	# 1. Trade with Tram Y Te Thu Duc (5 wood -> 2 medkit)
	scene.zones.paint_rect(base_tile, base_tile, ZoneManager.ZoneType.STOCKPILE, 0)
	sim.spawn_ground_item("wood", 5, base_tile, 0)
	var rep_before: int = int((scene.factions_mgr.factions["tram_yte_thu_duc"] as Dictionary).get("relation", 0))
	var tr_res: Dictionary = scene.factions_mgr.trade_with_faction("tram_yte_thu_duc", "wood", 5, "medkit", 2, sim, base_tile, 0)
	_assert(bool(tr_res.get("ok", false)), "Trade should succeed with 5 wood")
	var ledger_tr: Dictionary = sim.get_colony_resource_ledger(scene.zones).get("total", {}) as Dictionary
	_assert(int(ledger_tr.get("medkit", 0)) >= 2, "Trade should grant 2 medkits")
	var rep_after: int = int((scene.factions_mgr.factions["tram_yte_thu_duc"] as Dictionary).get("relation", 0))
	_assert(rep_after > rep_before, "Trade should increase faction relation")

	# 2. Dispatch 2 colonists on Medical Run -> leaves only 1 defender at base
	_assert(scene.factions_mgr.get_available_defenders(scene.colonists).size() == 3, "Should start with 3 available defenders")
	var exp_res: Dictionary = scene.factions_mgr.start_expedition("medical_run", [p2, p3], base_tile, 0, scene.scheduler)
	_assert(bool(exp_res.get("ok", false)), "Should dispatch 2 colonists on medical_run")
	_assert(p2.on_expedition and p3.on_expedition, "Dispatched colonists should have on_expedition=true")
	_assert(scene.factions_mgr.get_available_defenders(scene.colonists).size() == 1, "Base should only have 1 available defender while 2 are away")

	# Step 46 seconds -> expedition returns with +4 medkit & +4 food
	var med_before_exp: int = int(ledger_tr.get("medkit", 0))
	scene.factions_mgr.step_expeditions(46.0, sim, scene.colonists)
	_assert(not p2.on_expedition and not p3.on_expedition, "Colonists should return from expedition")
	_assert(scene.factions_mgr.get_available_defenders(scene.colonists).size() == 3, "Base should have 3 defenders again after return")
	var ledger_ret: Dictionary = sim.get_colony_resource_ledger(scene.zones).get("total", {}) as Dictionary
	_assert(int(ledger_ret.get("medkit", 0)) == med_before_exp + 4, "Medical run should return +4 medkits")

	# 3. Serialization
	var saved: Dictionary = scene.factions_mgr.to_dict()
	var restored: FactionExpeditionManager = FactionExpeditionManager.new()
	restored.from_dict(saved)
	_assert(int((restored.factions["tram_yte_thu_duc"] as Dictionary).get("relation", 0)) == rep_after + 10, "Faction relation should survive serialization")

	print("COLONY FACTIONS TEST PASSED: Faction trade, 2-pawn expedition reducing base defenders, return rewards & serialization verified.")
	quit(0)
