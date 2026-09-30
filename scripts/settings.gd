class_name Settings
extends RefCounted

## Everything the player can tune, with quality presets, saved in user://settings.cfg.

const PATH := "user://settings.cfg"

## the quality keys a preset sets
const PRESETS := {
	baixa = {scale = 0.6, dynamic = true, aa = "off", shadows = 1, ssao = false, volumetric = false, glow = false,
		water = 0, forest = 0.5, plants = 0.35, leaf_dist = 70.0, detail = 0, occlusion = false, textures = 0},
	media = {scale = 0.8, dynamic = true, aa = "msaa2", shadows = 2, ssao = false, volumetric = false, glow = true,
		water = 1, forest = 0.75, plants = 0.6, leaf_dist = 95.0, detail = 1, occlusion = false, textures = 0},
	alta = {scale = 1.0, dynamic = true, aa = "msaa2", shadows = 2, ssao = true, volumetric = true, glow = true,
		water = 2, forest = 1.0, plants = 1.0, leaf_dist = 120.0, detail = 2, occlusion = true, textures = 1},
	ultra = {scale = 1.0, dynamic = false, aa = "msaa4", shadows = 3, ssao = true, volumetric = true, glow = true,
		water = 3, forest = 1.0, plants = 1.0, leaf_dist = 150.0, detail = 3, occlusion = true, textures = 1},
}
const PRESET_NAMES := {baixa = "Baixa", media = "Média", alta = "Alta", ultra = "Ultra"}

const DEFAULTS := {
	# game
	sound = true, volume = 0.8, vine_glow = true, vine_markers = true, npcs = 2, sensitivity = 1.0, invert_y = false, slow = false, fullscreen = false, hud = true,
	# light
	hour = 7.6, brightness = 0.0, auto_exposure = true, fog = 1.0, sunrays = 1.0, saturation = 1.0, contrast = 1.0, wind = 1.0,
	# quality
	preset = "alta", fps_limit = 0, vsync = true,
}
const LIGHT_KEYS := ["hour", "brightness", "auto_exposure", "fog", "sunrays", "saturation", "contrast", "wind"]

## the shadow levels: [mode, distance, atlas size, soft filter]
const SHADOWS := [
	[],
	[DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS, 50.0, 1024, 0],
	[DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS, 100.0, 2048, 1],
	[DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS, 150.0, 4096, 2],
]
const WATER_STEPS := [12, 18, 24, 32]
## how many pixels a simplification may shift before Godot swaps in the next level of detail
const LOD_PIXELS := [4.0, 2.0, 1.0, 0.5]

var values := {}
var mobile := false
var basic := false # the Mobile or Compatibility (web) renderer: no SSAO, no volumetric fog
var persist := true # tests run on the defaults and leave the saved settings alone


## `light`: a phone or a browser — a lighter preset and fewer people by default
func _init(light: bool, basic_renderer := false) -> void:
	mobile = light
	basic = basic_renderer
	values = DEFAULTS.duplicate()
	var preset := "media" if mobile else "alta"
	values.preset = preset
	values.merge(PRESETS[preset], true)
	if mobile:
		values.npcs = 1
	if basic:
		values.ssao = false
		values.volumetric = false


func get_value(key: String):
	return values[key]


func set_value(key: String, v) -> void:
	values[key] = v
	# touching a quality option by hand leaves the preset
	if PRESETS.alta.has(key):
		values.preset = _matching_preset()


func apply_preset(name: String) -> void:
	values.merge(PRESETS[name], true)
	if basic:
		values.ssao = false
		values.volumetric = false
	values.preset = name


func _matching_preset() -> String:
	for name in PRESETS:
		var same := true
		for k in PRESETS[name]:
			var want = PRESETS[name][k]
			if basic and (k == "ssao" or k == "volumetric"):
				want = false
			if values[k] != want:
				same = false
				break
		if same:
			return name
	return "personalizada"


func reset_light() -> void:
	for k in LIGHT_KEYS:
		values[k] = DEFAULTS[k]


func load_file() -> void:
	var cfg := ConfigFile.new()
	if cfg.load(PATH) != OK:
		return
	for k in values:
		if cfg.has_section_key("settings", k):
			var v = cfg.get_value("settings", k)
			if typeof(v) == typeof(values[k]) or (typeof(v) in [TYPE_INT, TYPE_FLOAT] and typeof(values[k]) in [TYPE_INT, TYPE_FLOAT]):
				values[k] = v


func save_file() -> void:
	if not persist:
		return
	var cfg := ConfigFile.new()
	for k in values:
		cfg.set_value("settings", k, values[k])
	cfg.save(PATH)
