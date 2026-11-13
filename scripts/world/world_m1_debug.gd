extends Node2D
## Milestone 1 playable diagnostic scene:
## - 1:1 metric movement (WASD walk 1 m/s, Shift run 4 m/s)
## - Top-Down Diagnostic & Isometric view toggle (V)
## - Interact (E) for door/crate across chunk boundary
## - Force Floating Origin shift (O) & Unload/Reload chunks (U)

const WorldSimScript = preload("res://src/world/gameplay/world_simulation.gd")
const PackReaderScript = preload("res://src/world/streaming/region_pack_reader.gd")

const COLOR_GRASS := Color("283b2c")
const COLOR_ROAD := Color("434a4b")
const COLOR_WATER := Color("20475c")
const COLOR_BRIDGE := Color("7d6245")
const COLOR_FLOOR := Color("594c3d")
const COLOR_WALL := Color("25211e")
const COLOR_DOOR_CLOSED := Color("8c4d2d")
const COLOR_DOOR_OPEN := Color("4a6e4b")
const COLOR_CRATE := Color("c49743")
const COLOR_CHUNK_BORDER := Color(0.85, 0.72, 0.30, 0.55)

var sim: WorldSimulation
var use_uit_pack: bool = false
var top_down_mode: bool = true
var zoom_level: float = 1.0
var px_per_meter_topdown: float = 18.0
var last_event_msg: String = "WASD: Walk (1m/s) | Shift: Run (4m/s) | E: Interact | V: Toggle View | M: Toggle Fixture/UIT | O: FloatingOrigin | U: Reload"
var font: Font = ThemeDB.fallback_font


func _ready() -> void:
	_load_mode(false)


func _load_mode(uit_mode: bool) -> void:
	use_uit_pack = uit_mode
	if use_uit_pack and FileAccess.file_exists("res://data/packs/asia_uit_sample.dair"):
		var reader := PackReaderScript.new("res://data/packs/asia_uit_sample.dair")
		var spawn := WorldPosition.from_meters("asia_uit_sample", 1002.82, 1034.37, 0)
		sim = WorldSimScript.new("asia_uit_sample", ChunkStreamer.VISIBLE_RADIUS, reader, spawn)
		# Nudge to nearest non-blocking road/grass tile near reference UIT point.
		var safe := _find_nearest_walkable(1002, 1034)
		sim.player_pos = WorldPosition.from_meters("asia_uit_sample", float(safe.x) + 0.5, float(safe.y) + 0.5, 0)
		sim.streamer.update_center(sim.player_pos.to_chunk_key())
		var ck := sim.player_pos.to_chunk_key()
		sim.floating_origin = FloatingOrigin.new(ck.origin_east_mm(), ck.origin_north_mm())
		last_event_msg = "REAL MAP: UIT / DHQG-HCM (EPSG:32648, 2048x2048m, 1024 chunks)"
	else:
		use_uit_pack = false
		sim = WorldSimScript.new("asia_uit_sample", ChunkStreamer.VISIBLE_RADIUS)
		last_event_msg = "FIXTURE MAP: M1 128x128m"
	queue_redraw()


func _find_nearest_walkable(cx_t: int, cy_t: int) -> Vector2i:
	for r in range(0, 32):
		for dy in range(-r, r + 1):
			for dx in range(-r, r + 1):
				var t := sim.streamer.get_tile_at(sim.region_id, cx_t + dx, cy_t + dy, 0)
				if t == ChunkData.TileType.ROAD:
					return Vector2i(cx_t + dx, cy_t + dy)
	return Vector2i(cx_t, cy_t)


func _process(delta: float) -> void:
	var input_screen := Vector2(
		float(Input.is_physical_key_pressed(KEY_D)) - float(Input.is_physical_key_pressed(KEY_A)),
		float(Input.is_physical_key_pressed(KEY_S)) - float(Input.is_physical_key_pressed(KEY_W))
	)
	if input_screen.length_squared() > 0.0:
		var metric_dir := Vector2.ZERO
		if top_down_mode:
			# Top-down: +X is East, -Y on screen is +North.
			metric_dir = Vector2(input_screen.x, -input_screen.y)
		else:
			# Isometric (screenX=(e+n)*32, screenY=(e-n)*16): convert screen input to metric direction.
			metric_dir = FloatingOrigin.iso_to_meters(input_screen)
		var speed := WorldSimulation.SPRINT_SPEED_MPS if Input.is_physical_key_pressed(KEY_SHIFT) else WorldSimulation.WALK_SPEED_MPS
		sim.move_player(metric_dir, delta, speed)
	queue_redraw()


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed:
		if event.button_index == MOUSE_BUTTON_WHEEL_UP:
			zoom_level = clampf(zoom_level * 1.12, 0.3, 3.0)
			queue_redraw()
		elif event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			zoom_level = clampf(zoom_level / 1.12, 0.3, 3.0)
			queue_redraw()


