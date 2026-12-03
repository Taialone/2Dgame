class_name PlayerHotbarHud
extends CanvasLayer
## Minecraft-style 10-slot bottom hotbar synced with sim.player_inventory.
## Supports stacking, click/key selection (1..9, 0), and using/equipping items.

const BASE_W := 978.0
const BASE_H := 116.0
const SLOT_CENTERS_X: Array[float] = [72.0, 165.0, 258.0, 350.0, 442.0, 534.0, 626.0, 719.0, 811.0, 904.0]
const SLOT_FRAME_W := 90.0
const SLOT_POCKET_W := 74.0

const C_TEXT := Color("#ece6d8")
const C_AMBER := Color("#e0a938")
const C_MUTED := Color("#9c988b")

var _map: Node2D = null
var _selected_slot: int = 0
var _hover_slot: int = -1
var _ui_scale: float = 0.66
var _last_inv_sig: String = ""
var _stacks: Array[Dictionary] = [] # [{id, count}]
var _slot_pop: Array[float] = []

var _tex_bar: Texture2D = null
var _tex_active: Texture2D = null
var _item_textures: Dictionary = {}
var _canvas: _HotbarCanvas = null


class _HotbarCanvas extends Control:
	var owner_hud: PlayerHotbarHud = null

	func _draw() -> void:
		if owner_hud != null:
			owner_hud._draw_hotbar(self)

	func _gui_input(event: InputEvent) -> void:
		if owner_hud != null:
			owner_hud._handle_input(event)


func _load_png(res_path: String) -> Texture2D:
	if ResourceLoader.exists(res_path):
		var res := ResourceLoader.load(res_path)
		if res is Texture2D:
			return res
	var img := Image.load_from_file(ProjectSettings.globalize_path(res_path))
	if img != null and not img.is_empty():
		return ImageTexture.create_from_image(img)
	return null


func _ensure_textures() -> void:
	if _tex_bar == null:
		_tex_bar = _load_png("res://assets/ui/hotbar_10_bg.png")
	if _tex_active == null:
		_tex_active = _load_png("res://assets/ui/hotbar_slot_active.png")
	if _item_textures.is_empty():
		for icon_id: String in [
			"apple", "water", "bandage", "medkit", "scrap", "gem", "diamond",
			"canned_food", "wood", "antibiotic", "components", "fuel",
			"meal", "cloth", "ammo", "spear", "machete", "bow",
			"pistol", "shotgun", "rifle", "cloth_vest", "bite_guard", "tactical_armor",
			"backpack", "toolkit", "binoculars", "area_map", "gold_watch", "gold_bar",
		]:
			var tex := _load_png("res://assets/ui/items/%s.png" % icon_id)
			if tex != null:
				_item_textures[icon_id] = tex


func setup(map_node: Node2D) -> void:
	_map = map_node
	layer = 12
	_ensure_textures()
	_slot_pop.resize(10)
	_slot_pop.fill(0.0)

	_canvas = _HotbarCanvas.new()
	_canvas.owner_hud = self
	_canvas.mouse_filter = Control.MOUSE_FILTER_PASS
	add_child(_canvas)
	_layout()
	_sync_inventory(true)


func _layout() -> void:
	if _canvas == null:
		return
	var vp := Vector2(1920.0, 1080.0)
	if is_inside_tree() and get_viewport() != null:
		vp = get_viewport().get_visible_rect().size
	elif _map != null and _map.is_inside_tree():
		vp = _map.get_viewport_rect().size
	_ui_scale = clampf((vp.x * 0.38) / BASE_W, 0.50, 0.78)
	var w := BASE_W * _ui_scale
	var h := BASE_H * _ui_scale
	_canvas.size = Vector2(w, h + 22.0)
	_canvas.position = Vector2((vp.x - w) * 0.5, vp.y - h - 54.0)


func _process(delta: float) -> void:
	if _map == null or _canvas == null:
		return
	var hide_bar := false
	if "start_menu" in _map and _map.start_menu != null and _map.start_menu.is_open():
		hide_bar = true
	visible = not hide_bar
	if not visible:
		return
	_layout()
	_sync_inventory(false)
	var dirty := false
	for i in range(10):
		if _slot_pop[i] > 0.0:
			_slot_pop[i] = maxf(0.0, _slot_pop[i] - delta * 4.5)
			dirty = true
	if dirty:
		_canvas.queue_redraw()


