extends SceneTree

const MapScript := preload("res://scripts/world/world_m3_map.gd")
const Controls := preload("res://src/colony/ui/colony_input_controller.gd")
const Stepper := preload("res://src/colony/pawn/colonist_sim_stepper.gd")
const Adapter := preload("res://src/colony/building/building_adapter.gd")
const SaveManager := preload("res://src/colony/save/colony_save_manager.gd")

var failures: Array[String] = []


func _assert(cond: bool, msg: String) -> void:
	if not cond:
		failures.append(msg)
		printerr("FAILED: ", msg)


func _init() -> void:
	call_deferred("_run")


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
	leader.pos = WorldPosition.from_meters(sim.region_id, float(origin.x) + 0.5, float(origin.y) + 0.5, 0)

	# 1. Pillar 1: Adapt Existing Building (Infection Free Zone)
	var bldg := Adapter.find_building_at_tile(sim, Vector2i(-4, 0), 0)
	if bldg.is_empty():
		for ck_raw in sim.streamer.loaded_chunks.keys():
			var ch: ChunkData = sim.streamer.loaded_chunks[ck_raw] as ChunkData
			if ch == null:
				continue
			for ent: Dictionary in ch.entities:
				if String(ent.get("kind", ent.get("role", ""))) == "building":
					var rect := Adapter._building_bounds_rect(ent)
					if rect.size.x > 0 and rect.size.y > 0:
						for ty in range(rect.position.y, rect.end.y):
							for tx in range(rect.position.x, rect.end.x):
								var found := Adapter.find_building_at_tile(sim, Vector2i(tx, ty), 0)
								if not found.is_empty():
									bldg = found
									break
							if not bldg.is_empty():
								break
				if not bldg.is_empty():
					break
			if not bldg.is_empty():
				break
	_assert(not bldg.is_empty(), "Found fixture building to adapt")
	if bldg.is_empty():
		quit(1)
		return
	var stock_t := origin + Vector2i(1, 0)
	scene.zones.paint_rect(stock_t, stock_t, ZoneManager.ZoneType.STOCKPILE, 0)
	sim.spawn_ground_item("wood", 25, stock_t, 0)
	sim.spawn_ground_item("scrap", 6, stock_t, 0)
	var adapt_res := Adapter.adapt_building(scene, bldg, "workshop", 0)
	_assert(bool(adapt_res.get("ok", false)), "BuildingAdapter adapts building into Workshop")
	var bdelta := sim.streamer.get_entity_delta(String(bldg["entity_id"]))
	_assert(String(bdelta.get("adapted_role", "")) == "workshop" and String(bdelta.get("adapted_badge", "")) == "WORKSHOP", "Adapted role persisted in entity_deltas")

	var save_p := "user://test_four_pillars.json"
	var bak_p := "user://test_four_pillars.bak.json"
	SaveManager.save_to_file(scene, save_p, bak_p)
	var load_r := SaveManager.load_from_file(scene, save_p, bak_p)
	_assert(bool(load_r.get("ok", false)) and String(scene.sim.streamer.get_entity_delta(String(bldg["entity_id"])).get("adapted_role", "")) == "workshop", "Adapted building persists across Save/Load")
	for p_clean: String in [save_p, bak_p]:
		if FileAccess.file_exists(p_clean):
			DirAccess.remove_absolute(ProjectSettings.globalize_path(p_clean))
	leader = scene.pawn
	sim = scene.sim

	# 2. Pillar 2: Project Zomboid Noise Ripples & Door Barricade
	var door_t := origin + Vector2i(2, 0)
	sim.streamer.set_tile_override(sim.region_id, door_t.x, door_t.y, 0, ChunkData.TileType.DOOR_OPEN)
	var bar_res := Stepper.barricade_door_at(scene, leader, door_t)
	_assert(bool(bar_res.get("ok", false)) and int(bar_res.get("hp", 0)) >= 280, "Barricading door adds +180 HP and consumes 2 wood")
	_assert(sim.streamer.get_tile_at(sim.region_id, door_t.x, door_t.y, 0) == ChunkData.TileType.DOOR_CLOSED, "Barricading closes open door")
	_assert(not scene.noise_ripples.is_empty(), "Barricading emits visible noise ripple")
	sim.streamer.set_tile_override(sim.region_id, door_t.x, door_t.y, 0, ChunkData.TileType.GRASS)

	# 3. Pillar 3: RimWorld Overhead Status Hint & Clear Area Order
	var bp_t := origin + Vector2i(3, 2)
	scene.blueprints.place_blueprint(sim.region_id, bp_t, BlueprintManager.BuildableKind.METAL_WALL, 0)
	var t_bp := scene.scheduler.create_ticket(JobTicket.JobType.CONSTRUCT_BLUEPRINT, WorldPosition.from_meters(sim.region_id, float(bp_t.x) + 0.5, float(bp_t.y) + 0.5, 0), 2.0, {"tile": bp_t, "floor_id": 0})
	scene.scheduler.force_assign_ticket(leader, t_bp)
	ColonyJobRunner.step_pawn_autonomous_job(leader, sim, scene.zones, scene.blueprints, scene.scheduler, scene.room_detector, scene.physics_root, scene.chunk_bodies, 0.1)
	_assert(leader.status_hint != "", "Missing materials sets overhead status_hint on pawn")
	leader.status_hint = ""
	leader.current_job_id = ""

	scene.placement = "clear_area"
	scene.designation_start_tile = origin + Vector2i(4, 0)
	Controls.designate_rect(scene, origin + Vector2i(6, 2))
	_assert(leader.is_drafted and leader.tactical_order == ColonistPawn.TacticalOrder.ATTACK_MOVE, "Clear Area order drafts defenders and issues ATTACK_MOVE")
	leader.set_drafted(false)

	# 4. Pillar 4: State of Decay 2 Direct Control Switching & Auto Drop-Off at Stockpile
	var p2: ColonistPawn = scene.recruit_survivor({"entity_id": "sod_p2", "display_name": "Lan"}, origin + Vector2i(1, 2))
	_assert(p2 != null, "Recruited second colonist for Direct Control switching")
	Controls.toggle_commander_mode(scene)
	_assert(scene.commander_mode and scene.get_direct_controlled_pawn() == leader, "Direct Control starts on selected Leader")
	var switched := Controls.cycle_direct_control_pawn(scene)
	_assert(switched == p2 and scene.get_direct_controlled_pawn() == p2 and not leader.player_controlled and p2.player_controlled, "Switching Direct Control hands Leader back to AI and controls second colonist")

	p2.add_inventory_item("scrap", 15)
	p2.pos = WorldPosition.from_meters(sim.region_id, float(stock_t.x) + 0.5, float(stock_t.y) + 0.5, 0)
	var dropped := Stepper.try_auto_dropoff_inventory(scene, p2)
	_assert(dropped == 15 and p2.inventory.is_empty(), "Walking onto Stockpile auto-deposits inventory items")
	Controls.toggle_commander_mode(scene)

	scene.queue_free()
	await process_frame
	if failures.is_empty():
		print("ALL FOUR PILLARS TESTS PASSED")
		quit(0)
	else:
		quit(1)
