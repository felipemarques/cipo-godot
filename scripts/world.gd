@tool
class_name World
extends Node3D

## The world, generated from code: the ground with its river, the forest, the tree houses, the ring
## and trails of lianas. It also runs in the editor, so the 3D view shows the forest and a hunter
## standing where the game starts; "Gerar de novo" rebuilds it after a change.
##
## Nothing it makes is saved in the scene: everything hangs under a "Generated" node that is rebuilt
## on load. The game calls build() with the draw distances of the player's quality settings.

signal progress(text: String)

@export_group("Floresta")
## a different seed grows a different forest (same ground and river)
@export var forest_seed := 20240917

@export_group("Casas na árvore")
@export_range(0, 6) var house_count := 4
## height of the decks above the ground
@export_range(8.0, 30.0, 0.5, "suffix:m") var deck_height := 19.0
## distance of the houses from the centre of the ring of lianas (the ring's radius is about 116 m)
@export_range(150.0, 320.0, 1.0, "suffix:m") var house_distance := 188.0
## distance between the lianas of the trails
@export_range(15.0, 30.0, 0.5, "suffix:m") var trail_spacing := 23.0

@export_group("Editor")
## show the world in the editor's 3D view (it takes a couple of seconds to grow)
@export var preview_in_editor := true:
	set(v):
		preview_in_editor = v
		if Engine.is_editor_hint() and is_inside_tree():
			regenerate()
@export_tool_button("Gerar de novo", "Reload") var _regenerate_button := regenerate

var route: SwingRoute
var forest: Forest
var vines: Vines
var water_mat: ShaderMaterial
var mats := {}
var quality := {}
var generated: Node3D
var built := false
var spawn_vine := 0
var _busy := false


func _ready() -> void:
	if Engine.is_editor_hint() and preview_in_editor:
		regenerate()


## the draw distances used when the editor shows the world
static func editor_quality() -> Dictionary:
	return {name = "desktop", lod_far = 120.0, lod_near = 90.0, bark_near = 100.0, bark_range = 240.0, under_range = 60.0,
		shadow_distance = 100.0, atlas = 512, ssr_steps = 24}


func regenerate() -> void:
	if _busy:
		return
	_clear()
	if Engine.is_editor_hint() and not preview_in_editor:
		return
	await build(editor_quality() if Engine.is_editor_hint() else quality)


func _clear() -> void:
	if generated != null:
		generated.queue_free()
	generated = null
	built = false


func build(q: Dictionary) -> void:
	_busy = true
	_clear()
	quality = q
	generated = Node3D.new()
	generated.name = "Generated"
	add_child(generated)
	var t0 := Time.get_ticks_msec()
	progress.emit("Tecendo as folhas…")
	var atlas := await _bake_atlas(q.atlas)
	progress.emit("Moldando o rio…")
	await get_tree().process_frame
	Terrain.build()
	var t1 := Time.get_ticks_msec()

	var leaf_shader: Shader = load("res://shaders/leaves.gdshader")
	for m in [["leaves", 0, q.lod_near, q.lod_far], ["far", 1, q.lod_near, q.lod_far], ["under", 2, q.under_range - 15.0, q.under_range]]:
		var mat := ShaderMaterial.new()
		mat.shader = leaf_shader
		mat.set_shader_parameter("atlas", atlas)
		mat.set_shader_parameter("mode", m[1])
		mat.set_shader_parameter("lod_near", m[2])
		mat.set_shader_parameter("lod_far", m[3])
		mats[m[0]] = mat
	mats.bark = ShaderMaterial.new()
	mats.bark.shader = load("res://shaders/bark.gdshader")
	mats.vine = ShaderMaterial.new()
	mats.vine.shader = load("res://shaders/vine.gdshader")
	var terrain_mat := ShaderMaterial.new()
	terrain_mat.shader = load("res://shaders/terrain.gdshader")
	terrain_mat.set_shader_parameter("noise_tex", _noise_texture())
	generated.add_child(Terrain.build_meshes(terrain_mat))

	progress.emit("Fazendo a floresta crescer…")
	await get_tree().process_frame
	route = SwingRoute.new()
	route.house_count = house_count
	route.deck_height = deck_height
	route.house_distance = house_distance
	route.trail_spacing = trail_spacing
	route.plan_trails()
	forest = Forest.new(route, q, mats, forest_seed)
	var forest_node := Node3D.new()
	forest_node.name = "Forest"
	generated.add_child(forest_node)
	forest.build(forest_node)
	RenderingServer.global_shader_parameter_set("canopy_map", forest.canopy_texture())
	var t2 := Time.get_ticks_msec()

	progress.emit("Acendendo a manhã…")
	await get_tree().process_frame
	_build_water()
	_occluder()
	vines = Vines.new(route, mats.vine)
	generated.add_child(vines)
	spawn_vine = _spawn_vine()
	if Engine.is_editor_hint():
		_preview_hunter()
	var sun := get_parent().get_node_or_null("Sun") as SkyClock
	if sun != null:
		light_water(sun)
		if not sun.time_changed.is_connected(_sun_moved):
			sun.time_changed.connect(_sun_moved)
	print("world: atlas+terrain %d ms, forest %d ms, rest %d ms" % [t1 - t0, t2 - t1, Time.get_ticks_msec() - t2])
	built = true
	_busy = false


