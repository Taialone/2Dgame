extends SceneTree

const MapScript := preload("res://scripts/world/world_m3_map.gd")
const RoleDirector := preload("res://src/colony/jobs/colony_role_director.gd")
const BuildingDemolisher := preload("res://src/colony/building/building_demolisher.gd")
const LeaderSquad := preload("res://src/colony/pawn/leader_squad_controller.gd")
const PortalManager := preload("res://src/world/gameplay/world_portal_manager.gd")
const SettlementMgrScript := preload("res://src/colony/director/settlement_manager.gd")
const WorkplaceMgrScript := preload("res://src/colony/building/workplace_manager.gd")
const AbstractColony := preload("res://src/colony/jobs/abstract_colony_sim.gd")
const Controls := preload("res://src/colony/ui/colony_input_controller.gd")
const GameI18n := preload("res://src/colony/ui/game_i18n.gd")


func _fail(msg: String) -> void:
	push_error("AFTERMATH DIRECTION TEST FAILED: " + msg)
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

	# 1. Global English names (no Vietnamese survivor/faction names)
	var forbidden := ["Minh", "Lan", "Huy", "Tú", "An", "Trạm Y Tế", "Chợ Nông Sản", "Xưởng Cơ Khí"]
	for arch: Dictionary in ApocalypseStoryteller.SURVIVOR_ARCHETYPES:
		var nm := String(arch.get("name", ""))
		for bad in forbidden:
			_assert(not nm.contains(bad), "Storyteller archetype name must be Global English, got: " + nm)
	for prof: Dictionary in ProceduralHouseGenerator.SURVIVOR_PROFILES:
		var nm2 := String(prof.get("name", ""))
		for bad in forbidden:
			_assert(not nm2.contains(bad), "House survivor profile name must be Global English, got: " + nm2)
	_assert(scene.factions_mgr.factions.has("ironjaw_raiders"), "Factions must include ironjaw_raiders")
	for f_raw: Variant in scene.factions_mgr.factions.values():
		var fnm := String((f_raw as Dictionary).get("name", ""))
		for bad in forbidden:
			_assert(not fnm.contains(bad), "Faction display name must be Global English, got: " + fnm)

	# 2. Soft-Specialization (1.4x primary, 0.75x universal fallback, auto wood quota)
	var eng := ColonistPawn.new("eng_1", "Marcus", scene.pawn.pos.duplicate_pos(), 1)
	eng.profession = "engineer"
	var med := ColonistPawn.new("med_1", "Elena", scene.pawn.pos.duplicate_pos(), 2)
	med.profession = "medic"
	_assert(is_equal_approx(RoleDirector.get_job_speed_multiplier(eng, JobTicket.JobType.CONSTRUCT_BLUEPRINT), 1.4), "Engineer construct speed must be 1.4x")
	_assert(is_equal_approx(RoleDirector.get_job_speed_multiplier(med, JobTicket.JobType.CHOP_TREE), 0.75), "Medic chop fallback speed must be 0.75x")
	_assert(is_equal_approx(RoleDirector.get_job_speed_multiplier(med, JobTicket.JobType.DECONSTRUCT), 0.75), "Medic deconstruct fallback speed must be 0.75x")
	_assert(is_equal_approx(RoleDirector.get_job_speed_multiplier(med, JobTicket.JobType.HAUL_ITEM), 0.75), "Medic haul fallback speed must be 0.75x")

	var tree_tile := base_tile + Vector2i(3, 0)
	sim.streamer.set_tile_override(sim.region_id, tree_tile.x, tree_tile.y, 0, ChunkData.TileType.GRASS)
	var tree_ck := WorldPosition.from_meters(sim.region_id, float(tree_tile.x) + 0.5, float(tree_tile.y) + 0.5, 0).to_chunk_key()
	var tree_chunk := sim.streamer.get_chunk(sim.region_id, tree_ck.cx, tree_ck.cy, 0)
	_assert(tree_chunk != null, "Tree chunk should be loaded")
	tree_chunk.add_entity({"entity_id": "test_tree_auto", "kind": "tree", "tile_x": tree_tile.x, "tile_y": tree_tile.y, "floor_id": 0})
	scene.scheduler.clear()
	var queued := RoleDirector.auto_queue_colony_quotas(sim, scene.zones, scene.scheduler, [scene.pawn], 0)
	_assert(queued >= 1, "Auto-director should queue CHOP_TREE without a Forestry zone")

	# 3. 1-Click Building Demolisher
	var b_eid := "test_demolish_house"
	var b_tx := base_tile.x + 6
	var b_ty := base_tile.y
	var b_ck := WorldPosition.from_meters(sim.region_id, float(b_tx) + 0.5, float(b_ty) + 0.5, 0).to_chunk_key()
	var b_chunk := sim.streamer.get_chunk(sim.region_id, b_ck.cx, b_ck.cy, 0)
	_assert(b_chunk != null, "Building chunk should be loaded")
	sim.streamer.set_tile_override(sim.region_id, b_tx, b_ty, 0, ChunkData.TileType.WALL)
	sim.streamer.set_tile_override(sim.region_id, b_tx + 1, b_ty, 0, ChunkData.TileType.WALL)
	sim.streamer.set_tile_override(sim.region_id, b_tx + 2, b_ty, 0, ChunkData.TileType.FLOOR)
	b_chunk.add_entity({
		"entity_id": b_eid,
		"kind": "building",
		"tile_x": b_tx,
		"tile_y": b_ty,
		"bounds": Rect2i(b_tx, b_ty, 3, 1),
	})
	var dem_res := BuildingDemolisher.designate_building_demolish(sim, scene.scheduler, Vector2i(b_tx + 2, b_ty), 0)
	_assert(bool(dem_res.get("ok", false)) and int(dem_res.get("queued", 0)) == 2, "BuildingDemolisher should queue 2 wall tiles")
	var dem_tickets: Array = scene.scheduler.get_tickets_at_tile(Vector2i(b_tx, b_ty))
	_assert(not dem_tickets.is_empty() and String(dem_tickets[0].payload.get("demolish_building_id", "")) == b_eid, "Ticket should carry demolish_building_id")
	var dem_tickets2: Array = scene.scheduler.get_tickets_at_tile(Vector2i(b_tx + 1, b_ty))
	_assert(not dem_tickets2.is_empty(), "Second wall tile should have a demolish ticket")
	sim.streamer.set_tile_override(sim.region_id, b_tx, b_ty, 0, ChunkData.TileType.GRASS)
	_assert(not BuildingDemolisher.on_demolish_tile_completed(sim, dem_tickets[0]), "Partial demolish should return false")
	sim.streamer.set_tile_override(sim.region_id, b_tx + 1, b_ty, 0, ChunkData.TileType.GRASS)
	_assert(BuildingDemolisher.on_demolish_tile_completed(sim, dem_tickets2[0]), "Final demolish tile should return true")
	_assert(bool(sim.streamer.entity_deltas.get(b_eid, {}).get("demolished", false)), "Completing last demolish tile should mark building demolished")

	# 4. Follow Me Escort Squad
	_assert(not LeaderSquad.toggle_escort(scene.pawn, scene.pawn), "Leader cannot toggle escort on self")
	scene.colonists.append(eng)
	_assert(LeaderSquad.toggle_escort(eng, scene.pawn, scene.scheduler) == true, "Follower should toggle is_escort=true")
	var roundtrip := ColonistPawn.from_dict(eng.to_dict())
	_assert(roundtrip.is_escort == true, "ColonistPawn to_dict/from_dict must preserve is_escort")
	eng.pos = WorldPosition.from_meters(sim.region_id, float(base_tile.x + 8) + 0.5, float(base_tile.y) + 0.5, 0)
	eng.clear_navigation()
	scene.pawn.pos.floor_id = 1
	LeaderSquad.step_escorts(scene, 0.1)
	_assert(eng.pos.floor_id == 1, "Escort must sync floor_id to Leader's floor_id = 1")
	scene.pawn.pos.floor_id = 0
	eng.pos = WorldPosition.from_meters(sim.region_id, float(base_tile.x + 8) + 0.5, float(base_tile.y) + 0.5, 0)
	eng.clear_navigation()
	LeaderSquad.step_escorts(scene, 0.1)
	_assert(not eng.nav_path_tiles.is_empty(), "Escort farther than 4.5m should path toward Leader")

	# 5. Adapted 2-Layer Interior (floor_id = 1)
	sim.streamer.set_entity_delta("adapted_clinic_test", {"adapted_role": "clinic"})
	var int_ch := PortalManager._ensure_supermarket_interior_chunk(scene, 10, 10, {
		"entity_id": "adapted_clinic_test",
		"bounds": Rect2i(base_tile.x, base_tile.y, 10, 10),
	})
	_assert(int_ch != null, "Interior chunk should be created")
	var found_bed := false
	for ty in range(1, 9):
		for tx in range(1, 9):
			var st := sim.streamer.get_placed_structure(sim.region_id, tx, ty, 1)
			if String(st.get("id", "")) == "bed":
				found_bed = true
				break
	_assert(found_bed, "Adapted clinic building should populate beds on floor_id = 1")

	# 6. Physical Survivor Settlements
	var smgr := SettlementMgrScript.new()
	smgr.ensure_settlements_around(base_tile, scene.factions_mgr)
	_assert(smgr.settlements.size() == 4, "SettlementManager should create 4 settlements")
	var clinic_camp := smgr.settlements["tram_yte_thu_duc"] as Dictionary
	var clinic_center := clinic_camp["center_tile"] as Vector2i
	var camp_ck := WorldPosition.from_meters(sim.region_id, float(clinic_center.x) + 0.5, float(clinic_center.y) + 0.5, 0).to_chunk_key()
	var camp_chunk := sim.streamer.get_chunk(sim.region_id, camp_ck.cx, camp_ck.cy, 0)
	if camp_chunk == null:
		camp_chunk = ChunkData.new(camp_ck, ChunkData.TileType.GRASS)
		sim.streamer.loaded_chunks[camp_ck.to_id()] = camp_chunk
	var stamped := smgr.stamp_loaded_chunks(sim)
	_assert(stamped >= 1, "SettlementManager should stamp loaded settlement chunk")
	var trader_tile := clinic_camp["trader_tile"] as Vector2i
	_assert(sim.streamer.get_tile_at(sim.region_id, trader_tile.x, trader_tile.y, 0) == ChunkData.TileType.CRATE, "Trader tile should be CRATE")

	scene.pawn.pos = WorldPosition.from_meters(sim.region_id, float(trader_tile.x) + 0.5, float(trader_tile.y) + 1.5, 0)
	var near := smgr.find_nearby_settlement_trader(scene.pawn.pos, 3.5)
	_assert(String(near.get("id", "")) == "tram_yte_thu_duc", "Should find nearby friendly settlement trader")
	scene.zones.paint_rect(scene.pawn.get_tile_coords(), scene.pawn.get_tile_coords(), ZoneManager.ZoneType.STOCKPILE, 0)
	sim.spawn_ground_item("wood", 3, scene.pawn.get_tile_coords(), 0)
	var tr_res := smgr.interact_with_settlement(sim, scene.factions_mgr, scene.pawn, near)
	_assert(bool(tr_res.get("ok", false)), "Friendly settlement trade should succeed")

	var raider_camp := smgr.settlements["ironjaw_raiders"] as Dictionary
	var raid1 := smgr.interact_with_settlement(sim, scene.factions_mgr, scene.pawn, raider_camp)
	_assert(bool(raid1.get("ok", false)) and bool(raid1.get("raided", false)), "Raiding ironjaw_raiders should succeed once")
	var raid2 := smgr.interact_with_settlement(sim, scene.factions_mgr, scene.pawn, raider_camp)
	_assert(not bool(raid2.get("ok", false)), "Double-raiding cleared camp must be blocked")

	var smgr2 := SettlementMgrScript.new()
	smgr2.from_dict(smgr.to_dict())
	_assert(smgr2.settlements.size() == 4 and bool((smgr2.settlements["ironjaw_raiders"] as Dictionary).get("raided", false)), "SettlementManager to_dict/from_dict must round-trip")

	# 7. Wall-click BuildingDemolisher
	var w_eid := "test_wall_click_bld"
	var w_tx := base_tile.x + 12
	var w_ty := base_tile.y
	var w_ck := WorldPosition.from_meters(sim.region_id, float(w_tx) + 0.5, float(w_ty) + 0.5, 0).to_chunk_key()
	var w_chunk := sim.streamer.get_chunk(sim.region_id, w_ck.cx, w_ck.cy, 0)
	_assert(w_chunk != null, "Wall demolish chunk loaded")
	sim.streamer.set_tile_override(sim.region_id, w_tx, w_ty, 0, ChunkData.TileType.WALL)
	sim.streamer.set_tile_override(sim.region_id, w_tx + 1, w_ty, 0, ChunkData.TileType.FLOOR)
	w_chunk.add_entity({"entity_id": w_eid, "kind": "building", "tile_x": w_tx, "tile_y": w_ty, "bounds": Rect2i(w_tx, w_ty, 2, 1)})
	var wall_dem := BuildingDemolisher.designate_building_demolish(sim, scene.scheduler, Vector2i(w_tx, w_ty), 0)
	_assert(bool(wall_dem.get("ok", false)) and int(wall_dem.get("queued", 0)) == 1, "Clicking WALL tile directly should also find and demolish building")

	# 8. Escort [Q] stance & Field Mode <-> Commander Overlay [B]
	_assert(LeaderSquad.cycle_escort_stance(scene) == LeaderSquad.EscortStance.HOLD, "Q cycle 1 should switch escorts to HOLD")
	_assert(LeaderSquad.cycle_escort_stance(scene) == LeaderSquad.EscortStance.ENGAGE, "Q cycle 2 should switch escorts to ENGAGE")
	Controls.enter_field_mode(scene)
	_assert(scene.colony_hud.field_mode and not scene.colony_hud.commander_overlay_open and not scene.commander_mode and scene.pawn.is_selected, "enter_field_mode activates mouse-controlled Field Mode")
	Controls.toggle_commander_overlay(scene)
	_assert(scene.colony_hud.commander_overlay_open and not scene.commander_mode, "toggle_commander_overlay opens Commander Overlay")
	Controls.toggle_commander_overlay(scene)
	_assert(not scene.colony_hud.commander_overlay_open and not scene.commander_mode, "toggle_commander_overlay again returns to Field Mode")

	# 9. Workplace Slots (0/2) inside floor_id = 1 adapted building
	var wm := WorkplaceMgrScript.new()
	var wp_b_eid := "adapted_clinic_test"
	b_chunk.add_entity({"entity_id": wp_b_eid, "kind": "building", "tile_x": base_tile.x, "tile_y": base_tile.y, "bounds": Rect2i(base_tile.x, base_tile.y, 10, 10)})
	var wp_assign := wm.assign_worker(wp_b_eid, med, "clinic")
	_assert(bool(wp_assign.get("ok", false)) and int(wp_assign.get("slots", 0)) == 1, "WorkplaceManager assigns medic to adapted clinic (1/2)")
	scene.colonists.append(med)
	med.is_escort = false
	med.is_drafted = false
	scene.supermarket_interior = {"entity_id": wp_b_eid, "floor_id": 1}
	scene.workplace_mgr = wm
	scene.workplace_mgr.step_workplaces(scene, 0.1)
	_assert(med.pos.floor_id == 1 and bool(med.get_meta("working_indoors", false)), "Assigned worker should appear inside floor_id = 1 when Leader is inside")
	scene.supermarket_interior.clear()

	# 10. Settlement Quest, Specialist Recruit, Guards & Wandering Trader
	var guard_count := 0
	for e_camp: Dictionary in camp_chunk.entities:
		if String(e_camp.get("kind", "")) == "settlement_guard":
			guard_count += 1
	_assert(guard_count >= 2, "SettlementGenerator should stamp at least 2 settlement guards")
	sim.spawn_ground_item("wood", 10, scene.pawn.get_tile_coords(), 0)
	var q_res := smgr.deliver_quest(sim, scene.factions_mgr, scene.zones, scene.pawn, clinic_camp)
	_assert(bool(q_res.get("ok", false)) and bool(clinic_camp.get("quest_done", false)), "Settlement quest delivery should succeed")
	sim.spawn_ground_item("food", 5, scene.pawn.get_tile_coords(), 0)
	var before_cnt: int = scene.colonists.size()
	var rec_res := smgr.recruit_specialist(sim, scene.factions_mgr, scene.zones, scene.colonists, scene.pawn.pos, clinic_camp)
	_assert(bool(rec_res.get("ok", false)) and scene.colonists.size() == before_cnt + 1, "Settlement specialist recruitment should add a new colonist")
	var ev_msg := smgr.step_world_events(scene, 181.0)
	_assert(smgr.wandering_trader_active and ev_msg.contains("Wandering Trader"), "World events should spawn Wandering Trader after timer")

	# 11. AbstractColonySim (Pillar E) when Leader is inside floor_id = 1 or >160m away
	scene.pawn.pos.floor_id = 1
	_assert(AbstractColony.is_base_abstracted(scene), "Base should enter Abstracted mode when Leader is at floor_id = 1")
	var gath := ColonistPawn.new("gath_abs", "Sam", scene.pawn.pos.duplicate_pos(), 3)
	RoleDirector.apply_role_priorities(gath, "gatherer")
	gath.pos.floor_id = 0
	scene.colonists.append(gath)
	var abs_actions := AbstractColony.step_abstracted_colony(scene, 5.1)
	_assert(abs_actions >= 1, "Abstracted colony tick should generate resources for offscreen gatherer")
	scene.pawn.pos.floor_id = 0

	# 12. GameI18n (EN/VI), StartMenuOverlay, and Control Conflict Guards
	GameI18n.set_language("vi", false)
	_assert(GameI18n.t("hud_commander") == "Chỉ Huy [B]", "VI localization should translate hud_commander")
	GameI18n.set_language("en", false)
	_assert(GameI18n.t("btn_new_game") == "New Game", "EN localization should translate btn_new_game")

	scene.start_menu.open_start_menu()
	_assert(scene.is_modal_ui_open(), "StartMenuOverlay open_start_menu sets is_modal_ui_open() = true")
	scene.start_menu.open_settings(0)
	_assert(scene.is_modal_ui_open(), "Settings overlay keeps is_modal_ui_open() = true")
	scene.start_menu.close()
	_assert(not scene.is_modal_ui_open(), "Closing StartMenuOverlay clears is_modal_ui_open()")

	# Control conflict guards: escort vs drafted/workplace, sleeping wake, right-click in commander_mode
	med.is_drafted = true
	LeaderSquad.toggle_escort(med, scene.pawn, scene.scheduler)
	_assert(med.is_escort and not med.is_drafted and String(med.get_meta("workplace_building_id", "")) == "", "toggle_escort clears drafted and workplace assignment")
	wm.assign_worker(wp_b_eid, med, "clinic")
	_assert(not med.is_escort, "Workplace assign_worker clears is_escort")

	med.state = ColonistPawn.State.SLEEPING
	med.player_controlled = true
	ColonyNeeds.step_pawn_needs(med, 0.1, sim, scene.zones, scene.room_detector, scene.scheduler, false, scene.colonists, 12.0)
	_assert(med.state != ColonistPawn.State.SLEEPING, "Direct player_controlled wakes sleeping pawn")
	med.player_controlled = false

	Controls.enter_field_mode(scene)
	scene.pawn.set_drafted(false)
	var rmb := InputEventMouseButton.new()
	rmb.button_index = MOUSE_BUTTON_RIGHT
	rmb.pressed = true
	rmb.position = scene._screen_pos(scene.pawn.pos)
	Controls.handle_mouse_input(scene, rmb)
	_assert(not scene.pawn.is_drafted, "Right-click in Field Mode must not draft direct-controlled pawn")

	# Pressing B then L in Field Mode must not make Leader auto-chop trees
	var ev_b := InputEventKey.new()
	ev_b.physical_keycode = KEY_B
	ev_b.pressed = true
	Controls.handle_key_input(scene, ev_b)
	_assert(scene.colony_hud.commander_overlay_open, "B opens Commander Overlay in Field Mode")
	var ev_l := InputEventKey.new()
	ev_l.physical_keycode = KEY_L
	ev_l.pressed = true
	Controls.handle_key_input(scene, ev_l)
	_assert(not scene.colony_hud.commander_overlay_open and not scene.commander_mode, "L stays synced with Commander Overlay in Field Mode")
	scene._step_colonist(0.1)
	_assert(scene.pawn.current_job_id == "", "Leader in Field Mode must not auto-claim chop jobs")

	# Player-ordered chop/build job on Leader executes normally in Field Mode
	scene.pawn.pos = WorldPosition.from_meters(sim.region_id, float(base_tile.x) + 0.5, float(base_tile.y) + 0.5, 0)
	scene.pawn.clear_navigation()
	var ldr_t_tile: Vector2i = base_tile + Vector2i(1, 0)
	var found_tree := false
	for dy_t in range(-24, 25):
		for dx_t in range(-24, 25):
			if dx_t == 0 and dy_t == 0:
				continue
			var cand_t := base_tile + Vector2i(dx_t, dy_t)
			if ColonyJobScanner.tree_seed_matches(cand_t.x, cand_t.y):
				ldr_t_tile = cand_t
				found_tree = true
				break
		if found_tree:
			break
	_assert(found_tree, "Should find deterministic tree tile near base")
	sim.streamer.set_tile_override(sim.region_id, ldr_t_tile.x, ldr_t_tile.y, 0, ChunkData.TileType.GRASS)
	sim.streamer.set_tile_override(sim.region_id, ldr_t_tile.x - 1, ldr_t_tile.y, 0, ChunkData.TileType.GRASS)
	scene.pawn.pos = WorldPosition.from_meters(sim.region_id, float(ldr_t_tile.x - 1) + 0.5, float(ldr_t_tile.y) + 0.5, 0)
	var ldr_chop_t: JobTicket = scene.scheduler.create_ticket(JobTicket.JobType.CHOP_TREE, WorldPosition.from_meters(sim.region_id, float(ldr_t_tile.x) + 0.5, float(ldr_t_tile.y) + 0.5, 0), 2.0, {"tile": ldr_t_tile, "floor_id": 0})
	_assert(scene.scheduler.force_assign_ticket(scene.pawn, ldr_chop_t), "Player can assign CHOP_TREE to Leader in Field Mode")
	for _si in 3:
		scene._step_colonist(0.5)
	_assert(ldr_chop_t.work_left_sec < 2.0, "Leader executes player-ordered CHOP_TREE in Field Mode")
	scene.pawn.current_job_id = ""
	ldr_chop_t.release_reservation()
	scene.pawn.hunger = 10.0
	scene.pawn.rest = 10.0
	scene.sim.spawn_ground_item("meal", 1, scene.pawn.get_tile_coords() + Vector2i(2, 0), 0)
	Controls.handle_key_input(scene, ev_b)
	scene._step_colonist(0.1)
	_assert(scene.pawn.nav_path_tiles.is_empty() and scene.pawn.state != ColonistPawn.State.SLEEPING, "Leader locked to WASD must never auto-walk for needs even when Commander Overlay is open")
	Controls.handle_key_input(scene, ev_b)

	# Solid-exterior Warehouse adapt sets walkable Stockpile depot at entrance_tile
	var wh_eid := "solid_wh_test"
	var wh_tx := base_tile.x + 15
	var wh_ty := base_tile.y
	var wh_ent_tile := Vector2i(wh_tx + 2, wh_ty)
	sim.streamer.set_tile_override(sim.region_id, wh_tx, wh_ty, 0, ChunkData.TileType.WALL)
	sim.streamer.set_tile_override(sim.region_id, wh_tx + 1, wh_ty, 0, ChunkData.TileType.WALL)
	sim.streamer.set_tile_override(sim.region_id, wh_ent_tile.x, wh_ent_tile.y, 0, ChunkData.TileType.GRASS)
	scene.zones.paint_rect(scene.pawn.get_tile_coords(), scene.pawn.get_tile_coords(), ZoneManager.ZoneType.STOCKPILE, 0)
	sim.spawn_ground_item("wood", 12, scene.pawn.get_tile_coords(), 0)
	var wh_res: Dictionary = BuildingAdapter.adapt_building(scene, {
		"entity_id": wh_eid,
		"kind": "building",
		"bounds": Rect2i(wh_tx, wh_ty, 2, 1),
		"meta": {"entrance_tile": wh_ent_tile},
	}, "warehouse", 0)
	_assert(bool(wh_res.get("ok", false)), "Adapting solid-exterior building to Warehouse should succeed")
	_assert(scene.zones.get_zone_at(wh_ent_tile, 0) == ZoneManager.ZoneType.STOCKPILE, "Solid-exterior Warehouse should place Stockpile depot at entrance_tile")

	# Right-clicking ground item in Field Mode stores it in Leader's personal bag (inventory)
	scene.pawn.pos = WorldPosition.from_meters(sim.region_id, float(base_tile.x) + 0.5, float(base_tile.y) + 0.5, 0)
	scene._focus_camera(scene.pawn.pos)
	scene.scheduler.clear()
	var bag_tile: Vector2i = base_tile + Vector2i(0, 1)
	sim.streamer.set_tile_override(sim.region_id, bag_tile.x, bag_tile.y, 0, ChunkData.TileType.GRASS)
	sim.streamer.mark_tree_cleared(sim.region_id, bag_tile.x, bag_tile.y, 0)
	sim.spawn_ground_item("scrap", 5, bag_tile, 0)
	var before_bag: int = scene.pawn.get_inventory_count("scrap")
	var rmb_bag := InputEventMouseButton.new()
	rmb_bag.button_index = MOUSE_BUTTON_RIGHT
	rmb_bag.pressed = true
	rmb_bag.position = scene._screen_pos(WorldPosition.from_meters(sim.region_id, float(bag_tile.x) + 0.5, float(bag_tile.y) + 0.5, 0))
	Controls.handle_mouse_input(scene, rmb_bag)
	_assert(scene.pawn.get_inventory_count("scrap") == before_bag + 5, "Right-clicking nearby ground item in Field Mode stores it in personal inventory")

	# Idle NPC automatically picks up ground items into personal bag when no Stockpile exists
	scene.zones.clear()
	scene.scheduler.clear()
	var npc_tile: Vector2i = base_tile + Vector2i(3, 0)
	var npc_item_tile: Vector2i = base_tile + Vector2i(5, 0)
	for ct: Vector2i in [npc_tile, base_tile + Vector2i(4, 0), npc_item_tile]:
		sim.streamer.set_tile_override(sim.region_id, ct.x, ct.y, 0, ChunkData.TileType.GRASS)
		sim.streamer.mark_tree_cleared(sim.region_id, ct.x, ct.y, 0)
	eng.pos = WorldPosition.from_meters(sim.region_id, float(npc_tile.x) + 0.5, float(npc_tile.y) + 0.5, 0)
	eng.clear_navigation()
	eng.current_job_id = ""
	eng.state = ColonistPawn.State.IDLE
	eng.set_drafted(false)
	eng.is_escort = false
	eng.player_controlled = false
	eng.hunger = 90.0
	eng.rest = 90.0
	eng.remove_meta("workplace_building_id")
	eng.remove_meta("_npc_bag_cd")
	var before_eng_wood: int = eng.get_inventory_count("wood")
	sim.spawn_ground_item("wood", 4, npc_item_tile, 0)
	for _ni in 15:
		scene._step_colonist(0.2)
	_assert(eng.get_inventory_count("wood") >= before_eng_wood + 4, "Idle NPC auto-picks up ground items into personal bag when no Stockpile exists")

	print("AFTERMATH DIRECTION TEST PASSED")
	quit(0)
