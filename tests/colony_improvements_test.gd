extends SceneTree

const MapScene := preload("res://scenes/world_m3_map.tscn")
const Templates := preload("res://src/colony/building/building_templates.gd")
const VehicleRenderer := preload("res://src/world/render/world_vehicle_renderer.gd")
const IsoRenderer := preload("res://src/world/render/world_iso_renderer.gd")
const BuildingRenderer := preload("res://src/world/render/world_building_renderer.gd")
const JobTicket := preload("res://src/colony/jobs/job_ticket.gd")

var failures: Array[String] = []


func _assert(cond: bool, msg: String) -> void:
	if not cond:
		failures.append(msg)
		printerr("FAILED: ", msg)


func _init() -> void:
	call_deferred("_run")


func _run() -> void:
	var scene := MapScene.instantiate()
	root.add_child(scene)
	await process_frame
	await process_frame

	var sim = scene.sim
	var origin: Vector2i = scene.pawn.get_tile_coords()
	var base := origin + Vector2i(4, 0)
	for dy in range(-2, 10):
		for dx in range(-2, 14):
			sim.streamer.set_tile_override(sim.region_id, base.x + dx, base.y + dy, 0, ChunkData.TileType.GRASS)
			sim.streamer.mark_tree_cleared(sim.region_id, base.x + dx, base.y + dy, 0)

	# 1. AoE Top Resource Bar: only deposited items in Stockpile count, and building deducts them
	var stock_tile := base + Vector2i(0, 0)
	scene.zones.paint_rect(stock_tile, stock_tile + Vector2i(1, 1), ZoneManager.ZoneType.STOCKPILE)
	sim.spawn_ground_item("wood", 25, base + Vector2i(8, 8), 0)
	var ledger_before: Dictionary = sim.get_colony_resource_ledger(scene.zones)
	var sp_before: Dictionary = ledger_before.get("stockpile", {}) as Dictionary
	var tot_before: Dictionary = ledger_before.get("total", {}) as Dictionary
	_assert(int(sp_before.get("wood", 0)) == 0, "Loose ground wood outside stockpile must NOT count in AoE bar (stockpile)")
	_assert(int(tot_before.get("wood", 0)) >= 25, "Total ledger should still track loose ground wood")

	sim.spawn_ground_item("wood", 100, stock_tile, 0)
	var sp_after_deposit: Dictionary = sim.get_colony_resource_ledger(scene.zones).get("stockpile", {}) as Dictionary
	_assert(int(sp_after_deposit.get("wood", 0)) == 100, "Deposited wood in Stockpile should count in AoE bar")

	# 2. Per-chunk GPU RID cache & zoom cap [0.50, 2.50] with zero chunk rebakes during zoom
	scene.isometric_mode = true
	scene.set_zoom_target(0.10, Vector2(640, 360))
	_assert(is_equal_approx(scene.target_zoom_level, scene.MIN_LOCAL_ZOOM), "Zoom target clamps to MIN_LOCAL_ZOOM (0.50)")
	scene.zoom_level = 0.50
	scene.queue_redraw()
	await process_frame
	await process_frame
	_assert(not scene.chunk_render_cache.is_empty(), "Per-chunk GPU RID cache should populate for visible chunks")
	_assert(scene.obj_pos.is_empty(), "Per-chunk GPU cache should keep obj_pos empty")
	var rev_before: int = scene.chunk_cache_rev
	scene.zoom_level = 1.60
	scene.queue_redraw()
	await process_frame
	_assert(scene.chunk_cache_rev == rev_before, "Zooming between 0.50 and 1.60 should not invalidate chunk GPU cache")
	scene.zoom_level = 1.0
	scene.queue_redraw()
	await process_frame

	# 2b. Bottom-right Minimap click pans camera
	var vp_mm: Vector2 = scene.get_viewport_rect().size
	var mm_pt: Vector2 = scene.minimap.get_map_rect(vp_mm).position + Vector2(18, 18)
	var cam_before_mm: WorldPosition = scene.camera_focus_world_pos.duplicate_pos()
	scene._focus_camera(scene.minimap.screen_to_world_pos(mm_pt, scene, vp_mm))
	_assert(scene.camera_focus_world_pos.distance_meters_to(cam_before_mm) > 5.0, "Minimap click should pan camera to clicked neighborhood position")

	# 3. Prefab BuildingTemplates: validation, rotation, cost, autonomous build & EnclosedRoomDetector roof
	var tpl_id := "tpl_cap4_small"
	var tpl: Dictionary = Templates.get_template(tpl_id)
	var cost: Dictionary = Templates.get_template_cost(tpl_id)
	_assert(not tpl.is_empty() and int(cost.get("wood", 0)) > 0, "Template tpl_cap4_small should exist with positive wood cost")
	var sz0: Vector2i = Templates.get_template_size(tpl_id, 0)
	var sz1: Vector2i = Templates.get_template_size(tpl_id, 1)
	_assert(sz0 == Vector2i(4, 4) and sz1 == Vector2i(4, 4), "Small house 4x4 should report 4x4 footprint")

	var house_origin := base + Vector2i(3, 1)
	var val: Dictionary = Templates.validate_template_placement(sim, scene.blueprints, scene.power_mgr, tpl_id, house_origin, 0, 0)
	_assert(bool(val.get("ok", false)), "Template placement on clear grass should be valid")

	var res: Dictionary = Templates.place_template(sim, scene.blueprints, scene.scheduler, scene.power_mgr, tpl_id, house_origin, 0, 0)
	_assert(bool(res.get("ok", false)) and int(res.get("placed", 0)) >= 12, "place_template should place perimeter walls, door, and floor blueprints")

	scene.pawn.hunger = 95.0
	scene.pawn.rest = 95.0
	var done_all := false
	for _s in range(1800):
		scene._step_colonist(0.1)
		scene.pawn.hunger = 95.0
		scene.pawn.rest = 95.0
		if scene.blueprints.blueprints.is_empty():
			done_all = true
			break
	_assert(done_all, "Colonist should autonomously haul deposited wood and finish building prefab house")
	var sp_after_build: Dictionary = sim.get_colony_resource_ledger(scene.zones).get("stockpile", {}) as Dictionary
	_assert(int(sp_after_build.get("wood", 0)) < 100, "Deposited wood in Stockpile should decrease after prefab construction")

	scene.room_detector.recompute_rooms_around(sim, house_origin, 0)
	var interior_tile := house_origin + Vector2i(1, 1)
	_assert(scene.room_detector.has_roof_at(interior_tile), "Enclosed prefab house should register roof in EnclosedRoomDetector")

	# 4. WorldBuildingRenderer wall mask, actor scale 0.64, tall_buildings <= 3
	_assert(absf(VehicleRenderer.ACTOR_SCALE - 0.64) < 0.001, "ACTOR_SCALE should be 0.64 for realistic human-to-house proportions")
	_assert(BuildingRenderer.is_wall_like(ChunkData.TileType.WALL, ""), "TileType.WALL should be recognized as wall-like")
	var dummy_chunk := ChunkData.new(ChunkKey.new(sim.region_id, 0, 0, 0))
	dummy_chunk.entities.append({"role": "building", "bounds": Rect2i(0, 0, 12, 12), "meta": {"inferred_levels": true}})
	var tb: Array[Dictionary] = IsoRenderer.tall_buildings(dummy_chunk)
	_assert(tb.size() == 1 and int(tb[0].get("levels", 0)) <= 3, "tall_buildings should cap inferred levels at 3")

	# 5. Vehicles disabled
	_assert(not VehicleRenderer.VEHICLES_ENABLED, "VEHICLES_ENABLED should be false")
	_assert(VehicleRenderer.collect_visible_vehicles(scene, Rect2i(origin - Vector2i(10, 10), Vector2i(20, 20))).is_empty(), "collect_visible_vehicles should return empty array")

	scene.queue_free()
	await process_frame
	if failures.is_empty():
		print("ALL COLONY IMPROVEMENTS TESTS PASSED")
		quit(0)
	else:
		quit(1)
