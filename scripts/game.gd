extends Node3D

## Cipó Livre in Godot: builds the world, runs the hunter, the GTA-style camera and the HUD.
##
## Keyboard/mouse, gamepad (Xbox layout) and, on phones, touch controls all feed the same input
## dictionary the player reads.

const SPRINT_SPEED := 7.6
const STATE_NAMES := {ground = "No chão", air = "No ar", vine = "No cipó", water = "Nadando", climb = "Escalando"}

var quality: Dictionary # derived from the settings: draw distances and sizes
var settings: Settings
var mobile := false
var menu: GameMenu
var jungle: Jungle
var guide: VineGuide
var people: People
var player_vine := 0 # the vine the hunter starts by
var attrs: CameraAttributesPractical
var route: SwingRoute
var forest: Forest
var vines: Vines
var hunter: Hunter
var player: Player
var splash: Splash
var touch: TouchControls
var camera: Camera3D
var sun: DirectionalLight3D
var env: Environment
var water_mat: ShaderMaterial
var mats := {}

var hours := 7.6
var anim_time := 0.0
var paused := false
var pov := false
var playing := false
var ready_to_play := false
var cam := {yaw = 0.0, pitch = 0.16, dist = 3.7, target = null, idle = 0.0, cur_dist = -1.0, fov = 62.0}
var ripples: Array = [] # Vector4(x, z, time, strength)
var big_ripple := Vector4.ZERO
var wind := Vector3(0.8, 0.6, 1.0)
var records := {dive = 0.0, combo = 0, trick = 0, score = 0}
var look_acc := Vector2.ZERO
var zoom_acc := 0.0
var walk_toggle := false
var stroke_t := 0.0
var last_combo := 0
var last_deck := -1
var pending_trick := 0.0
var ui_t := 0.0
var hud := {}
var avg_ms := 16.7
var settle := 0.0
var driven := false # tests step the game themselves
var event_log: Array = [] # every player event, for tests


func _ready() -> void:
	mobile = OS.has_feature("mobile") or "--mobile" in OS.get_cmdline_user_args()
	settings = Settings.new(mobile)
	if "--defaults" in OS.get_cmdline_user_args():
		settings.persist = false
	else:
		settings.load_file()
	quality = _derive()
	hours = settings.values.hour
	if OS.has_feature("mobile"):
		# phones have tiny pixels: scale the whole interface
		get_tree().root.content_scale_factor = clampf(DisplayServer.screen_get_dpi() / 160.0 * 0.75, 1.0, 3.0)
	_setup_input()
	_build_hud()
	jungle = Jungle.new()
	add_child(jungle)
	_status("Tecendo as folhas…")
	await get_tree().process_frame
	await get_tree().process_frame
	await _build_world()
	_load_records()
	menu = GameMenu.new(self, settings, mobile)
	menu.closed.connect(_menu_closed)
	hud.layer.add_child(menu)
	apply_settings()
	ready_to_play = true
	hud.loading.hide()
	hud.start.show()
	hud.start_buttons.show()
	hud.root.theme = menu.theme
	hud.start_buttons.get_child(0).grab_focus()


# ---------- building ----------

func _build_world() -> void:
	var t0 := Time.get_ticks_msec()
	var atlas := await _bake_atlas()
	_status("Moldando o rio…")
	await get_tree().process_frame
	Terrain.build()
	var t1 := Time.get_ticks_msec()

	var leaf_shader: Shader = load("res://shaders/leaves.gdshader")
	for m in [["leaves", 0, quality.lod_near, quality.lod_far], ["far", 1, quality.lod_near, quality.lod_far], ["under", 2, quality.under_range - 15.0, quality.under_range]]:
		var mat := ShaderMaterial.new()
		mat.shader = leaf_shader
		mat.set_shader_parameter("atlas", atlas)
		mat.set_shader_parameter("mode", m[1])
		mat.set_shader_parameter("lod_near", m[2])
		mat.set_shader_parameter("lod_far", m[3])
		mats[m[0]] = mat
	mats.bark = ShaderMaterial.new()
	mats.bark.shader = load("res://shaders/bark.gdshader")
	var terrain_mat := ShaderMaterial.new()
	terrain_mat.shader = load("res://shaders/terrain.gdshader")
	terrain_mat.set_shader_parameter("noise_tex", _noise_texture())
	add_child(Terrain.build_meshes(terrain_mat))

	_status("Fazendo a floresta crescer…")
	await get_tree().process_frame
	route = SwingRoute.new()
	route.plan_trails()
	forest = Forest.new(route, quality, mats)
	var forest_node := Node3D.new()
	forest_node.name = "Forest"
	add_child(forest_node)
	forest.build(forest_node)
	RenderingServer.global_shader_parameter_set("canopy_map", forest.canopy_texture())
	var t2 := Time.get_ticks_msec()

	_status("Acendendo a manhã…")
	await get_tree().process_frame
	_build_water()
	mats.vine = ShaderMaterial.new()
	mats.vine.shader = load("res://shaders/vine.gdshader")
	vines = Vines.new(route, mats.vine)
	add_child(vines)
	hunter = Hunter.new()
	add_child(hunter)
	splash = Splash.new()
	add_child(splash)
	_build_environment()
	camera = Camera3D.new()
	camera.near = 0.12
	camera.far = 2000.0
	camera.fov = 62.0
	add_child(camera)
	camera.make_current()
	if mobile:
		touch = TouchControls.new()
		touch.menu_pressed.connect(open_menu)
		hud.layer.add_child(touch)
	people = People.new(self)
	add_child(people)
	guide = VineGuide.new(self)
	guide.touch = mobile
	hud.root.add_child(guide)
	spawn()
	set_time(hours)
	print("world: atlas+terrain %d ms, forest %d ms, rest %d ms" % [t1 - t0, t2 - t1, Time.get_ticks_msec() - t2])


