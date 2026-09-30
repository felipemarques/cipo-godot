@tool
class_name Hunter
extends Node3D

## The hunter: a procedural body of lofted segments on an 18-bone skeleton (rigid skinning), painted in
## the shader with black genipapo patterns and red urucum, with a cotton waistband, arm and knee
## bands, a bead necklace and a macaw-feather cocar. Posed every frame from the player's pose vector.
##
## This is the stand-in until a rigged model (Meshy + Mixamo) takes its place.

const M_SKIN := 0.0
const M_HAIR := 1.0
const M_RED := 2.0
const M_WHITE := 3.0
const M_FEATHER := 4.0
const M_STRAW := 5.0

var skeleton: Skeleton3D
var material: ShaderMaterial
var grip_ref := Vector3.ZERO

# where things are after the last update
var head_pos := Vector3.ZERO
var head_fwd := Vector3.BACK
var center := Vector3.ZERO
var pelvis := Vector3.ZERO
var hands := Vector3.ZERO

var _kits: Array = []
static var _mesh: ArrayMesh # built once, shared by every body
static var _spear: ArrayMesh


## `look` varies the people of the forest: {paint, urucum, feathers (0 macaw, 1 blue-and-yellow
## macaw, 2 harpy eagle), cocar, cloth (Color), skin, spear}
##
## The body is a single mesh skinned to an 18-bone skeleton (one draw call per person): every vertex
## belongs wholly to one bone and is stored in that bone's own frame, so the bones' rest poses are
## all the identity and their poses are simply the forward kinematics of the pose vector.
func _init(look := {}) -> void:
	name = "Hunter"
	material = ShaderMaterial.new()
	material.shader = load("res://shaders/hunter.gdshader")
	material.set_shader_parameter("paint_amount", look.get("paint", 1.0))
	material.set_shader_parameter("urucum_amount", look.get("urucum", 1.0))
	material.set_shader_parameter("feather_style", look.get("feathers", 0))
	material.set_shader_parameter("cocar", look.get("cocar", true))
	var cloth: Color = look.get("cloth", Color(0.36, 0.03, 0.014))
	material.set_shader_parameter("cloth", Vector3(cloth.r, cloth.g, cloth.b))
	material.set_shader_parameter("skin_tone", look.get("skin", 1.0))
	grip_ref = Pose.grip_offset()
	if _mesh == null:
		for b in Pose.BONES:
			_kits.append(MeshKit.new())
		_build()
		_mesh = _skinned(_kits)
		_kits.clear()
		_spear = _skinned([_spear_kit()])
	skeleton = Skeleton3D.new()
	skeleton.name = "Skeleton"
	var skin := Skin.new()
	for b in Pose.BONES:
		skeleton.add_bone("b%d" % b)
		skin.add_bind(b, Transform3D.IDENTITY)
	add_child(skeleton)
	var parts := [_mesh]
	if look.get("spear", false):
		parts.append(_spear)
	for m in parts:
		var mi := MeshInstance3D.new()
		mi.mesh = m
		mi.skin = skin
		mi.material_override = material
		# the skeleton node follows the pelvis, so the body stays within a few metres of it
		mi.custom_aabb = AABB(Vector3(-2.5, -2.5, -2.5), Vector3(5, 5, 5))
		skeleton.add_child(mi)
		mi.skeleton = NodePath("..")


## whether the body casts a shadow (people far away do not: nobody would see it)
func cast_shadows(on: bool) -> void:
	var mode := GeometryInstance3D.SHADOW_CASTING_SETTING_ON if on else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	for mi in skeleton.get_children():
		if mi.cast_shadow != mode:
			mi.cast_shadow = mode


