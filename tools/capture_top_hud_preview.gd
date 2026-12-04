extends SceneTree

const NeedsPanelRenderer = preload("res://scripts/ui/needs_panel_renderer.gd")

class _TopHudPreview extends Control:
	func _draw() -> void:
		var hud := ColonyHud.new()
		var ledger := {
			"stockpile": {"wood": 25, "scrap": 15, "food": 12, "components": 4, "fuel": 6, "medkit": 3, "ammo": 18, "cloth": 9},
			"used": 92,
			"capacity": 200,
		}
		hud.draw_resource_ledger(self, ThemeDB.fallback_font, ledger, 4, null)
		NeedsPanelRenderer.draw_world_telemetry_frame(self, Rect2(14, 68, 628, 114))
		var lines := [
			"GLOBAL 1:1 · ISOMETRIC · Roof: AUTO · OUTDOOR",
			"Zombies nearby: 34 | Pos: (-102076m, 1157837m)",
			"GPS: Hà Nội (21.028419, 105.854089) | Cam: 21.028385, 105.854126",
		]
		var row_icons := ["roof_indoor", "zombie_count", "gps_pin"]
		for i in lines.size():
			var ry := 102.0 + float(i) * 24.0
			var r_ic := NeedsPanelRenderer.get_hud_icon(row_icons[i])
			if r_ic != null:
				draw_texture_rect(r_ic, Rect2(36.0, ry - 14.0, 18.0, 18.0), false)
			draw_string(ThemeDB.fallback_font, Vector2(60.0, ry), lines[i], HORIZONTAL_ALIGNMENT_LEFT, 558, 12, Color("8bd48b") if i == 2 else (Color("e0dfca") if i == 1 else Color("d8ae62")))

func _initialize() -> void:
	var vp := SubViewport.new()
	vp.size = Vector2i(660, 236)
	vp.transparent_bg = true
	vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(vp)

	var c := _TopHudPreview.new()
	c.size = Vector2(660, 236)
	vp.add_child(c)
	await process_frame
	await process_frame

	var img := vp.get_texture().get_image()
	img.save_png("res://previews/top_hud_preview.png")
	print("SAVED top_hud_preview.png")
	quit(0)
