class_name ColonyInputController
extends RefCounted
## Handles RTS camera input, mouse selection/orders, Architect designations,
## right-click context menu, and debug GPS teleport dialog for WorldM3Map.

const VehicleRenderer = preload("res://src/world/render/world_vehicle_renderer.gd")
const Navigation = preload("res://src/colony/pawn/colony_navigation.gd")
const ColonistStepper = preload("res://src/colony/pawn/colonist_sim_stepper.gd")
const JobScanner = preload("res://src/colony/jobs/colony_job_scanner.gd")
const Leadership = preload("res://src/colony/pawn/colony_leadership.gd")
const Tactics = preload("res://src/colony/combat/colony_tactics.gd")
const Exploration = preload("res://src/colony/director/colony_exploration.gd")
const Templates = preload("res://src/colony/building/building_templates.gd")
const SaveManager = preload("res://src/colony/save/colony_save_manager.gd")
const BuildingAdapter = preload("res://src/colony/building/building_adapter.gd")
const Designator = preload("res://src/colony/ui/colony_build_designator.gd")
const MouseInput = preload("res://src/colony/ui/colony_mouse_input.gd")
const LeaderSquad = preload("res://src/colony/pawn/leader_squad_controller.gd")

static func enter_field_mode(map: Node2D) -> void:
	if map == null or map.colony_hud == null:
		return
	map.colony_hud.field_mode = true
	map.colony_hud.commander_overlay_open = false
	map.colony_hud.active_category = ColonyHud.ArchitectCategory.NONE
	map.colony_hud.selected_tool_id = ""
	map.colony_hud.show_people_tab = false
	map.placement = ""
	map.commander_mode = false
	map.direct_control_pawn_id = ""
	var ldr := Leadership.find_leader(map.colonists)
	if ldr != null:
		ldr.set_meta("lock_player_only", true)
		for c_p: ColonistPawn in map.colonists:
			c_p.is_selected = false
		ldr.is_selected = true
		ldr.player_controlled = true
		map.pawn = ldr
		map._focus_camera(ldr.pos)
	map.last_event_msg = GameI18n.t("msg_field_mode")
	map.queue_redraw()


static func toggle_commander_overlay(map: Node2D) -> void:
	if map == null or map.colony_hud == null:
		return
	map.colony_hud.field_mode = true
	map.colony_hud.commander_overlay_open = not map.colony_hud.commander_overlay_open
	if map.colony_hud.commander_overlay_open:
		if map.commander_mode:
			toggle_commander_mode(map)
		map.last_event_msg = GameI18n.t("msg_commander_mode")
	else:
		map.colony_hud.active_category = ColonyHud.ArchitectCategory.NONE
		map.colony_hud.selected_tool_id = ""
		map.colony_hud.show_people_tab = false
		map.placement = ""
		map.last_event_msg = GameI18n.t("msg_field_mode")
	map.queue_redraw()


static func toggle_commander_mode(map: Node2D) -> void:
	var target: ColonistPawn = map.get_direct_controlled_pawn() if map.has_method("get_direct_controlled_pawn") else Leadership.find_leader(map.colonists)
	if target == null or target.downed or target.on_expedition:
		target = Leadership.find_leader(map.colonists)
	if target == null or target.downed or target.on_expedition:
		map.commander_mode = false
		map.direct_control_pawn_id = ""
		map.last_event_msg = "No healthy survivor available for direct control"
		return
	if not map.commander_mode:
		var had_job := target.current_job_id != ""
		ColonistStepper.interrupt_player_order(map, target, had_job)
		target.set_drafted(false)
		target.player_controlled = true
		for c_p: ColonistPawn in map.colonists:
			c_p.is_selected = false
		target.is_selected = true
		map.pawn = target
		map.direct_control_pawn_id = target.pawn_id
		map.commander_mode = true
		map.placement = ""
		map.colony_hud.selected_tool_id = ""
		map.attack_target = {}
		map._focus_camera(target.pos)
		map.last_event_msg = "DIRECT CONTROL: %s · WASD Move · LMB Attack · E Interact · ] Switch · [L] Exit" % target.display_name
	else:
		map.commander_mode = false
		target.player_controlled = false
		target.set_drafted(false)
		target.clear_navigation()
		target.attack_target = {}
		map.direct_control_pawn_id = ""
		map.attack_target = {}
		map.last_event_msg = "MANAGEMENT MODE · %s resumes colony work" % target.display_name
	map._refresh_window()

