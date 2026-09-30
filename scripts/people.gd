class_name People
extends Node3D

## The other people of the forest. Each one is the hunter's own controller and body (Player + Hunter)
## driven by a small brain that produces the same input a person would:
##   swinger   travels the ring from liana to liana, now and then with a somersault in the flight;
##             the one on the outer trail drops onto each tree house deck, walks round and catches
##             the next trail's vine
##   swimmer   swims up and down a stretch of the river in a lane of its own, resting now and then
##   walker    wanders the forest floor near home (by the ring, under the tree houses), stops, looks
##             about; some carry a spear
## Far from the camera they pause and hide; someone who gets lost (off the vines, out of the river)
## is quietly put back while nobody is looking.

const LOOKS := [
	{paint = 0.9, urucum = 1.0, feathers = 1, cocar = true, cloth = Color(0.05, 0.04, 0.03), skin = 1.0},
	{paint = 0.4, urucum = 0.6, feathers = 0, cocar = false, cloth = Color(0.36, 0.03, 0.014), skin = 1.12},
	{paint = 1.0, urucum = 0.2, feathers = 2, cocar = true, cloth = Color(0.55, 0.5, 0.4), skin = 0.9},
	{paint = 0.25, urucum = 1.0, feathers = 0, cocar = false, cloth = Color(0.1, 0.08, 0.05), skin = 1.05},
	{paint = 0.7, urucum = 0.5, feathers = 1, cocar = false, cloth = Color(0.4, 0.2, 0.05), skin = 0.95},
	{paint = 1.0, urucum = 0.0, feathers = 2, cocar = true, cloth = Color(0.36, 0.03, 0.014), skin = 1.0},
	{paint = 0.5, urucum = 0.8, feathers = 0, cocar = true, cloth = Color(0.2, 0.25, 0.1), skin = 1.08},
]
const HIDE_BEYOND := 150.0
const HALF_RATE_BEYOND := 70.0

var game
var route: SwingRoute
var vines: Vines
var npcs: Array = [] # {kind, p, body, brain, acc, near}
var cells := {}
const SHADOW_BEYOND := 40.0 # no shadow from people farther than this
var always_active := false # tests: nobody pauses however far from the camera
var prof := {think = 0, move = 0, pose = 0, frames = 0} # microseconds, for the tests
var _rng := RandomNumberGenerator.new()


func _init(game_) -> void:
	game = game_
	name = "People"
	_rng.seed = 42


## 0 nobody, 1 a few, 2 many
func set_count(level: int) -> void:
	for n in npcs:
		n.body.queue_free()
	npcs.clear()
	route = game.route
	vines = game.vines
	cells = game.player.cells
	if level <= 0:
		return
	var plan: Dictionary = {swing = 2, outer = 0, swim = 1, walk = 3} if level == 1 else {swing = 3, outer = 1, swim = 3, walk = 5}
	var look_i := 0
	var ring := range(route.count)
	var start: int = game.player_vine
	# one a vine behind the hunter's, who soon swings past overhead; one just ahead; the rest round
	# the far side of the ring
	var offsets := [-1, 3, 15]
	for i in plan.swing:
		var k: int = posmod(start + offsets[i % offsets.size()], route.count)
		_add("swing", LOOKS[look_i % LOOKS.size()], {list = ring, start = k})
		look_i += 1
	if plan.outer > 0 and route.arc_count >= 3:
		var loop := []
		for t in route.arc_count:
			loop.append_array(route.trails[t])
		var after := {}
		for i in loop.size():
			var a: int = loop[i]
			var b: int = loop[(i + 1) % loop.size()]
			if route.host[a] >= 0 and route.host[a] == route.host[b]:
				after[route.host[a]] = b
		_add("swing", LOOKS[look_i % LOOKS.size()], {list = loop, start = loop[2], after = after})
		look_i += 1
	# swimmers where the ring crosses the river, so they are seen
	var river_x := []
	for k in route.count:
		var a := route.anchors[k]
		if Terrain.height(a.x, a.z) < Terrain.WATER_LEVEL - 2.0:
			river_x.append(a.x)
	if river_x.is_empty():
		river_x = [0.0]
	for i in plan.swim:
		var x: float = river_x[(i * 7) % river_x.size()] + _rng.randf_range(-10.0, 10.0)
		_add("swim", LOOKS[look_i % LOOKS.size()], {home = x, lane = _rng.randf_range(-0.6, 0.6), dir = 1.0 if i % 2 == 0 else -1.0})
		look_i += 1
	# walkers by the ring and under the tree houses
	var homes := []
	for k in route.count:
		var a := route.anchors[k]
		var out := Vector3(a.x, 0, a.z).normalized()
		var h := Vector3(a.x, 0, a.z) + out * 10.0
		if Terrain.height(h.x, h.z) > Terrain.WATER_LEVEL + 0.8:
			homes.append(Vector2(h.x, h.z))
	homes.shuffle()
	for h in route.houses:
		homes.push_front(Vector2(h.x + 7.0, h.z + 3.0))
	for i in plan.walk:
		var look: Dictionary = LOOKS[look_i % LOOKS.size()].duplicate()
		look.spear = i % 2 == 0
		var home: Vector2 = homes[(i * 3) % homes.size()] if i >= 2 else homes[i]
		_add("walk", look, {home = home})
		look_i += 1


