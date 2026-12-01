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
	var expl: Exploration = map.exploration if ("exploration" in map) else null
	for zombie: Dictionary in map.zombie_mgr.zombies:
		var zpos := zombie["pos"] as WorldPosition
		if expl != null and expl.enabled and not expl.is_tile_visible(zpos.to_tile_coords()):
			continue
		var sprite_hit := Rect2(map._screen_pos(zpos) - Vector2(18, 48) * map.zoom_level, Vector2(36, 52) * map.zoom_level)
		if zpos.to_tile_coords() == tile or sprite_hit.has_point(point):
			return zombie
	return {}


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
	if map.leader_dialog.visible:
		return
	match event.physical_keycode:
		KEY_Q:
			map.rotate_camera(-1)
			map.last_event_msg = "Camera angle: %d° (Q/E to rotate)" % (map.camera_rotation * 90)
		KEY_E:
			var portal_pawn: ColonistPawn = map.get_direct_controlled_pawn() if map.commander_mode else (map.pawn if map.pawn != null else Leadership.find_leader(map.colonists))
			if portal_pawn != null and map.try_toggle_supermarket_portal(portal_pawn):
				return
			if map.commander_mode:
				var dp: ColonistPawn = map.get_direct_controlled_pawn()
				if event.shift_pressed and dp != null:
					ColonistStepper.barricade_door_at(map, dp, dp.get_tile_coords())
				else:
					ColonistStepper.direct_interact_nearby(map, dp)
			else:
				map.rotate_camera(1)
				map.last_event_msg = "Camera angle: %d° (Q/E to rotate)" % (map.camera_rotation * 90)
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
		KEY_R, KEY_F:
			toggle_draft_selected(map)
		KEY_L:
			if event.ctrl_pressed:
				map.load_game()
			else:
				toggle_commander_mode(map)
		KEY_TAB:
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
			_select_architect_tool(map, ColonyHud.ArchitectCategory.STRUCTURE, "tpl_cap4_small", "Small House 4x4 [B]: Click to place · [U] Rotate · Right-Click / Esc: Cancel")
		KEY_J:
			_select_architect_tool(map, ColonyHud.ArchitectCategory.ZONES, "zone_home", "Home Zone [J]: Drag left mouse to paint Home area · Right-Click / Esc: Cancel")
		KEY_ESCAPE:
			map.placement = ""
			map.colony_hud.selected_tool_id = ""
			map.selecting = false
			map.tactical_cursor_order = ""
		KEY_T:
			open_teleport_dialog(map)
	map.queue_redraw()


