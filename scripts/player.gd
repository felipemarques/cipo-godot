class_name Player
extends RefCounted

## The playable hunter. Four modes:
##   ground  walk / run / jump over the forest floor, trunks block the way
##   air     ballistic with a little air control; hands that pass near a liana grab it
##   vine    a spherical pendulum on the liana: pump with the movement keys, climb up and down,
##           let go with jump. The rope only pulls, so it never pushes you in.
##   water   plunge, float back up, swim; wade out where the river gets shallow
##   climb   up and down the trunk of a tree house, round it, through the gap onto the deck
##
## Acrobatics in the air: jump again for a somersault (hold back for a back flip), hold run to tuck —
## the body spins faster when tucked, as angular momentum is conserved — and steer left/right to
## twist. How you come down is judged: on your feet, on a vine, head-first into the river… or not.
## The pelvis is the body's reference point, except on a vine where the hands (the grip) are.

const G := 9.81
const FEET := 0.95 # pelvis above the soles
# on foot: three gears, like a third-person action game (the Game node's Inspector can change the
# speeds, the jump, the swing and the climbing)
static var WALK := 1.8
static var JOG := 4.3
static var SPRINT := 7.6
static var JUMP := 5.2
const ACCEL := 10.0
const BRAKE := 14.0
const COYOTE := 0.12
const BUFFER := 0.15
const ROLL_TIME := 0.72
static var PUMP := 6.0 # tangential push on a vine (m/s²)
static var MAX_SWING := 19.0
const GRAB_AIR := 0.9
static var GRAB_KEY := 2.0
const FLIP := 4.6 # somersault rate laid out (rad/s); tucked it is 2.4 times faster
const TWIST := 7.5
static var CLIMB_UP := 2.0
static var CLIMB_DOWN := 2.8
const CLIMB_OFF := 0.42 # pelvis out from the bark

var vines: Vines
var water := Terrain.WATER_LEVEL
var grip_ref: Vector3
var cells := {}
var route: SwingRoute
var houses: Array = []
var climb := {} # {house, ang, y, cycle} while climbing

var pos := Vector3.ZERO
var vel := Vector3.ZERO
var mode := "ground"
var yaw := 0.0
var body_up := Vector3.UP
var forward := Vector3.BACK
var pose: PackedFloat32Array
var gait := 0.0
var idle_t := 0.0
var air := 0.0
var swim_t := 0.0
var land_t := 0.0
var speed := 0.0
var yaw_rate := 0.0
var accel := 0.0
var roll := 0.0
var dip_t := 0.0
var dip_amt := 0.0
var roll_t := 0.0
var shake := 0.0
var coyote := 0.0
var buffer := 0.0
var air_kind := "jump"
var leap := 0.0
var lead := 1
var look := Vector2.ZERO
var vine := {} # {idx, r, g, v} while holding one
var cooldown := {vine = -1, t = 0.0}
var combo := 0
var best_combo := 0
var airborne := false
var max_y := 0.0
var last_dive := 0.0
var best_dive := 0.0
var events: Array = []
var wet := 0.0
var swim := 0.0 # 0 upright … 1 prone
var trick := {}
var score := 0
var best_trick := 0


func _init(vines_: Vines, trunks: Array, spawn: Vector3, facing: float, route_: SwingRoute = null) -> void:
	vines = vines_
	route = route_
	if route != null:
		houses = route.houses
	grip_ref = Pose.grip_offset()
	_trunk_grid(trunks)
	pos = spawn
	pos.y = Terrain.height(spawn.x, spawn.z) + FEET
	yaw = facing
	forward = Vector3(sin(facing), 0, cos(facing))
	pose = Pose.stand()
	max_y = pos.y
	_reset_trick()


## what the feet stand on at (x, z): the forest floor, or a tree house deck if the feet are at or
## above it
func ground(x: float, z: float) -> float:
	var feet: float = (vine.g.y - 1.07 if mode == "vine" else pos.y) - FEET
	return support(x, z, feet)


func support(x: float, z: float, feet: float) -> float:
	var g := Terrain.height(x, z)
	for h in houses:
		if h.deck > feet + 0.6 or h.deck < g:
			continue
		var d := Vector2(x - h.x, z - h.z).length()
		if d <= SwingRoute.DECK_R and d >= h.hole_r:
			g = h.deck
	return g


## the house deck under the feet (-1: none)
func on_deck() -> int:
	for h in houses:
		if absf(pos.y - FEET - h.deck) < 0.05 and Vector2(pos.x - h.x, pos.z - h.z).length() <= SwingRoute.DECK_R:
			return h.index
	return -1


## the trunks to collide with (the forest density can change while playing)
func set_trunks(trunks: Array) -> void:
	cells = {}
	_trunk_grid(trunks)


