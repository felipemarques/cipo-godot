@tool
class_name Pose
extends RefCounted

## Skeleton, forward kinematics and procedural poses of the hunter.
##
## A pose is a flat vector of joint angles, so any two poses blend with a plain lerp:
##   0-2 spine x y z · 3-4 neck x y · 5-6 head x y
##   7-11 left arm: flex, out, twist, elbow, wrist · 12-16 right arm
##   17-20 left leg: hip, spread, knee, ankle · 21-24 right leg
## "out" and "spread" move a limb away from the body on either side; "flex" swings it forward.
## Body frame: +y up, +z forward, +x the hunter's left.

enum { PELVIS, SPINE, NECK, HEAD, UPPER_ARM_L, FORE_ARM_L, HAND_L, UPPER_ARM_R, FORE_ARM_R, HAND_R,
	THIGH_L, SHIN_L, FOOT_L, THIGH_R, SHIN_R, FOOT_R, FLAP_F, FLAP_B }

const BONES := 18
const SIZE := 25
const PARENT := [-1, 0, 1, 2, 1, 4, 5, 1, 7, 8, 0, 10, 11, 0, 13, 14, 0, 0]
const OFFSET := [
	Vector3(0, 0, 0), Vector3(0, 0.08, 0), Vector3(0, 0.47, -0.005), Vector3(0, 0.09, 0.012),
	Vector3(0.185, 0.43, -0.01), Vector3(0, -0.28, 0), Vector3(0, -0.25, 0),
	Vector3(-0.185, 0.43, -0.01), Vector3(0, -0.28, 0), Vector3(0, -0.25, 0),
	Vector3(0.095, -0.05, 0), Vector3(0, -0.43, 0), Vector3(0, -0.42, 0),
	Vector3(-0.095, -0.05, 0), Vector3(0, -0.43, 0), Vector3(0, -0.42, 0),
	Vector3(0, -0.02, 0.105), Vector3(0, -0.02, -0.115),
]


static func _p() -> PackedFloat32Array:
	var p := PackedFloat32Array()
	p.resize(SIZE)
	return p


static func _arm(p: PackedFloat32Array, side: int, flex: float, out: float, elbow: float, twist := 0.0, wrist := 0.1) -> void:
	var o := 7 if side > 0 else 12
	p[o] = flex
	p[o + 1] = out
	p[o + 2] = twist
	p[o + 3] = elbow
	p[o + 4] = wrist


static func _leg(p: PackedFloat32Array, side: int, hip: float, spread: float, knee: float, ankle: float) -> void:
	var o := 17 if side > 0 else 21
	p[o] = hip
	p[o + 1] = spread
	p[o + 2] = knee
	p[o + 3] = ankle


static func _spine(p: PackedFloat32Array, x: float, y := 0.0, z := 0.0) -> void:
	p[0] = x
	p[1] = y
	p[2] = z


static func _head(p: PackedFloat32Array, nx: float, ny: float, hx: float, hy := 0.0) -> void:
	p[3] = nx
	p[4] = ny
	p[5] = hx
	p[6] = hy


static func blend(a: PackedFloat32Array, b: PackedFloat32Array, t: float) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	out.resize(SIZE)
	for i in SIZE:
		out[i] = a[i] + (b[i] - a[i]) * t
	return out


static func ss(a: float, b: float, x: float) -> float:
	return Terrain.ss(a, b, x)


# ---- the poses ----

## on the vine: both hands overhead, side by side on the rope
static func _grip_arms(p: PackedFloat32Array) -> void:
	_arm(p, 1, PI - 0.08, -0.3, 0.12)
	_arm(p, -1, PI - 0.08, -0.3, 0.12)


static func _swing_legs(s: float) -> Array:
	var kick := ss(0.0, 0.75, s)
	var hip := lerpf(0.25, 1.25, kick)
	var knee := lerpf(0.85, 0.2, ss(0.15, 0.7, s)) + 0.25 * ss(0.75, 1.0, s)
	return [hip + 0.08, knee, hip - 0.08, knee + 0.1]