func _add(kind: String, look: Dictionary, brain: Dictionary) -> void:
	var body := Hunter.new(look)
	add_child(body)
	var p := Player.new(vines, [], Vector3.ZERO, 0.0, route)
	p.cells = cells
	var n := {kind = kind, p = p, body = body, brain = brain, acc = 0.0, near = true}
	match kind:
		"swing":
			brain.lost = 0.0
			_hang(n, brain.start)
		"swim":
			brain.lost = 0.0
			brain.rest = 0.0
			_in_river(n, brain.home)
		_:
			brain.idle = _rng.randf_range(0.0, 3.0)
			brain.stuck = 0.0
			brain.last = Vector3.ZERO
			brain.jog = _rng.randf() < 0.3
			var t := _walk_target(brain.home)
			p.pos = Vector3(t.x, Terrain.height(t.x, t.y) + Player.FEET, t.y)
			brain.target = _walk_target(brain.home)
	npcs.append(n)


func share_cells(c: Dictionary) -> void:
	cells = c
	for n in npcs:
		n.p.cells = c


## the vines in the people's hands
func holds() -> Array:
	var out := []
	for n in npcs:
		if n.near and n.p.mode == "vine":
			out.append({vine = n.p.vine.idx, point = n.p.vine.g, radius = n.p.vine.r})
	return out


func update(dt: float, cam: Camera3D) -> void:
	if dt <= 0.0:
		return
	var eye := cam.global_position
	for n in npcs:
		var p: Player = n.p
		var at: Vector3 = p.vine.g if p.mode == "vine" else p.pos
		var d := eye.distance_to(at)
		n.near = d < HIDE_BEYOND or always_active
		n.body.visible = n.near
		if not n.near:
			continue
		n.body.cast_shadows(d < SHADOW_BEYOND)
		# farther away they think and move at half the rate
		n.acc += dt
		if d > HALF_RATE_BEYOND and n.acc < 1.0 / 30.0 and not always_active:
			continue
		var h: float = minf(n.acc, 0.1)
		n.acc = 0.0
		var r: Array
		var t0 := Time.get_ticks_usec()
		match n.kind:
			"swing":
				r = _swinger(n, h, cam)
			"swim":
				r = _swimmer(n, h, cam)
			_:
				r = _walker(n, h)
		var t1 := Time.get_ticks_usec()
		var st := p.update(h, r[0], r[1], 0.0)
		var t2 := Time.get_ticks_usec()
		n.body.pose(st)
		prof.think += t1 - t0
		prof.move += t2 - t1
		prof.pose += Time.get_ticks_usec() - t2
		n.body.material.set_shader_parameter("wet", p.wet)
		_events(n, d)


func _events(n: Dictionary, d: float) -> void:
	var p: Player = n.p
	var gain := Terrain.ss(50.0, 6.0, d)
	for ev in p.events:
		if gain <= 0.01:
			break
		if ev is String:
			if ev == "creak" or ev == "thud":
				game.jungle.play(ev, gain * 0.7)
		elif ev.type == "splash":
			game.splash.impact(ev.at, maxf(3.0, ev.speed))
			game.jungle.play("splash" if ev.speed > 6.0 else "paddle", gain * clampf(ev.speed / 10.0, 0.4, 1.0))
	p.events.clear()


func _no_input() -> Dictionary:
	return {move = Vector2.ZERO, run = false, walk = false, jump = false, grab = false, climb = 0.0, look = Vector2.ZERO, zoom = 0.0}


func _unseen(at: Vector3, cam: Camera3D) -> bool:
	return cam.global_position.distance_to(at) > 45.0 or not cam.is_position_in_frustum(at)


