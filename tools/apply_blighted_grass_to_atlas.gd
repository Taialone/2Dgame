extends SceneTree
## Projects turf_blighted_grass.png onto the isometric diamond ground slots (0..3, 8)
## of res://assets/pixel/tiles/world_iso_atlas.png.

const ATLAS_PATH := "res://assets/pixel/tiles/world_iso_atlas.png"
const BACKUP_PATH := "res://assets/pixel/tiles/world_iso_atlas.backup.png"
const TURF_PATH := "res://assets/material_tileset/zombie_apocalypse/turf/turf_blighted_grass.png"


func _sample_bilinear(img: Image, fx: float, fy: float) -> Color:
	var w := img.get_width()
	var h := img.get_height()
	var x0 := clampi(int(floorf(fx)), 0, w - 1)
	var y0 := clampi(int(floorf(fy)), 0, h - 1)
	var x1 := clampi(x0 + 1, 0, w - 1)
	var y1 := clampi(y0 + 1, 0, h - 1)
	var tx: float = fx - floorf(fx)
	var ty: float = fy - floorf(fy)
	var c00 := img.get_pixel(x0, y0)
	var c10 := img.get_pixel(x1, y0)
	var c01 := img.get_pixel(x0, y1)
	var c11 := img.get_pixel(x1, y1)
	var top := c00.lerp(c10, tx)
	var bot := c01.lerp(c11, tx)
	return top.lerp(bot, ty)


func _sample_turf_variant(turf: Image, u: float, v: float, variant: int) -> Color:
	var su := u
	var sv := v
	var min_x := 36.0
	var max_x := 218.0
	var min_y := 42.0
	var max_y := 240.0
	match variant:
		0:
			# Grass + cracked earth center
			su = u
			sv = v
		1:
			# Mirrored horizontally
			su = 1.0 - u
			sv = v
		2:
			# Rotated 90 deg, shifted toward upper grassy region
			su = v
			sv = 1.0 - u
			min_y = 36.0
			max_y = 195.0
		3:
			# Rotated 270 deg, shifted toward lower cracked earth + tufts
			su = 1.0 - v
			sv = u
			min_y = 60.0
			max_y = 235.0
		_:
			# Base ground under walls/objects (slot 8)
			su = u
			sv = 1.0 - v
			min_y = 40.0
			max_y = 185.0
	var fx := lerpf(min_x, max_x, clampf(su, 0.0, 1.0))
	var fy := lerpf(min_y, max_y, clampf(sv, 0.0, 1.0))
	return _sample_bilinear(turf, fx, fy)


func _init() -> void:
	var atlas_abs := ProjectSettings.globalize_path(ATLAS_PATH)
	var backup_abs := ProjectSettings.globalize_path(BACKUP_PATH)
	var turf_abs := ProjectSettings.globalize_path(TURF_PATH)

	var atlas := Image.load_from_file(atlas_abs)
	if atlas == null or atlas.is_empty():
		printerr("Failed to load atlas: ", atlas_abs)
		quit(1)
		return
	if not FileAccess.file_exists(backup_abs):
		atlas.save_png(backup_abs)
		print("Saved backup: ", BACKUP_PATH)
	else:
		# Always read diamond alpha masks from clean backup if available
		var b_img := Image.load_from_file(backup_abs)
		if b_img != null and not b_img.is_empty():
			atlas = b_img

	var turf := Image.load_from_file(turf_abs)
	if turf == null or turf.is_empty():
		printerr("Failed to load turf: ", turf_abs)
		quit(1)
		return

	var slots: Array[int] = [0, 1, 2, 3, 8]
	for s_idx in slots.size():
		var slot: int = slots[s_idx]
		var ox := slot * 64
		for py in 80:
			for px in 64:
				var orig := atlas.get_pixel(ox + px, py)
				if orig.a <= 0.05:
					continue
				# Isometric diamond inverse mapping around (31.5, 63.5) with half-width 32, half-height 16
				var dx := (float(px) - 31.5) / 32.0
				var dy := (float(py) - 63.5) / 16.0
				var u := 0.5 + 0.5 * (dx + dy)
				var v := 0.5 + 0.5 * (dy - dx)
				# 2x2 supersampling for crisp ink lines & texture
				var c0 := _sample_turf_variant(turf, u - 0.008, v - 0.008, s_idx)
				var c1 := _sample_turf_variant(turf, u + 0.008, v - 0.008, s_idx)
				var c2 := _sample_turf_variant(turf, u - 0.008, v + 0.008, s_idx)
				var c3 := _sample_turf_variant(turf, u + 0.008, v + 0.008, s_idx)
				var blended := Color(
					(c0.r + c1.r + c2.r + c3.r) * 0.25,
					(c0.g + c1.g + c2.g + c3.g) * 0.25,
					(c0.b + c1.b + c2.b + c3.b) * 0.25,
					orig.a
				)
				atlas.set_pixel(ox + px, py, blended)

	var err := atlas.save_png(atlas_abs)
	if err != OK:
		printerr("Failed to save atlas: ", err)
		quit(1)
		return
	print("Updated ", ATLAS_PATH, " with turf_blighted_grass on slots [0, 1, 2, 3, 8]")
	quit(0)