static func handle_mouse_input(map: Node2D, event: InputEvent) -> void:
	map.queue_redraw()
	if event is InputEventMouse:
		map.mouse_in_window = true
		map.mouse_screen_pos = event.position
	if event is InputEventMouseMotion:
		if event.button_mask & MOUSE_BUTTON_MASK_MIDDLE:
			map._pan_camera(-map._screen_delta(event.relative))
		elif map.minimap.dragging and (event.button_mask & MOUSE_BUTTON_MASK_LEFT):
			if not map.commander_mode or map.tactical_paused:
				map._focus_camera(map.minimap.screen_to_world_pos(event.position, map, map.get_viewport_rect().size))
		elif map.selecting and map.is_strategic_zoom() and (event.button_mask & MOUSE_BUTTON_MASK_LEFT):
			map._pan_camera(-map._screen_delta(event.relative))
		if map.selecting:
			map.select_end = event.position
	elif event is InputEventMouseButton:
		var tile: Vector2i = map._screen_tile(event.position)
		match event.button_index:
			MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN:
				if event.pressed and not map.is_in_supermarket_interior():
					var base_z: float = map.target_zoom_level if map._zoom_animating else map.zoom_level
					var next_z := clampf(base_z * (1.15 if event.button_index == MOUSE_BUTTON_WHEEL_UP else 1.0 / 1.15), map.MIN_LOCAL_ZOOM, map.MAX_ZOOM)
					map.set_zoom_target(next_z, event.position)
			MOUSE_BUTTON_LEFT:
				if event.pressed:
					if event.alt_pressed:
						map._inspect_at_screen_pos(event.position)
					else:
						var hud_res: Dictionary = map.colony_hud.handle_click(event.position, map.colonists, map.scheduler, false, map.bills)
						if bool(hud_res.get("handled", false)):
							if hud_res.has("teleport_open"):
								open_teleport_dialog(map)
							elif hud_res.has("draft_toggle"):
								toggle_draft_selected(map)
							elif hud_res.has("commander_toggle"):
								toggle_commander_mode(map)
							elif hud_res.has("save_game"):
								map.save_game(false)
							elif hud_res.has("load_game"):
								map.load_game()
							elif hud_res.has("unlock_leader_skill"):
								var res_s := Leadership.unlock_leader_skill(Leadership.find_leader(map.colonists), String(hud_res["unlock_leader_skill"]))
								map.last_event_msg = String(res_s.get("msg", ""))
							elif hud_res.has("select_research"):
								var res_r: Dictionary = map.power_mgr.set_active_research(String(hud_res["select_research"]), map.colonists)
								if bool(res_r.get("ok", false)):
									map.last_event_msg = "Researching: %s" % String(res_r.get("label", ""))
								else:
									map.last_event_msg = String(res_r.get("reason", "Cannot research"))
							elif hud_res.has("cycle_stance"):
								Tactics.cycle_stance(map, map._get_selected_colonists())
							elif hud_res.has("cycle_formation"):
								map.active_formation = (int(map.active_formation) + 1) % 3
								map.last_event_msg = "Formation: %s" % Tactics.FORMATION_LABELS[int(map.active_formation)]
							elif hud_res.has("order_hold"):
								Tactics.order_hold_position(map, map._get_selected_colonists())
							elif hud_res.has("order_attack_move"):
								map.tactical_cursor_order = "attack_move"
								map.last_event_msg = "Attack-Move [Z]: Right-click target tile"
							elif hud_res.has("order_patrol"):
								map.tactical_cursor_order = "patrol"
								map.last_event_msg = "Patrol [Y]: Right-click patrol endpoint"
							elif hud_res.has("alert_toggle"):
								map.colony_alert_active = not map.colony_alert_active
								map.last_event_msg = "ALERT ON: Civilians taking shelter!" if map.colony_alert_active else "Alert cleared · Colonists resume normal duties"
							elif hud_res.has("faction_action"):
								var act: String = String(hud_res["faction_action"])
								var drop_t: Vector2i = map.pawn.get_tile_coords() if map.pawn != null else Vector2i.ZERO
								var fl_id: int = map.pawn.pos.floor_id if map.pawn != null else 0
								var f_out: Dictionary = {}
								if act == "faction_trade_med":
									f_out = map.factions_mgr.trade_with_faction("tram_yte_thu_duc", "wood", 5, "medkit", 2, map.sim, drop_t, fl_id)
								elif act == "faction_trade_meal":
									f_out = map.factions_mgr.trade_with_faction("cho_nong_san", "scrap", 5, "meal", 4, map.sim, drop_t, fl_id)
								elif act == "exp_medical_run":
									f_out = map.factions_mgr.start_expedition("medical_run", map.colonists, drop_t, fl_id, map.scheduler)
								elif act == "exp_supply_scavenge":
									f_out = map.factions_mgr.start_expedition("supply_scavenge", map.colonists, drop_t, fl_id, map.scheduler)
								if not f_out.is_empty():
									map.last_event_msg = String(f_out.get("event_msg", ""))
							elif hud_res.has("use_area_map"):
								var m_tile: Vector2i = map.pawn.get_tile_coords() if map.pawn != null else map.camera_focus_world_pos.to_tile_coords()
								var m_floor: int = map.pawn.pos.floor_id if map.pawn != null else 0
								var m_out: Dictionary = map.exploration.use_area_map(map.sim, m_tile, Exploration.AREA_MAP_RADIUS_M, m_floor)
								map.last_event_msg = String(m_out.get("event_msg", ""))
							elif hud_res.has("caravan_poi"):
								var pid_poi: String = String(hud_res["caravan_poi"])
								var poi_rec: Dictionary = map.exploration.discovered_pois.get(pid_poi, {}) as Dictionary
								var base_t: Vector2i = map.pawn.get_tile_coords() if map.pawn != null else Vector2i.ZERO
								var b_fl: int = map.pawn.pos.floor_id if map.pawn != null else 0
								var sel_sq: Array[ColonistPawn] = map._get_selected_colonists()
								if sel_sq.is_empty():
									sel_sq = map.factions_mgr.get_available_defenders(map.colonists)
								var car_res: Dictionary = map.factions_mgr.start_poi_caravan(poi_rec, sel_sq, base_t, b_fl, map.sim, map.scheduler, map.exploration, true)
								map.last_event_msg = String(car_res.get("event_msg", ""))
							elif hud_res.has("bill_updated"):
								map.last_event_msg = "Updated Workbench Production Bills."
							elif hud_res.has("accept_wanderer"):
								map.accept_wanderer(hud_res["accept_wanderer"] as ColonistPawn)
							elif hud_res.has("decline_wanderer"):
								map.decline_wanderer(hud_res["decline_wanderer"] as ColonistPawn)
							elif hud_res.has("selected_colonist_index"):
								var s_idx := int(hud_res["selected_colonist_index"])
								if s_idx >= 0 and s_idx < map.colonists.size():
									if map.commander_mode:
										cycle_direct_control_pawn(map, map.colonists[s_idx])
									else:
										if not event.shift_pressed:
											for c_p: ColonistPawn in map.colonists:
												c_p.is_selected = false
										map.colonists[s_idx].is_selected = true
										map.pawn = map.colonists[s_idx]
										map._focus_camera(map.pawn.pos)
							else:
								map.placement = String(hud_res.get("tool", ""))
								if hud_res.has("work_updated"):
									map.last_event_msg = "Updated Work Priorities."
								elif not hud_res.has("work_tab_toggled"):
									map.last_event_msg = "Tool: %s" % map.placement if map.placement != "" else "Cleared tool"
							return
						var vp_cur := map.get_viewport_rect().size
						if map.minimap.get_rect(vp_cur).has_point(event.position):
							map.minimap.dragging = true
							if not map.commander_mode or map.tactical_paused:
								map._focus_camera(map.minimap.screen_to_world_pos(event.position, map, vp_cur))
							return
						if map.colony_hud.is_pointer_over_ui(event.position, vp_cur):
							return
						if map.commander_mode and map.placement == "":
							var ctrl_d: ColonistPawn = map.get_direct_controlled_pawn()
							if ctrl_d != null:
								ColonistStepper.direct_attack_toward(map, ctrl_d, event.position, map.screen_to_world_pos(event.position))
							return
						map.selecting = true
						map.select_start = event.position
						map.select_end = map.select_start
						map.designation_start_tile = tile
				elif map.minimap.dragging:
					map.minimap.dragging = false
				elif map.selecting:
					map.selecting = false
					if map.colony_hud.is_pointer_over_ui(event.position, map.get_viewport_rect().size):
						return
					if map.is_strategic_zoom():
						if map.select_start.distance_to(event.position) < 5.0:
							map._inspect_at_screen_pos(event.position)
							var delta_m: Vector2 = map._screen_delta(event.position - map.get_viewport_rect().size * 0.5)
							map._pan_camera(delta_m)
							if map.sim.streamer.reader != null and "metadata" in map.sim.streamer.reader:
								var meta: Dictionary = map.sim.streamer.reader.get("metadata")
								var loc: String = map.Coordinates.format_location(map.camera_focus_world_pos, meta)
								if loc != "":
									map.last_event_msg = "Vietnam Map: %s · Scroll up to zoom into street view" % loc
					elif map.placement != "":
						map.select_end = event.position
						designate_rect(map, tile)
					else:
						var drag_box := Rect2(map.select_start, event.position - map.select_start).abs()
						var first_selected: ColonistPawn = null
						for c_pawn: ColonistPawn in map.colonists:
							var feet: Vector2 = map._screen_pos(c_pawn.pos)
							var hit := Rect2(feet - Vector2(18, 48) * map.zoom_level, Vector2(36, 52) * map.zoom_level) if map.isometric_mode else Rect2(feet - Vector2(6, 6), Vector2(12, 12))
							var hit_pawn := hit.has_point(event.position) or (drag_box.size.length() >= 5.0 and drag_box.intersects(hit))
							c_pawn.is_selected = hit_pawn or (event.shift_pressed and c_pawn.is_selected)
							if c_pawn.is_selected and first_selected == null:
								first_selected = c_pawn
						if first_selected != null:
							map.pawn = first_selected
						elif map.select_start.distance_to(event.position) < 8.0:
							var clicked_wanderer: ColonistPawn = null
							for w_pawn: ColonistPawn in map.pending_wanderers:
								var feet: Vector2 = map._screen_pos(w_pawn.pos)
								var hit := Rect2(feet - Vector2(18, 48) * map.zoom_level, Vector2(36, 52) * map.zoom_level) if map.isometric_mode else Rect2(feet - Vector2(6, 6), Vector2(12, 12))
								if hit.has_point(event.position):
									clicked_wanderer = w_pawn
									break
							if clicked_wanderer != null:
								map.accept_wanderer(clicked_wanderer)
							else:
								var floor_id: int = map.pawn.pos.floor_id if map.pawn != null else 0
								var st_at: Dictionary = map.sim.streamer.get_placed_structure(map.sim.region_id, tile.x, tile.y, floor_id)
								if String(st_at.get("id", "")) == "workbench":
									map.colony_hud.open_station_bills(tile, floor_id, "workbench")
									map.last_event_msg = "Workbench selected · Manage cooking & crafting bills"
								else:
									map._inspect_at_screen_pos(event.position)
			MOUSE_BUTTON_RIGHT:
				if event.pressed:
					if map.placement != "":
						map.placement = ""
						map.colony_hud.selected_tool_id = ""
						map.selecting = false
						map.last_event_msg = "Build tool closed · Select colonists and right-click to order"
						return
					if map.colony_hud.show_work_tab:
						var rev_res: Dictionary = map.colony_hud.handle_click(event.position, map.colonists, map.scheduler, true)
						if bool(rev_res.get("handled", false)):
							map.last_event_msg = "Updated Work Priorities."
							return
					if map.colony_hud.is_pointer_over_ui(event.position, map.get_viewport_rect().size):
						return
					for w_pawn: ColonistPawn in map.pending_wanderers:
						var w_tile := w_pawn.get_tile_coords()
						if w_tile == tile or w_pawn.pos.distance_meters_to(WorldPosition.from_meters(map.sim.region_id, float(tile.x) + 0.5, float(tile.y) + 0.5, w_pawn.pos.floor_id)) <= 1.5:
							map.accept_wanderer(w_pawn)
							return
					var sel_pawns: Array[ColonistPawn] = map._get_selected_colonists()
					if sel_pawns.is_empty():
						return
					# In Management Mode, context orders own the leader until [L] cycles back to AI.
					for controlled: ColonistPawn in sel_pawns:
						if controlled.is_leader and not controlled.downed and not controlled.on_expedition:
							ColonistStepper.interrupt_player_order(map, controlled)
							controlled.player_controlled = true
							# Group movement retains the group's explicit combat stance.
							if sel_pawns.size() == 1:
								controlled.set_drafted(false)
					var enemy := zombie_under_cursor(map, event.position, tile)
					if not enemy.is_empty():
						for attacker: ColonistPawn in sel_pawns:
							if attacker.downed or attacker.on_expedition:
								continue
							ColonistStepper.interrupt_player_order(map, attacker)
							attacker.set_drafted(true)
							attacker.attack_target = enemy
						map.attack_target = enemy
						map.tactical_cursor_order = ""
						map.last_event_msg = "Attack ordered · Right-click ground to move"
						return
					if map.tactical_cursor_order == "attack_move":
						Tactics.order_attack_move(map, sel_pawns, tile)
						map.tactical_cursor_order = ""
						return
					if map.tactical_cursor_order == "patrol":
						Tactics.order_patrol(map, sel_pawns, tile)
						map.tactical_cursor_order = ""
						return
					var lead: ColonistPawn = map.pawn if map.pawn != null and map.pawn.is_selected else sel_pawns[0]
					var surv_at: Dictionary = map._find_unrescued_survivor_at(tile)
					if not surv_at.is_empty():
						ColonyJobRunner.designate_rescue_survivor(map.sim, map.scheduler, surv_at, lead.pos.floor_id)
					if not lead.is_drafted and lead.is_mounted() and tile == lead.get_tile_coords():
						ColonistStepper.dismount_pawn(map, lead)
						return
					if not lead.is_drafted and not lead.downed:
						if not event.shift_pressed:
							var hit_trees: Array[Vector2i] = JobScanner.find_trees_near_screen_pos(map, event.position, lead.pos.floor_id)
							if not hit_trees.is_empty():
								var tree_tile: Vector2i = hit_trees[0]
								var chop_ticket: JobTicket = null
								for existing_t: JobTicket in map.scheduler.get_tickets_at_tile(tree_tile):
									if existing_t.job_type == JobTicket.JobType.CHOP_TREE:
										chop_ticket = existing_t
										break
								if chop_ticket == null:
									var tpos := WorldPosition.from_meters(map.sim.region_id, float(tree_tile.x) + 0.5, float(tree_tile.y) + 0.5, lead.pos.floor_id)
									chop_ticket = map.scheduler.create_ticket(JobTicket.JobType.CHOP_TREE, tpos, 2.0, {"tile": tree_tile, "floor_id": lead.pos.floor_id})
								if map.scheduler.force_assign_ticket(lead, chop_ticket):
									map.last_event_msg = "%s: Chopping tree at %s." % [lead.display_name, str(tree_tile)]
								else:
									map.last_event_msg = "Tree at %s is already assigned to another colonist." % str(tree_tile)
								return
					if not lead.is_drafted:
						ColonyJobRunner.queue_missing_haul_jobs(map.sim, map.zones, map.scheduler)
						ColonyJobRunner.queue_growing_jobs(map.sim, map.zones, map.scheduler)
					var tile_tickets: Array[JobTicket] = map.scheduler.get_tickets_at_tile(tile)
					if not lead.is_drafted and not tile_tickets.is_empty():
						map.pawn = lead
						open_work_menu(map, tile, event.position, lead, event.shift_pressed or tile_tickets.size() > 1)
						if not event.shift_pressed and tile_tickets.size() == 1:
							if map.scheduler.force_assign_ticket(lead, tile_tickets[0]):
								map.last_event_msg = "%s: Assigned %s at %s." % [lead.display_name, tile_tickets[0].get_work_category().capitalize(), str(tile)]
							else:
								map.last_event_msg = "Job at %s is already assigned to another colonist." % str(tile)
						return
					if not lead.is_drafted and not lead.downed and not event.shift_pressed:
						var gitems: Array = map.sim.get_ground_items_at_tile(tile, lead.pos.floor_id)
						if not gitems.is_empty():
							var first_type := String(gitems[0].get("item_type", ""))
							var dest: Vector2i = map.zones.find_nearest_stockpile_tile(tile, map.sim, first_type, lead.pos.floor_id)
							if dest.x == 2147483647:
								map.last_event_msg = "Paint a Stockpile Zone [P] first to haul %s." % first_type.capitalize()
								return
							ColonyJobRunner.queue_missing_haul_jobs(map.sim, map.zones, map.scheduler)
							for ht: JobTicket in map.scheduler.get_tickets_at_tile(tile):
								if ht.job_type == JobTicket.JobType.HAUL_ITEM and map.scheduler.force_assign_ticket(lead, ht):
									map.last_event_msg = "%s: Hauling %s to Stockpile." % [lead.display_name, first_type.capitalize()]
									return
					if not lead.is_drafted and not lead.downed:
						var crate_at: Dictionary = ColonistStepper.find_lootable_crate_at(map.sim, tile, lead.pos.floor_id)
						if not crate_at.is_empty():
							lead.pending_mount_vehicle = {}
							var cpos := WorldPosition.from_meters(map.sim.region_id, float(tile.x) + 0.5, float(tile.y) + 0.5, lead.pos.floor_id)
							if lead.pos.distance_meters_to(cpos) <= 1.85:
								ColonistStepper.loot_crate_entity(map, lead, crate_at)
							else:
								var c_start := lead.get_tile_coords()
								var crate_path := Navigation.find_path_to_work_tile(map.sim, c_start, tile, lead.pos.floor_id)
								if not crate_path.is_empty():
									var old_cjob: JobTicket = map.scheduler.get_ticket(lead.current_job_id)
									if old_cjob != null:
										old_cjob.release_reservation()
									lead.current_job_id = ""
									lead.active_need_goal = ""
									lead.pending_interact_entity = crate_at
									var approach: Vector2i = crate_path.back()
									lead.clear_navigation()
									lead.nav_path_tiles = crate_path.slice(Navigation.steering_index(map.sim, lead.pos, crate_path))
									lead.target_world_pos = WorldPosition.new(map.sim.region_id, approach.x * 1000 + 500, approach.y * 1000 + 500, lead.pos.floor_id)
									lead.state = ColonistPawn.State.MOVING
									map.last_event_msg = "%s is heading to loot the crate…" % lead.display_name
								else:
									lead.pending_interact_entity = {}
									map.last_event_msg = Navigation.explain_unreachable(map.sim, c_start, tile, lead.pos.floor_id)
							return
					var veh_at: Dictionary = VehicleRenderer.find_vehicle_at(map, event.position, tile) if VehicleRenderer.VEHICLES_ENABLED else {}
					if VehicleRenderer.VEHICLES_ENABLED and not veh_at.is_empty() and not lead.downed:
						if event.shift_pressed and not lead.is_drafted:
							var salv_t: JobTicket = JobScanner.designate_salvage_vehicle(map.sim, map.scheduler, veh_at, lead.pos.floor_id)
							if salv_t != null:
								map.scheduler.force_assign_ticket(lead, salv_t)
								map.last_event_msg = "%s: Salvaging vehicle at %s." % [lead.display_name, str(veh_at.get("tile", tile))]
								return
						var wm := veh_at.get("world_m", Vector2.ZERO) as Vector2
						var vpos := WorldPosition.from_meters(map.sim.region_id, wm.x, wm.y, lead.pos.floor_id)
						lead.pending_interact_entity = {}
						if lead.pos.distance_meters_to(vpos) <= 2.4:
							ColonistStepper.mount_pawn_to_vehicle(map, lead, veh_at)
						else:
							var old_vjob: JobTicket = map.scheduler.get_ticket(lead.current_job_id)
							if old_vjob != null:
								old_vjob.release_reservation()
							lead.current_job_id = ""
							lead.active_need_goal = ""
							lead.pending_mount_vehicle = veh_at
							if map._order_move_pawn(lead, vpos.to_tile_coords()):
								map.last_event_msg = "%s is heading to mount the vehicle…" % lead.display_name
							else:
								lead.pending_mount_vehicle = {}
						return
					for sp_clear: ColonistPawn in sel_pawns:
						sp_clear.pending_mount_vehicle = {}
						sp_clear.pending_interact_entity = {}
					if lead.is_drafted:
						var clicked_zombie: Dictionary = zombie_under_cursor(map, event.position, tile)
						if not clicked_zombie.is_empty():
							tile = (clicked_zombie["pos"] as WorldPosition).to_tile_coords()
						for sp_atk: ColonistPawn in sel_pawns:
							sp_atk.attack_target = clicked_zombie if sp_atk.is_drafted else {}
						if not clicked_zombie.is_empty():
							map.attack_target = clicked_zombie
					order_group_move(map, sel_pawns, tile)