func _held(vine: int, n: Dictionary) -> bool:
	if game.player.mode == "vine" and game.player.vine.idx == vine:
		return true
	for o in npcs:
		if o != n and o.p.mode == "vine" and o.p.vine.idx == vine:
			return true
	return false


# ---------- swingers ----------

## hang someone on a vine of their route, partway down, already swinging along it
func _hang(n: Dictionary, k: int) -> void:
	var p: Player = n.p
	var rope: Dictionary = vines.ropes[k]
	var r := minf(12.0, rope.length - 1.0)
	var along: Vector3 = route.along[k]
	p.mode = "vine"
	p.vine = {idx = k, r = r, g = rope.anchor - Vector3(0, r, 0), v = along * 5.0}
	p.vel = Vector3.ZERO
	p.yaw = atan2(along.x, along.z)
	p.cooldown = {vine = -1, t = 0.0}
	p._reset_trick()
	n.brain.lost = 0.0


## will a jump now carry the hands across the next liana?
func _will_cross(p: Player, F: Vector3, next: int) -> bool:
	var pos: Vector3 = p.vine.g
	var vel := p.launch_velocity(F)
	var rope: Dictionary = vines.ropes[next]
	for k in 200:
		vel.y -= 9.81 / 60.0
		pos += vel / 60.0
		if Vector2(pos.x - rope.anchor.x, pos.z - rope.anchor.z).length() < 0.8 and pos.y < rope.anchor.y - 3.0 and pos.y > rope.anchor.y - rope.length:
			return true
	return false


func _swinger(n: Dictionary, dt: float, cam: Camera3D) -> Array:
	var p: Player = n.p
	var b: Dictionary = n.brain
	var inp := _no_input()
	var yaw := p.yaw
	var list: Array = b.list
	var lost := false
	match p.mode:
		"vine":
			var i := list.find(p.vine.idx)
			if i < 0:
				lost = true
			else:
				b.lost = 0.0
				var next: int = list[(i + 1) % list.size()]
				var here: int = route.host[p.vine.idx]
				var hop: bool = here >= 0 and route.host[next] == here
				if p.vine.r > 13.0:
					inp.climb = 1.0
				var target: Vector3 = route.anchors[next]
				if hop:
					target = Vector3(route.houses[here].x, 0, route.houses[here].z)
				var F := Vector3(target.x - p.vine.g.x, 0, target.z - p.vine.g.z).normalized()
				yaw = atan2(F.x, F.z)
				var v: Vector3 = p.vine.v
				var fwd := v.dot(F)
				inp.move = Vector2(0, 1.0 if fwd >= 0.0 else -1.0)
				var go := false
				if hop:
					# drop onto the deck on the swing in towards the trunk
					var h: Dictionary = route.houses[here]
					var dist := Vector2(p.vine.g.x - h.x, p.vine.g.z - h.z).length()
					go = fwd > 1.5 and dist < 3.9 and p.vine.g.y - 1.07 - Player.FEET > h.deck + 0.3
				elif fwd > 0.0 and v.y > 0.0 and v.length() > 7.0 and not _held(next, n):
					go = _will_cross(p, F, next)
				if go:
					inp.jump = true
					b.flip_t = 0.2 if not hop and _rng.randf() < 0.25 else -1.0
		"air":
			if b.get("flip_t", -1.0) > 0.0:
				b.flip_t -= dt
				if b.flip_t <= 0.0:
					inp.jump = true
					b.tuck_t = 0.38
			if b.get("tuck_t", 0.0) > 0.0:
				b.tuck_t -= dt
				inp.run = true
		"ground":
			var deck := p.on_deck()
			var after: Dictionary = b.get("after", {})
			if deck >= 0 and after.has(deck):
				# round the deck to the edge by the next trail's vine, then catch it
				var h: Dictionary = route.houses[deck]
				var a: Vector3 = route.anchors[after[deck]]
				var out := Vector3(a.x - h.x, 0, a.z - h.z).normalized()
				var spot := Vector3(h.x, 0, h.z) + out * (SwingRoute.DECK_R - 0.4)
				var to := Vector3(spot.x - p.pos.x, 0, spot.z - p.pos.z)
				if to.length() > 0.5:
					# go round the trunk rather than into it
					var side := Vector3(p.pos.x - h.x, 0, p.pos.z - h.z).normalized()
					if side.dot(out) < 0.3:
						to = Vector3(-side.z, 0, side.x) * signf(Vector3(-side.z, 0, side.x).dot(out) + 1e-3) + side * 0.3
					yaw = atan2(to.x, to.z)
					inp.move = Vector2(0, 0.7)
					inp.walk = true
				else:
					yaw = atan2(out.x, out.z)
					inp.grab = true
				b.lost += dt * 0.25
			else:
				lost = true
		_:
			lost = true
	if lost:
		b.lost += dt
	if b.lost > 4.0:
		var at: Vector3 = p.vine.g if p.mode == "vine" else p.pos
		if _unseen(at, cam):
			# back on a free vine of the route, out of sight
			for tries in 12:
				var k: int = list[_rng.randi_range(0, list.size() - 1)]
				if not _held(k, n) and _unseen(vines.ropes[k].anchor - Vector3(0, 12, 0), cam):
					_hang(n, k)
					break
	return [inp, yaw]