func _bake_atlas() -> Texture2D:
	var tile: int = quality.atlas
	if DisplayServer.get_name() == "headless":
		var img := Image.create(4, 1, false, Image.FORMAT_RGBA8)
		img.fill(Color(0.1, 0.3, 0.05, 1))
		return ImageTexture.create_from_image(img)
	var vp := SubViewport.new()
	vp.size = Vector2i(tile * 4, tile)
	vp.transparent_bg = true
	vp.render_target_update_mode = SubViewport.UPDATE_ONCE
	var rect := ColorRect.new()
	rect.size = Vector2(tile * 4, tile)
	var mat := ShaderMaterial.new()
	mat.shader = load("res://shaders/leaf_atlas.gdshader")
	rect.material = mat
	vp.add_child(rect)
	add_child(vp)
	await RenderingServer.frame_post_draw
	await RenderingServer.frame_post_draw
	var img := vp.get_texture().get_image()
	vp.queue_free()
	img.convert(Image.FORMAT_RGBA8)
	img.generate_mipmaps()
	return ImageTexture.create_from_image(img)


## tileable value noise, 32 cells across 256 pixels, for the ground shader
func _noise_texture() -> Texture2D:
	var n := FastNoiseLite.new()
	n.noise_type = FastNoiseLite.TYPE_VALUE_CUBIC
	n.frequency = 1.0 / 8.0
	n.fractal_type = FastNoiseLite.FRACTAL_NONE
	var img := n.get_seamless_image(256, 256, false, false, 0.1, true)
	img.generate_mipmaps()
	return ImageTexture.create_from_image(img)


## the river surface: a grid only where there is (or could be) water
func _build_water() -> void:
	var verts := PackedVector3Array()
	var N := Terrain.RES
	var W := N + 1
	var H := Terrain.heights
	var y := Terrain.WATER_LEVEL
	for j in N:
		for i in N:
			var lo := minf(minf(H[j * W + i], H[j * W + i + 1]), minf(H[(j + 1) * W + i], H[(j + 1) * W + i + 1]))
			if lo > y + 0.05:
				continue
			var x0 := -Terrain.WORLD_HALF + i * Terrain.STEP
			var z0 := -Terrain.WORLD_HALF + j * Terrain.STEP
			var x1 := x0 + Terrain.STEP
			var z1 := z0 + Terrain.STEP
			verts.append_array([Vector3(x0, y, z0), Vector3(x1, y, z0), Vector3(x0, y, z1), Vector3(x1, y, z0), Vector3(x1, y, z1), Vector3(x0, y, z1)])
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	water_mat = ShaderMaterial.new()
	water_mat.shader = load("res://shaders/water.gdshader")
	mesh.surface_set_material(0, water_mat)
	var mi := MeshInstance3D.new()
	mi.name = "River"
	mi.mesh = mesh
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)


func _build_environment() -> void:
	env = Environment.new()
	env.background_mode = Environment.BG_SKY
	var sky_mat := PhysicalSkyMaterial.new()
	sky_mat.rayleigh_coefficient = 2.0
	sky_mat.mie_coefficient = 0.006
	sky_mat.mie_eccentricity = 0.8
	sky_mat.turbidity = 8.0
	sky_mat.sun_disk_scale = 1.2
	sky_mat.ground_color = Color(0.1, 0.12, 0.08)
	sky_mat.energy_multiplier = 1.0
	var sky := Sky.new()
	sky.sky_material = sky_mat
	sky.radiance_size = Sky.RADIANCE_SIZE_128
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.ambient_light_sky_contribution = 1.0
	env.ambient_light_energy = 0.8
	env.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
	env.tonemap_mode = Environment.TONE_MAPPER_ACES
	env.tonemap_exposure = 1.0
	env.tonemap_white = 6.0
	env.ssao_enabled = not mobile
	env.ssao_radius = 1.2
	env.ssao_intensity = 2.0
	env.glow_enabled = true
	env.glow_intensity = 0.25
	env.glow_bloom = 0.03
	env.glow_hdr_threshold = 1.5
	for level in 7:
		env.set_glow_level(level, 1.0 if level >= 2 and level <= 4 else 0.0)
	env.fog_enabled = true
	env.fog_mode = Environment.FOG_MODE_EXPONENTIAL
	env.fog_light_color = Color(0.42, 0.5, 0.46)
	env.fog_density = 0.0028
	env.fog_sky_affect = 0.0
	env.fog_sun_scatter = 0.15
	env.fog_aerial_perspective = 0.5
	env.fog_height = 5.0
	env.fog_height_density = 0.006
	# switched on by the settings (Forward+ only)
	env.volumetric_fog_density = 0.0035
	env.volumetric_fog_albedo = Color(0.85, 0.92, 0.85)
	env.volumetric_fog_anisotropy = 0.7
	env.volumetric_fog_length = 90.0
	env.volumetric_fog_sky_affect = 0.0
	env.volumetric_fog_ambient_inject = 0.1
	var we := WorldEnvironment.new()
	we.environment = env
	attrs = CameraAttributesPractical.new()
	attrs.auto_exposure_enabled = true
	attrs.auto_exposure_scale = 0.22
	attrs.auto_exposure_speed = 1.2
	attrs.auto_exposure_min_sensitivity = 60.0
	attrs.auto_exposure_max_sensitivity = 1600.0
	we.camera_attributes = attrs
	add_child(we)
	sun = DirectionalLight3D.new()
	sun.shadow_enabled = true
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS
	sun.directional_shadow_max_distance = quality.shadow_distance
	sun.directional_shadow_blend_splits = true
	sun.shadow_bias = 0.04
	sun.shadow_normal_bias = 1.5
	sun.light_volumetric_fog_energy = 1.4
	sun.light_angular_distance = 0.5
	add_child(sun)