## the per-bone pieces as one skinned mesh; CUSTOM0 carries (bone, material), CUSTOM1 the position
## in the bone's frame (the shader paints by it)
static func _skinned(kits: Array) -> ArrayMesh:
	var V := PackedVector3Array()
	var N := PackedVector3Array()
	var UV := PackedVector2Array()
	var C0 := PackedFloat32Array()
	var C1 := PackedFloat32Array()
	var B := PackedInt32Array()
	var W := PackedFloat32Array()
	var I := PackedInt32Array()
	for kit in kits:
		var k: MeshKit = kit
		var base := V.size()
		V.append_array(k.v)
		N.append_array(k.n)
		UV.append_array(k.uv)
		C0.append_array(k.c0)
		for i in k.v.size():
			var p := k.v[i]
			C1.append_array([p.x, p.y, p.z, 0.0])
			B.append_array([int(k.c0[i * 4]), 0, 0, 0])
			W.append_array([1.0, 0.0, 0.0, 0.0])
		# Godot's front faces wind clockwise: flip
		for t in range(0, k.idx.size(), 3):
			I.append_array([base + k.idx[t], base + k.idx[t + 2], base + k.idx[t + 1]])
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = V
	arrays[Mesh.ARRAY_NORMAL] = N
	arrays[Mesh.ARRAY_TEX_UV] = UV
	arrays[Mesh.ARRAY_CUSTOM0] = C0
	arrays[Mesh.ARRAY_CUSTOM1] = C1
	arrays[Mesh.ARRAY_BONES] = B
	arrays[Mesh.ARRAY_WEIGHTS] = W
	arrays[Mesh.ARRAY_INDEX] = I
	var flags := (Mesh.ARRAY_CUSTOM_RGBA_FLOAT << Mesh.ARRAY_FORMAT_CUSTOM0_SHIFT) | (Mesh.ARRAY_CUSTOM_RGBA_FLOAT << Mesh.ARRAY_FORMAT_CUSTOM1_SHIFT)
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays, [], {}, flags)
	return mesh


## a hunting spear in the right hand: a palm-wood shaft, a dark point
static func _spear_kit() -> MeshKit:
	var kit := MeshKit.new()
	var shaft := [Vector3(0, -0.08, -0.95), Vector3(0, -0.08, 1.05)]
	var n := 6
	for i in 2:
		for s in n + 1:
			var th := float(s) / n * TAU
			var d := Vector3(cos(th), sin(th), 0)
			kit.vertex(shaft[i] + d * 0.018, d, 0.0, 0.0, Pose.HAND_R, 5.0)
	for s in n:
		kit.tri(s, s + n + 1, s + 1)
		kit.tri(s + 1, s + n + 1, s + n + 2)
	var t0 := kit.vc()
	kit.vertex(Vector3(0, -0.08, 1.35), Vector3.BACK, 0.0, 0.0, Pose.HAND_R, 1.0)
	for s in n:
		kit.tri(n + 1 + s, t0, n + 1 + s + 1)
	return kit


## rings: [along, rx, rr, cx, cr] around `axis`; domes close the ends
func _loft(bone: int, mat: float, rings: Array, axis := "y", sides := 16, cap_a := true, cap_b := true, mat_fn = null) -> void:
	var mb: MeshKit = _kits[bone]
	var full := []
	var dir_sign := signf(rings[rings.size() - 1][0] - rings[0][0])
	if dir_sign == 0.0:
		dir_sign = 1.0
	var dome := func(r0: Array, d: float) -> Array:
		var out := []
		for a in [0.45, 0.8, 1.15, 1.45]:
			out.append([r0[0] + d * sin(a) * minf(r0[1], r0[2]) * 0.9, r0[1] * cos(a), r0[2] * cos(a), r0[3] if r0.size() > 3 else 0.0, r0[4] if r0.size() > 4 else 0.0])
		return out
	if cap_a:
		var d: Array = dome.call(rings[0], -dir_sign)
		d.reverse()
		full.append_array(d)
	full.append_array(rings)
	if cap_b:
		full.append_array(dome.call(rings[rings.size() - 1], dir_sign))
	var v0 := mb.vc()
	var i0 := mb.ic()
	for ring in full:
		var t: float = ring[0]
		var cx: float = ring[3] if ring.size() > 3 else 0.0
		var cr: float = ring[4] if ring.size() > 4 else 0.0
		for s in sides:
			var th := float(s) / sides * TAU
			var x: float = cx + sin(th) * ring[1]
			var r: float = cr + cos(th) * ring[2]
			var p := Vector3(x, t, r) if axis == "y" else Vector3(x, r, t)
			var m: float = mat_fn.call(p) if mat_fn != null else mat
			mb.vertex(p, Vector3.ZERO, 0, 0, bone, m)
	for k in full.size() - 1:
		for s in sides:
			var a := v0 + k * sides + s
			var b := v0 + k * sides + (s + 1) % sides
			var c := a + sides
			var d := b + sides
			if (axis == "y") == (dir_sign > 0.0):
				mb.tri(a, b, c)
				mb.tri(b, d, c)
			else:
				mb.tri(a, c, b)
				mb.tri(b, c, d)
	mb.smooth_normals(v0, mb.vc(), i0, mb.ic())


## a thin ring (band) around a bone
func _band(bone: int, mat: float, y: float, rx: float, rz: float, h: float, tilt := 0.0, cz := 0.0) -> void:
	_loft(bone, mat, [[y - h / 2, rx, rz, 0.0, cz], [y + h / 2, rx, rz, 0.0, cz + tilt]], "y", 18, false, false)