# ---------- swimmers ----------

func _in_river(n: Dictionary, x: float) -> void:
	var p: Player = n.p
	var z: float = Terrain.river_center(x) + n.brain.lane * Terrain.river_width(x) * 0.35
	p.mode = "water"
	p.pos = Vector3(x, Terrain.WATER_LEVEL - 0.4, z)
	p.vel = Vector3.ZERO
	p.wet = 1.0
	n.brain.lost = 0.0


func _swimmer(n: Dictionary, dt: float, cam: Camera3D) -> Array:
	var p: Player = n.p
	var b: Dictionary = n.brain
	var inp := _no_input()
	var yaw := p.yaw
	if p.mode == "water":
		b.lost = 0.0
		if b.rest > 0.0:
			b.rest -= dt
		else:
			if _rng.randf() < dt * 0.04:
				b.rest = _rng.randf_range(3.0, 7.0)
			# up and down seventy metres of river, in a lane of its own
			if p.pos.x > b.home + 70.0:
				b.dir = -1.0
			elif p.pos.x < b.home - 70.0:
				b.dir = 1.0
			var x: float = p.pos.x + b.dir * 8.0
			var z: float = Terrain.river_center(x) + b.lane * Terrain.river_width(x) * 0.35
			var to := Vector3(x - p.pos.x, 0, z - p.pos.z)
			yaw = atan2(to.x, to.z)
			inp.move = Vector2(0, 1)
			inp.run = _rng.randf() < 0.002 or b.get("fast", false)
	else:
		# washed up on a bank: walk back in, and if that fails put him back while unseen
		b.lost += dt
		var z := Terrain.river_center(p.pos.x)
		var to := Vector3(0, 0, z - p.pos.z)
		yaw = atan2(to.x, to.z)
		inp.move = Vector2(0, 1)
		if b.lost > 6.0 and _unseen(p.pos, cam):
			_in_river(n, b.home)
	return [inp, yaw]


# ---------- walkers ----------

func _walk_target(home: Vector2) -> Vector2:
	for tries in 16:
		var a := _rng.randf() * TAU
		var d := _rng.randf_range(4.0, 24.0)
		var t := home + Vector2(cos(a), sin(a)) * d
		var g := Terrain.height(t.x, t.y)
		if g > Terrain.WATER_LEVEL + 0.6 and not game.player.blocked(Vector3(t.x, g + 1.0, t.y), 0.6):
			return t
	return home


func _walker(n: Dictionary, dt: float) -> Array:
	var p: Player = n.p
	var b: Dictionary = n.brain
	var inp := _no_input()
	var yaw := p.yaw
	match p.mode:
		"ground":
			if b.idle > 0.0:
				b.idle -= dt
			else:
				var to: Vector2 = b.target - Vector2(p.pos.x, p.pos.z)
				if to.length() < 1.2:
					b.idle = _rng.randf_range(2.0, 7.0)
					b.target = _walk_target(b.home)
					b.jog = _rng.randf() < 0.2
				else:
					yaw = atan2(to.x, to.y)
					inp.move = Vector2(0, 1)
					inp.walk = not b.jog
					# a trunk in the way: after a while, somewhere else
					b.stuck += dt
					if b.stuck > 2.5:
						if p.pos.distance_to(b.last) < 0.8:
							b.target = _walk_target(b.home)
						b.stuck = 0.0
						b.last = p.pos
		"water":
			var to: Vector2 = b.home - Vector2(p.pos.x, p.pos.z)
			yaw = atan2(to.x, to.y)
			inp.move = Vector2(0, 1)
		"climb":
			inp.move = Vector2(0, -1)
	return [inp, yaw]
