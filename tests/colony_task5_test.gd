extends SceneTree

const MapScript := preload("res://scripts/world/world_m3_map.gd")
const Exploration := preload("res://src/colony/director/colony_exploration.gd")
const OsmStreamer := preload("res://src/world/streaming/osm_on_demand_streamer.gd")


func _fail(msg: String) -> void:
	push_error("TASK 5 TEST FAILED: " + msg)
	quit(1)


func _assert(cond: bool, msg: String) -> void:
	if not cond:
		_fail(msg)


func _prepare_corridor(scene: Node2D, start: Vector2i, length_x: int, half_w: int = 2, as_road: bool = false) -> void:
	var sim: WorldSimulation = scene.sim
	var cks: Dictionary = {}
	for dx in range(-4, length_x + 5):
		for dy in range(-half_w, half_w + 1):
			var c: Vector2i = start + Vector2i(dx, dy)
			var tt: int = ChunkData.TileType.ROAD if (as_road and dy == 0 and dx >= 0 and dx <= length_x) else ChunkData.TileType.GRASS
			sim.streamer.set_tile_override(sim.region_id, c.x, c.y, 0, tt)
			sim.streamer.mark_tree_cleared(sim.region_id, c.x, c.y, 0)
			var ck := WorldPosition.from_meters(sim.region_id, float(c.x) + 0.5, float(c.y) + 0.5, 0).to_chunk_key()
			cks[ck.to_id()] = ck
	for ck: ChunkKey in cks.values():
		sim.streamer.get_chunk(sim.region_id, ck.cx, ck.cy, 0)
		ChunkColliderBuilder.rebuild_chunk_collider_and_nav(sim, ck, scene.physics_root, scene.chunk_bodies)