func _unhandled_key_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		match event.physical_keycode:
			KEY_V:
				top_down_mode = not top_down_mode
				last_event_msg = "Che do nhin: " + ("TOP-DOWN DEBUG" if top_down_mode else "ISOMETRIC 2:1")
			KEY_M:
				_load_mode(not use_uit_pack)
			KEY_E:
				var res := sim.interact_nearby()
				if res.get("ok") == true:
					if res.get("kind") == "door":
						last_event_msg = "Door %s -> %s" % [res["entity_id"], "OPEN" if res["open"] else "CLOSED"]
					elif res.get("kind") == "crate":
						last_event_msg = "Looted: %s" % ", ".join(PackedStringArray(res["items_taken"]))
				else:
					last_event_msg = "Interact: " + String(res.get("reason", "nothing nearby"))
			KEY_O:
				var ck := sim.player_pos.to_chunk_key()
				var rand_cx := ck.cx + ((sim.floating_origin.shift_count % 5) - 2) * 100
				var rand_cy := ck.cy + ((sim.floating_origin.shift_count % 3) - 1) * 100
				sim.floating_origin.force_shift_to_chunk(rand_cx, rand_cy)
				last_event_msg = "Forced Floating Origin shift #%d -> (%d, %d)mm" % [
					sim.floating_origin.shift_count,
					sim.floating_origin.origin_east_mm,
					sim.floating_origin.origin_north_mm,
				]
			KEY_U:
				sim.reload_chunks_from_disk_fixture()
				last_event_msg = "Unloaded & reloaded all chunks (preserving door/crate deltas)!"
		queue_redraw()


func _world_m_to_screen(local_m: Vector2, cam_local_m: Vector2, center_px: Vector2) -> Vector2:
	if top_down_mode:
		var delta_m := local_m - cam_local_m
		return center_px + Vector2(delta_m.x, -delta_m.y) * px_per_meter_topdown * zoom_level
	else:
		var iso_p := FloatingOrigin.meters_to_iso(local_m)
		var iso_c := FloatingOrigin.meters_to_iso(cam_local_m)
		return center_px + (iso_p - iso_c) * zoom_level


func _tile_color(tile_type: int) -> Color:
	match tile_type:
		ChunkData.TileType.GRASS:
			return COLOR_GRASS
		ChunkData.TileType.ROAD:
			return COLOR_ROAD
		ChunkData.TileType.WATER:
			return COLOR_WATER
		ChunkData.TileType.BRIDGE:
			return COLOR_BRIDGE
		ChunkData.TileType.FLOOR:
			return COLOR_FLOOR
		ChunkData.TileType.WALL:
			return COLOR_WALL
		ChunkData.TileType.DOOR_CLOSED:
			return COLOR_DOOR_CLOSED
		ChunkData.TileType.DOOR_OPEN:
			return COLOR_DOOR_OPEN
		ChunkData.TileType.CRATE:
			return COLOR_CRATE
		_:
			return COLOR_GRASS


