class_name WorldTurfRenderer
extends RefCounted
## Zone-aware multi-turf renderer for Zombie Apocalypse ground tiles:
## - Around buildings (<= 2m): turf_stained_concrete.png
## - Along roads/bridges (<= 2m): turf_muddy_tracks.png
## - Open fields: turf_blighted_grass.png with per-4x4m block rotation to reduce repetition.

const IsoConst = preload("res://src/world/render/world_iso_constants.gd")
const BuildingRenderer = preload("res://src/world/render/world_building_renderer.gd")

const ZONE_GRASS := 0
const ZONE_MUD := 1
const ZONE_CONCRETE := 2

const ZONE_UV_BOUNDS := [
	[0.086, 0.832, 0.134, 0.742], # ZONE_GRASS: turf_blighted_grass.png
	[0.060, 0.840, 0.060, 0.880], # ZONE_MUD: turf_muddy_tracks.png
	[0.050, 0.900, 0.050, 0.900], # ZONE_CONCRETE: turf_stained_concrete.png
]


static func _make_layer() -> Dictionary:
	return {
		"pts": PackedVector2Array(),
		"uvs": PackedVector2Array(),
		"cols": PackedColorArray(),
		"idx": PackedInt32Array(),
	}


static func new_batch() -> Dictionary:
	return {
		"layers": [_make_layer(), _make_layer(), _make_layer()],
		"textures": [
			IsoConst.get_blighted_grass_tex(),
			IsoConst.get_muddy_tracks_tex(),
			IsoConst.get_stained_concrete_tex(),
		],
	}


static func classify_zone(grid_chunks: Array[PackedByteArray], min_cx: int, max_cx: int, min_cy: int, max_cy: int, grid_w: int, tx: int, ty: int) -> int:
	var near_road := false
	for dy in range(-2, 3):
		var ny := ty + dy
		var cy := floori(float(ny) / float(ChunkData.SIZE))
		if cy < min_cy or cy > max_cy:
			continue
		var ly := posmod(ny, ChunkData.SIZE)
		var row_off := (cy - min_cy) * grid_w
		for dx in range(-2, 3):
			if dx == 0 and dy == 0:
				continue
			var nx := tx + dx
			var cx := floori(float(nx) / float(ChunkData.SIZE))
			if cx < min_cx or cx > max_cx:
				continue
			var bytes: PackedByteArray = grid_chunks[row_off + (cx - min_cx)]
			if bytes.is_empty():
				continue
			var lx := posmod(nx, ChunkData.SIZE)
			var nt: int = bytes[(ly << 6) | lx]
			if nt == ChunkData.TileType.WALL or nt == ChunkData.TileType.DOOR_CLOSED or nt == ChunkData.TileType.DOOR_OPEN or nt == ChunkData.TileType.FLOOR:
				return ZONE_CONCRETE
			if nt == ChunkData.TileType.ROAD or nt == ChunkData.TileType.BRIDGE:
				near_road = true
	return ZONE_MUD if near_road else ZONE_GRASS


static func _rotate_uv_quad(qx: float, qy: float, block_rot: int) -> Array[Vector2]:
	var corners := [
		Vector2(qx, qy),
		Vector2(qx + 0.25, qy),
		Vector2(qx + 0.25, qy + 0.25),
		Vector2(qx, qy + 0.25),
	]
	var out: Array[Vector2] = []
	for p: Vector2 in corners:
		match block_rot & 3:
			1:
				out.append(Vector2(1.0 - p.y, p.x))
			2:
				out.append(Vector2(1.0 - p.x, 1.0 - p.y))
			3:
				out.append(Vector2(p.y, 1.0 - p.x))
			_:
				out.append(p)
	return out


static func append_tile(batch: Dictionary, zone: int, lx: int, ly: int, tx: int, ty: int, rot: int) -> bool:
	var textures: Array = batch["textures"]
	if textures[zone] == null:
		return false
	var layer: Dictionary = (batch["layers"] as Array)[zone]
	var pts: PackedVector2Array = layer["pts"]
	var uvs: PackedVector2Array = layer["uvs"]
	var cols: PackedColorArray = layer["cols"]
	var idx: PackedInt32Array = layer["idx"]
	var base_v := pts.size()

	pts.append(BuildingRenderer.proj_canon(float(lx), float(ly), rot))
	pts.append(BuildingRenderer.proj_canon(float(lx + 1), float(ly), rot))
	pts.append(BuildingRenderer.proj_canon(float(lx + 1), float(ly + 1), rot))
	pts.append(BuildingRenderer.proj_canon(float(lx), float(ly + 1), rot))

	var qx := float(tx & 3) * 0.25
	var qy := float(ty & 3) * 0.25
	var block_rot := 0
	if zone == ZONE_GRASS:
		var bx := tx >> 2
		var by := ty >> 2
		var h := absi(bx * 73856093 ^ by * 19349663)
		block_rot = (h >> 3) & 3
	var uv_b: Array = ZONE_UV_BOUNDS[zone]
	var u_min: float = uv_b[0]
	var u_span: float = uv_b[1]
	var v_min: float = uv_b[2]
	var v_span: float = uv_b[3]
	var r_corners := _rotate_uv_quad(qx, qy, block_rot)
	for c: Vector2 in r_corners:
		uvs.append(Vector2(u_min + u_span * c.x, v_min + v_span * c.y))
		cols.append(Color.WHITE)

	idx.append(base_v)
	idx.append(base_v + 1)
	idx.append(base_v + 2)
	idx.append(base_v)
	idx.append(base_v + 2)
	idx.append(base_v + 3)

	layer["pts"] = pts
	layer["uvs"] = uvs
	layer["cols"] = cols
	layer["idx"] = idx
	return true


static func flush_batch(ground_rid: RID, batch: Dictionary) -> void:
	var layers: Array = batch["layers"]
	var textures: Array = batch["textures"]
	for i in layers.size():
		var tex := textures[i] as Texture2D
		if tex == null:
			continue
		var layer: Dictionary = layers[i]
		var idx: PackedInt32Array = layer["idx"]
		if idx.is_empty():
			continue
		RenderingServer.canvas_item_add_triangle_array(
			ground_rid,
			idx,
			layer["pts"],
			layer["cols"],
			layer["uvs"],
			PackedInt32Array(),
			PackedFloat32Array(),
			tex.get_rid()
		)
