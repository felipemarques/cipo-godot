@tool
class_name Forest
extends RefCounted

## The rainforest. The web version grew every tree as unique geometry; here most of the forest is a
## set of prototype trees and plants grown once at the origin and scattered with MultiMesh instancing,
## which is what keeps it light enough for GDScript and for phones.
##
##   route trees   unique giants whose long limbs reach out to hold the ring of lianas
##   prototypes    broadleaf trees, emergents, açaí clumps, mid-storey trees, understorey plants
##   corridor      no limb, crown or trunk may enter the band the hunter flies through
##
## Leaves come in two sets: the full crowns up close and a sparse set of larger cards far away,
## cross-faded by distance in the leaf shader (dithered through alpha-to-coverage).

const K_BARK := 0.0
const K_PALM := 1.0
const K_LIANA := 2.0
const K_GREEN := 3.0
const T_TWIG := 0
const T_PALM := 1
const T_FERN := 2
const T_HEART := 3
const TILES := 4.0
const CELL := 80.0
const FAR_BLOCK := 200.0
const CANOPY_RES := 128
const CANOPY_TOP := 30.0

var rand: Rng
var route: SwingRoute
var quality: Dictionary
var mats: Dictionary

var trunks: Array = [] # {x, z, r} for collisions (the visible trees)
var route_trunks: Array = []
var canopy_base := PackedFloat32Array() # the route trees' crowns
var records: Array = [] # every scattered tree: {xf, rank, trunk, foot}
var groups: Array = [] # {nodes, ranks}: MultiMeshes whose instances share one rank order
var nodes := {bark_near = [], bark_far = [], crown = [], shadow = [], plant = []}
var density := Vector2(1.0, 1.0) # trees, understorey plants
var route_trees: Array = []
var hooks: Array = []
var canopy := PackedFloat32Array()

# what the geometry functions write into
var bark: MeshKit
var leaves: MeshKit
var far: MeshKit
var bark_low: MeshKit
var under_sign := 1.0
var checking := true
var crowns: Array = [] # [x, z, r, w] of the leaf clusters being grown
var high: Array = [] # Vector4(x, y, z, margin): points that must stay out of the corridor

var _phi0 := 0.0
var _dphi := 0.0
var _segs := {} # trail segments by 40 m cell, each registered wherever it could be the nearest
const SEG_CELL := 40.0


func _init(route_: SwingRoute, quality_: Dictionary, mats_: Dictionary, seed_value := 20240917) -> void:
	rand = Rng.new(seed_value)
	route = route_
	quality = quality_
	mats = mats_
	var a0 := route.anchors[0]
	var a1 := route.anchors[1]
	_phi0 = atan2(a0.z, a0.x)
	_dphi = wrapf(atan2(a1.z, a1.x) - _phi0, -PI, PI)
	canopy.resize(CANOPY_RES * CANOPY_RES)
	for seg in route.segments:
		var a: Vector3 = seg[0]
		var b: Vector3 = seg[1]
		for i in range(floori((minf(a.x, b.x) - 34.0) / SEG_CELL), floori((maxf(a.x, b.x) + 34.0) / SEG_CELL) + 1):
			for j in range(floori((minf(a.z, b.z) - 34.0) / SEG_CELL), floori((maxf(a.z, b.z) + 34.0) / SEG_CELL) + 1):
				var k := Vector2i(i, j)
				if not _segs.has(k):
					_segs[k] = []
				_segs[k].append(seg)


# ---------- the corridor ----------

## distance to the lianas' paths: the ring (only the few edges around the point's bearing can be
## closest) and the trails
func path_dist(x: float, z: float) -> float:
	var n := route.count
	var k := int(round(wrapf(atan2(z, x) - _phi0, -PI, PI) / _dphi))
	var best := 1e9
	for s in range(k - 2, k + 2):
		var a := route.anchors[posmod(s, n)]
		var b := route.anchors[posmod(s + 1, n)]
		var dx := b.x - a.x
		var dz := b.z - a.z
		var t := clampf(((x - a.x) * dx + (z - a.z) * dz) / (dx * dx + dz * dz), 0.0, 1.0)
		best = minf(best, Vector2(x - a.x - dx * t, z - a.z - dz * t).length())
	# and the trails out to the tree houses
	for seg in _segs.get(Vector2i(floori(x / SEG_CELL), floori(z / SEG_CELL)), []):
		var a: Vector3 = seg[0]
		var b: Vector3 = seg[1]
		var dx := b.x - a.x
		var dz := b.z - a.z
		var t := clampf(((x - a.x) * dx + (z - a.z) * dz) / maxf(dx * dx + dz * dz, 1e-6), 0.0, 1.0)
		best = minf(best, Vector2(x - a.x - dx * t, z - a.z - dz * t).length())
	return best


## the band the hunter (and the chase camera) flies through
func blocked(p: Vector3, margin := 0.0) -> bool:
	return p.y > 6.0 and p.y < route.anchor_height + 1.0 and path_dist(p.x, p.z) < 5.5 + margin


func _any_blocked(pts: Array, margin: float) -> bool:
	if not checking:
		for p in pts:
			if p.y > 5.0:
				high.append(Vector4(p.x, p.y, p.z, margin))
		return false
	for p in pts:
		if blocked(p, margin):
			return true
	return false


# ---------- primitives ----------

## a tube along `pts`; the distant version of the tree gets the same tube with fewer sides, and
## skips the thin ones (twigs, lianas) that would be sub-pixel out there
func tube(pts: Array, radii: Array, sides: int, kind: float, buttress := 0.0, fins := 5, fin_seed := 0.0, ground_y := 0.0) -> void:
	_tube(bark, pts, radii, sides, kind, buttress, fins, fin_seed, ground_y)
	if bark_low != null and kind != K_LIANA and radii.max() >= 0.09:
		_tube(bark_low, pts, radii, clampi(sides / 3 + 2, 4, 8), kind, buttress, fins, fin_seed, ground_y)