func _trunk_grid(trunks: Array) -> void:
	for t in trunks:
		# a trunk, or a ring that only stands above some height (the gap round a house tree)
		var r: float = t.rc if t.has("rc") else minf(t.r * 0.55, 1.9) + 0.28
		var k := Vector2i(floori(t.x / 8.0), floori(t.z / 8.0))
		if not cells.has(k):
			cells[k] = []
		cells[k].append(Vector4(t.x, t.z, r, t.get("ymin", -1e9)))


func _collide() -> void:
	var cx := floori(pos.x / 8.0)
	var cz := floori(pos.z / 8.0)
	for i in range(-1, 2):
		for j in range(-1, 2):
			for t in cells.get(Vector2i(cx + i, cz + j), []):
				if pos.y - FEET < t.w:
					continue
				var dx: float = pos.x - t.x
				var dz: float = pos.z - t.y
				var d := sqrt(dx * dx + dz * dz)
				if d < t.z and d > 1e-4:
					pos.x = t.x + dx / d * t.z
					pos.z = t.y + dz / d * t.z
					# kill the velocity into the trunk
					var n := Vector3(dx / d, 0, dz / d)
					var vn := vel.dot(n)
					if vn < 0.0:
						vel -= n * vn


## is this point inside a trunk (for the camera)?
func blocked(p: Vector3, margin := 0.25) -> bool:
	if p.y > 40.0:
		return false
	var cx := floori(p.x / 8.0)
	var cz := floori(p.z / 8.0)
	for i in range(-1, 2):
		for j in range(-1, 2):
			for t in cells.get(Vector2i(cx + i, cz + j), []):
				if p.y > t.w and Vector2(p.x - t.x, p.z - t.y).length() < t.z - 0.2 + margin:
					return true
	return false


func depth_at(p: Vector3) -> float:
	return water - ground(p.x, p.z)


func hands() -> Vector3:
	if mode == "vine":
		return vine.g
	return pos + Pose.root_basis(body_up, forward) * grip_ref


func _grab(hit: Dictionary) -> void:
	var rope: Dictionary = vines.ropes[hit.vine]
	var r := clampf(rope.anchor.distance_to(hit.point), 1.8, rope.length - 0.3)
	# the rope takes the part of the velocity pulling away from the anchor on the first step
	vine = {idx = hit.vine, r = r, g = hit.point, v = vel}
	mode = "vine"
	if airborne:
		combo += 1
	best_combo = maxi(best_combo, combo)
	events.append("creak")


func _release(wish: Vector3, jump := true) -> void:
	var R := Pose.root_basis(body_up, forward)
	pos = vine.g - R * grip_ref
	vel = launch_velocity(wish) if jump else vine.v
	if jump:
		vel = _assist(vel, vine.idx)
	cooldown = {vine = vine.idx, t = 0.45}
	vine = {}
	mode = "air"
	air = 0.0
	air_kind = "release"
	_reset_trick()
	trick.yaw = yaw


func _reset_trick() -> void:
	trick = {flip = 0.0, twist = 0.0, w = 0.0, tuck = 0.0, twisting = 0.0, active = false, yaw = yaw, settle = null}


## orientation from the somersault and twist angles, around the take-off heading
func _trick_basis() -> Array:
	var R := Basis(Vector3.UP, trick.yaw) * Basis(Vector3.RIGHT, trick.flip) * Basis(Vector3.UP, trick.twist)
	return [R * Vector3.UP, R * Vector3.BACK]


## name and score the trick when the flight ends; landing: "feet" | "vine" | "water"
func _judge(landing: String) -> String:
	var t := trick
	var flips := int(floor((absf(t.flip) + 0.9) / TAU))
	var twists := int(floor((absf(t.twist) + 0.9) / TAU))
	var up := body_up.y
	var trick_name := ""
	var pts := 0.0
	if flips > 0:
		trick_name = ["", "Mortal", "Duplo mortal", "Triplo mortal", "Quádruplo mortal"][mini(flips, 4)]
		trick_name += " para frente" if t.flip > 0.0 else " de costas"
		pts += flips * 100 * (1.2 if t.flip < 0.0 else 1.0)
	if twists > 0:
		var tw := "parafuso" if twists == 1 else ("duplo parafuso" if twists == 2 else "%d parafusos" % twists)
		trick_name = "%s com %s" % [trick_name, tw] if trick_name != "" else tw.capitalize()
		pts += twists * 80
	var quality := ""
	if landing == "water":
		if up < -0.55:
			quality = "Mergulho de ponta"
			pts = pts * 1.5 + 150
		elif absf(up) < 0.45 and forward.y < -0.55:
			quality = "Barrigada!"
			pts *= 0.25
		else:
			quality = "Entrada de pé" if pts > 0 else ""
	elif landing == "vine":
		if pts > 0:
			quality = "Direto no cipó"
		pts *= 1.5
	elif pts > 0:
		if up > 0.82:
			quality = "Pouso perfeito"
			pts *= 1.5
		elif up > 0.3:
			quality = "Pouso torto"
		else:
			quality = "Caiu!"
			pts = 0
	if (pts > 0 or quality != "") and (trick_name != "" or quality == "Mergulho de ponta" or quality == "Barrigada!"):
		var total := int(round(pts * (1.0 + 0.25 * maxi(0, combo - 1))))
		score += total
		best_trick = maxi(best_trick, total)
		events.append({type = "trick", name = trick_name if trick_name != "" else quality, quality = quality if trick_name != "" else "", points = total})
	_reset_trick()
	return quality