static func _legs_from(p: PackedFloat32Array, l: Array, spread := 0.08) -> void:
	_leg(p, 1, l[0], spread, l[1], 0.25 + l[1] * 0.3)
	_leg(p, -1, l[2], spread, l[3], 0.25 + l[3] * 0.3)


static func swing(s: float) -> PackedFloat32Array:
	var p := _p()
	_grip_arms(p)
	_legs_from(p, _swing_legs(s))
	_spine(p, -0.12 + 0.2 * ss(0.2, 0.8, s))
	_head(p, 0.1, 0, 0.25 - 0.3 * s)
	return p


static func flight(s: float) -> PackedFloat32Array:
	var p := _p()
	var r := pow(sin(PI * s), 0.8)
	# the leading (left) arm reaches ahead for the next vine, the right arm opens for balance
	_arm(p, 1, PI - 0.08 - 0.9 * r, -0.3 - 0.1 * r, 0.12 + 0.25 * r)
	_arm(p, -1, lerpf(PI - 0.08, 0.9, r), lerpf(-0.3, 1.1, r), 0.12 + 0.5 * r)
	var ph := s * TAU * 1.1
	var run := [0.7 + 0.6 * sin(ph), 1.0 - 0.5 * cos(ph), 0.7 - 0.6 * sin(ph), 1.0 + 0.5 * cos(ph)]
	var start := _swing_legs(1.0)
	var end := _swing_legs(0.0)
	var a := ss(0.0, 0.3, s)
	var b := ss(0.72, 1.0, s)
	var legs := []
	for i in 4:
		legs.append(lerpf(lerpf(start[i], run[i], a), end[i], b))
	_legs_from(p, legs, 0.08 + 0.1 * r)
	_spine(p, lerpf(0.08, -0.12, s) + 0.15 * r)
	_head(p, 0.1, 0, lerpf(-0.05, 0.25, s) - 0.2 * r)
	return p


## falling hard: arms and legs thrash
static func fall(t: float) -> PackedFloat32Array:
	var p := _p()
	var w := ss(0.0, 0.35, t)
	_arm(p, 1, PI - 0.1 - 0.4 * w + 0.15 * sin(t * 11.0) * w, -0.3 + 0.5 * w, 0.2 + 0.4 * w)
	_arm(p, -1, lerpf(PI - 0.08, 2.0 + 0.8 * sin(t * 9.0 + 1.0), w), lerpf(-0.3, 1.2 + 0.3 * sin(t * 7.0), w), 0.3 + 0.4 * w)
	var run := t * 11.0
	_leg(p, 1, lerpf(1.2, 0.5 + 0.7 * sin(run), w), 0.15, lerpf(0.3, 0.9 - 0.5 * cos(run), w), 0.5)
	_leg(p, -1, lerpf(1.1, 0.5 - 0.7 * sin(run), w), 0.15, lerpf(0.4, 0.9 + 0.5 * cos(run), w), 0.5)
	_spine(p, lerpf(0.1, -0.25, w), 0.1 * sin(t * 5.0))
	_head(p, lerpf(0.1, 0.35, w), 0, lerpf(0.2, 0.45, w))
	return p


## under water: arms sweep down to stop the plunge, then pull him back up
static func plunge(s: float) -> PackedFloat32Array:
	var p := _p()
	var sweep := ss(0.0, 0.5, s)
	_arm(p, 1, lerpf(2.6, 0.6, sweep), lerpf(0.4, 1.3, sweep), 0.5)
	_arm(p, -1, lerpf(2.6, 0.6, sweep), lerpf(0.4, 1.3, sweep), 0.5)
	var kick := sin(s * PI * 5.0)
	_leg(p, 1, 0.3 + 0.35 * kick, 0.2, 0.7 + 0.3 * kick, 0.8)
	_leg(p, -1, 0.3 - 0.35 * kick, 0.2, 0.7 - 0.3 * kick, 0.8)
	_spine(p, 0.25)
	_head(p, -0.2, 0, -0.2)
	return p


