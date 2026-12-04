class_name WorldVehicleRenderer
extends RefCounted
## Handles actor & vehicle sprite preloading, procedural sedan/motorbike sprite
## generation, isometric Y-sorted actor/vehicle drawing, and road vehicle spawning.

const VEHICLES_ENABLED: bool = false
const ACTOR_SCALE := 0.64
const CAR_SCALE := 1.48
const MOTO_SCALE := 1.48
const GRAVE_SCALE := 0.72
static var _held_weapon_cache: Dictionary = {}
static var _chibi_extra_cache: Dictionary = {}
const BOSS_ZOMBIE_FRAMES := {
	"south": [
		preload("res://assets/pixel/actors/zombie_boss_2x/south/frame_000.png"),
		preload("res://assets/pixel/actors/zombie_boss_2x/south/frame_001.png"),
		preload("res://assets/pixel/actors/zombie_boss_2x/south/frame_002.png"),
		preload("res://assets/pixel/actors/zombie_boss_2x/south/frame_003.png"),
		preload("res://assets/pixel/actors/zombie_boss_2x/south/frame_004.png"),
		preload("res://assets/pixel/actors/zombie_boss_2x/south/frame_005.png"),
		preload("res://assets/pixel/actors/zombie_boss_2x/south/frame_006.png"),
		preload("res://assets/pixel/actors/zombie_boss_2x/south/frame_007.png"),
	],
	"east": [
		preload("res://assets/pixel/actors/zombie_boss_2x/east/frame_000.png"),
		preload("res://assets/pixel/actors/zombie_boss_2x/east/frame_001.png"),
		preload("res://assets/pixel/actors/zombie_boss_2x/east/frame_002.png"),
		preload("res://assets/pixel/actors/zombie_boss_2x/east/frame_003.png"),
		preload("res://assets/pixel/actors/zombie_boss_2x/east/frame_004.png"),
		preload("res://assets/pixel/actors/zombie_boss_2x/east/frame_005.png"),
		preload("res://assets/pixel/actors/zombie_boss_2x/east/frame_006.png"),
		preload("res://assets/pixel/actors/zombie_boss_2x/east/frame_007.png"),
	],
	"north": [
		preload("res://assets/pixel/actors/zombie_boss_2x/north/frame_000.png"),
		preload("res://assets/pixel/actors/zombie_boss_2x/north/frame_001.png"),
		preload("res://assets/pixel/actors/zombie_boss_2x/north/frame_002.png"),
		preload("res://assets/pixel/actors/zombie_boss_2x/north/frame_003.png"),
		preload("res://assets/pixel/actors/zombie_boss_2x/north/frame_004.png"),
		preload("res://assets/pixel/actors/zombie_boss_2x/north/frame_005.png"),
		preload("res://assets/pixel/actors/zombie_boss_2x/north/frame_006.png"),
		preload("res://assets/pixel/actors/zombie_boss_2x/north/frame_007.png"),
	],
	"west": [
		preload("res://assets/pixel/actors/zombie_boss_2x/west/frame_000.png"),
		preload("res://assets/pixel/actors/zombie_boss_2x/west/frame_001.png"),
		preload("res://assets/pixel/actors/zombie_boss_2x/west/frame_002.png"),
		preload("res://assets/pixel/actors/zombie_boss_2x/west/frame_003.png"),
		preload("res://assets/pixel/actors/zombie_boss_2x/west/frame_004.png"),
		preload("res://assets/pixel/actors/zombie_boss_2x/west/frame_005.png"),
		preload("res://assets/pixel/actors/zombie_boss_2x/west/frame_006.png"),
		preload("res://assets/pixel/actors/zombie_boss_2x/west/frame_007.png"),
	],
}
const BOSS_ZOMBIE_ATTACK_FRAMES := {
	"south": [
		preload("res://assets/pixel/actors/zombie_boss_2x/attack/south/frame_000.png"),
		preload("res://assets/pixel/actors/zombie_boss_2x/attack/south/frame_001.png"),
		preload("res://assets/pixel/actors/zombie_boss_2x/attack/south/frame_002.png"),
		preload("res://assets/pixel/actors/zombie_boss_2x/attack/south/frame_003.png"),
		preload("res://assets/pixel/actors/zombie_boss_2x/attack/south/frame_004.png"),
		preload("res://assets/pixel/actors/zombie_boss_2x/attack/south/frame_005.png"),
		preload("res://assets/pixel/actors/zombie_boss_2x/attack/south/frame_006.png"),
		preload("res://assets/pixel/actors/zombie_boss_2x/attack/south/frame_007.png"),
	],
	"east": [
		preload("res://assets/pixel/actors/zombie_boss_2x/attack/east/frame_000.png"),
		preload("res://assets/pixel/actors/zombie_boss_2x/attack/east/frame_001.png"),
		preload("res://assets/pixel/actors/zombie_boss_2x/attack/east/frame_002.png"),
		preload("res://assets/pixel/actors/zombie_boss_2x/attack/east/frame_003.png"),
		preload("res://assets/pixel/actors/zombie_boss_2x/attack/east/frame_004.png"),
		preload("res://assets/pixel/actors/zombie_boss_2x/attack/east/frame_005.png"),
		preload("res://assets/pixel/actors/zombie_boss_2x/attack/east/frame_006.png"),
		preload("res://assets/pixel/actors/zombie_boss_2x/attack/east/frame_007.png"),
	],
	"north": [
		preload("res://assets/pixel/actors/zombie_boss_2x/attack/north/frame_000.png"),
		preload("res://assets/pixel/actors/zombie_boss_2x/attack/north/frame_001.png"),
		preload("res://assets/pixel/actors/zombie_boss_2x/attack/north/frame_002.png"),
		preload("res://assets/pixel/actors/zombie_boss_2x/attack/north/frame_003.png"),
		preload("res://assets/pixel/actors/zombie_boss_2x/attack/north/frame_004.png"),
		preload("res://assets/pixel/actors/zombie_boss_2x/attack/north/frame_005.png"),
		preload("res://assets/pixel/actors/zombie_boss_2x/attack/north/frame_006.png"),
		preload("res://assets/pixel/actors/zombie_boss_2x/attack/north/frame_007.png"),
	],
	"west": [
		preload("res://assets/pixel/actors/zombie_boss_2x/attack/west/frame_000.png"),
		preload("res://assets/pixel/actors/zombie_boss_2x/attack/west/frame_001.png"),
		preload("res://assets/pixel/actors/zombie_boss_2x/attack/west/frame_002.png"),
		preload("res://assets/pixel/actors/zombie_boss_2x/attack/west/frame_003.png"),
		preload("res://assets/pixel/actors/zombie_boss_2x/attack/west/frame_004.png"),
		preload("res://assets/pixel/actors/zombie_boss_2x/attack/west/frame_005.png"),
		preload("res://assets/pixel/actors/zombie_boss_2x/attack/west/frame_006.png"),
		preload("res://assets/pixel/actors/zombie_boss_2x/attack/west/frame_007.png"),
	],
}


