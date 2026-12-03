class_name SupplyCratePopup
extends CanvasLayer
## Animated tactical 4x4 / 5x6 supply crate & container scavenging popup.
## Uses the high-resolution hand-inked V3 field case artwork with live 60 FPS animations.

enum SlotState { SEALED, SCANNING, REVEALED_EMPTY, REVEALED_ITEM, TAKEN }

var _tex_frame: Texture2D = null
var _tex_slot_empty: Texture2D = null
var _tex_slot_sealed: Texture2D = null
var _item_textures: Dictionary = {}

const BASE_W := 1059.0
const BASE_H := 791.0
const FOOTER_H := 50.0
const TEST_SHOW_ALL_ITEMS := true
const TEST_ALL_ITEMS: Array[String] = [
	"apple", "water", "wood", "canned_food", "cloth", "spear", "cloth_vest",
	"bandage", "meal", "machete", "bow",
	"scrap", "antibiotic", "components", "pistol", "bite_guard", "backpack", "toolkit", "binoculars",
	"medkit", "fuel", "ammo", "shotgun", "area_map", "gold_watch",
	"gem", "diamond", "rifle", "tactical_armor", "gold_bar",
]

const C_INK := Color("#121312")
const C_AMBER := Color("#e0a938")
const C_BRASS := Color("#c89b3c")
const C_RUST := Color("#7a3f26")
const C_OLIVE := Color("#46523e")
const C_TEXT := Color("#e8e0cf")
const C_TEXT_MUTED := Color("#9c988b")

var _map: Node2D = null
var _pawn: ColonistPawn = null
var _ent: Dictionary = {}
var _entity_id: String = ""
var _container_title: String = "SUPPLY CRATE"

var _cols: int = 4
var _rows: int = 4
var _ui_scale: float = 0.9

var _slots: Array[Dictionary] = []
var _scan_queue: Array[int] = []
var _active_slot: int = -1
var _scan_timer: float = 0.0
var _scan_duration: float = 0.45
var _total_scan_time: float = 1.0
var _elapsed_scan_time: float = 0.0
var _radar_angle: float = 0.0
var _open_anim: float = 0.0
var _is_open: bool = false
var _hover_slot: int = -1
var _hover_take_all: bool = false
var _hover_close: bool = false

var _backdrop: Control = null
var _panel: _CrateCanvas = null


class _CrateCanvas extends Control:
	var owner_popup: SupplyCratePopup = null

	func _draw() -> void:
		if owner_popup != null:
			owner_popup._draw_crate(self)

	func _gui_input(event: InputEvent) -> void:
		if owner_popup != null:
			owner_popup._handle_canvas_input(event, self)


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
	if _tex_frame == null:
		_tex_frame = _load_png("res://assets/ui/supply_crate_v3_frame.png")
	if _tex_slot_empty == null:
		_tex_slot_empty = _load_png("res://assets/ui/v3_slot_empty.png")
	if _tex_slot_sealed == null:
		_tex_slot_sealed = _load_png("res://assets/ui/v3_slot_sealed.png")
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
	_ensure_textures()
	_map = map_node
	layer = 25
	visible = false

	_backdrop = Control.new()
	_backdrop.set_anchors_preset(Control.PRESET_FULL_RECT)
	_backdrop.mouse_filter = Control.MOUSE_FILTER_STOP
	_backdrop.gui_input.connect(_on_backdrop_input)
	add_child(_backdrop)

	var dim := ColorRect.new()
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	dim.color = Color(0.02, 0.03, 0.03, 0.62)
	dim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_backdrop.add_child(dim)

	_panel = _CrateCanvas.new()
	_panel.owner_popup = self
	_panel.mouse_filter = Control.MOUSE_FILTER_STOP
	_backdrop.add_child(_panel)


func is_open() -> bool:
	return _is_open and visible


