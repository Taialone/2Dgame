extends SceneTree
## Separates the DST-classic sheet into individual transparent PNGs under
## res://assets/material_tileset/dst_classic/{turf,props}/ + tileset_manifest.json.

const SHEET_PATH := "C:/Users/gkgam/.gemini/antigravity/brain/3b0ff91e-8287-44eb-b698-e96047422c40/.user_uploaded/media_1796185504300_8213a465.jpg"
const OUT_ROOT := "res://assets/material_tileset/dst_classic"


func _color_dist(a: Color, b: Color) -> float:
	var dr := a.r - b.r
	var dg := a.g - b.g
	var db := a.b - b.b
	return sqrt(dr * dr + dg * dg + db * db)


func _build_bg_mask(img: Image, bg: Color, tol: float) -> PackedByteArray:
	var w := img.get_width()
	var h := img.get_height()
	var bg_mask := PackedByteArray()
	bg_mask.resize(w * h)
	var queue := PackedInt32Array()
	# Seed flood-fill from all 4 borders
	for x in w:
		if _color_dist(img.get_pixel(x, 0), bg) <= tol:
			bg_mask[x] = 1
			queue.append(x)
		var bot := (h - 1) * w + x
		if _color_dist(img.get_pixel(x, h - 1), bg) <= tol:
			bg_mask[bot] = 1
			queue.append(bot)
	for y in range(1, h - 1):
		var left := y * w
		if _color_dist(img.get_pixel(0, y), bg) <= tol:
			bg_mask[left] = 1
			queue.append(left)
		var right := y * w + (w - 1)
		if _color_dist(img.get_pixel(w - 1, y), bg) <= tol:
			bg_mask[right] = 1
			queue.append(right)

	var head := 0
	while head < queue.size():
		var idx := queue[head]
		head += 1
		var x := idx % w
		var y := idx / w
		if x > 0:
			var n := idx - 1
			if bg_mask[n] == 0 and _color_dist(img.get_pixel(x - 1, y), bg) <= tol:
				bg_mask[n] = 1
				queue.append(n)
		if x + 1 < w:
			var n := idx + 1
			if bg_mask[n] == 0 and _color_dist(img.get_pixel(x + 1, y), bg) <= tol:
				bg_mask[n] = 1
				queue.append(n)
		if y > 0:
			var n := idx - w
			if bg_mask[n] == 0 and _color_dist(img.get_pixel(x, y - 1), bg) <= tol:
				bg_mask[n] = 1
				queue.append(n)
		if y + 1 < h:
			var n := idx + w
			if bg_mask[n] == 0 and _color_dist(img.get_pixel(x, y + 1), bg) <= tol:
				bg_mask[n] = 1
				queue.append(n)
	return bg_mask


func _crop_from_mask(img: Image, bg_mask: PackedByteArray, region: Rect2i, comp_mask: PackedByteArray = PackedByteArray(), comp_id: int = 0) -> Image:
	var full_w := img.get_width()
	var min_x := region.end.x
	var min_y := region.end.y
	var max_x := region.position.x - 1
	var max_y := region.position.y - 1
	for y in range(region.position.y, region.end.y):
		for x in range(region.position.x, region.end.x):
			var idx := y * full_w + x
			if bg_mask[idx] != 0:
				continue
			if not comp_mask.is_empty() and comp_mask[idx] != comp_id:
				continue
			min_x = mini(min_x, x)
			min_y = mini(min_y, y)
			max_x = maxi(max_x, x)
			max_y = maxi(max_y, y)
	if max_x < min_x or max_y < min_y:
		return Image.create(1, 1, false, Image.FORMAT_RGBA8)

	var cw := max_x - min_x + 1
	var ch := max_y - min_y + 1
	var out := Image.create(cw, ch, false, Image.FORMAT_RGBA8)
	for y in ch:
		for x in cw:
			var idx := (min_y + y) * full_w + (min_x + x)
			if bg_mask[idx] != 0:
				continue
			if not comp_mask.is_empty() and comp_mask[idx] != comp_id:
				continue
			var c := img.get_pixel(min_x + x, min_y + y)
			c.a = 1.0
			out.set_pixel(x, y, c)
	return out


