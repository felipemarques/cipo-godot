extends SceneTree

## Game logic, headless (ported from the web tests):
##   a scripted player walks to a vine, climbs, and flies vine to vine (at least 3 in a row)
##   a tucked front flip lands clean, a back flip is recognised, over-rotating is a fall
##   a hard landing in shallow water splashes and never rolls; on dry ground it rolls
##   a tree house: climb the trunk onto the deck, walk off the edge and fall, climb back down through
##   the gap, and from the deck catch the first vine of a trail and follow it
##   the other people: swingers travel from vine to vine, swimmers stay in the river, walkers walk
##
##   godot --headless --path . -s tests/logic.gd

var game
var fails := 0


func _initialize() -> void:
	game = load("res://main.tscn").instantiate()
	root.add_child(game)


func _process(_dt: float) -> bool:
	if game == null or not game.ready_to_play:
		return false
	var g = game
	game = null
	g.driven = true
	_run(g)
	return false


func check(ok: bool, msg: String) -> void:
	print(("ok   " if ok else "FAIL ") + msg)
	if not ok:
		fails += 1


func inp(extra := {}) -> Dictionary:
	var d := {move = Vector2.ZERO, run = false, walk = false, jump = false, grab = false, climb = 0.0, look = Vector2.ZERO, zoom = 0.0}
	d.merge(extra, true)
	return d


func _run(g) -> void:
	var t0 := Time.get_ticks_msec()
	# the other people would share the vines with the bot: they get their own test at the end
	g.people.set_count(0)
	_play(g)
	g.spawn()
	_tricks(g)
	g.spawn()
	_water(g)
	g.spawn()
	_tree_house(g)
	g.spawn()
	_people(g)
	print("logic tests: %d ms, %d failed" % [Time.get_ticks_msec() - t0, fails])
	quit(1 if fails else 0)


func _aim(g, pt: Vector3) -> void:
	var d: Vector3 = pt - g.hunter.pelvis
	g.cam.yaw = atan2(d.x, d.z)


func _play(g) -> void:
	var p: Player = g.player
	var R: SwingRoute = g.route
	var dt := 1.0 / 60.0
	var log := []
	# lambdas capture locals by value, so the running state lives in a dictionary
	var s := {t = 0.0, last = p.mode}
	var frame := func(i: Dictionary) -> void:
		g.step(dt, i)
		s.t += dt
		if p.mode != s.last:
			log.append("%.2fs %s → %s%s" % [s.t, s.last, p.mode, (" (vine %d, r %.1f)" % [p.vine.idx, p.vine.r]) if p.mode == "vine" else ""])
			s.last = p.mode
	frame.call(inp())
	# 1. walk to the nearest vine and grab it
	var first: Dictionary = g.vines.nearest(p.hands(), 20.0)
	for i in 600:
		if p.mode == "vine":
			break
		var pts: PackedVector3Array = g.vines.ropes[first.vine].p
		_aim(g, pts[pts.size() - 3])
		var near: Dictionary = g.vines.nearest(p.hands(), 1.4)
		frame.call(inp({move = Vector2(0, 1), grab = not near.is_empty()}))
	check(p.mode == "vine", "walked to the first vine and grabbed it")
	# 2. climb
	for i in 60 * 8:
		if p.mode != "vine":
			break
		frame.call(inp({climb = 1.0}))
	print("   climbed to r = %.2f, pelvis at %.1f m" % [p.vine.get("r", -1.0), g.hunter.pelvis.y])
	# 3. vine to vine
	var chained := 0
	for n in 5:
		if p.mode != "vine":
			break
		var cur: int = p.vine.idx
		var next := (cur + 1) % R.count
		var na := R.anchors[next]
		var released := false
		for i in 60 * 25:
			if p.mode == "vine" and p.vine.idx != cur:
				break
			if p.mode != "vine" and p.mode != "air":
				break
			if p.mode == "vine":
				_aim(g, na)
				var F := Vector3(sin(g.cam.yaw), 0, cos(g.cam.yaw))
				var v: Vector3 = p.vine.v
				var fwd_v := v.dot(F)
				var go := false
				# let go on the forward upswing when the jump would carry the hands across the next liana
				if fwd_v > 0.0 and v.y > 0.0 and v.length() > 7.0:
					var pos: Vector3 = p.vine.g
					var vel := p.launch_velocity(F)
					var rope: Dictionary = g.vines.ropes[next]
					for k in 240:
						vel.y -= 9.81 / 60.0
						pos += vel / 60.0
						var d := Vector2(pos.x - rope.anchor.x, pos.z - rope.anchor.z).length()
						if d < 0.8 and pos.y < rope.anchor.y - 3.0 and pos.y > rope.anchor.y - rope.length:
							go = true
							break
				frame.call(inp({move = Vector2(0, 1.0 if fwd_v >= 0.0 else -1.0), jump = go}))
				if go:
					released = true
			else:
				frame.call(inp())
		if p.mode == "vine" and p.vine.idx != cur:
			chained += 1
		print("   swing %d: %s, now %s" % [n + 1, "released" if released else "never released", p.mode])
	print("   " + "\n   ".join(log))
	check(chained >= 3, "a player can chain vines (%d in a row, combo %d)" % [chained, p.combo])