func open_for(map_node: Node2D, pawn: ColonistPawn, ent: Dictionary) -> void:
	if map_node == null or ent.is_empty():
		return
	_map = map_node
	_pawn = pawn
	_ent = ent
	_entity_id = String(ent.get("entity_id", ""))

	var prop_id := String(ent.get("prop_id", ent.get("kind", "crate")))
	_container_title = ContainerInspector.get_container_label(ent).to_upper()
	if prop_id in ["storage_crate", "shelf", "fridge", "counter", "workbench", "sm_fridge", "sm_shelf_food", "sm_shelf_supplies", "sm_crate_pallet", "sm_checkout"]:
		_cols = 5
		_rows = 6
	else:
		_cols = 4
		_rows = 4

	var raw_items: Array = TEST_ALL_ITEMS.duplicate() if TEST_SHOW_ALL_ITEMS else (ent.get("items", []) if (ent.has("items") and not (ent.get("items", []) as Array).is_empty()) else ent.get("default_items", []))
	_build_slots(raw_items)

	_is_open = true
	visible = true
	_open_anim = 0.0
	_radar_angle = 0.0
	_hover_slot = -1
	_hover_take_all = false
	_hover_close = false

	_layout_panel()
	_start_next_scan()
	_panel.queue_redraw()


func close_popup() -> void:
	if not _is_open:
		return
	_is_open = false
	visible = false
	_sync_entity_delta()


func _layout_panel() -> void:
	var vp := Vector2(1920.0, 1080.0)
	if is_inside_tree() and get_viewport() != null:
		vp = get_viewport().get_visible_rect().size
	elif _map != null and _map.is_inside_tree():
		vp = _map.get_viewport_rect().size
	_ui_scale = clampf(minf((vp.y - 90.0) / BASE_H, (vp.x - 120.0) / BASE_W), 0.55, 0.96)
	var total_w := BASE_W * _ui_scale
	var total_h := BASE_H * _ui_scale + FOOTER_H
	_panel.size = Vector2(total_w, total_h)
	_panel.position = (vp - _panel.size) * 0.5
	_panel.pivot_offset = _panel.size * 0.5


func _item_rarity(item_id: String) -> Dictionary:
	var low := item_id.to_lower()
	# Tier 5: Red (Precious / Legendary)
	if "diamond" in low or "gem" in low or "ruby" in low or "rifle" in low or "tactical_armor" in low or "gold_bar" in low:
		return {"tier": 5, "color": Color("#ff4d4d"), "time": 2.20}
	# Tier 4: Purple (Epic)
	if "medkit" in low or "ammo" in low or "area_map" in low or "elec" in low or "fuel" in low or "shotgun" in low or "gold_watch" in low:
		return {"tier": 4, "color": Color("#b968ff"), "time": 1.65}
	# Tier 3: Blue (Rare)
	if "scrap" in low or "metal" in low or "tool" in low or "component" in low or "antibiotic" in low or "pistol" in low or "bite_guard" in low or "backpack" in low or "binocular" in low:
		return {"tier": 3, "color": Color("#53a7ff"), "time": 1.20}
	# Tier 2: Green (Uncommon)
	if "band" in low or "meal" in low or "machete" in low or "bow" in low:
		return {"tier": 2, "color": Color("#5fd37a"), "time": 0.85}
	# Tier 1: White (Common) - apple, food, water, wood, canned_food, cloth, spear, cloth_vest
	return {"tier": 1, "color": Color("#e6e8eb"), "time": 0.50}


func _item_scan_duration(item_id: String) -> float:
	return float(_item_rarity(item_id)["time"])


func _build_slots(raw_items: Array) -> void:
	_slots.clear()
	_scan_queue.clear()
	var total := _cols * _rows
	for i in range(total):
		_slots.append({
			"state": SlotState.REVEALED_EMPTY,
			"item": "",
			"pop": 0.0,
		})

	var k := 0
	_total_scan_time = 0.0
	_elapsed_scan_time = 0.0
	for it in raw_items:
		if k >= total:
			break
		var s := String(it)
		if s == "":
			continue
		_slots[k]["item"] = s
		_slots[k]["state"] = SlotState.SEALED
		_scan_queue.append(k)
		_total_scan_time += _item_scan_duration(s)
		k += 1

	if _total_scan_time <= 0.0:
		_total_scan_time = 1.0
	_active_slot = -1
	_scan_timer = 0.0


func _start_next_scan() -> void:
	if _scan_queue.is_empty():
		_active_slot = -1
		_elapsed_scan_time = _total_scan_time
		return
	_active_slot = _scan_queue.pop_front()
	_slots[_active_slot]["state"] = SlotState.SCANNING
	_scan_duration = _item_scan_duration(String(_slots[_active_slot]["item"]))
	_scan_timer = 0.0


