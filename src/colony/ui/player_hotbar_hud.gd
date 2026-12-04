class_name PlayerHotbarHud
extends CanvasLayer
## Minecraft-style 10-slot bottom hotbar synced with sim.player_inventory.
## Supports stacking, click/key selection (1..9, 0), and using/equipping items.

const BackpackPanelRenderer = preload("res://src/colony/ui/backpack_panel_renderer.gd")

const BASE_W := 978.0
const BASE_H := 116.0
const BAG_SLOT_W := 100.0
const BAG_GAP := 14.0
const BAR_OFFSET_X := 114.0
const SLOT_CENTERS_X: Array[float] = [72.0, 165.0, 258.0, 350.0, 442.0, 534.0, 626.0, 719.0, 811.0, 904.0]
const SLOT_FRAME_W := 90.0
const SLOT_POCKET_W := 74.0

const C_TEXT := Color("#ece6d8")
const C_AMBER := Color("#e0a938")
const C_MUTED := Color("#9c988b")

var _map: Node2D = null
var _selected_slot: int = 0
var _hover_slot: int = -1
var _hover_bag_btn: bool = false
var _backpack_open: bool = false
var _bag_hover_slot: int = -1
var _ui_scale: float = 0.66
var _last_inv_sig: String = ""
var _stacks: Array[Dictionary] = [] # 10 slots for hotbar ({} if empty)
var _all_stacks: Array[Dictionary] = [] # 20 slots for backpack ({} if empty)
var _slot_order: Array[String] = [] # 30 slots: 0..9 hotbar, 10..29 backpack
var _slot_pop: Array[float] = []
var _drag_start_slot: int = -1
var _drag_active: bool = false
var _drag_press_pos: Vector2 = Vector2.ZERO
var _drag_mouse_pos: Vector2 = Vector2.ZERO

var _tex_bar: Texture2D = null
var _tex_active: Texture2D = null
var _tex_backpack_panel: Texture2D = null
var _item_textures: Dictionary = {}
var _canvas: _HotbarCanvas = null
var _bag_canvas: _BackpackCanvas = null
var _drag_canvas: _DragOverlayCanvas = null


class _DragOverlayCanvas extends Control:
	var owner_hud: PlayerHotbarHud = null

	func _draw() -> void:
		if owner_hud != null:
			owner_hud._draw_drag_ghost(self)


class _HotbarCanvas extends Control:
	var owner_hud: PlayerHotbarHud = null

	func _draw() -> void:
		if owner_hud != null:
			owner_hud._draw_hotbar(self)

	func _gui_input(event: InputEvent) -> void:
		if owner_hud != null:
			owner_hud._handle_input(event)


