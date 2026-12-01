class_name ColonySaveManager
extends RefCounted
## Full-game save/load with atomic writes, rolling backup, and Continue support.

const SAVE_VERSION := 1
const DEFAULT_SAVE_PATH := "user://colony_save.json"
const DEFAULT_BACKUP_PATH := "user://colony_save.bak.json"
const AUTOSAVE_INTERVAL_SEC := 120.0
const Leadership = preload("res://src/colony/pawn/colony_leadership.gd")


static func _resolve_backup_path(path: String, backup_path: String) -> String:
	if backup_path != "":
		return backup_path
	return DEFAULT_BACKUP_PATH if path == DEFAULT_SAVE_PATH else path + ".bak"


static func has_save_file(path: String = DEFAULT_SAVE_PATH, backup_path: String = "") -> bool:
	var bak := _resolve_backup_path(path, backup_path)
	return FileAccess.file_exists(path) or FileAccess.file_exists(bak)


static func capture_state(map: Node2D) -> Dictionary:
	var col_arr: Array[Dictionary] = []
	for p: ColonistPawn in map.colonists:
		if p != null:
			col_arr.append(p.to_dict())
	var pr_arr: Array[Dictionary] = []
	for pr: ColonistPawn in map.prisoners:
		if pr != null:
			pr_arr.append(pr.to_dict())
	var pw_arr: Array[Dictionary] = []
	for pw: ColonistPawn in map.pending_wanderers:
		if pw != null:
			pw_arr.append(pw.to_dict())
	var cg_out: Dictionary = {}
	for slot_key in map.control_groups.keys():
		var ids: Array[String] = []
		for gp_raw in (map.control_groups[slot_key] as Array):
			var gp := gp_raw as ColonistPawn
			if gp != null:
				ids.append(gp.pawn_id)
		cg_out[str(slot_key)] = ids
	return {
		"save_version": SAVE_VERSION,
		"saved_at_unix": Time.get_unix_time_from_system(),
		"world_mode": {
			"use_national_map": bool(map.use_national_map),
			"auto_gen_houses": bool(map.auto_gen_houses),
			"region_id": String(map.sim.region_id) if map.sim != null else "vietnam",
		},
		"sim": map.sim.save_state_dict(map.zones) if map.sim != null else {},
		"colonists": col_arr,
		"prisoners": pr_arr,
		"pending_wanderers": pw_arr,
		"blueprints": map.blueprints.to_dict(),
		"scheduler": map.scheduler.to_dict(),
		"bills": map.bills.to_dict(),
		"power_mgr": map.power_mgr.to_dict(),
		"factions_mgr": map.factions_mgr.to_dict(),
		"settlement_mgr": map.settlement_mgr.to_dict(),
		"workplace_mgr": map.workplace_mgr.to_dict(),
		"storyteller": map.storyteller.to_dict(),
		"exploration": map.exploration.to_dict(),
		"progression": map.progression.to_dict(),
		"zombies": map.zombie_mgr.to_dict(),
		"session": {
			"leader_name": String(map.leader_name),
			"selected_pawn_id": map.pawn.pawn_id if map.pawn != null else "",
			"camera_focus": map.camera_focus_world_pos.to_dict() if map.camera_focus_world_pos != null else {},
			"camera_rotation": int(map.camera_rotation),
			"zoom_level": float(map.zoom_level),
			"elapsed": float(map.elapsed),
			"last_renown_day": int(map.last_renown_day),
			"colony_alert_active": bool(map.colony_alert_active),
			"safe_spawn_pos": map.safe_spawn_pos.to_dict() if map.safe_spawn_pos != null else {},
			"control_groups": cg_out,
			"active_formation": int(map.active_formation),
		},
	}


