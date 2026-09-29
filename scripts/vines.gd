@tool
class_name Vines
extends Node3D

## The ring's lianas: Verlet ropes pinned to their limbs, long enough to reach down near the forest
## floor (or into the river) so they can be climbed. While the player holds one, the rope is a straight
## line from the limb to the hands and the rest dangles below; let go and it keeps swinging.
##
## GDScript is slow for rope physics, so only ropes that are moving are simulated: the one in the
## hunter's hands and any that were let go recently. A still rope hangs straight and costs nothing.

const SEG := 0.6
const SIDES := 6
const STEP := 1.0 / 120.0
const SLEEP_AFTER := 14.0 # seconds a released rope may swing at most before it is put to rest
const CALM := 0.0012 # metres per step: a rope moving less than this has settled
const FAR := 100.0 # ropes nobody holds farther than this from the camera are left hanging

var route: SwingRoute
var ropes: Array = [] # {anchor, p, q, n, length, phase, awake, mesh}
var material: Material
var _acc := 0.0
var prof := {us = 0, active = 0, frames = 0} # for the tests
var eye := Vector3.ZERO # the camera, for the distance at which a loose rope stops being simulated
var _sides := PackedVector3Array() # unit circle for the tube, built once


func _init(route_: SwingRoute, material_: Material) -> void:
	name = "Vines"
	route = route_
	material = material_
	for k in route.anchors.size():
		var a := route.anchors[k]
		# each vine hangs to about a metre above the floor, or just into the river
		var g := maxf(Terrain.height(a.x, a.z), Terrain.WATER_LEVEL - 0.3)
		var length := maxf(6.0, a.y - g - 1.0)
		var n := int(round(length / SEG)) + 1
		var mi := MeshInstance3D.new()
		mi.name = "Vine%d" % k
		add_child(mi)
		ropes.append({anchor = a, n = n, length = (n - 1) * SEG, phase = k * 1.7, mesh = mi, p = PackedVector3Array(), q = PackedVector3Array(), awake = 0.0, calm = 0.0})
	reset()


func reset() -> void:
	for rope in ropes:
		var p := PackedVector3Array()
		for i in rope.n:
			p.append(rope.anchor - Vector3(0, i * SEG, 0))
		rope.p = p
		rope.q = p.duplicate()
		rope.awake = 0.0
		_mesh(rope)


## distance from `p` to one rope
func distance_to(r: int, p: Vector3) -> float:
	var rope: Dictionary = ropes[r]
	var pts: PackedVector3Array = rope.p
	var best := INF
	for i in range(1, rope.n):
		var A := pts[i - 1]
		var ab := pts[i] - A
		var t := clampf((p - A).dot(ab) / maxf(ab.dot(ab), 1e-9), 0.0, 1.0)
		best = minf(best, (A + ab * t).distance_to(p))
	return best


## closest point on any rope to `p` within `max_dist`: {vine, point, along, dist}, or {} if none
func nearest(p: Vector3, max_dist: float, skip := -1) -> Dictionary:
	var best := {}
	for r in ropes.size():
		if r == skip:
			continue
		var rope: Dictionary = ropes[r]
		var a: Vector3 = rope.anchor
		# quick reject on the rope's bounding column
		if absf(p.x - a.x) > rope.length + max_dist or absf(p.z - a.z) > rope.length + max_dist or p.y > a.y + max_dist:
			continue
		var pts: PackedVector3Array = rope.p
		var along := 0.0
		for i in range(1, rope.n):
			var A := pts[i - 1]
			var ab := pts[i] - A
			var l2 := maxf(ab.dot(ab), 1e-9)
			var t := clampf((p - A).dot(ab) / l2, 0.0, 1.0)
			var c := A + ab * t
			var d := c.distance_to(p)
			var len := sqrt(l2)
			if d < max_dist and (best.is_empty() or d < best.dist) and along + t * len > 1.5:
				best = {vine = r, point = c, along = along + t * len, dist = d}
			along += len
	return best


## holds: [{vine, point, radius}] — the vines in someone's hands (the hunter's and the other people's),
## where the hands are, how far down the rope they grip
func step(dt: float, holds: Array, wind: Vector3, t: float) -> void:
	var t0 := Time.get_ticks_usec()
	_step(dt, holds, wind, t)
	prof.us += Time.get_ticks_usec() - t0
	prof.frames += 1


func _step(dt: float, holds: Array, wind: Vector3, t: float) -> void:
	var by_rope := {}
	for hold in holds:
		if not by_rope.has(hold.vine):
			by_rope[hold.vine] = hold
			ropes[hold.vine].awake = SLEEP_AFTER
			ropes[hold.vine].calm = 0.0
	_acc = minf(_acc + dt, 0.1)
	var active := []
	for r in ropes.size():
		var rope: Dictionary = ropes[r]
		if rope.awake <= 0.0:
			continue
		rope.awake -= dt
		var held := by_rope.has(r)
		var far := Vector2(rope.anchor.x - eye.x, rope.anchor.z - eye.z).length() > FAR
		# settled, swung long enough, or too far to see: hang it straight again
		if not held and (rope.awake <= 0.0 or rope.calm > 0.6 or far):
			rope.awake = 0.0
			var p := PackedVector3Array()
			for i in rope.n:
				p.append(rope.anchor - Vector3(0, i * SEG, 0))
			rope.p = p
			rope.q = p.duplicate()
			_mesh(rope)
			continue
		active.append(r)
	prof.active += active.size()
	while _acc >= STEP:
		for r in active:
			_step_rope(r, STEP, by_rope.get(r, {}), wind, t)
		_acc -= STEP
	for r in active:
		_mesh(ropes[r])