## treading water
static func tread(t: float) -> PackedFloat32Array:
	var p := _p()
	var scull := sin(t * 3.2)
	_arm(p, 1, 0.55 + 0.25 * scull, 1.15, 0.9 - 0.3 * scull, 0.4 * scull)
	_arm(p, -1, 0.55 - 0.25 * scull, 1.15, 0.9 + 0.3 * scull, -0.4 * scull)
	var e := t * 3.2
	_leg(p, 1, 0.9 + 0.35 * sin(e), 0.45, 1.5 + 0.2 * cos(e), 0.6)
	_leg(p, -1, 0.9 - 0.35 * sin(e), 0.45, 1.5 - 0.2 * cos(e), 0.6)
	_spine(p, 0.12)
	_head(p, -0.15, 0, -0.25)
	return p


## front crawl; in the body frame "forward" is the swimmer's face, which points at the riverbed
static func swim(t: float) -> PackedFloat32Array:
	var p := _p()
	var cycle := 1.35
	for side in [1, -1]:
		var u := fposmod(t / cycle + (0.0 if side > 0 else 0.5), 1.0)
		var flex: float
		var out: float
		var elbow: float
		if u < 0.6:
			# pull: from overhead, under the body, back to the hip
			var k := u / 0.6
			flex = PI * (1.0 - k)
			out = 0.15
			elbow = 0.35 + 0.5 * sin(PI * k)
		else:
			# recovery over the back with a high elbow
			var k := (u - 0.6) / 0.4
			flex = -PI * k
			out = 0.45 * sin(PI * k) + 0.15
			elbow = 1.3 * sin(PI * k)
		_arm(p, side, flex, out, elbow)
	var f := sin(t * 9.0)
	_leg(p, 1, 0.1 * f, 0.08, 0.25 + 0.2 * f, 0.9)
	_leg(p, -1, -0.1 * f, 0.08, 0.25 - 0.2 * f, 0.9)
	# breathe to the right side every stroke cycle
	var breath := pow(maxf(0.0, sin((t / cycle) * TAU - 1.2)), 3.0)
	_spine(p, 0, 0, 0.12 * sin((t / cycle) * TAU))
	_head(p, -0.55, -0.9 * breath, -0.2)
	return p


## One locomotion cycle from a walk to a sprint. `cycle` is 0..1 per stride (two steps), `k` blends
## walk (0) → sprint (1); `lean` tilts into acceleration, `look` turns the head.
static func loco(cycle: float, k: float, lean: float, roll: float, look: Vector2) -> PackedFloat32Array:
	var p := _p()
	k = clampf(k, 0.0, 1.0)
	var th := cycle * TAU
	var hip_amp := lerpf(0.42, 1.0, k)
	var hip_off := lerpf(0.08, 0.3, k)
	var lift := lerpf(0.55, 1.75, k)
	var bend := lerpf(0.12, 0.35, k)
	for side in [1, -1]:
		var a := th + (0.0 if side > 0 else PI)
		var sw := sin(a)
		# the knee folds as the leg swings through, the foot rolls off the toes
		var fold := pow(maxf(0.0, sin(a + 1.35)), lerpf(1.5, 1.1, k))
		var ankle := 0.15 + lerpf(0.25, 0.6, k) * maxf(0.0, -cos(a + 0.4))
		_leg(p, side, hip_amp * sw + hip_off, 0.05, bend + lift * fold, ankle)
		# arms swing against the legs
		var arm_swing := lerpf(0.32, 0.95, k) * -sw
		_arm(p, side, arm_swing + lerpf(0.05, 0.25, k), lerpf(0.12, 0.2, k), lerpf(0.25, 1.6, k) + 0.25 * maxf(0.0, -sw) * k)
	var twist := lerpf(0.07, 0.16, k) * sin(th)
	_spine(p, lerpf(0.05, 0.32, k) + lean, -twist, roll * 0.5)
	_head(p, lerpf(-0.02, -0.18, k) + look.y * 0.4, look.x * 0.45 + twist * 0.8, look.y * 0.4, look.x * 0.45)
	return p