func _tube(kit: MeshKit, pts: Array, radii: Array, sides: int, kind: float, buttress: float, fins: int, fin_seed: float, ground_y: float) -> void:
	var fr := MeshKit.frames(pts)
	var v0 := kit.vc()
	var i0 := kit.ic()
	var length := 0.0
	for k in fr.size():
		if k > 0:
			length += pts[k].distance_to(pts[k - 1])
		var f: Dictionary = fr[k]
		var h: float = f.p.y - ground_y
		var ao := 0.45 + 0.55 * Terrain.ss(-0.5, 9.0, h)
		for s in sides + 1:
			var th := float(s) / sides * TAU
			var d: Vector3 = f.n * cos(th) + f.b * sin(th)
			var r: float = radii[k]
			if buttress > 0.0:
				r *= 1.0 + buttress * exp(-maxf(h, 0.0) / 2.4) * pow(maxf(0.0, cos(fins * th / 2.0 + fin_seed)), 10.0) * 3.2
			kit.vertex(f.p + d * r, d, float(s) / sides, length, ao, kind)
	var row := sides + 1
	for k in fr.size() - 1:
		for s in sides:
			var a := v0 + k * row + s
			var c := a + row
			kit.tri(a, c, a + 1)
			kit.tri(a + 1, c, c + 1)
	if buttress > 0.0:
		kit.smooth_normals(v0, kit.vc(), i0, kit.ic())


func curve(start: Vector3, dir: Vector3, length: float, n: int, bend := Vector3.ZERO, wobble := 0.0) -> Array:
	var pts := [start]
	var p := start
	var d := dir.normalized()
	for k in range(1, n + 1):
		d = (d + bend / n + Vector3(rand.next() - 0.5, rand.next() - 0.5, rand.next() - 0.5) * wobble).normalized()
		p += d * (length / n)
		pts.append(p)
	return pts


func _radii(n: int, r0: float, r1: float) -> Array:
	var out := []
	for k in n:
		out.append(r0 + (r1 - r0) * k / maxf(1.0, n - 1))
	return out


func leaf_tint() -> float:
	return rand.pick([0, 0, 0, 1, 2, 2, 3, 4])


func card(kit: MeshKit, base: Vector3, right: Vector3, up: Vector3, w: float, h: float, tile: int, cc, cr: float, ao: float, sway: float, seed_v: float, tint: float) -> void:
	var cn := right.cross(up).normalized()
	var corners := [
		[base - right * (w / 2), 0.0, 1.0],
		[base + right * (w / 2), 1.0, 1.0],
		[base + right * (w / 2) + up * h, 1.0, 0.0],
		[base - right * (w / 2) + up * h, 0.0, 0.0],
	]
	var v0 := kit.vc()
	for corner in corners:
		var p: Vector3 = corner[0]
		var radial: Vector3 = (p - cc).normalized() if cc != null else Vector3.UP
		var nn := (cn * (-0.3 if cn.dot(radial) < 0.0 else 0.3) + radial).normalized()
		var depth: float = clampf(p.distance_to(cc) / cr, 0.0, 1.0) if cc != null else 1.0
		kit.vertex(p, nn, (tile + corner[1]) / TILES, corner[2], ao * (0.55 + 0.45 * depth) * under_sign, sway, seed_v, tint)
	kit.tri(v0, v0 + 1, v0 + 2)
	kit.tri(v0, v0 + 2, v0 + 3)


## a drooping frond strip, folded along its rachis
func frond(kit: MeshKit, base: Vector3, dir: Vector3, length: float, width: float, droop: float, tile: int, segs: int, ao: float, sway: float, seed_v: float, tint: float, fold := 0.18) -> void:
	var side := dir.cross(Vector3.UP).normalized()
	var v0 := kit.vc()
	var p := base
	var d := dir.normalized()
	for k in segs + 1:
		var t := float(k) / segs
		if k > 0:
			d = (d + Vector3(0, -droop / segs * (0.5 + t), 0)).normalized()
			p += d * (length / segs)
		var n_up := side.cross(d).normalized()
		var up := -n_up if n_up.y < 0.0 else n_up
		var w := width * 0.5
		var l := p - side * w - up * (fold * w)
		var r := p + side * w - up * (fold * w)
		var nl := (up - side * 0.35).normalized()
		var nr := (up + side * 0.35).normalized()
		var a := ao * (0.75 + 0.25 * t) * under_sign
		var s := sway * (0.3 + t)
		kit.vertex(l, nl, tile / TILES, 1.0 - t, a, s, seed_v, tint)
		kit.vertex(p, up, (tile + 0.5) / TILES, 1.0 - t, a, s, seed_v, tint)
		kit.vertex(r, nr, (tile + 1.0) / TILES, 1.0 - t, a, s, seed_v, tint)
	for k in segs:
		var a := v0 + k * 3
		kit.tri(a, a + 1, a + 3)
		kit.tri(a + 1, a + 4, a + 3)
		kit.tri(a + 1, a + 2, a + 4)
		kit.tri(a + 2, a + 5, a + 4)


func leaf_cluster(c: Vector3, R: float, tint: float, density := 1.1, allow_low := false) -> bool:
	if not allow_low:
		if checking and blocked(Vector3(c.x, c.y - R * 0.6, c.z), R):
			return false
		if not checking:
			high.append(Vector4(c.x, c.y - R * 0.6, c.z, R))
	crowns.append([c.x, c.z, R * 1.1, 0.75])
	var n := int(round(R * R * density * 1.25))
	var seed_v := rand.next()
	for k in n:
		# points in a flattened ellipsoid, biased to the outer shell
		var q := Vector3.ONE
		while q.length() > 1.0:
			q = Vector3(rand.next() * 2 - 1, rand.next() * 2 - 1, rand.next() * 2 - 1)
		var sh := pow(q.length(), 0.35) / maxf(q.length(), 1e-3)
		var p := Vector3(c.x + q.x * R * sh, c.y + q.y * R * 0.6 * sh, c.z + q.z * R * sh)
		var out := Vector3(p.x - c.x + (rand.next() - 0.5), p.y - c.y + 0.6 + rand.next(), p.z - c.z + (rand.next() - 0.5)).normalized()
		_put(p, out, 1.7 + rand.next() * 0.9, 1.0, 3 if k % 5 == 0 else 1, c, R, seed_v, tint)
	# a few large cards fill the core so the crown reads as a solid mass
	var core := maxi(2, int(round(R * 0.9)))
	for k in core:
		var a := float(k) / core * TAU + rand.next()
		var out := Vector3(cos(a), 0.5 + rand.next() * 0.8, sin(a)).normalized()
		var p := c + Vector3((rand.next() - 0.5) * R * 0.4, (rand.next() - 0.5) * R * 0.3, (rand.next() - 0.5) * R * 0.4)
		_put(p, out, R * 0.95, 0.6, 3, c, R, seed_v, tint)
	return true