func _init() -> void:
	var scene: Node2D = MapScript.new()
	get_root().add_child(scene)
	await process_frame

	var sim: WorldSimulation = scene.sim
	var origin: Vector2i = scene.pawn.get_tile_coords()
	_prepare_corridor(scene, origin, 48, 3, true)
	scene.pawn.pos = WorldPosition.from_meters(sim.region_id, float(origin.x) + 0.5, float(origin.y) + 0.5, 0)
	scene.pawn.hunger = 95.0
	scene.pawn.rest = 95.0
	scene.pawn.morale = 95.0
	scene.exploration.clear()
	scene.exploration.refresh_visibility(sim, scene.colonists)

	# 1. Fog of War states & zombie culling
	var far_tile: Vector2i = origin + Vector2i(90, 0)
	_assert(scene.exploration.get_tile_fog_state(origin) == Exploration.FogState.VISIBLE, "Origin tile should be VISIBLE")
	_assert(scene.exploration.get_tile_fog_state(far_tile) == Exploration.FogState.UNEXPLORED, "Far tile should start UNEXPLORED")
	_assert(not scene.exploration.is_tile_visible(origin + Vector2i(40, 0)), "Distant tile should not be live-visible")

	# Move colonist away -> origin becomes EXPLORED (not VISIBLE)
	scene.pawn.pos = WorldPosition.from_meters(sim.region_id, float(origin.x + 28) + 0.5, float(origin.y) + 0.5, 0)
	scene.exploration.refresh_visibility(sim, scene.colonists)
	_assert(scene.exploration.get_tile_fog_state(origin) == Exploration.FogState.EXPLORED, "Visited tile after leaving should become EXPLORED shroud")
	_assert(not scene.exploration.is_tile_visible(origin), "Visited tile after leaving must not show live zombies")

	# Vision radius bonuses (Scout, Binoculars, Watchtower)
	scene.pawn.pos = WorldPosition.from_meters(sim.region_id, float(origin.x) + 0.5, float(origin.y) + 0.5, 0)
	_assert(is_equal_approx(Exploration.get_pawn_vision_radius_m(scene.pawn), 16.0), "Base vision should be 16m")
	var scout := ColonistPawn.new("colonist_scout", "Linh", scene.pawn.pos.duplicate_pos(), 1)
	scout.profession = "scout"
	scout.role_title = "Scout"
	scout.hunger = 95.0
	scout.rest = 95.0
	_assert(is_equal_approx(Exploration.get_pawn_vision_radius_m(scout), 24.0), "Scout should gain +8m vision (24m)")
	scout.equip_item("utility", "binoculars")
	_assert(is_equal_approx(Exploration.get_pawn_vision_radius_m(scout), 32.0), "Scout with binoculars should have 32m vision")
	scene.colonists.append(scout)

	var wt_tile: Vector2i = origin + Vector2i(20, 0)
	sim.streamer.set_placed_structure(sim.region_id, wt_tile.x, wt_tile.y, 0, {
		"id": "watchtower", "label": "Watchtower", "tile_x": wt_tile.x, "tile_y": wt_tile.y, "floor_id": 0, "hp": 100
	})
	scene.exploration.refresh_visibility(sim, scene.colonists)
	_assert(scene.exploration.is_tile_visible(wt_tile + Vector2i(14, 0)), "Watchtower should provide live visibility around tower")
	sim.streamer.remove_placed_structure(sim.region_id, wt_tile.x, wt_tile.y, 0)

	# 2. Tier 1: Scout Recon physically clears fog along route
	var recon_target: Vector2i = origin + Vector2i(42, 0)
	scene.exploration.clear()
	scene.exploration.refresh_visibility(sim, scene.colonists)
	_assert(scene.exploration.get_tile_fog_state(recon_target) == Exploration.FogState.UNEXPLORED, "Recon target should start UNEXPLORED")
	var recon_res: Dictionary = Exploration.dispatch_scout_recon(scene, scout, recon_target)
	_assert(bool(recon_res.get("ok", false)), "Scout recon order should succeed")
	for _s in range(300):
		scene._step_colonist(0.15)
		scene.pawn.hunger = 95.0
		scout.hunger = 95.0
		scout.rest = 95.0
		if not scout.has_meta("recon_target_tile") and scene.exploration.is_tile_visible(recon_target):
			break
	_assert(scout.get_tile_coords().x >= origin.x + 36, "Scout should physically reach near recon target")
	_assert(scene.exploration.is_tile_visible(recon_target), "Scout recon must clear Fog of War at target")
	scout.pos = scene.pawn.pos.duplicate_pos()
	scout.clear_navigation()
	scout.remove_meta("recon_target_tile")

	# 3. Tier 2: Area Map reveals wide radius & marks loaded POIs
	var no_map: Dictionary = scene.exploration.use_area_map(sim, origin, 128.0, 0)
	_assert(not bool(no_map.get("ok", false)), "Using Area Map without item must fail cleanly")

	var poi_tile_med: Vector2i = origin + Vector2i(35, 0)
	var poi_tile_edu: Vector2i = origin + Vector2i(-25, 0)
	var ck_med := WorldPosition.from_meters(sim.region_id, float(poi_tile_med.x) + 0.5, float(poi_tile_med.y) + 0.5, 0).to_chunk_key()
	var ck_edu := WorldPosition.from_meters(sim.region_id, float(poi_tile_edu.x) + 0.5, float(poi_tile_edu.y) + 0.5, 0).to_chunk_key()
	var chunk_m := sim.streamer.get_chunk(sim.region_id, ck_med.cx, ck_med.cy, 0)
	var chunk_e := sim.streamer.get_chunk(sim.region_id, ck_edu.cx, ck_edu.cy, 0)
	_assert(chunk_m != null and chunk_e != null, "Target POI chunks should be loaded")
	chunk_m.add_entity({
		"entity_id": "poi_test_hosp", "kind": "building", "role": "building", "poi_role": "medical",
		"name": "Thu Duc Clinic", "bounds": Rect2i(poi_tile_med - Vector2i(2, 2), Vector2i(5, 5)),
	})
	chunk_e.add_entity({
		"entity_id": "poi_test_uni", "kind": "building", "role": "building", "poi_role": "education",
		"name": "UIT Library", "bounds": Rect2i(poi_tile_edu - Vector2i(2, 2), Vector2i(5, 5)),
	})

	scene.zones.paint_rect(origin, origin, ZoneManager.ZoneType.STOCKPILE, 0)
	sim.spawn_ground_item("area_map", 1, origin, 0)
	var use_res: Dictionary = scene.exploration.use_area_map(sim, origin, 128.0, 0)
	_assert(bool(use_res.get("ok", false)), "Using Area Map item should succeed")
	var tot_after_map: Dictionary = sim.get_colony_resource_ledger(scene.zones).get("total", {}) as Dictionary
	_assert(int(tot_after_map.get("area_map", 0)) == 0, "Using Area Map should consume 1 area_map")
	_assert(scene.exploration.is_tile_explored(origin + Vector2i(90, 0)), "Area Map should mark wide 128m radius as explored")
	_assert(scene.exploration.discovered_pois.has("poi_test_hosp") and scene.exploration.discovered_pois.has("poi_test_uni"), "Area Map should discover POIs in radius")

	# 4. OSM POI Classification & Loot Tables across all 5 categories
	_assert(OsmStreamer.classify_poi_role({"amenity": "hospital"}) == "medical", "Hospital -> medical")
	_assert(OsmStreamer.classify_poi_role({"shop": "supermarket"}) == "market", "Supermarket -> market")
	_assert(OsmStreamer.classify_poi_role({"amenity": "fuel"}) == "industrial", "Fuel -> industrial")
	_assert(OsmStreamer.classify_poi_role({"amenity": "university"}) == "education", "University -> education")
	_assert(OsmStreamer.classify_poi_role({"amenity": "police"}) == "security", "Police -> security")
	_assert(Exploration.get_poi_loot_table("medical").has("medkit"), "Medical POI loot should include medkit")
	_assert(Exploration.get_poi_loot_table("market").has("food"), "Market POI loot should include food")
	_assert(Exploration.get_poi_loot_table("industrial").has("fuel"), "Industrial POI loot should include fuel")
	_assert(Exploration.get_poi_loot_table("education").has("area_map"), "Education POI loot should include area_map")
	_assert(Exploration.get_poi_loot_table("security").has("ammo") and Exploration.get_poi_loot_table("security").has("pistol"), "Security POI loot should include ammo & weapon")

	# 5. Real Road POI Caravan Squad (drives out with fuel -> triggers security guards -> loots -> returns with cargo)
	var sec_tile: Vector2i = origin + Vector2i(22, 0)
	var sec_poi := {
		"building_id": "poi_test_police",
		"name": "Police Outpost",
		"poi_role": "security",
		"tile": sec_tile,
		"bounds": Rect2i(sec_tile - Vector2i(1, 1), Vector2i(3, 3)),
		"floor_id": 0,
		"looted": false,
	}
	sim.spawn_ground_item("fuel", 2, origin, 0)
	var z_before: int = scene.zombie_mgr.zombies.size()
	var car_res: Dictionary = scene.factions_mgr.start_poi_caravan(sec_poi, [scout], origin, 0, sim, scene.scheduler, scene.exploration, true)
	_assert(bool(car_res.get("ok", false)) and not bool(car_res.get("uses_vehicle", false)), "Caravan should start on foot while vehicles are disabled")
	_assert(scout.has_meta("in_caravan") and not scout.is_mounted(), "Caravan squad member should travel on foot & be marked in_caravan")

	var guard_seen := false
	for _s in range(450):
		scene._step_colonist(0.1)
		scene.factions_mgr.step_caravans(0.1, sim, scene.colonists, scene.exploration, scene.power_mgr, scene.zombie_mgr)
		scene.pawn.hunger = 95.0
		scout.hunger = 95.0
		scout.hp = scout.max_hp
		if scene.zombie_mgr.zombies.size() >= z_before + 2:
			guard_seen = true
		if scene.factions_mgr.active_caravans.is_empty():
			break

	_assert(guard_seen, "Security POI caravan should trigger guard zombies on arrival")
	_assert(scene.factions_mgr.active_caravans.is_empty(), "Caravan should return to base and complete")
	_assert(not scout.has_meta("in_caravan") and not scout.is_mounted(), "Caravan should clean up pawn mount & meta on return")
	_assert(bool(sim.streamer.get_entity_delta("bldg:poi_test_police").get("looted", false)), "Caravan should mark POI as looted")
	var ret_tot: Dictionary = sim.get_colony_resource_ledger(scene.zones).get("total", {}) as Dictionary
	_assert(int(ret_tot.get("ammo", 0)) >= 14 and int(ret_tot.get("pistol", 0)) >= 1, "Caravan should unload security POI cargo at base")

	# 6. Serialization round-trip
	var ex_dict: Dictionary = scene.exploration.to_dict()
	var ex_restored := Exploration.new()
	ex_restored.from_dict(ex_dict)
	_assert(ex_restored.is_tile_explored(origin + Vector2i(90, 0)), "Exploration serialization should preserve explored cells")
	_assert(ex_restored.discovered_pois.has("poi_test_hosp"), "Exploration serialization should preserve discovered POIs")

	var fac_dict: Dictionary = scene.factions_mgr.to_dict()
	var fac_restored := FactionExpeditionManager.new()
	fac_restored.from_dict(fac_dict)
	_assert(fac_restored.factions.has("tram_yte_thu_duc"), "Faction serialization should remain intact")

	print("COLONY TASK 5 TEST PASSED: Fog of War, visibility culling, Scout Recon, Area Map, OSM POI classification & road caravan loot verified.")
	quit(0)
