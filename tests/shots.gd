extends Node

## Renders the game in a few set-ups and saves screenshots (needs a GPU, not headless):
##   godot --path . tests/shots.tscn -- [out_dir] [--mobile]
## Also prints the frame time of each shot.

var game
var out := "user://shots"


func _ready() -> void:
	# stay out of the way of whoever is using the computer: no focus, off the screen
	DisplayServer.window_set_flag(DisplayServer.WINDOW_FLAG_NO_FOCUS, true)
	DisplayServer.window_set_position(Vector2i(DisplayServer.screen_get_size().x + 200, 0))
	for a in OS.get_cmdline_user_args():
		if not a.begins_with("--"):
			out = a
	DirAccess.make_dir_recursive_absolute(out)
	game = load("res://main.tscn").instantiate()
	add_child(game)
	while not game.ready_to_play:
		await get_tree().process_frame
	for k in 30:
		await get_tree().process_frame
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(out.path_join("00-start.png"))
	game.driven = true
	game.playing = true
	game.hud.start.hide()
	await _shots()
	get_tree().quit()


func inp(extra := {}) -> Dictionary:
	var d := {move = Vector2.ZERO, run = false, walk = false, jump = false, grab = false, climb = 0.0, look = Vector2.ZERO, zoom = 0.0}
	d.merge(extra, true)
	return d


func frames(n: int, i := {}) -> void:
	for k in n:
		game.step(1.0 / 60.0, inp(i))
		await get_tree().process_frame


func shot(name: String) -> void:
	# let auto exposure and the temporal effects settle on a still frame
	var t0 := Time.get_ticks_usec()
	for k in 30:
		game.step(1.0 / 60.0, inp())
		await get_tree().process_frame
	var ms := (Time.get_ticks_usec() - t0) / 30000.0
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	img.save_png(out.path_join(name + ".png"))
	print("shot %s: %.1f ms/frame (%d fps)" % [name, ms, Engine.get_frames_per_second()])


func _aim(pt: Vector3) -> void:
	var d: Vector3 = pt - game.hunter.pelvis
	game.cam.yaw = atan2(d.x, d.z)