func _put(p: Vector3, out: Vector3, size: float, ao: float, where: int, c: Vector3, R: float, seed_v: float, tint: float) -> void:
	var right := out.cross(Vector3(rand.next() - 0.5, rand.next() - 0.5, rand.next() - 0.5)).normalized()
	var base := p - out * (size * 0.35)
	var sway := 0.1 + 0.1 * rand.next()
	var sd := seed_v + rand.next() * 0.05
	if where & 1:
		card(leaves, base, right, out, size, size, T_TWIG, c, R, ao, sway, sd, tint)
	if far != null and (where & 2):
		card(far, base, right, out, size * 1.5, size * 1.5, T_TWIG, c, R, ao, sway, sd, tint)


## a liana spiralling up a trunk
func climber(pts: Array, r0: float, turns: float) -> void:
	var out := []
	var N := 36
	var a0 := rand.next() * TAU
	for k in N + 1:
		var t := float(k) / N
		var f := t * (pts.size() - 1)
		var i := mini(pts.size() - 2, int(f))
		var c: Vector3 = pts[i].lerp(pts[i + 1], f - i)
		var a := a0 + t * turns * TAU
		var r := r0 * (1.0 - 0.45 * t) + 0.06
		out.append(Vector3(c.x + cos(a) * r, c.y, c.z + sin(a) * r))
	tube(out, _radii(out.size(), 0.07, 0.04), 5, K_LIANA)


func limb(start: Vector3, az: float, el: float, length: float, r0: float, r1: float, bend_up: float) -> Array:
	var d := Vector3(cos(el) * cos(az), sin(el), cos(el) * sin(az))
	var pts := curve(start, d, length, 5, Vector3(0, bend_up, 0), 0.12)
	if _any_blocked(pts, 0.5):
		return []
	tube(pts, _radii(pts.size(), r0, r1), 8 if r0 > 0.2 else 6, K_BARK)
	return pts


# ---------- trees ----------

## a broadleaf tree; `anchors` get a long limb each to hold their vine; `house` makes it a house tree:
## a straight trunk of known taper (it is climbed) with low buttresses
func broadleaf(base: Vector3, height: float, emergent: bool, anchors := [], house = null) -> float:
	var y0 := base.y
	var H := height
	var r_base := (0.55 + rand.next() * 0.35) if emergent else (0.22 + rand.next() * 0.18)
	var trunk_top := H * (0.78 if emergent else 0.72)
	var lean := Vector3((rand.next() - 0.5) * 0.08, 1, (rand.next() - 0.5) * 0.08)
	if house != null:
		r_base = house.r_base
		trunk_top = house.trunk_len
		lean = Vector3.UP
	var pts := curve(Vector3(base.x, y0 - 0.6, base.z), lean, trunk_top + 0.6, 9, Vector3.ZERO, 0.0 if house != null else 0.04)
	var radii := []
	for k in pts.size():
		radii.append(r_base * (1.0 - 0.5 * k / (pts.size() - 1)))
	var buttress := 0.3 if house != null else (1.0 if emergent else 0.25)
	tube(pts, radii, 16 if emergent else 10, K_BARK, buttress, 4 + int(rand.next() * 3), rand.next() * 6.0, y0)
	var trunk_at := func(t: float) -> Vector3:
		var f := t * (pts.size() - 1)
		var k := mini(pts.size() - 2, int(f))
		return pts[k].lerp(pts[k + 1], f - k)
	var tint := leaf_tint()
	var r_top: float = radii[radii.size() - 1]
	var n_limbs := (5 + int(rand.next() * 3)) if emergent else (3 + int(rand.next() * 3))
	var az0 := rand.next() * TAU
	var min_start_y := route.anchor_height + 3.0 if not anchors.is_empty() else -1e9
	for i in n_limbs:
		var t := 0.72 + rand.next() * 0.28
		var start: Vector3 = trunk_at.call(t)
		if start.y < min_start_y:
			continue
		var az := az0 + float(i) / n_limbs * TAU + (rand.next() - 0.5) * 0.6
		var el := (0.35 if emergent else 0.5) + rand.next() * 0.45
		var L := H * ((0.24 + rand.next() * 0.1) if emergent else (0.2 + rand.next() * 0.1))
		var lp := limb(start, az, el, L, r_top * 0.6, 0.1, 0.25)
		if lp.is_empty():
			continue
		hooks.append(lp[3])
		var R := (5.0 + rand.next() * 1.8) if emergent else (3.6 + rand.next() * 1.4)
		leaf_cluster(lp[lp.size() - 1] + Vector3(0, 1.0, 0), R, tint)
		leaf_cluster(lp[2] + Vector3(0, 1.6, 0), R * 0.7, tint)
		for s in 2:
			var sub := limb(lp[3], az + (0.7 if s else -0.7) + (rand.next() - 0.5) * 0.3, el + 0.25, L * 0.45, 0.1, 0.05, 0.3)
			if not sub.is_empty():
				leaf_cluster(sub[sub.size() - 1] + Vector3(0, 0.8, 0), R * 0.75, tint)
	leaf_cluster(pts[pts.size() - 1] + Vector3(0, 2.2, 0), 5.0 if emergent else 3.6, tint)
	if house == null and rand.next() < (0.55 if emergent else 0.3) and not _any_blocked(pts, 1.0):
		climber(pts.slice(0, ceili(pts.size() * 0.8)), r_base * 0.75, 2.0 + rand.next() * 3.0)

	# the route limbs: reach out over the corridor to hold the vines
	for a: Vector3 in anchors:
		var bp: Vector3 = trunk_at.call((a.y - 3.2 - y0) / trunk_top)
		var out := Vector3(a.x - bp.x, 0, a.z - bp.z).normalized()
		var branch_r := 0.24
		var top := Vector3(a.x, a.y + branch_r, a.z)
		var mid := bp.lerp(top, 0.55) + Vector3(0, 0.9, 0)
		var beyond := top + out * 3.6 + Vector3(0, 1.3, 0)
		var tip := top + out * 6.2 + Vector3(0, 3.0, 0)
		var lp := [bp, bp.lerp(mid, 0.5), mid, mid.lerp(top, 0.5), top, beyond, tip]
		# long limbs over the river are thicker at the trunk
		var reach := Vector2(a.x - bp.x, a.z - bp.z).length()
		var thick := 1.0 + maxf(0.0, reach - 8.0) * 0.045
		tube(lp, [0.42 * thick, 0.36 * thick, 0.31 * thick, 0.27 * sqrt(thick), branch_r, 0.17, 0.1], 9, K_BARK)
		# leaves along a long limb so it does not read as a bare pole
		if reach > 12.0:
			leaf_cluster(bp.lerp(top, 0.62) + Vector3(0, 2.4, 0), 3.4, tint, 1.0, true)
		leaf_cluster(tip + Vector3(0, 1.2, 0), 3.6, tint, 1.1, true)
		leaf_cluster(bp.lerp(mid, 0.3) + Vector3(0, 3.5, 0), 3.2, tint, 1.0, true)
	return r_base * (3.0 if emergent else 1.5)


