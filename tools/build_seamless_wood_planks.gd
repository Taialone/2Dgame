extends SceneTree
## Builds a seamless 256x256 tileable wood planks texture from turf_wood_planks.png.

const SRC_PATH := "res://assets/material_tileset/dst_classic/turf/turf_wood_planks.png"
const OUT_PATH := "res://assets/material_tileset/dst_classic/turf/turf_wood_planks_tileable.png"
const SIZE := 256


func _init() -> void:
	var src_abs := ProjectSettings.globalize_path(SRC_PATH)
	var out_abs := ProjectSettings.globalize_path(OUT_PATH)
	var src := Image.load_from_file(src_abs)
	if src == null or src.is_empty():
		printerr("Failed to load: ", src_abs)
		quit(1)
		return

	# Crop clean interior without outer black border
	var base := src.get_region(Rect2i(10, 10, 156, 146))
	base.resize(SIZE, SIZE, Image.INTERPOLATE_LANCZOS)

	var out := Image.create(SIZE, SIZE, false, Image.FORMAT_RGBA8)
	var half := SIZE / 2
	for y in SIZE:
		var ry := absf(float(y - half)) / float(half)
		var sy := clampf((ry - 0.20) / 0.65, 0.0, 1.0)
		var wy := sy * sy * (3.0 - 2.0 * sy)
		var y2 := (y + half) % SIZE
		for x in SIZE:
			var rx := absf(float(x - half)) / float(half)
			var sx := clampf((rx - 0.20) / 0.65, 0.0, 1.0)
			var wx := sx * sx * (3.0 - 2.0 * sx)
			var x2 := (x + half) % SIZE

			var c00 := base.get_pixel(x, y)
			var c10 := base.get_pixel(x2, y)
			var c01 := base.get_pixel(x, y2)
			var c11 := base.get_pixel(x2, y2)
			var blended := c00.lerp(c10, wx).lerp(c01.lerp(c11, wx), wy)
			blended.a = 1.0
			out.set_pixel(x, y, blended)

	var err := out.save_png(out_abs)
	if err != OK:
		printerr("Failed to save: ", err)
		quit(1)
		return
	print("Saved seamless wood planks: ", OUT_PATH)
	quit(0)