class _BackpackCanvas extends Control:
	var owner_hud: PlayerHotbarHud = null

	func _draw() -> void:
		if owner_hud != null:
			owner_hud._draw_backpack(self)

	func _gui_input(event: InputEvent) -> void:
		if owner_hud != null:
			owner_hud._handle_backpack_input(event)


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
	if _tex_backpack_panel == null:
		_tex_backpack_panel = _load_png("res://assets/ui/backpack_panel_bg.png")
	if _item_textures.is_empty():
		for icon_id: String in [
			"apple", "water", "bandage", "medkit", "scrap", "gem", "diamond",
			"canned_food", "wood", "antibiotic", "components", "fuel",
			"meal", "cloth", "ammo", "baseball_bat", "spear", "machete", "bow",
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

	_bag_canvas = _BackpackCanvas.new()
	_bag_canvas.owner_hud = self
	_bag_canvas.mouse_filter = Control.MOUSE_FILTER_STOP
	_bag_canvas.visible = false
	add_child(_bag_canvas)

	_drag_canvas = _DragOverlayCanvas.new()
	_drag_canvas.owner_hud = self
	_drag_canvas.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_drag_canvas.visible = false
	add_child(_drag_canvas)

	_slot_order.resize(30)
	_slot_order.fill("")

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
	var total_w := (BAR_OFFSET_X + BASE_W) * _ui_scale
	var h := BASE_H * _ui_scale
	_canvas.size = Vector2(total_w, h + 22.0)
	_canvas.position = Vector2((vp.x - total_w) * 0.5, vp.y - h - 26.0)
	if _bag_canvas != null:
		var bw := clampf(vp.x * 0.56, 620.0, 880.0)
		var bh := bw / BackpackPanelRenderer.PANEL_ASPECT
		var max_bh := maxf(320.0, _canvas.position.y - 24.0)
		if bh > max_bh:
			bh = max_bh
			bw = bh * BackpackPanelRenderer.PANEL_ASPECT
		_bag_canvas.size = Vector2(bw, bh)
		_bag_canvas.position = Vector2((vp.x - bw) * 0.5, maxf(16.0, (_canvas.position.y - bh) * 0.5))
		_bag_canvas.visible = _backpack_open
	if _drag_canvas != null:
		_drag_canvas.position = Vector2.ZERO
		_drag_canvas.size = vp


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
		if not st.is_empty():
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

	if _slot_order.size() != 30:
		_slot_order.resize(30)
		_slot_order.fill("")
	for i in range(30):
		var sid := _slot_order[i]
		if sid != "" and not counts.has(sid):
			_slot_order[i] = ""
	for id: String in order:
		if not _slot_order.has(id):
			for i in range(30):
				if _slot_order[i] == "":
					_slot_order[i] = id
					break

	_rebuild_stacks_from_counts(counts, prev_counts, force)


func _rebuild_stacks_from_counts(counts: Dictionary, prev_counts: Dictionary = {}, force: bool = true) -> void:
	_stacks.clear()
	_all_stacks.clear()
	_stacks.resize(10)
	_all_stacks.resize(20)
	for i in range(10):
		var id := _slot_order[i]
		if id != "" and counts.has(id):
			var cnt := int(counts[id])
			_stacks[i] = {"id": id, "count": cnt}
			if not force and cnt > int(prev_counts.get(id, 0)):
				_slot_pop[i] = 1.0
		else:
			_stacks[i] = {}
	for i in range(20):
		var id := _slot_order[10 + i]
		if id != "" and counts.has(id):
			_all_stacks[i] = {"id": id, "count": int(counts[id])}
		else:
			_all_stacks[i] = {}
	_canvas.queue_redraw()
	if _bag_canvas != null and _backpack_open:
		_bag_canvas.queue_redraw()


func _current_counts() -> Dictionary:
	var counts := {}
	if _map != null and "sim" in _map and _map.sim != null:
		for raw: Variant in _map.sim.player_inventory:
			var id := String(raw)
			if id != "":
				counts[id] = int(counts.get(id, 0)) + 1
	return counts


func _swap_slots(src_slot: int, dst_slot: int) -> void:
	if src_slot < 0 or src_slot >= 30 or dst_slot < 0 or dst_slot >= 30 or src_slot == dst_slot:
		return
	var tmp := _slot_order[src_slot]
	_slot_order[src_slot] = _slot_order[dst_slot]
	_slot_order[dst_slot] = tmp
	_rebuild_stacks_from_counts(_current_counts())
	if dst_slot < 10:
		select_slot(dst_slot)
	elif src_slot < 10 and src_slot == _selected_slot:
		select_slot(_selected_slot)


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
		elif kev.keycode == KEY_B:
			toggle_backpack()
			get_viewport().set_input_as_handled()
		elif kev.keycode == KEY_ESCAPE and _backpack_open:
			toggle_backpack(false)
			get_viewport().set_input_as_handled()


func toggle_backpack(force_state: Variant = null) -> void:
	_backpack_open = not _backpack_open if force_state == null else bool(force_state)
	_bag_hover_slot = -1
	if _bag_canvas != null:
		_bag_canvas.visible = _backpack_open
		if _backpack_open:
			_bag_canvas.queue_redraw()
	if _canvas != null:
		_canvas.queue_redraw()


func select_slot(idx: int) -> void:
	_selected_slot = clampi(idx, 0, 9)
	_slot_pop[_selected_slot] = 0.7
	if _map != null:
		var pawn: ColonistPawn = _map.get_direct_controlled_pawn() if _map.has_method("get_direct_controlled_pawn") else (_map.pawn if "pawn" in _map else null)
		if _selected_slot < _stacks.size() and not _stacks[_selected_slot].is_empty():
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


func _quick_move_slot(src_slot: int) -> void:
	if src_slot < 0 or src_slot >= 30 or _slot_order[src_slot] == "":
		return
	var start_dst := 10 if src_slot < 10 else 0
	var end_dst := 30 if src_slot < 10 else 10
	for dst in range(start_dst, end_dst):
		if _slot_order[dst] == "":
			_swap_slots(src_slot, dst)
			return


func _drop_hovered_item() -> bool:
	if _map == null or not ("sim" in _map) or _map.sim == null:
		return false
	var slot_idx := -1
	if _backpack_open and _bag_canvas != null:
		var bi := BackpackPanelRenderer.hit_test(_bag_canvas.size, _bag_canvas.get_local_mouse_position())
		if bi >= 0 and bi < _all_stacks.size() and not _all_stacks[bi].is_empty():
			slot_idx = 10 + bi
	if slot_idx < 0 and _canvas != null:
		var hi := _hit_test(_canvas.get_local_mouse_position())
		if hi >= 0 and hi < _stacks.size() and not _stacks[hi].is_empty():
			slot_idx = hi
	if slot_idx < 0 or _slot_order[slot_idx] == "":
		return false
	var id := _slot_order[slot_idx]
	var pawn: ColonistPawn = _map.get_direct_controlled_pawn() if _map.has_method("get_direct_controlled_pawn") else (_map.pawn if "pawn" in _map else null)
	if pawn == null:
		return false
	_consume_one(id)
	if pawn.equipped_weapon == id.to_lower() and int(_current_counts().get(id, 0)) <= 0:
		pawn.equip_item("weapon", "")
	_map.sim.spawn_ground_item(id, 1, pawn.get_tile_coords(), pawn.pos.floor_id)
	_map.last_event_msg = "%s dropped %s" % [pawn.display_name, id.capitalize()]
	_sync_inventory(true)
	_map.queue_redraw()
	return true


func _input(event: InputEvent) -> void:
	if not visible:
		return
	if event is InputEventKey and event.pressed and not event.echo:
		var kev := event as InputEventKey
		if kev.keycode == KEY_Q and _map != null and not _map.commander_mode:
			if not (_map.has_method("is_modal_ui_open") and _map.is_modal_ui_open()):
				if _drop_hovered_item():
					get_viewport().set_input_as_handled()
					return
	if _drag_start_slot < 0:
		return
	if event is InputEventMouseMotion:
		var mpos := (event as InputEventMouseMotion).position
		_drag_mouse_pos = mpos
		if not _drag_active and mpos.distance_to(_drag_press_pos) > 6.0:
			_drag_active = true
			if _drag_canvas != null:
				_drag_canvas.visible = true
		if _drag_active:
			if _canvas != null:
				_hover_slot = _hit_test(mpos - _canvas.position)
				_canvas.queue_redraw()
			if _backpack_open and _bag_canvas != null:
				_bag_hover_slot = BackpackPanelRenderer.hit_test(_bag_canvas.size, mpos - _bag_canvas.position)
				_bag_canvas.queue_redraw()
			if _drag_canvas != null:
				_drag_canvas.queue_redraw()
	elif event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_LEFT and not mb.pressed:
			var src := _drag_start_slot
			var was_drag := _drag_active
			_cancel_drag()
			if was_drag:
				var dst := _global_hit_slot(mb.position)
				if dst >= 0 and dst != src:
					_swap_slots(src, dst)
				get_viewport().set_input_as_handled()
			else:
				if src < 10:
					if src == _selected_slot:
						use_selected_slot()
					else:
						select_slot(src)
				else:
					var bi := src - 10
					if bi >= 0 and bi < _all_stacks.size() and not _all_stacks[bi].is_empty():
						use_item_by_id(String(_all_stacks[bi]["id"]))
				get_viewport().set_input_as_handled()


func _cancel_drag() -> void:
	_drag_start_slot = -1
	_drag_active = false
	if _drag_canvas != null:
		_drag_canvas.visible = false
		_drag_canvas.queue_redraw()


func _global_hit_slot(gpos: Vector2) -> int:
	if _backpack_open and _bag_canvas != null:
		var bi := BackpackPanelRenderer.hit_test(_bag_canvas.size, gpos - _bag_canvas.position)
		if bi >= 0:
			return 10 + bi
	if _canvas != null:
		var hi := _hit_test(gpos - _canvas.position)
		if hi >= 0:
			return hi
	return -1


func _handle_input(event: InputEvent) -> void:
	if event is InputEventMouseMotion:
		var mpos := (event as InputEventMouseMotion).position
		_hover_slot = _hit_test(mpos)
		_hover_bag_btn = _bag_btn_rect().has_point(mpos)
		_canvas.queue_redraw()
	elif event is InputEventMouseButton and event.pressed:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_LEFT and _bag_btn_rect().has_point(mb.position):
			toggle_backpack()
			get_viewport().set_input_as_handled()
			return
		var idx := _hit_test(mb.position)
		if idx < 0:
			return
		if mb.button_index == MOUSE_BUTTON_LEFT:
			if idx < _stacks.size() and not _stacks[idx].is_empty():
				if mb.shift_pressed:
					_quick_move_slot(idx)
				else:
					_drag_start_slot = idx
					_drag_active = false
					_drag_press_pos = _canvas.position + mb.position
					_drag_mouse_pos = _drag_press_pos
			else:
				select_slot(idx)
			get_viewport().set_input_as_handled()
		elif mb.button_index == MOUSE_BUTTON_RIGHT:
			_selected_slot = idx
			use_selected_slot()
			get_viewport().set_input_as_handled()


func _handle_backpack_input(event: InputEvent) -> void:
	if not _backpack_open or _bag_canvas == null:
		return
	if event is InputEventMouseMotion:
		var mpos := (event as InputEventMouseMotion).position
		_bag_hover_slot = BackpackPanelRenderer.hit_test(_bag_canvas.size, mpos)
		_bag_canvas.queue_redraw()
	elif event is InputEventMouseButton and event.pressed:
		var mb := event as InputEventMouseButton
		var idx := BackpackPanelRenderer.hit_test(_bag_canvas.size, mb.position)
		if idx < 0:
			return
		if mb.button_index == MOUSE_BUTTON_LEFT:
			if idx < _all_stacks.size() and not _all_stacks[idx].is_empty():
				if mb.shift_pressed:
					_quick_move_slot(10 + idx)
				else:
					_drag_start_slot = 10 + idx
					_drag_active = false
					_drag_press_pos = _bag_canvas.position + mb.position
					_drag_mouse_pos = _drag_press_pos
			get_viewport().set_input_as_handled()
		elif mb.button_index == MOUSE_BUTTON_RIGHT:
			if idx < _all_stacks.size() and not _all_stacks[idx].is_empty():
				use_item_by_id(String(_all_stacks[idx]["id"]))
			get_viewport().set_input_as_handled()


func use_selected_slot() -> void:
	if _selected_slot >= _stacks.size() or _stacks[_selected_slot].is_empty():
		return
	use_item_by_id(String(_stacks[_selected_slot]["id"]))


func use_item_by_id(id: String) -> void:
	if _map == null or _map.sim == null or id == "":
		return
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


func _bag_btn_rect() -> Rect2:
	var sx := _ui_scale
	var pad_y := ((BASE_H - BAG_SLOT_W) * 0.5) * sx
	return Rect2(Vector2(0.0, pad_y), Vector2(BAG_SLOT_W * sx, BAG_SLOT_W * sx))


func _slot_center(idx: int) -> Vector2:
	return Vector2((BAR_OFFSET_X + SLOT_CENTERS_X[idx]) * _ui_scale, (BASE_H * 0.5) * _ui_scale)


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


func _draw_backpack(c: Control) -> void:
	_ensure_textures()
	BackpackPanelRenderer.draw_panel(c, _tex_backpack_panel, _all_stacks, _bag_hover_slot, Callable(self, "_resolve_icon"))


func _draw_hotbar(c: Control) -> void:
	_ensure_textures()
	var sx := _ui_scale
	var font := ThemeDB.fallback_font

	# Separate Backpack slot on the left of the 10-slot hotbar
	var bag_r := _bag_btn_rect()
	# Solid dark pocket backing for left Backpack slot
	c.draw_rect(bag_r, Color(0.06, 0.08, 0.09, 0.96), true)
	c.draw_rect(bag_r, C_AMBER if (_backpack_open or _hover_bag_btn) else Color("#4b5946"), false, 2.0 * sx)
	var bag_tex := _resolve_icon("backpack")
	if bag_tex != null:
		var bpad := bag_r.size.x * 0.16
		c.draw_texture_rect(bag_tex, Rect2(bag_r.position + Vector2(bpad, bpad), bag_r.size - Vector2(bpad * 2.0, bpad * 2.0)), false)
	c.draw_string(font, bag_r.position + Vector2(6.0 * sx, 15.0 * sx), "B", HORIZONTAL_ALIGNMENT_LEFT, -1, maxi(9, int(round(12.0 * sx))), C_AMBER if _backpack_open else C_MUTED)
	var filled_bag := 0
	for bst: Dictionary in _all_stacks:
		if not bst.is_empty():
			filled_bag += 1
	var bag_cnt_txt := "%d/20" % mini(20, filled_bag)
	c.draw_string(font, bag_r.end - Vector2(30.0 * sx, 5.0 * sx), bag_cnt_txt, HORIZONTAL_ALIGNMENT_LEFT, -1, maxi(8, int(round(10.0 * sx))), C_TEXT)

	var bar_rect := Rect2(Vector2(BAR_OFFSET_X * sx, 0.0), Vector2(BASE_W * sx, BASE_H * sx))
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

		if i < _stacks.size() and not _stacks[i].is_empty():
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
	if _selected_slot < _stacks.size() and not _stacks[_selected_slot].is_empty():
		var sel_id := String(_stacks[_selected_slot]["id"]).capitalize()
		c.draw_string(font, Vector2(BAR_OFFSET_X * sx, BASE_H * sx + 16.0), "%s · [U] Dùng / Trang bị · [B] Balo" % sel_id, HORIZONTAL_ALIGNMENT_CENTER, int(BASE_W * sx), 12, C_TEXT)


func _draw_drag_ghost(c: Control) -> void:
	if not _drag_active or _drag_start_slot < 0 or _drag_start_slot >= 30:
		return
	var id := _slot_order[_drag_start_slot]
	if id == "":
		return
	var side := 46.0 * _ui_scale / 0.66
	var r := Rect2(_drag_mouse_pos - Vector2(side * 0.5, side * 0.5), Vector2(side, side))
	c.draw_rect(r.grow(3.0), Color(0.08, 0.10, 0.12, 0.80), true)
	c.draw_rect(r.grow(3.0), C_AMBER, false, 1.5)
	var tex := _resolve_icon(id)
	if tex != null:
		c.draw_texture_rect(tex, r, false, Color(1, 1, 1, 0.92))