func _build() -> void:
	# pelvis and torso
	_loft(Pose.PELVIS, M_SKIN, [[-0.12, 0.1, 0.08, 0.0, 0.0], [-0.06, 0.15, 0.1, 0.0, -0.01], [0.02, 0.155, 0.105, 0.0, -0.01], [0.1, 0.14, 0.098]])
	_loft(Pose.SPINE, M_SKIN, [[0.0, 0.14, 0.098], [0.12, 0.132, 0.093, 0.0, 0.004], [0.25, 0.158, 0.103, 0.0, 0.012], [0.34, 0.172, 0.108, 0.0, 0.012], [0.42, 0.176, 0.095], [0.48, 0.12, 0.075, 0.0, -0.01]], "y", 20)
	_loft(Pose.NECK, M_SKIN, [[-0.02, 0.058, 0.055], [0.1, 0.05, 0.05]], "y", 16, false)
	# head: ellipsoid with a forward jaw; hair painted by position
	var head := []
	for k in 10:
		var a := -PI / 2 + k / 9.0 * PI
		var y := 0.11 + sin(a) * 0.118
		var s := cos(a)
		head.append([y, 0.086 * s + 0.004, 0.1 * s, 0.0, 0.012 * (1.0 - absf(sin(a))) + (0.01 if y < 0.07 else 0.0)])
	var hair := func(p: Vector3) -> float:
		var hairline := lerpf(0.158, 0.035, Terrain.ss(0.05, -0.07, p.z))
		return M_HAIR if p.y > hairline else M_SKIN
	_loft(Pose.HEAD, M_SKIN, head.slice(1, head.size() - 1), "y", 20, true, true, hair)
	# nose
	_loft(Pose.HEAD, M_SKIN, [[0.1, 0.012, 0.008, 0.0, 0.1], [0.07, 0.017, 0.016, 0.0, 0.108]], "y", 8)

	for side in [1, -1]:
		var L: bool = side > 0
		var ua := Pose.UPPER_ARM_L if L else Pose.UPPER_ARM_R
		var fa := Pose.FORE_ARM_L if L else Pose.FORE_ARM_R
		var hd := Pose.HAND_L if L else Pose.HAND_R
		var th := Pose.THIGH_L if L else Pose.THIGH_R
		var sh := Pose.SHIN_L if L else Pose.SHIN_R
		var ft := Pose.FOOT_L if L else Pose.FOOT_R
		_loft(ua, M_SKIN, [[0.035, 0.056, 0.056], [-0.06, 0.054, 0.052], [-0.14, 0.049, 0.047], [-0.27, 0.038, 0.038]])
		_loft(fa, M_SKIN, [[0.0, 0.038, 0.036], [-0.07, 0.043, 0.039], [-0.24, 0.028, 0.023]])
		_loft(hd, M_SKIN, [[0.0, 0.027, 0.018], [-0.05, 0.042, 0.018], [-0.1, 0.032, 0.016]], "y", 12)
		_loft(th, M_SKIN, [[0.04, 0.092, 0.092], [-0.1, 0.085, 0.082], [-0.3, 0.064, 0.062], [-0.44, 0.05, 0.05]])
		_loft(sh, M_SKIN, [[0.0, 0.05, 0.052], [-0.1, 0.055, 0.058, 0.0, -0.012], [-0.25, 0.042, 0.042], [-0.42, 0.031, 0.031]])
		_loft(ft, M_SKIN, [[-0.05, 0.034, 0.034, 0.0, -0.025], [0.03, 0.043, 0.03, 0.0, -0.048], [0.12, 0.046, 0.018, 0.0, -0.065], [0.18, 0.034, 0.012, 0.0, -0.07]], "z", 12)
		# cotton bands dyed with urucum, white knee and ankle bands
		_band(ua, M_RED, -0.06, 0.059, 0.057, 0.04)
		_band(sh, M_WHITE, -0.05, 0.057, 0.059, 0.03)
		_band(sh, M_WHITE, -0.37, 0.036, 0.036, 0.025)
		_band(fa, M_WHITE, -0.2, 0.033, 0.03, 0.02)

	# waistband and necklace
	_band(Pose.PELVIS, M_RED, 0.075, 0.148, 0.106, 0.035)
	_band(Pose.SPINE, M_WHITE, 0.465, 0.105, 0.085, 0.018, -0.05, -0.004)
	_band(Pose.SPINE, M_RED, 0.44, 0.13, 0.1, 0.012, -0.07, -0.004)

	# loincloth flaps
	for f in [[Pose.FLAP_F, 1.0], [Pose.FLAP_B, -1.0]]:
		var mb: MeshKit = _kits[f[0]]
		var dz: float = f[1]
		var v0 := mb.vc()
		var rows := 5
		for k in rows + 1:
			var t := float(k) / rows
			var y := -t * 0.27
			var z := dz * 0.02 * sin(t * 2.5)
			var w := 0.085 - t * 0.02
			mb.vertex(Vector3(-w, y, z), Vector3(0, 0, dz), 0, t, f[0], M_RED)
			mb.vertex(Vector3(w, y, z), Vector3(0, 0, dz), 1, t, f[0], M_RED)
		for k in rows:
			var a := v0 + k * 2
			mb.tri(a, a + 2, a + 1)
			mb.tri(a + 1, a + 2, a + 3)

	# cocar: woven straw band and a fan of macaw feathers over the crown
	_loft(Pose.HEAD, M_STRAW, [[0.125, 0.093, 0.107, 0.0, 0.012], [0.16, 0.089, 0.103, 0.0, 0.008]], "y", 20, false, false)
	var NF := 21
	var mb: MeshKit = _kits[Pose.HEAD]
	for f in NF:
		var a := (float(f) / (NF - 1) - 0.5) * PI * 1.15
		var length := 0.2 + 0.2 * cos(a * 0.9)
		var base := Vector3(sin(a) * 0.09, 0.15 + cos(a) * 0.035, -0.02)
		var d := Vector3(sin(a), cos(a) * 1.1, -0.45).normalized()
		var side := d.cross(Vector3(0, 0, 1)).normalized()
		var n := side.cross(d).normalized()
		var w := 0.028
		var v0 := mb.vc()
		var variant := float(f % 2)
		for k in 4:
			var t := k / 3.0
			var p := base + d * (length * t) + Vector3(0, 0, -0.04 * t * t)
			mb.vertex(p - side * w, n, variant, t, Pose.HEAD, M_FEATHER)
			mb.vertex(p + side * w, n, variant + 0.5, t, Pose.HEAD, M_FEATHER)
		for k in 3:
			var q := v0 + k * 2
			mb.tri(q, q + 2, q + 1)
			mb.tri(q + 1, q + 2, q + 3)


