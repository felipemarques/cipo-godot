class_name VineGuide
extends Control

## Helps the player find the lianas that can be caught among all the leaves, limbs and decorative
## lianas of the forest:
##   glow      the vine within reach pulses and shows a bright band where the hands will close;
##             in the air or on a vine, the next vine of the route glows softly
##   markers   a diamond over the nearest vines, seen through the foliage; the one within reach
##             shows the key (or "Agarrar" on a phone)

const MAX_MARKERS := 5
const RANGE := 45.0
const AMBER := Color(1.0, 0.8, 0.45)

var game
var glow := true
var markers := true
var touch := false
var _levels := PackedFloat32Array()
var _labels: Array[Label] = []
var _badge := StyleBoxFlat.new()


func _init(game_) -> void:
	game = game_
	name = "VineGuide"
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_badge.bg_color = Color(0.06, 0.08, 0.05, 0.8)
	_badge.border_color = AMBER
	_badge.set_border_width_all(2)
	_badge.set_corner_radius_all(8)
	_badge.content_margin_left = 10
	_badge.content_margin_right = 10
	_badge.content_margin_top = 2
	_badge.content_margin_bottom = 2
	for i in MAX_MARKERS:
		var l := Label.new()
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		l.add_theme_color_override("font_color", AMBER)
		l.add_theme_color_override("font_outline_color", Color(0.05, 0.04, 0.02, 0.9))
		l.add_theme_constant_override("outline_size", 6)
		l.mouse_filter = Control.MOUSE_FILTER_IGNORE
		l.hide()
		add_child(l)
		_labels.append(l)


func update(dt: float) -> void:
	var p: Player = game.player
	var vines: Vines = game.vines
	var n := vines.ropes.size()
	if _levels.size() != n:
		_levels.resize(n)
	# the vine the hands can close on right now
	var reach := {}
	if p.mode != "vine":
		reach = vines.nearest(p.hands(), Player.GRAB_KEY, p.cooldown.vine if p.mode == "air" else -1)
	var ahead := p.vine_ahead() if p.mode == "vine" or p.mode == "air" else -1
	var held: int = p.vine.idx if p.mode == "vine" else -1
	for i in n:
		var target := 0.0
		if not reach.is_empty() and reach.vine == i:
			target = 1.0
		elif i == ahead:
			target = 0.45
		_levels[i] = lerpf(_levels[i], target, 1.0 - exp(-10.0 * dt))
		var mi: MeshInstance3D = vines.ropes[i].mesh
		mi.set_instance_shader_parameter("highlight", _levels[i] if glow else 0.0)
		var g := Vector4.ZERO
		if glow and target == 1.0:
			g = Vector4(reach.point.x, reach.point.y, reach.point.z, 1.0)
		mi.set_instance_shader_parameter("grab", g)
	_markers(reach, ahead, held)


func _markers(reach: Dictionary, ahead: int, held: int) -> void:
	for l in _labels:
		l.hide()
	if not markers or not game.playing:
		return
	var p: Player = game.player
	var vines: Vines = game.vines
	var cam: Camera3D = game.camera
	var hands := p.hands()
	var list := []
	for i in vines.ropes.size():
		if i == held:
			continue
		var rope: Dictionary = vines.ropes[i]
		var a: Vector3 = rope.anchor
		var flat := Vector2(a.x - hands.x, a.z - hands.z).length()
		if flat > RANGE:
			continue
		var pt: Vector3
		if not reach.is_empty() and reach.vine == i:
			pt = reach.point
		else:
			# the point of the rope at the height of the hands, where it would be caught
			var y := clampf(hands.y, a.y - rope.length + 0.5, a.y - 1.5)
			var pts: PackedVector3Array = rope.p
			pt = pts[clampi(int(round((a.y - y) / Vines.SEG)), 0, rope.n - 1)]
		if cam.is_position_behind(pt):
			continue
		list.append([pt.distance_to(hands), i, pt])
	list.sort_custom(func(x, y): return x[0] < y[0])
	var rect := get_viewport_rect()
	for k in mini(list.size(), MAX_MARKERS):
		var d: float = list[k][0]
		var i: int = list[k][1]
		# already in the interface's coordinates, whatever its scale
		var screen := cam.unproject_position(list[k][2])
		if not rect.grow(-10).has_point(screen):
			continue
		var l := _labels[k]
		var in_reach: bool = not reach.is_empty() and reach.vine == i
		if in_reach:
			# a key badge beside the rope, clear of the hunter's head
			l.text = "Agarrar" if touch else "E"
			l.add_theme_font_size_override("font_size", 20)
			l.add_theme_stylebox_override("normal", _badge)
			l.modulate = Color(1, 1, 1, 1)
		else:
			l.text = "◆"
			l.add_theme_font_size_override("font_size", 26 if i == ahead else 20)
			l.remove_theme_stylebox_override("normal")
			l.modulate = Color(1, 1, 1, (1.0 if i == ahead else 0.85) * Terrain.ss(RANGE, RANGE * 0.45, d))
		l.reset_size()
		l.position = screen - l.size * 0.5 + (Vector2(l.size.x * 0.5 + 18, 0) if in_reach else Vector2.ZERO)
		l.show()
