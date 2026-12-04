class_name StartMenuOverlay
extends RefCounted
## Full-screen Start Menu, Pause Menu ([Esc]), and Language Settings overlay.

const SaveManager = preload("res://src/colony/save/colony_save_manager.gd")
const GameI18n = preload("res://src/colony/ui/game_i18n.gd")

enum Mode { START = 0, PAUSE = 1, SETTINGS = 2 }

var layer: CanvasLayer = null
var _root_panel: ColorRect = null
var _card: PanelContainer = null
var _title_lbl: Label = null
var _sub_lbl: Label = null
var _name_row: HBoxContainer = null
var _name_lbl: Label = null
var _name_input: LineEdit = null
var _continue_btn: Button = null
var _primary_btn: Button = null
var _save_btn: Button = null
var _load_btn: Button = null
var _settings_btn: Button = null
var _quit_btn: Button = null
var _settings_box: VBoxContainer = null
var _lang_lbl: Label = null
var _en_btn: Button = null
var _vi_btn: Button = null
var _back_btn: Button = null

var _map: Node2D = null
var _mode: int = Mode.START
var _return_mode: int = Mode.START


func setup(parent: Node2D) -> void:
	_map = parent
	layer = CanvasLayer.new()
	layer.layer = 50
	layer.visible = false

	_root_panel = ColorRect.new()
	_root_panel.set_anchors_preset(Control.PRESET_FULL_RECT)
	_root_panel.color = Color(0.03, 0.05, 0.06, 0.86)
	layer.add_child(_root_panel)

	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	_root_panel.add_child(center)

	_card = PanelContainer.new()
	_card.custom_minimum_size = Vector2(420, 0)
	center.add_child(_card)

	var margin := MarginContainer.new()
	margin.add_theme_constant_override("margin_left", 24)
	margin.add_theme_constant_override("margin_right", 24)
	margin.add_theme_constant_override("margin_top", 22)
	margin.add_theme_constant_override("margin_bottom", 22)
	_card.add_child(margin)

	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 10)
	margin.add_child(vb)

	_title_lbl = Label.new()
	_title_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_title_lbl.add_theme_font_size_override("font_size", 22)
	vb.add_child(_title_lbl)

	_sub_lbl = Label.new()
	_sub_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vb.add_child(_sub_lbl)

	_name_row = HBoxContainer.new()
	_name_lbl = Label.new()
	_name_input = LineEdit.new()
	_name_input.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_name_input.max_length = 20
	_name_row.add_child(_name_lbl)
	_name_row.add_child(_name_input)
	vb.add_child(_name_row)

	_continue_btn = Button.new()
	_continue_btn.pressed.connect(_on_continue_pressed)
	vb.add_child(_continue_btn)

	_primary_btn = Button.new()
	_primary_btn.pressed.connect(_on_primary_pressed)
	vb.add_child(_primary_btn)

	_save_btn = Button.new()
	_save_btn.pressed.connect(_on_save_pressed)
	vb.add_child(_save_btn)

	_load_btn = Button.new()
	_load_btn.pressed.connect(_on_load_pressed)
	vb.add_child(_load_btn)

	_settings_btn = Button.new()
	_settings_btn.pressed.connect(func(): open_settings(_mode))
	vb.add_child(_settings_btn)

	_settings_box = VBoxContainer.new()
	_settings_box.add_theme_constant_override("separation", 8)
	_lang_lbl = Label.new()
	_settings_box.add_child(_lang_lbl)
	var lang_row := HBoxContainer.new()
	lang_row.add_theme_constant_override("separation", 8)
	_en_btn = Button.new()
	_en_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_en_btn.pressed.connect(func(): _apply_language("en"))
	_vi_btn = Button.new()
	_vi_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_vi_btn.pressed.connect(func(): _apply_language("vi"))
	lang_row.add_child(_en_btn)
	lang_row.add_child(_vi_btn)
	_settings_box.add_child(lang_row)

	var quick_row := HBoxContainer.new()
	quick_row.add_theme_constant_override("separation", 6)
	for spec: Array in [
		["Chỉ Huy [Tab]", func(): close(); if _map != null and "colony_hud" in _map: _map.colony_hud.commander_overlay_open = not _map.colony_hud.commander_overlay_open; _map.queue_redraw()],
		["Hộ Tống [Q]", func(): if _map != null and _map.has_method("cycle_escort_stance"): _map.cycle_escort_stance(); _map.queue_redraw()],
		["Khu Dân Cư", func(): close(); if _map != null and "colony_hud" in _map: _map.colony_hud.show_factions_tab = not _map.colony_hud.show_factions_tab; _map.queue_redraw()],
		["Lưu", func(): _on_save_pressed()],
		["Tải", func(): _on_load_pressed()],
	]:
		var qb := Button.new()
		qb.text = String(spec[0])
		qb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		qb.pressed.connect(spec[1] as Callable)
		quick_row.add_child(qb)
	_settings_box.add_child(quick_row)

	var cmd_row := HBoxContainer.new()
	cmd_row.add_theme_constant_override("separation", 6)
	for cspec: Array in [
		["Xây Nhà", func(): close(); _open_commander_category(1)],
		["Nội Thất", func(): close(); _open_commander_category(2)],
		["Chiếm Nhà", func(): close(); _open_commander_tool("adapt_building")],
		["Phá Dỡ", func(): close(); _open_commander_tool("demolish_building")],
		["Nhân Sự", func(): close(); if _map != null and "colony_hud" in _map: _map.colony_hud.commander_overlay_open = true; _map.colony_hud.show_people_tab = true; _map.queue_redraw()],
	]:
		var cb := Button.new()
		cb.text = String(cspec[0])
		cb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		cb.pressed.connect(cspec[1] as Callable)
		cmd_row.add_child(cb)
	_settings_box.add_child(cmd_row)

	var controls_lbl := Label.new()
	controls_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	controls_lbl.add_theme_font_size_override("font_size", 11)
	controls_lbl.text = "Phím tắt: 1-0 Chọn Hotbar · B Mở Balo · U Dùng/Trang bị · E Vào nhà/Lục đồ · WASD Camera · Tab Chỉ Huy · Q Hộ tống · Space Tạm dừng"
	_settings_box.add_child(controls_lbl)

	_back_btn = Button.new()
	_back_btn.pressed.connect(_on_settings_back)
	_settings_box.add_child(_back_btn)
	vb.add_child(_settings_box)

	_quit_btn = Button.new()
	_quit_btn.pressed.connect(_on_quit_pressed)
	vb.add_child(_quit_btn)

	parent.add_child(layer)
	_refresh_texts()


