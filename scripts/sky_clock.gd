@tool
class_name SkyClock
extends DirectionalLight3D

## The sun, placed by the hour of the day: from 06:12 to 17:48 it rises in the east, arcs to about 60°
## and sets in the west; its light reddens through the air mass near the horizon. Change the hour in
## the Inspector to see the forest at another time (the in-game menu sets it while playing).

signal time_changed

@export_range(6.2, 17.8, 0.05, "suffix:h") var hour := 7.6:
	set(v):
		hour = clampf(v, 6.2, 17.8)
		_apply()
## the sun's light at its highest
@export_range(0.0, 8.0, 0.1) var energy_at_noon := 2.6:
	set(v):
		energy_at_noon = v
		_apply()

## sunlight at the ground, before the light's energy (for the water shader)
var transmittance := Vector3.ONE


func _ready() -> void:
	_apply()


static func direction_at(h: float) -> Vector3:
	var day := (h - 6.0) / 12.0 # 0 sunrise, 1 sunset
	var el := maxf(-0.05, sin(PI * day)) * deg_to_rad(62.0) + 0.02
	var az := PI * day
	var c := cos(el)
	return Vector3(cos(az) * c, sin(el), -sin(az) * c * 0.75 - 0.25 * c).normalized()


func direction() -> Vector3:
	return direction_at(hour)


func _apply() -> void:
	var d := direction()
	if is_inside_tree():
		look_at_from_position(Vector3.ZERO, -d, Vector3.UP if absf(d.y) < 0.99 else Vector3.BACK)
	else:
		transform = Transform3D(Basis.looking_at(-d, Vector3.UP if absf(d.y) < 0.99 else Vector3.BACK), Vector3.ZERO)
	# sunlight through the air: red passes, blue scatters away at low sun
	var air_mass := 1.0 / maxf(d.y + 0.15 * pow(maxf(0.0, 1.0 - d.y), 6.0), 0.03)
	var tau := Vector3(0.022, 0.05, 0.12) + Vector3.ONE * 0.03
	transmittance = Vector3(exp(-tau.x * air_mass), exp(-tau.y * air_mass), exp(-tau.z * air_mass))
	light_color = Color(transmittance.x, transmittance.y, transmittance.z)
	var t := clampf((d.y + 0.02) / 0.14, 0.0, 1.0)
	light_energy = energy_at_noon * t * t * (3.0 - 2.0 * t)
	time_changed.emit()
