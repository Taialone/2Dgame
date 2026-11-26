extends SceneTree

const MapScript := preload("res://scripts/world/world_m3_map.gd")
const VehicleRenderer := preload("res://src/world/render/world_vehicle_renderer.gd")
const JobScanner := preload("res://src/colony/jobs/colony_job_scanner.gd")


func _fail(msg: String) -> void:
	push_error("TASK 4 TEST FAILED: " + msg)
	quit(1)


func _assert(cond: bool, msg: String) -> void:
	if not cond:
		_fail(msg)


func _prepare_flat_arena(scene: Node2D, base: Vector2i, w: int, h: int, road_tiles: Array[Vector2i] = []) -> void:
	var sim: WorldSimulation = scene.sim
	var cks: Dictionary = {}
	for py in range(h):
		for px in range(w):
			var c: Vector2i = base + Vector2i(px, py)
			var t_type: int = ChunkData.TileType.ROAD if road_tiles.has(c) else ChunkData.TileType.GRASS
			sim.streamer.set_tile_override(sim.region_id, c.x, c.y, 0, t_type)
			sim.streamer.mark_tree_cleared(sim.region_id, c.x, c.y, 0)
			var ck := WorldPosition.from_meters(sim.region_id, float(c.x) + 0.5, float(c.y) + 0.5, 0).to_chunk_key()
			cks[ck.to_id()] = ck
	for ck: ChunkKey in cks.values():
		ChunkColliderBuilder.rebuild_chunk_collider_and_nav(sim, ck, scene.physics_root, scene.chunk_bodies)