## standing still: breathing, weight on one hip, head following the camera
static func idle(t: float, look: Vector2) -> PackedFloat32Array:
	var p := _p()
	var breathe := sin(t * 1.9) * 0.025
	var shift := sin(t * 0.35) * 0.5 + 0.5
	_leg(p, 1, 0.04, 0.1 + 0.03 * shift, 0.05 + 0.1 * shift, 0.04)
	_leg(p, -1, 0.04, 0.1 + 0.03 * (1.0 - shift), 0.05 + 0.1 * (1.0 - shift), 0.04)
	_arm(p, 1, 0.06 + breathe, 0.15, 0.22)
	_arm(p, -1, 0.06 + breathe, 0.15, 0.22)
	_spine(p, -0.03 + breathe, 0, (shift - 0.5) * 0.06)
	_head(p, look.y * 0.45, look.x * 0.5, look.y * 0.45, look.x * 0.5)
	return p


## a jump: `vy` vertical speed, `leap` 0 standing … 1 running long jump, `lead` which leg leads
static func jump_air(vy: float, leap: float, lead: int) -> PackedFloat32Array:
	var p := _p()
	var rise := clampf(vy / 5.0, -1.0, 1.0)
	# standing: knees come up at the top; running: a stride held in the air
	var tuck_k := (1.0 - absf(rise)) * (1.0 - leap)
	var reach := clampf(-vy / 8.0, 0.0, 1.0) # reaching down for the ground
	var front := lerpf(0.4 + 0.9 * tuck_k, 1.1, leap) * (1.0 - reach * 0.5)
	var back := lerpf(0.4 + 0.9 * tuck_k, -0.45, leap) * (1.0 - reach * 0.6)
	_leg(p, lead, front, 0.08, lerpf(0.6 + 1.1 * tuck_k, 0.5, leap) * (1.0 - reach * 0.5), 0.4)
	_leg(p, -lead, back, 0.08, lerpf(0.6 + 1.1 * tuck_k, 1.3, leap) * (1.0 - reach * 0.4), 0.5)
	# arms drive up on the way up and open out for balance coming down
	var up := lerpf(0.6, 2.4, maxf(rise, 0.0)) * (1.0 - reach) + 0.9 * reach
	_arm(p, 1, up, 0.2 + 0.7 * reach, 0.5)
	_arm(p, -1, up, 0.2 + 0.7 * reach, 0.5)
	_spine(p, 0.1 + 0.25 * leap - 0.15 * maxf(rise, 0.0))
	_head(p, 0.05, 0, 0.1 * reach)
	return p


## climbing a trunk: hands reach up one after the other, the opposite foot pushes on a peg, the body
## hugs the bark and the head looks up; `cycle` advances one reach per metre or so
static func climb(cycle: float) -> PackedFloat32Array:
	var p := _p()
	var a := cycle * TAU
	for side in [1, -1]:
		var s := sin(a + (0.0 if side > 0 else PI))
		_arm(p, side, 2.3 + 0.55 * s, 0.35, 0.55 - 0.4 * s, 0.0, 0.3)
		_leg(p, side, 0.85 - 0.55 * s, 0.3, 1.25 - 0.55 * s, 0.35)
	_spine(p, 0.18, 0.06 * sin(a), 0.0)
	_head(p, -0.25, 0.0, -0.3)
	return p