# ---------- settings ----------

## draw distances and sizes that follow from the quality settings
func _derive() -> Dictionary:
	var s := settings.values
	var leaf: float = s.leaf_dist
	var shadow: Array = Settings.SHADOWS[s.shadows]
	return {name = "mobile" if mobile else "desktop", lod_far = leaf, lod_near = leaf - 30.0, bark_near = maxf(50.0, leaf - 20.0),
		bark_range = leaf * 2.0, under_range = clampf(leaf * 0.5, 30.0, 75.0), shadow_distance = shadow[1] if shadow.size() > 0 else 50.0,
		atlas = 256 if mobile else 512, ssr_steps = Settings.WATER_STEPS[s.water]}


## push the settings into the world; `key` names the one that changed ("" applies everything)
func apply_settings(key := "") -> void:
	var s := settings.values
	var all := key == ""
	quality = _derive()
	# light
	if all or key == "hour":
		set_time(s.hour)
	env.tonemap_exposure = pow(2.0, s.brightness)
	attrs.auto_exposure_enabled = s.auto_exposure
	env.adjustment_enabled = true
	env.adjustment_contrast = s.contrast
	env.adjustment_saturation = s.saturation
	env.fog_density = 0.0028 * s.fog
	env.fog_height_density = 0.006 * s.fog
	env.volumetric_fog_density = 0.0035 * s.fog
	env.fog_sun_scatter = 0.15 * s.sunrays
	sun.light_volumetric_fog_energy = 1.4 * s.sunrays
	wind.z = s.wind
	# game
	jungle.set_enabled(s.sound, s.volume)
	if all or key == "npcs":
		people.set_count(s.npcs)
	guide.glow = s.vine_glow
	guide.markers = s.vine_markers
	mats.vine.set_shader_parameter("glow_on", 1.0 if s.vine_glow else 0.0)
	hud.stats.visible = s.hud
	if not mobile and (all or key == "fullscreen"):
		DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_FULLSCREEN if s.fullscreen else DisplayServer.WINDOW_MODE_WINDOWED)
	# image
	var vp := get_viewport()
	var aa: String = s.aa
	vp.msaa_3d = Viewport.MSAA_2X if aa == "msaa2" else (Viewport.MSAA_4X if aa == "msaa4" else Viewport.MSAA_DISABLED)
	# FSR and TAA exist only in the Forward+ renderer; phones scale with a plain bilinear filter
	var fplus := RenderingServer.get_current_rendering_method() == "forward_plus"
	vp.use_taa = aa == "taa" and fplus
	if fplus:
		vp.scaling_3d_mode = Viewport.SCALING_3D_MODE_FSR2 if aa == "fsr2" else Viewport.SCALING_3D_MODE_FSR
	else:
		vp.scaling_3d_mode = Viewport.SCALING_3D_MODE_BILINEAR
	if all or key in ["scale", "dynamic", "aa"]:
		vp.scaling_3d_scale = s.scale
		settle = 0.0
	Engine.max_fps = s.fps_limit
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_ENABLED if s.vsync else DisplayServer.VSYNC_DISABLED)
	# light and shadow
	var sh: Array = Settings.SHADOWS[s.shadows]
	sun.shadow_enabled = sh.size() > 0
	if sh.size() > 0:
		sun.directional_shadow_mode = sh[0]
		sun.directional_shadow_max_distance = sh[1]
		RenderingServer.directional_shadow_atlas_set_size(sh[2], true)
		RenderingServer.directional_soft_shadow_filter_set_quality(sh[3])
	env.ssao_enabled = s.ssao and not mobile
	env.volumetric_fog_enabled = s.volumetric and not mobile
	env.glow_enabled = s.glow
	water_mat.set_shader_parameter("ssr_steps", quality.ssr_steps)
	water_mat.set_shader_parameter("step_grow", 1.24 if quality.ssr_steps >= 24 else 1.36)
	# the forest
	for m in [["leaves", quality.lod_near, quality.lod_far], ["far", quality.lod_near, quality.lod_far], ["under", quality.under_range - 15.0, quality.under_range]]:
		mats[m[0]].set_shader_parameter("lod_near", m[1])
		mats[m[0]].set_shader_parameter("lod_far", m[2])
	if all or key in ["leaf_dist", "shadows"]:
		forest.apply_ranges(quality.lod_far, quality.bark_near, quality.bark_range, quality.under_range, quality.shadow_distance)
	if all or key in ["forest", "plants"]:
		forest.apply_density(s.forest, s.plants)
		player.set_trunks(forest.trunks)
		people.share_cells(player.cells)
		RenderingServer.global_shader_parameter_set("canopy_map", forest.canopy_texture())


func open_menu() -> void:
	if menu == null or menu.visible:
		return
	paused = true
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	if touch != null:
		touch.hide()
	hud.start.hide()
	menu.open()


func _menu_closed() -> void:
	paused = false
	if not playing:
		hud.start.show()
	elif touch != null:
		touch.show()
	else:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


# ---------- time of day ----------

static func sun_direction(h: float) -> Vector3:
	var day := (h - 6.0) / 12.0 # 0 sunrise, 1 sunset
	var el := maxf(-0.05, sin(PI * day)) * deg_to_rad(62.0) + 0.02
	var az := PI * day
	var c := cos(el)
	return Vector3(cos(az) * c, sin(el), -sin(az) * c * 0.75 - 0.25 * c).normalized()