## açaí palm clump
func acai(base: Vector3) -> float:
	var stems := 2 + int(rand.next() * 4)
	var tint := 0.0 if rand.next() < 0.5 else 4.0
	var grown := 0
	for s in stems:
		var a := rand.next() * TAU
		var bx := base.x + cos(a) * 0.5 * rand.next()
		var bz := base.z + sin(a) * 0.5 * rand.next()
		var H := 11.0 + rand.next() * 9.0
		var tilt := 0.04 + rand.next() * 0.1
		var d := Vector3(cos(a) * tilt, 1, sin(a) * tilt)
		var pts := curve(Vector3(bx, base.y - 0.3, bz), d, H, 7, Vector3(cos(a) * 0.08, 0, sin(a) * 0.08), 0.02)
		var top: Vector3 = pts[pts.size() - 1]
		if _any_blocked(pts, 1.5) or _any_blocked([top], 4.0):
			continue
		var radii := []
		for p in pts:
			radii.append(0.09 + rand.next() * 0.005)
		tube(pts, radii, 7, K_PALM, 0.0, 5, 0.0, base.y)
		var dd: Vector3 = (top - pts[pts.size() - 2]).normalized()
		var cs := [top, top + dd * 0.8, top + dd * 1.5]
		tube(cs, [0.11, 0.13, 0.08], 7, K_GREEN, 0.0, 5, 0.0, base.y)
		var crown: Vector3 = cs[2]
		var nf := 9 + int(rand.next() * 4)
		var seed_v := rand.next()
		for f in nf:
			var fa := float(f) / nf * TAU + rand.next() * 0.4
			var el := 0.5 + rand.next() * 0.6
			var fd := Vector3(cos(fa) * cos(el), sin(el), sin(fa) * cos(el))
			var fl := 3.0 + rand.next()
			frond(leaves, crown, fd, fl, 2.3, 1.6, T_PALM, 7, 0.9, 0.18, seed_v + f * 0.07, tint)
			if far != null and f % 2 == 0:
				frond(far, crown, fd, fl, 2.8, 1.6, T_PALM, 3, 0.9, 0.18, seed_v + f * 0.07, tint + 10)
		crowns.append([crown.x, crown.z, 3.2, 0.4])
		grown += 1
	return 0.3 if grown > 0 else 0.0


## understorey tree: a slim trunk with a few dense crowns between 5 and 16 m
func mid_tree(base: Vector3) -> float:
	var H := 7.0 + rand.next() * 9.0
	var pts := curve(Vector3(base.x, base.y - 0.3, base.z), Vector3((rand.next() - 0.5) * 0.2, 1, (rand.next() - 0.5) * 0.2), H, 5, Vector3.ZERO, 0.08)
	if _any_blocked(pts, 1.0):
		return 0.0
	var radii := []
	for k in pts.size():
		radii.append(0.14 * (1.0 - 0.5 * k / 5.0))
	tube(pts, radii, 7, K_BARK, 0.0, 5, 0.0, base.y)
	var tint := 2.0 if rand.next() < 0.5 else leaf_tint()
	leaf_cluster(pts[pts.size() - 1] + Vector3(0, 0.8, 0), 2.4 + rand.next() * 1.2, tint, 1.3)
	for k in 2:
		var lp := limb(pts[3], rand.next() * TAU, 0.5 + rand.next() * 0.4, H * 0.3, 0.07, 0.03, 0.2)
		if not lp.is_empty():
			leaf_cluster(lp[lp.size() - 1] + Vector3(0, 0.5, 0), 1.8 + rand.next(), tint, 1.3)
	return 0.5


## hanging lianas from a tree's limbs down to the floor
func hanging_lianas(ground_y: float) -> void:
	for p in hooks:
		if rand.next() > 0.3:
			continue
		var g := Vector3(p.x + (rand.next() - 0.5) * 3.0, ground_y - 0.2, p.z + (rand.next() - 0.5) * 3.0)
		var sag := Vector3((rand.next() - 0.5) * 2.0, 0, (rand.next() - 0.5) * 2.0)
		var pts := []
		for k in 11:
			var t := k / 10.0
			pts.append(p.lerp(g, t) + sag * sin(PI * t))
		if checking and _any_blocked(pts, 1.5):
			continue
		var radii := []
		for q in pts:
			radii.append(0.035 + rand.next() * 0.02)
		tube(pts, radii, 5, K_LIANA)
	hooks.clear()


# ---------- understorey plants (grown at the origin) ----------

func plant(kind: int) -> void:
	var seed_v := rand.next()
	under_sign = -1.0
	match kind:
		0: # broadleaf shrub
			var hgt := 1.2 + rand.next() * 2.2
			var c := Vector3(0, hgt, 0)
			tube([Vector3.ZERO, c], [0.04, 0.025], 4, K_BARK)
			leaf_cluster(c, 0.9 + rand.next() * 0.9, 2.0 if rand.next() < 0.5 else 0.0, 1.6, true)
		1: # fern
			var n := 6 + int(rand.next() * 5)
			var s := 1.0 + rand.next()
			for f in n:
				var fa := float(f) / n * TAU + rand.next() * 0.5
				var el := 0.5 + rand.next() * 0.5
				frond(leaves, Vector3(0, 0.05, 0), Vector3(cos(fa) * cos(el), sin(el), sin(fa) * cos(el)), s * (1.0 + rand.next() * 0.4), 0.95 * s, 1.1, T_FERN, 4, 0.7, 0.06, seed_v, 0.0, 0.12)
		2: # taioba: heart-shaped leaves on long petioles
			var n := 3 + int(rand.next() * 4)
			for f in n:
				var fa := float(f) / n * TAU + rand.next() * 0.8
				var hgt := 0.5 + rand.next() * 0.9
				var out_d := Vector3(cos(fa), 0, sin(fa))
				var tip := Vector3(out_d.x * 0.35, hgt, out_d.z * 0.35)
				tube([Vector3.ZERO, tip * 0.5 + Vector3(0, 0.05, 0), tip], [0.018, 0.015, 0.012], 4, K_GREEN)
				var size := 0.7 + rand.next() * 0.7
				var up := Vector3(out_d.x, -(0.25 + rand.next() * 0.5), out_d.z).normalized()
				card(leaves, tip, Vector3(-out_d.z, 0, out_d.x), up, size * 0.85, size, T_HEART, null, 1.0, 0.8, 0.05, seed_v + f * 0.1, 2.0)
		_: # young palm
			var stem := 0.2 + rand.next() * 1.4
			var top := Vector3(0, stem, 0)
			tube([Vector3.ZERO, top], [0.05, 0.04], 5, K_PALM)
			var n := 5 + int(rand.next() * 3)
			for f in n:
				var fa := float(f) / n * TAU + rand.next() * 0.5
				var el := 0.7 + rand.next() * 0.5
				frond(leaves, top, Vector3(cos(fa) * cos(el), sin(el), sin(fa) * cos(el)), 1.4 + rand.next() * 1.1, 1.3, 1.3, T_PALM, 5, 0.8, 0.08, seed_v + f * 0.1, 0.0)
	under_sign = 1.0