func is_open() -> bool:
	return layer != null and layer.visible


func close() -> void:
	if layer != null:
		layer.visible = false
	if _map != null:
		_map.tactical_paused = false
		_map.queue_redraw()


func open_start_menu() -> void:
	_mode = Mode.START
	_return_mode = Mode.START
	if _map != null:
		_name_input.text = String(_map.leader_name)
		_map.tactical_paused = true
	if layer != null:
		layer.visible = true
	_refresh_texts()


func open_pause_menu() -> void:
	if is_open() and _mode == Mode.PAUSE:
		close()
		return
	_mode = Mode.PAUSE
	_return_mode = Mode.PAUSE
	if _map != null:
		_map.tactical_paused = true
	if layer != null:
		layer.visible = true
	_refresh_texts()


func open_settings(return_mode: int = -1) -> void:
	if return_mode >= 0:
		_return_mode = return_mode
	elif is_open():
		_return_mode = _mode
	else:
		_return_mode = -1
	_mode = Mode.SETTINGS
	if _map != null:
		_map.tactical_paused = true
	if layer != null:
		layer.visible = true
	_refresh_texts()


func _apply_language(code: String) -> void:
	GameI18n.set_language(code, true)
	_refresh_texts()
	if _map != null:
		_map.queue_redraw()


func _refresh_texts() -> void:
	if layer == null:
		return
	var in_settings := (_mode == Mode.SETTINGS)
	var in_start := (_mode == Mode.START)
	_name_row.visible = in_start
	_continue_btn.visible = in_start and SaveManager.has_save_file()
	_primary_btn.visible = not in_settings
	_save_btn.visible = (_mode == Mode.PAUSE)
	_load_btn.visible = (_mode == Mode.PAUSE) and SaveManager.has_save_file()
	_settings_btn.visible = not in_settings
	_quit_btn.visible = not in_settings
	_settings_box.visible = in_settings

	if in_start:
		_title_lbl.text = GameI18n.t("game_title")
		_sub_lbl.text = GameI18n.t("game_subtitle")
	elif _mode == Mode.PAUSE:
		_title_lbl.text = GameI18n.t("pause_title")
		_sub_lbl.text = _map.leader_name if _map != null else ""
	else:
		_title_lbl.text = GameI18n.t("settings_title")
		_sub_lbl.text = ""

	_name_lbl.text = GameI18n.t("leader_label")
	_continue_btn.text = GameI18n.t("btn_continue")
	_primary_btn.text = GameI18n.t("btn_new_game") if in_start else GameI18n.t("btn_resume")
	_save_btn.text = GameI18n.t("btn_save")
	_load_btn.text = GameI18n.t("btn_load")
	_settings_btn.text = GameI18n.t("btn_settings")
	_quit_btn.text = GameI18n.t("btn_quit")
	_lang_lbl.text = GameI18n.t("settings_lang_label")
	_en_btn.text = ("* " if GameI18n.lang == "en" else "") + GameI18n.t("lang_en")
	_vi_btn.text = ("* " if GameI18n.lang == "vi" else "") + GameI18n.t("lang_vi")
	_back_btn.text = GameI18n.t("btn_back")


func _on_continue_pressed() -> void:
	if _map != null:
		_map.load_game()
	close()


func _on_primary_pressed() -> void:
	if _mode == Mode.START and _map != null:
		var nm := String(_name_input.text).strip_edges().left(20)
		if nm.is_empty():
			nm = "Leader"
		_map.rename_leader(nm)
	close()


func _on_save_pressed() -> void:
	if _map != null:
		_map.save_game(false)
	close()


func _on_load_pressed() -> void:
	if _map != null:
		_map.load_game()
	close()


func _on_settings_back() -> void:
	if _return_mode == Mode.START:
		open_start_menu()
	elif _return_mode == Mode.PAUSE:
		open_pause_menu()
	else:
		close()


func _on_quit_pressed() -> void:
	if _map != null and _map.is_inside_tree():
		_map.get_tree().quit(0)


func _open_commander_category(cat: int) -> void:
	if _map != null and "colony_hud" in _map and _map.colony_hud != null:
		_map.colony_hud.commander_overlay_open = true
		_map.colony_hud.active_category = cat
		_map.queue_redraw()


func _open_commander_tool(tool_id: String) -> void:
	if _map != null and "colony_hud" in _map and _map.colony_hud != null:
		_map.colony_hud.commander_overlay_open = true
		_map.colony_hud.selected_tool_id = tool_id
		_map.placement = tool_id
		_map.queue_redraw()
