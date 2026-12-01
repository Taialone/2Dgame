class_name WorldM3Actions
extends RefCounted
## Colony save/load, recruitment, map.storyteller events, and commander-mode helpers for WorldM3Map.

const WorldSimScript = preload("res://src/world/gameplay/world_simulation.gd")
const VietnamReader = preload("res://src/world/streaming/vietnam_world_reader.gd")
const IsoRenderer = preload("res://src/world/render/world_iso_renderer.gd")
const VehicleRenderer = preload("res://src/world/render/world_vehicle_renderer.gd")
const InputController = preload("res://src/colony/ui/colony_input_controller.gd")
const ColonyMinimap = preload("res://src/colony/ui/colony_minimap.gd")
const SpawnFinder = preload("res://src/world/streaming/world_spawn_finder.gd")
const ColonistStepper = preload("res://src/colony/pawn/colonist_sim_stepper.gd")
const Navigation = preload("res://src/colony/pawn/colony_navigation.gd")
const Coordinates = preload("res://src/world/core/uit_coordinates.gd")
const Leadership = preload("res://src/colony/pawn/colony_leadership.gd")
const Tactics = preload("res://src/colony/combat/colony_tactics.gd")
const Exploration = preload("res://src/colony/director/colony_exploration.gd")
const ProgressionScript = preload("res://src/colony/director/colony_progression.gd")
const SaveManager = preload("res://src/colony/save/colony_save_manager.gd")
const ColonyEquipment = preload("res://src/colony/combat/colony_equipment.gd")


static func rename_leader(map: Node2D, new_name: String) -> void:
	var cleaned := new_name.strip_edges().left(20)
	if cleaned.is_empty():
		cleaned = "Leader"
	map.leader_name = cleaned
	var leader := Leadership.find_leader(map.colonists)
	if leader != null:
		leader.display_name = map.leader_name
	map.last_event_msg = "%s leads the survivors · %s" % [map.leader_name, Leadership.get_command_label(map.colonists)]
	map.queue_redraw()


static func save_game(map: Node2D, is_auto: bool = false, path: String = "") -> Dictionary:
	var target := path if path != "" else SaveManager.DEFAULT_SAVE_PATH
	var res := SaveManager.save_to_file(map, target)
	if bool(res.get("ok", false)):
		map.last_event_msg = "Autosaved colony progress." if is_auto else "Saved colony progress [F5]."
	else:
		map.last_event_msg = "Save failed: %s" % String(res.get("reason", "unknown"))
	map.queue_redraw()
	return res


static func load_game(map: Node2D, path: String = "") -> Dictionary:
	var target := path if path != "" else SaveManager.DEFAULT_SAVE_PATH
	var res := SaveManager.load_from_file(map, target)
	if bool(res.get("ok", false)):
		map._autosave_accum = 0.0
		map.last_event_msg = "Loaded backup save!" if bool(res.get("used_backup", false)) else "Loaded saved colony [F9]."
	else:
		map.last_event_msg = "Load failed: %s" % String(res.get("reason", "no save"))
	map.queue_redraw()
	return res


static func emit_noise_ripple(map: Node2D, wpos: WorldPosition, radius_m: float) -> void:
	if wpos == null or radius_m <= 0.0:
		return
	map.noise_ripples.append({"pos": wpos.duplicate_pos(), "radius_m": radius_m, "ttl": 0.85, "max_ttl": 0.85})


static func get_direct_controlled_pawn(map: Node2D) -> ColonistPawn:
	if map.direct_control_pawn_id != "":
		for cp: ColonistPawn in map.colonists:
			if cp != null and cp.pawn_id == map.direct_control_pawn_id and not cp.downed and not cp.on_expedition:
				return cp
	if map.pawn != null and not map.pawn.downed and not map.pawn.on_expedition:
		return map.pawn
	return Leadership.find_leader(map.colonists)


static func _validate_commander_mode(map: Node2D) -> void:
	if not map.commander_mode:
		return
	var target := get_direct_controlled_pawn(map)
	if target == null or target.downed or target.on_expedition:
		if target != null:
			target.player_controlled = false
		map.commander_mode = false
		map.direct_control_pawn_id = ""
		map.last_event_msg = "Controlled survivor unavailable · Management Mode"