func _step_rope(r: int, h: float, hold: Dictionary, wind: Vector3, t: float) -> void:
	var rope: Dictionary = ropes[r]
	var P: PackedVector3Array = rope.p
	var Q: PackedVector3Array = rope.q
	var n: int = rope.n
	var anchor: Vector3 = rope.anchor
	var held: bool = not hold.is_empty() and hold.vine == r
	var gi := clampi(int(round(hold.radius / SEG)), 1, n - 1) if held else -1
	var g := Vector3(0, -9.81 * h * h, 0)
	var breeze: float = wind.z * 0.35 * (sin(t * 0.6 + rope.phase) * 0.6 + sin(t * 1.7 + rope.phase * 2.0) * 0.3)
	var moving := 0.0
	for i in range(1, n):
		var p := P[i]
		var v := (p - Q[i]) * 0.996
		moving = maxf(moving, v.length_squared())
		Q[i] = p
		var f := breeze * h * h * (float(i) / n)
		P[i] = p + v + g + Vector3(wind.x * f, 0, wind.y * f)
	if held:
		# taut from the limb to the hands; Q keeps the previous line, so it carries momentum
		for i in range(1, gi + 1):
			P[i] = anchor.lerp(hold.point, float(i) / gi)
	rope.calm = 0.0 if held or moving > CALM * CALM else rope.calm + h
	for it in (12 if held else 8):
		P[0] = anchor
		for i in range(gi if held else 0, n - 1):
			var a := P[i]
			var b := P[i + 1]
			var d := b - a
			var l := maxf(d.length(), 1e-6)
			var diff := (l - SEG) / l
			var pin_a: bool = i == 0 or (held and i == gi)
			var wa := 0.0 if pin_a else 0.5
			var wb := 1.0 if pin_a else 0.5
			P[i] = a + d * (diff * wa)
			P[i + 1] = b - d * (diff * wb)
	# the tail rests on the floor or floats on the river
	for i in range(maxi(1, n - 8), n):
		var p := P[i]
		if p.y < Terrain.WATER_LEVEL - 0.02:
			p.y += (Terrain.WATER_LEVEL - 0.02 - p.y) * 0.3
			Q[i] = Q[i] + (p - Q[i]) * 0.1
		var gr := Terrain.height(p.x, p.z) + 0.05
		if p.y < gr:
			p.y = gr
			var q := Q[i]
			q.x += (p.x - q.x) * 0.3
			q.z += (p.z - q.z) * 0.3
			Q[i] = q
		P[i] = p
	rope.p = P
	rope.q = Q


func _mesh(rope: Dictionary) -> void:
	var pts: PackedVector3Array = rope.p
	var n: int = rope.n
	var row := SIDES + 1
	if _sides.is_empty():
		for s in row:
			var th := float(s) / SIDES * TAU
			_sides.append(Vector3(cos(th), sin(th), 0))
	if not rope.has("arrays"):
		# the parts of the tube that never change: triangles and texture coordinates
		var idx := PackedInt32Array()
		for i in n - 1:
			for s in SIDES:
				var a := i * row + s
				var c := a + row
				idx.append_array([a, a + 1, c, a + 1, c + 1, c])
		var uv := PackedVector2Array()
		uv.resize(n * row)
		var verts := PackedVector3Array()
		verts.resize(n * row)
		var norms := PackedVector3Array()
		norms.resize(n * row)
		var arrays := []
		arrays.resize(Mesh.ARRAY_MAX)
		arrays[Mesh.ARRAY_INDEX] = idx
		rope.arrays = arrays
		rope.uv = uv
		rope.verts = verts
		rope.norms = norms
		rope.array_mesh = ArrayMesh.new()
		rope.mesh.mesh = rope.array_mesh
	var verts: PackedVector3Array = rope.verts
	var norms: PackedVector3Array = rope.norms
	var uv: PackedVector2Array = rope.uv
	var length := 0.0
	var prev_n := Vector3.ZERO
	for i in n:
		var p := pts[i]
		var t := (pts[mini(n - 1, i + 1)] - pts[maxi(0, i - 1)]).normalized()
		var nn := (prev_n - t * prev_n.dot(t)) if i > 0 else t.cross(Vector3.RIGHT)
		nn = nn.normalized()
		prev_n = nn
		var bn := t.cross(nn)
		if i > 0:
			length += p.distance_to(pts[i - 1])
		# thick near the canopy, thinning towards the tip
		var r := 0.08 - 0.045 * i / n
		var o := i * row
		for s in row:
			var c: Vector3 = _sides[s]
			var d := nn * c.x + bn * c.y
			verts[o + s] = p + d * r
			norms[o + s] = d
			uv[o + s] = Vector2(float(s) / SIDES, length)
	var arrays: Array = rope.arrays
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = norms
	arrays[Mesh.ARRAY_TEX_UV] = uv
	var mesh: ArrayMesh = rope.array_mesh
	mesh.clear_surfaces()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	mesh.surface_set_material(0, material)
