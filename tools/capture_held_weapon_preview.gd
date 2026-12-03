extends SceneTree

const VehicleRenderer = preload("res://src/world/render/world_vehicle_renderer.gd")

class _HeldPreview extends Node2D:
	var zoom_level: float = 2.0
	var elapsed: float = 0.25
	var camera_rotation: int = 0
	var is_walking: bool = true
	var facing_dir: Vector2 = Vector2(1.0, 0.2)
	var font: Font = ThemeDB.fallback_font
	var player_textures: Dictionary = {}
	var vehicle_textures: Dictionary = {}
	var colonists: Array[ColonistPawn] = []
	var pawn: ColonistPawn = null

	func _rotate_local(v: Vector2) -> Vector2:
		return v

	func _screen_pos(pos: WorldPosition) -> Vector2:
		return Vector2(float(pos.east_mm) * 0.1, float(pos.north_mm) * 0.1)

	func _draw() -> void:
		for cp in colonists:
			VehicleRenderer.draw_iso_colonist(self, cp)

func _initialize() -> void:
	var vp := SubViewport.new()
	vp.size = Vector2i(420, 200)
	vp.transparent_bg = false
	vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(vp)

	var node := _HeldPreview.new()
	var tex := ImageTexture.create_from_image(Image.load_from_file(ProjectSettings.globalize_path("res://assets/pixel/actors/chibi_leader_idle_south.png"))) if FileAccess.file_exists("res://assets/pixel/actors/chibi_leader_idle_south.png") else null

	var p1 := ColonistPawn.new()
	p1.display_name = "Spear"
	p1.skin_id = "human_1"
	p1.pos = WorldPosition.new("vietnam", 1100, 1400, 0)
	p1.facing = Vector2(1.0, 0.2)
	p1.equip_item("weapon", "spear")
	p1.is_selected = true

	var p2 := ColonistPawn.new()
	p2.display_name = "Rifle"
	p2.skin_id = "human_1"
	p2.pos = WorldPosition.new("vietnam", 2800, 1400, 0)
	p2.facing = Vector2(1.0, 0.2)
	p2.equip_item("weapon", "rifle")
	p2.is_selected = true

	node.colonists.assign([p1, p2])
	node.pawn = p1
	vp.add_child(node)
	await process_frame
	await process_frame

	var img := vp.get_texture().get_image()
	img.save_png("res://previews/held_weapon_preview.png")
	print("SAVED held_weapon_preview.png")
	quit(0)