static func _vehicle_draw_scale(tex: Texture2D, tex_id: String, zoom_level: float) -> float:
	if tex_id.begins_with("motorbike_"):
		return (0.58 if tex.get_width() >= 90 else MOTO_SCALE) * zoom_level
	if tex.get_width() >= 140:
		return 0.78 * zoom_level
	return CAR_SCALE * zoom_level


static func preload_actor_and_vehicle_textures(
	player_textures: Dictionary,
	zombie_textures: Dictionary,
	vehicle_textures: Dictionary
) -> void:
	for dir_name: String in ["front", "side", "back"]:
		for state_name: String in ["idle", "walk_0", "walk_1"]:
			var fname := "player_%s_%s.png" % [dir_name, state_name]
			var path := "res://assets/pixel/actors/" + fname
			if ResourceLoader.exists(path):
				player_textures[fname] = load(path) as Texture2D
			for pvar in 6:
				var vname := "player_v%d_%s_%s.png" % [pvar, dir_name, state_name]
				var vpath := "res://assets/pixel/actors/" + vname
				if ResourceLoader.exists(vpath):
					player_textures[vname] = load(vpath) as Texture2D
		for variant in 3:
			for f in 2:
				var zname := "zombie_%d_%s_%d.png" % [variant, dir_name, f]
				var zpath := "res://assets/pixel/actors/" + zname
				if ResourceLoader.exists(zpath):
					zombie_textures[zname] = load(zpath) as Texture2D
	for c_prefix: String in ["chibi_leader", "chibi_1", "chibi_2", "chibi_3", "human_1", "human_2", "human_3"]:
		for seq_pair: Array in [["idle", 6], ["walk", 8], ["slash", 6], ["idle_bat", 6], ["walk_bat", 8]]:
			var seq_name := String(seq_pair[0])
			var seq_cnt := int(seq_pair[1])
			for fi in seq_cnt:
				var skey := "%s_%s_%d" % [c_prefix, seq_name, fi]
				var spath := "res://assets/pixel/actors/chibi_skins/%s/%s_%d.png" % [c_prefix, seq_name, fi]
				if ResourceLoader.exists(spath):
					player_textures[skey] = load(spath) as Texture2D
				elif FileAccess.file_exists(spath):
					var simg := Image.load_from_file(spath)
					if simg != null:
						player_textures[skey] = ImageTexture.create_from_image(simg)
	for vkey: String in ["car_rust", "car_tan", "car_teal", "car_white", "car_police", "motorbike_red", "motorbike_blue", "motorbike_yellow"]:
		var vpath := "res://assets/pixel/props/%s.png" % vkey
		if ResourceLoader.exists(vpath):
			vehicle_textures[vkey] = load(vpath) as Texture2D
	if not vehicle_textures.has("car_white"):
		vehicle_textures["car_white"] = _build_sedan_texture(Color("d7dde2"), false)
	if not vehicle_textures.has("car_police"):
		vehicle_textures["car_police"] = _build_sedan_texture(Color("edf1f5"), true)
	if not vehicle_textures.has("motorbike_red"):
		vehicle_textures["motorbike_red"] = _build_motorbike_texture(Color("c9433b"))
	if not vehicle_textures.has("motorbike_blue"):
		vehicle_textures["motorbike_blue"] = _build_motorbike_texture(Color("3b79c9"))
	if not vehicle_textures.has("motorbike_yellow"):
		vehicle_textures["motorbike_yellow"] = _build_motorbike_texture(Color("d9a632"))
	vehicle_textures["grave_tombstone"] = _build_grave_texture()


static func _build_grave_texture() -> ImageTexture:
	var img := Image.create(48, 56, false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))
	var shadow := Color(0.04, 0.05, 0.06, 0.45)
	for yy in range(38, 52):
		for xx in range(6, 42):
			var nx := (float(xx) - 24.0) / 17.0
			var ny := (float(yy) - 45.0) / 6.5
			if nx * nx + ny * ny <= 1.0:
				img.set_pixel(xx, yy, shadow)
	# Fresh soil mound
	for yy in range(34, 47):
		for xx in range(10, 38):
			var nx := (float(xx) - 24.0) / 13.5
			var ny := (float(yy) - 41.0) / 5.5
			if nx * nx + ny * ny <= 1.0:
				var c := Color("4f3622") if (xx + yy) % 3 != 0 else Color("3b2718")
				img.set_pixel(xx, yy, c)
	# Stone headstone with 1px dark outline
	for yy in range(12, 39):
		for xx in range(15, 33):
			if yy == 12 and (xx < 18 or xx > 29):
				continue
			if yy == 13 and (xx < 16 or xx > 31):
				continue
			var is_edge := (xx == 15 or xx == 32 or yy == 12 or yy == 38 or (yy == 13 and (xx <= 17 or xx >= 30)))
			var stone := Color("202428") if is_edge else (Color("7d868e") if xx < 27 else Color("5e666e"))
			img.set_pixel(xx, yy, stone)
	# Engraved cross
	_paint_pixel_box(img, 23, 17, 2, 11, Color("383e45"))
	_paint_pixel_box(img, 20, 20, 8, 2, Color("383e45"))
	# Small grass tuft beside grave
	_paint_pixel_box(img, 11, 41, 2, 3, Color("487842"))
	_paint_pixel_box(img, 34, 40, 2, 4, Color("487842"))
	return ImageTexture.create_from_image(img)


static func _paint_pixel_box(img: Image, x0: int, y0: int, w: int, h: int, col: Color) -> void:
	var iw := img.get_width()
	var ih := img.get_height()
	for yy in range(maxi(0, y0), mini(ih, y0 + h)):
		for xx in range(maxi(0, x0), mini(iw, x0 + w)):
			img.set_pixel(xx, yy, col)


