class_name WorldIsoConstants
extends RefCounted
## Shared atlas textures, tile UV rects, and lazy texture loaders for isometric rendering.

const SCENERY := preload("res://assets/pixel/tiles/world_scenery.png")
const EXTRA_COLONY_ATLAS := preload("res://assets/pixel/tiles/colony_structures_extra.png")
const INTERIOR_PROPS_ATLAS := preload("res://assets/pixel/tiles/interior_props_2x.png")
const StrategicMapRenderer = preload("res://src/world/render/world_strategic_map_renderer.gd")
const SCENERY_HEIGHT := 256.0
const CELL_W := 64.0
const CELL_H := 80.0
const DIAMOND_ANCHOR_Y := 64.0
const CACHE_MARGIN_PX := 240.0
const TREE_ATLAS_SCALE := 1.0
const TREE_SCENERY_SCALE := 1.0
const SUPERMARKET_YARD_PATH := "res://assets/pixel/buildings/supermarket_yard.png"
const SUPERMARKET_BUILDING_PATH := "res://assets/pixel/buildings/supermarket_building.png"
const BLIGHTED_GRASS_TURF_PATH := "res://assets/material_tileset/zombie_apocalypse/turf/turf_blighted_grass.png"
const MUDDY_TRACKS_TURF_PATH := "res://assets/material_tileset/zombie_apocalypse/turf/turf_muddy_tracks.png"
const STAINED_CONCRETE_TURF_PATH := "res://assets/material_tileset/zombie_apocalypse/turf/turf_stained_concrete.png"
static var _sm_yard_tex: Texture2D = null
static var _sm_yard_loaded: bool = false
static var _sm_bld_tex: Texture2D = null
static var _sm_bld_loaded: bool = false
static var _blighted_grass_tex: Texture2D = null
static var _blighted_grass_loaded: bool = false
static var _muddy_tracks_tex: Texture2D = null
static var _muddy_tracks_loaded: bool = false
static var _stained_concrete_tex: Texture2D = null
static var _stained_concrete_loaded: bool = false