static func order_group_move(map: Node2D, pawns: Array[ColonistPawn], tile: Vector2i) -> void:
	var moving_pawns: Array[ColonistPawn] = []
	var reachable_pawns: Array[ColonistPawn] = []
	var reason := ""
	for p in pawns:
		if p == null or p.downed:
			continue
		moving_pawns.append(p)
		var p_start := p.get_tile_coords()
		if p_start == tile or not Navigation.find_path(map.sim, p_start, tile, p.pos.floor_id).is_empty():
			reachable_pawns.append(p)
		else:
			p.clear_navigation()
			p.target_world_pos = null
			p.attack_target = {}
			p.state = ColonistPawn.State.IDLE
			if reason == "":
				reason = Navigation.explain_unreachable(map.sim, p_start, tile, p.pos.floor_id)
	if moving_pawns.is_empty():
		return
	var dest_map := Tactics.compute_formation_tiles(map.sim, reachable_pawns, tile, int(map.active_formation), map.facing_dir) if not reachable_pawns.is_empty() else {}
	var moved := 0
	for p in reachable_pawns:
		var p_start := p.get_tile_coords()
		var dest: Vector2i = dest_map.get(p.pawn_id, tile) as Vector2i
		ColonistStepper.interrupt_player_order(map, p)
		var assigned := false
		if p_start == dest:
			p.clear_navigation()
			p.target_world_pos = null
			p.state = ColonistPawn.State.IDLE
			assigned = true
			moved += 1
		else:
			var path := Navigation.find_path(map.sim, p_start, dest, p.pos.floor_id)
			if not path.is_empty():
				p.clear_navigation()
				p.nav_path_tiles = path.slice(Navigation.steering_index(map.sim, p.pos, path))
				p.target_world_pos = WorldPosition.new(map.sim.region_id, dest.x * 1000 + 500, dest.y * 1000 + 500, p.pos.floor_id)
				p.state = ColonistPawn.State.MOVING
				p.tactical_order = ColonistPawn.TacticalOrder.NONE
				assigned = true
				moved += 1
		if not assigned:
			p.clear_navigation()
			p.target_world_pos = null
			p.attack_target = {}
			p.state = ColonistPawn.State.IDLE
			if reason == "":
				reason = Navigation.explain_unreachable(map.sim, p_start, tile, p.pos.floor_id)
	if moved > 0:
		map._refresh_window()
		map.last_event_msg = "Move ordered: %d/%d colonists · %s" % [moved, pawns.size(), "Space to resume" if map.tactical_paused else str(tile)]
	else:
		map.last_event_msg = reason if reason != "" else "No reachable path to %s." % str(tile)