static func _build_sedan_texture(body_col: Color, is_police: bool) -> ImageTexture:
	var img := Image.create(78, 52, false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))
	var shadow := Color(0.04, 0.06, 0.07, 0.45)
	for yy in range(32, 49):
		for xx in range(6, 72):
			var nx := (float(xx) - 39.0) / 31.0
			var ny := (float(yy) - 40.5) / 7.5
			if nx * nx + ny * ny <= 1.0:
				img.set_pixel(xx, yy, shadow)
	var dark := body_col.darkened(0.32)
	var mid := body_col.darkened(0.14)
	var glass := Color("243b4a")
	for xx in range(10, 68):
		var t := absf(float(xx) - 39.0) / 29.0
		var y_bot := roundi(42.0 - t * 11.0)
		var y_top := y_bot - 11
		var c := mid if xx < 40 else dark
		for yy in range(y_top, y_bot):
			img.set_pixel(xx, yy, c)
	for yy in range(16, 33):
		for xx in range(14, 64):
			var dx := absf(float(xx) - 39.0) / 25.0
			var dy := absf(float(yy) - 24.5) / 8.5
			if dx + dy <= 1.0:
				img.set_pixel(xx, yy, body_col)
	for yy in range(11, 23):
		for xx in range(23, 55):
			var dx := absf(float(xx) - 39.0) / 16.0
			var dy := absf(float(yy) - 17.0) / 6.0
			if dx + dy <= 1.0:
				var is_roof := yy < 16 and absf(float(xx) - 39.0) < 10.0
				img.set_pixel(xx, yy, body_col if is_roof else glass)
	for wx: int in [21, 53]:
		_paint_pixel_box(img, wx - 4, 34, 8, 9, Color("16191c"))
		_paint_pixel_box(img, wx - 2, 36, 4, 5, Color("6b747d"))
	_paint_pixel_box(img, 12, 31, 4, 3, Color("ffe89c"))
	_paint_pixel_box(img, 61, 29, 4, 3, Color("d4493b"))
	if is_police:
		_paint_pixel_box(img, 34, 10, 5, 3, Color("e64238"))
		_paint_pixel_box(img, 40, 10, 5, 3, Color("3b8ae6"))
	return ImageTexture.create_from_image(img)


static func _build_motorbike_texture(body_col: Color) -> ImageTexture:
	var img := Image.create(38, 30, false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))
	var shadow := Color(0.04, 0.06, 0.07, 0.42)
	for yy in range(20, 29):
		for xx in range(6, 32):
			var nx := (float(xx) - 19.0) / 12.0
			var ny := (float(yy) - 24.5) / 3.8
			if nx * nx + ny * ny <= 1.0:
				img.set_pixel(xx, yy, shadow)
	for wx: int in [11, 26]:
		var wy := 21 if wx == 11 else 18
		_paint_pixel_box(img, wx - 3, wy - 3, 6, 6, Color("171a1d"))
		_paint_pixel_box(img, wx - 1, wy - 1, 2, 2, Color("7f8a94"))
	_paint_pixel_box(img, 12, 13, 13, 6, body_col)
	_paint_pixel_box(img, 15, 11, 9, 3, Color("2a2826"))
	_paint_pixel_box(img, 9, 9, 4, 8, body_col.lightened(0.1))
	_paint_pixel_box(img, 8, 6, 6, 2, Color("cfd6dc"))
	_paint_pixel_box(img, 8, 10, 2, 2, Color("fff0a6"))
	return ImageTexture.create_from_image(img)