func _shots() -> void:
	var p: Player = game.player
	# settle exposure
	await frames(90)
	if "--menu" in OS.get_cmdline_user_args():
		game.open_menu()
		for t in game.menu.tabs.get_tab_count():
			game.menu.tabs.current_tab = t
			await frames(20)
			await RenderingServer.frame_post_draw
			get_viewport().get_texture().get_image().save_png(out.path_join("menu-%d.png" % t))
		# presets: how each one looks and runs from the same spot
		game.menu.close()
		for preset in Settings.PRESETS:
			game.settings.apply_preset(preset)
			game.apply_settings()
			await shot("preset-" + preset)
		game.settings.values.auto_exposure = false
		game.apply_settings()
		await shot("exposure-fixed")
		game.settings.values.brightness = 1.0
		game.apply_settings()
		await shot("exposure-fixed-plus1")
		return
	if "--start-people" in OS.get_cmdline_user_args():
		# the opening seconds from where the hunter starts, looking back along the ring
		var back: Vector3 = game.route.anchors[posmod(game.player_vine - 1, game.route.count)]
		for k in 60 * 12:
			game.step(1.0 / 60.0, inp())
			var d: Vector3 = back - p.pos
			game.cam.yaw = atan2(d.x, d.z)
			game.cam.pitch = -0.25
			await get_tree().process_frame
			if k % 120 == 119:
				get_viewport().get_texture().get_image().save_png(out.path_join("s%02d.png" % (k / 120)))
		return
	if "--people" in OS.get_cmdline_user_args():
		var P: People = game.people
		P.always_active = true
		await frames(240)
		var shotn := 0
		for kind in ["swing", "swing", "swim", "walk", "walk"]:
			var picks := P.npcs.filter(func(n): return n.kind == kind)
			var n: Dictionary = picks[mini(shotn % 2, picks.size() - 1)] if kind != "swim" else picks[0]
			for k in 40:
				game.step(1.0 / 60.0, inp())
				var np: Player = n.p
				var at: Vector3 = (np.vine.g - Vector3(0, 1.0, 0)) if np.mode == "vine" else np.pos
				var dirv := Vector3(np.vel.x, 0, np.vel.z) if np.mode != "vine" else Vector3(np.vine.v.x, 0, np.vine.v.z)
				if dirv.length() < 0.3:
					dirv = Vector3(sin(np.yaw), 0, cos(np.yaw))
				var side := dirv.normalized().cross(Vector3.UP)
				var eye := at + side * (9.0 if kind == "swing" else 5.0) - dirv.normalized() * 2.0 + Vector3(0, 1.2 if kind != "swim" else 1.6, 0)
				eye.y = maxf(eye.y, maxf(Terrain.height(eye.x, eye.z), Terrain.WATER_LEVEL) + 0.8)
				game.camera.look_at_from_position(eye, at + Vector3(0, 0.3, 0), Vector3.UP)
				await get_tree().process_frame
			get_viewport().get_texture().get_image().save_png(out.path_join("p%d-%s.png" % [shotn, kind]))
			shotn += 1
		return
	if "--houses" in OS.get_cmdline_user_args():
		var R: SwingRoute = game.route
		var h: Dictionary = R.houses[0]
		var first: int = R.trails[0][0]
		var to_vine := (R.anchors[first] - Vector3(h.x, R.anchors[first].y, h.z)).normalized()
		# from the forest floor, some way off, looking at the house
		p.mode = "ground"
		p.pos = Vector3(h.x, 0, h.z) - to_vine * 14.0
		p.pos.y = Terrain.height(p.pos.x, p.pos.z) + Player.FEET
		game.cam.yaw = atan2(to_vine.x, to_vine.z)
		game.cam.pitch = -0.35
		game.cam.dist = 6.0
		await shot("h1-from-below")
		# at the trunk, then climbing
		p.pos = Vector3(h.x, 0, h.z) - to_vine * 1.9
		p.pos.y = Terrain.height(p.pos.x, p.pos.z) + Player.FEET
		game.cam.pitch = 0.1
		game.cam.dist = 3.7
		await frames(20)
		get_viewport().get_texture().get_image().save_png(out.path_join("h2-at-trunk.png"))
		game.step(1.0 / 60.0, inp({grab = true}))
		for k in 300:
			game.step(1.0 / 60.0, inp({move = Vector2(0, 1)}))
			await get_tree().process_frame
		get_viewport().get_texture().get_image().save_png(out.path_join("h3-climbing.png"))
		while p.mode == "climb":
			game.step(1.0 / 60.0, inp({move = Vector2(0, 1), run = true}))
			await get_tree().process_frame
		# on the deck, looking out towards the trail's first vine
		p.pos = Vector3(h.x, h.deck + Player.FEET, h.z) + to_vine * 3.4
		game.cam.yaw = atan2(to_vine.x, to_vine.z)
		game.cam.pitch = 0.15
		await shot("h4-deck")
		game.cam.yaw += PI * 0.75
		game.cam.pitch = 0.3
		game.cam.dist = 7.0
		await shot("h5-deck-around")
		# out on the vine, looking back at the house
		p.pos = Vector3(h.x, h.deck + Player.FEET, h.z) + to_vine * (SwingRoute.DECK_R - 0.3)
		game.cam.yaw = atan2(to_vine.x, to_vine.z)
		game.cam.dist = 3.7
		await frames(5)
		game.step(1.0 / 60.0, inp({grab = true}))
		for k in 150:
			game.step(1.0 / 60.0, inp({move = Vector2(0, 1)}))
			await get_tree().process_frame
		game.cam.yaw += PI
		game.cam.pitch = 0.2
		await frames(40)
		get_viewport().get_texture().get_image().save_png(out.path_join("h6-from-vine.png"))
		return
	if "--vines" in OS.get_cmdline_user_args():
		# back off from the first vine to see it among the trees
		game.cam.yaw = p.yaw
		p.pos -= Vector3(sin(p.yaw), 0, cos(p.yaw)) * 9.0
		p.pos.y = Terrain.height(p.pos.x, p.pos.z) + 0.95
		await shot("v1-looking")
		var first: Dictionary = game.vines.nearest(p.hands(), 25.0)
		for k in 400:
			if not game.vines.nearest(p.hands(), 1.6).is_empty():
				break
			var pts: PackedVector3Array = game.vines.ropes[first.vine].p
			_aim(pts[pts.size() - 3])
			game.step(1.0 / 60.0, inp({move = Vector2(0, 1), walk = true}))
			await get_tree().process_frame
		await frames(10)
		get_viewport().get_texture().get_image().save_png(out.path_join("v2-reach.png"))
		game.step(1.0 / 60.0, inp({grab = true}))
		for k in 200:
			game.step(1.0 / 60.0, inp({climb = 1.0}))
			await get_tree().process_frame
		var na: Vector3 = game.route.anchors[(p.vine.idx + 1) % game.route.count]
		for k in 60 * 6:
			_aim(na)
			var F := Vector3(sin(game.cam.yaw), 0, cos(game.cam.yaw))
			game.step(1.0 / 60.0, inp({move = Vector2(0, 1.0 if p.vine.v.dot(F) >= 0.0 else -1.0)}))
			await get_tree().process_frame
		get_viewport().get_texture().get_image().save_png(out.path_join("v3-swing.png"))
		game.step(1.0 / 60.0, inp({jump = true, move = Vector2(0, 1)}))
		await frames(25)
		get_viewport().get_texture().get_image().save_png(out.path_join("v4-air.png"))
		# the phone's interface scale
		get_tree().root.content_scale_factor = 2.0
		game.guide.touch = true
		game.spawn()
		await frames(40)
		get_viewport().get_texture().get_image().save_png(out.path_join("v5-scaled.png"))
		return
	if "--look" in OS.get_cmdline_user_args():
		# the same few views under each renderer, to compare the looks (--rendering-method ...)
		game.people.set_count(0)
		await shot("look-1-spawn")
		game.cam.pitch = 0.9
		await shot("look-2-canopy")
		var to_sun: Vector3 = game.sun.global_transform.basis.z
		game.cam.yaw = atan2(to_sun.x, to_sun.z)
		game.cam.pitch = 0.12
		await shot("look-5-sunward")
		var lx := 30.0
		var lz := Terrain.river_center(lx) + Terrain.river_width(lx) * 0.9
		p.mode = "ground"
		p.pos = Vector3(lx, Terrain.height(lx, lz) + 0.95, lz)
		p.speed = 0.0
		game.cam.yaw = PI
		game.cam.pitch = 0.08
		game.cam.dist = 5.0
		await shot("look-3-river")
		var la: Vector3 = game.route.anchors[3]
		game.pov = false
		game.cam.pitch = 0.5
		game.cam.dist = 16.0
		p.pos = Vector3(la.x, Terrain.height(la.x, la.z) + 0.95, la.z)
		await shot("look-4-high")
		return
	if "--water-debug" in OS.get_cmdline_user_args():
		var x := 30.0
		p.mode = "water"
		p.pos = Vector3(x, Terrain.WATER_LEVEL - 0.4, Terrain.river_center(x))
		game.cam.yaw = 0.3
		game.cam.pitch = 0.12
		await frames(60)
		for d in 4:
			game.water_mat.set_shader_parameter("debug", d)
			await shot("water-debug-%d" % d)
		return
	game.people.set_count(0) # the others would get in the way of the scripted run
	await shot("01-spawn")
	# the camera swings round to the side for a look at the body
	game.cam.yaw += 1.3
	game.cam.pitch = 0.05
	await shot("02-standing-side")
	# run towards the vine
	game.cam.yaw = p.yaw
	for k in 45:
		game.step(1.0 / 60.0, inp({move = Vector2(0, 1), run = true}))
		await get_tree().process_frame
	var img := get_viewport().get_texture().get_image()
	img.save_png(out.path_join("03-running.png"))
	# grab and climb
	var first: Dictionary = game.vines.nearest(p.hands(), 25.0)
	for k in 400:
		if p.mode == "vine":
			break
		var pts: PackedVector3Array = game.vines.ropes[first.vine].p
		_aim(pts[pts.size() - 3])
		game.step(1.0 / 60.0, inp({move = Vector2(0, 1), grab = not game.vines.nearest(p.hands(), 1.4).is_empty()}))
		await get_tree().process_frame
	for k in 240:
		if p.mode != "vine":
			break
		game.step(1.0 / 60.0, inp({climb = 1.0}))
		await get_tree().process_frame
	# pump
	var cur: int = p.vine.idx if p.mode == "vine" else 0
	var na: Vector3 = game.route.anchors[(cur + 1) % game.route.count]
	for k in 60 * 8:
		if p.mode != "vine":
			break
		_aim(na)
		var F := Vector3(sin(game.cam.yaw), 0, cos(game.cam.yaw))
		game.step(1.0 / 60.0, inp({move = Vector2(0, 1.0 if p.vine.v.dot(F) >= 0.0 else -1.0)}))
		await get_tree().process_frame
		if k == 60 * 6:
			get_viewport().get_texture().get_image().save_png(out.path_join("04-swinging.png"))
	# release and flip
	game.step(1.0 / 60.0, inp({jump = true, move = Vector2(0, 1)}))
	for k in 14:
		game.step(1.0 / 60.0, inp())
		await get_tree().process_frame
	game.step(1.0 / 60.0, inp({jump = true, run = true}))
	for k in 16:
		game.step(1.0 / 60.0, inp({run = true}))
		await get_tree().process_frame
	get_viewport().get_texture().get_image().save_png(out.path_join("05-flip.png"))
	for k in 240:
		if p.mode == "ground" or p.mode == "water" or p.mode == "vine":
			break
		game.step(1.0 / 60.0, inp())
		await get_tree().process_frame
	await frames(20)
	get_viewport().get_texture().get_image().save_png(out.path_join("06-after-flight-%s.png" % p.mode))
	# into the river: put him in and swim
	var x := 30.0
	var z := Terrain.river_center(x)
	p.mode = "water"
	p.pos = Vector3(x, Terrain.WATER_LEVEL - 0.4, z)
	p.vel = Vector3.ZERO
	game.cam.yaw = 0.3
	game.cam.pitch = 0.12
	for k in 90:
		game.step(1.0 / 60.0, inp({move = Vector2(0, 1)}))
		await get_tree().process_frame
	await shot("07-swimming")
	# the river from the bank
	var bz := z + Terrain.river_width(x) * 0.9
	p.mode = "ground"
	p.pos = Vector3(x, Terrain.height(x, bz) + 0.95, bz)
	p.speed = 0.0
	game.cam.yaw = PI
	game.cam.pitch = 0.08
	game.cam.dist = 5.0
	await shot("08-river-bank")
	# high over the forest: the canopy and the far forest
	var a: Vector3 = game.route.anchors[3]
	p.mode = "ground"
	game.pov = false
	game.cam.pitch = 0.5
	game.cam.dist = 16.0
	p.pos = Vector3(a.x, Terrain.height(a.x, a.z) + 0.95, a.z)
	await shot("09-high")