static func cycle_direct_control_pawn(map: Node2D, explicit_pawn: ColonistPawn = null) -> ColonistPawn:
	if map == null or map.colonists.is_empty():
		return null
	var healthy: Array[ColonistPawn] = []
	for cp: ColonistPawn in map.colonists:
		if cp != null and not cp.downed and not cp.on_expedition and not cp.is_prisoner:
			healthy.append(cp)
	if healthy.is_empty():
		return null
	var prev: ColonistPawn = map.get_direct_controlled_pawn()
	var next_p: ColonistPawn = explicit_pawn if (explicit_pawn != null and healthy.has(explicit_pawn)) else null
	if next_p == null:
		var idx := healthy.find(prev)
		next_p = healthy[(idx + 1) % healthy.size()] if idx >= 0 else healthy[0]
	if prev != null and prev != next_p:
		prev.player_controlled = false
		prev.set_drafted(false)
		prev.clear_navigation()
	var had_job := next_p.current_job_id != ""
	ColonistStepper.interrupt_player_order(map, next_p, had_job)
	next_p.set_drafted(false)
	next_p.player_controlled = true
	for c_p: ColonistPawn in map.colonists:
		c_p.is_selected = false
	next_p.is_selected = true
	map.pawn = next_p
	map.direct_control_pawn_id = next_p.pawn_id
	map.commander_mode = true
	map._focus_camera(next_p.pos)
	map.last_event_msg = "DIRECT CONTROL switched to %s (%s)" % [next_p.display_name, next_p.role_title]
	map._refresh_window()
	return next_p

static func zombie_under_cursor(map: Node2D, point: Vector2, tile: Vector2i) -> Dictionary:
	return MouseInput.zombie_under_cursor(map, point, tile)

static func toggle_draft_selected(map: Node2D) -> void:
	var sel_pawns: Array[ColonistPawn] = map._get_selected_colonists()
	if sel_pawns.is_empty():
		return
	var target_draft := not sel_pawns[0].is_drafted
	for c_pawn in sel_pawns:
		var job: JobTicket = map.scheduler.get_ticket(c_pawn.current_job_id)
		if job != null:
			job.release_reservation()
		c_pawn.set_drafted(target_draft)
		c_pawn.attack_target = {}
		c_pawn.pending_mount_vehicle = {}
		c_pawn.pending_interact_entity = {}
		c_pawn.clear_navigation()
	map.attack_target = {}
	map.last_event_msg = "Combat Draft: ON (Right-click to move/attack)" if target_draft else "Combat Draft: OFF (Autonomous work resumed)"
	map._refresh_window()

static func _select_architect_tool(map: Node2D, category: int, tool_id: String, hint: String) -> void:
	map.placement = tool_id
	map.colony_hud.active_category = category
	map.colony_hud.selected_tool_id = tool_id
	map.last_event_msg = hint