static func recruit_survivor(map: Node2D, profile: Dictionary, at_tile: Vector2i = Vector2i(2147483647, 2147483647)) -> ColonistPawn:
	var eid := String(profile.get("entity_id", ""))
	if eid != "":
		for existing in map.colonists:
			if existing.pawn_id == eid:
				return existing
	if not Leadership.can_recruit(map.colonists):
		var leader := Leadership.find_leader(map.colonists)
		map.last_event_msg = "Command Cap reached (%d/%d) · Earn Renown to lead more survivors" % [Leadership.follower_count(map.colonists), Leadership.get_command_cap(leader)]
		return null
	if eid != "":
		map.sim.streamer.set_entity_delta(eid, {"rescued": true})
	var tile := at_tile if at_tile.x != 2147483647 else Vector2i(int(profile.get("tile_x", map.pawn.get_tile_coords().x)), int(profile.get("tile_y", map.pawn.get_tile_coords().y)))
	var floor_id := int(profile.get("floor_id", map.pawn.pos.floor_id))
	var spawn_pos := WorldPosition.from_meters(map.sim.region_id, float(tile.x) + 0.5, float(tile.y) + 0.5, floor_id)
	var new_pawn: ColonistPawn = map.storyteller.build_colonist_from_profile(profile, spawn_pos, map.colonists.size() + 1)
	new_pawn.loyalty = 85.0
	map.colonists.append(new_pawn)
	Leadership.add_renown(map.colonists, Leadership.RENOWN_RESCUE)
	map._refresh_window()
	map.last_event_msg = "%s (%s) joined the colony! (Total: %d)" % [new_pawn.display_name, new_pawn.role_title, map.colonists.size()]
	map.queue_redraw()
	return new_pawn


static func trigger_storyteller_distress(map: Node2D, with_guards: bool = false) -> Dictionary:
	var ev: Dictionary = map.storyteller.trigger_radio_distress(map.sim, map.pawn.pos, map.zombie_mgr if with_guards else null)
	if ev.has("survivor"):
		var surv := ev["survivor"] as Dictionary
		if with_guards:
			surv["guarded"] = true
		ColonyJobRunner.designate_rescue_survivor(map.sim, map.scheduler, surv, map.pawn.pos.floor_id)
		map.last_event_msg = String(ev.get("message", ""))
		map.queue_redraw()
	return ev


static func _ensure_starter_stockpile(map: Node2D) -> void:
	if not map.zones.get_tiles_of_type(ZoneManager.ZoneType.STOCKPILE).is_empty():
		return
	var origin: Vector2i = map.pawn.get_tile_coords()
	var fid: int = map.pawn.pos.floor_id
	var offsets: Array[Vector2i] = [
		Vector2i(2, 0), Vector2i(2, 2), Vector2i(-3, 0), Vector2i(0, 2),
		Vector2i(-3, -3), Vector2i(3, -2), Vector2i(1, 3), Vector2i(-2, 2)
	]
	var chosen_start := Vector2i(2147483647, 2147483647)
	for off: Vector2i in offsets:
		var base: Vector2i = origin + off
		var valid := true
		for dy in 2:
			for dx in 2:
				var t: Vector2i = base + Vector2i(dx, dy)
				if not map.sim.is_tile_walkable(t.x, t.y, fid) or ColonyJobScanner.has_tree_at(map.sim, t, fid):
					valid = false
					break
			if not valid:
				break
		if valid:
			chosen_start = base
			break
	if chosen_start.x == 2147483647:
		chosen_start = origin + Vector2i(2, 0)
	var min_t := chosen_start
	var max_t := chosen_start + Vector2i(1, 1)
	map.zones.paint_rect(origin - Vector2i(3, 3), origin + Vector2i(3, 3), ZoneManager.ZoneType.HOME, fid)
	map.zones.paint_rect(min_t, max_t, ZoneManager.ZoneType.STOCKPILE, fid)
	ColonyJobRunner.queue_missing_haul_jobs(map.sim, map.zones, map.scheduler)
	map._refresh_window()