func _process(delta: float) -> void:
	if not is_open():
		return
	var dirty := false
	if _open_anim < 1.0:
		_open_anim = minf(1.0, _open_anim + delta / 0.16)
		var ease_t := 1.0 - pow(1.0 - _open_anim, 3.0)
		var sc := lerpf(0.92, 1.0, ease_t)
		_panel.scale = Vector2(sc, sc)
		_panel.modulate.a = ease_t
		dirty = true

	_radar_angle = fmod(_radar_angle + delta * 4.4, TAU)
	if _active_slot >= 0:
		var step_dt := minf(delta, maxf(0.0, _scan_duration - _scan_timer))
		_scan_timer += delta
		_elapsed_scan_time += step_dt
		if _scan_timer >= _scan_duration:
			var slot := _slots[_active_slot]
			slot["state"] = SlotState.REVEALED_ITEM if String(slot["item"]) != "" else SlotState.REVEALED_EMPTY
			slot["pop"] = 1.0
			_start_next_scan()
		dirty = true

	for slot: Dictionary in _slots:
		var p := float(slot.get("pop", 0.0))
		if p > 0.0:
			slot["pop"] = maxf(0.0, p - delta * 4.5)
			dirty = true

	if dirty or _active_slot >= 0:
		_panel.queue_redraw()


func _unhandled_input(event: InputEvent) -> void:
	if not is_open():
		return
	if event is InputEventKey and event.pressed and not event.echo:
		var kev := event as InputEventKey
		if kev.keycode == KEY_ESCAPE:
			close_popup()
			get_viewport().set_input_as_handled()
		elif kev.keycode == KEY_SPACE or kev.keycode == KEY_F or kev.keycode == KEY_E:
			_take_all_revealed()
			get_viewport().set_input_as_handled()


func _on_backdrop_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_LEFT or mb.button_index == MOUSE_BUTTON_RIGHT:
			close_popup()


func _handle_canvas_input(event: InputEvent, canvas: Control) -> void:
	if event is InputEventMouseMotion:
		var mpos := (event as InputEventMouseMotion).position
		_hover_slot = _hit_test_slot(mpos)
		_hover_take_all = _take_all_rect(canvas.size).has_point(mpos)
		_hover_close = _close_rect(canvas.size).has_point(mpos)
		canvas.queue_redraw()
	elif event is InputEventMouseButton and event.pressed:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_LEFT:
			var mpos := mb.position
			if _close_rect(canvas.size).has_point(mpos):
				close_popup()
				return
			if _take_all_rect(canvas.size).has_point(mpos):
				_take_all_revealed()
				return
			var idx := _hit_test_slot(mpos)
			if idx >= 0:
				_collect_slot(idx)


func _collect_slot(idx: int) -> void:
	if idx < 0 or idx >= _slots.size():
		return
	var slot := _slots[idx]
	if int(slot["state"]) != SlotState.REVEALED_ITEM:
		return
	var item_id := String(slot["item"])
	if item_id != "" and _map != null and _map.sim != null:
		_map.sim.player_inventory.append(item_id)
		var pname := _pawn.display_name if _pawn != null else "Leader"
		_map.last_event_msg = "%s looted: %s" % [pname, item_id.capitalize()]
	slot["item"] = ""
	slot["state"] = SlotState.TAKEN
	slot["pop"] = 1.0
	_sync_entity_delta()
	_panel.queue_redraw()
	if _remaining_items().is_empty() and _active_slot < 0 and _scan_queue.is_empty():
		close_popup()


func _take_all_revealed() -> void:
	if _active_slot >= 0:
		var cur := _slots[_active_slot]
		cur["state"] = SlotState.REVEALED_ITEM if String(cur["item"]) != "" else SlotState.REVEALED_EMPTY
		_active_slot = -1
	while not _scan_queue.is_empty():
		var idx: int = _scan_queue.pop_front()
		var s := _slots[idx]
		s["state"] = SlotState.REVEALED_ITEM if String(s["item"]) != "" else SlotState.REVEALED_EMPTY

	var taken: Array[String] = []
	for i in range(_slots.size()):
		var slot := _slots[i]
		if int(slot["state"]) == SlotState.REVEALED_ITEM and String(slot["item"]) != "":
			var item_id := String(slot["item"])
			if _map != null and _map.sim != null:
				_map.sim.player_inventory.append(item_id)
			taken.append(item_id)
			slot["item"] = ""
			slot["state"] = SlotState.TAKEN
	if _map != null and not taken.is_empty():
		var pname := _pawn.display_name if _pawn != null else "Leader"
		_map.last_event_msg = "%s looted: %s" % [pname, ", ".join(PackedStringArray(taken))]
	_sync_entity_delta()
	close_popup()