static func handle_key_input(map: Node2D, event: InputEvent) -> void:
	if not (event is InputEventKey and event.pressed and not event.echo):
		return
	if map.has_method("is_modal_ui_open") and map.is_modal_ui_open():
		if event.physical_keycode == KEY_ESCAPE and "start_menu" in map and map.start_menu != null and map.start_menu.is_open():
			if map.start_menu._mode != map.start_menu.Mode.START:
				map.start_menu.close()
		return
	match event.physical_keycode:
		KEY_Q:
			if map.colony_hud.field_mode and not map.colony_hud.commander_overlay_open and not event.shift_pressed:
				LeaderSquad.cycle_escort_stance(map)
			else:
				map.rotate_camera(-1)
				map.last_event_msg = "Camera angle: %d° (Q/F to rotate)" % (map.camera_rotation * 90)
		KEY_E:
			var portal_pawn: ColonistPawn = map.get_direct_controlled_pawn() if map.commander_mode else (map.pawn if map.pawn != null else Leadership.find_leader(map.colonists))
			if portal_pawn != null and map.try_toggle_supermarket_portal(portal_pawn):
				return
			if portal_pawn != null and map.settlement_mgr != null:
				var near_camp: Dictionary = map.settlement_mgr.find_nearby_settlement_trader(portal_pawn.pos, 3.5)
				if not near_camp.is_empty():
					if "settlement_dialog" in map and map.settlement_dialog != null and map.get_tree().current_scene == map:
						map.settlement_dialog.open_for(near_camp)
					else:
						var camp_res: Dictionary = map.settlement_mgr.interact_with_settlement(map.sim, map.factions_mgr, portal_pawn, near_camp)
						map.last_event_msg = String(camp_res.get("event_msg", ""))
						map._refresh_window()
					return
			if map.commander_mode or map.colony_hud.field_mode:
				var dp: ColonistPawn = map.get_direct_controlled_pawn() if map.commander_mode else portal_pawn
				if event.shift_pressed and dp != null:
					ColonistStepper.barricade_door_at(map, dp, dp.get_tile_coords())
				else:
					ColonistStepper.direct_interact_nearby(map, dp)
			else:
				map.last_event_msg = "Move to the cyan [E] tile to enter"
		KEY_BRACKETRIGHT:
			if map.commander_mode:
				cycle_direct_control_pawn(map)
		KEY_X:
			for c_x: ColonistPawn in map._get_selected_colonists():
				if c_x.is_mounted():
					ColonistStepper.dismount_pawn(map, c_x)
		KEY_H:
			map.roof_mode = (map.roof_mode + 1) % 3
			var labels := ["AUTO HIDE ROOF", "ALWAYS HIDE ROOF", "ALWAYS SHOW ROOF"]
			map.last_event_msg = "Roof mode: " + labels[map.roof_mode]
		KEY_V:
			if not VehicleRenderer.VEHICLES_ENABLED or event.shift_pressed:
				map.isometric_mode = not map.isometric_mode
				map.last_event_msg = "View: " + ("ISOMETRIC PIXEL-ART" if map.isometric_mode else "TOP-DOWN DEBUG")
			else:
				_select_architect_tool(map, ColonyHud.ArchitectCategory.ORDERS, "salvage_vehicle", "Salvage Vehicles [V]: Drag/click street cars -> Scrap, Comp, Fuel · Esc: Cancel")
		KEY_M:
			if event.shift_pressed:
				map._load_world_mode(not map.use_national_map)
			else:
				var m_tile: Vector2i = map.pawn.get_tile_coords() if map.pawn != null else map.camera_focus_world_pos.to_tile_coords()
				var m_floor: int = map.pawn.pos.floor_id if map.pawn != null else 0
				var m_out: Dictionary = map.exploration.use_area_map(map.sim, m_tile, Exploration.AREA_MAP_RADIUS_M, m_floor)
				map.last_event_msg = String(m_out.get("event_msg", ""))
		KEY_F3:
			map.show_debug_grid = not map.show_debug_grid
			map.last_event_msg = "Debug grid: " + ("ON" if map.show_debug_grid else "OFF")
		KEY_F5:
			map.save_game(false)
		KEY_F9:
			map.load_game()
		KEY_S:
			if event.ctrl_pressed:
				map.save_game(false)
		KEY_O:
			if event.ctrl_pressed:
				var ck: ChunkKey = map.sim.player_pos.to_chunk_key()
				map.sim.floating_origin.force_shift_to_chunk(ck.cx + 100, ck.cy - 100)
				map._reposition_physics_bodies_after_origin_shift()
				map.last_event_msg = "Forced Floating Origin shift #%d -> (%dmm, %dmm)" % [
					map.sim.floating_origin.shift_count,
					map.sim.floating_origin.origin_east_mm,
					map.sim.floating_origin.origin_north_mm,
				]
			else:
				_select_architect_tool(map, ColonyHud.ArchitectCategory.ORDERS, "scout_recon", "Scout Recon [O]: Click target tile/direction to dispatch Scout · Esc: Cancel")
		KEY_U:
			if event.ctrl_pressed:
				map._clear_all_physics_bodies()
				map.sim.reload_chunks_from_disk_fixture()
				map._refresh_window()
				map._sync_physics_bodies_for_loaded_chunks()
				map.zombie_mgr.sync_with_loaded_chunks(map.sim, map.safe_spawn_pos)
				map.last_event_msg = "Unloaded & reloaded all chunks (preserving deltas)"
			elif Templates.is_template_tool(map.placement):
				map.template_rotation = (map.template_rotation + 1) & 3
				map.last_event_msg = "Rotate Template [U]: Facing %s" % Templates.ROT_LABELS[map.template_rotation]
		KEY_G:
			if event.ctrl_pressed and event.shift_pressed:
				var sres: Dictionary = ProceduralHouseGenerator.spawn_supermarket_near_player(map.sim, map.camera_focus_world_pos)
				if sres.get("ok") == true:
					map.chunk_cache_rev += 1
					map.terrain_cache_key.clear()
					map._roof_cache_sig.clear()
					var scid := String(sres["chunk_id"])
					if map.chunk_bodies.has(scid):
						var old_sb := map.chunk_bodies[scid] as Node
						if is_instance_valid(old_sb):
							old_sb.queue_free()
						map.chunk_bodies.erase(scid)
					map._sync_physics_bodies_for_loaded_chunks()
					var sm_cx := float(sres["wx"]) + 10.0
					var sm_cy := float(sres["wy"]) + 12.0
					map.camera_focus_world_pos = WorldPosition.from_meters(map.sim.region_id, sm_cx, sm_cy, map.camera_focus_world_pos.floor_id)
					if map.exploration != null:
						map.exploration.reveal_circle(Vector2i(roundi(sm_cx), roundi(sm_cy)), 20.0, true)
					map._refresh_window()
					map.queue_redraw()
					map.last_event_msg = "Spawned Supermarket at (%d, %d) [Ctrl+Shift+G]" % [int(sres["wx"]), int(sres["wy"])]
				else:
					map.last_event_msg = "Not enough open grass nearby for a Supermarket (%s)" % String(sres.get("reason", ""))
			elif event.ctrl_pressed:
				var hres: Dictionary = ProceduralHouseGenerator.spawn_house_near_player(map.sim)
				if hres.get("ok") == true:
					map.chunk_cache_rev += 1
					map.terrain_cache_key.clear()
					map._roof_cache_sig.clear()
					var cid := String(hres["chunk_id"])
					if map.chunk_bodies.has(cid):
						var old_b := map.chunk_bodies[cid] as Node
						if is_instance_valid(old_b):
							old_b.queue_free()
						map.chunk_bodies.erase(cid)
					map._sync_physics_bodies_for_loaded_chunks()
					map.last_event_msg = "Spawned debug house: %s at (%d, %d)" % [String(hres["entity_id"]), int(hres["wx"]), int(hres["wy"])]
				else:
					map.last_event_msg = "Not enough open grass nearby for a debug house"
			else:
				Tactics.order_hold_position(map, map._get_selected_colonists())
		KEY_Z:
			if event.ctrl_pressed:
				var added: int = map.zombie_mgr.spawn_wave_near_player(map.sim, 4)
				map.last_event_msg = "Spawned %d zombies nearby (Total: %d)" % [added, map.zombie_mgr.zombies.size()]
			else:
				map.tactical_cursor_order = "attack_move"
				map.last_event_msg = "Attack-Move [Z]: Right-click target tile"
		KEY_Y:
			map.tactical_cursor_order = "patrol"
			map.last_event_msg = "Patrol [Y]: Right-click patrol endpoint"
		KEY_SPACE:
			map.tactical_paused = not map.tactical_paused
		KEY_1, KEY_2, KEY_3, KEY_4, KEY_5:
			var slot: int = int(event.physical_keycode) - int(KEY_1) + 1
			if event.ctrl_pressed:
				Tactics.assign_control_group(map, slot)
			elif event.alt_pressed and slot <= 3:
				map.sim_time_scale = float(slot)
			elif not Tactics.select_control_group(map, slot) and slot <= 3:
				map.sim_time_scale = float(slot)
		KEY_R:
			toggle_draft_selected(map)
		KEY_F:
			if event.shift_pressed:
				var ldr := Leadership.find_leader(map.colonists)
				var toggled := 0
				var esc_on := 0
				for c_sel: ColonistPawn in map._get_selected_colonists():
					if c_sel != ldr and not c_sel.is_leader:
						if LeaderSquad.toggle_escort(c_sel, ldr, map.scheduler):
							esc_on += 1
						toggled += 1
				if toggled > 0:
					map.last_event_msg = "Escort Follow Me [Shift+F]: %d/%d following Leader" % [esc_on, toggled]
				else:
					map.last_event_msg = "Select non-leader colonists then press [Shift+F] to Follow Leader"
				map._refresh_window()
			else:
				map.rotate_camera(1)
				map.last_event_msg = "Camera angle: %d° (Q/F to rotate)" % (map.camera_rotation * 90)
		KEY_L:
			if event.ctrl_pressed:
				map.load_game()
			elif map.colony_hud.field_mode:
				toggle_commander_overlay(map)
			else:
				toggle_commander_mode(map)
		KEY_TAB:
			if map.colony_hud.field_mode:
				toggle_commander_overlay(map)
			else:
				map.colony_hud.show_work_tab = not map.colony_hud.show_work_tab
				map.queue_redraw()
		KEY_N:
			if event.ctrl_pressed:
				map.trigger_storyteller_distress(true)
			else:
				Tactics.cycle_stance(map, map._get_selected_colonists())
		KEY_K:
			if event.ctrl_pressed:
				map.trigger_storyteller_raid()
			else:
				map.active_formation = (int(map.active_formation) + 1) % 3
				map.last_event_msg = "Formation: %s" % Tactics.FORMATION_LABELS[int(map.active_formation)]
		KEY_C:
			_select_architect_tool(map, ColonyHud.ArchitectCategory.ORDERS, "chop_tree", "Chop Trees [C]: Drag/click trees · Or Right-Click a tree anytime to chop · Esc: Cancel")
		KEY_DELETE, KEY_BACKSPACE:
			_select_architect_tool(map, ColonyHud.ArchitectCategory.ORDERS, "deconstruct", "Deconstruct [Del]: Drag over structures · Right-Click / Esc: Cancel")
		KEY_P:
			_select_architect_tool(map, ColonyHud.ArchitectCategory.ZONES, "zone_stockpile", "Stockpile [P]: Drag left mouse to paint storage area · Right-Click / Esc: Cancel")
		KEY_B:
			if map.colony_hud.field_mode:
				toggle_commander_overlay(map)
			else:
				_select_architect_tool(map, ColonyHud.ArchitectCategory.STRUCTURE, "tpl_cap4_small", "Small House 4x4 [B]: Click to place · [U] Rotate · Right-Click / Esc: Cancel")
		KEY_J:
			_select_architect_tool(map, ColonyHud.ArchitectCategory.ZONES, "zone_home", "Home Zone [J]: Drag left mouse to paint Home area · Right-Click / Esc: Cancel")
		KEY_ESCAPE:
			if map.placement != "" or map.selecting or map.tactical_cursor_order != "":
				map.placement = ""
				map.colony_hud.selected_tool_id = ""
				map.selecting = false
				map.tactical_cursor_order = ""
			elif map.colony_hud.field_mode and map.colony_hud.commander_overlay_open:
				toggle_commander_overlay(map)
			elif map.colony_hud.field_mode and map.get_tree().current_scene == map and "start_menu" in map and map.start_menu != null:
				map.start_menu.open_pause_menu()
		KEY_T:
			open_teleport_dialog(map)
	map.queue_redraw()