static func tool_to_buildable_kind(tool_id: String) -> int:
	match tool_id:
		"wall", "bp_wood_wall":
			return BlueprintManager.BuildableKind.WOOD_WALL
		"bp_metal_wall":
			return BlueprintManager.BuildableKind.METAL_WALL
		"bp_wood_door":
			return BlueprintManager.BuildableKind.WOOD_DOOR
		"bp_wood_floor":
			return BlueprintManager.BuildableKind.WOOD_FLOOR
		"bp_bed":
			return BlueprintManager.BuildableKind.BED
		"bp_workbench":
			return BlueprintManager.BuildableKind.WORKBENCH
		"bp_storage_crate":
			return BlueprintManager.BuildableKind.STORAGE_CRATE
		"bp_sandbag":
			return BlueprintManager.BuildableKind.SANDBAG
		"bp_spike_trap":
			return BlueprintManager.BuildableKind.SPIKE_TRAP
		"bp_lamp":
			return BlueprintManager.BuildableKind.LAMP
		"bp_generator":
			return BlueprintManager.BuildableKind.GENERATOR
		"bp_fridge":
			return BlueprintManager.BuildableKind.FRIDGE
		"bp_watchtower":
			return BlueprintManager.BuildableKind.WATCHTOWER
		"bp_gate":
			return BlueprintManager.BuildableKind.GATE
		_:
			return -1