func _remaining_items() -> Array[String]:
	var rem: Array[String] = []
	for slot: Dictionary in _slots:
		var it := String(slot.get("item", ""))
		if it != "":
			rem.append(it)
	return rem


func _sync_entity_delta() -> void:
	if _map == null or _map.sim == null or _map.sim.streamer == null or _entity_id == "":
		return
	var rem := _remaining_items()
	var is_looted := rem.is_empty() and _active_slot < 0 and _scan_queue.is_empty()
	_map.sim.streamer.set_entity_delta(_entity_id, {
		"looted": is_looted,
		"items": rem,
	})
	_map._invalidate_terrain_cache()
	_map.queue_redraw()


func _slot_rect(idx: int) -> Rect2:
	var sx := _ui_scale
	var bay := Rect2(354.0 * sx, 76.0 * sx, 634.0 * sx, 646.0 * sx)
	var gap := 8.0 * sx
	var cell_w := (bay.size.x - float(_cols - 1) * gap) / float(_cols)
	var cell_h := (bay.size.y - float(_rows - 1) * gap) / float(_rows)
	var cell_sz := minf(cell_w, cell_h)
	var grid_w := float(_cols) * cell_sz + float(_cols - 1) * gap
	var grid_h := float(_rows) * cell_sz + float(_rows - 1) * gap
	var org := bay.position + (bay.size - Vector2(grid_w, grid_h)) * 0.5
	var r := idx / _cols
	var c := idx % _cols
	return Rect2(
		Vector2(org.x + float(c) * (cell_sz + gap), org.y + float(r) * (cell_sz + gap)),
		Vector2(cell_sz, cell_sz)
	)


func _hit_test_slot(mpos: Vector2) -> int:
	for i in range(_slots.size()):
		if _slot_rect(i).has_point(mpos):
			return i
	return -1


func _take_all_rect(sz: Vector2) -> Rect2:
	var sx := _ui_scale
	return Rect2(Vector2(342.0 * sx, sz.y - FOOTER_H + 8.0), Vector2(188.0, 34.0))


func _close_rect(sz: Vector2) -> Rect2:
	var sx := _ui_scale
	return Rect2(Vector2(1012.0 * sx - 122.0, sz.y - FOOTER_H + 8.0), Vector2(122.0, 34.0))


func _scan_progress() -> float:
	if _total_scan_time <= 0.0 or (_active_slot < 0 and _scan_queue.is_empty()):
		return 1.0
	return clampf(_elapsed_scan_time / _total_scan_time, 0.0, 1.0)