## grupado: knees to the chest, hands on the shins
static func tuck() -> PackedFloat32Array:
	var p := _p()
	_leg(p, 1, 2.3, 0.12, 2.5, 0.9)
	_leg(p, -1, 2.3, 0.12, 2.5, 0.9)
	_arm(p, 1, 1.25, -0.1, 1.5)
	_arm(p, -1, 1.25, -0.1, 1.5)
	_spine(p, 0.55)
	_head(p, 0.35, 0, 0.3)
	return p


## estendido: straight body, arms open
static func layout() -> PackedFloat32Array:
	var p := _p()
	_leg(p, 1, 0.05, 0.04, 0.05, 0.9)
	_leg(p, -1, 0.05, 0.04, 0.05, 0.9)
	_arm(p, 1, 1.6, 1.2, 0.1)
	_arm(p, -1, 1.6, 1.2, 0.1)
	_spine(p, -0.1)
	_head(p, -0.1, 0, -0.05)
	return p


## arms wrapped in for a fast twist
static func twist() -> PackedFloat32Array:
	var p := _p()
	_leg(p, 1, 0.1, 0.0, 0.1, 0.9)
	_leg(p, -1, 0.1, 0.0, 0.1, 0.9)
	_arm(p, 1, 0.5, -0.9, 2.2)
	_arm(p, -1, 0.5, -0.9, 2.2)
	return p


## knees bent to take a landing
static func crouch(k: float) -> PackedFloat32Array:
	var p := _p()
	_leg(p, 1, 1.1 * k, 0.2, 1.8 * k, 0.6 * k)
	_leg(p, -1, 1.1 * k, 0.2, 1.8 * k, 0.6 * k)
	_arm(p, 1, 0.9 * k, 0.5, 0.6)
	_arm(p, -1, 0.9 * k, 0.5, 0.6)
	_spine(p, 0.5 * k)
	_head(p, -0.3 * k, 0, -0.2 * k)
	return p


static func stand() -> PackedFloat32Array:
	var p := _p()
	_arm(p, 1, 0.08, 0.18, 0.2)
	_arm(p, -1, 0.08, 0.18, 0.2)
	_leg(p, 1, 0.02, 0.09, 0.06, 0.03)
	_leg(p, -1, 0.02, 0.09, 0.06, 0.03)
	_spine(p, -0.05)
	_head(p, 0.05, 0, 0.0)
	return p


# ---- kinematics ----

static func _rx(a: float) -> Basis:
	return Basis(Vector3.RIGHT, a)


static func _ry(a: float) -> Basis:
	return Basis(Vector3.UP, a)


static func _rz(a: float) -> Basis:
	return Basis(Vector3.BACK, a)


static func _limb(flex: float, out: float, twist_a: float, side: int) -> Basis:
	return _rx(-flex) * _rz(out * side) * _ry(twist_a)


## local joint rotations for a pose vector
static func rotations(p: PackedFloat32Array) -> Array[Basis]:
	var R: Array[Basis] = []
	R.resize(BONES)
	for b in BONES:
		R[b] = Basis.IDENTITY
	R[SPINE] = _ry(p[1]) * _rx(p[0]) * _rz(p[2])
	R[NECK] = _ry(p[4]) * _rx(p[3])
	R[HEAD] = _ry(p[6]) * _rx(p[5])
	for side_data in [[1, 7, UPPER_ARM_L, FORE_ARM_L, HAND_L], [-1, 12, UPPER_ARM_R, FORE_ARM_R, HAND_R]]:
		var o: int = side_data[1]
		R[side_data[2]] = _limb(p[o], p[o + 1], p[o + 2], side_data[0])
		R[side_data[3]] = _rx(-p[o + 3])
		R[side_data[4]] = _rx(p[o + 4])
	for side_data in [[1, 17, THIGH_L, SHIN_L, FOOT_L], [-1, 21, THIGH_R, SHIN_R, FOOT_R]]:
		var o: int = side_data[1]
		R[side_data[2]] = _limb(p[o], p[o + 1], 0.0, side_data[0])
		R[side_data[3]] = _rx(p[o + 2])
		R[side_data[4]] = _rx(p[o + 3])
	# the loincloth follows the thighs
	var hip_avg := (p[17] + p[21]) / 2.0
	R[FLAP_F] = _rx(-maxf(0.0, hip_avg) * 0.85)
	R[FLAP_B] = _rx(maxf(0.0, -hip_avg) * 0.85 + 0.12)
	return R