func _init() -> void:
	var scene: Node2D = MapScript.new()
	get_root().add_child(scene)
	await process_frame

	var sim: WorldSimulation = scene.sim
	var base: Vector2i = scene.pawn.get_tile_coords() - Vector2i(2, 2)
	var v1_tile: Vector2i = base + Vector2i(5, 1)
	var v2_tile: Vector2i = base + Vector2i(6, 1)
	_prepare_flat_arena(scene, base, 14, 10, [v1_tile, v2_tile])
	scene.pawn.pos = WorldPosition.from_meters(sim.region_id, float(base.x) + 2.5, float(base.y) + 2.5, 0)
	scene.pawn.hunger = 95.0
	scene.pawn.rest = 95.0
	scene.pawn.morale = 95.0
	scene.pawn.profession = "engineer"

	# Clear starter ground items for deterministic assertions
	sim.streamer.ground_items.clear()
	scene.scheduler.clear()
	scene.power_mgr.active_research_id = ""

	# 1. Illogical recipe removed, modern recipes added
	_assert(not ProductionBillManager.RECIPES.has("smelt_scrap"), "Illogical smelt_scrap recipe must be removed")
	var wb_recipes: Array[Dictionary] = ProductionBillManager.get_recipes_for_station("workbench")
	var rec_ids: Array[String] = []
	for r: Dictionary in wb_recipes:
		rec_ids.append(String(r.get("id", "")))
	_assert(not rec_ids.has("smelt_scrap"), "Workbench recipes must not list smelt_scrap")
	_assert(rec_ids.has("craft_ammo") and rec_ids.has("craft_cloth_vest") and rec_ids.has("craft_toolkit"), "Modern recipes should exist")

	# 2. Modern ledger initializes all 10 resource types
	var empty_tot: Dictionary = sim.get_colony_resource_ledger(scene.zones).get("total", {}) as Dictionary
	for k: String in ["wood", "scrap", "components", "fuel", "ammo", "medkit", "cloth", "food", "meal", "area_map"]:
		_assert(empty_tot.has(k), "Modern ledger missing key: " + k)

	# 3. Modern crafting bills end-to-end (craft_ammo & craft_cloth_vest)
	var wb_tile: Vector2i = base + Vector2i(1, 2)
	sim.streamer.set_placed_structure(sim.region_id, wb_tile.x, wb_tile.y, 0, {
		"id": "workbench", "label": "Workbench", "tile_x": wb_tile.x, "tile_y": wb_tile.y, "floor_id": 0, "blocks_movement": true
	})
	sim.spawn_ground_item("scrap", 3, base + Vector2i(2, 3), 0)
	sim.spawn_ground_item("components", 1, base + Vector2i(2, 3), 0)
	sim.spawn_ground_item("cloth", 3, base + Vector2i(3, 3), 0)
	scene.bills.add_bill("craft_ammo", wb_tile, 0, ProductionBillManager.BillMode.DO_X_TIMES, 1)
	scene.bills.add_bill("craft_cloth_vest", wb_tile, 0, ProductionBillManager.BillMode.DO_X_TIMES, 1)

	for _s in range(400):
		scene._step_colonist(0.1)
		scene.pawn.hunger = 95.0
		scene.pawn.rest = 95.0
		var cur_t: Dictionary = sim.get_colony_resource_ledger(scene.zones).get("total", {}) as Dictionary
		if int(cur_t.get("ammo", 0)) >= 6 and int(cur_t.get("cloth_vest", 0)) >= 1:
			break

	var after_craft: Dictionary = sim.get_colony_resource_ledger(scene.zones).get("total", {}) as Dictionary
	_assert(int(after_craft.get("ammo", 0)) >= 6, "craft_ammo should produce +6 ammo")
	_assert(int(after_craft.get("cloth_vest", 0)) >= 1, "craft_cloth_vest should produce +1 cloth_vest")

	# 4. Vehicle Salvage yields scrap + components + fuel (+ ammo for police car) and removes vehicle
	var police_veh := {
		"vehicle_id": "test_car_police",
		"tile": v1_tile,
		"world_m": Vector2(float(v1_tile.x) + 0.5, float(v1_tile.y) + 0.5),
		"tex_id": "car_police",
		"flip": false,
	}
	var moto_veh := {
		"vehicle_id": "test_moto_red",
		"tile": v2_tile,
		"world_m": Vector2(float(v2_tile.x) + 0.5, float(v2_tile.y) + 0.5),
		"tex_id": "motorbike_red",
		"flip": false,
	}
	scene.parked_vehicles["test_car_police"] = police_veh
	scene.parked_vehicles["test_moto_red"] = moto_veh
	var vis_before := VehicleRenderer.collect_visible_vehicles(scene, Rect2i(base, Vector2i(14, 10)))
	_assert(vis_before.is_empty(), "Street vehicle rendering should be empty while VEHICLES_ENABLED == false")

	var t_sv1 := JobScanner.designate_salvage_vehicle(sim, scene.scheduler, police_veh, 0)
	var t_sv2 := JobScanner.designate_salvage_vehicle(sim, scene.scheduler, moto_veh, 0)
	_assert(t_sv1 != null and t_sv2 != null, "Should designate salvage tickets for vehicles")

	for _s in range(450):
		scene._step_colonist(0.1)
		scene.pawn.hunger = 95.0
		scene.pawn.rest = 95.0
		if t_sv1.status == JobTicket.Status.COMPLETED and t_sv2.status == JobTicket.Status.COMPLETED:
			break

	_assert(t_sv1.status == JobTicket.Status.COMPLETED and t_sv2.status == JobTicket.Status.COMPLETED, "Both salvage tickets should complete")
	_assert(bool(sim.streamer.get_entity_delta("veh:test_car_police").get("salvaged", false)), "Salvaged delta should be persisted for car")
	var vis_after := VehicleRenderer.collect_visible_vehicles(scene, Rect2i(base, Vector2i(14, 10)))
	for rv: Dictionary in vis_after:
		var rvid := String(rv.get("vehicle_id", ""))
		_assert(rvid != "test_car_police" and rvid != "test_moto_red", "Salvaged vehicles must not remain visible")
	var after_salv: Dictionary = sim.get_colony_resource_ledger(scene.zones).get("total", {}) as Dictionary
	_assert(int(after_salv.get("scrap", 0)) >= 9, "Police car + motorbike salvage should yield >= 9 scrap")
	_assert(int(after_salv.get("components", 0)) >= 3, "Salvage should yield >= 3 components")
	_assert(int(after_salv.get("fuel", 0)) >= 5, "Salvage should yield >= 5 fuel")
	_assert(int(after_salv.get("ammo", 0)) >= 10, "Police car salvage should yield +4 extra ammo")

	# 5. Building Scavenge yields modern POI loot and blocks duplicate scavenge
	var bldg_tile: Vector2i = base + Vector2i(8, 3)
	var bldg_ent := {
		"entity_id": "test_gas_bldg_1",
		"kind": "building",
		"role": "building",
		"poi_role": "industrial",
		"bounds": Rect2i(bldg_tile, Vector2i(3, 3)),
	}
	var sc_ticket := JobScanner.designate_scavenge_building(sim, scene.scheduler, bldg_ent, bldg_tile, 0)
	_assert(sc_ticket != null, "Should create scavenge ticket for unlooted building")
	for _s in range(400):
		scene._step_colonist(0.1)
		scene.pawn.hunger = 95.0
		scene.pawn.rest = 95.0
		if sc_ticket.status == JobTicket.Status.COMPLETED:
			break
	_assert(sc_ticket.status == JobTicket.Status.COMPLETED, "Scavenge ticket should complete")
	_assert(bool(sim.streamer.get_entity_delta("bldg:test_gas_bldg_1").get("looted", false)), "Building should be marked looted")
	_assert(JobScanner.designate_scavenge_building(sim, scene.scheduler, bldg_ent, bldg_tile, 0) == null, "Already looted building must reject re-scavenge")
	var after_scav: Dictionary = sim.get_colony_resource_ledger(scene.zones).get("total", {}) as Dictionary
	_assert(int(after_scav.get("fuel", 0)) >= 11, "Industrial scavenge should add +6 fuel")

	# 6. Generator prefers Fuel (+240s) over Wood (+120s), then falls back cleanly to Wood
	var gen_tile: Vector2i = base + Vector2i(1, 5)
	sim.streamer.set_placed_structure(sim.region_id, gen_tile.x, gen_tile.y, 0, {
		"id": "generator", "label": "Generator", "tile_x": gen_tile.x, "tile_y": gen_tile.y, "floor_id": 0, "blocks_movement": true, "fuel_sec": 0.0
	})
	sim.streamer.ground_items.clear()
	sim.spawn_ground_item("fuel", 1, base + Vector2i(2, 5), 0)
	sim.spawn_ground_item("wood", 4, base + Vector2i(3, 5), 0)
	for _s in range(300):
		scene._step_colonist(0.1)
		scene.pawn.hunger = 95.0
		scene.pawn.rest = 95.0
		if float(sim.streamer.get_placed_structure(sim.region_id, gen_tile.x, gen_tile.y, 0).get("fuel_sec", 0.0)) >= 200.0:
			break
	var fuel_after_gas: float = float(sim.streamer.get_placed_structure(sim.region_id, gen_tile.x, gen_tile.y, 0).get("fuel_sec", 0.0))
	_assert(fuel_after_gas >= 220.0, "Generator should prefer fuel (+240s), got %.1f" % fuel_after_gas)

	var gen_dict := sim.streamer.get_placed_structure(sim.region_id, gen_tile.x, gen_tile.y, 0)
	gen_dict["fuel_sec"] = 0.0
	for _s in range(300):
		scene._step_colonist(0.1)
		scene.pawn.hunger = 95.0
		scene.pawn.rest = 95.0
		if float(sim.streamer.get_placed_structure(sim.region_id, gen_tile.x, gen_tile.y, 0).get("fuel_sec", 0.0)) >= 100.0:
			break
	var fuel_after_wood: float = float(sim.streamer.get_placed_structure(sim.region_id, gen_tile.x, gen_tile.y, 0).get("fuel_sec", 0.0))
	_assert(fuel_after_wood >= 100.0, "Generator should fall back to wood (+120s) when out of fuel")

	print("COLONY TASK 4 TEST PASSED: Modern ledger, no smelt_scrap, modern bills, vehicle salvage, building scavenge & fuel/wood generator refuel verified.")
	quit(0)