## Letting go of a vine: a timed release at the end of the forward upswing kicks up like a gymnast
## leaving the bar — the later in the rise (the slower you are climbing), the bigger the kick.
func launch_velocity(wish: Vector3) -> Vector3:
	var a: Vector3 = vines.ropes[vine.idx].anchor
	var n: Vector3 = (vine.g - a).normalized()
	var v: Vector3 = vine.v
	var spd := v.length()
	var rising := v.y > -0.5
	# how far round the arc: 0 hanging straight down, 1 level with the limb
	var arc := clampf(1.0 + n.y, 0.0, 1.0)
	var kick := (1.8 + arc * (2.4 + 0.12 * spd)) if rising else 0.8
	var hv := Vector3(v.x, 0, v.z)
	var fwd := hv.normalized() if hv.length() > 0.5 else Vector3.ZERO
	return v + Vector3(0, kick, 0) + fwd * (0.8 if rising else 0.0) + wish


## A gentle aim assist: bend the horizontal launch by up to 10° towards the liana ahead.
func _assist(v: Vector3, from: int) -> Vector3:
	var hs := Vector2(v.x, v.z).length()
	if hs < 4.0:
		return v
	var heading := atan2(v.x, v.z)
	var best = null
	for i in vines.ropes.size():
		if i == from:
			continue
		var anchor: Vector3 = vines.ropes[i].anchor
		var dx := anchor.x - pos.x
		var dz := anchor.z - pos.z
		var d := sqrt(dx * dx + dz * dz)
		if d > 38.0 or d < 4.0:
			continue
		var da := wrapf(atan2(dx, dz) - heading, -PI, PI)
		if absf(da) < 0.35 and (best == null or absf(da) < absf(best)):
			best = da
	if best == null:
		return v
	var a: float = heading + clampf(best, -0.17, 0.17)
	return Vector3(sin(a) * hs, v.y, cos(a) * hs)


## the next liana along the way the hunter is swinging or flying: the nearest one within ±30° of
## his heading, 4 to 40 m away (-1 if none)
func vine_ahead() -> int:
	var from: Vector3 = vine.g if mode == "vine" else pos
	var v: Vector3 = vine.v if mode == "vine" else vel
	var heading := atan2(v.x, v.z) if Vector2(v.x, v.z).length() > 1.5 else yaw
	var skip: int = vine.idx if mode == "vine" else cooldown.vine
	var best := -1
	var best_d := INF
	for i in vines.ropes.size():
		if i == skip:
			continue
		var anchor: Vector3 = vines.ropes[i].anchor
		var dx := anchor.x - from.x
		var dz := anchor.z - from.z
		var d := sqrt(dx * dx + dz * dz)
		if d > 40.0 or d < 4.0 or absf(wrapf(atan2(dx, dz) - heading, -PI, PI)) > 0.52:
			continue
		if d < best_d:
			best_d = d
			best = i
	return best


## running jumps carry forward and lead with a leg; a standing jump goes up
func _jump() -> void:
	buffer = 0.0
	leap = Terrain.ss(2.0, 6.5, speed)
	lead = 1 if sin(gait * TAU) >= 0.0 else -1
	var f := Vector3(sin(yaw), 0, cos(yaw))
	var push := 0.9 if speed > 3.0 else 0.0
	vel = Vector3(vel.x + f.x * push, JUMP + 0.25 * leap, vel.z + f.z * push)
	mode = "air"
	air = 0.0
	air_kind = "jump"
	_reset_trick()
	trick.yaw = yaw
	airborne = true
	events.append("jump")


func _touch_down() -> void:
	cooldown.vine = -1
	combo = 0
	airborne = false
	max_y = pos.y