func set_time(h: float) -> void:
	hours = clampf(h, 6.2, 17.8)
	settings.values.hour = hours
	var d := sun_direction(hours)
	sun.look_at_from_position(Vector3.ZERO, -d, Vector3.UP if absf(d.y) < 0.99 else Vector3.BACK)
	# sunlight through the air: red passes, blue scatters away at low sun
	var air_mass := 1.0 / maxf(d.y + 0.15 * pow(maxf(0.0, 1.0 - d.y), 6.0), 0.03)
	var tau := Vector3(0.022, 0.05, 0.12) + Vector3.ONE * 0.03
	var tr := Vector3(exp(-tau.x * air_mass), exp(-tau.y * air_mass), exp(-tau.z * air_mass))
	sun.light_color = Color(tr.x, tr.y, tr.z)
	sun.light_energy = 2.6 * Terrain.ss(-0.02, 0.12, d.y)
	water_mat.set_shader_parameter("sun_dir", d)
	water_mat.set_shader_parameter("sun_color", tr * sun.light_energy * 2.0)
	water_mat.set_shader_parameter("ambient", Vector3(0.25, 0.32, 0.4) * (0.4 + 0.6 * Terrain.ss(0.0, 0.5, d.y)))
	# only used where the reflected sky is off screen
	water_mat.set_shader_parameter("sky_horizon", Vector3(0.5, 0.55, 0.6) * (0.3 + 0.7 * Terrain.ss(0.0, 0.4, d.y)))
	water_mat.set_shader_parameter("sky_zenith", Vector3(0.18, 0.3, 0.55) * (0.3 + 0.7 * Terrain.ss(0.0, 0.4, d.y)))


# ---------- the game ----------

## start on the forest floor facing a liana that swings out over the river
func spawn() -> void:
	var best := -1
	var best_score := INF
	for k in route.count:
		var a := route.anchors[k]
		if Terrain.height(a.x, a.z) < Terrain.WATER_LEVEL + 0.5:
			continue
		# the next vine should be over (or across) the water
		var n := route.anchors[(k + 1) % route.count]
		var s := absf(a.z - Terrain.river_center(a.x)) + absf(n.z - Terrain.river_center(n.x)) * 0.5
		if s < best_score:
			best_score = s
			best = k
	var a := route.anchors[best]
	var h: float = route.headings[best]
	var f := Vector3(sin(h), 0, cos(h))
	player_vine = best
	player = Player.new(vines, forest.trunks, a - f * 3.2, h, route)
	if people != null:
		people.share_cells(player.cells)
	cam = {yaw = h, pitch = 0.16, dist = 3.7, target = null, idle = 0.0, cur_dist = -1.0, fov = 62.0}
	vines.reset()


func _process(delta: float) -> void:
	if not ready_to_play or driven:
		return
	_adapt(delta)
	step(minf(delta, 0.1), _read_input() if playing else _no_input())


## dynamic resolution: render the 3D scene with fewer pixels (FSR upscales it) while frames run long
func _adapt(delta: float) -> void:
	avg_ms = avg_ms * 0.94 + delta * 1000.0 * 0.06
	settle += delta
	if settle < 1.5 or not settings.values.dynamic or menu.visible:
		return
	# aim for the frame rate cap (60 without one), never above the chosen resolution
	var budget := 1000.0 / float(settings.values.fps_limit if settings.values.fps_limit > 0 else 60)
	var top: float = settings.values.scale
	var vp := get_viewport()
	if avg_ms > budget * 1.2 and vp.scaling_3d_scale > 0.5:
		vp.scaling_3d_scale = maxf(0.5, vp.scaling_3d_scale - 0.1)
		settle = 0.0
	elif avg_ms < budget * 1.05 and vp.scaling_3d_scale < top:
		vp.scaling_3d_scale = minf(top, vp.scaling_3d_scale + 0.05)
		settle = 0.0


## one frame of the game with the given controls (tests drive this directly)
func step(dt: float, input: Dictionary) -> void:
	var slow := 0.3 if settings.values.slow and not driven else 1.0
	var sdt := 0.0 if paused else dt * slow
	anim_time += sdt
	var st: Dictionary = player.update(sdt, input, cam.yaw, cam.pitch) if sdt > 0.0 else player.state()
	hunter.pose(st, pov)
	var holds := [{vine = player.vine.idx, point = player.vine.g, radius = player.vine.r}] if player.mode == "vine" else []
	people.update(sdt, camera)
	holds.append_array(people.holds())
	vines.eye = camera.global_position
	vines.step(sdt, holds, wind, anim_time)
	guide.update(dt)
	_events()
	_river_life(sdt)
	_camera(dt, input)
	RenderingServer.global_shader_parameter_set("focus", Vector4(hunter.center.x, hunter.center.y, hunter.center.z, 0.0 if pov else 1.0))
	RenderingServer.global_shader_parameter_set("wind", Vector4(wind.x, wind.y, wind.z, 0.0))
	water_mat.set_shader_parameter("time", anim_time)
	var list := PackedVector4Array([big_ripple])
	for r in ripples:
		list.append(r)
	while list.size() < 4:
		list.append(Vector4.ZERO)
	water_mat.set_shader_parameter("ripples", list)
	hunter.material.set_shader_parameter("wet", player.wet)
	var spd: float = (player.vine.v if player.mode == "vine" else player.vel).length()
	jungle.update(dt, spd, 1.0 if pov else 0.6, camera.global_transform)
	_hud(dt)