func _tricks(g) -> void:
	var p: Player = g.player
	var tricks := []
	var frame := func(i := {}) -> void:
		g.step(1.0 / 60.0, inp(i))
		for e in g.event_log:
			if e is Dictionary and e.type == "trick":
				tricks.append(e)
		g.event_log.clear()
	var run := func(script: Callable) -> Array:
		tricks.clear()
		for i in 20:
			frame.call()
		script.call()
		for i in 120:
			if p.mode == "ground":
				break
			frame.call()
		for i in 40:
			frame.call()
		return tricks.duplicate()
	var show := func(t: Array) -> String:
		var s := []
		for e in t:
			s.append("%s / %s / %d" % [e.name, e.quality, e.points])
		return " | ".join(s)

	var t: Array = run.call(func():
		frame.call({jump = true})
		for i in 5:
			frame.call()
		frame.call({jump = true, run = true})
		for i in 32:
			frame.call({run = true}))
	print("   " + show.call(t))
	check(t.size() == 1 and t[0].name.contains("Mortal para frente") and t[0].quality == "Pouso perfeito", "tucked front flip from the ground lands clean")

	t = run.call(func():
		frame.call({jump = true})
		for i in 5:
			frame.call()
		frame.call({jump = true, run = true, move = Vector2(0, -1)})
		for i in 32:
			frame.call({run = true, move = Vector2(0, -1)}))
	print("   " + show.call(t))
	check(t.size() == 1 and t[0].name.contains("de costas"), "back flip is recognised")

	t = run.call(func():
		frame.call({jump = true})
		for i in 5:
			frame.call()
		frame.call({jump = true, run = true})
		for i in 120:
			if p.mode != "air":
				break
			frame.call({run = true}))
	print("   %s, land_t %.2f" % [show.call(t), p.land_t])
	check((t.size() == 1 and t[0].points == 0) or p.land_t > 0.5, "over-rotating into the ground is a fall")


func _water(g) -> void:
	var p: Player = g.player
	var wet = null
	var dry = null
	var x := -150.0
	while x < 150.0 and (wet == null or dry == null):
		var c := Terrain.river_center(x)
		var w := Terrain.river_width(x)
		var d := 0.0
		while d < w * 3.0:
			var z := c + d
			var depth := Terrain.WATER_LEVEL - Terrain.height(x, z)
			if wet == null and depth > 0.3 and depth < 0.8:
				wet = Vector2(x, z)
			if dry == null and depth < -1.5 and not p.blocked(Vector3(x, 1, z), 1.0):
				dry = Vector2(x, z)
			d += 0.5
		x += 1.0
	var drop := func(at: Vector2) -> Dictionary:
		p.mode = "air"
		p.air_kind = "jump"
		p.air = 1.0
		p._reset_trick()
		p.yaw = 0.0
		p.pos = Vector3(at.x, maxf(Terrain.height(at.x, at.y), Terrain.WATER_LEVEL) + 0.95 + 6.0, at.y)
		p.vel = Vector3(0, -12, 6)
		p.body_up = Vector3.UP
		var rolled := false
		var splashed := false
		for i in 90:
			g.step(1.0 / 60.0, inp({move = Vector2(0, 1), run = true}))
			if p.roll_t > 0.0:
				rolled = true
			for e in g.event_log:
				if e is Dictionary and e.type == "splash":
					splashed = true
			g.event_log.clear()
		return {rolled = rolled, splashed = splashed, mode = p.mode}
	var w: Dictionary = drop.call(wet)
	var d2: Dictionary = drop.call(dry)
	print("   shallow water: %s | dry ground: %s" % [w, d2])
	check(not w.rolled and w.splashed, "a hard landing in shallow water splashes and does not roll")
	check(d2.rolled and not d2.splashed, "the same landing on dry ground rolls")


