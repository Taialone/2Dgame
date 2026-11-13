class_name ChunkKey
extends RefCounted
## Unique identifier for a 64m x 64m chunk within a region and floor.

var region_id: String = "asia_uit_sample"
var cx: int = 0
var cy: int = 0
var floor_id: int = 0


func _init(p_region: String = "asia_uit_sample", p_cx: int = 0, p_cy: int = 0, p_floor: int = 0) -> void:
	region_id = p_region
	cx = p_cx
	cy = p_cy
	floor_id = p_floor


func to_id() -> String:
	return "%s:%d:%d:%d" % [region_id, cx, cy, floor_id]


func equals(other: ChunkKey) -> bool:
	if other == null:
		return false
	return region_id == other.region_id and cx == other.cx and cy == other.cy and floor_id == other.floor_id


func chebyshev_distance(other: ChunkKey) -> int:
	return maxi(absi(cx - other.cx), absi(cy - other.cy))


func origin_east_mm() -> int:
	return cx * 64000


func origin_north_mm() -> int:
	return cy * 64000


func _to_string() -> String:
	return "ChunkKey(%s, %d, %d, f=%d)" % [region_id, cx, cy, floor_id]
