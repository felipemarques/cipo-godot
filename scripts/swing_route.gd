class_name SwingRoute
extends RefCounted

## The ring of lianas. Anchors are the corners of a regular polygon: each flight between two vines
## is the same ballistic arc (leave at the release angle, catch the next one at the bottom of its arc),
## so the spacing follows from the swing numbers and the heading turns 2π/N at every vine.

const G := 9.81

var count := 30
var radius := 12.5
var release_angle := deg_to_rad(40.0)
var release_speed := 11.5
var anchor_height := 37.0

var spacing := 0.0
var turn := 0.0
var ring_radius := 0.0
var anchors: Array[Vector3] = []
var headings: Array[float] = []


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


static func dir(h: float) -> Vector3:
	return Vector3(sin(h), 0, cos(h))