## input: {move: Vector2(x right, y forward), run, walk, jump, grab, climb (+1 up, -1 down)};
## jump and grab are edges (pressed this frame)
func update(dt: float, input: Dictionary, cam_yaw: float, cam_pitch := 0.0) -> Dictionary:
	var F := Vector3(sin(cam_yaw), 0, cos(cam_yaw))
	var Rt := Vector3(-F.z, 0, F.x)
	var wish: Vector3 = F * input.move.y + Rt * input.move.x
	if wish.length() > 1.0:
		wish = wish.normalized()
	cooldown.t -= dt
	land_t = maxf(0.0, land_t - dt)
	dip_t = maxf(0.0, dip_t - dt)
	buffer = maxf(0.0, buffer - dt)
	shake = maxf(0.0, shake - dt * 2.5)
	# the head follows the camera, within what a neck can do
	var dy := wrapf(cam_yaw - yaw, -PI, PI)
	var look_yaw := clampf(dy, -1.1, 1.1) if absf(dy) < 2.0 else 0.0
	var k := 1.0 - exp(-6.0 * dt)
	look = Vector2(lerpf(look.x, look_yaw, k), lerpf(look.y, clampf(cam_pitch * 0.8, -0.4, 0.5), k))
	var steps := maxi(1, ceili(dt / (1.0 / 120.0)))
	var h := dt / steps
	for s in steps:
		_step(h, wish, input, s == 0)
	_orient(dt, wish)
	_animate(dt)
	if mode != "ground" and mode != "water":
		max_y = maxf(max_y, vine.g.y - 1.07 if mode == "vine" else pos.y)
	wet = 1.0 if mode == "water" else maxf(0.0, wet - dt * 0.02)
	return state()


func _step(h: float, wish: Vector3, input: Dictionary, first: bool) -> void:
	match mode:
		"ground":
			_step_ground(h, wish, input, first)
		"air":
			_step_air(h, wish, input, first)
		"vine":
			_step_vine(h, wish, input, first)
		"climb":
			_step_climb(h, input, first)
		_:
			_step_water(h, wish, input, first)


func _step_ground(h: float, wish: Vector3, input: Dictionary, first: bool) -> void:
	var deep := depth_at(pos)
	var wade := clampf((deep + 0.2) / 1.0, 0.0, 1.0)
	var gear := WALK if input.walk else (SPRINT if input.run else JOG)
	var amount := wish.length()
	var top := gear * minf(1.0, amount) * (1.0 - 0.55 * wade)
	if land_t > 0.0:
		top *= 0.15
	# turn towards the stick with a rate that drops as you speed up; a sharp turn costs speed
	var prev_yaw := yaw
	if roll_t > 0.0:
		top = speed # a roll keeps its momentum
	elif amount > 0.1:
		var want := atan2(wish.x, wish.z)
		var diff := wrapf(want - yaw, -PI, PI)
		var k := Terrain.ss(1.0, SPRINT, speed)
		var rate := 18.0 if absf(diff) > 2.3 and speed < 2.5 else lerpf(13.0, 5.5, k)
		yaw += clampf(diff, -rate * h, rate * h)
		top *= maxf(0.3, cos(minf(absf(diff), 1.5)))
	else:
		top = 0.0
	yaw_rate = lerpf(yaw_rate, wrapf(yaw - prev_yaw, -PI, PI) / h, 1.0 - exp(-10.0 * h))
	var before := speed
	speed += clampf(top - speed, -BRAKE * h, ACCEL * h)
	accel = lerpf(accel, (speed - before) / h, 1.0 - exp(-8.0 * h))
	var f := Vector3(sin(yaw), 0, cos(yaw))
	vel = f * speed
	pos += vel * h
	_collide()
	speed = minf(speed, Vector2(vel.x, vel.z).length() + 0.5)
	if roll_t > 0.0:
		roll_t = maxf(0.0, roll_t - h)
		speed *= exp(-1.2 * h)
	var g := ground(pos.x, pos.z)
	if pos.y - FEET - g > 0.5 and depth_at(pos) < 1.2:
		# walked off the edge of a deck
		mode = "air"
		air = 0.0
		air_kind = "jump"
		leap = 0.0
		vel.y = 0.0
		_reset_trick()
		trick.yaw = yaw
		return
	pos.y = maxf(g, water - 1.25) + FEET
	coyote = COYOTE
	if depth_at(pos) > 1.2:
		mode = "water"
		_touch_down()
		return
	if first and (input.jump or buffer > 0.0) and land_t <= 0.0 and roll_t <= 0.0:
		_jump()
	if first and input.grab:
		var hit := vines.nearest(hands(), GRAB_KEY)
		if not hit.is_empty():
			airborne = true
			_grab(hit)
		else:
			var tree := climbable_near()
			if tree >= 0:
				_start_climb(tree)


