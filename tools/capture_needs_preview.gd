extends SceneTree

const NeedsRenderer = preload("res://scripts/ui/needs_panel_renderer.gd")

class _NeedsPreviewCanvas extends Control:
	func _draw() -> void:
		var p := ColonistPawn.new()
		p.display_name = "Leader"
		p.role_title = "Leader"
		p.is_leader = true
		p.hp = 100
		p.max_hp = 100
		p.hunger = 68.0
		p.rest = 74.0
		p.morale = 88.0
		p.traits = ["optimist", "compassionate"]
		p.mood_reasons = [{"delta": 8, "label": "Optimist"}, {"delta": 2, "label": "Compassionate"}]
		NeedsRenderer.draw_needs_panel(
			self, ThemeDB.fallback_font, p, "Day 2 · 00:36 (Night)", 235.0,
			"Empty hands (0/25)", Color("97aaa4"), "Bag: Empty (100/type)", false,
			"Eq: Unarmed/None/None", "Optimist, Compassionate"
		)

func _initialize() -> void:
	var vp := SubViewport.new()
	vp.size = Vector2i(360, 680)
	vp.transparent_bg = true
	vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(vp)

	var c := _NeedsPreviewCanvas.new()
	c.size = Vector2(360, 680)
	c.position = Vector2(0, -180)
	vp.add_child(c)
	await process_frame
	await process_frame

	var img := vp.get_texture().get_image()
	var err := img.save_png("res://previews/needs_panel_preview.png")
	print("SAVED res://previews/needs_panel_preview.png err=", err)
	quit(0)
