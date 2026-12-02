extends SceneTree

const SRC_IMG := "C:/Users/gkgam/.gemini/antigravity/brain/3b0ff91e-8287-44eb-b698-e96047422c40/zombie_apocalypse_tileset_prop_sheet_1796181708286.jpg"
const DST_DIR := "res://assets/material_tileset/zombie_apocalypse"

func _initialize() -> void:
	var src := Image.load_from_file(SRC_IMG)
	if src == null:
		push_error("Failed to load source sheet: " + SRC_IMG)
		quit(1)
		return
	src.convert(Image.FORMAT_RGBA8)
	var w := src.get_width()
	var h := src.get_height()
	var bg := src.get_pixel(4, 4)
	print("SHEET=", w, "x", h, " BG=", bg)

	var turfs_dir := DST_DIR + "/turf"
	var props_dir := DST_DIR + "/props"
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(turfs_dir))
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(props_dir))

	var row_split_y := roundi(float(h) * 0.45)
	var turf_names := [
		"turf_blighted_grass.png",
		"turf_cracked_asphalt.png",
		"turf_stained_concrete.png",
		"turf_muddy_tracks.png",
		"turf_rusted_grating.png",
	]
	var prop_names := [
		"prop_dead_tree.png",
		"prop_wrecked_car.png",
		"prop_barbed_barricade.png",
		"prop_sandbag_wall.png",
		"prop_boarded_shack.png",
	]

	var manifest := {
		"theme": "zombie_apocalypse_dst",
		"source_sheet": SRC_IMG,
		"palette": {
			"ink_outline": "#121312",
			"blighted_grass": "#5d6145",
			"cracked_earth": "#7c6d53",
			"asphalt": "#434544",
			"road_stripe_yellow": "#a48f3d",
			"concrete": "#7a7974",
			"rust_stain": "#7a3f26",
			"dark_blood_stain": "#4d231a",
			"weathered_wood": "#6c583e",
			"rusted_tin": "#5e6461",
			"sandbag": "#8b8165",
		},
		"turf": [],
		"props": [],
	}

	# Extract top row (5 turf tiles)
	for i in 5:
		var x0 := roundi(float(i) * float(w) / 5.0)
		var x1 := roundi(float(i + 1) * float(w) / 5.0)
		var sub := src.get_region(Rect2i(x0, 0, x1 - x0, row_split_y))
		var clean := _cutout_from_bg(sub, bg, 0.085)
		var out_path: String = turfs_dir + "/" + turf_names[i]
		clean.save_png(out_path)
		(manifest["turf"] as Array).append({"file": "turf/" + turf_names[i], "size": [clean.get_width(), clean.get_height()]})
		print("SAVED ", out_path, " ", clean.get_size())

	# Extract bottom row (5 props/structures)
	for i in 5:
		var x0 := roundi(float(i) * float(w) / 5.0)
		var x1 := roundi(float(i + 1) * float(w) / 5.0)
		var sub := src.get_region(Rect2i(x0, row_split_y, x1 - x0, h - row_split_y))
		var clean := _cutout_from_bg(sub, bg, 0.085)
		var out_path: String = props_dir + "/" + prop_names[i]
		clean.save_png(out_path)
		(manifest["props"] as Array).append({"file": "props/" + prop_names[i], "size": [clean.get_width(), clean.get_height()]})
		print("SAVED ", out_path, " ", clean.get_size())

	var mf := FileAccess.open(DST_DIR + "/tileset_manifest.json", FileAccess.WRITE)
	if mf != null:
		mf.store_string(JSON.stringify(manifest, "\t"))
		mf.close()
	quit(0)

static func _is_bg_color(c: Color, bg: Color, tol: float) -> bool:
	return absf(c.r - bg.r) <= tol and absf(c.g - bg.g) <= tol and absf(c.b - bg.b) <= tol and (absf(c.r - c.g) + absf(c.g - c.b)) < 0.06

static func _cutout_from_bg(img: Image, bg: Color, tol: float) -> Image:
	var iw := img.get_width()
	var ih := img.get_height()
	var visited := PackedByteArray()
	visited.resize(iw * ih)
	var queue: Array[Vector2i] = []
	for x in iw:
		queue.append(Vector2i(x, 0))
		queue.append(Vector2i(x, ih - 1))
	for y in range(1, ih - 1):
		queue.append(Vector2i(0, y))
		queue.append(Vector2i(iw - 1, y))

	var head := 0
	while head < queue.size():
		var p := queue[head]
		head += 1
		var idx := p.y * iw + p.x
		if visited[idx] != 0:
			continue
		visited[idx] = 1
		var c := img.get_pixel(p.x, p.y)
		if not _is_bg_color(c, bg, tol):
			continue
		img.set_pixel(p.x, p.y, Color(c.r, c.g, c.b, 0.0))
		if p.x > 0 and visited[idx - 1] == 0: queue.append(Vector2i(p.x - 1, p.y))
		if p.x + 1 < iw and visited[idx + 1] == 0: queue.append(Vector2i(p.x + 1, p.y))
		if p.y > 0 and visited[idx - iw] == 0: queue.append(Vector2i(p.x, p.y - 1))
		if p.y + 1 < ih and visited[idx + iw] == 0: queue.append(Vector2i(p.x, p.y + 1))

	# Feather 1px anti-aliased fringe along transparent edges
	for y in range(1, ih - 1):
		for x in range(1, iw - 1):
			var c := img.get_pixel(x, y)
			if c.a < 0.1 or not _is_bg_color(c, bg, tol * 1.4):
				continue
			if img.get_pixel(x - 1, y).a < 0.1 or img.get_pixel(x + 1, y).a < 0.1 or img.get_pixel(x, y - 1).a < 0.1 or img.get_pixel(x, y + 1).a < 0.1:
				img.set_pixel(x, y, Color(c.r, c.g, c.b, 0.0))

	var used := img.get_used_rect()
	if used.size.x <= 0 or used.size.y <= 0:
		return img
	var pad := 2
	var rx0 := maxi(0, used.position.x - pad)
	var ry0 := maxi(0, used.position.y - pad)
	var rx1 := mini(iw, used.end.x + pad)
	var ry1 := mini(ih, used.end.y + pad)
	return img.get_region(Rect2i(rx0, ry0, rx1 - rx0, ry1 - ry0))