static func draw_iso_actor_entry(map: Node2D, entry: Dictionary) -> void:
	var kind := String(entry.get("kind", "zombie"))
	if kind == "colonist":
		draw_iso_colonist(map, entry["pawn"] as ColonistPawn)
		return
	if kind == "sm_prop":
		var ptex := entry.get("tex", null) as Texture2D
		if ptex != null:
			var pscr := entry["scr"] as Vector2
			var z := float(map.zoom_level)
			var pscale := float(entry.get("scale", 1.0))
			var foot_drop := float(entry.get("foot_drop", 14.0))
			var psz := Vector2(ptex.get_width(), ptex.get_height()) * (z * pscale)
			var pdst := Rect2(Vector2(-psz.x * 0.5, -(psz.y - foot_drop * z)), psz)
			var pflip := bool(entry.get("flip", false)) != ((int(map.camera_rotation) & 1) == 1)
			map.draw_set_transform(pscr, 0.0, Vector2(-1.0 if pflip else 1.0, 1.0))
			map.draw_texture_rect(ptex, pdst, false)
			map.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
		return
	if kind == "vehicle":
		var tex_id := String(entry.get("tex_id", ""))
		var vtex := map.vehicle_textures.get(tex_id, null) as Texture2D
		if vtex != null:
			var vscale: float = _vehicle_draw_scale(vtex, tex_id, float(map.zoom_level))
			var sz := Vector2(vtex.get_width(), vtex.get_height()) * vscale
			var vdst := Rect2(Vector2(-sz.x * 0.5, -(sz.y - 8.0 * float(map.zoom_level))), sz)
			var rot_flip: bool = bool(entry.get("flip", false)) != ((int(map.camera_rotation) & 1) == 1)
			map.draw_set_transform(entry["scr"] as Vector2, 0.0, Vector2(-1.0 if rot_flip else 1.0, 1.0))
			map.draw_texture_rect(vtex, vdst, false)
			map.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
		return
	if kind == "survivor":
		var surv := entry["surv"] as Dictionary
		var s_scr := entry["scr"] as Vector2
		var pvar := absi(int(surv.get("palette_variant", 1))) % 6
		var stex := map.player_textures.get("player_v%d_front_idle.png" % pvar, map.player_textures.get("player_front_idle.png", null)) as Texture2D
		map.draw_circle(s_scr, 9.5 * map.zoom_level, Color(0.95, 0.72, 0.25, 0.35))
		if stex != null:
			draw_flipped_actor_tex(map, stex, s_scr, false, Color(0.95, 0.88, 0.78, 1.0))
		else:
			map.draw_circle(s_scr, 4.0 * map.zoom_level, Color("f5d27a"))
		map.draw_string(map.font, s_scr + Vector2(-30.0, -40.0 * map.zoom_level), "SOS · %s" % String(surv.get("display_name", "Survivor")), HORIZONTAL_ALIGNMENT_LEFT, -1, 11, Color("f5d27a"))
		return
	var z := entry["z"] as Dictionary
	var z_scr := entry["scr"] as Vector2
	var idx := int(entry["idx"])
	var z_metric_dir := z["facing"] as Vector2
	var z_rot_dir: Vector2 = map._rotate_local(z_metric_dir)
	var z_scr_dir := FloatingOrigin.meters_to_iso(z_rot_dir)
	var is_boss := bool(z.get("is_boss", false))
	if is_boss:
		var b_dir := "east" if z_scr_dir.x >= 0.0 else "west"
		if absf(z_scr_dir.x) < absf(z_scr_dir.y) * 0.82:
			b_dir = "south" if z_scr_dir.y > 0.0 else "north"
		var atk_t := float(z.get("attack_anim_timer", 0.0))
		var btex: Texture2D = null
		if atk_t > 0.0:
			var atk_prog := clampf(1.0 - (atk_t / 0.56), 0.0, 0.999)
			var atk_idx := clampi(int(floor(atk_prog * 8.0)), 0, 7)
			var atk_list: Array = BOSS_ZOMBIE_ATTACK_FRAMES.get(b_dir, BOSS_ZOMBIE_ATTACK_FRAMES["south"]) as Array
			btex = atk_list[atk_idx] as Texture2D
		else:
			var b_rate := 9.0 if String(z.get("state", "")) == "chase" else 5.5
			var b_frame := int(floor(map.elapsed * b_rate + float(idx) * 0.43)) % 8
			var b_list: Array = BOSS_ZOMBIE_FRAMES.get(b_dir, BOSS_ZOMBIE_FRAMES["south"]) as Array
			btex = b_list[b_frame] as Texture2D
		if btex != null:
			var bscale := ACTOR_SCALE * 1.5 * float(map.zoom_level)
			var bsz := Vector2(btex.get_width(), btex.get_height()) * bscale
			var bdst := Rect2(Vector2(-bsz.x * 0.5, -(bsz.y * 0.80)), bsz)
			map.draw_set_transform(z_scr, 0.0, Vector2.ONE)
			map.draw_texture_rect(btex, bdst, false)
			map.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
		var bname := String(z.get("display_name", "Cashier #0"))
		var head_off := 118.0 * float(map.zoom_level)
		map.draw_string(map.font, z_scr + Vector2(-34.0, -head_off), bname, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color("ffd84d"))
		var bmax := maxi(1, int(z.get("max_hp", WorldZombieManager.ZOMBIE_MAX_HP * 8)))
		var bhp := clampi(int(z["hp"]), 0, bmax)
		var bbw := 34.0 * float(map.zoom_level)
		var bbx := z_scr.x - bbw * 0.5
		var bby := z_scr.y - head_off + 5.0
		map.draw_rect(Rect2(bbx, bby, bbw, 3.5 * float(map.zoom_level)), Color(0.1, 0.1, 0.1, 0.9))
		map.draw_rect(Rect2(bbx, bby, bbw * float(bhp) / float(bmax), 3.5 * float(map.zoom_level)), Color("e6a952"))
		return
	var z_variant := (absi(int(z.get("variant", 0))) % 3) + 1
	var z_state := String(z.get("state", "idle"))
	var z_seq := "walk" if (z_state == "chase" or z_state == "wander") else ("slash" if z_state == "attack" else "idle")
	var z_cnt := 8 if z_seq == "walk" else 6
	var z_fps := 12.0 if z_state == "chase" else (8.0 if z_seq == "walk" else 6.0)
	var z_fi := int(floor(float(map.elapsed) * z_fps + float(idx) * 1.37)) % z_cnt
	var z_ctex := map.player_textures.get("chibi_%d_%s_%d" % [z_variant, z_seq, z_fi], null) as Texture2D
	if z_ctex != null:
		_draw_chibi_tex(map, z_ctex, z_scr, z_scr_dir.x < -0.02)
	else:
		var dir_name := "side"
		if absf(z_scr_dir.x) < absf(z_scr_dir.y) * 0.82:
			dir_name = "front" if z_scr_dir.y > 0.0 else "back"
		var speed_rate := 7.0 if z_state == "chase" else 4.0
		var frame := int(floor(map.elapsed * speed_rate + float(idx) * 0.43)) % 2
		var tex_name := "zombie_%d_%s_%d.png" % [int(z["variant"]), dir_name, frame]
		var tex := map.zombie_textures.get(tex_name, null) as Texture2D
		if tex != null:
			var flip := (dir_name == "side" and z_scr_dir.x < 0.0)
			draw_flipped_actor_tex(map, tex, z_scr, flip)
		else:
			map.draw_circle(z_scr, 4.0 * map.zoom_level, Color("6ca868"))

	var zhp := int(z["hp"])
	if zhp < WorldZombieManager.ZOMBIE_MAX_HP:
		var bw: float = 16.0 * map.zoom_level
		var bx: float = z_scr.x - bw * 0.5
		var by: float = z_scr.y - 36.0 * map.zoom_level
		map.draw_rect(Rect2(bx, by, bw, 2.5 * map.zoom_level), Color(0.1, 0.1, 0.1, 0.85))
		map.draw_rect(Rect2(bx, by, bw * float(zhp) / float(WorldZombieManager.ZOMBIE_MAX_HP), 2.5 * map.zoom_level), Color("d45044"))


static func draw_flipped_actor_tex(map: Node2D, tex: Texture2D, base_scr: Vector2, flip: bool, modulate: Color = Color.WHITE) -> void:
	var scale := ACTOR_SCALE * float(map.zoom_level)
	var sz: Vector2 = Vector2(tex.get_width(), tex.get_height()) * scale
	var foot_ratio := (80.0 / 88.0) if tex.get_height() >= 80 else 0.94
	var dest := Rect2(Vector2(-sz.x * 0.5, -(sz.y * foot_ratio)), sz)
	map.draw_set_transform(base_scr, 0.0, Vector2(-1.0 if flip else 1.0, 1.0))
	map.draw_texture_rect(tex, dest, false, modulate)
	map.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)


