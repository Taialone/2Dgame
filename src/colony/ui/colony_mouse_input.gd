class_name ColonyMouseInput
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
const LeaderSquad = preload("res://src/colony/pawn/leader_squad_controller.gd")
const RoleDirector = preload("res://src/colony/jobs/colony_role_director.gd")
const CommanderBar = preload("res://scripts/ui/commander_bar_hud.gd")


static func _find_teleport_tile(map: Node2D, tile: Vector2i, floor_id: int) -> Dictionary:
	var cx := floori(float(tile.x) / float(ChunkData.SIZE))
	var cy := floori(float(tile.y) / float(ChunkData.SIZE))
	var ch: ChunkData = map.sim.streamer.get_chunk(map.sim.region_id, cx, cy, floor_id)
	if ch == null:
		return {"ok": true, "tile": tile}
	if map.sim.is_tile_walkable(tile.x, tile.y, floor_id):
		return {"ok": true, "tile": tile}
	for r in range(1, 7):
		for dy in range(-r, r + 1):
			for dx in range(-r, r + 1):
				if absi(dx) != r and absi(dy) != r:
					continue
				var cand := Vector2i(tile.x + dx, tile.y + dy)
				if map.sim.is_tile_walkable(cand.x, cand.y, floor_id):
					return {"ok": true, "tile": cand}
	return {"ok": false}


static func teleport_leader_to(map: Node2D, tile: Vector2i) -> bool:
	var ldr: ColonistPawn = Leadership.find_leader(map.colonists)
	if ldr == null or ldr.downed or ldr.on_expedition:
		return false
	var res := _find_teleport_tile(map, tile, ldr.pos.floor_id)
	if not bool(res.get("ok", false)):
		map.last_event_msg = "Cannot teleport into blocked terrain."
		return false
	var dest_tile := res["tile"] as Vector2i
	ColonistStepper.interrupt_player_order(map, ldr)
	ldr.clear_navigation()
	ldr.attack_target = {}
	ldr.state = ColonistPawn.State.IDLE
	ldr.pos = WorldPosition.from_meters(map.sim.region_id, float(dest_tile.x) + 0.5, float(dest_tile.y) + 0.5, ldr.pos.floor_id)
	map.sim.player_pos = ldr.pos
	map.pawn = ldr
	map.noise_ripples.append({"pos": ldr.pos, "ttl": 0.45, "max_ttl": 0.45, "radius_m": 1.8})
	map._focus_camera(ldr.pos)
	if map.minimap != null:
		map.minimap.mark_dirty()
	map.last_event_msg = "Teleported %s to (%d, %d)" % [ldr.display_name, dest_tile.x, dest_tile.y]
	return true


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


