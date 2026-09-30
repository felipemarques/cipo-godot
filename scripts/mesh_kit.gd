@tool
class_name MeshKit
extends RefCounted

## A growable triangle soup: position, normal, uv and a vec4 of per-vertex data (CUSTOM0 in shaders).
## Indices are written counter-clockwise like the web version and flipped when committed, since
## Godot's front faces wind clockwise.

var v := PackedVector3Array()
var n := PackedVector3Array()
var uv := PackedVector2Array()
var c0 := PackedFloat32Array()
var idx := PackedInt32Array()


func vc() -> int:
	return v.size()


func ic() -> int:
	return idx.size()


func vertex(p: Vector3, nn: Vector3, u: float, w: float, a := 0.0, b := 0.0, c := 0.0, d := 0.0) -> void:
	v.append(p)
	n.append(nn)
	uv.append(Vector2(u, w))
	c0.append(a)
	c0.append(b)
	c0.append(c)
	c0.append(d)


func tri(a: int, b: int, c: int) -> void:
	idx.append(a)
	idx.append(b)
	idx.append(c)


## area-weighted normals over a range of vertices and the triangles that use them
func smooth_normals(v0: int, v1: int, i0: int, i1: int) -> void:
	var acc := PackedVector3Array()
	acc.resize(v1 - v0)
	for k in range(i0, i1, 3):
		var a := idx[k]
		var b := idx[k + 1]
		var c := idx[k + 2]
		var fn := (v[b] - v[a]).cross(v[c] - v[a])
		acc[a - v0] += fn
		acc[b - v0] += fn
		acc[c - v0] += fn
	for k in acc.size():
		if acc[k].length_squared() > 1e-12:
			n[v0 + k] = acc[k].normalized()


## parallel-transport frames along a polyline: [{p, t, n, b}]
static func frames(points: Array) -> Array:
	var out := []
	var prev_n := Vector3.ZERO
	for k in points.size():
		var a: Vector3 = points[maxi(0, k - 1)]
		var b: Vector3 = points[mini(points.size() - 1, k + 1)]
		var t := (b - a).normalized()
		var nn: Vector3
		if k == 0:
			var ref := Vector3.UP if absf(t.y) < 0.9 else Vector3.RIGHT
			nn = t.cross(ref).normalized()
		else:
			nn = (prev_n - t * prev_n.dot(t)).normalized()
		prev_n = nn
		out.append({p = points[k], t = t, n = nn, b = t.cross(nn)})
	return out


## the mesh, optionally with automatic levels of detail: simplified versions of it that Godot swaps
## in as it gets smaller on screen (made with meshoptimizer; open edges stay put)
func commit(material: Material = null, mesh: ArrayMesh = null, lod := false) -> ArrayMesh:
	if mesh == null:
		mesh = ArrayMesh.new()
	if v.size() == 0:
		return mesh
	var flipped := idx.duplicate()
	for k in range(0, flipped.size(), 3):
		var t := flipped[k + 1]
		flipped[k + 1] = flipped[k + 2]
		flipped[k + 2] = t
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = v
	arrays[Mesh.ARRAY_NORMAL] = n
	arrays[Mesh.ARRAY_TEX_UV] = uv
	arrays[Mesh.ARRAY_CUSTOM0] = c0
	arrays[Mesh.ARRAY_INDEX] = flipped
	var flags := Mesh.ARRAY_CUSTOM_RGBA_FLOAT << Mesh.ARRAY_FORMAT_CUSTOM0_SHIFT
	if lod:
		var im := ImporterMesh.new()
		im.add_surface(Mesh.PRIMITIVE_TRIANGLES, arrays, [], {}, material, "", flags)
		im.generate_lods(25.0, 60.0, [])
		return im.get_mesh()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays, [], {}, flags)
	if material:
		mesh.surface_set_material(mesh.get_surface_count() - 1, material)
	return mesh