func _draw() -> void:
	var vp := get_viewport_rect().size
	draw_rect(Rect2(Vector2.ZERO, vp), Color("111819"))
	var center_px := vp * 0.5
	var cam_local := sim.floating_origin.world_to_local_meters(sim.player_pos)

	# Render visible tiles around player based on current zoom level.
	var p_tile := sim.player_pos.to_tile_coords()
	var view_range := clampi(ceili(44.0 / zoom_level), 28, 72) if top_down_mode else clampi(ceili(36.0 / zoom_level), 24, 56)
	var origin_e_m := float(sim.floating_origin.origin_east_mm) / 1000.0
	var origin_n_m := float(sim.floating_origin.origin_north_mm) / 1000.0

	# Pass 1: Ground / floor / road / water / bridge tiles.
	for ty in range(p_tile.y + view_range, p_tile.y - view_range - 1, -1):
		for tx in range(p_tile.x - view_range, p_tile.x + view_range + 1):
			var t := sim.streamer.get_tile_at(sim.region_id, tx, ty, sim.player_pos.floor_id)
			if t == -1:
				continue
			var col := _tile_color(t)
			var lm00 := Vector2(float(tx) - origin_e_m, float(ty) - origin_n_m)
			var lm10 := Vector2(float(tx + 1) - origin_e_m, float(ty) - origin_n_m)
			var lm11 := Vector2(float(tx + 1) - origin_e_m, float(ty + 1) - origin_n_m)
			var lm01 := Vector2(float(tx) - origin_e_m, float(ty + 1) - origin_n_m)

			var p00 := _world_m_to_screen(lm00, cam_local, center_px)
			var p10 := _world_m_to_screen(lm10, cam_local, center_px)
			var p11 := _world_m_to_screen(lm11, cam_local, center_px)
			var p01 := _world_m_to_screen(lm01, cam_local, center_px)

			var ground_col := COLOR_FLOOR if (not top_down_mode and (t == ChunkData.TileType.WALL or t == ChunkData.TileType.DOOR_CLOSED or t == ChunkData.TileType.CRATE)) else col
			draw_colored_polygon(PackedVector2Array([p00, p10, p11, p01]), ground_col)

	if top_down_mode and zoom_level >= 0.7:
		var grid_col := Color(0, 0, 0, 0.14)
		var min_gx := float(p_tile.x - view_range) - origin_e_m
		var max_gx := float(p_tile.x + view_range + 1) - origin_e_m
		var min_gy := float(p_tile.y - view_range) - origin_n_m
		var max_gy := float(p_tile.y + view_range + 1) - origin_n_m
		for gx in range(p_tile.x - view_range, p_tile.x + view_range + 2):
			var fx := float(gx) - origin_e_m
			draw_line(_world_m_to_screen(Vector2(fx, min_gy), cam_local, center_px), _world_m_to_screen(Vector2(fx, max_gy), cam_local, center_px), grid_col, 1.0)
		for gy in range(p_tile.y - view_range, p_tile.y + view_range + 2):
			var fy := float(gy) - origin_n_m
			draw_line(_world_m_to_screen(Vector2(min_gx, fy), cam_local, center_px), _world_m_to_screen(Vector2(max_gx, fy), cam_local, center_px), grid_col, 1.0)

	# Pass 2 (Isometric only): Exact painter's order along diagonal d = (tx - ty) ascending.
	if not top_down_mode:
		var player_d := cam_local.x - cam_local.y
		var player_drawn := false
		var min_d := (p_tile.x - p_tile.y) - view_range * 2
		var max_d := (p_tile.x - p_tile.y) + view_range * 2
		for d in range(min_d, max_d + 1):
			if not player_drawn and float(d) > player_d:
				_draw_player(cam_local, center_px)
				player_drawn = true
			for tx in range(p_tile.x - view_range, p_tile.x + view_range + 1):
				var ty := tx - d
				if ty < p_tile.y - view_range or ty > p_tile.y + view_range:
					continue
				var t := sim.streamer.get_tile_at(sim.region_id, tx, ty, sim.player_pos.floor_id)
				if t != ChunkData.TileType.WALL and t != ChunkData.TileType.DOOR_CLOSED and t != ChunkData.TileType.CRATE:
					continue
				var col := _tile_color(t)
				var lm00 := Vector2(float(tx) - origin_e_m, float(ty) - origin_n_m)
				var lm10 := Vector2(float(tx + 1) - origin_e_m, float(ty) - origin_n_m)
				var lm11 := Vector2(float(tx + 1) - origin_e_m, float(ty + 1) - origin_n_m)
				var lm01 := Vector2(float(tx) - origin_e_m, float(ty + 1) - origin_n_m)
				var p00 := _world_m_to_screen(lm00, cam_local, center_px)
				var p10 := _world_m_to_screen(lm10, cam_local, center_px)
				var p11 := _world_m_to_screen(lm11, cam_local, center_px)
				var p01 := _world_m_to_screen(lm01, cam_local, center_px)
				var h_px := (28.0 if t == ChunkData.TileType.WALL else (22.0 if t == ChunkData.TileType.DOOR_CLOSED else 14.0)) * zoom_level
				var t00 := p00 - Vector2(0, h_px)
				var t10 := p10 - Vector2(0, h_px)
				var t11 := p11 - Vector2(0, h_px)
				var t01 := p01 - Vector2(0, h_px)
				draw_colored_polygon(PackedVector2Array([t00, t10, t11, t01]), col.lightened(0.22))
				draw_colored_polygon(PackedVector2Array([p00, p10, t10, t00]), col.darkened(0.18))
				draw_colored_polygon(PackedVector2Array([p10, p11, t11, t10]), col.darkened(0.32))
		if not player_drawn:
			_draw_player(cam_local, center_px)

	# Draw chunk boundaries (every 64m).
	var p_ck := sim.player_pos.to_chunk_key()
	for cy in range(p_ck.cy - 1, p_ck.cy + 3):
		var wy := float(cy * ChunkData.SIZE) - origin_n_m
		var a := _world_m_to_screen(Vector2(float(p_ck.cx - 1) * 64.0 - origin_e_m, wy), cam_local, center_px)
		var b := _world_m_to_screen(Vector2(float(p_ck.cx + 2) * 64.0 - origin_e_m, wy), cam_local, center_px)
		draw_line(a, b, COLOR_CHUNK_BORDER, 2.0)
	for cx in range(p_ck.cx - 1, p_ck.cx + 3):
		var wx := float(cx * ChunkData.SIZE) - origin_e_m
		var a := _world_m_to_screen(Vector2(wx, float(p_ck.cy - 1) * 64.0 - origin_n_m), cam_local, center_px)
		var b := _world_m_to_screen(Vector2(wx, float(p_ck.cy + 2) * 64.0 - origin_n_m), cam_local, center_px)
		draw_line(a, b, COLOR_CHUNK_BORDER, 2.0)

	if top_down_mode:
		_draw_player(cam_local, center_px)

	_draw_debug_hud(vp, p_ck)