func _events() -> void:
	var P := hunter.pelvis
	for ev in player.events:
		if driven:
			event_log.append(ev)
		if ev is String:
			jungle.play(ev)
			continue
		match ev.type:
			"splash":
				jungle.play("splash" if ev.speed > 6.0 else "paddle", clampf(ev.speed / 10.0, 0.4, 1.0))
				splash.impact(ev.at, maxf(3.0, ev.speed))
				big_ripple = Vector4(ev.at.x, ev.at.z, anim_time, clampf(ev.speed / 14.0, 0.3, 1.2))
				if ev.height > 1.0:
					_dive(ev.height)
			"step":
				jungle.step(ev.speed, ev.wet)
				if ev.wet:
					splash.small(Vector3(P.x, Terrain.WATER_LEVEL, P.z), 0.4)
			"trick":
				_trick(ev)
	player.events.clear()


## the river around the swimmer
func _river_life(sdt: float) -> void:
	if sdt <= 0.0 or player.mode != "water":
		return
	var P := hunter.pelvis
	var moving := Vector2(player.vel.x, player.vel.z).length() > 0.35
	stroke_t += sdt
	if moving and stroke_t > 0.67:
		stroke_t = 0.0
		var f := player.forward
		var side := 0.25 if randf() < 0.5 else -0.25
		var at := Vector3(P.x + player.body_up.x * 1.2 + f.z * side, Terrain.WATER_LEVEL, P.z + player.body_up.z * 1.2 - f.x * side)
		splash.small(at, 0.8)
		_ripple(at.x, at.z, 0.3)
		jungle.play("paddle", 0.6)
	elif not moving and randf() < sdt * 1.2:
		_ripple(P.x, P.z, 0.12)


func _ripple(x: float, z: float, strength: float) -> void:
	ripples.append(Vector4(x, z, anim_time, strength))
	if ripples.size() > 3:
		ripples.pop_front()


## Third-person camera in the style of an action game: over the right shoulder, drifting back behind
## the hunter when you move without touching the mouse, pulled in by trunks and the ground, with a
## wider view when sprinting and a kick on hard landings. Or the hunter's own eyes.
func _camera(dt: float, input: Dictionary) -> void:
	var p := player
	var looked: bool = input.look != Vector2.ZERO
	var sens: float = settings.values.sensitivity
	cam.yaw -= input.look.x * 0.0025 * sens
	cam.pitch = clampf(cam.pitch + input.look.y * 0.0022 * sens * (-1.0 if settings.values.invert_y else 1.0), -0.6, 1.25)
	cam.dist = clampf(cam.dist * exp(input.zoom * 0.001), 2.2, 16.0)
	cam.idle = 0.0 if looked else cam.idle + dt
	# recentre behind the hunter while he moves and the camera is left alone
	var moving := (p.mode == "ground" and p.speed > 1.2) or (p.mode == "water" and p.swim > 0.5)
	if moving and cam.idle > 1.0 and not pov:
		var d := wrapf(p.yaw - cam.yaw, -PI, PI)
		if absf(d) < 2.6:
			cam.yaw += d * (1.0 - exp(-1.4 * Terrain.ss(1.0, 2.0, cam.idle) * dt))
		cam.pitch = lerpf(cam.pitch, 0.18, 1.0 - exp(-0.8 * dt))
	var want := hunter.center + Vector3(0, 0.42, 0)
	# follow tightly sideways, a little softer in height so strides and landings do not jolt
	if cam.target == null:
		cam.target = want
	var tg: Vector3 = cam.target
	var kx := 1.0 - exp(-18.0 * dt)
	tg = Vector3(lerpf(tg.x, want.x, kx), lerpf(tg.y, want.y, 1.0 - exp(-9.0 * dt)), lerpf(tg.z, want.z, kx))
	cam.target = tg
	var dir := Vector3(sin(cam.yaw) * cos(cam.pitch), -sin(cam.pitch), cos(cam.yaw) * cos(cam.pitch))
	var right := Vector3(-cos(cam.yaw), 0, sin(cam.yaw))
	var pos: Vector3
	var look: Vector3
	var fov: float
	var spd: float = (p.vine.v if p.mode == "vine" else p.vel).length()
	if pov:
		pos = hunter.head_pos + hunter.head_fwd * 0.22 + Vector3(0, 0.06, 0)
		look = pos + dir
		fov = 80.0
	else:
		var shoulder := 0.5 if p.mode == "ground" or p.mode == "water" or p.mode == "climb" else 0.3
		var dist: float = cam.dist * (1.6 if p.mode == "vine" else (1.35 if p.mode == "air" else (1.15 if p.mode == "ground" and p.speed > 6.0 else 1.0)))
		var pivot := tg + right * shoulder
		# pull in when a trunk or the ground is between the hunter and the camera
		var free := dist
		for i in range(1, 21):
			var d := dist * i / 20.0
			var q := pivot - dir * d
			if p.blocked(q) or q.y < p.support(q.x, q.z, tg.y - 1.2) + 0.25:
				free = maxf(0.6, d - 0.35)
				break
		if cam.cur_dist < 0.0 or free < cam.cur_dist:
			cam.cur_dist = free
		else:
			cam.cur_dist = lerpf(cam.cur_dist, free, 1.0 - exp(-3.0 * dt))
		pos = pivot - dir * cam.cur_dist
		look = pivot + dir * 4.0
		var sprint := Terrain.ss(5.0, SPRINT_SPEED, p.speed) if p.mode == "ground" else 0.0
		fov = 60.0 + 9.0 * sprint + (0.0 if p.mode == "ground" else minf(12.0, spd * 0.6))
	# landing kick
	if p.shake > 0.0:
		var s := p.shake * p.shake * 0.12
		pos += Vector3((randf() - 0.5) * s, -s * 0.8, (randf() - 0.5) * s)
	pos.y = maxf(pos.y, maxf(Terrain.WATER_LEVEL + (1.1 if p.mode == "water" and not pov else 0.3), p.support(pos.x, pos.z, tg.y - 1.2) + 0.3))
	cam.fov = lerpf(cam.fov, fov, 1.0 - exp(-4.0 * dt))
	camera.fov = cam.fov
	camera.near = 0.05 if pov else 0.12
	camera.look_at_from_position(pos, look, Vector3.UP)