## a tree house trunk close enough to take hold of, from the floor or from its deck (-1: none)
func climbable_near() -> int:
	for h in houses:
		var feet := pos.y - FEET
		var d := Vector2(pos.x - h.x, pos.z - h.z).length()
		if absf(feet - h.deck) < 0.3:
			if d < h.hole_r + 1.2:
				return h.index
		elif feet < h.ground + 1.2 and d < route.house_radius(h, feet + 1.0) + 1.9:
			return h.index
	return -1


func _start_climb(i: int) -> void:
	var h: Dictionary = houses[i]
	var y := pos.y
	# from the deck: down through the gap, just under the planks
	if absf(pos.y - FEET - h.deck) < 0.3:
		y = h.deck - 0.2
	climb = {house = i, ang = atan2(pos.x - h.x, pos.z - h.z), y = y, cycle = 0.0}
	mode = "climb"
	vel = Vector3.ZERO
	speed = 0.0
	_place_climb()
	events.append("land")


func _place_climb() -> void:
	var h: Dictionary = houses[climb.house]
	var r: float = route.house_radius(h, climb.y) + CLIMB_OFF
	pos = Vector3(h.x + sin(climb.ang) * r, climb.y, h.z + cos(climb.ang) * r)


## on a tree house trunk: forward/back (or grab/down) climb, sideways goes round the trunk; at the top
## the hunter comes up through the gap onto the deck; jump pushes off
func _step_climb(h: float, input: Dictionary, first: bool) -> void:
	var house: Dictionary = houses[climb.house]
	var vert := clampf(input.move.y + input.climb, -1.0, 1.0)
	var side: float = input.move.x
	var r: float = route.house_radius(house, climb.y) + CLIMB_OFF
	var up_rate: float = (CLIMB_UP if vert > 0.0 else CLIMB_DOWN) * (1.6 if input.run else 1.0)
	climb.y += vert * up_rate * h
	climb.ang += side * 1.8 / r * h
	climb.cycle += (absf(vert) * up_rate + absf(side) * 1.8) * h / 1.2
	var out := Vector3(sin(climb.ang), 0, cos(climb.ang))
	if climb.y - FEET >= house.deck - 0.1:
		# up through the gap and onto the planks, facing out
		pos = Vector3(house.x, 0, house.z) + out * (house.hole_r + 0.6)
		pos.y = house.deck + FEET
		mode = "ground"
		yaw = atan2(out.x, out.z)
		speed = 0.0
		dip_t = 0.28
		dip_amt = 0.6
		climb = {}
		_touch_down()
		return
	if climb.y <= house.ground + FEET and vert < 0.0:
		pos = Vector3(house.x, 0, house.z) + out * maxf(r + 0.2, 1.3)
		pos.y = Terrain.height(pos.x, pos.z) + FEET
		mode = "ground"
		yaw = atan2(out.x, out.z)
		climb = {}
		_touch_down()
		return
	climb.y = maxf(climb.y, house.ground + FEET)
	_place_climb()
	if first and input.jump:
		# push off the trunk
		climb = {}
		vel = out * 4.0 + Vector3(0, 3.5, 0)
		yaw = atan2(out.x, out.z)
		mode = "air"
		air = 0.0
		air_kind = "jump"
		leap = 0.3
		_reset_trick()
		trick.yaw = yaw
		airborne = true
		events.append("jump")
		return
	if first and input.grab:
		var hit := vines.nearest(hands(), GRAB_KEY)
		if not hit.is_empty():
			climb = {}
			airborne = true
			_grab(hit)


