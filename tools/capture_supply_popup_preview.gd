extends SceneTree

const PopupScript = preload("res://src/colony/ui/supply_crate_popup.gd")

func _initialize() -> void:
	var host := Node2D.new()
	var vp := SubViewport.new()
	vp.size = Vector2i(1280, 820)
	vp.transparent_bg = true
	vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	vp.add_child(host)
	root.add_child(vp)

	var popup = PopupScript.new()
	popup.setup(host)
	host.add_child(popup)
	await process_frame

	var ent := {
		"entity_id": "preview_sm_fridge_01",
		"kind": "furniture",
		"prop_id": "sm_fridge",
		"items": ["apple", "water", "bandage", "scrap", "medkit", "gem", "diamond"],
	}
	popup.open_for(host, null, ent)
	# Advance ~40s of virtual ticks so all 30 items finish scanning and reveal
	for i in range(2400):
		popup._process(1.0 / 60.0)
	await process_frame
	await process_frame

	var img := vp.get_texture().get_image()
	var out := "res://previews/supply_crate_popup_preview.png"
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("res://previews"))
	var err := img.save_png(out)
	print("SAVED ", out, " err=", err)
	quit(0)