const GROUND_RECTS: Array[Rect2] = [
	Rect2(0.0, 0.0, 64.0, 80.0),
	Rect2(64.0, 0.0, 64.0, 80.0),
	Rect2(128.0, 0.0, 64.0, 80.0),
	Rect2(192.0, 0.0, 64.0, 80.0),
	Rect2(256.0, 0.0, 64.0, 80.0),
	Rect2(320.0, 0.0, 64.0, 80.0),
	Rect2(384.0, 0.0, 64.0, 80.0),
	Rect2(448.0, 0.0, 64.0, 80.0),
	Rect2(512.0, 0.0, 64.0, 80.0),
	Rect2(576.0, 0.0, 64.0, 80.0), # 9: WATER frame 1
]
const OBJ_RECTS: Array[Rect2] = [
	Rect2(0.0, 80.0, 64.0, 80.0),   # 0: WALL
	Rect2(64.0, 80.0, 64.0, 80.0),  # 1: DOOR_CLOSED
	Rect2(128.0, 80.0, 64.0, 80.0), # 2: DOOR_OPEN
	Rect2(192.0, 80.0, 64.0, 80.0), # 3: CRATE
	Rect2(256.0, 80.0, 64.0, 80.0), # 4: ROOF
	Rect2(320.0, 80.0, 64.0, 80.0), # 5: TREE
	Rect2(384.0, 80.0, 64.0, 80.0), # 6: STUMP
	Rect2(448.0, 80.0, 64.0, 80.0), # 7: BUSH
]
const EXTRA_COLONY_RECTS: Dictionary = {
	"generator": Rect2(0.0, 0.0, 64.0, 80.0),
	"fridge": Rect2(64.0, 0.0, 64.0, 80.0),
	"watchtower": Rect2(128.0, 0.0, 64.0, 80.0),
	"gate": Rect2(192.0, 0.0, 64.0, 80.0),
	"spike_trap": Rect2(256.0, 0.0, 64.0, 80.0),
	"lamp": Rect2(320.0, 0.0, 64.0, 80.0),
}
const INTERIOR_PROP_RECTS: Dictionary = {
	"table": Rect2(0.0, 0.0, 64.0, 80.0),
	"shelf": Rect2(64.0, 0.0, 64.0, 80.0),
	"med_cabinet": Rect2(128.0, 0.0, 64.0, 80.0),
	"stove": Rect2(192.0, 0.0, 64.0, 80.0),
	"sofa": Rect2(256.0, 0.0, 64.0, 80.0),
	"counter": Rect2(320.0, 0.0, 64.0, 80.0),
}
const COLONY_RECTS: Dictionary = {
	"blueprint_frame": Rect2(0.0, 0.0, 64.0, 80.0),
	"wood_wall": Rect2(64.0, 0.0, 64.0, 80.0),
	"metal_wall": Rect2(128.0, 0.0, 64.0, 80.0),
	"wood_door_closed": Rect2(192.0, 0.0, 64.0, 80.0),
	"wood_door_open": Rect2(256.0, 0.0, 64.0, 80.0),
	"wood_floor": Rect2(320.0, 0.0, 64.0, 80.0),
	"sandbag": Rect2(384.0, 0.0, 64.0, 80.0),
	"bed": Rect2(448.0, 0.0, 64.0, 80.0),
	"workbench": Rect2(0.0, 80.0, 64.0, 80.0),
	"generator": Rect2(0.0, 80.0, 64.0, 80.0),
	"storage_crate": Rect2(64.0, 80.0, 64.0, 80.0),
	"fridge": Rect2(64.0, 80.0, 64.0, 80.0),
	"crop_0": Rect2(128.0, 80.0, 64.0, 80.0),
	"crop_1": Rect2(192.0, 80.0, 64.0, 80.0),
	"crop_2": Rect2(256.0, 80.0, 64.0, 80.0),
	"item_wood": Rect2(320.0, 80.0, 64.0, 80.0),
	"item_scrap": Rect2(384.0, 80.0, 64.0, 80.0),
	"item_food": Rect2(448.0, 80.0, 64.0, 80.0),
	"watchtower": Rect2(384.0, 0.0, 64.0, 80.0),
	"gate": Rect2(192.0, 0.0, 64.0, 80.0),
}
const TOPDOWN_COLORS := StrategicMapRenderer.TOPDOWN_COLORS

static func _load_tex_with_fallback(res_path: String) -> Texture2D:
	var tex: Texture2D = null
	if ResourceLoader.exists(res_path):
		tex = load(res_path) as Texture2D
	if tex == null:
		var abs_path := ProjectSettings.globalize_path(res_path)
		if FileAccess.file_exists(abs_path):
			var img := Image.load_from_file(abs_path)
			if img != null and not img.is_empty():
				tex = ImageTexture.create_from_image(img)
	return tex


static func get_supermarket_yard_tex() -> Texture2D:
	if not _sm_yard_loaded:
		_sm_yard_loaded = true
		_sm_yard_tex = _load_tex_with_fallback(SUPERMARKET_YARD_PATH)
	return _sm_yard_tex


static func get_blighted_grass_tex() -> Texture2D:
	if not _blighted_grass_loaded:
		_blighted_grass_loaded = true
		_blighted_grass_tex = _load_tex_with_fallback(BLIGHTED_GRASS_TURF_PATH)
	return _blighted_grass_tex


static func get_muddy_tracks_tex() -> Texture2D:
	if not _muddy_tracks_loaded:
		_muddy_tracks_loaded = true
		_muddy_tracks_tex = _load_tex_with_fallback(MUDDY_TRACKS_TURF_PATH)
	return _muddy_tracks_tex


static func get_stained_concrete_tex() -> Texture2D:
	if not _stained_concrete_loaded:
		_stained_concrete_loaded = true
		_stained_concrete_tex = _load_tex_with_fallback(STAINED_CONCRETE_TURF_PATH)
	return _stained_concrete_tex


static func get_supermarket_building_tex() -> Texture2D:
	if not _sm_bld_loaded:
		_sm_bld_loaded = true
		_sm_bld_tex = _load_tex_with_fallback(SUPERMARKET_BUILDING_PATH)
	return _sm_bld_tex


static func get_supermarket_landmark_tex() -> Texture2D:
	return get_supermarket_yard_tex()
