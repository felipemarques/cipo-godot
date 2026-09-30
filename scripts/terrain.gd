@tool
class_name Terrain
extends RefCounted

## The forest floor: rolling ground cut by a blackwater river (igarapé) that crosses the ring twice.
## Heights are baked once into a 2 m grid (the noise runs in C++ through FastNoiseLite) and read back
## on the same triangles the mesh draws, so feet, camera and vines agree with what is on screen.

const WORLD_HALF := 400.0
const WATER_LEVEL := -0.6
const RES := 400
const STEP := WORLD_HALF * 2.0 / RES
const CHUNK := 50 # cells per mesh chunk (100 m)

static var heights := PackedFloat32Array()


## smoothstep that accepts reversed edges, like GLSL and the web version
static func ss(a: float, b: float, x: float) -> float:
	var t := clampf((x - a) / (b - a), 0.0, 1.0)
	return t * t * (3.0 - 2.0 * t)


static func river_center(x: float) -> float:
	return 62.0 * sin(x / 105.0 + 0.6) + 20.0 * sin(x / 38.0 + 2.1) - 10.0


static func river_width(x: float) -> float:
	# the channel is about 1.4 w across at the waterline: 30–45 m
	return 26.0 + 5.0 * sin(x / 57.0 + 1.3)


## horizontal distance to the river's centre line (slope-corrected)
static func river_distance(x: float, z: float) -> float:
	var dz := river_center(x + 0.5) - river_center(x - 0.5)
	return absf(z - river_center(x)) / sqrt(1.0 + dz * dz)


## the current: along the channel towards +x, fastest mid-stream (mirrors riverFlow in water.gdshader)
static func river_flow(x: float, z: float) -> Vector2:
	var dz := 62.0 / 105.0 * cos(x / 105.0 + 0.6) + 20.0 / 38.0 * cos(x / 38.0 + 2.1)
	var l := sqrt(1.0 + dz * dz)
	var across := absf(z - river_center(x)) / l
	var s := 0.12 + 0.5 * (1.0 - ss(0.0, river_width(x) * 0.8, across))
	return Vector2(s / l, s * dz / l)


static func _shape(base: float, detail: float, x: float, z: float) -> float:
	var h := base * 6.0 + detail * 0.8 + 2.2
	var d := river_distance(x, z)
	var w := river_width(x)
	var bank := ss(w * 0.45, w * 1.7, d)
	# banks rise gently out of a channel deep enough to fall into
	h = lerpf(-4.8 + 3.6 * ss(w * 0.15, w * 0.62, d), maxf(h, 0.4), bank)
	# a low flood plain a few dozen metres either side
	h = lerpf(h, minf(h, 0.9 + (d - w) * 0.05), ss(w + 40.0, w * 1.2, d))
	return h


static func build() -> void:
	if heights.size() > 0:
		return
	var big := FastNoiseLite.new()
	big.noise_type = FastNoiseLite.TYPE_VALUE_CUBIC
	big.seed = 7
	big.frequency = 1.0 / 150.0
	big.fractal_octaves = 4
	big.fractal_lacunarity = 2.03
	var small := FastNoiseLite.new()
	small.noise_type = FastNoiseLite.TYPE_VALUE_CUBIC
	small.seed = 11
	small.frequency = 1.0 / 30.0
	small.fractal_octaves = 3
	heights.resize((RES + 1) * (RES + 1))
	for j in RES + 1:
		var z := -WORLD_HALF + j * STEP
		for i in RES + 1:
			var x := -WORLD_HALF + i * STEP
			heights[j * (RES + 1) + i] = _shape(big.get_noise_2d(x, z), small.get_noise_2d(x, z), x, z)


## ground height on the drawn triangles (each quad split along its b–c diagonal)
static func height(x: float, z: float) -> float:
	var fx := clampf((x + WORLD_HALF) / STEP, 0.0, RES - 0.0001)
	var fz := clampf((z + WORLD_HALF) / STEP, 0.0, RES - 0.0001)
	var i := int(fx)
	var j := int(fz)
	var tx := fx - i
	var tz := fz - j
	var k := j * (RES + 1) + i
	var a := heights[k]
	var b := heights[k + 1]
	var c := heights[k + RES + 1]
	if tx + tz <= 1.0:
		return a + (b - a) * tx + (c - a) * tz
	var d := heights[k + RES + 2]
	return d + (c - d) * (1.0 - tx) + (b - d) * (1.0 - tz)


static func in_water(x: float, z: float, margin := 0.4) -> bool:
	return height(x, z) < WATER_LEVEL + margin


static func _normal(i: int, j: int) -> Vector3:
	var W := RES + 1
	var hl := heights[j * W + maxi(0, i - 1)]
	var hr := heights[j * W + mini(RES, i + 1)]
	var hd := heights[maxi(0, j - 1) * W + i]
	var hu := heights[mini(RES, j + 1) * W + i]
	return Vector3(hl - hr, 2.0 * STEP, hd - hu).normalized()


## the ground as 8×8 chunks so the camera frustum culls most of it
static func build_meshes(material: Material) -> Node3D:
	var root := Node3D.new()
	root.name = "Terrain"
	var n := RES / CHUNK
	for cj in n:
		for ci in n:
			var verts := PackedVector3Array()
			var norms := PackedVector3Array()
			var idx := PackedInt32Array()
			for j in range(cj * CHUNK, cj * CHUNK + CHUNK + 1):
				for i in range(ci * CHUNK, ci * CHUNK + CHUNK + 1):
					verts.append(Vector3(-WORLD_HALF + i * STEP, heights[j * (RES + 1) + i], -WORLD_HALF + j * STEP))
					norms.append(_normal(i, j))
			var row := CHUNK + 1
			for j in CHUNK:
				for i in CHUNK:
					var a := j * row + i
					var b := a + 1
					var c := a + row
					var d := c + 1
					# Godot's front faces wind clockwise
					idx.append_array([a, b, c, b, d, c])
			var arrays := []
			arrays.resize(Mesh.ARRAY_MAX)
			arrays[Mesh.ARRAY_VERTEX] = verts
			arrays[Mesh.ARRAY_NORMAL] = norms
			arrays[Mesh.ARRAY_INDEX] = idx
			# with automatic levels of detail: distant chunks are drawn with fewer triangles
			var im := ImporterMesh.new()
			im.add_surface(Mesh.PRIMITIVE_TRIANGLES, arrays, [], {}, material)
			im.generate_lods(25.0, 60.0, [])
			var mi := MeshInstance3D.new()
			mi.mesh = im.get_mesh()
			root.add_child(mi)
	return root