static func draw_iso_colonist(map: Node2D, c_pawn: ColonistPawn) -> void:
	if c_pawn == null:
		return
	var p_screen: Vector2 = map._screen_pos(c_pawn.pos)
	if c_pawn.downed or c_pawn.hp <= 0:
		if c_pawn.died_at_elapsed < 0.0:
			c_pawn.died_at_elapsed = float(map.elapsed)
		var age: float = maxf(0.0, float(map.elapsed) - c_pawn.died_at_elapsed)
		var rise_t: float = clampf(age / 0.45, 0.0, 1.0)
		var pop_y: float = 1.0 + 0.14 * sin(rise_t * PI) if rise_t < 1.0 else 1.0
		var scale_y: float = lerpf(0.25, 1.0, rise_t) * pop_y
		var gtex := map.vehicle_textures.get("grave_tombstone", null) as Texture2D
		if gtex != null:
			var gsz := Vector2(gtex.get_width(), gtex.get_height()) * (GRAVE_SCALE * float(map.zoom_level))
			var gdst := Rect2(Vector2(-gsz.x * 0.5, -(gsz.y - 4.0 * float(map.zoom_level))), gsz)
			map.draw_set_transform(p_screen, 0.0, Vector2(1.0, scale_y))
			map.draw_texture_rect(gtex, gdst, false)
			map.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
		else:
			map.draw_rect(Rect2(p_screen - Vector2(6.0, 14.0) * float(map.zoom_level), Vector2(12.0, 14.0) * float(map.zoom_level)), Color("7d868e"))
		if rise_t < 1.0:
			for p_i in 4:
				var side_dir: float = -1.0 if (p_i % 2 == 0) else 1.0
				var puff_x: float = side_dir * (5.0 + 11.0 * rise_t) * float(map.zoom_level)
				var puff_y: float = (-3.0 - 12.0 * sin(rise_t * PI) - float(p_i) * 1.5) * float(map.zoom_level)
				map.draw_circle(p_screen + Vector2(puff_x, puff_y), 2.0 * float(map.zoom_level) * (1.0 - rise_t), Color("5b3f29"))
		else:
			var wisp_x: float = sin(float(map.elapsed) * 2.2 + float(c_pawn.palette_variant)) * 3.5 * float(map.zoom_level)
			var wisp_y: float = (-34.0 - 4.0 * sin(float(map.elapsed) * 1.7)) * float(map.zoom_level)
			var wisp_a: float = 0.35 + 0.25 * sin(float(map.elapsed) * 3.1)
			map.draw_circle(p_screen + Vector2(wisp_x, wisp_y), 2.5 * float(map.zoom_level), Color(0.75, 0.92, 0.96, wisp_a))
		map.draw_string(map.font, p_screen + Vector2(-24.0, 13.0 * float(map.zoom_level)), "† %s" % c_pawn.display_name, HORIZONTAL_ALIGNMENT_LEFT, -1, 10, Color("c98b84"))
		return

	if c_pawn.is_selected:
		var ring_col := Color("e05a47") if c_pawn.is_drafted else Color("f5d27a")
		map.draw_arc(p_screen, 9.5 * map.zoom_level, 0.0, TAU, 20, ring_col, 1.8)
	var fdir: Vector2 = map.facing_dir if c_pawn == map.pawn else c_pawn.facing
	if c_pawn.has_meta("facing_metric"):
		fdir = FloatingOrigin.meters_to_iso(map._rotate_local(c_pawn.get_meta("facing_metric") as Vector2)).normalized()
	elif int(map.camera_rotation) != 0 and fdir.length_squared() > 0.0001:
		fdir = FloatingOrigin.meters_to_iso(map._rotate_local(FloatingOrigin.iso_to_meters(fdir))).normalized()
	var walking_now: bool = (map.is_walking or not c_pawn.nav_path_tiles.is_empty()) if c_pawn == map.pawn else (not c_pawn.nav_path_tiles.is_empty() or c_pawn.state == ColonistPawn.State.MOVING)

	if c_pawn.is_mounted():
		var mtex := map.vehicle_textures.get(c_pawn.mounted_vehicle_tex, null) as Texture2D
		var vflip: bool = (fdir.x < -0.05) if walking_now else c_pawn.mounted_vehicle_flip
		c_pawn.mounted_vehicle_flip = vflip
		if mtex != null:
			var mscale: float = _vehicle_draw_scale(mtex, c_pawn.mounted_vehicle_tex, float(map.zoom_level))
			var msz := Vector2(mtex.get_width(), mtex.get_height()) * mscale
			var mdst := Rect2(Vector2(-msz.x * 0.5, -(msz.y - 8.0 * float(map.zoom_level))), msz)
			map.draw_set_transform(p_screen, 0.0, Vector2(-1.0 if vflip else 1.0, 1.0))
			map.draw_texture_rect(mtex, mdst, false)
			map.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
		if c_pawn.mounted_vehicle_tex.begins_with("motorbike_"):
			var pvar_m := absi(c_pawn.palette_variant) % 6
			var m_dir := "side"
			if absf(fdir.x) < absf(fdir.y) * 0.82:
				m_dir = "front" if fdir.y > 0.0 else "back"
			var rtex := map.player_textures.get("player_v%d_%s_idle.png" % [pvar_m, m_dir], map.player_textures.get("player_%s_idle.png" % m_dir, null)) as Texture2D
			if rtex != null:
				draw_flipped_actor_tex(map, rtex, p_screen + Vector2(0.0, -5.0 * float(map.zoom_level)), vflip)
		var vlabel := "Motorbike" if c_pawn.mounted_vehicle_tex.begins_with("motorbike_") else "Car"
		map.draw_string(map.font, p_screen + Vector2(-24.0, 13.0 * float(map.zoom_level)), "%s [%s]" % [c_pawn.display_name, vlabel], HORIZONTAL_ALIGNMENT_LEFT, -1, 10, Color("f5d27a") if c_pawn.is_selected else Color("8fd6e8"))
		return

	if c_pawn.skin_id.begins_with("chibi_") or c_pawn.skin_id.begins_with("human_"):
		var ctex := _resolve_chibi_tex(map, c_pawn, walking_now)
		if ctex != null:
			_draw_chibi_tex(map, ctex, p_screen, fdir.x < -0.02)
		else:
			map.draw_circle(p_screen, 5.0 * map.zoom_level, Color("e8c468"))
	else:
		var dir_name := "side"
		if absf(fdir.x) < absf(fdir.y) * 0.82:
			dir_name = "front" if fdir.y > 0.0 else "back"
		var st_name := "walk_%d" % (int(floor(map.elapsed * 8.0)) % 2) if walking_now else "idle"
		var pvar := absi(c_pawn.palette_variant) % 6
		var vname := "player_v%d_%s_%s.png" % [pvar, dir_name, st_name]
		var tex := map.player_textures.get(vname, map.player_textures.get("player_%s_%s.png" % [dir_name, st_name], null)) as Texture2D
		if tex != null:
			var flip := (dir_name == "side" and fdir.x < 0.0)
			draw_flipped_actor_tex(map, tex, p_screen, flip)
		else:
			map.draw_circle(p_screen, 5.0 * map.zoom_level, Color("e8c468"))
	var equipped_weapon := String(c_pawn.equipment.get("weapon", ""))
	if equipped_weapon != "":
		_draw_held_weapon(map, c_pawn, equipped_weapon, p_screen, fdir, walking_now)
	if ("pending_wanderers" in map) and map.pending_wanderers.has(c_pawn):
		map.draw_string(map.font, p_screen + Vector2(-28.0, 14.0 * map.zoom_level), "? %s [Wants to Join]" % c_pawn.display_name, HORIZONTAL_ALIGNMENT_LEFT, -1, 10, Color("ffdd66"))
	elif map.colonists.size() > 1 or c_pawn.is_selected:
		map.draw_string(map.font, p_screen + Vector2(-18.0, 14.0 * map.zoom_level), c_pawn.display_name, HORIZONTAL_ALIGNMENT_LEFT, -1, 10, Color("f5d27a") if c_pawn.is_selected else Color("e0dfca"))
	var head_y := p_screen.y - 54.0 * float(map.zoom_level)
	if c_pawn.status_hint != "":
		var pill_w := maxf(64.0, float(c_pawn.status_hint.length() + 4) * 6.0)
		var pr := Rect2(p_screen.x - pill_w * 0.5, head_y - 13.0, pill_w, 15.0)
		map.draw_rect(pr, Color(0.28, 0.06, 0.06, 0.90))
		map.draw_rect(pr, Color("e05a47"), false, 1.0)
		map.draw_string(map.font, pr.position + Vector2(5.0, 11.0), "! " + c_pawn.status_hint, HORIZONTAL_ALIGNMENT_LEFT, -1, 9, Color("ffd34d"))
	elif c_pawn.state == ColonistPawn.State.WORKING:
		map.draw_string(map.font, Vector2(p_screen.x - 16.0, head_y), "[WORK]", HORIZONTAL_ALIGNMENT_LEFT, -1, 9, Color("8bd48b"))
	elif c_pawn.state == ColonistPawn.State.SLEEPING:
		map.draw_string(map.font, Vector2(p_screen.x - 14.0, head_y), "[ZZZ]", HORIZONTAL_ALIGNMENT_LEFT, -1, 9, Color("63e0e8"))
	elif c_pawn.state == ColonistPawn.State.FIGHTING:
		map.draw_string(map.font, Vector2(p_screen.x - 18.0, head_y), "[FIGHT]", HORIZONTAL_ALIGNMENT_LEFT, -1, 9, Color("e05a47"))
	elif not c_pawn.inventory.is_empty():
		map.draw_string(map.font, Vector2(p_screen.x - 14.0, head_y), "[BAG]", HORIZONTAL_ALIGNMENT_LEFT, -1, 9, Color("d8a962"))