static func apply_state(map: Node2D, data: Dictionary) -> Dictionary:
	if map == null or not data.has("sim") or not data.has("colonists"):
		return {"ok": false, "reason": "Invalid save data"}
	var wm := data.get("world_mode", {}) as Dictionary
	var want_nat := bool(wm.get("use_national_map", map.use_national_map))
	if map.sim == null or bool(map.use_national_map) != want_nat:
		map._load_world_mode(want_nat)
	if map.sim.streamer is AsyncChunkStreamer:
		(map.sim.streamer as AsyncChunkStreamer).wait_for_all_pending()
	map._clear_all_physics_bodies()
	map._clear_chunk_render_cache()

	map.sim.load_state_dict(data["sim"] as Dictionary, map.zones, true)
	map.sim.zones_ref = map.zones

	map.colonists.clear()
	for raw_c in data.get("colonists", []):
		if raw_c is Dictionary:
			map.colonists.append(ColonistPawn.from_dict(raw_c as Dictionary))
	map.prisoners.clear()
	for raw_pr in data.get("prisoners", []):
		if raw_pr is Dictionary:
			map.prisoners.append(ColonistPawn.from_dict(raw_pr as Dictionary))
	map.pending_wanderers.clear()
	for raw_pw in data.get("pending_wanderers", []):
		if raw_pw is Dictionary:
			map.pending_wanderers.append(ColonistPawn.from_dict(raw_pw as Dictionary))

	map.blueprints.from_dict(data.get("blueprints", {}) as Dictionary)
	map.scheduler.from_dict(data.get("scheduler", {}) as Dictionary)
	map.bills.from_dict(data.get("bills", {}) as Dictionary)
	map.power_mgr.from_dict(data.get("power_mgr", {}) as Dictionary)
	map.factions_mgr.from_dict(data.get("factions_mgr", {}) as Dictionary)
	if data.has("settlement_mgr"):
		map.settlement_mgr.from_dict(data["settlement_mgr"] as Dictionary)
		map.settlement_mgr.stamp_loaded_chunks(map.sim)
	if data.has("workplace_mgr"):
		map.workplace_mgr.from_dict(data["workplace_mgr"] as Dictionary)
	map.storyteller.from_dict(data.get("storyteller", {}) as Dictionary)
	map.exploration.from_dict(data.get("exploration", {}) as Dictionary)
	map.progression.from_dict(data.get("progression", {}) as Dictionary)
	map.zombie_mgr.from_dict(data.get("zombies", {}) as Dictionary)

	var sess := data.get("session", {}) as Dictionary
	map.leader_name = String(sess.get("leader_name", "Leader"))
	map.camera_rotation = int(sess.get("camera_rotation", 0)) & 3
	map.zoom_level = clampf(float(sess.get("zoom_level", 1.0)), map.MIN_LOCAL_ZOOM, map.MAX_ZOOM)
	map.target_zoom_level = map.zoom_level
	map._zoom_animating = false
	map.elapsed = float(sess.get("elapsed", 0.0))
	map.last_renown_day = int(sess.get("last_renown_day", map.storyteller.survival_days))
	map.colony_alert_active = bool(sess.get("colony_alert_active", false))
	map.active_formation = int(sess.get("active_formation", 0))
	map.commander_mode = false
	map.placement = ""
	map.selecting = false
	map.tactical_cursor_order = ""
	map.attack_target = {}

	var sel_id := String(sess.get("selected_pawn_id", ""))
	var picked: ColonistPawn = null
	for cp: ColonistPawn in map.colonists:
		cp.is_selected = (sel_id != "" and cp.pawn_id == sel_id)
		if cp.is_selected:
			picked = cp
	if picked == null:
		picked = Leadership.find_leader(map.colonists)
	if picked == null and not map.colonists.is_empty():
		picked = map.colonists[0]
	if picked != null:
		picked.is_selected = true
	map.pawn = picked
	map.sim.active_colonists = map.colonists
	if map.pawn != null:
		map.sim.player_pos = map.pawn.pos

	var by_id: Dictionary = {}
	for cp: ColonistPawn in map.colonists:
		by_id[cp.pawn_id] = cp
	map.control_groups.clear()
	var cg_in := sess.get("control_groups", {}) as Dictionary
	for sk in cg_in.keys():
		var arr: Array[ColonistPawn] = []
		for pid in (cg_in[sk] as Array):
			if by_id.has(String(pid)):
				arr.append(by_id[String(pid)] as ColonistPawn)
		if not arr.is_empty():
			map.control_groups[int(sk)] = arr

	var cam_dict := sess.get("camera_focus", {}) as Dictionary
	if not cam_dict.is_empty():
		map.camera_focus_world_pos = WorldPosition.from_dict(cam_dict)
	elif map.pawn != null:
		map.camera_focus_world_pos = map.pawn.pos.duplicate_pos()
	if map.camera_focus_world_pos != null:
		var cam_ck: ChunkKey = map.camera_focus_world_pos.to_chunk_key()
		map.sim.floating_origin = FloatingOrigin.new(cam_ck.origin_east_mm(), cam_ck.origin_north_mm())
	var safe_dict := sess.get("safe_spawn_pos", {}) as Dictionary
	if not safe_dict.is_empty():
		map.safe_spawn_pos = WorldPosition.from_dict(safe_dict)
	elif map.pawn != null:
		map.safe_spawn_pos = map.pawn.pos.duplicate_pos()

	map._refresh_window()
	if map.sim.streamer is AsyncChunkStreamer:
		(map.sim.streamer as AsyncChunkStreamer).wait_for_all_pending()
	map._sync_physics_bodies_for_loaded_chunks()

	map.room_detector.clear()
	var room_buckets: Dictionary = {}
	for st_raw: Variant in map.sim.streamer.placed_structures.values():
		var st := st_raw as Dictionary
		if bool(st.get("encloses_room", false)):
			var st_tile := Vector2i(int(st.get("tile_x", 0)), int(st.get("tile_y", 0)))
			var st_floor := int(st.get("floor_id", 0))
			var bkey := Vector3i(floori(float(st_tile.x) / 24.0), floori(float(st_tile.y) / 24.0), st_floor)
			if not room_buckets.has(bkey):
				room_buckets[bkey] = true
				map.room_detector.recompute_rooms_around(map.sim, st_tile, st_floor)

	map._sync_all_indoor_buildings()
	map.exploration.refresh_visibility(map.sim, map.colonists)
	map._invalidate_terrain_cache()
	return {"ok": true}