func _draw_crate(c: Control) -> void:
	var sz := c.size
	var sx := _ui_scale
	var font := ThemeDB.fallback_font
	var prog := _scan_progress()

	_ensure_textures()
	# 1. Draw full hand-inked V3 field case artwork
	var frame_rect := Rect2(Vector2.ZERO, Vector2(BASE_W * sx, BASE_H * sx))
	if _tex_frame != null:
		c.draw_texture_rect(_tex_frame, frame_rect, false)

	# 2. Animated analog dial needle on V3 gauge
	var dial_ctr := Vector2(196.0, 126.0) * sx
	var needle_ang := lerpf(-2.35, 0.95, prog) + (sin(_radar_angle * 2.0) * 0.08 if _active_slot >= 0 else 0.0)
	var needle_len := 31.0 * sx
	c.draw_line(dial_ctr, dial_ctr + Vector2(cos(needle_ang), sin(needle_ang)) * needle_len, C_TEXT, 3.0 * sx, true)
	c.draw_circle(dial_ctr, 5.5 * sx, C_BRASS)
	c.draw_circle(dial_ctr, 2.5 * sx, C_INK)

	# 3. Animated vertical segmented progress bar + live %
	var bar_x := 173.0 * sx
	var bar_w := 32.0 * sx
	var bar_top := 264.0 * sx
	var bar_bot := 516.0 * sx
	var segs := 14
	var seg_gap := 3.0 * sx
	var seg_h := (bar_bot - bar_top - float(segs - 1) * seg_gap) / float(segs)
	var lit_count := int(round(prog * float(segs)))
	for i in range(segs):
		var sy := bar_bot - float(i + 1) * seg_h - float(i) * seg_gap
		var sr := Rect2(Vector2(bar_x, sy), Vector2(bar_w, seg_h))
		var is_lit := i < lit_count
		c.draw_rect(sr, C_AMBER if is_lit else Color("#282419"), true)
		c.draw_rect(sr, C_INK, false, 1.2 * sx)
	c.draw_string(font, Vector2(226.0 * sx, 405.0 * sx), "%d%%" % int(round(prog * 100.0)), HORIZONTAL_ALIGNMENT_LEFT, -1, int(round(18.0 * sx)), C_AMBER)

	# 4. Grid size tag in sidebar bottom
	c.draw_string(font, Vector2(146.0 * sx, 748.0 * sx), "%d×%d" % [_cols, _rows], HORIZONTAL_ALIGNMENT_LEFT, -1, int(round(34.0 * sx)), C_TEXT)

	# 5. Draw 4x4 or 5x6 slots using real V3 textures + live animations
	for i in range(_slots.size()):
		var rect := _slot_rect(i)
		var slot := _slots[i]
		var st := int(slot["state"])
		var pop := float(slot.get("pop", 0.0))
		if pop > 0.0:
			rect = rect.grow(sin(pop * PI) * 5.0 * sx)

		if st == SlotState.SEALED:
			if _tex_slot_sealed != null:
				c.draw_texture_rect(_tex_slot_sealed, rect, false)
		else:
			if _tex_slot_empty != null:
				c.draw_texture_rect(_tex_slot_empty, rect, false)
			if st == SlotState.SCANNING:
				var pulse := 0.72 + 0.28 * sin(_radar_angle * 2.0)
				var glow := Color(C_AMBER.r, C_AMBER.g, C_AMBER.b, pulse)
				c.draw_rect(rect.grow(-2.0 * sx), Color(C_AMBER.r, C_AMBER.g, C_AMBER.b, 0.16), true)
				c.draw_rect(rect.grow(-2.0 * sx), glow, false, 3.0 * sx)
				var ctr := rect.get_center()
				var r := rect.size.x * 0.30
				c.draw_arc(ctr, r, 0.0, TAU, 36, C_AMBER, 2.2 * sx, true)
				c.draw_arc(ctr, r * 0.5, 0.0, TAU, 24, Color(C_AMBER.r, C_AMBER.g, C_AMBER.b, 0.65), 1.4 * sx, true)
				c.draw_line(ctr - Vector2(r * 1.25, 0), ctr + Vector2(r * 1.25, 0), Color(C_AMBER.r, C_AMBER.g, C_AMBER.b, 0.5), 1.2 * sx)
				c.draw_line(ctr - Vector2(0, r * 1.25), ctr + Vector2(0, r * 1.25), Color(C_AMBER.r, C_AMBER.g, C_AMBER.b, 0.5), 1.2 * sx)
				var sweep := Vector2(cos(_radar_angle), sin(_radar_angle)) * r
				c.draw_line(ctr, ctr + sweep, C_AMBER, 2.8 * sx, true)
			elif st == SlotState.REVEALED_ITEM:
				var item_id := String(slot["item"])
				var item_col := _item_color(item_id)
				var bcol := C_AMBER if _hover_slot == i else item_col
				c.draw_rect(rect.grow(-2.0 * sx), Color(item_col.r, item_col.g, item_col.b, 0.12), true)
				c.draw_rect(rect.grow(-2.0 * sx), bcol, false, (3.0 if _hover_slot == i else 2.0) * sx)
				_draw_item_badge(c, font, rect, item_id, item_col, sx)

	# 6. Bottom action footer bar below the crate
	var foot_rect := Rect2(Vector2(0, BASE_H * sx + 4.0), Vector2(sz.x, FOOTER_H - 4.0))
	c.draw_rect(foot_rect, Color("#151917"), true)
	c.draw_rect(foot_rect, C_OLIVE, false, 1.6)
	var status_txt := "%s · %s" % [_container_title, "ĐANG LỤC SOÁT..." if _active_slot >= 0 else ("CÒN %d MÓN ĐỒ" % _remaining_items().size() if not _remaining_items().is_empty() else "TRỐNG")]
	c.draw_string(font, Vector2(18.0, sz.y - FOOTER_H + 28.0), status_txt, HORIZONTAL_ALIGNMENT_LEFT, int(310.0 * sx), 13, C_AMBER if _active_slot >= 0 else C_TEXT)

	var ta_rect := _take_all_rect(sz)
	c.draw_rect(ta_rect, C_AMBER if _hover_take_all else C_OLIVE, true)
	c.draw_rect(ta_rect, C_INK, false, 1.8)
	c.draw_string(font, ta_rect.position + Vector2(18.0, 22.0), "LẤY TẤT CẢ [Space]", HORIZONTAL_ALIGNMENT_LEFT, -1, 13, C_INK if _hover_take_all else C_TEXT)

	var cl_rect := _close_rect(sz)
	c.draw_rect(cl_rect, C_RUST if _hover_close else Color("#282d2b"), true)
	c.draw_rect(cl_rect, C_INK, false, 1.8)
	c.draw_string(font, cl_rect.position + Vector2(22.0, 22.0), "ĐÓNG [Esc]", HORIZONTAL_ALIGNMENT_LEFT, -1, 13, C_TEXT)


