class_name WorldPosition
extends RefCounted
## Region-scoped integer millimeter position (zero float jitter at planetary scale).

const TILE_MM := 1000
const CHUNK_TILES := 64
const CHUNK_MM := TILE_MM * CHUNK_TILES

var region_id: String = "asia_uit_sample"
var east_mm: int = 0
var north_mm: int = 0
var floor_id: int = 0


func _init(p_region: String = "asia_uit_sample", p_east_mm: int = 0, p_north_mm: int = 0, p_floor_id: int = 0) -> void:
	region_id = p_region
	east_mm = p_east_mm
	north_mm = p_north_mm
	floor_id = p_floor_id


static func from_meters(p_region: String, east_m: float, north_m: float, p_floor_id: int = 0) -> WorldPosition:
	return WorldPosition.new(p_region, roundi(east_m * float(TILE_MM)), roundi(north_m * float(TILE_MM)), p_floor_id)


static func floor_divmod(value: int, divisor: int) -> Dictionary:
	assert(divisor > 0, "Divisor must be positive")
	@warning_ignore("integer_division")
	var q: int = value / divisor
	var r: int = value % divisor
	if r < 0:
		r += divisor
		q -= 1
	return {"q": q, "r": r}


static func split_axis(position_mm: int) -> Dictionary:
	var tile_split := floor_divmod(position_mm, TILE_MM)
	var tile: int = tile_split["q"]
	var sub_mm: int = tile_split["r"]
	var chunk_split := floor_divmod(tile, CHUNK_TILES)
	var chunk: int = chunk_split["q"]
	var local_tile: int = chunk_split["r"]
	return {
		"chunk": chunk,
		"local_tile": local_tile,
		"sub_mm": sub_mm,
		"tile": tile,
	}


func to_chunk_key() -> ChunkKey:
	var ex := split_axis(east_mm)
	var ny := split_axis(north_mm)
	return ChunkKey.new(region_id, ex["chunk"], ny["chunk"], floor_id)


func to_local_tile() -> Vector2i:
	var ex := split_axis(east_mm)
	var ny := split_axis(north_mm)
	return Vector2i(ex["local_tile"], ny["local_tile"])


func to_tile_coords() -> Vector2i:
	var ex := split_axis(east_mm)
	var ny := split_axis(north_mm)
	return Vector2i(ex["tile"], ny["tile"])


func relative_meters(origin_east_mm: int, origin_north_mm: int) -> Vector2:
	return Vector2(
		float(east_mm - origin_east_mm) / float(TILE_MM),
		float(north_mm - origin_north_mm) / float(TILE_MM)
	)


func distance_meters_to(other: WorldPosition) -> float:
	assert(region_id == other.region_id, "Cross-region distance requires WGS84 projection")
	var dx := float(east_mm - other.east_mm) / float(TILE_MM)
	var dy := float(north_mm - other.north_mm) / float(TILE_MM)
	return sqrt(dx * dx + dy * dy)


func duplicate_pos() -> WorldPosition:
	return WorldPosition.new(region_id, east_mm, north_mm, floor_id)


func to_dict() -> Dictionary:
	return {
		"region_id": region_id,
		"east_mm": east_mm,
		"north_mm": north_mm,
		"floor_id": floor_id,
	}


static func from_dict(data: Dictionary) -> WorldPosition:
	return WorldPosition.new(
		String(data.get("region_id", "asia_uit_sample")),
		int(data.get("east_mm", 0)),
		int(data.get("north_mm", 0)),
		int(data.get("floor_id", 0))
	)