static func handle_mouse_input(map: Node2D, event: InputEvent) -> void:
	MouseInput.handle_mouse_input(map, event)

static func order_group_move(map: Node2D, pawns: Array[ColonistPawn], tile: Vector2i) -> void:
	MouseInput.order_group_move(map, pawns, tile)

static func tool_to_buildable_kind(tool_id: String) -> int:
	return Designator.tool_to_buildable_kind(tool_id)

static func designate_rect(map: Node2D, tile: Vector2i) -> void:
	Designator.designate_rect(map, tile)

static func get_build_tiles(start: Vector2i, end: Vector2i, kind: int) -> Array[Vector2i]:
	return Designator.get_build_tiles(start, end, kind)

static func open_work_menu(map: Node2D, tile: Vector2i, point: Vector2, target_pawn: ColonistPawn = null, show_popup: bool = true) -> void:
	Designator.open_work_menu(map, tile, point, target_pawn, show_popup)

static func open_teleport_dialog(map: Node2D) -> void:
	if not map.admin_dialog.has_meta("opened_by_user"):
		map.admin_pawn.button_pressed = true
		map.admin_dialog.set_meta("opened_by_user", true)
	if map.use_national_map and map.sim != null and map.sim.streamer.reader != null and "metadata" in map.sim.streamer.reader:
		var meta: Dictionary = map.sim.streamer.reader.get("metadata")
		var p_loc: String = map.Coordinates.format_location(map.sim.player_pos, meta)
		var c_gps: String = map.Coordinates.format_google_maps(map.camera_focus_world_pos, meta)
		map.admin_feedback.text = "Character: %s | Cam: %s" % [p_loc if p_loc != "" else "Outside", c_gps]
	else:
		map.admin_feedback.text = "Switch to Asia map [M] to use GPS Teleport."
	map.admin_dialog.popup_centered()
	map.admin_input.grab_focus()
	map.admin_input.select_all()

