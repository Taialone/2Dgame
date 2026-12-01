class_name ColonyBuildDesignator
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
const BuildingDemolisher = preload("res://src/colony/building/building_demolisher.gd")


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
		"demolish_building":
			var dem_res := BuildingDemolisher.designate_building_demolish(map.sim, map.scheduler, min_t, floor_id)
			map.last_event_msg = String(dem_res.get("msg", ""))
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