static func _get_held_weapon_tex(wid: String) -> Texture2D:
	if _held_weapon_cache.has(wid):
		return _held_weapon_cache[wid] as Texture2D
	var res_path := "res://assets/ui/items/%s.png" % wid
	var tex: Texture2D = null
	if ResourceLoader.exists(res_path):
		var loaded := ResourceLoader.load(res_path)
		if loaded is Texture2D:
			tex = loaded as Texture2D
	if tex == null:
		var img := Image.load_from_file(ProjectSettings.globalize_path(res_path))
		if img != null and not img.is_empty():
			tex = ImageTexture.create_from_image(img)
	_held_weapon_cache[wid] = tex
	return tex


static func _get_chibi_extra_tex(skin_id: String, file_stem: String) -> Texture2D:
	var key := "%s/%s" % [skin_id, file_stem]
	if _chibi_extra_cache.has(key):
		return _chibi_extra_cache[key] as Texture2D
	var res_path := "res://assets/pixel/actors/chibi_skins/%s/%s.png" % [skin_id, file_stem]
	var tex: Texture2D = null
	if ResourceLoader.exists(res_path):
		var loaded := ResourceLoader.load(res_path)
		if loaded is Texture2D:
			tex = loaded as Texture2D
	if tex == null:
		var abs_path := ProjectSettings.globalize_path(res_path)
		if FileAccess.file_exists(abs_path):
			var img := Image.load_from_file(abs_path)
			if img != null and not img.is_empty():
				tex = ImageTexture.create_from_image(img)
	_chibi_extra_cache[key] = tex
	return tex