# ---------- building ----------

func _begin(with_far: bool) -> void:
	bark = MeshKit.new()
	leaves = MeshKit.new()
	far = MeshKit.new() if with_far else null
	bark_low = MeshKit.new() if with_far else null
	crowns = []
	high = []
	hooks = []


## a prototype: meshes grown at the origin, plus what placement needs to know about it
func _proto(kind: String, grow: Callable) -> Dictionary:
	_begin(kind != "plant")
	checking = false
	var r: float = grow.call()
	checking = true
	var extent := 0.0
	for h in high:
		extent = maxf(extent, Vector2(h.x, h.z).length() + h.w)
	# canopy footprint on a 9×9 patch of the canopy map
	var cell := Terrain.WORLD_HALF * 2.0 / CANOPY_RES
	var foot := PackedFloat32Array()
	foot.resize(81)
	for c in crowns:
		for j in 9:
			for i in 9:
				var d: float = Vector2((i - 4) * cell - c[0], (j - 4) * cell - c[1]).length() / c[2]
				if d < 1.0:
					foot[j * 9 + i] += c[3] * (1.0 - d * d) * 0.35
	var p := {
		kind = kind, trunk_r = r, extent = extent, high = high, foot = foot,
		bark = bark.commit(mats.bark, null, true), leaves = leaves.commit(mats.under if kind == "plant" else mats.leaves),
		far = far.commit(mats.far) if far != null else null, bark_low = bark_low.commit(mats.bark) if bark_low != null else null,
		cells = {}, far_xf = [],
	}
	return p


func build(parent: Node3D) -> void:
	var t0 := Time.get_ticks_msec()
	var protos := {broad = [], emergent = [], acai = [], mid = [], plant = []}
	for k in 4:
		protos.broad.append(_proto("broad", func(): return _grow_hooked(func(): return broadleaf(Vector3.ZERO, 26.0 + k * 3.0 + rand.next() * 3.0, false))))
		protos.emergent.append(_proto("emergent", func(): return _grow_hooked(func(): return broadleaf(Vector3.ZERO, 37.0 + k * 3.0 + rand.next() * 3.0, true))))
	for k in 3:
		protos.acai.append(_proto("acai", func(): return acai(Vector3.ZERO)))
		protos.mid.append(_proto("mid", func(): return mid_tree(Vector3.ZERO)))
	for k in 12:
		protos.plant.append(_proto("plant", func(): return _plant_r(k % 4)))
	var t1 := Time.get_ticks_msec()

	_route_trees(parent)
	canopy_base = canopy.duplicate()
	var t2 := Time.get_ticks_msec()
	_scatter(protos)
	var t3 := Time.get_ticks_msec()
	for family in protos:
		for p in protos[family]:
			_instance(parent, p)
	apply_ranges(quality.lod_far, quality.bark_near, quality.bark_range, quality.under_range, quality.shadow_distance)
	apply_density(1.0, 1.0)
	print("forest: prototypes %d ms, route trees %d ms, scatter %d ms, nodes %d ms, trunks %d" % [t1 - t0, t2 - t1, t3 - t2, Time.get_ticks_msec() - t3, trunks.size()])


func _plant_r(kind: int) -> float:
	plant(kind)
	return 0.0


func _grow_hooked(grow: Callable) -> float:
	var r: float = grow.call()
	hanging_lianas(0.0)
	return r


## the giants that hold the lianas: unique trees on dry ground beside each anchor, and the tree houses
func _route_trees(parent: Node3D) -> void:
	var A := route.anchors
	for k in A.size():
		if route.host[k] >= 0:
			continue # held by a limb of the house's own tree
		var a := A[k]
		var along: Vector3 = route.along[k]
		var perp := Vector3(along.z, 0, -along.x)
		var placed = null
		# search outwards for dry ground clear of the corridor: sideways first, alternating sides, then
		# any direction — over the wide river the tree stands on the bank and reaches out with a long limb
		var prefer := 1.0 if k % 2 else -1.0
		var dist := 6.5
		while dist < 42.0 and placed == null:
			for j in 16:
				var ang := (-1.0 if j % 2 else 1.0) * floorf((j + 1) / 2.0) * PI / 8.0
				var side := prefer * (-1.0 if j >= 8 else 1.0)
				var d := perp * (side * cos(ang)) + along * sin(ang)
				var x := a.x + d.x * dist
				var z := a.z + d.z * dist
				if Terrain.in_water(x, z, 0.6) or path_dist(x, z) < 5.5:
					continue
				var clash := false
				for t in route_trees:
					if Vector2(t.x - x, t.y - z).length() < 5.0:
						clash = true
				for h in route.houses:
					if Vector2(h.x - x, h.z - z).length() < 9.0:
						clash = true
				if clash:
					continue
				placed = Vector2(x, z)
				break
			dist += 0.75
		if placed == null:
			placed = Vector2(a.x + perp.x * 7.0, a.z + perp.z * 7.0)
		route_trees.append(placed)
		_begin(true)
		var base := Vector3(placed.x, Terrain.height(placed.x, placed.y), placed.y)
		var r := broadleaf(base, 50.0 + rand.next() * 6.0, true, [a])
		hanging_lianas(base.y)
		route_trunks.append({x = placed.x, z = placed.y, r = r})
		trunks.append(route_trunks[-1])
		_emit_unique(parent, "RouteTree%d" % k)
	for h in route.houses:
		var held := []
		for k in A.size():
			if route.host[k] == h.index:
				held.append(A[k])
		_begin(true)
		tree_house(h, held)
		_emit_unique(parent, "TreeHouse%d" % h.index)