func _sync_inventory(force: bool) -> void:
	if _map == null or not ("sim" in _map) or _map.sim == null:
		return
	var inv: Array = _map.sim.player_inventory
	var sig := "|".join(PackedStringArray(inv))
	if not force and sig == _last_inv_sig:
		return
	var prev_counts := {}
	for st: Dictionary in _stacks:
		prev_counts[String(st["id"])] = int(st["count"])
	_last_inv_sig = sig

	var order: Array[String] = []
	var counts: Dictionary = {}
	for raw: Variant in inv:
		var id := String(raw)
		if id == "":
			continue
		if not counts.has(id):
			order.append(id)
			counts[id] = 0
		counts[id] = int(counts[id]) + 1

	_stacks.clear()
	for i in range(mini(10, order.size())):
		var id := order[i]
		var cnt := int(counts[id])
		_stacks.append({"id": id, "count": cnt})
		if not force and cnt > int(prev_counts.get(id, 0)):
			_slot_pop[i] = 1.0
	_canvas.queue_redraw()


func _unhandled_input(event: InputEvent) -> void:
	if not visible or _map == null:
		return
	if _map.has_method("is_modal_ui_open") and _map.is_modal_ui_open():
		return
	if _map.commander_mode:
		return
	if event is InputEventKey and event.pressed and not event.echo:
		var kev := event as InputEventKey
		var idx := -1
		if kev.keycode >= KEY_1 and kev.keycode <= KEY_9:
			idx = int(kev.keycode) - int(KEY_1)
		elif kev.keycode == KEY_0:
			idx = 9
		if idx >= 0:
			select_slot(idx)
			get_viewport().set_input_as_handled()
		elif kev.keycode == KEY_U:
			use_selected_slot()
			get_viewport().set_input_as_handled()


func select_slot(idx: int) -> void:
	_selected_slot = clampi(idx, 0, 9)
	_slot_pop[_selected_slot] = 0.7
	if _map != null:
		var pawn: ColonistPawn = _map.get_direct_controlled_pawn() if _map.has_method("get_direct_controlled_pawn") else (_map.pawn if "pawn" in _map else null)
		if _selected_slot < _stacks.size():
			var it := _stacks[_selected_slot]
			var item_id := String(it["id"]).to_lower()
			var eq_slot := ColonyEquipment.get_slot_for_item(item_id)
			if pawn != null and not pawn.downed:
				if eq_slot == "weapon":
					pawn.equip_item("weapon", item_id)
					_map.last_event_msg = "%s holding %s" % [pawn.display_name, item_id.capitalize()]
				else:
					pawn.equip_item("weapon", "")
					_map.last_event_msg = "Selected [%d]: %s ×%d ([U] Use/Equip)" % [(_selected_slot + 1) % 10, item_id.capitalize(), int(it["count"])]
		elif pawn != null and not pawn.downed:
			pawn.equip_item("weapon", "")
		_map.queue_redraw()
	_canvas.queue_redraw()


func _handle_input(event: InputEvent) -> void:
	if event is InputEventMouseMotion:
		var mpos := (event as InputEventMouseMotion).position
		_hover_slot = _hit_test(mpos)
		_canvas.queue_redraw()
	elif event is InputEventMouseButton and event.pressed:
		var mb := event as InputEventMouseButton
		var idx := _hit_test(mb.position)
		if idx < 0:
			return
		if mb.button_index == MOUSE_BUTTON_LEFT:
			if idx == _selected_slot:
				use_selected_slot()
			else:
				select_slot(idx)
			get_viewport().set_input_as_handled()
		elif mb.button_index == MOUSE_BUTTON_RIGHT:
			_selected_slot = idx
			use_selected_slot()
			get_viewport().set_input_as_handled()


func use_selected_slot() -> void:
	if _map == null or _map.sim == null or _selected_slot >= _stacks.size():
		return
	var id := String(_stacks[_selected_slot]["id"])
	var pawn: ColonistPawn = _map.get_direct_controlled_pawn() if _map.has_method("get_direct_controlled_pawn") else _map.pawn
	if pawn == null or pawn.downed:
		return
	var low := id.to_lower()
	# 1. Equipment (Weapon / Armor / Utility)
	var eq_slot := ColonyEquipment.get_slot_for_item(low)
	if eq_slot != "":
		pawn.equip_item(eq_slot, low)
		_map.last_event_msg = "%s equipped %s" % [pawn.display_name, id.capitalize()]
		_map.queue_redraw()
		_canvas.queue_redraw()
		return
	# 2. Consumables (Food / Water / Medical)
	if low in ["apple", "food", "canned_food", "meal", "water", "bandage", "medkit", "antibiotic"]:
		_consume_one(id)
		if low in ["bandage", "medkit", "antibiotic"]:
			var heal := 45 if low == "medkit" else (30 if low == "antibiotic" else 20)
			pawn.hp = mini(pawn.max_hp, pawn.hp + heal)
			_map.last_event_msg = "%s used %s (+%d HP)" % [pawn.display_name, id.capitalize(), heal]
		else:
			var feed := 38.0 if low == "meal" else 22.0
			pawn.needs.hunger = minf(100.0, pawn.needs.hunger + feed)
			pawn.needs.mood = minf(100.0, pawn.needs.mood + 6.0)
			_map.last_event_msg = "%s consumed %s (+%.0f Food)" % [pawn.display_name, id.capitalize(), feed]
		_sync_inventory(true)