func _step_air(h: float, wish: Vector3, input: Dictionary, first: bool) -> void:
	air += h
	vel.y -= G * h
	var t := trick
	# jump again in the air: a somersault, backwards when holding back
	# (sideways with no forward/back: a pure twist)
	var near_ground := vel.y < 0.0 and pos.y - FEET - ground(pos.x, pos.z) < 0.7
	if first and input.jump and near_ground and not t.active:
		buffer = BUFFER
	elif first and input.jump and air > 0.08 and not t.active:
		t.active = true
		var pure_twist: bool = absf(input.move.x) > 0.5 and absf(input.move.y) < 0.5
		t.w = 0.0 if pure_twist else (-FLIP if input.move.y < -0.3 else FLIP)
		events.append("jump")
	t.tuck = lerpf(t.tuck, 1.0 if input.run and t.active else 0.0, 1.0 - exp(-12.0 * h))
	t.twisting = lerpf(t.twisting, input.move.x if t.active else 0.0, 1.0 - exp(-10.0 * h))
	# tucking shrinks the moment of inertia, so the same angular momentum spins faster
	t.flip += t.w * (1.0 + 1.4 * t.tuck) * h
	# opening out: untucked and coming round to upright after at least one full turn, the
	# body kicks out of the rotation and settles, ready to land or catch a vine
	var turns := roundf(t.flip / TAU)
	var off: float = t.flip - turns * TAU
	if t.w != 0.0 and not input.run and t.tuck < 0.4 and turns != 0.0 and absf(off) < 0.5:
		t.w = 0.0
		t.settle = turns * TAU
	if t.w == 0.0 and t.settle != null:
		t.flip = lerpf(t.flip, t.settle, 1.0 - exp(-12.0 * h))
	t.twist += -t.twisting * TWIST * h
	# a little steering in the air (sideways keys twist instead once you are tricking)
	var steer := wish * 0.3 if t.active else wish
	vel.x += steer.x * 3.0 * h
	vel.z += steer.z * 3.0 * h
	vel *= exp(-0.04 * h)
	pos += vel * h
	_collide()
	# hands that pass close to a liana close on it
	var hp := hands()
	# the vine just let go of stays out of reach until the hands are clear of it
	if cooldown.vine >= 0 and cooldown.t <= 0.0 and vines.distance_to(cooldown.vine, hp) > 1.5:
		cooldown.vine = -1
	var hit := vines.nearest(hp, GRAB_KEY if input.grab else GRAB_AIR, cooldown.vine)
	if not hit.is_empty() and air > 0.12 and body_up.y > 0.3:
		_judge("vine")
		_grab(hit)
		return
	var g := ground(pos.x, pos.z)
	if pos.y - FEET <= water and water - g > 1.2:
		# into the river: head-first slices in, a belly flop explodes
		var spd := vel.length()
		last_dive = max_y - FEET - water
		best_dive = maxf(best_dive, last_dive)
		var entry := _judge("water")
		var size := 0.35 if entry == "Mergulho de ponta" else (1.7 if entry == "Barrigada!" else 1.0)
		events.append({type = "splash", at = Vector3(pos.x, water, pos.z), speed = spd * size, height = last_dive, entry = entry})
		mode = "water"
		_touch_down()
		return
	if pos.y <= g + FEET and vel.y < 0.0:
		var impact := -vel.y
		var hs := Vector2(vel.x, vel.z).length()
		pos.y = g + FEET
		mode = "ground"
		# keep the momentum along the ground
		if hs > 0.3:
			var heading := atan2(vel.x, vel.z)
			if not t.active:
				yaw = heading
			speed = hs * maxf(0.0, cos(wrapf(heading - yaw, -PI, PI)))
		else:
			speed = 0.0
		var q := _judge("feet")
		shake = clampf(impact / 18.0, 0.0, 1.0)
		# shallow water: no rolling through it — a splash, the water drags the legs, the knees give
		var shallow := water - g
		if shallow > 0.08:
			events.append({type = "splash", at = Vector3(pos.x, water, pos.z), speed = maxf(3.0, impact * 0.7 + hs * 0.3), height = 0.0, entry = ""})
			speed *= clampf(0.75 - shallow * 0.5, 0.2, 0.75)
			wet = 1.0
			if q == "Caiu!" or body_up.y < 0.3:
				land_t = 1.2
				speed = 0.0
			elif impact > 7.0:
				land_t = clampf(impact / 25.0, 0.3, 0.6)
			else:
				dip_t = 0.28
				dip_amt = clampf(impact / 9.0, 0.25, 0.9)
		elif q == "Caiu!" or body_up.y < 0.3:
			# came down on his back or head: sprawled on the ground
			land_t = 1.2
			speed *= 0.2
			events.append("thud")
		elif impact > 10.5 and speed > 2.2:
			# a hard landing on the run: roll it out
			roll_t = ROLL_TIME
			speed = maxf(speed * 0.8, 3.5)
			events.append("land")
		elif impact > 9.0:
			land_t = clampf(impact / 25.0, 0.35, 0.7)
			speed *= 0.3
			events.append("thud")
		else:
			# a soft landing only dips the knees
			dip_t = 0.28
			dip_amt = clampf(impact / 9.0, 0.25, 0.9) * (1.3 if q == "Pouso torto" else 1.0)
			if impact > 4.0:
				events.append("land")
		_touch_down()