## a unique tree's meshes: near bark, distant bark, full crowns (no shadow), sparse crowns (they cast
## the shadow); its crowns darken the canopy map
func _emit_unique(parent: Node3D, node_name: String) -> void:
	for c in crowns:
		_stamp(c[0], c[1], c[2], c[3])
	var near_r: float = quality.bark_near
	for part in [[bark.commit(mats.bark, null, true), 0.0, near_r, true], [bark_low.commit(mats.bark), near_r, quality.bark_range, false],
			[leaves.commit(mats.leaves), 0.0, 0.0, false], [far.commit(mats.far), 0.0, 0.0, true]]:
		var mi := MeshInstance3D.new()
		mi.name = node_name
		mi.mesh = part[0]
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if part[3] else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_range(mi, part[1], part[2])
		parent.add_child(mi)
		if part[2] == near_r:
			nodes.bark_near.append(mi)
		elif part[1] == near_r:
			nodes.bark_far.append(mi)


## A tree house: a deck of planks round a straight trunk, with a gap at the trunk to climb through,
## struts beneath, a thatch of palm fronds on posts, a hammock, and wooden pegs spiralling up the
## trunk to show it can be climbed. The tree's own limbs hold the first vine of each trail.
func tree_house(h: Dictionary, held: Array) -> void:
	var base := Vector3(h.x, h.ground, h.z)
	broadleaf(base, h.trunk_len / 0.78, true, held, h)
	var c := Vector3(h.x, 0, h.z)
	var y: float = h.deck
	var r_in: float = h.hole_r
	var r_out := SwingRoute.DECK_R
	var trunk_r := func(yy: float) -> float: return route.house_radius(h, yy)
	# the deck: top, underside, outer and inner edges; planks run out from the trunk
	var segs := 40
	for band in [[r_in, y, r_out, y, 0], [r_out, y, r_out, y - 0.22, 1], [r_out, y - 0.22, r_in, y - 0.22, 2], [r_in, y - 0.22, r_in, y, 3]]:
		var v0 := bark.vc()
		for e in 2:
			for s in segs + 1:
				var a := float(s) / segs * TAU
				var d := Vector3(sin(a), 0, cos(a))
				var n: Vector3 = [Vector3.UP, d, Vector3.DOWN, -d][band[4]]
				var r: float = band[0] if e == 0 else band[2]
				var yy: float = band[1] if e == 0 else band[3]
				bark.vertex(c + d * r + Vector3(0, yy, 0), n, float(s) / segs, r, 1.0, 4.0)
		for s in segs:
			var a := v0 + s
			var b := a + segs + 1
			# both faces: seen from above and from below
			bark.tri(a, b, a + 1)
			bark.tri(a + 1, b, b + 1)
			bark.tri(a, a + 1, b)
			bark.tri(a + 1, b + 1, b)
	# struts from the trunk out under the deck
	for i in 6:
		var a := float(i) / 6.0 * TAU + 0.3
		var d := Vector3(sin(a), 0, cos(a))
		var p0: Vector3 = c + d * trunk_r.call(y - 3.2) + Vector3(0, y - 3.2, 0)
		var p1 := c + d * (r_out * 0.85) + Vector3(0, y - 0.24, 0)
		tube([p0, p0.lerp(p1, 0.5), p1], [0.13, 0.11, 0.09], 6, K_BARK)
	# a ring beam under the edge and a low rail log on the side away from the trails
	var rim := []
	for s in segs + 1:
		var a := float(s) / segs * TAU
		rim.append(c + Vector3(sin(a), 0, cos(a)) * (r_out - 0.1) + Vector3(0, y - 0.3, 0))
	tube(rim, _radii(rim.size(), 0.11, 0.11), 6, K_BARK)
	# posts and a conical thatch of palm fronds, open at the sides
	var posts := 6
	var tops := []
	for i in posts:
		var a := float(i) / posts * TAU + 0.52
		var d := Vector3(sin(a), 0, cos(a))
		var p0 := c + d * (r_out - 0.45) + Vector3(0, y, 0)
		var p1 := p0 + Vector3(0, 2.35, 0)
		tube([p0, p1], [0.08, 0.07], 6, K_BARK)
		tops.append(p1)
	var ring := tops.duplicate()
	ring.append(tops[0])
	tube(ring, _radii(ring.size(), 0.07, 0.07), 5, K_BARK)
	var apex_y := y + 4.7
	var nf := 40
	var seed_v := rand.next()
	for layer in 2:
		for f in nf:
			var a := (float(f) + layer * 0.5) / nf * TAU
			var d := Vector3(sin(a), 0, cos(a))
			var start: Vector3 = c + d * (trunk_r.call(apex_y) + 0.05) + Vector3(0, apex_y - layer * 0.35, 0)
			var down := (d * (r_out + 0.3) + Vector3(0, -2.6, 0)).normalized()
			frond(leaves, start, down, r_out + 0.6, 1.5, 0.25, T_PALM, 5, 0.75, 0.02, seed_v + f * 0.01, 4.0 if layer == 0 else 1.0, 0.1)
			if f % 3 == 0:
				frond(far, start, down, r_out + 0.6, 2.4, 0.25, T_PALM, 2, 0.75, 0.02, seed_v, 14.0, 0.1)
	# a hammock between two posts, striped cotton
	var ha: Vector3 = tops[0] - Vector3(0, 0.9, 0)
	var hb: Vector3 = tops[2] - Vector3(0, 0.9, 0)
	var hv0 := bark.vc()
	var side := (hb - ha).cross(Vector3.UP).normalized()
	for k in 13:
		var t := k / 12.0
		var p := ha.lerp(hb, t) - Vector3(0, sin(PI * t) * 0.55, 0)
		var w := 0.1 + 0.28 * sin(PI * t)
		bark.vertex(p - side * w, Vector3.UP, 0.0, t, 1.0, 5.0)
		bark.vertex(p + side * w, Vector3.UP, 1.0, t, 1.0, 5.0)
	for k in 12:
		var a := hv0 + k * 2
		bark.tri(a, a + 2, a + 1)
		bark.tri(a + 1, a + 2, a + 3)
		bark.tri(a, a + 1, a + 2)
		bark.tri(a + 1, a + 3, a + 2)
	# pegs spiralling up the trunk: this one can be climbed
	var py: float = h.ground + 0.6
	var pa := 0.0
	while py < y - 0.3:
		var d := Vector3(sin(pa), 0, cos(pa))
		var r0: float = trunk_r.call(py)
		var p0 := c + d * (r0 - 0.05) + Vector3(0, py, 0)
		tube([p0, p0 + d * 0.38], [0.045, 0.04], 5, K_BARK)
		py += 0.55
		pa += 1.1
	# the trunk, and above the deck the edge of the gap, are solid
	route_trunks.append({x = h.x, z = h.z, r = h.r_base * 2.0})
	route_trunks.append({x = h.x, z = h.z, rc = r_in + 0.3, ymin = y - 0.5})
	trunks.append_array(route_trunks.slice(-2))


