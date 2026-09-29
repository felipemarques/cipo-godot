class_name Splash
extends Node3D

## Water thrown up by the hunter: a crown of drops and a column of spray on big impacts, a few drops
## for strokes and steps in the shallows. A small pool of one-shot GPU particle emitters.

const POOL := 6

var _emitters: Array[GPUParticles3D] = []
var _next := 0


func _init() -> void:
	name = "Splash"
	var dot := GradientTexture2D.new()
	dot.fill = GradientTexture2D.FILL_RADIAL
	dot.fill_from = Vector2(0.5, 0.5)
	dot.fill_to = Vector2(0.5, 0.0)
	var g := Gradient.new()
	g.set_color(0, Color(1, 1, 1, 1))
	g.set_color(1, Color(1, 1, 1, 0))
	dot.gradient = g
	dot.width = 32
	dot.height = 32
	var draw := StandardMaterial3D.new()
	draw.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	draw.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	draw.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	draw.albedo_texture = dot
	draw.albedo_color = Color(0.75, 0.74, 0.68, 0.7)
	draw.vertex_color_use_as_albedo = true
	var quad := QuadMesh.new()
	quad.size = Vector2(0.12, 0.12)
	quad.material = draw
	for i in POOL:
		var p := GPUParticles3D.new()
		p.one_shot = true
		p.emitting = false
		p.amount = 160
		p.lifetime = 1.6
		p.explosiveness = 0.92
		p.local_coords = false
		p.draw_pass_1 = quad
		p.visibility_aabb = AABB(Vector3(-8, -2, -8), Vector3(16, 14, 16))
		var m := ParticleProcessMaterial.new()
		m.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_RING
		m.emission_ring_axis = Vector3.UP
		m.emission_ring_radius = 0.5
		m.emission_ring_inner_radius = 0.2
		m.emission_ring_height = 0.05
		m.direction = Vector3.UP
		m.spread = 28.0
		m.gravity = Vector3(0, -9.81, 0)
		m.initial_velocity_min = 2.0
		m.initial_velocity_max = 6.0
		m.scale_min = 0.5
		m.scale_max = 1.6
		m.damping_min = 0.2
		m.damping_max = 0.6
		var fade := Gradient.new()
		fade.set_color(0, Color(1, 1, 1, 1))
		fade.set_color(1, Color(1, 1, 1, 0))
		var ramp := GradientTexture1D.new()
		ramp.gradient = fade
		m.color_ramp = ramp
		p.process_material = m
		add_child(p)
		_emitters.append(p)


func _fire(at: Vector3, count: int, v_min: float, v_max: float, spread: float, radius: float) -> void:
	var p := _emitters[_next]
	_next = (_next + 1) % POOL
	var m: ParticleProcessMaterial = p.process_material
	m.initial_velocity_min = v_min
	m.initial_velocity_max = v_max
	m.spread = spread
	m.emission_ring_radius = radius
	m.emission_ring_inner_radius = radius * 0.4
	p.amount = maxi(8, count)
	p.global_position = at
	p.restart()
	p.emitting = true


## a body hitting the water at `speed` m/s
func impact(at: Vector3, speed: float) -> void:
	var s := clampf(speed / 12.0, 0.3, 2.0)
	_fire(at, int(90 * s), 1.5 * s, 5.5 * s, 22.0, 0.35 + 0.25 * s)
	_fire(at, int(50 * s), 3.0 * s, 8.5 * s, 8.0, 0.15)


## a paddle stroke or a step in the shallows
func small(at: Vector3, size: float) -> void:
	_fire(at, int(24 * size), 0.8, 2.4 * size, 35.0, 0.15)