# ---------- input ----------

func _setup_input() -> void:
	var keys := {
		move_left = [KEY_A, KEY_LEFT], move_right = [KEY_D, KEY_RIGHT], move_forward = [KEY_W, KEY_UP], move_back = [KEY_S, KEY_DOWN],
		run = [KEY_SHIFT], walk = [KEY_ALT], jump = [KEY_SPACE], grab = [KEY_E], down = [KEY_Q],
		pov = [KEY_V], respawn = [KEY_R], pause = [KEY_P], hour_down = [KEY_BRACKETLEFT], hour_up = [KEY_BRACKETRIGHT],
		walk_toggle = [KEY_C], hide_hud = [KEY_H], start = [KEY_ENTER], fullscreen = [KEY_F11],
		menu = [KEY_ESCAPE], slow = [KEY_T], sound = [KEY_M],
	}
	var pads := {jump = [JOY_BUTTON_A], grab = [JOY_BUTTON_X, JOY_BUTTON_RIGHT_SHOULDER], down = [JOY_BUTTON_B, JOY_BUTTON_LEFT_SHOULDER],
		run = [JOY_BUTTON_LEFT_STICK], pov = [JOY_BUTTON_RIGHT_STICK], respawn = [JOY_BUTTON_BACK], start = [JOY_BUTTON_START],
		menu = [JOY_BUTTON_START], tab_next = [JOY_BUTTON_RIGHT_SHOULDER], tab_prev = [JOY_BUTTON_LEFT_SHOULDER]}
	var axes := {move_left = [JOY_AXIS_LEFT_X, -1.0], move_right = [JOY_AXIS_LEFT_X, 1.0], move_forward = [JOY_AXIS_LEFT_Y, -1.0], move_back = [JOY_AXIS_LEFT_Y, 1.0],
		look_left = [JOY_AXIS_RIGHT_X, -1.0], look_right = [JOY_AXIS_RIGHT_X, 1.0], look_up = [JOY_AXIS_RIGHT_Y, -1.0], look_down = [JOY_AXIS_RIGHT_Y, 1.0],
		run_trigger = [JOY_AXIS_TRIGGER_RIGHT, 1.0]}
	for action in keys:
		if not InputMap.has_action(action):
			InputMap.add_action(action, 0.2)
		for k in keys[action]:
			var e := InputEventKey.new()
			e.physical_keycode = k
			InputMap.action_add_event(action, e)
	for action in pads:
		if not InputMap.has_action(action):
			InputMap.add_action(action, 0.2)
		for b in pads[action]:
			var e := InputEventJoypadButton.new()
			e.button_index = b
			InputMap.action_add_event(action, e)
	for action in axes:
		if not InputMap.has_action(action):
			InputMap.add_action(action, 0.15)
		var e := InputEventJoypadMotion.new()
		e.axis = axes[action][0]
		e.axis_value = axes[action][1]
		InputMap.action_add_event(action, e)


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		look_acc += event.relative
	elif event is InputEventMouseButton and event.pressed:
		if event.button_index == MOUSE_BUTTON_WHEEL_UP:
			zoom_acc -= 120.0
		elif event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			zoom_acc += 120.0
		elif event.button_index == MOUSE_BUTTON_LEFT and touch == null and not menu.visible:
			if not playing and ready_to_play:
				_play()
			elif playing:
				Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	if not ready_to_play or menu.visible:
		return
	if event.is_action_pressed("menu") and playing:
		open_menu()
	elif event.is_action_pressed("start") and not playing:
		_play()
	elif event.is_action_pressed("pov"):
		pov = not pov
	elif event.is_action_pressed("respawn"):
		spawn()
	elif event.is_action_pressed("pause"):
		paused = not paused
	elif event.is_action_pressed("hour_down"):
		set_time(hours - 0.25)
		settings.save_file()
	elif event.is_action_pressed("hour_up"):
		set_time(hours + 0.25)
		settings.save_file()
	elif event.is_action_pressed("walk_toggle"):
		walk_toggle = not walk_toggle
	elif event.is_action_pressed("hide_hud"):
		_flip("hud")
	elif event.is_action_pressed("fullscreen"):
		_flip("fullscreen")
	elif event.is_action_pressed("slow"):
		_flip("slow")
	elif event.is_action_pressed("sound"):
		_flip("sound")


## a keyboard shortcut for an on/off setting
func _flip(key: String) -> void:
	settings.set_value(key, not settings.values[key])
	apply_settings(key)
	settings.save_file()


func _play() -> void:
	playing = true
	hud.start.hide()
	if touch != null:
		touch.show()
	else:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


func _no_input() -> Dictionary:
	return {move = Vector2.ZERO, run = false, walk = false, jump = false, grab = false, climb = 0.0, look = Vector2.ZERO, zoom = 0.0}