func _stamp(x: float, z: float, r: float, w: float) -> void:
	var cell := Terrain.WORLD_HALF * 2.0 / CANOPY_RES
	var ci := (x + Terrain.WORLD_HALF) / cell
	var cj := (z + Terrain.WORLD_HALF) / cell
	var rr := r / cell + 1.0
	for j in range(floori(cj - rr), ceili(cj + rr) + 1):
		for i in range(floori(ci - rr), ceili(ci + rr) + 1):
			if i < 0 or j < 0 or i >= CANOPY_RES or j >= CANOPY_RES:
				continue
			var d := Vector2(i + 0.5 - ci, j + 0.5 - cj).length() * cell / r
			if d < 1.0:
				canopy[j * CANOPY_RES + i] += w * (1.0 - d * d) * 0.35


## is this placement clear of the corridor?
func _clear(p: Dictionary, x: float, z: float, xf: Transform3D) -> bool:
	if path_dist(x, z) > p.extent * 1.2 + 6.0:
		return true
	for h in p.high:
		var q: Vector3 = xf * Vector3(h.x, h.y, h.z)
		if blocked(q, h.w):
			return false
	return true


func _place(p: Dictionary, x: float, z: float, scale_range := Vector2(0.85, 1.15)) -> bool:
	var y := Terrain.height(x, z)
	for attempt in 3:
		var s := rand.range_f(scale_range.x, scale_range.y)
		var xf := Transform3D(Basis(Vector3.UP, rand.next() * TAU).scaled(Vector3.ONE * s), Vector3(x, y, z))
		if not _clear(p, x, z, xf):
			continue
		var key := Vector2i(floori(x / CELL), floori(z / CELL))
		if not p.cells.has(key):
			p.cells[key] = []
		# the rank decides which trees stay when the density is turned down
		var rec := {xf = xf, rank = rand.next(), trunk = null, foot = null}
		p.cells[key].append(rec)
		if p.kind != "plant":
			p.far_xf.append(rec)
			rec.foot = p.foot
			if p.trunk_r > 0.0:
				rec.trunk = {x = x, z = z, r = p.trunk_r * s}
				trunks.append(rec.trunk)
			records.append(rec)
		return true
	return false


func _scatter(protos: Dictionary) -> void:
	# --- background forest, Poisson-ish by dart throwing ---
	var grid := {}
	var key := func(x: float, z: float) -> Vector2i: return Vector2i(floori(x / 12.0), floori(z / 12.0))
	for t in route_trees:
		var k: Vector2i = key.call(t.x, t.y)
		if not grid.has(k):
			grid[k] = []
		grid[k].append(Vector3(t.x, t.y, 7.0))
	for h in route.houses:
		var k: Vector2i = key.call(h.x, h.z)
		if not grid.has(k):
			grid[k] = []
		grid[k].append(Vector3(h.x, h.z, 11.0))
	var free := func(x: float, z: float, r: float) -> bool:
		var g: Vector2i = key.call(x, z)
		for i in range(-1, 2):
			for j in range(-1, 2):
				for t in grid.get(g + Vector2i(i, j), []):
					if Vector2(t.x - x, t.y - z).length() < maxf(r, t.z):
						return false
		return true
	var ring_r := route.ring_radius
	var LIMIT := Terrain.WORLD_HALF * 0.86
	var attempts := 26000
	for attempt in attempts:
		var x := (rand.next() * 2.0 - 1.0) * LIMIT
		var z := (rand.next() * 2.0 - 1.0) * LIMIT
		var rc := Vector2(x, z).length()
		if rc > LIMIT:
			continue
		var band := absf(rc - ring_r)
		# dense near the route, thinner farther out where the haze hides it
		var spacing := 8.0 if band < 70.0 else (11.0 if band < 140.0 else 16.0)
		if not free.call(x, z, spacing):
			continue
		if path_dist(x, z) < 5.5 or Terrain.in_water(x, z, 0.3):
			continue
		var near_river := Terrain.in_water(x + 6, z, 0.6) or Terrain.in_water(x - 6, z, 0.6) or Terrain.in_water(x, z + 6, 0.6) or Terrain.in_water(x, z - 6, 0.6)
		var roll := rand.next()
		var family := "acai" if roll < (0.55 if near_river else 0.3) else ("emergent" if roll < 0.42 else "broad")
		if _place(rand.pick(protos[family]), x, z):
			var k: Vector2i = key.call(x, z)
			if not grid.has(k):
				grid[k] = []
			grid[k].append(Vector3(x, z, spacing))

	# --- understorey trees fill the gaps between the big trunks ---
	var tgrid := {}
	for t in trunks:
		var k := Vector2i(floori(t.x / 8.0), floori(t.z / 8.0))
		if not tgrid.has(k):
			tgrid[k] = []
		tgrid[k].append(t)
	for attempt in 7000:
		var x := (rand.next() * 2.0 - 1.0) * LIMIT * 0.8
		var z := (rand.next() * 2.0 - 1.0) * LIMIT * 0.8
		if absf(Vector2(x, z).length() - ring_r) > 120.0 or Terrain.in_water(x, z, 0.3):
			continue
		var ok := true
		var g := Vector2i(floori(x / 8.0), floori(z / 8.0))
		for i in range(-1, 2):
			for j in range(-1, 2):
				for t in tgrid.get(g + Vector2i(i, j), []):
					if Vector2(t.x - x, t.z - z).length() < 4.0 + t.get("r", t.get("rc", 0.0)):
						ok = false
		if ok and _place(rand.pick(protos.mid), x, z):
			var k := Vector2i(floori(x / 8.0), floori(z / 8.0))
			if not tgrid.has(k):
				tgrid[k] = []
			tgrid[k].append({x = x, z = z, r = 0.5})

	# --- understorey plants on a jittered grid ---
	var step := 3.6
	var gx := -280.0
	while gx < 280.0:
		var gz := -280.0
		while gz < 280.0:
			var x := gx + (rand.next() - 0.5) * 3.4
			var z := gz + (rand.next() - 0.5) * 3.4
			gz += step
			var band := absf(Vector2(x, z).length() - ring_r)
			if band > 110.0 and rand.next() < 0.65:
				continue
			if Terrain.in_water(x, z, 0.15) or rand.next() < 0.06:
				continue
			_place(rand.pick(protos.plant), x, z, Vector2(0.8, 1.25))
		gx += step