func _item_color(item_id: String) -> Color:
	return _item_rarity(item_id)["color"] as Color


func _resolve_item_icon(item_id: String) -> Texture2D:
	var low := item_id.to_lower()
	if _item_textures.has(low):
		return _item_textures[low]
	if "diamond" in low and _item_textures.has("diamond"):
		return _item_textures["diamond"]
	if ("gem" in low or "ruby" in low) and _item_textures.has("gem"):
		return _item_textures["gem"]
	if "medkit" in low and _item_textures.has("medkit"):
		return _item_textures["medkit"]
	if "band" in low and _item_textures.has("bandage"):
		return _item_textures["bandage"]
	if "scrap" in low and _item_textures.has("scrap"):
		return _item_textures["scrap"]
	if "water" in low and _item_textures.has("water"):
		return _item_textures["water"]
	if "canned" in low and _item_textures.has("canned_food"):
		return _item_textures["canned_food"]
	if "antibiotic" in low and _item_textures.has("antibiotic"):
		return _item_textures["antibiotic"]
	if "component" in low and _item_textures.has("components"):
		return _item_textures["components"]
	if "fuel" in low and _item_textures.has("fuel"):
		return _item_textures["fuel"]
	if "wood" in low and _item_textures.has("wood"):
		return _item_textures["wood"]
	if ("apple" in low or "food" in low) and _item_textures.has("apple"):
		return _item_textures["apple"]
	return null


func _draw_item_badge(c: Control, font: Font, rect: Rect2, item_id: String, col: Color, sx: float) -> void:
	var tex := _resolve_item_icon(item_id)
	if tex != null:
		var pad := rect.size.x * 0.14
		var icon_rect := Rect2(
			rect.position + Vector2(pad, pad * 0.65),
			Vector2(rect.size.x - pad * 2.0, rect.size.y - pad * 2.1)
		)
		c.draw_texture_rect(tex, icon_rect, false)
	else:
		var ctr := rect.get_center() - Vector2(0, 7.0 * sx)
		var rad := rect.size.x * 0.22
		c.draw_circle(ctr, rad, Color(col.r, col.g, col.b, 0.25))
		c.draw_arc(ctr, rad, 0.0, TAU, 24, col, 2.0 * sx, true)
		var abbr := item_id.left(3).to_upper()
		c.draw_string(font, ctr + Vector2(-14.0 * sx, 5.0 * sx), abbr, HORIZONTAL_ALIGNMENT_LEFT, -1, int(round(13.0 * sx)), col)
	c.draw_string(font, Vector2(rect.position.x + 6.0 * sx, rect.end.y - 7.0 * sx), item_id.capitalize().left(10), HORIZONTAL_ALIGNMENT_LEFT, int(rect.size.x - 12.0 * sx), int(round(11.0 * sx)), C_TEXT)