func _read_input() -> Dictionary:
	var move := Input.get_vector("move_left", "move_right", "move_back", "move_forward")
	var pad_look := Input.get_vector("look_left", "look_right", "look_up", "look_down") * 14.0
	var input := {
		move = move,
		run = Input.is_action_pressed("run") or Input.get_action_strength("run_trigger") > 0.3,
		walk = Input.is_action_pressed("walk") or walk_toggle,
		jump = Input.is_action_just_pressed("jump"),
		grab = Input.is_action_just_pressed("grab"),
		climb = (1.0 if Input.is_action_pressed("grab") else 0.0) - (1.0 if Input.is_action_pressed("down") else 0.0),
		look = look_acc + pad_look,
		zoom = zoom_acc,
	}
	look_acc = Vector2.ZERO
	zoom_acc = 0.0
	if touch != null:
		# thumbs and keys together (a phone with a keyboard still works)
		var t := touch.read(player.mode)
		if t.move.length() > 0.05:
			input.move = t.move
		input.run = input.run or t.run
		input.jump = input.jump or t.jump
		input.grab = input.grab or t.grab
		if t.climb != 0.0:
			input.climb = t.climb
		input.look += t.look
	return input


# ---------- HUD ----------

func _label(parent: Node, size: int, color := Color(0.95, 0.93, 0.86)) -> Label:
	var l := Label.new()
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	l.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.7))
	l.add_theme_constant_override("shadow_offset_x", 1)
	l.add_theme_constant_override("shadow_offset_y", 1)
	parent.add_child(l)
	return l


func _build_hud() -> void:
	var layer := CanvasLayer.new()
	add_child(layer)
	hud.layer = layer
	var root := Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.add_child(root)
	hud.root = root

	var stats := VBoxContainer.new()
	stats.position = Vector2(18, 14)
	root.add_child(stats)
	hud.stats = stats
	var title := _label(stats, 22, Color(1.0, 0.8, 0.45))
	title.text = "Cipó Livre"
	hud.lines = []
	for i in 8:
		hud.lines.append(_label(stats, 15))

	var hint := _label(root, 17)
	hint.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	hint.grow_horizontal = Control.GROW_DIRECTION_BOTH
	hint.position.y -= 46
	hud.hint = hint

	var toast := VBoxContainer.new()
	toast.set_anchors_preset(Control.PRESET_CENTER_TOP)
	toast.grow_horizontal = Control.GROW_DIRECTION_BOTH
	toast.position.y = 70
	toast.alignment = BoxContainer.ALIGNMENT_CENTER
	root.add_child(toast)
	hud.toast = toast
	hud.toast_big = _label(toast, 34, Color(1.0, 0.86, 0.5))
	hud.toast_small = _label(toast, 17)
	hud.toast_big.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	hud.toast_small.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	hud.toast_t = 0.0
	toast.modulate.a = 0.0

	var shade := ColorRect.new()
	shade.color = Color(0.02, 0.04, 0.02, 0.55)
	shade.set_anchors_preset(Control.PRESET_FULL_RECT)
	shade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(shade)
	var box := VBoxContainer.new()
	box.set_anchors_preset(Control.PRESET_CENTER)
	box.grow_horizontal = Control.GROW_DIRECTION_BOTH
	box.grow_vertical = Control.GROW_DIRECTION_BOTH
	box.alignment = BoxContainer.ALIGNMENT_CENTER
	shade.add_child(box)
	var name_l := _label(box, 52, Color(1.0, 0.8, 0.45))
	name_l.text = "Cipó Livre"
	name_l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	var loading := _label(box, 18)
	loading.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	hud.loading = loading
	var start := _label(box, 17)
	start.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	start.text = "\n".join([
		"WASD anda · Shift corre · Alt ou C anda devagar · Espaço pula",
		"E agarra o cipó e sobe · Q desce · Espaço solta",
		"No ar: Espaço dá um mortal (S + Espaço, de costas) · Shift grupa · A/D parafuso",
		"V olhos do caçador · R recomeça · [ ] muda a hora · T câmera lenta · M som",
		"Esc abre o menu: luz, qualidade e mais",
		"",
		"Controle: A pula · X agarra/sobe · B desce · L3 corre · R3 olhos · Start menu",
	])
	start.hide()
	hud.start_text = start
	var buttons := HBoxContainer.new()
	buttons.alignment = BoxContainer.ALIGNMENT_CENTER
	buttons.add_theme_constant_override("separation", 14)
	box.add_child(buttons)
	for b in [["Jogar", func(): _play()], ["Opções", func(): open_menu()]]:
		var btn := Button.new()
		btn.text = b[0]
		btn.custom_minimum_size = Vector2(150, 46)
		btn.add_theme_font_size_override("font_size", 20)
		btn.focus_mode = Control.FOCUS_ALL
		btn.pressed.connect(b[1])
		buttons.add_child(btn)
	buttons.hide()
	hud.start_buttons = buttons
	hud.start = shade


func _status(text: String) -> void:
	if hud.has("loading"):
		hud.loading.text = text


func _toast(big: String, small := "") -> void:
	hud.toast_big.text = big
	hud.toast_small.text = small
	hud.toast_t = 2.6


func _dive(height: float) -> void:
	var best: bool = height > records.dive
	if best:
		records.dive = height
		_save_records()
	# a trick into the water already has its own toast
	if pending_trick <= 0.0:
		_toast("Mergulho de %s m" % _num(height), "Novo recorde" if best else "")


func _trick(ev: Dictionary) -> void:
	var best: bool = ev.points > records.trick
	if best:
		records.trick = ev.points
	var parts := []
	for s in [ev.quality, "+%d" % ev.points if ev.points > 0 else "", "recorde" if best and ev.points > 0 else ""]:
		if s != "":
			parts.append(s)
	_toast(ev.name, " · ".join(parts))
	pending_trick = 1.2
	if player.score > records.score:
		records.score = player.score
	_save_records()