static func designate_rect(map: Node2D, tile: Vector2i) -> void:
	var start: Vector2i = map.designation_start_tile
	var min_t := start.min(tile)
	var max_t := start.max(tile)
	var floor_id: int = map.pawn.pos.floor_id

	match map.placement:
		"home", "zone_home":
			map.zones.paint_rect(min_t, max_t, ZoneManager.ZoneType.HOME, floor_id)
			map._refresh_window()
			map.last_event_msg = "Painted Home Zone (%s -> %s)." % [min_t, max_t]
			return
		"zone_stockpile":
			map.zones.paint_rect(min_t, max_t, ZoneManager.ZoneType.STOCKPILE, floor_id)
			var queued := ColonyJobRunner.queue_missing_haul_jobs(map.sim, map.zones, map.scheduler)
			map._refresh_window()
			map.last_event_msg = "Painted Stockpile (%s -> %s) · %d haul jobs queued." % [min_t, max_t, queued]
			return
		"zone_growing":
			map.zones.paint_rect(min_t, max_t, ZoneManager.ZoneType.GROWING, floor_id)
			var planted_q := ColonyJobRunner.queue_growing_jobs(map.sim, map.zones, map.scheduler)
			map._refresh_window()
			map.last_event_msg = "Painted Growing Zone (%s -> %s) · %d farm jobs queued." % [min_t, max_t, planted_q]
			return
		"zone_forestry":
			map.zones.paint_rect(min_t, max_t, ZoneManager.ZoneType.FORESTRY, floor_id)
			var chopped_q := ColonyJobRunner.queue_forestry_jobs(map.sim, map.zones, map.scheduler, floor_id)
			map._refresh_window()
			map.last_event_msg = "Painted Logging Zone (%s -> %s) · %d tree(s) queued." % [min_t, max_t, chopped_q]
			return
		"zone_clear":
			map.zones.paint_rect(min_t, max_t, ZoneManager.ZoneType.NONE, floor_id)
			map._refresh_window()
			map.last_event_msg = "Cleared zone (%s -> %s)." % [min_t, max_t]
			return
		"chop_tree":
			var trees: Array[Vector2i] = []
			if map.select_start.distance_to(map.select_end) < 8.0:
				trees = JobScanner.find_trees_near_screen_pos(map, map.select_end, floor_id)
			else:
				var drag_box := Rect2(map.select_start, map.select_end - map.select_start).abs()
				trees = JobScanner.find_trees_in_screen_box(map, drag_box, min_t, max_t, floor_id)
			if trees.is_empty():
				for ty in range(min_t.y, max_t.y + 1):
					for tx in range(min_t.x, max_t.x + 1):
						var t := Vector2i(tx, ty)
						if JobScanner.has_tree_at(map.sim, t, floor_id):
							trees.append(t)
			var n_chop := 0
			for t_tile in trees:
				if not map.scheduler.get_tickets_at_tile(t_tile).is_empty():
					continue
				var tpos := WorldPosition.from_meters(map.sim.region_id, float(t_tile.x) + 0.5, float(t_tile.y) + 0.5, floor_id)
				map.scheduler.create_ticket(JobTicket.JobType.CHOP_TREE, tpos, 2.0, {"tile": t_tile, "floor_id": floor_id})
				n_chop += 1
			if n_chop > 0:
				var choppers := 0
				for c: ColonistPawn in map.colonists:
					if not c.downed and not c.is_drafted and int(c.work_priorities.get("chop", 3)) > 0:
						choppers += 1
				if choppers == 0:
					map.last_event_msg = "Marked %d tree(s) to chop · WARNING: Enable 'Chop' priority in Work [Tab]!" % n_chop
				else:
					map.last_event_msg = "Marked %d tree(s) to chop (%d colonist(s) available)." % [n_chop, choppers]
			else:
				map.last_event_msg = "No trees found in the selected area."
			return
		"deconstruct":
			var n_dec := ColonyJobRunner.designate_deconstruct_rect(map.sim, map.blueprints, map.scheduler, min_t, max_t, floor_id)
			map.last_event_msg = "Designated %d structures to deconstruct." % n_dec
			return
		"salvage_vehicle":
			var vrect := Rect2i(min_t - Vector2i(1, 1), max_t - min_t + Vector2i(3, 3))
			var vehs := VehicleRenderer.collect_visible_vehicles(map, vrect)
			if vehs.is_empty() and min_t == max_t:
				var single_v := VehicleRenderer.find_vehicle_at(map, map.select_end, min_t)
				if not single_v.is_empty():
					vehs.append(single_v)
			var n_salv := 0
			for veh: Dictionary in vehs:
				var t_s := JobScanner.designate_salvage_vehicle(map.sim, map.scheduler, veh, floor_id)
				if t_s != null:
					n_salv += 1
			map.last_event_msg = "Marked %d vehicle(s) to salvage." % n_salv if n_salv > 0 else "No vehicles found in selected area."
			return
		"scavenge_building":
			var n_scav := 0
			var scan_pts: Array[Vector2i] = [tile]
			for ty in range(min_t.y, max_t.y + 1):
				for tx in range(min_t.x, max_t.x + 1):
					var p := Vector2i(tx, ty)
					if p != tile:
						scan_pts.append(p)
					if scan_pts.size() >= 64:
						break
				if scan_pts.size() >= 64:
					break
			for pt in scan_pts:
				var insp: Dictionary = map.sim.inspect_tile(pt.x, pt.y, floor_id)
				for ent: Dictionary in insp.get("entities", []):
					if String(ent.get("kind", ent.get("role", ""))) == "building":
						var t_sc := JobScanner.designate_scavenge_building(map.sim, map.scheduler, ent, pt, floor_id)
						if t_sc != null:
							n_scav += 1
			map.last_event_msg = "Queued Scavenge for %d building(s)." % n_scav if n_scav > 0 else "No unlooted building found at target."
			return
		"scout_recon":
			var sel_s: Array[ColonistPawn] = map._get_selected_colonists()
			var scout: ColonistPawn = Exploration.pick_best_scout(sel_s if not sel_s.is_empty() else map.colonists)
			var sc_res: Dictionary = Exploration.dispatch_scout_recon(map, scout, tile)
			map.last_event_msg = String(sc_res.get("event_msg", ""))
			return
		"adapt_building":
			var bldg := BuildingAdapter.find_building_at_tile(map.sim, tile, floor_id)
			if bldg.is_empty():
				map.last_event_msg = "Click inside an existing building to adapt it"
				return
			map.work_menu.clear()
			for r_key: String in ["warehouse", "shelter", "clinic", "workshop"]:
				var spec := BuildingAdapter.ROLES[r_key] as Dictionary
				var cost_s := Templates.format_cost_short(spec["cost"] as Dictionary)
				map.work_menu.add_item("Adapt -> %s (%s)" % [String(spec["label"]), cost_s])
				map.work_menu.set_item_metadata(map.work_menu.item_count - 1, {"kind": "adapt_building", "building": bldg, "role": r_key, "floor_id": floor_id})
			var mpt: Vector2 = map.mouse_screen_pos
			map.work_menu.position = Vector2i(mpt) if map.get_viewport().gui_embed_subwindows else Vector2i(map.get_viewport().get_screen_transform() * mpt)
			map.work_menu.popup()
			return
		"barricade_door":
			ColonistStepper.barricade_door_at(map, map.pawn, tile)
			return
		"clear_area":
			var squad: Array[ColonistPawn] = map._get_selected_colonists()
			if squad.is_empty():
				squad = map.factions_mgr.get_available_defenders(map.colonists)
			if squad.is_empty():
				map.last_event_msg = "No healthy defenders available to clear area"
				return
			for sp: ColonistPawn in squad:
				sp.set_drafted(true)
			var center_t := (min_t + max_t) / 2
			Tactics.order_attack_move(map, squad, center_t)
			return
		"cancel":
			var canceled := 0
			for ty in range(min_t.y, max_t.y + 1):
				for tx in range(min_t.x, max_t.x + 1):
					var t := Vector2i(tx, ty)
					if map.blueprints.cancel_blueprint(map.sim, t, floor_id):
						canceled += 1
					canceled += map.scheduler.cancel_tickets_at_tile(t)
			map.last_event_msg = "Canceled %d blueprints / jobs." % canceled
			return

	if Templates.is_template_tool(map.placement):
		var tpl_res: Dictionary = Templates.place_template(map.sim, map.blueprints, map.scheduler, map.power_mgr, map.placement, tile, map.template_rotation, floor_id)
		if bool(tpl_res.get("ok", false)):
			map.last_event_msg = "Planned %s (%d tiles · %s) · %s" % [
				String(tpl_res.get("label", "")),
				int(tpl_res.get("placed", 0)),
				Templates.format_cost_short(tpl_res.get("cost", {}) as Dictionary),
				"Space to resume" if map.tactical_paused else "Undrafted builders will haul & build",
			]
			map._refresh_window()
		else:
			map.last_event_msg = String(tpl_res.get("reason", "Cannot place template here."))
		return

	var kind := tool_to_buildable_kind(map.placement)
	if kind < 0:
		return
	var bid := String(BlueprintManager.CATALOG[kind]["id"])
	if not map.power_mgr.is_buildable_unlocked(bid):
		map.last_event_msg = "Locked: research required tech in Tech panel"
		return
	var placed := 0
	var rejected := ""
	for cur in get_build_tiles(start, tile, kind):
		var error: String = map.blueprints.get_placement_error(map.sim, cur, kind, floor_id)
		if error != "":
			rejected = error
			continue
		var bp: Dictionary = map.blueprints.place_blueprint(map.sim.region_id, cur, kind, floor_id)
		if not bp.is_empty():
			map.scheduler.create_ticket(JobTicket.JobType.CONSTRUCT_BLUEPRINT, bp["pos"], float(bp["work_total_sec"]), {"tile": cur, "floor_id": floor_id})
			placed += 1
	if placed > 0:
		map.last_event_msg = "Planned %d %s · %s" % [placed, BlueprintManager.CATALOG[kind]["label"], "Space to resume" if map.tactical_paused else "Undrafted builders will gather materials and build"]
		map._refresh_window()
	else:
		map.last_event_msg = rejected if rejected != "" else "Cannot place blueprint on this tile."


