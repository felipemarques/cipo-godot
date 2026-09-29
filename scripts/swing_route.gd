@tool
class_name SwingRoute
extends RefCounted

## The lianas that can be caught.
##
## The ring: anchors at the corners of a regular polygon. Each flight between two vines is the same
## ballistic arc (leave at the release angle, catch the next one at the bottom of its arc), so the
## spacing follows from the swing numbers and the heading turns 2π/N at every vine.
##
## The trails (added by plan_trails, once the terrain exists): tree houses out in the forest (four by
## default), joined to each other by arcs of lianas and to the ring by a short spoke each. The first vine of a
## trail hangs from the house's own tree, within reach of the edge of its deck.
##
## Anchors 0..count-1 are the ring; the trails follow. `along` is the direction of travel at each
## anchor; `host` is the house whose tree holds it (-1: a tree of its own).

const G := 9.81
const DECK_R := 4.6
const HOLE := 1.0 # the gap around the trunk where one climbs through
const REACH := 5.2 # first vine of a trail, from the trunk's axis: just past the deck's edge

var count := 30
var radius := 12.5
var release_angle := deg_to_rad(40.0)
var release_speed := 11.5
var anchor_height := 37.0
# the tree houses (set before plan_trails)
var house_count := 4
var house_distance := 188.0 # from the centre of the ring
var deck_height := 19.0 # above the ground
var trail_spacing := 23.0
var arc_count := 0 # trails 0..arc_count-1 join neighbouring houses; the spokes follow

var spacing := 0.0
var turn := 0.0
var ring_radius := 0.0
var anchors: Array[Vector3] = []
var headings: Array[float] = []
var along: Array[Vector3] = []
var host: Array[int] = []
var houses: Array = [] # {x, z, ground, deck, r_base, trunk_len}: see house_radius()
var trails: Array = [] # arrays of anchor indices, in the order they are travelled
var segments: Array = [] # [a, b] between consecutive trail anchors (for the forest's corridor)


func _init() -> void:
	var a := release_angle
	var vx := release_speed * cos(a)
	var vy0 := release_speed * sin(a)
	var drop := radius * (1.0 - cos(a))
	var flight_time := (vy0 + sqrt(vy0 * vy0 + 2.0 * G * drop)) / G
	spacing = radius * sin(a) + vx * flight_time
	turn = TAU / count
	var p := Vector3(0, anchor_height, 0)
	var c := Vector3.ZERO
	for k in count:
		var h := k * turn
		headings.append(h)
		if k > 0:
			p += dir(h) * spacing
		anchors.append(p)
		c += Vector3(p.x, 0, p.z) / count
	for k in count:
		anchors[k] -= c
	ring_radius = spacing / (2.0 * sin(PI / count))
	for k in count:
		var prev := anchors[(k + count - 1) % count]
		var next := anchors[(k + 1) % count]
		along.append(Vector3(next.x - prev.x, 0, next.z - prev.z).normalized())
		host.append(-1)


static func dir(h: float) -> Vector3:
	return Vector3(sin(h), 0, cos(h))


