class_name TouchControls
extends Control

## Touch controls for phones: a floating analogue stick on the left of the screen, camera drag on
## the right, and thumb buttons whose labels follow what the hunter is doing.

const RADIUS := 58.0 # stick travel in pixels at 1× scale

signal menu_pressed

var scale_k := 1.0 # the interface is already scaled by the window's content scale
var stick := {} # {id, origin, value}
var look_id := -1
var look_last := Vector2.ZERO
var look := Vector2.ZERO
var held := {}
var hits := {}
var buttons := {}
var mode := ""
var _base: Panel
var _knob: Panel


func _init() -> void:
	name = "Touch"
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	hide()


func _ready() -> void:
	_base = _circle(RADIUS * 2.0 * scale_k, Color(1, 1, 1, 0.08))
	_knob = _circle(RADIUS * 0.8 * scale_k, Color(1, 1, 1, 0.3))
	_base.add_child(_knob)
	_base.hide()
	add_child(_base)
	# right thumb: jump big, grab above it, the context buttons beside
	for spec in [["jump", "Pular", Vector2(-120, -120), 96], ["grab", "Agarrar", Vector2(-240, -80), 80],
			["down", "Descer", Vector2(-240, -190), 70], ["tuck", "Grupar", Vector2(-120, -240), 70]]:
		var b := Button.new()
		b.text = spec[1]
		b.focus_mode = Control.FOCUS_NONE
		b.mouse_filter = Control.MOUSE_FILTER_IGNORE
		b.custom_minimum_size = Vector2(spec[3], spec[3]) * scale_k
		b.size = b.custom_minimum_size
		b.add_theme_font_size_override("font_size", int(15 * scale_k))
		b.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
		b.position = get_viewport_rect().size + spec[2] * scale_k - b.size * 0.5
		var sb := StyleBoxFlat.new()
		sb.bg_color = Color(0.1, 0.12, 0.08, 0.45)
		sb.set_corner_radius_all(int(spec[3] * scale_k))
		sb.border_color = Color(1, 0.85, 0.5, 0.5)
		sb.set_border_width_all(2)
		b.add_theme_stylebox_override("normal", sb)
		add_child(b)
		buttons[spec[0]] = b
	# the menu, top right
	var m := Button.new()
	m.text = "☰"
	m.focus_mode = Control.FOCUS_NONE
	m.mouse_filter = Control.MOUSE_FILTER_IGNORE
	m.custom_minimum_size = Vector2(56, 48)
	m.size = m.custom_minimum_size
	m.add_theme_font_size_override("font_size", 24)
	add_child(m)
	buttons["menu"] = m
	get_viewport().size_changed.connect(_layout)
	_layout()
	set_mode("ground")


func _layout() -> void:
	for act in buttons:
		var b: Button = buttons[act]
		var spec := {jump = Vector2(-120, -120), grab = Vector2(-240, -80), down = Vector2(-240, -190), tuck = Vector2(-120, -240)}
		if act == "menu":
			b.position = Vector2(get_viewport_rect().size.x - b.size.x - 14, 14)
		else:
			b.position = get_viewport_rect().size + spec[act] * scale_k - b.size * 0.5


func _circle(d: float, c: Color) -> Panel:
	var p := Panel.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = c
	sb.set_corner_radius_all(int(d))
	sb.border_color = Color(1, 1, 1, 0.35)
	sb.set_border_width_all(2)
	p.add_theme_stylebox_override("panel", sb)
	p.size = Vector2(d, d)
	p.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return p


func _button_at(pos: Vector2) -> String:
	for act in buttons:
		var b: Button = buttons[act]
		if b.visible and b.get_global_rect().grow(10).has_point(pos):
			return act
	return ""


func _input(event: InputEvent) -> void:
	if not visible:
		return
	if event is InputEventScreenTouch:
		if event.pressed:
			var act := _button_at(event.position)
			if act == "menu":
				menu_pressed.emit()
			elif act != "":
				if not held.values().has(act):
					hits[act] = true
				held[event.index] = act
			elif event.position.x < get_viewport_rect().size.x * 0.45 and stick.is_empty():
				stick = {id = event.index, origin = event.position, value = Vector2.ZERO}
				_base.position = event.position - _base.size * 0.5
				_base.show()
				_place_knob()
			elif look_id < 0:
				look_id = event.index
				look_last = event.position
		else:
			held.erase(event.index)
			if not stick.is_empty() and event.index == stick.id:
				stick = {}
				_base.hide()
			if event.index == look_id:
				look_id = -1
		get_viewport().set_input_as_handled()
	elif event is InputEventScreenDrag:
		if not stick.is_empty() and event.index == stick.id:
			var r := RADIUS * scale_k
			var d: Vector2 = event.position - stick.origin
			# drag the base along when the thumb runs past the rim, like console-style sticks
			if d.length() > r * 1.35:
				stick.origin += d * ((d.length() - r * 1.35) / d.length())
				_base.position = stick.origin - _base.size * 0.5
				d = event.position - stick.origin
			stick.value = d.limit_length(r) / r
			_place_knob()
		elif event.index == look_id:
			look += (event.position - look_last) * 1.7 / scale_k
			look_last = event.position
		get_viewport().set_input_as_handled()


func _place_knob() -> void:
	_knob.position = _base.size * 0.5 - _knob.size * 0.5 + stick.value * RADIUS * scale_k


## relabel and show the buttons that matter for the current mode
func set_mode(m: String) -> void:
	if m == mode:
		return
	mode = m
	buttons.jump.text = {ground = "Pular", air = "Mortal", vine = "Soltar", water = "Pular", climb = "Saltar"}[m]
	buttons.grab.text = "Subir" if m == "vine" else "Agarrar"
	buttons.down.visible = m == "vine"
	buttons.tuck.visible = m == "air"


func read(m: String) -> Dictionary:
	set_mode(m)
	var s: Vector2 = stick.value if not stick.is_empty() else Vector2.ZERO
	var acts := held.values()
	var out := {
		move = Vector2(s.x, -s.y),
		# a stick pushed to the rim sprints on the ground; in the air the button tucks
		run = acts.has("tuck") or (m == "ground" and s.length() > 0.93),
		jump = hits.has("jump"),
		grab = hits.has("grab"),
		climb = (1.0 if acts.has("grab") else 0.0) - (1.0 if acts.has("down") else 0.0),
		look = look,
	}
	look = Vector2.ZERO
	hits.clear()
	return out