func _step_vine(h: float, wish: Vector3, input: Dictionary, first: bool) -> void:
	var rope: Dictionary = vines.ropes[vine.idx]
	var a: Vector3 = rope.anchor
	# climb
	if input.climb != 0:
		vine.r = clampf(vine.r - input.climb * (3.4 if input.climb > 0 else 3.6) * h, 1.8, rope.length - 0.3)
	var g_pos: Vector3 = vine.g
	var v: Vector3 = vine.v
	var n := (g_pos - a).normalized()
	# pump: push along the swing, in the direction the player asks for — only on a taut rope
	# below the limb, so you cannot loop over the branch
	var taut: bool = g_pos.distance_to(a) > vine.r - 0.05 and g_pos.y < a.y - vine.r * 0.05
	var tang := wish - n * wish.dot(n)
	v += Vector3(0, -G * h, 0) + tang * (PUMP * h if taut else 0.0)
	v *= exp(-0.06 * h)
	if v.length() > MAX_SWING:
		v = v.normalized() * MAX_SWING
	g_pos += v * h
	# the rope only pulls
	var rel := g_pos - a
	var d := rel.length()
	if d > vine.r:
		n = rel / d
		g_pos = a + n * vine.r
		var out := v.dot(n)
		if out > 0.0:
			v -= n * out
	# feet on the ground: stand holding the vine
	var pelvis_y := g_pos.y - 1.07
	var g := ground(g_pos.x, g_pos.z)
	if pelvis_y < g + FEET and water - g < 1.0:
		g_pos.y += g + FEET - pelvis_y
		if v.y < 0.0:
			v.y = 0.0
		v *= exp(-3.0 * h)
		_touch_down()
	vine.g = g_pos
	vine.v = v
	# dropping into deep water lets go
	if pelvis_y < water - 0.3 and water - g > 1.2:
		_release(Vector3.ZERO, false)
		mode = "water"
		events.append({type = "splash", at = Vector3(g_pos.x, water, g_pos.z), speed = 3.0, height = 0.0, entry = ""})
		return
	if first and input.jump:
		_release(wish, true)


func _step_water(h: float, wish: Vector3, input: Dictionary, first: bool) -> void:
	var float_y := water - lerpf(0.5, 0.28, swim)
	var bed := ground(pos.x, pos.z) + 0.9
	var ay := 22.0 * (float_y - pos.y) - 3.2 * vel.y
	vel.y += ay * h
	var target := wish * (2.4 if input.run else 1.7)
	var k := 1.0 - exp(-2.5 * h)
	vel.x = lerpf(vel.x, target.x, k)
	vel.z = lerpf(vel.z, target.z, k)
	pos += vel * h
	if pos.y < bed:
		pos.y = bed
		if vel.y < 0.0:
			vel.y = 0.0
	_collide()
	swim_t += h
	if depth_at(pos) < 1.0:
		mode = "ground"
		vel.y = 0.0
		speed = Vector2(vel.x, vel.z).length()
	if first and input.grab:
		var hit := vines.nearest(hands(), GRAB_KEY)
		if not hit.is_empty():
			airborne = true
			_grab(hit)


## body orientation: upright on land, hanging along the rope on a vine, prone when swimming
func _orient(dt: float, wish: Vector3) -> void:
	var src: Vector3 = vine.v if mode == "vine" else vel
	var hv := Vector3(src.x, 0, src.z)
	var sp := hv.length()
	if mode == "climb":
		# upright, facing the trunk
		var into := Vector3(-sin(climb.ang), 0, -cos(climb.ang))
		yaw = atan2(into.x, into.z)
		body_up = body_up.lerp(Vector3.UP, 1.0 - exp(-12.0 * dt)).normalized()
		forward = forward.lerp(into, 1.0 - exp(-12.0 * dt)).normalized()
		return
	if mode == "ground":
		# the ground step owns the heading; lean into turns, tumble through a roll
		var f := Vector3(sin(yaw), 0, cos(yaw))
		var right := Vector3(-f.z, 0, f.x)
		roll = lerpf(roll, clampf(-yaw_rate * speed * 0.022, -0.28, 0.28), 1.0 - exp(-8.0 * dt))
		var up := (Vector3.UP + right * roll).normalized()
		var fwd := f
		if roll_t > 0.0:
			var a := (1.0 - roll_t / ROLL_TIME) * TAU
			body_up = Vector3.UP * cos(a) + f * sin(a)
			forward = f * cos(a) - Vector3.UP * sin(a)
			return
		var k := 1.0 - exp(-(3.0 if land_t > 0.9 else 14.0) * dt)
		body_up = body_up.lerp(up, k).normalized()
		forward = forward.lerp(fwd, k).normalized()
		swim = lerpf(swim, 0.0, 1.0 - exp(-3.0 * dt))
		return
	var tricking: bool = mode == "air" and trick.active
	if not tricking:
		if sp > 0.4:
			yaw = lerp_angle(yaw, atan2(hv.x, hv.z), 1.0 - exp(-(4.0 if mode == "vine" else 10.0) * dt))
		elif wish.length() > 0.1 and mode != "vine":
			yaw = lerp_angle(yaw, atan2(wish.x, wish.z), 1.0 - exp(-8.0 * dt))
	var f := Vector3(sin(yaw), 0, cos(yaw))
	var swimming := mode == "water" and sp > 0.35
	swim = lerpf(swim, 1.0 if swimming else 0.0, 1.0 - exp(-3.0 * dt))
	if mode == "vine":
		body_up = (vines.ropes[vine.idx].anchor - vine.g).normalized()
		forward = f
		return
	if tricking:
		var b := _trick_basis()
		body_up = b[0]
		forward = b[1]
		return
	var up := Vector3.UP.lerp(f + Vector3(0, 0.22, 0), swim).normalized()
	var fwd := f.lerp(Vector3(f.x * 0.25, -1, f.z * 0.25), swim).normalized()
	# recover quickly from a trick that ended upside down
	var k := 1.0 - exp(-(5.0 if mode == "air" else (3.0 if land_t > 0.9 else 10.0)) * dt)
	body_up = body_up.lerp(up, k).normalized()
	forward = forward.lerp(fwd, k).normalized()


