@tool
extends RefCounted
## A draw helper: world -> this atmosphere -> HUD. All motion uses the supplied
## clock, so pause and editor previews remain deterministic. No scene dependencies.

const FRAME := Vector2(1440.0, 900.0)
var _glow: ImageTexture
var _fog: ImageTexture
var _beam: ImageTexture
var _vignette: ImageTexture
var _grain: ImageTexture
var _drops := PackedVector3Array()


func _init() -> void:
	_build_textures()
	var rng := RandomNumberGenerator.new()
	rng.seed = 71046
	for i in 190:
		_drops.append(Vector3(rng.randf_range(-32.0, FRAME.x + 32.0), rng.randf_range(-32.0, FRAME.y + 32.0), rng.randf()))


func draw_effects(canvas: Node2D, elapsed: float, intensity: float, player_screen: Vector2, flashlight_on: bool, aim_direction: Vector2, lamp_positions: Array[Vector2] = [], high_quality: bool = true, world_scale: float = 1.0) -> void:
	var amount := clampf(intensity, 0.0, 1.0)
	var scale_factor := maxf(world_scale, 0.01)
	# The cool veil is deliberately faint: surface detail must remain visible.
	canvas.draw_rect(Rect2(Vector2.ZERO, FRAME), Color(0.08, 0.14, 0.18, 0.045 * amount))
	for index in lamp_positions.size():
		_draw_lamp_light(canvas, lamp_positions[index], elapsed, float(index), amount, scale_factor)
	if flashlight_on:
		_draw_flashlight(canvas, player_screen, aim_direction, amount, scale_factor)
	_draw_mist(canvas, elapsed, amount, high_quality)
	_draw_rain(canvas, elapsed, amount, high_quality)
	if high_quality:
		# A stable, tiny photographic texture; no per-frame allocation or flicker.
		canvas.draw_texture_rect(_grain, Rect2(Vector2.ZERO, FRAME), true, Color(0.62, 0.69, 0.72, 0.027 * amount))
	canvas.draw_texture_rect(_vignette, Rect2(Vector2.ZERO, FRAME), false, Color(1.0, 1.0, 1.0, 0.65 + 0.2 * amount))


func draw_ground_ripples(canvas: Node2D, elapsed: float, intensity: float, puddle_centers: Array[Vector2]) -> void:
	var amount := clampf(intensity, 0.0, 1.0)
	if amount <= 0.0:
		return
	for index in puddle_centers.size():
		for ring in 2:
			var phase := fposmod(elapsed * 0.66 + index * 0.347 + ring * 0.5, 1.0)
			var point: Vector2 = puddle_centers[index] + Vector2(sin(index * 8.1 + ring * 6.1) * 5.0, cos(index * 3.7 + ring) * 2.0)
			var color := Color(0.64, 0.75, 0.76, (1.0 - phase) * 0.22 * amount)
			canvas.draw_set_transform(point, 0.0, Vector2(1.0, 0.42))
			canvas.draw_arc(Vector2.ZERO, 2.0 + phase * 7.0, 0.0, TAU, 20, color, 0.8, true)
			canvas.draw_set_transform(Vector2.ZERO)


func _draw_lamp_light(canvas: Node2D, ground: Vector2, clock: float, phase: float, amount: float, world_scale: float) -> void:
	# The old sodium bulbs breathe slowly rather than flash/strobe.
	var power := 0.94 + 0.04 * sin(clock * 1.8 + phase * 4.0) + 0.02 * sin(clock * 3.9 + phase)
	var bulb := ground + Vector2(20.0, -101.0) * world_scale
	canvas.draw_texture_rect(_glow, Rect2(ground - Vector2(114.0, 44.0) * world_scale, Vector2(228.0, 88.0) * world_scale), false, Color(1.0, 0.72, 0.36, 0.13 * power))
	canvas.draw_texture_rect(_glow, Rect2(bulb - Vector2(49.0, 49.0) * world_scale, Vector2(98.0, 98.0) * world_scale), false, Color(1.0, 0.72, 0.31, 0.25 * power))
	canvas.draw_texture_rect(_glow, Rect2(bulb - Vector2(16.0, 16.0) * world_scale, Vector2(32.0, 32.0) * world_scale), false, Color(1.0, 0.83, 0.50, 0.38 * power))
	# Broken, horizontal reflections read as wet asphalt rather than a solid beam.
	for n in 11:
		var t := float(n) / 11.0
		var center := ground + Vector2(sin(n * 2.7 + phase) * 5.0, 5.0 + t * 49.0) * world_scale
		var width := (7.0 + sin(n * 5.7) * 3.0) * (1.0 - t * 0.65) * world_scale
		var alpha := (1.0 - t) * 0.12 * amount * power
		canvas.draw_line(center - Vector2(width, 0.0), center + Vector2(width, 0.0), Color(0.94, 0.71, 0.36, alpha), world_scale, true)