func _tree_house(g) -> void:
	var p: Player = g.player
	var R: SwingRoute = g.route
	var h: Dictionary = R.houses[0]
	var frame := func(i := {}) -> void:
		g.step(1.0 / 60.0, inp(i))
	var face := func(pt: Vector3) -> void:
		var d: Vector3 = pt - p.pos
		g.cam.yaw = atan2(d.x, d.z)
	# stand by the trunk, facing it, and take hold
	var out := Vector3(1, 0, 0)
	p.mode = "ground"
	p.pos = Vector3(h.x, 0, h.z) + out * 1.9
	p.pos.y = Terrain.height(p.pos.x, p.pos.z) + Player.FEET
	p.speed = 0.0
	face.call(Vector3(h.x, p.pos.y, h.z))
	frame.call({grab = true})
	check(p.mode == "climb", "E by a tree house trunk starts climbing (%s)" % p.mode)
	var t := 0.0
	while p.mode == "climb" and t < 20.0:
		frame.call({move = Vector2(0, 1)})
		t += 1.0 / 60.0
	check(p.on_deck() == 0, "climbing up comes out through the gap onto the deck (%.1f s, feet at %.1f, deck %.1f)" % [t, p.pos.y - Player.FEET, h.deck])
	# walk around on the deck without falling through the gap
	for k in 90:
		face.call(p.pos + Vector3(-(p.pos.z - h.z), 0, p.pos.x - h.x))
		frame.call({move = Vector2(0, 0.5), walk = true})
	check(p.on_deck() == 0 and p.mode == "ground", "walking round the deck stays on it")
	# back down through the gap
	face.call(Vector3(h.x, p.pos.y, h.z))
	frame.call({grab = true})
	check(p.mode == "climb", "E by the gap on the deck climbs down")
	t = 0.0
	while p.mode == "climb" and t < 20.0:
		frame.call({move = Vector2(0, -1)})
		t += 1.0 / 60.0
	check(p.mode == "ground" and p.pos.y - Player.FEET < h.ground + 0.5, "climbing down reaches the floor (%.1f s)" % t)
	# up again, then walk off the edge on the side with no vine
	p.pos = Vector3(h.x, 0, h.z) + out * 1.9
	p.pos.y = Terrain.height(p.pos.x, p.pos.z) + Player.FEET
	face.call(Vector3(h.x, p.pos.y, h.z))
	frame.call({grab = true})
	while p.mode == "climb":
		frame.call({move = Vector2(0, 1)})
	var trail: Array = R.trails[0]
	var first: int = trail[0]
	var away := -(R.anchors[first] - Vector3(h.x, R.anchors[first].y, h.z)).normalized()
	var fell := false
	for k in 240:
		face.call(p.pos + away)
		frame.call({move = Vector2(0, 1)})
		if p.mode == "air":
			fell = true
		if fell and p.mode == "ground":
			break
	check(fell and p.mode == "ground" and p.pos.y - Player.FEET < h.ground + 1.5, "walking off the edge falls to the floor")
	# from the deck, catch the trail's first vine and follow the trail
	p.pos = Vector3(h.x, h.deck + Player.FEET, h.z) + (R.anchors[first] - Vector3(h.x, R.anchors[first].y, h.z)).normalized() * (SwingRoute.DECK_R - 0.3)
	p.mode = "ground"
	p.speed = 0.0
	face.call(R.anchors[first])
	for k in 5:
		frame.call()
	print("   at the edge: hands %s, rope %s away, feet %.2f deck %.2f" % [p.hands(), g.vines.distance_to(first, p.hands()), p.pos.y - Player.FEET, h.deck])
	frame.call({grab = true})
	check(p.mode == "vine" and p.vine.idx == first, "at the edge of the deck, E catches the trail's first vine")
	var chained := 0
	for n in range(1, 4):
		var next: int = trail[n]
		var cur: int = trail[n - 1]
		for i in 60 * 25:
			if p.mode == "vine" and p.vine.idx != cur:
				break
			if p.mode != "vine" and p.mode != "air":
				break
			if p.mode == "vine":
				var na: Vector3 = R.anchors[next]
				var d: Vector3 = na - g.hunter.pelvis
				g.cam.yaw = atan2(d.x, d.z)
				var F := Vector3(sin(g.cam.yaw), 0, cos(g.cam.yaw))
				var v: Vector3 = p.vine.v
				var go := false
				if v.dot(F) > 0.0 and v.y > 0.0 and v.length() > 7.0:
					var pos: Vector3 = p.vine.g
					var vel := p.launch_velocity(F)
					var rope: Dictionary = g.vines.ropes[next]
					for k in 240:
						vel.y -= 9.81 / 60.0
						pos += vel / 60.0
						if Vector2(pos.x - rope.anchor.x, pos.z - rope.anchor.z).length() < 0.8 and pos.y < rope.anchor.y - 3.0 and pos.y > rope.anchor.y - rope.length:
							go = true
							break
				frame.call({move = Vector2(0, 1.0 if v.dot(F) >= 0.0 else -1.0), jump = go, climb = 1.0 if p.vine.r > 12.0 else 0.0})
			else:
				frame.call()
		if p.mode == "vine" and p.vine.idx == next:
			chained += 1
		else:
			break
	check(chained >= 2, "the trail's vines can be followed (%d of 3)" % chained)