func _animate(dt: float) -> void:
	var target: PackedFloat32Array
	if mode == "ground":
		if roll_t > 0.0:
			target = Pose.tuck()
		elif land_t > 0.0:
			target = Pose.crouch(clampf(land_t / 0.45, 0.3, 1.0))
		else:
			# one stride cycle from walk to sprint; the cycle advances with distance so feet never slide
			var k := clampf((speed - WALK) / (SPRINT - WALK), 0.0, 1.0)
			var stride := lerpf(1.45, 3.9, k)
			var prev := gait
			gait += dt * speed / stride
			# a footstep at each half cycle
			if speed > 0.4 and floori(prev * 2.0) != floori(gait * 2.0):
				events.append({type = "step", speed = speed, wet = depth_at(pos) > -0.3})
			idle_t = idle_t + dt if speed < 0.2 else 0.0
			var lean := clampf(accel * 0.025, -0.25, 0.2) - (0.25 if speed > 5.0 and accel < -6.0 else 0.0)
			var moving := Pose.loco(gait, k, lean, roll, look)
			var still := Pose.idle(idle_t + 1.0, look)
			target = Pose.blend(still, moving, Terrain.ss(0.1, 1.2, speed))
			# landing dip
			if dip_t > 0.0:
				target = Pose.blend(target, Pose.crouch(dip_amt), sin(PI * (1.0 - dip_t / 0.28)))
	elif mode == "air":
		if trick.active:
			# laid out, tucked or wrapped for the twist
			target = Pose.blend(Pose.layout(), Pose.tuck(), trick.tuck)
			target = Pose.blend(target, Pose.twist(), absf(trick.twisting) * (1.0 - trick.tuck) * 0.8)
		elif vel.y < -11.0:
			target = Pose.fall(air)
		elif air_kind == "jump":
			target = Pose.jump_air(vel.y, leap, lead)
		else:
			target = Pose.flight(clampf(0.2 + air * 0.55, 0.2, 0.85))
	elif mode == "climb":
		target = Pose.climb(climb.cycle)
	elif mode == "vine":
		# legs follow the swing: tucked at the bottom, kicking out as it rises
		var f := Vector3(sin(yaw), 0, cos(yaw))
		var tilt := atan2(-body_up.dot(f), body_up.y)
		target = Pose.swing(clampf(tilt / 0.7, 0.0, 1.0))
	else:
		if pos.y < water - 0.9:
			target = Pose.plunge(0.5)
		else:
			target = Pose.blend(Pose.tread(swim_t), Pose.swim(swim_t), swim)
	# hold the grip pose exactly on a vine so the hands stay on the rope
	var rate := 25.0 if mode == "vine" else (16.0 if mode == "air" and trick.active else (22.0 if mode == "ground" else 12.0))
	pose = Pose.blend(pose, target, 1.0 - exp(-rate * dt))


func state() -> Dictionary:
	var st := {phase = mode, pose = pose, body_up = body_up, forward = forward}
	if mode == "vine":
		st.grip = vine.g
		st.vel = vine.v
	else:
		st.pelvis = pos
		st.vel = vel
		if mode == "ground":
			var k := clampf((speed - WALK) / (SPRINT - WALK), 0.0, 1.0)
			var bob := Terrain.ss(0.3, 1.5, speed) * lerpf(0.025, 0.06, k) * (0.5 + 0.5 * cos(gait * PI * 4.0))
			var dip := sin(PI * (1.0 - dip_t / 0.28)) * 0.18 * dip_amt if dip_t > 0.0 else 0.0
			var low := 0.0
			if roll_t > 0.0:
				low = sin(PI * (1.0 - roll_t / ROLL_TIME)) * 0.55
			elif land_t > 0.0:
				low = 0.3 * minf(1.0, land_t / 0.45)
			st.pelvis = Vector3(pos.x, pos.y - bob - dip - low - lerpf(0.0, 0.05, k), pos.z)
			if roll_t <= 0.0 and depth_at(pos) < -0.2:
				st.ground = Callable(self, "ground")
	return st
