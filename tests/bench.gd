extends Node

## Where the frame time goes: renders one view under a few render profiles.
##   godot --path . tests/bench.tscn [-- --mobile]

var game


func _ready() -> void:
	# stay out of the way of whoever is using the computer: no focus, off the screen
	DisplayServer.window_set_flag(DisplayServer.WINDOW_FLAG_NO_FOCUS, true)
	DisplayServer.window_set_position(Vector2i(DisplayServer.screen_get_size().x + 200, 0))
	game = load("res://main.tscn").instantiate()
	add_child(game)
	while not game.ready_to_play:
		await get_tree().process_frame
	game.driven = true
	game.playing = true
	game.hud.start.hide()
	var vp := get_viewport()
	RenderingServer.viewport_set_measure_render_time(vp.get_viewport_rid(), true)
	var env: Environment = game.env
	var sun: DirectionalLight3D = game.sun
	var forest: Node3D = game.world.generated.get_node("Forest")
	# each case switches one thing off, measured against everything on
	var only := func(kind: String, shadows_only := false):
		for n in forest.get_children():
			if n is GeometryInstance3D:
				var mesh: Mesh = n.multimesh.mesh if n is MultiMeshInstance3D else n.mesh
				var mat = mesh.surface_get_material(0) if mesh and mesh.get_surface_count() > 0 else null
				var shadow_proxy: bool = n.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY
				n.visible = not (mat == game.mats.get(kind) and shadow_proxy == shadows_only)
	var all_on := func():
		only.call("")
		env.glow_enabled = true
		env.volumetric_fog_enabled = true
		env.ssao_enabled = true
		sun.shadow_enabled = true
		game.world.generated.get_node("River").visible = true
		game.world.generated.get_node("Terrain").visible = true
		vp.use_occlusion_culling = true
		vp.mesh_lod_threshold = 1.0
	var cases := [
		["everything", func(): all_on.call()],
		["half resolution", func():
			vp.scaling_3d_scale = 0.5],
		["back to full", func():
			vp.scaling_3d_scale = 1.0],
		["- occlusion culling", func(): vp.use_occlusion_culling = false],
		["- LOD (full detail)", func(): vp.mesh_lod_threshold = 0.0],
		["- glow", func(): env.glow_enabled = false],
		["- volumetric fog", func(): env.volumetric_fog_enabled = false],
		["- ssao", func(): env.ssao_enabled = false],
		["- shadows", func(): sun.shadow_enabled = false],
		["- bark", func(): only.call("bark")],
		["- near leaves", func(): only.call("leaves")],
		["- far leaves", func(): only.call("far")],
		["- shadow proxies", func(): only.call("far", true)],
		["- plants", func(): only.call("under")],
		["- river", func(): game.world.generated.get_node("River").visible = false],
		["- terrain", func(): game.world.generated.get_node("Terrain").visible = false],
	]
	for c in cases:
		all_on.call()
		c[1].call()
		var gpu := 0.0
		for k in 20:
			game.step(1.0 / 60.0, game._no_input())
			await get_tree().process_frame
		var n := 90
		for k in n:
			game.step(1.0 / 60.0, game._no_input())
			await RenderingServer.frame_post_draw
			gpu += RenderingServer.viewport_get_measured_render_time_gpu(vp.get_viewport_rid())
		print("%-26s gpu %5.1f ms  draws %d  prims %.2f M" % [c[0], gpu / n, RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME), RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_PRIMITIVES_IN_FRAME) / 1e6])
	get_tree().quit()