## world rotations and positions of every bone
static func fk(R: Array[Basis], root_r: Basis, root_p: Vector3) -> Array:
	var WR: Array[Basis] = []
	var WP: Array[Vector3] = []
	WR.resize(BONES)
	WP.resize(BONES)
	for b in BONES:
		var par: int = PARENT[b]
		if par < 0:
			WR[b] = root_r * R[b]
			WP[b] = root_p
		else:
			WR[b] = WR[par] * R[b]
			WP[b] = WP[par] + WR[par] * OFFSET[b]
	return [WR, WP]


static func hand_mid(WR: Array[Basis], WP: Array[Vector3]) -> Vector3:
	var hl := WP[HAND_L] + WR[HAND_L] * Vector3(0, -0.06, 0)
	var hr := WP[HAND_R] + WR[HAND_R] * Vector3(0, -0.06, 0)
	return hl.lerp(hr, 0.5)


static func _between(a: Vector3, b: Vector3) -> Basis:
	var ax := a.cross(b)
	if ax.length() < 1e-6:
		return Basis.IDENTITY
	return Basis(ax.normalized(), a.angle_to(b))


## Two-bone leg IK after FK: put each ankle `lift(ankle)` metres higher (or lower), bending the knee
## in the plane the animation already uses and keeping the foot's orientation.
static func leg_ik(WR: Array[Basis], WP: Array[Vector3], lift: Callable) -> void:
	for bones in [[THIGH_L, SHIN_L, FOOT_L], [THIGH_R, SHIN_R, FOOT_R]]:
		var t: int = bones[0]
		var s: int = bones[1]
		var f: int = bones[2]
		var H := WP[t]
		var K := WP[s]
		var A := WP[f]
		var dy: float = lift.call(A)
		if absf(dy) < 0.005:
			continue
		var L1 := H.distance_to(K)
		var L2 := K.distance_to(A)
		var T := A + Vector3(0, dy, 0)
		var d := clampf((T - H).length(), 0.05, L1 + L2 - 0.002)
		var u := (T - H).normalized()
		var knee_dir := (K - H) - u * (K - H).dot(u)
		if knee_dir.length() < 1e-4:
			knee_dir = WR[t] * Vector3(0, 0, 1)
		knee_dir = knee_dir.normalized()
		var a := (L1 * L1 - L2 * L2 + d * d) / (2.0 * d)
		var hh := sqrt(maxf(0.0, L1 * L1 - a * a))
		var K2 := H + u * a + knee_dir * hh
		var T2 := H + u * d
		var Rq := _between((K - H).normalized(), (K2 - H).normalized())
		var shin_old := Rq * (A - K).normalized()
		var Rs := _between(shin_old, (T2 - K2).normalized())
		WR[t] = Rq * WR[t]
		WR[s] = Rs * (Rq * WR[s])
		WP[s] = K2
		WP[f] = T2


## root rotation whose y axis is `up` and whose z axis leans towards `forward`
static func root_basis(up: Vector3, forward: Vector3) -> Basis:
	var y := up.normalized()
	var z := forward - y * forward.dot(y)
	if z.length() < 1e-4:
		z = Vector3.UP if absf(y.y) < 0.9 else Vector3.BACK
	z = z.normalized()
	return Basis(y.cross(z), y, z)


## where the hands grip, in body space, in the canonical hanging pose
static func grip_offset() -> Vector3:
	var p := _p()
	_grip_arms(p)
	var r := fk(rotations(p), Basis.IDENTITY, Vector3.ZERO)
	return hand_mid(r[0], r[1])
