extends SceneTree

const HotbarScript = preload("res://src/colony/ui/player_hotbar_hud.gd")

func _initialize() -> void:
	var vp := SubViewport.new()
	vp.size = Vector2i(1280, 220)
	vp.transparent_bg = true
	vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(vp)

	var host := Node2D.new()
	var sim_stub := RefCounted.new()
	vp.add_child(host)

	var hud = HotbarScript.new()
	vp.add_child(hud)
	hud.setup(host)
	await process_frame

	# Manually populate stacks for preview
	hud._stacks.assign([
		{"id": "apple", "count": 4},
		{"id": "water", "count": 2},
		{"id": "bandage", "count": 3},
		{"id": "scrap", "count": 12},
		{"id": "medkit", "count": 1},
		{"id": "pistol", "count": 1},
		{"id": "ammo", "count": 18},
		{"id": "diamond", "count": 2},
	])
	hud._selected_slot = 2
	hud._canvas.position = Vector2((1280.0 - hud._canvas.size.x) * 0.5, 40.0)
	hud._canvas.queue_redraw()
	await process_frame
	await process_frame

	var img := vp.get_texture().get_image()
	var out := "res://previews/hotbar_preview.png"
	var err := img.save_png(out)
	print("SAVED ", out, " err=", err)
	quit(0)