static func handle_mouse_input(map: Node2D, event: InputEvent) -> void:
	if map.has_method("is_modal_ui_open") and map.is_modal_ui_open():
		return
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
								ColonyInputController.open_teleport_dialog(map)
							elif hud_res.has("draft_toggle"):
								ColonyInputController.toggle_draft_selected(map)
							elif hud_res.has("commander_toggle"):
								ColonyInputController.toggle_commander_mode(map)
							elif hud_res.has("commander_overlay_toggle"):
								ColonyInputController.toggle_commander_overlay(map)
							elif hud_res.has("cycle_escort_stance"):
								LeaderSquad.cycle_escort_stance(map)
							elif hud_res.has("people_cycle_role"):
								var r_idx := int(hud_res["people_cycle_role"])
								if r_idx >= 0 and r_idx < map.colonists.size():
									var rp: ColonistPawn = map.colonists[r_idx]
									if rp != null and not rp.is_leader:
										var nxt_prof := CommanderBar.next_profession(rp.profession)
										RoleDirector.apply_role_priorities(rp, nxt_prof)
										rp.role_title = String(CommanderBar.PROF_LABELS.get(nxt_prof, nxt_prof.capitalize()))
										map.last_event_msg = "%s reassigned to %s (1.4x primary, 0.75x universal)" % [rp.display_name, rp.role_title]
							elif hud_res.has("people_toggle_escort"):
								var e_idx := int(hud_res["people_toggle_escort"])
								if e_idx >= 0 and e_idx < map.colonists.size():
									var ep: ColonistPawn = map.colonists[e_idx]
									var ldr := Leadership.find_leader(map.colonists)
									var on_esc := LeaderSquad.toggle_escort(ep, ldr, map.scheduler)
									map.last_event_msg = "%s: %s" % [ep.display_name, "Following Leader" if on_esc else "Returned to base duty"]
							elif hud_res.has("open_settings"):
								if "start_menu" in map and map.start_menu != null:
									map.start_menu.open_settings(-1)
							elif hud_res.has("people_assign_workplace"):
								var w_idx := int(hud_res["people_assign_workplace"])
								if w_idx >= 0 and w_idx < map.colonists.size() and "workplace_mgr" in map and map.workplace_mgr != null:
									var wp_res: Dictionary = map.workplace_mgr.assign_to_nearest_adapted(map.sim, map.colonists[w_idx])
									map.last_event_msg = String(wp_res.get("msg", ""))
							elif hud_res.has("save_game"):
								map.save_game(false)
							elif hud_res.has("load_game"):
								map.load_game()
							elif hud_res.has("select_skin"):
								var new_skin := String(hud_res["select_skin"])
								var sel_list: Array = map._get_selected_colonists()
								if sel_list.is_empty() and map.pawn != null:
									sel_list = [map.pawn]
								for sc: Variant in sel_list:
									if sc is ColonistPawn:
										(sc as ColonistPawn).skin_id = new_skin
								map.last_event_msg = "Appearance changed: %s" % String(hud_res.get("skin_label", new_skin))
								map.queue_redraw()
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
										ColonyInputController.cycle_direct_control_pawn(map, map.colonists[s_idx])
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
						Designator.designate_rect(map, tile)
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
					if map.commander_mode:
						return
					if map.colony_hud.show_work_tab:
						var rev_res: Dictionary = map.colony_hud.handle_click(event.position, map.colonists, map.scheduler, true)
						if bool(rev_res.get("handled", false)):
							map.last_event_msg = "Updated Work Priorities."
							return
					if map.colony_hud.is_pointer_over_ui(event.position, map.get_viewport_rect().size):
						return
					if event.double_click:
						teleport_leader_to(map, tile)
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
						if not event.shift_pressed and map.sim.get_ground_items_at_tile(tile, lead.pos.floor_id).is_empty():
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
					var all_haul: bool = not tile_tickets.is_empty()
					for tt: JobTicket in tile_tickets:
						if tt.job_type != JobTicket.JobType.HAUL_ITEM:
							all_haul = false
							break
					var skip_haul_for_bag: bool = map.colony_hud.field_mode and lead.is_leader and all_haul and not map.sim.get_ground_items_at_tile(tile, lead.pos.floor_id).is_empty()
					if not lead.is_drafted and not tile_tickets.is_empty() and not skip_haul_for_bag:
						map.pawn = lead
						Designator.open_work_menu(map, tile, event.position, lead, event.shift_pressed or tile_tickets.size() > 1)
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
							if dest.x == 2147483647 or (map.colony_hud.field_mode and lead.is_leader):
								if Navigation.is_adjacent_or_on(lead.get_tile_coords(), tile):
									ColonistStepper.DirectActions.pickup_ground_items_at(map, lead, tile)
								else:
									var pk_path := Navigation.find_path_to_work_tile(map.sim, lead.get_tile_coords(), tile, true, lead.pos.floor_id)
									if not pk_path.is_empty():
										lead.nav_path_tiles = pk_path
										lead.state = ColonistPawn.State.MOVING
										lead.set_meta("pending_pickup_tile", tile)
										map.last_event_msg = "%s moving to pick up %s" % [lead.display_name, first_type.capitalize()]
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