## where the tree houses stand and the trails of lianas between them (needs Terrain.build())
func plan_trails() -> void:
	if not houses.is_empty():
		return
	for i in house_count:
		var base_ang := PI / 4.0 + i * TAU / house_count + 0.3
		var spot = null
		# a dry, level spot well away from the river, as near the planned bearing as possible
		for tries in 60:
			var ang := base_ang + (tries % 2 * 2 - 1) * (tries / 2) * 0.03
			var rr := house_distance + (tries % 5) * 4.0
			var x := sin(ang) * rr
			var z := cos(ang) * rr
			var g := Terrain.height(x, z)
			var slope := absf(Terrain.height(x + 4, z) - Terrain.height(x - 4, z)) + absf(Terrain.height(x, z + 4) - Terrain.height(x, z - 4))
			if g > Terrain.WATER_LEVEL + 1.0 and slope < 1.2 and Terrain.river_distance(x, z) > Terrain.river_width(x) * 1.3 + 8.0:
				spot = Vector2(x, z)
				break
		if spot == null:
			spot = Vector2(sin(base_ang), cos(base_ang)) * house_distance
		var g := Terrain.height(spot.x, spot.y)
		var house := {x = spot.x, z = spot.y, ground = g, deck = g + deck_height, r_base = 0.8, trunk_len = maxf(38.0, deck_height + 16.0), index = i}
		house.hole_r = house_radius(house, house.deck) + HOLE
		houses.append(house)
	# arcs between neighbouring houses, around the outside of the ring (two houses: just the one)
	arc_count = houses.size() if houses.size() >= 3 else (1 if houses.size() == 2 else 0)
	for i in arc_count:
		var a: Dictionary = houses[i]
		var b: Dictionary = houses[(i + 1) % houses.size()]
		_trail_arc(i, (i + 1) % houses.size(), a, b)
	# a spoke from each house in to the nearest vine of the ring
	for i in houses.size():
		var h: Dictionary = houses[i]
		var best := 0
		for k in count:
			if Vector2(anchors[k].x - h.x, anchors[k].z - h.z).length() < Vector2(anchors[best].x - h.x, anchors[best].z - h.z).length():
				best = k
		_trail_line(i, Vector2(h.x, h.z), Vector2(anchors[best].x, anchors[best].z), best)


## the trunk's radius at height y (the house trees are straight, tapering to half at the top)
func house_radius(h: Dictionary, y: float) -> float:
	var t := clampf((y - (h.ground - 0.6)) / (h.trunk_len + 0.6), 0.0, 1.0)
	return h.r_base * (1.0 - 0.5 * t)


func _add(p: Vector3, dir_v: Vector3, host_i: int) -> int:
	anchors.append(p)
	along.append(dir_v)
	host.append(host_i)
	return anchors.size() - 1


func _link(list: Array) -> void:
	trails.append(list)
	for k in list.size() - 1:
		segments.append([anchors[list[k]], anchors[list[k + 1]]])


func _trail_arc(i: int, j: int, a: Dictionary, b: Dictionary) -> void:
	var ca := Vector2(a.x, a.z)
	var cb := Vector2(b.x, b.z)
	var r0 := ca.length()
	var r1 := cb.length()
	var t0 := atan2(ca.x, ca.y)
	var t1 := t0 + wrapf(atan2(cb.x, cb.y) - t0, -PI, PI)
	var arc_len := absf(t1 - t0) * (r0 + r1) * 0.5
	var point := func(t: float) -> Vector2:
		var ang := lerpf(t0, t1, t)
		return Vector2(sin(ang), cos(ang)) * lerpf(r0, r1, t)
	var list := []
	# the first vine hangs beside house i's deck, the last beside house j's
	var first_dir: Vector2 = (point.call(0.04) - ca).normalized()
	var p0 := ca + first_dir * REACH
	list.append(_add(Vector3(p0.x, anchor_height, p0.y), Vector3(first_dir.x, 0, first_dir.y), i))
	var n := maxi(1, int(round((arc_len - 2.0 * REACH) / trail_spacing)))
	for k in range(1, n):
		var t := float(k) / n
		var p: Vector2 = point.call(t)
		var d: Vector2 = (point.call(t + 0.01) - p).normalized()
		list.append(_add(Vector3(p.x, anchor_height, p.y), Vector3(d.x, 0, d.y), -1))
	var last_dir: Vector2 = (cb - point.call(0.96)).normalized()
	var pl := cb - last_dir * REACH
	list.append(_add(Vector3(pl.x, anchor_height, pl.y), Vector3(last_dir.x, 0, last_dir.y), j))
	_link(list)


func _trail_line(i: int, from: Vector2, to: Vector2, ring_k: int) -> void:
	var d := (to - from).normalized()
	var length := from.distance_to(to)
	var list := []
	var p0 := from + d * REACH
	list.append(_add(Vector3(p0.x, anchor_height, p0.y), Vector3(d.x, 0, d.y), i))
	var n := maxi(1, int(round((length - REACH) / trail_spacing)))
	for k in range(1, n):
		var p := p0 + d * (k * (length - REACH) / n)
		list.append(_add(Vector3(p.x, anchor_height, p.y), Vector3(d.x, 0, d.y), -1))
	list.append(ring_k)
	_link(list)
