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
const DST_GRASS_TURF_PATH := "res://assets/material_tileset/dst_classic/turf/turf_grass.png"
const DST_COBBLESTONE_TURF_PATH := "res://assets/material_tileset/dst_classic/turf/turf_cobblestone.png"
const DST_MUDDY_TRAIL_TURF_PATH := "res://assets/material_tileset/dst_classic/turf/turf_muddy_trail.png"
const DST_CRACKED_STONE_TURF_PATH := "res://assets/material_tileset/dst_classic/turf/turf_cracked_stone.png"
const DST_WOOD_PLANKS_TURF_PATH := "res://assets/material_tileset/dst_classic/turf/turf_wood_planks_tileable.png"
const EVERGREEN_TREE_PATH := "res://assets/material_tileset/dst_classic/props/prop_evergreen_tree.png"
const BERRY_BUSH_PATH := "res://assets/material_tileset/dst_classic/props/prop_berry_bush.png"
const BOULDER_PATH := "res://assets/material_tileset/dst_classic/props/prop_boulder.png"
const CRACKED_ASPHALT_TURF_PATH := "res://assets/material_tileset/zombie_apocalypse/turf/turf_cracked_asphalt.png"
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
static var _dst_grass_tex: Texture2D = null
static var _dst_grass_loaded: bool = false
static var _dst_cobblestone_tex: Texture2D = null
static var _dst_cobblestone_loaded: bool = false
static var _dst_muddy_trail_tex: Texture2D = null
static var _dst_muddy_trail_loaded: bool = false
static var _dst_cracked_stone_tex: Texture2D = null
static var _dst_cracked_stone_loaded: bool = false
static var _dst_wood_planks_tex: Texture2D = null
static var _dst_wood_planks_loaded: bool = false
static var _evergreen_tree_tex: Texture2D = null
static var _evergreen_tree_loaded: bool = false
static var _berry_bush_tex: Texture2D = null
static var _berry_bush_loaded: bool = false
static var _boulder_tex: Texture2D = null
static var _boulder_loaded: bool = false
static var _cracked_asphalt_tex: Texture2D = null
static var _cracked_asphalt_loaded: bool = false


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


static func get_dst_grass_tex() -> Texture2D:
	if not _dst_grass_loaded:
		_dst_grass_loaded = true
		_dst_grass_tex = _load_tex_with_fallback(DST_GRASS_TURF_PATH)
	return _dst_grass_tex


static func get_dst_cobblestone_tex() -> Texture2D:
	if not _dst_cobblestone_loaded:
		_dst_cobblestone_loaded = true
		_dst_cobblestone_tex = _load_tex_with_fallback(DST_COBBLESTONE_TURF_PATH)
	return _dst_cobblestone_tex


static func get_dst_muddy_trail_tex() -> Texture2D:
	if not _dst_muddy_trail_loaded:
		_dst_muddy_trail_loaded = true
		_dst_muddy_trail_tex = _load_tex_with_fallback(DST_MUDDY_TRAIL_TURF_PATH)
	return _dst_muddy_trail_tex


static func get_dst_cracked_stone_tex() -> Texture2D:
	if not _dst_cracked_stone_loaded:
		_dst_cracked_stone_loaded = true
		_dst_cracked_stone_tex = _load_tex_with_fallback(DST_CRACKED_STONE_TURF_PATH)
	return _dst_cracked_stone_tex


static func get_dst_wood_planks_tex() -> Texture2D:
	if not _dst_wood_planks_loaded:
		_dst_wood_planks_loaded = true
		_dst_wood_planks_tex = _load_tex_with_fallback(DST_WOOD_PLANKS_TURF_PATH)
	return _dst_wood_planks_tex


static func get_evergreen_tree_tex() -> Texture2D:
	if not _evergreen_tree_loaded:
		_evergreen_tree_loaded = true
		_evergreen_tree_tex = _load_tex_with_fallback(EVERGREEN_TREE_PATH)
	return _evergreen_tree_tex


static func get_berry_bush_tex() -> Texture2D:
	if not _berry_bush_loaded:
		_berry_bush_loaded = true
		_berry_bush_tex = _load_tex_with_fallback(BERRY_BUSH_PATH)
	return _berry_bush_tex


static func get_boulder_tex() -> Texture2D:
	if not _boulder_loaded:
		_boulder_loaded = true
		_boulder_tex = _load_tex_with_fallback(BOULDER_PATH)
	return _boulder_tex


static func get_cracked_asphalt_tex() -> Texture2D:
	if not _cracked_asphalt_loaded:
		_cracked_asphalt_loaded = true
		_cracked_asphalt_tex = _load_tex_with_fallback(CRACKED_ASPHALT_TURF_PATH)
	return _cracked_asphalt_tex


static func get_supermarket_building_tex() -> Texture2D:
	if not _sm_bld_loaded:
		_sm_bld_loaded = true
		_sm_bld_tex = _load_tex_with_fallback(SUPERMARKET_BUILDING_PATH)
	return _sm_bld_tex


static func get_supermarket_landmark_tex() -> Texture2D:
	return get_supermarket_yard_tex()