func _num(x: float) -> String:
	return ("%.1f" % x).replace(".", ",")


func _hud(dt: float) -> void:
	var p := player
	pending_trick = maxf(0.0, pending_trick - dt)
	if p.combo > last_combo and p.combo >= 2 and pending_trick <= 0.0:
		if p.combo > records.combo:
			records.combo = p.combo
			_save_records()
		_toast("%d cipós seguidos" % p.combo, "Recorde" if p.combo == records.combo else "")
	last_combo = p.combo
	# arriving at a tree house
	var deck := p.on_deck() if p.mode == "ground" else -1
	if deck >= 0 and deck != last_deck:
		_toast("Casa na árvore", "daqui saem cipós para as outras casas e para o anel")
	if p.mode == "ground" or p.mode == "water":
		last_deck = deck
	hud.toast_t = maxf(0.0, hud.toast_t - dt)
	hud.toast.modulate.a = clampf(hud.toast_t / 0.4, 0.0, 1.0)
	if not playing and ready_to_play:
		hud.start_text.show()
	ui_t -= dt
	if ui_t > 0.0:
		return
	ui_t = 0.12
	var spd: float = (p.vine.v if p.mode == "vine" else p.vel).length()
	var P := hunter.pelvis
	var state_name: String = STATE_NAMES[p.mode]
	if p.mode == "ground":
		state_name = "Rolando" if p.roll_t > 0.0 else ("Correndo" if p.speed > 5.8 else ("Trotando" if p.speed > 2.4 else ("Andando" if p.speed > 0.3 else "Parado")))
	var height := maxf(0.0, P.y - 0.95 - maxf(Terrain.height(P.x, P.z), Terrain.WATER_LEVEL))
	var lines := [
		state_name,
		"Velocidade  %s m/s" % _num(spd),
		"Altura  %s m" % _num(height),
		"Cipós seguidos  %d · rec. %d" % [p.combo, records.combo],
		"Mergulho  rec. %s m" % _num(records.dive),
		"Pontos  %d · rec. %d" % [p.score, records.score],
		"Melhor manobra  %d" % records.trick,
		"%d fps · resolução %d%%" % [Engine.get_frames_per_second(), roundi(get_viewport().scaling_3d_scale * 100.0)],
	]
	for i in lines.size():
		hud.lines[i].text = lines[i]
	hud.hint.text = _hint() if playing else ""


## what the player can do right now
func _hint() -> String:
	var p := player
	var near_vine := p.mode == "ground" and not vines.nearest(p.hands(), Player.GRAB_KEY).is_empty()
	var near_tree := p.mode == "ground" and not near_vine and p.climbable_near() >= 0
	var deck := p.on_deck() if p.mode == "ground" else -1
	if touch != null:
		if p.mode == "climb":
			return "Polegar esquerdo sobe, desce e contorna · Saltar pula para longe"
		if near_tree:
			return "Toque em Agarrar para escalar" if deck < 0 else "Toque em Agarrar para descer pelo tronco"
		if p.mode == "ground":
			if deck >= 0 and not near_vine:
				return "Vá até a beira: os cipós das trilhas saem daqui"
			return "Toque em Agarrar" if near_vine else "Vá até um cipó"
		if p.mode == "vine":
			return "Segure Agarrar para subir" if p.vine.r > vines.ropes[p.vine.idx].length - 3.0 else "Balance com o polegar esquerdo · Soltar no alto"
		if p.mode == "air":
			return "Grupar gira mais rápido" if p.trick.active else "Mortal! (puxe para trás: de costas)"
		return "Nade até a margem"
	if p.mode == "climb":
		return "W/S sobe e desce · Shift mais rápido · A/D contorna o tronco · Espaço salta para longe"
	if p.mode == "ground":
		if near_vine:
			return "Aperte E para agarrar o cipó"
		if near_tree:
			return "Aperte E para escalar a árvore" if deck < 0 else "Aperte E para descer pelo tronco"
		if deck >= 0:
			return "Vá até a beira da casa: os cipós das trilhas saem daqui"
		return "Ande até um cipó · Shift corre · Alt ou C anda devagar · Espaço pula"
	if p.mode == "vine":
		var over_river := Terrain.WATER_LEVEL - Terrain.height(p.vine.g.x, p.vine.g.z) > 1.5
		if p.vine.r > vines.ropes[p.vine.idx].length - 3.0:
			return "Segure E para subir no cipó"
		if over_river:
			return "Solte sobre o rio: Espaço!"
		return "W/S balança · A/D direciona · E sobe, Q desce · Espaço solta"
	if p.mode == "water":
		return "Nade até a margem · E agarra um cipó sobre a água"
	if not p.trick.active:
		return "No ar: Espaço dá um mortal · S + Espaço, de costas"
	return "Shift grupa e gira mais rápido · A/D parafuso · termine em pé!"


func reset_records() -> void:
	records = {dive = 0.0, combo = 0, trick = 0, score = 0}
	var cfg := ConfigFile.new()
	for k in records:
		cfg.set_value("records", k, records[k])
	cfg.save("user://records.cfg")


func _load_records() -> void:
	var cfg := ConfigFile.new()
	if cfg.load("user://records.cfg") == OK:
		for k in records:
			records[k] = cfg.get_value("records", k, records[k])


func _save_records() -> void:
	if driven or not settings.persist:
		return
	var cfg := ConfigFile.new()
	for k in records:
		cfg.set_value("records", k, records[k])
	cfg.save("user://records.cfg")