## MultiMesh nodes: geometry per cell (so the camera culls it), far crowns in big blocks.
##   bark      full trunks up close, the low version farther out (dithered hand-over)
##   leaves    full crowns up close, faded out by distance in the shader; no shadow
##   shadow    the sparse far crowns cast the canopy's shadow — a fraction of the cards
## Every list is sorted by rank, so a lower density simply draws fewer instances of each.
func _instance(parent: Node3D, p: Dictionary) -> void:
	var plant_kind: bool = p.kind == "plant"
	for key in p.cells:
		var list: Array = p.cells[key]
		list.sort_custom(func(a, b): return a.rank < b.rank)
		var center := Vector3((key.x + 0.5) * CELL, 0, (key.y + 0.5) * CELL)
		var group := {nodes = [], ranks = _ranks(list), plant = plant_kind}
		var parts := [[p.bark, "plant"], [p.leaves, "plant"]] if plant_kind else [[p.bark, "bark_near"], [p.bark_low, "bark_far"], [p.leaves, "crown"], [p.far, "shadow"]]
		for part in parts:
			var mesh: ArrayMesh = part[0]
			if mesh.get_surface_count() == 0:
				continue
			var mmi := _multimesh(mesh, list, center)
			# distant trunks start where the shadows end: they need not cast any
			if part[1] == "plant" or part[1] == "crown" or part[1] == "bark_far":
				mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			elif part[1] == "shadow":
				mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY
			mmi.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF
			nodes[part[1]].append(mmi)
			group.nodes.append(mmi)
			parent.add_child(mmi)
		groups.append(group)
	if p.far == null or p.far.get_surface_count() == 0:
		return
	# the sparse crowns in big blocks: few draw calls, still culled behind the camera
	var blocks := {}
	for rec in p.far_xf:
		var key := Vector2i(floori(rec.xf.origin.x / FAR_BLOCK), floori(rec.xf.origin.z / FAR_BLOCK))
		if not blocks.has(key):
			blocks[key] = []
		blocks[key].append(rec)
	for key in blocks:
		var list: Array = blocks[key]
		list.sort_custom(func(a, b): return a.rank < b.rank)
		var mmi := _multimesh(p.far, list, Vector3((key.x + 0.5) * FAR_BLOCK, 0, (key.y + 0.5) * FAR_BLOCK))
		mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		groups.append({nodes = [mmi], ranks = _ranks(list), plant = false})
		parent.add_child(mmi)


func _ranks(list: Array) -> PackedFloat32Array:
	var r := PackedFloat32Array()
	for rec in list:
		r.append(rec.rank)
	return r


## visible between `begin` and `end` metres (0: unbounded), handing over with a dithered fade
func _range(g: GeometryInstance3D, begin: float, end: float) -> void:
	g.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF
	g.visibility_range_begin = begin
	g.visibility_range_begin_margin = 20.0 if begin > 0.0 else 0.0
	g.visibility_range_end = end
	g.visibility_range_end_margin = 20.0 if end > 0.0 else 0.0


func _multimesh(mesh: ArrayMesh, list: Array, center: Vector3) -> MultiMeshInstance3D:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = mesh
	mm.instance_count = list.size()
	for i in list.size():
		var xf: Transform3D = list[i].xf
		mm.set_instance_transform(i, Transform3D(xf.basis, xf.origin - center))
	var mmi := MultiMeshInstance3D.new()
	mmi.multimesh = mm
	mmi.position = center
	return mmi


## how far each kind of geometry is drawn (metres from the camera to its cell)
func apply_ranges(leaf_far: float, bark_near: float, bark_range: float, under_range: float, shadow_distance: float) -> void:
	for n in nodes.bark_near:
		_range(n, 0.0, bark_near)
	for n in nodes.bark_far:
		_range(n, bark_near, bark_range)
	for n in nodes.crown:
		_range(n, 0.0, leaf_far + CELL * 0.7)
	for n in nodes.shadow:
		_range(n, 0.0, shadow_distance + CELL * 0.7)
	for n in nodes.plant:
		_range(n, 0.0, under_range + CELL * 0.7)


## thin the forest: each MultiMesh draws only its instances ranked below the density; the trunks
## to collide with and the canopy shade follow
func apply_density(trees: float, plants: float) -> void:
	density = Vector2(trees, plants)
	for g in groups:
		var count: int = g.ranks.bsearch(plants if g.plant else trees)
		for n in g.nodes:
			n.multimesh.visible_instance_count = count
	trunks = route_trunks.duplicate()
	canopy = canopy_base.duplicate()
	var cell := Terrain.WORLD_HALF * 2.0 / CANOPY_RES
	for rec in records:
		if rec.rank >= trees:
			continue
		if rec.trunk != null:
			trunks.append(rec.trunk)
		var ci := floori((rec.xf.origin.x + Terrain.WORLD_HALF) / cell)
		var cj := floori((rec.xf.origin.z + Terrain.WORLD_HALF) / cell)
		var foot: PackedFloat32Array = rec.foot
		for j in 9:
			var gj := cj + j - 4
			if gj < 0 or gj >= CANOPY_RES:
				continue
			for i in 9:
				var gi := ci + i - 4
				if gi >= 0 and gi < CANOPY_RES:
					canopy[gj * CANOPY_RES + gi] += foot[j * 9 + i]


## canopy density as a texture the shaders read for sky occlusion under the crowns
func canopy_texture() -> ImageTexture:
	var data := PackedFloat32Array()
	data.resize(canopy.size())
	var N := CANOPY_RES
	# a light blur, then saturate
	for j in N:
		for i in N:
			var s := 0.0
			var w := 0.0
			for dj in range(-1, 2):
				for di in range(-1, 2):
					var x := i + di
					var y := j + dj
					if x < 0 or y < 0 or x >= N or y >= N:
						continue
					s += canopy[y * N + x]
					w += 1.0
			data[j * N + i] = minf(1.0, s / w * 1.2)
	var img := Image.create_from_data(N, N, false, Image.FORMAT_RF, data.to_byte_array())
	return ImageTexture.create_from_image(img)