static func _draw_held_weapon(map: Node2D, c_pawn: ColonistPawn, wid: String, p_screen: Vector2, fdir: Vector2, walking_now: bool) -> void:
	if c_pawn.skin_id == "chibi_leader" and wid == "baseball_bat":
		return
	var wtex := _get_held_weapon_tex(wid)
	if wtex == null:
		return
	var z := float(map.zoom_level)
	var is_chibi := c_pawn.skin_id.begins_with("chibi_") or c_pawn.skin_id.begins_with("human_")
	var face_left := fdir.x < -0.05
	var dir_sign := -1.0 if face_left else 1.0
	var t := float(map.elapsed)

	var sway_y := sin(t * 2.8) * 0.6 * z
	var walk_swing := sin(t * 11.0) * 0.20 if walking_now else sin(t * 2.4) * 0.05
	var atk_pulse := 0.0
	if c_pawn.attack_cooldown_sec > 0.25:
		atk_pulse = clampf((c_pawn.attack_cooldown_sec - 0.25) / 0.35, 0.0, 1.0)
	var atk_rot := (1.35 * sin(atk_pulse * PI) if wid in ["baseball_bat", "spear", "machete"] else -0.22 * atk_pulse)

	var arm_tex := _get_chibi_extra_tex(c_pawn.skin_id, "arm") if is_chibi else null
	if arm_tex != null:
		# Shoulder joint at pixel (48, 89) of 128x128 chibi sprite
		var csz := 48.0 * z
		var px_to_world := csz / 128.0
		var shoulder_pos := p_screen + Vector2(-6.0 * z * dir_sign, -10.6 * z + sway_y)
		# Rotate real arm forward/upward from shoulder to aim or hold weapon
		var aim_deg := -68.0 if wid in ["pistol", "shotgun", "rifle", "bow"] else -52.0
		var arm_rot := (deg_to_rad(aim_deg) + walk_swing + atk_rot) * dir_sign
		var arm_hand_local := Vector2(-1.5 * z * dir_sign, 6.0 * z)
		var hand_pos := shoulder_pos + arm_hand_local.rotated(arm_rot)

		var sz_base := 26.0 if wid in ["spear", "rifle", "shotgun", "bow"] else 19.0
		var wsz := Vector2(sz_base, sz_base) * z
		var grip_uv := Vector2(0.28, 0.72)
		var w_base_rot := 0.20
		if wid in ["pistol", "shotgun", "rifle"]:
			grip_uv = Vector2(0.26, 0.62)
			w_base_rot = -0.04
		elif wid == "bow":
			grip_uv = Vector2(0.45, 0.50)
			w_base_rot = 0.06
		var w_rot := (w_base_rot + walk_swing * 0.8 + atk_rot) * dir_sign

		# Draw weapon at real hand tip, then draw real arm gripping over the handle
		map.draw_set_transform(hand_pos, w_rot, Vector2(dir_sign, 1.0))
		map.draw_texture_rect(wtex, Rect2(-wsz * grip_uv, wsz), false)
		map.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)

		var arm_sz := Vector2(arm_tex.get_width(), arm_tex.get_height()) * px_to_world
		var arm_pivot := Vector2(14.0, 6.0) * px_to_world
		map.draw_set_transform(shoulder_pos, arm_rot, Vector2(dir_sign, 1.0))
		map.draw_texture_rect(arm_tex, Rect2(-arm_pivot, arm_sz), false)
		map.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
		return

	# Fallback for non-chibi skins without separated arm.png
	var base_hand := Vector2(8.5 * dir_sign * z, -12.5 * z) if is_chibi else Vector2(7.5 * dir_sign * z, -18.5 * z)
	var hand_pos := p_screen + base_hand + Vector2(0.0, sway_y)
	var wsz := Vector2(24.0 if wid == "baseball_bat" else 22.0, 24.0 if wid == "baseball_bat" else 22.0) * z
	map.draw_set_transform(hand_pos, (walk_swing + atk_rot) * dir_sign, Vector2(dir_sign, 1.0))
	map.draw_texture_rect(wtex, Rect2(-wsz * Vector2(0.28, 0.72), wsz), false)
	map.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)


static func draw_iso_colonist_silhouette(map: Node2D, c_pawn: ColonistPawn) -> void:
	if c_pawn == null or c_pawn.downed or c_pawn.hp <= 0:
		return
	var p_screen: Vector2 = map._screen_pos(c_pawn.pos)
	var ring_col := Color("f5d27a") if c_pawn.is_selected else Color("63e0e8")
	ring_col.a = 0.65
	map.draw_arc(p_screen, 9.5 * map.zoom_level, 0.0, TAU, 20, ring_col, 1.6)
	var fdir: Vector2 = map.facing_dir if c_pawn == map.pawn else c_pawn.facing
	if c_pawn.has_meta("facing_metric"):
		fdir = FloatingOrigin.meters_to_iso(map._rotate_local(c_pawn.get_meta("facing_metric") as Vector2)).normalized()
	elif int(map.camera_rotation) != 0 and fdir.length_squared() > 0.0001:
		fdir = FloatingOrigin.meters_to_iso(map._rotate_local(FloatingOrigin.iso_to_meters(fdir))).normalized()
	var walking_now: bool = (map.is_walking or not c_pawn.nav_path_tiles.is_empty()) if c_pawn == map.pawn else (not c_pawn.nav_path_tiles.is_empty() or c_pawn.state == ColonistPawn.State.MOVING)
	var dir_name := "side"
	if absf(fdir.x) < absf(fdir.y) * 0.82:
		dir_name = "front" if fdir.y > 0.0 else "back"
	var st_name := "walk_%d" % (int(floor(map.elapsed * 8.0)) % 2) if walking_now else "idle"
	var pvar := absi(c_pawn.palette_variant) % 6
	var vname := "player_v%d_%s_%s.png" % [pvar, dir_name, st_name]
	var tex := map.player_textures.get(vname, map.player_textures.get("player_%s_%s.png" % [dir_name, st_name], null)) as Texture2D
	if tex != null:
		var flip := (dir_name == "side" and fdir.x < 0.0)
		draw_flipped_actor_tex(map, tex, p_screen, flip, Color(0.18, 0.42, 0.52, 0.68))
	else:
		map.draw_circle(p_screen, 5.0 * map.zoom_level, Color(0.18, 0.42, 0.52, 0.68))


static func _resolve_chibi_tex(map: Node2D, c_pawn: ColonistPawn, walking_now: bool) -> Texture2D:
	var seq := "idle"
	var cnt := 6
	var fps := 6.0
	if c_pawn.state == ColonistPawn.State.WORKING or c_pawn.state == ColonistPawn.State.FIGHTING or c_pawn.attack_cooldown_sec > 0.15:
		seq = "slash"
		cnt = 6
		fps = 12.0
	elif walking_now:
		seq = "walk"
		cnt = 8
		fps = 12.0
	var fi := int(floor(float(map.elapsed) * fps + float(c_pawn.palette_variant) * 1.7)) % cnt
	var eq_weapon := String(c_pawn.equipment.get("weapon", ""))
	if c_pawn.skin_id == "chibi_leader" and eq_weapon == "baseball_bat" and (seq == "idle" or seq == "walk"):
		var bat_tex := map.player_textures.get("%s_%s_bat_%d" % [c_pawn.skin_id, seq, fi], null) as Texture2D
		if bat_tex != null:
			return bat_tex
	if eq_weapon != "" and (seq == "idle" or seq == "walk"):
		var noarm := _get_chibi_extra_tex(c_pawn.skin_id, "%s_%d_noarm" % [seq, fi])
		if noarm != null:
			return noarm
	return map.player_textures.get("%s_%s_%d" % [c_pawn.skin_id, seq, fi], null) as Texture2D


static func _draw_chibi_tex(map: Node2D, tex: Texture2D, base_scr: Vector2, flip: bool, modulate: Color = Color.WHITE) -> void:
	var z := float(map.zoom_level)
	var csz := 48.0 * z
	var dst := Rect2(-csz * 0.5, -(csz - 4.0 * z), csz, csz)
	map.draw_set_transform(base_scr, 0.0, Vector2(-1.0 if flip else 1.0, 1.0))
	map.draw_texture_rect(tex, dst, false, modulate)
	map.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)