static func save_to_file(map: Node2D, path: String = DEFAULT_SAVE_PATH, backup_path: String = "") -> Dictionary:
	if map == null or map.sim == null:
		return {"ok": false, "reason": "No active game"}
	var state := capture_state(map)
	var json_str := JSON.stringify(state)
	var bak := _resolve_backup_path(path, backup_path)
	if FileAccess.file_exists(path):
		var old_raw := FileAccess.get_file_as_string(path)
		if old_raw != "":
			var bf := FileAccess.open(bak, FileAccess.WRITE)
			if bf != null:
				bf.store_string(old_raw)
				bf.close()
	var tmp_path := path + ".tmp"
	var tf := FileAccess.open(tmp_path, FileAccess.WRITE)
	if tf == null:
		return {"ok": false, "reason": "Cannot open temp save file"}
	tf.store_string(json_str)
	tf.close()
	var abs_tmp := ProjectSettings.globalize_path(tmp_path)
	var abs_dst := ProjectSettings.globalize_path(path)
	if FileAccess.file_exists(path):
		DirAccess.remove_absolute(abs_dst)
	var err := DirAccess.rename_absolute(abs_tmp, abs_dst)
	if err != OK:
		var wf := FileAccess.open(path, FileAccess.WRITE)
		if wf == null:
			return {"ok": false, "reason": "Failed to write save file"}
		wf.store_string(json_str)
		wf.close()
	return {"ok": true, "path": path, "backup_path": bak}


static func _try_parse_save(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		return {}
	var raw := FileAccess.get_file_as_string(path)
	if raw.strip_edges().is_empty():
		return {}
	var json := JSON.new()
	if json.parse(raw) != OK or not (json.data is Dictionary):
		return {}
	var d := json.data as Dictionary
	if not d.has("sim") or not d.has("colonists"):
		return {}
	return d


static func load_from_file(map: Node2D, path: String = DEFAULT_SAVE_PATH, backup_path: String = "") -> Dictionary:
	var used_backup := false
	var data := _try_parse_save(path)
	if data.is_empty():
		var bak := _resolve_backup_path(path, backup_path)
		data = _try_parse_save(bak)
		if data.is_empty():
			return {"ok": false, "reason": "No valid save or backup found"}
		used_backup = true
	var res := apply_state(map, data)
	if not bool(res.get("ok", false)):
		return res
	res["used_backup"] = used_backup
	return res
