extends SceneTree

const SRC_ROOT := "c:/Users/gkgam/Downloads/craftpix-net-905641-free-zombie-villager-chibi-character-sprites"
const DST_ROOT := "res://assets/pixel/actors/chibi_skins"
const OUT_SZ := 128

func _initialize() -> void:
	for vi in range(1, 4):
		var src_base := "%s/Zombie_Villager_%d/PNG/PNG Sequences" % [SRC_ROOT, vi]
		var dst_base := "%s/chibi_%d" % [DST_ROOT, vi]
		DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(dst_base))
		_export_seq(src_base + "/Idle", dst_base, "idle", 6)
		_export_seq(src_base + "/Walking", dst_base, "walk", 8)
		_export_seq(src_base + "/Slashing", dst_base, "slash", 6)
		print("IMPORTED zombie chibi_", vi)
	quit(0)

func _export_seq(src_dir: String, dst_dir: String, prefix: String, target_count: int) -> void:
	var da := DirAccess.open(src_dir)
	if da == null:
		push_error("Missing dir: " + src_dir)
		return
	var files: Array[String] = []
	da.list_dir_begin()
	while true:
		var fn := da.get_next()
		if fn == "":
			break
		if not da.current_is_dir() and fn.to_lower().ends_with(".png"):
			files.append(fn)
	da.list_dir_end()
	files.sort()
	if files.is_empty():
		return
	for i in target_count:
		var src_idx := mini(files.size() - 1, floori(float(i) * float(files.size()) / float(target_count)))
		var img := Image.load_from_file(src_dir + "/" + files[src_idx])
		if img == null:
			continue
		var used := img.get_used_rect()
		if used.size.x <= 0 or used.size.y <= 0:
			continue
		var crop := img.get_region(used)
		var scale_f := float(OUT_SZ - 12) / float(maxi(crop.get_width(), crop.get_height()))
		var nw := maxi(1, roundi(float(crop.get_width()) * scale_f))
		var nh := maxi(1, roundi(float(crop.get_height()) * scale_f))
		crop.resize(nw, nh, Image.INTERPOLATE_BILINEAR)
		var out := Image.create(OUT_SZ, OUT_SZ, false, Image.FORMAT_RGBA8)
		out.fill(Color(0, 0, 0, 0))
		var ox := (OUT_SZ - nw) / 2
		var oy := OUT_SZ - 6 - nh
		out.blit_rect(crop, Rect2i(0, 0, nw, nh), Vector2i(ox, oy))
		out.save_png("%s/%s_%d.png" % [dst_dir, prefix, i])