static func get_build_tiles(start: Vector2i, end: Vector2i, kind: int) -> Array[Vector2i]:
	var last := end
	if kind == BlueprintManager.BuildableKind.WOOD_WALL or kind == BlueprintManager.BuildableKind.METAL_WALL:
		if absi(end.x - start.x) >= absi(end.y - start.y):
			last.y = start.y
		else:
			last.x = start.x
	elif kind != BlueprintManager.BuildableKind.WOOD_FLOOR:
		return [end]
	# Bound drag work to keep accidental off-screen gestures responsive.
	last = start + (last - start).clamp(Vector2i(-31, -31), Vector2i(31, 31))
	var tiles: Array[Vector2i] = []
	for y in range(mini(start.y, last.y), maxi(start.y, last.y) + 1):
		for x in range(mini(start.x, last.x), maxi(start.x, last.x) + 1):
			tiles.append(Vector2i(x, y))
	return tiles


static func open_work_menu(map: Node2D, tile: Vector2i, point: Vector2, target_pawn: ColonistPawn = null, show_popup: bool = true) -> void:
	var owner_pawn: ColonistPawn = target_pawn if target_pawn != null else map.pawn
	map.work_menu.set_meta("target_pawn", owner_pawn)
	map.work_menu.clear()
	for ticket: JobTicket in map.scheduler.get_tickets_at_tile(tile):
		var label := "Prioritize Construction"
		match ticket.job_type:
			JobTicket.JobType.CHOP_TREE:
				label = "Prioritize Chopping"
			JobTicket.JobType.DECONSTRUCT:
				label = "Prioritize Deconstruct"
			JobTicket.JobType.HAUL_ITEM:
				label = "Prioritize Hauling"
			JobTicket.JobType.RESCUE_SURVIVOR:
				label = "Prioritize Rescue"
			JobTicket.JobType.PLANT_CROP, JobTicket.JobType.HARVEST_CROP:
				label = "Prioritize Farming"
		map.work_menu.add_item(label)
		map.work_menu.set_item_metadata(map.work_menu.item_count - 1, ticket.ticket_id)
	if not map.work_menu.item_count:
		map.work_menu.add_item("No jobs on this tile")
		map.work_menu.set_item_disabled(0, true)
	if show_popup:
		map.work_menu.position = Vector2i(point) if map.get_viewport().gui_embed_subwindows else Vector2i(map.get_viewport().get_screen_transform() * point)
		map.work_menu.popup()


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