## Place and pose the body. On a vine the hands (grip) are the reference; otherwise the pelvis.
## `ground` (a Callable x, z -> height) turns on the feet IK on uneven ground.
func pose(state: Dictionary, hide_head := false) -> void:
	var root_r := Pose.root_basis(state.body_up, state.forward)
	var R := Pose.rotations(state.pose)
	var pel: Vector3 = state.pelvis if state.has("pelvis") else state.grip - root_r * grip_ref
	var ground = state.get("ground")
	var drop := 0.0
	if ground != null:
		# feet on uneven ground: drop the hips to the lower foot, then bend each leg onto the slope
		var g0: float = ground.call(pel.x, pel.z)
		var pre := Pose.fk(R, root_r, pel)
		var WPp: Array[Vector3] = pre[1]
		for f in [Pose.FOOT_L, Pose.FOOT_R]:
			drop = maxf(drop, g0 - ground.call(WPp[f].x, WPp[f].z))
		drop = clampf(drop, 0.0, 0.3)
		pel.y -= drop
	var r := Pose.fk(R, root_r, pel)
	var WR: Array[Basis] = r[0]
	var WP: Array[Vector3] = r[1]
	if ground != null:
		var g0: float = ground.call(state.pelvis.x, state.pelvis.z)
		Pose.leg_ik(WR, WP, func(A: Vector3) -> float: return clampf(ground.call(A.x, A.z) - (g0 - drop), -0.35, 0.5))
	# the skeleton sits at the pelvis; the bones are posed relative to it
	global_position = pel
	for b in Pose.BONES:
		skeleton.set_bone_pose_position(b, WP[b] - pel)
		skeleton.set_bone_pose_rotation(b, WR[b].get_rotation_quaternion())
		# first person: collapse the head and cocar so the camera does not see them from inside
		skeleton.set_bone_pose_scale(b, Vector3.ONE * (0.001 if hide_head and b == Pose.HEAD else 1.0))
	head_pos = WP[Pose.HEAD] + WR[Pose.HEAD] * Vector3(0, 0.12, 0.05)
	head_fwd = WR[Pose.HEAD] * Vector3(0, 0, 1)
	center = WP[Pose.SPINE] + WR[Pose.SPINE] * Vector3(0, 0.15, 0)
	pelvis = pel
	hands = Pose.hand_mid(WR, WP)