func _consume_one(id: String) -> void:
	var idx: int = _map.sim.player_inventory.find(id)
	if idx >= 0:
		_map.sim.player_inventory.remove_at(idx)


func _slot_center(idx: int) -> Vector2:
	return Vector2(SLOT_CENTERS_X[idx] * _ui_scale, (BASE_H * 0.5) * _ui_scale)


func _slot_rect(idx: int) -> Rect2:
	var half := (SLOT_POCKET_W * 0.5) * _ui_scale
	var ctr := _slot_center(idx)
	return Rect2(ctr - Vector2(half, half), Vector2(half * 2.0, half * 2.0))


func _hit_test(mpos: Vector2) -> int:
	for i in range(10):
		if _slot_rect(i).grow(5.0 * _ui_scale).has_point(mpos):
			return i
	return -1


func _resolve_icon(item_id: String) -> Texture2D:
	var low := item_id.to_lower()
	if _item_textures.has(low):
		return _item_textures[low]
	if "food" in low and _item_textures.has("apple"):
		return _item_textures["apple"]
	if "band" in low and _item_textures.has("bandage"):
		return _item_textures["bandage"]
	if "medkit" in low and _item_textures.has("medkit"):
		return _item_textures["medkit"]
	return null


func _draw_hotbar(c: Control) -> void:
	_ensure_textures()
	var sx := _ui_scale
	var font := ThemeDB.fallback_font
	var bar_rect := Rect2(Vector2.ZERO, Vector2(BASE_W * sx, BASE_H * sx))
	if _tex_bar != null:
		c.draw_texture_rect(_tex_bar, bar_rect, false)

	# Selected amber frame overlay
	if _tex_active != null:
		var half_f := (SLOT_FRAME_W * 0.5) * sx
		var ctr := _slot_center(_selected_slot)
		c.draw_texture_rect(_tex_active, Rect2(ctr - Vector2(half_f, half_f), Vector2(half_f * 2.0, half_f * 2.0)), false)

	for i in range(10):
		var rect := _slot_rect(i)
		if _slot_pop[i] > 0.0:
			rect = rect.grow(sin(_slot_pop[i] * PI) * 4.0 * sx)
		if _hover_slot == i and i != _selected_slot:
			c.draw_rect(rect, Color(1.0, 1.0, 1.0, 0.08), true)

		# Key number (1..9, 0)
		var key_lbl := str((i + 1) % 10)
		c.draw_string(font, rect.position + Vector2(4.0 * sx, 13.0 * sx), key_lbl, HORIZONTAL_ALIGNMENT_LEFT, -1, maxi(9, int(round(11.0 * sx))), C_AMBER if i == _selected_slot else C_MUTED)

		if i < _stacks.size():
			var item_id := String(_stacks[i]["id"])
			var cnt := int(_stacks[i]["count"])
			var tex := _resolve_icon(item_id)
			if tex != null:
				var pad := rect.size.x * 0.14
				c.draw_texture_rect(tex, Rect2(rect.position + Vector2(pad, pad), rect.size - Vector2(pad * 2.0, pad * 2.0)), false)
			else:
				c.draw_string(font, rect.get_center() + Vector2(-10.0 * sx, 4.0 * sx), item_id.left(3).to_upper(), HORIZONTAL_ALIGNMENT_LEFT, -1, 11, C_TEXT)
			if cnt > 1:
				var cnt_txt := "×%d" % cnt
				c.draw_string(font, rect.end - Vector2(24.0 * sx, 4.0 * sx), cnt_txt, HORIZONTAL_ALIGNMENT_LEFT, -1, maxi(10, int(round(12.0 * sx))), C_TEXT)

	# Selected item name label below bar
	if _selected_slot < _stacks.size():
		var sel_id := String(_stacks[_selected_slot]["id"]).capitalize()
		c.draw_string(font, Vector2(0.0, BASE_H * sx + 16.0), "%s · [U] Dùng / Trang bị" % sel_id, HORIZONTAL_ALIGNMENT_CENTER, int(BASE_W * sx), 12, C_TEXT)