static func persuade_wanderer(map: Node2D, candidate: ColonistPawn) -> Dictionary:
	if candidate == null or not map.pending_wanderers.has(candidate):
		return {"ok": false, "reason": "No candidate"}
	if not Leadership.can_recruit(map.colonists):
		var leader_cap := Leadership.find_leader(map.colonists)
		map.last_event_msg = "Command Cap reached (%d/%d) · Earn Renown to lead more survivors" % [Leadership.follower_count(map.colonists), Leadership.get_command_cap(leader_cap)]
		return {"ok": false, "reason": map.last_event_msg}
	var req: Dictionary = candidate.recruit_requirement
	if not req.is_empty():
		var leader := Leadership.find_leader(map.colonists)
		var req_renown := int(req.get("renown", 0))
		var leader_ren := leader.renown if leader != null else 0
		if leader_ren < req_renown:
			map.last_event_msg = "%s requires %d Renown to join (have %d)" % [candidate.display_name, req_renown, leader_ren]
			return {"ok": false, "reason": map.last_event_msg}
		var req_item := String(req.get("item_type", ""))
		var req_cnt := int(req.get("item_count", 0))
		if req_item != "" and req_cnt > 0:
			var sp := map.sim.get_colony_resource_ledger(map.zones).get("stockpile", {}) as Dictionary
			var have_cnt := int(sp.get(req_item, 0))
			if have_cnt < req_cnt:
				map.last_event_msg = "%s requires %d %s in stockpile to join (have %d)" % [candidate.display_name, req_cnt, req_item, have_cnt]
				return {"ok": false, "reason": map.last_event_msg}
			map.sim.consume_colony_item(req_item, req_cnt, map.zones)
	map.pending_wanderers.erase(candidate)
	candidate.loyalty = 75.0
	map.colonists.append(candidate)
	map._refresh_window()
	map.last_event_msg = "%s (%s) joined the colony! (Total: %d)" % [candidate.display_name, candidate.role_title, map.colonists.size()]
	map.queue_redraw()
	return {"ok": true, "reason": ""}


static func accept_wanderer(map: Node2D, candidate: ColonistPawn) -> void:
	persuade_wanderer(map, candidate)


static func decline_wanderer(map: Node2D, candidate: ColonistPawn) -> void:
	if candidate == null:
		return
	map.pending_wanderers.erase(candidate)
	map.last_event_msg = "Declined %s · They moved on." % candidate.display_name
	map.queue_redraw()


static func check_exploration_survivor_offer(map: Node2D, newly_explored: int) -> ColonistPawn:
	if newly_explored <= 0 or map.sim == null or map.pawn == null:
		return null
	map._explored_for_survivor_accum += newly_explored
	if map._explored_for_survivor_accum < map.EXPLORE_CELLS_PER_SURVIVOR_OFFER:
		return null
	if not map.pending_wanderers.is_empty() or map.colonists.size() >= ApocalypseStoryteller.MAX_AUTO_COLONISTS:
		return null
	map._explored_for_survivor_accum = 0
	var ev: Dictionary = map.storyteller.trigger_wanderer_joins(map.sim, map.pawn.pos, map.colonists.size() + 1, false)
	var np: ColonistPawn = (ev["wanderer"] if ev.has("wanderer") else ev.get("colonist")) as ColonistPawn
	if np != null:
		if not map.pending_wanderers.has(np):
			map.pending_wanderers.append(np)
		map.last_event_msg = "Survivor discovered while exploring: %s (%s) requests to join!" % [np.display_name, np.role_title]
		map.queue_redraw()
	return np


static func capture_prisoner(map: Node2D, raider: ColonistPawn) -> bool:
	if raider == null or map.prisoners.has(raider):
		return false
	raider.is_prisoner = true
	raider.downed = false
	raider.is_drafted = false
	raider.recruit_progress = 0.0
	raider.loyalty = 35.0
	map.prisoners.append(raider)
	map._refresh_window()
	map.last_event_msg = "Captured %s (%s) · Guard/convert over time" % [raider.display_name, raider.role_title]
	map.queue_redraw()
	return true


static func trigger_storyteller_wanderer(map: Node2D, auto_accept: bool = true) -> ColonistPawn:
	var ev: Dictionary = map.storyteller.trigger_wanderer_joins(map.sim, map.pawn.pos, map.colonists.size() + 1, false)
	if ev.has("colonist") or ev.has("wanderer"):
		var np: ColonistPawn = (ev["colonist"] if ev.has("colonist") else ev["wanderer"]) as ColonistPawn
		if auto_accept and Leadership.can_recruit(map.colonists):
			map.colonists.append(np)
			map._refresh_window()
			map.last_event_msg = String(ev.get("message", ""))
		else:
			if not map.pending_wanderers.has(np):
				map.pending_wanderers.append(np)
			if auto_accept:
				var leader := Leadership.find_leader(map.colonists)
				map.last_event_msg = "Command Cap reached (%d/%d) · %s waits outside" % [Leadership.follower_count(map.colonists), Leadership.get_command_cap(leader), np.display_name]
			else:
				map.last_event_msg = "%s (%s) wants to join the colony!" % [np.display_name, np.role_title]
		map.queue_redraw()
		return np
	return null


static func trigger_storyteller_raid(map: Node2D, count_override: int = -1) -> Dictionary:
	var ev: Dictionary = map.storyteller.trigger_zombie_raid(map.sim, map.pawn.pos, map.colonists.size(), map.zombie_mgr, count_override)
	if not ev.is_empty():
		map.raid_alert_timer = 12.0
		map.last_event_msg = String(ev.get("message", ""))
		map.queue_redraw()
	return ev