func _draw_player(cam_local: Vector2, center_px: Vector2) -> void:
	var p_screen := _world_m_to_screen(cam_local, cam_local, center_px)
	var r := 0.25
	var fp0 := _world_m_to_screen(cam_local + Vector2(-r, -r), cam_local, center_px)
	var fp1 := _world_m_to_screen(cam_local + Vector2(r, -r), cam_local, center_px)
	var fp2 := _world_m_to_screen(cam_local + Vector2(r, r), cam_local, center_px)
	var fp3 := _world_m_to_screen(cam_local + Vector2(-r, r), cam_local, center_px)
	draw_colored_polygon(PackedVector2Array([fp0, fp1, fp2, fp3]), Color("e8c468"))
	if not top_down_mode:
		var body_h := 20.0 * zoom_level
		draw_rect(Rect2(p_screen - Vector2(4.0 * zoom_level, body_h), Vector2(8.0 * zoom_level, body_h)), Color("e8c468"))
	draw_circle(p_screen, 4.0, Color("ffffff"))


func _draw_debug_hud(vp: Vector2, p_ck: ChunkKey) -> void:
	draw_rect(Rect2(16, 16, 560, 185), Color(0.04, 0.06, 0.07, 0.88))
	draw_rect(Rect2(16, 16, 560, 185), Color(0.85, 0.68, 0.38, 0.45), false, 1.0)
	var lt := sim.player_pos.to_local_tile()
	var ex_m := float(sim.player_pos.east_mm) / 1000.0
	var ny_m := float(sim.player_pos.north_mm) / 1000.0
	var lines := [
		"%s (%s)" % ["UIT / DHQG-HCM 1:1" if use_uit_pack else "M1: FIXTURE GRID 1:1", "TOP-DOWN DEBUG" if top_down_mode else "ISOMETRIC 2:1"],
		"WorldPos: east=%dmm (%.2fm) | north=%dmm (%.2fm)" % [sim.player_pos.east_mm, ex_m, sim.player_pos.north_mm, ny_m],
		"ChunkKey: (%d, %d) | LocalTile: (%d, %d) | Chunks loaded: %d" % [p_ck.cx, p_ck.cy, lt.x, lt.y, sim.streamer.loaded_chunks.size()],
		"FloatingOrigin: (%dmm, %dmm) | Shifts: %d | Walked: %.2fm" % [
			sim.floating_origin.origin_east_mm,
			sim.floating_origin.origin_north_mm,
			sim.floating_origin.shift_count,
			float(sim.total_walked_mm) / 1000.0,
		],
		"Inventory (%d): %s" % [sim.player_inventory.size(), ", ".join(PackedStringArray(sim.player_inventory))],
	]
	for i in lines.size():
		draw_string(font, Vector2(28, 42 + i * 26), lines[i], HORIZONTAL_ALIGNMENT_LEFT, -1, 14, Color("e0dfca") if i > 0 else Color("d8ae62"))

	var near := sim.get_nearest_interactable(1.8)
	if not near.is_empty():
		var prompt := "[E] Open/Close Door" if near["kind"] == "door" else "[E] Loot Crate"
		draw_string(font, Vector2(vp.x * 0.5 - 60, vp.y * 0.5 - 32), prompt, HORIZONTAL_ALIGNMENT_LEFT, -1, 15, Color("f5d27a"))

	draw_rect(Rect2(16, vp.y - 48, vp.x - 32, 34), Color(0.04, 0.06, 0.07, 0.88))
	draw_string(font, Vector2(28, vp.y - 26), last_event_msg, HORIZONTAL_ALIGNMENT_LEFT, -1, 13, Color("97aaa4"))