func _draw_flashlight(canvas: Node2D, player: Vector2, aim: Vector2, amount: float, world_scale: float) -> void:
	var direction := aim.normalized() if aim.length_squared() > 0.001 else Vector2.RIGHT
	var origin := player + Vector2(11.0, -18.0) * world_scale
	canvas.draw_set_transform(origin, direction.angle(), Vector2.ONE * world_scale)
	canvas.draw_texture_rect(_beam, Rect2(0.0, -72.0, 274.0, 144.0), false, Color(0.96, 0.91, 0.72, 0.16 + amount * 0.04))
	canvas.draw_set_transform(Vector2.ZERO)
	canvas.draw_texture_rect(_glow, Rect2(origin - Vector2(20.0, 20.0) * world_scale, Vector2(40.0, 40.0) * world_scale), false, Color(1.0, 0.87, 0.62, 0.11))


func _draw_mist(canvas: Node2D, clock: float, amount: float, high_quality: bool) -> void:
	if amount <= 0.0:
		return
	# Broad feathered strata drift across the street; their edges never wrap visibly.
	var drift := sin(clock * 0.026) * 230.0
	canvas.draw_texture_rect(_fog, Rect2(-260.0 + drift, 128.0 + sin(clock * 0.065) * 19.0, 1780.0, 430.0), false, Color(0.67, 0.78, 0.80, 0.145 * amount))
	if high_quality:
		canvas.draw_texture_rect(_fog, Rect2(-95.0 - drift * 0.65, 447.0 + sin(clock * 0.053 + 2.0) * 16.0, 1720.0, 385.0), false, Color(0.67, 0.74, 0.71, 0.10 * amount))


func _draw_rain(canvas: Node2D, clock: float, amount: float, high_quality: bool) -> void:
	var count := int((190.0 if high_quality else 78.0) * amount)
	for index in count:
		var seed: Vector3 = _drops[index]
		var depth := 0.38 + seed.z * 0.62
		var speed := 270.0 + depth * 220.0
		var gust := 40.0 + sin(clock * 0.19) * 10.0
		var drop := Vector2(fposmod(seed.x - clock * gust * depth + 32.0, FRAME.x + 64.0) - 32.0, fposmod(seed.y + clock * speed + 32.0, FRAME.y + 64.0) - 32.0)
		var streak := Vector2(-3.0 - depth * 4.0, 9.0 + depth * 13.0)
		var shade := Color(0.66, 0.78, 0.83, 0.045 + depth * 0.10)
		canvas.draw_line(drop, drop + streak, shade, 0.65 + depth * 0.55, high_quality)


func _build_textures() -> void:
	# Tiny immutable textures are generated once and shared by every draw call.
	var glow_image := Image.create(96, 96, false, Image.FORMAT_RGBA8)
	for y in 96:
		for x in 96:
			var radius := Vector2((x - 47.5) / 47.5, (y - 47.5) / 47.5).length()
			var alpha := pow(maxf(0.0, 1.0 - radius), 2.6)
			glow_image.set_pixel(x, y, Color(1.0, 1.0, 1.0, alpha))
	_glow = ImageTexture.create_from_image(glow_image)
	var beam_image := Image.create(256, 128, false, Image.FORMAT_RGBA8)
	for y in 128:
		for x in 256:
			var forward := float(x) / 255.0
			var width := 0.035 + forward * 0.85
			var across := absf((float(y) - 63.5) / 63.5)
			var edge := smoothstep(width, width * 0.45, across)
			var fade := smoothstep(1.0, 0.54, forward) * smoothstep(0.0, 0.045, forward)
			beam_image.set_pixel(x, y, Color(1.0, 1.0, 1.0, edge * fade * (0.8 - forward * 0.35)))
	_beam = ImageTexture.create_from_image(beam_image)
	var noise := FastNoiseLite.new()
	noise.seed = 8147
	noise.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	noise.frequency = 0.026
	noise.fractal_octaves = 3
	var fog_image := Image.create(384, 96, false, Image.FORMAT_RGBA8)
	for y in 96:
		for x in 384:
			var uv := Vector2(float(x) / 383.0, float(y) / 95.0)
			var feather := pow(sin(uv.x * PI) * sin(uv.y * PI), 1.35)
			var density := clampf(0.45 + noise.get_noise_2d(x, y * 1.3) * 0.8, 0.0, 1.0)
			fog_image.set_pixel(x, y, Color(1.0, 1.0, 1.0, density * feather))
	_fog = ImageTexture.create_from_image(fog_image)
	var vignette_image := Image.create(256, 160, false, Image.FORMAT_RGBA8)
	for y in 160:
		for x in 256:
			var uv := Vector2(float(x) / 255.0 - 0.5, float(y) / 159.0 - 0.5) * 2.0
			var alpha := smoothstep(0.36, 1.38, uv.length()) * 0.37
			vignette_image.set_pixel(x, y, Color(0.015, 0.032, 0.043, alpha))
	_vignette = ImageTexture.create_from_image(vignette_image)
	var grain_image := Image.create(96, 96, false, Image.FORMAT_RGBA8)
	var rng := RandomNumberGenerator.new()
	rng.seed = 430
	for y in 96:
		for x in 96:
			var gray := rng.randf()
			grain_image.set_pixel(x, y, Color(gray, gray, gray, 1.0))
	_grain = ImageTexture.create_from_image(grain_image)