func _find_prop_rects(w: int, h: int, y_start: int, bg_mask: PackedByteArray) -> Array[Dictionary]:
	# Connected components on downsampled 4x4 grid to merge nearby pebbles/twigs cleanly
	var step := 4
	var gw := (w + step - 1) / step
	var gh := (h + step - 1) / step
	var gy0 := y_start / step
	var grid := PackedByteArray()
	grid.resize(gw * gh)
	for y in range(y_start, h):
		for x in w:
			if bg_mask[y * w + x] == 0:
				var gx := x / step
				var gy := y / step
				grid[gy * gw + gx] = 1
	# Dilate by 1 grid cell (4px) so detached pebbles near boulder/shack stay attached
	var dil := grid.duplicate()
	for gy in range(gy0, gh):
		for gx in gw:
			if grid[gy * gw + gx] == 1:
				for dy in range(-1, 2):
					for dx in range(-1, 2):
						var nx := gx + dx
						var ny := gy + dy
						if nx >= 0 and nx < gw and ny >= gy0 and ny < gh:
							dil[ny * gw + nx] = 1

	var visited := PackedByteArray()
	visited.resize(gw * gh)
	var comps: Array[Dictionary] = []
	for gy in range(gy0, gh):
		for gx in gw:
			var s_idx := gy * gw + gx
			if dil[s_idx] == 0 or visited[s_idx] != 0:
				continue
			var q := PackedInt32Array([s_idx])
			visited[s_idx] = 1
			var head := 0
			var min_gx := gx
			var max_gx := gx
			var min_gy := gy
			var max_gy := gy
			var count := 0
			while head < q.size():
				var ci := q[head]
				head += 1
				var cx := ci % gw
				var cy := ci / gw
				count += 1
				min_gx = mini(min_gx, cx)
				max_gx = maxi(max_gx, cx)
				min_gy = mini(min_gy, cy)
				max_gy = maxi(max_gy, cy)
				for dy in range(-1, 2):
					for dx in range(-1, 2):
						var nx := cx + dx
						var ny := cy + dy
						if nx >= 0 and nx < gw and ny >= gy0 and ny < gh:
							var ni := ny * gw + nx
							if dil[ni] == 1 and visited[ni] == 0:
								visited[ni] = 1
								q.append(ni)
			if count < 40:
				continue
			var rect := Rect2i(
				maxi(0, min_gx * step),
				maxi(y_start, min_gy * step),
				mini(w, (max_gx + 1) * step) - maxi(0, min_gx * step),
				mini(h, (max_gy + 1) * step) - maxi(y_start, min_gy * step)
			)
			comps.append({
				"rect": rect,
				"cx": rect.position.x + rect.size.x / 2,
				"cy": rect.position.y + rect.size.y / 2,
			})
	return comps


func _classify_prop_name(comp: Dictionary, w: int, h: int) -> String:
	var cx: int = comp["cx"]
	var cy: int = comp["cy"]
	var rx := float(cx) / float(w)
	var ry := float(cy) / float(h)
	if rx < 0.22:
		return "prop_evergreen_tree.png"
	if rx > 0.72:
		return "prop_wooden_shack.png"
	if ry < 0.65:
		return "prop_boulder.png" if rx < 0.43 else "prop_berry_bush.png"
	return "prop_wooden_fence.png" if rx < 0.48 else "prop_stone_wall.png"


func _init() -> void:
	var sheet := Image.load_from_file(SHEET_PATH)
	if sheet == null or sheet.is_empty():
		printerr("Failed to load sheet: ", SHEET_PATH)
		quit(1)
		return
	var w := sheet.get_width()
	var h := sheet.get_height()
	var bg := sheet.get_pixel(4, 4)
	var bg_mask := _build_bg_mask(sheet, bg, 0.085)

	var turfs_dir := ProjectSettings.globalize_path(OUT_ROOT + "/turf")
	var props_dir := ProjectSettings.globalize_path(OUT_ROOT + "/props")
	DirAccess.make_dir_recursive_absolute(turfs_dir)
	DirAccess.make_dir_recursive_absolute(props_dir)

	var turf_names: Array[String] = [
		"turf_grass.png",
		"turf_cobblestone.png",
		"turf_muddy_trail.png",
		"turf_cracked_stone.png",
		"turf_wood_planks.png",
	]
	var row_split_y := int(round(h * 0.365))
	var manifest := {
		"theme": "dst_classic",
		"source_sheet": SHEET_PATH,
		"turf": [],
		"props": [],
	}

	var col_w := float(w) / 5.0
	for i in 5:
		var x0 := int(round(i * col_w))
		var x1 := int(round((i + 1) * col_w))
		var tile := _crop_from_mask(sheet, bg_mask, Rect2i(x0, 0, x1 - x0, row_split_y))
		var out_path: String = turfs_dir + "/" + turf_names[i]
		tile.save_png(out_path)
		(manifest["turf"] as Array).append({"file": "turf/" + turf_names[i], "size": [tile.get_width(), tile.get_height()]})
		print("SAVED ", OUT_ROOT, "/turf/", turf_names[i], " ", tile.get_size())

	var comps := _find_prop_rects(w, h, row_split_y, bg_mask)
	for comp: Dictionary in comps:
		var pname := _classify_prop_name(comp, w, h)
		var prop_img := _crop_from_mask(sheet, bg_mask, comp["rect"] as Rect2i)
		var out_path: String = props_dir + "/" + pname
		prop_img.save_png(out_path)
		(manifest["props"] as Array).append({"file": "props/" + pname, "size": [prop_img.get_width(), prop_img.get_height()]})
		print("SAVED ", OUT_ROOT, "/props/", pname, " ", prop_img.get_size())

	var mf := FileAccess.open(ProjectSettings.globalize_path(OUT_ROOT + "/tileset_manifest.json"), FileAccess.WRITE)
	mf.store_string(JSON.stringify(manifest, "\t"))
	mf.close()
	print("DONE: ", comps.size(), " props + 5 turfs")
	quit(0)