static func open_leader_dialog(map: Node2D) -> void:
	map.leader_name_input.text = map.leader_name
	map.leader_continue_btn.visible = SaveManager.has_save_file()
	map.tactical_paused = true
	map.leader_dialog.popup_centered()
	map.leader_name_input.grab_focus()
	map.leader_name_input.select_all()

static func confirm_leader_name(map: Node2D) -> void:
	var n: String = String(map.leader_name_input.text).strip_edges().left(20)
	if n.is_empty():
		n = "Leader"
	map.rename_leader(n)
	if map.leader_dialog.visible:
		map.leader_dialog.hide()
	map.tactical_paused = false

static func setup_colony_ui(map: Node2D) -> void:
	map.add_child(map.work_menu)
	map.work_menu.index_pressed.connect(func(index: int):
		var meta_v: Variant = map.work_menu.get_item_metadata(index)
		if meta_v is Dictionary and String((meta_v as Dictionary).get("kind", "")) == "adapt_building":
			var md := meta_v as Dictionary
			var ares := BuildingAdapter.adapt_building(map, md["building"] as Dictionary, String(md["role"]), int(md.get("floor_id", 0)))
			map.last_event_msg = "Adapted building -> %s!" % String(ares.get("label", "")) if bool(ares.get("ok", false)) else String(ares.get("reason", "Adapt failed"))
			return
		var owner_pawn := map.work_menu.get_meta("target_pawn", null) as ColonistPawn
		if owner_pawn == null:
			owner_pawn = map.pawn
		var assigned: bool = map.scheduler.force_assign_ticket(owner_pawn, map.scheduler.get_ticket(String(meta_v)))
		map.last_event_msg = "Assigned job to %s." % owner_pawn.display_name if assigned else "Job already assigned to another colonist")
	map.add_child(map.admin_dialog)
	map.admin_dialog.title = "GPS · Teleport (Vietnam & World)"
	map.admin_dialog.exclusive = true
	map.admin_dialog.dialog_hide_on_ok = false
	map.admin_dialog.ok_button_text = "Teleport"
	var box := VBoxContainer.new()
	map.admin_dialog.add_child(box)
	box.custom_minimum_size.x = 460
	var preset_lbl := Label.new()
	preset_lbl.text = "Quick Vietnam Presets:"
	box.add_child(preset_lbl)
	var preset_row := HBoxContainer.new()
	box.add_child(preset_row)
	for p_item: Array in [
		["UIT HCMC", "10.870000, 106.797000"],
		["HCMC", "10.775800, 106.701000"],
		["Hanoi", "21.028500, 105.854200"],
		["Da Nang", "16.067700, 108.220800"],
	]:
		var btn := Button.new()
		btn.text = String(p_item[0])
		var gps_str := String(p_item[1])
		btn.pressed.connect(func():
			map.admin_input.text = gps_str
			map._submit_admin()
		)
		preset_row.add_child(btn)
	var rnd_btn := Button.new()
	rnd_btn.text = "Random VN"
	rnd_btn.pressed.connect(func():
		if map.sim != null and map.sim.streamer != null and map.sim.streamer.reader != null and map.sim.streamer.reader.has_method("random_spawn"):
			var r_pos: WorldPosition = map.sim.streamer.reader.call("random_spawn", RandomNumberGenerator.new(), map.auto_gen_houses, "VNM") as WorldPosition
			if r_pos != null:
				var rev: Dictionary = map.Coordinates.to_google_maps(r_pos, map.sim.streamer.reader.get("metadata"))
				map.admin_input.text = "%.6f, %.6f" % [float(rev.get("lat", 10.7758)), float(rev.get("lon", 106.7010))]
				map._submit_admin()
	)
	preset_row.add_child(rnd_btn)
	var label := Label.new()
	label.text = "Or paste Google Maps lat, lon / DMS / URL:"
	box.add_child(label)
	map.admin_input.placeholder_text = "35.6762, 139.6503 | 10.8700, 106.7970 | Google Maps URL"
	box.add_child(map.admin_input)
	map.admin_pawn.text = "Also teleport selected colonists here (uncheck to scout camera only)"
	box.add_child(map.admin_pawn)
	map.admin_feedback.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	map.admin_feedback.modulate = Color("8bd48b")
	box.add_child(map.admin_feedback)
	map.admin_dialog.confirmed.connect(map._submit_admin)
	map.admin_dialog.canceled.connect(func(): map.admin_request += 1)
	map.admin_input.text_submitted.connect(func(_value: String): map._submit_admin())
	map.add_child(map.leader_dialog)
	map.leader_dialog.title = "New Game · Name your Leader"
	map.leader_dialog.exclusive = true
	map.leader_dialog.dialog_hide_on_ok = false
	map.leader_dialog.ok_button_text = "Lead the survivors"
	var lbox := VBoxContainer.new()
	map.leader_dialog.add_child(lbox)
	lbox.custom_minimum_size.x = 340
	var llbl := Label.new()
	llbl.text = "Enter your Leader's name:"
	lbox.add_child(llbl)
	map.leader_name_input.max_length = 20
	map.leader_name_input.placeholder_text = "Leader name"
	lbox.add_child(map.leader_name_input)
	map.leader_continue_btn.text = "Continue Saved Game [F9]"
	map.leader_continue_btn.visible = SaveManager.has_save_file()
	map.leader_continue_btn.pressed.connect(func():
		var lres: Dictionary = map.load_game()
		if bool(lres.get("ok", false)):
			if map.leader_dialog.visible:
				map.leader_dialog.hide()
			map.tactical_paused = false
	)
	lbox.add_child(map.leader_continue_btn)
	map.leader_dialog.confirmed.connect(func(): confirm_leader_name(map))
	map.leader_dialog.canceled.connect(func(): confirm_leader_name(map))
	map.leader_name_input.text_submitted.connect(func(_v: String): confirm_leader_name(map))