## where the game starts: on the forest floor facing a liana that swings out over the river
func _spawn_vine() -> int:
	var best := 0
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
	return best


## the hunter's starting point and heading
func spawn_point() -> Array:
	var a := route.anchors[spawn_vine]
	var h: float = route.headings[spawn_vine]
	var f := Vector3(sin(h), 0, cos(h))
	var p := a - f * 3.2
	p.y = Terrain.height(p.x, p.z)
	return [p, h]


## in the editor: the hunter standing where the game starts
func _preview_hunter() -> void:
	var body := Hunter.new()
	body.name = "Caçador (prévia)"
	generated.add_child(body)
	var sp := spawn_point()
	var h: float = sp[1]
	body.pose({pose = Pose.stand(), body_up = Vector3.UP, forward = Vector3(sin(h), 0, cos(h)), pelvis = sp[0] + Vector3(0, Player.FEET, 0)})


func _bake_atlas(tile: int) -> Texture2D:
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
	generated.add_child(vp)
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


## The lie of the land as an occluder: what a hill hides is not drawn (occlusion culling). A coarse
## copy of the ground, sunk a couple of metres so that it never hides anything that is visible.
func _occluder() -> void:
	if OS.has_feature("web"):
		return # the browser build has no occlusion culling
	var n := 80
	var step := Terrain.WORLD_HALF * 2.0 / n
	var verts := PackedVector3Array()
	var idx := PackedInt32Array()
	for j in n + 1:
		for i in n + 1:
			var x := -Terrain.WORLD_HALF + i * step
			var z := -Terrain.WORLD_HALF + j * step
			# the lowest ground around this vertex, then lower still
			var h := Terrain.height(x, z)
			for d in [Vector2(step, 0), Vector2(-step, 0), Vector2(0, step), Vector2(0, -step)]:
				h = minf(h, Terrain.height(x + d.x * 0.5, z + d.y * 0.5))
			verts.append(Vector3(x, h - 2.0, z))
	for j in n:
		for i in n:
			var a := j * (n + 1) + i
			idx.append_array([a, a + 1, a + n + 1, a + 1, a + n + 2, a + n + 1])
	var occ := ArrayOccluder3D.new()
	occ.set_arrays(verts, idx)
	var oi := OccluderInstance3D.new()
	oi.name = "Occluder"
	oi.occluder = occ
	generated.add_child(oi)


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
	water_mat.set_shader_parameter("ssr_steps", quality.get("ssr_steps", 24))
	mesh.surface_set_material(0, water_mat)
	var mi := MeshInstance3D.new()
	mi.name = "River"
	mi.mesh = mesh
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	generated.add_child(mi)


func _sun_moved() -> void:
	var sun := get_parent().get_node_or_null("Sun") as SkyClock
	if sun != null:
		light_water(sun)


## the water shader's view of the sun and sky
func light_water(sun: SkyClock) -> void:
	if water_mat == null:
		return
	var d := sun.direction()
	water_mat.set_shader_parameter("sun_dir", d)
	water_mat.set_shader_parameter("sun_color", sun.transmittance * sun.light_energy * 2.0)
	water_mat.set_shader_parameter("ambient", Vector3(0.25, 0.32, 0.4) * (0.4 + 0.6 * Terrain.ss(0.0, 0.5, d.y)))
	# only used where the reflected sky is off screen
	water_mat.set_shader_parameter("sky_horizon", Vector3(0.5, 0.55, 0.6) * (0.3 + 0.7 * Terrain.ss(0.0, 0.4, d.y)))
	water_mat.set_shader_parameter("sky_zenith", Vector3(0.18, 0.3, 0.55) * (0.3 + 0.7 * Terrain.ss(0.0, 0.4, d.y)))