static func collect_visible_vehicles(map: Node2D, vis_bounds: Rect2i) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	if not VEHICLES_ENABLED or map.vehicle_textures.is_empty() or map.sim == null or map.sim.streamer == null:
		return result
	if vis_bounds.size.x * vis_bounds.size.y > 40000:
		return result
	var floor_id: int = map.sim.player_pos.floor_id
	var region_id: String = map.sim.region_id
	var streamer: ChunkStreamer = map.sim.streamer
	var claimed: Dictionary = map.claimed_vehicles if ("claimed_vehicles" in map) else {}
	var parked: Dictionary = map.parked_vehicles if ("parked_vehicles" in map) else {}
	for pvid_var: Variant in parked.keys():
		var pvid := String(pvid_var)
		if claimed.has(pvid) or bool(streamer.get_entity_delta("veh:" + pvid).get("salvaged", false)):
			continue
		var pv := parked[pvid] as Dictionary
		var ptile := pv.get("tile", Vector2i.ZERO) as Vector2i
		if vis_bounds.has_point(ptile):
			result.append(pv)

	var min_cx := vis_bounds.position.x >> 6
	var max_cx := vis_bounds.end.x >> 6
	var min_cy := vis_bounds.position.y >> 6
	var max_cy := vis_bounds.end.y >> 6
	var moto_keys: Array[String] = ["motorbike_red", "motorbike_blue", "motorbike_yellow"]
	var car_keys: Array[String] = ["car_white", "car_teal", "car_tan", "car_rust", "car_police"]
	var vcache: Dictionary = map.get_meta("_veh_chunk_cache", {}) as Dictionary
	if vcache.size() > 192:
		vcache.clear()
	map.set_meta("_veh_chunk_cache", vcache)

	for cy in range(min_cy, max_cy + 1):
		for cx in range(min_cx, max_cx + 1):
			var ckey_str := "%s:%d:%d:%d" % [region_id, cx, cy, floor_id]
			var chunk_vehs: Array
			if vcache.has(ckey_str):
				chunk_vehs = vcache[ckey_str]
			else:
				var chunk := streamer.get_chunk(region_id, cx, cy, floor_id)
				if chunk == null:
					continue
				chunk_vehs = []
				if chunk.tiles.has(ChunkData.TileType.ROAD):
					var base_tx := cx * ChunkData.SIZE
					var base_ty := cy * ChunkData.SIZE
					for ly in ChunkData.SIZE:
						var row_off := ly * ChunkData.SIZE
						for lx in ChunkData.SIZE:
							if chunk.tiles[row_off + lx] != ChunkData.TileType.ROAD:
								continue
							var tx := base_tx + lx
							var ty := base_ty + ly
							var h: int = map._tile_hash(tx, ty)
							if (h % 17) == 0:
								var is_car := (h % 51) == 0
								var tex_id: String = car_keys[(h >> 4) % car_keys.size()] if is_car else moto_keys[(h >> 4) % moto_keys.size()]
								if map.vehicle_textures.has(tex_id):
									var off_x := float((h >> 8) % 5 - 2) * 0.08
									var off_y := float((h >> 11) % 5 - 2) * 0.08
									chunk_vehs.append({
										"vehicle_id": "veh_%d_%d" % [tx, ty],
										"tile": Vector2i(tx, ty),
										"world_m": Vector2(float(tx) + 0.5 + off_x, float(ty) + 0.5 + off_y),
										"tex_id": tex_id,
										"flip": ((h >> 14) & 1) == 1,
									})
				vcache[ckey_str] = chunk_vehs

			for veh_var: Variant in chunk_vehs:
				var veh := veh_var as Dictionary
				var vtile := veh["tile"] as Vector2i
				if not vis_bounds.has_point(vtile):
					continue
				var vid := String(veh["vehicle_id"])
				if claimed.has(vid) or bool(streamer.get_entity_delta("veh:" + vid).get("salvaged", false)):
					continue
				result.append(veh)
	return result


static func find_vehicle_at(map: Node2D, screen_pos: Vector2, tile: Vector2i) -> Dictionary:
	var vis_bounds := Rect2i(tile - Vector2i(8, 8), Vector2i(17, 17))
	var vehicles := collect_visible_vehicles(map, vis_bounds)
	var cam_local: Vector2 = map.sim.floating_origin.world_to_local_meters(map.camera_focus_world_pos)
	var center_px: Vector2 = map.get_viewport_rect().size * 0.5
	for veh: Dictionary in vehicles:
		var wm := veh["world_m"] as Vector2
		var vtile := veh.get("tile", Vector2i(floori(wm.x), floori(wm.y))) as Vector2i
		var vpos := WorldPosition.from_meters(map.sim.region_id, wm.x, wm.y, map.sim.player_pos.floor_id)
		var scr: Vector2 = map._world_m_to_screen(map.sim.floating_origin.world_to_local_meters(vpos), cam_local, center_px)
		var is_moto := String(veh.get("tex_id", "")).begins_with("motorbike_")
		var hit_rect := (
			Rect2(scr - Vector2(22.0, 26.0) * float(map.zoom_level), Vector2(44.0, 34.0) * float(map.zoom_level))
			if is_moto else
			Rect2(scr - Vector2(46.0, 46.0) * float(map.zoom_level), Vector2(92.0, 56.0) * float(map.zoom_level))
		)
		if vtile == tile or hit_rect.has_point(screen_pos):
			return veh
	return {}


static func find_nearest_vehicle(map: Node2D, pos: WorldPosition, max_dist_m: float = 2.6) -> Dictionary:
	var tile := pos.to_tile_coords()
	var r := ceili(max_dist_m) + 1
	var vis_bounds := Rect2i(tile - Vector2i(r, r), Vector2i(r * 2 + 1, r * 2 + 1))
	var best: Dictionary = {}
	var best_d := max_dist_m
	for veh: Dictionary in collect_visible_vehicles(map, vis_bounds):
		var wm := veh["world_m"] as Vector2
		var vpos := WorldPosition.from_meters(pos.region_id, wm.x, wm.y, pos.floor_id)
		var d: float = pos.distance_meters_to(vpos)
		if d <= best_d:
			best_d = d
			best = veh
	return best
