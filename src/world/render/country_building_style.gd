class_name CountryBuildingStyle
extends RefCounted
## Registry of per-country pixel-art architectural styles & texture atlases.
## Starts with Vietnam ("vn"); additional countries can be registered in STYLES
## with their own PixelLab-generated 256x128 atlas and facade/roof rules.

const VN_ATLAS := preload("res://assets/pixel/tiles/buildings_vn_atlas.png")

const ATLAS_W := 256.0
const ATLAS_H := 128.0

## Normalized UV rectangles (with 1px inset to prevent nearest/linear bleed).
static func _cell_uv(cx: int, cy: int, inset_px: float = 1.0) -> Rect2:
	var x0 := (float(cx * 64) + inset_px) / ATLAS_W
	var y0 := (float(cy * 64) + inset_px) / ATLAS_H
	var w := (64.0 - inset_px * 2.0) / ATLAS_W
	var h := (64.0 - inset_px * 2.0) / ATLAS_H
	return Rect2(x0, y0, w, h)


const VN_FACADE_PALETTES: Array[Dictionary] = [
	{"sun": Color("f6e0a8"), "shade": Color("bca879"), "trim": Color("fff0c8")}, # Vôi vàng cổ điển
	{"sun": Color("ece6d8"), "shade": Color("b4afa3"), "trim": Color("f8f4ea")}, # Kem trắng ngà
	{"sun": Color("c8ded4"), "shade": Color("93a89f"), "trim": Color("dff0e8")}, # Xanh bạc hà / pastel Sài Gòn
	{"sun": Color("e4c0b0"), "shade": Color("ad8d7e"), "trim": Color("f2d6c8")}, # Hồng đất / vữa gạch cũ
	{"sun": Color("c6d4e2"), "shade": Color("929fad"), "trim": Color("dce7f2")}, # Xanh dương nhạt nhà phố
	{"sun": Color("cfd2cc"), "shade": Color("9b9e98"), "trim": Color("e2e5df")}, # Xám xi măng cũ
]

static var _vn_uvs: Dictionary = {
	"wall_stucco": _cell_uv(0, 0, 1.0),
	"wall_brick": _cell_uv(1, 0, 1.0),
	"roof_terracotta": _cell_uv(2, 0, 1.0),
	"roof_tin": _cell_uv(3, 0, 1.0),
	"door_wood": _cell_uv(0, 1, 1.0),
	"window_shutter": _cell_uv(1, 1, 1.0),
	"rooftop_tank": _cell_uv(2, 1, 0.5),
	"flat_concrete": _cell_uv(3, 1, 2.0),
	"white_px": Vector2(254.5 / ATLAS_W, 126.5 / ATLAS_H),
}


static func resolve_country_code(source_id: String = "") -> String:
	if source_id.begins_with("vn:") or source_id == "" or source_id.begins_with("fixture"):
		return "vn"
	# Future: match "jp:", "th:", "us:", "eu:" etc.
	return "vn"


static func get_atlas_texture(country_code: String = "vn") -> Texture2D:
	match country_code:
		"vn", _:
			return VN_ATLAS


static func get_atlas_rid(country_code: String = "vn") -> RID:
	var tex := get_atlas_texture(country_code)
	return tex.get_rid() if tex != null else RID()


static func get_uv(region_name: String, country_code: String = "vn") -> Rect2:
	match country_code:
		"vn", _:
			return _vn_uvs.get(region_name, Rect2()) as Rect2


static func white_uv(country_code: String = "vn") -> Vector2:
	match country_code:
		"vn", _:
			return _vn_uvs["white_px"] as Vector2


static func get_facade_palettes(country_code: String = "vn") -> Array[Dictionary]:
	match country_code:
		"vn", _:
			return VN_FACADE_PALETTES