func _people(g) -> void:
	var P: People = g.people
	P.always_active = true
	P.set_count(2)
	var start := []
	for n in P.npcs:
		start.append({vine = n.p.vine.get("idx", -1), pos = n.p.pos, vines = 0, water = 0, frames = 0, lost = 0})
	var cam: Camera3D = g.camera
	g.vines.prof = {us = 0, active = 0, frames = 0}
	for f in 60 * 45:
		g.step(1.0 / 60.0, inp())
		for i in P.npcs.size():
			var n: Dictionary = P.npcs[i]
			var s: Dictionary = start[i]
			s.frames += 1
			if n.p.mode == "vine" and n.p.vine.idx != s.vine:
				s.vines += 1
				s.vine = n.p.vine.idx
			if n.p.mode == "water":
				s.water += 1
	var swung := 0
	var swam := 1.0
	var walked := 0.0
	var lines := []
	for i in P.npcs.size():
		var n: Dictionary = P.npcs[i]
		var s: Dictionary = start[i]
		match n.kind:
			"swing":
				swung += s.vines
				lines.append("swinger: %d vines" % s.vines)
			"swim":
				swam = minf(swam, float(s.water) / s.frames)
				lines.append("swimmer: %d%% of the time in the water, %.0f m away" % [100.0 * s.water / s.frames, n.p.pos.distance_to(s.pos)])
			_:
				walked += n.p.pos.distance_to(s.pos)
				lines.append("walker: %.0f m from the start, %s" % [n.p.pos.distance_to(s.pos), n.p.mode])
	print("   " + "\n   ".join(lines))
	var pf: Dictionary = P.prof
	var fr := 60.0 * 45.0
	var vp: Dictionary = g.vines.prof
	print("   vines: %.2f ms per frame, %.1f ropes awake on average" % [vp.us / 1000.0 / vp.frames, float(vp.active) / vp.frames])
	print("   per frame, all %d people: think %.2f ms, move %.2f ms, pose %.2f ms" % [P.npcs.size(), pf.think / fr / 1000.0, pf.move / fr / 1000.0, pf.pose / fr / 1000.0])
	check(swung >= 6, "the swingers travel from vine to vine (%d catches in 45 s)" % swung)
	check(swam > 0.9, "the swimmers stay in the river")
	check(walked > 15.0, "the walkers walk about (%.0f m)" % walked)
	P.always_active = false
