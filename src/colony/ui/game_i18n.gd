class_name GameI18n
extends RefCounted
## Lightweight runtime localization (English Global / Tiếng Việt) with persistent user://game_settings.json.

const SETTINGS_PATH := "user://game_settings.json"
const DEFAULT_LANG := "en"

static var lang: String = DEFAULT_LANG

const STRINGS: Dictionary = {
	"en": {
		"game_title": "OPEN WORLD SURVIVAL",
		"game_subtitle": "Aftermath Colony & Leader Edition",
		"leader_label": "Leader Name:",
		"btn_continue": "Continue Saved Game",
		"btn_new_game": "New Game",
		"btn_resume": "Resume Game",
		"btn_settings": "Settings",
		"btn_save": "Save Game",
		"btn_load": "Load Game",
		"btn_quit": "Quit",
		"btn_back": "Back",
		"pause_title": "PAUSED",
		"settings_title": "SETTINGS",
		"settings_lang_label": "Language / Ngôn ngữ:",
		"lang_en": "English (Global)",
		"lang_vi": "Tiếng Việt",
		"hud_commander": "Commander [B]",
		"hud_field_mode": "Field Mode [B]",
		"hud_escort": "Escort [Q]",
		"stance_follow": "Follow",
		"stance_hold": "Hold",
		"stance_engage": "Engage",
		"hud_enclaves": "Enclaves",
		"hud_build": "Build",
		"hud_furniture": "Furniture",
		"hud_claim": "Claim / Adapt",
		"hud_demolish": "Demolish Bld",
		"hud_people": "People",
		"hud_settings": "Settings",
		"hud_save": "Save",
		"hud_load": "Load",
		"msg_field_mode": "Field Mode: Right-Click Move/Order · Left-Click Select · WASD Camera · E Interact · Q Escort · B Commander · Esc Menu",
		"msg_commander_mode": "Commander Overlay [B]: Build · Claim · Demolish · People · Esc to return",
	},
	"vi": {
		"game_title": "OPEN WORLD SURVIVAL",
		"game_subtitle": "Phiên bản Thủ Lĩnh & Căn Cứ Hậu Tận Thế",
		"leader_label": "Tên Thủ Lĩnh:",
		"btn_continue": "Tiếp Tục Game Đã Lưu",
		"btn_new_game": "Bắt Đầu Mới",
		"btn_resume": "Tiếp Tục Chơi",
		"btn_settings": "Cài Đặt",
		"btn_save": "Lưu Game",
		"btn_load": "Tải Game",
		"btn_quit": "Thoát Game",
		"btn_back": "Quay Lại",
		"pause_title": "TẠM DỪNG",
		"settings_title": "CÀI ĐẶT",
		"settings_lang_label": "Ngôn ngữ / Language:",
		"lang_en": "English (Global)",
		"lang_vi": "Tiếng Việt",
		"hud_commander": "Chỉ Huy [B]",
		"hud_field_mode": "Điều Khiển [B]",
		"hud_escort": "Hộ Tống [Q]",
		"stance_follow": "Theo Sát",
		"stance_hold": "Giữ Vị Trí",
		"stance_engage": "Tự Đánh",
		"hud_enclaves": "Khu Dân Cư",
		"hud_build": "Xây Nhà",
		"hud_furniture": "Nội Thất",
		"hud_claim": "Chiếm Nhà",
		"hud_demolish": "Phá Dỡ",
		"hud_people": "Nhân Sự",
		"hud_settings": "Cài Đặt",
		"hud_save": "Lưu",
		"hud_load": "Tải",
		"msg_field_mode": "Điều Khiển Chuột: Chuột phải Di chuyển/Lệnh · Chuột trái Chọn · WASD Camera · E Tương tác · Q Hộ tống · B Chỉ huy · Esc Menu",
		"msg_commander_mode": "Bảng Chỉ Huy [B]: Xây Nhà · Chiếm Nhà · Phá Dỡ · Nhân Sự · Esc để quay lại",
	},
}


static func t(key: String) -> String:
	var table: Dictionary = STRINGS.get(lang, STRINGS[DEFAULT_LANG]) as Dictionary
	if table.has(key):
		return String(table[key])
	var fallback: Dictionary = STRINGS[DEFAULT_LANG] as Dictionary
	return String(fallback.get(key, key))


static func set_language(code: String, persist: bool = true) -> void:
	lang = "vi" if code == "vi" else "en"
	if persist:
		save_settings()


static func load_settings(path: String = SETTINGS_PATH) -> void:
	if not FileAccess.file_exists(path):
		lang = DEFAULT_LANG
		return
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return
	var parsed: Variant = JSON.parse_string(f.get_as_text())
	f.close()
	if parsed is Dictionary:
		var raw_l := String((parsed as Dictionary).get("language", DEFAULT_LANG))
		lang = "vi" if raw_l == "vi" else "en"


static func save_settings(path: String = SETTINGS_PATH) -> void:
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		return
	f.store_string(JSON.stringify({"language": lang}, "\t"))
	f.close()
