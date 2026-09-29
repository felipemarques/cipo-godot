@tool
class_name Rng
extends RefCounted

## Deterministic PRNG (mulberry32, as in the web version) so the forest is the same on every load.

var _s := 0


func _init(seed_value: int) -> void:
	_s = seed_value & 0xFFFFFFFF


static func _imul(a: int, b: int) -> int:
	a &= 0xFFFFFFFF
	b &= 0xFFFFFFFF
	return ((a & 0xFFFF) * b + ((((a >> 16) * b) & 0xFFFF) << 16)) & 0xFFFFFFFF


func next() -> float:
	_s = (_s + 0x6d2b79f5) & 0xFFFFFFFF
	var t := _s
	t = _imul(t ^ (t >> 15), t | 1)
	t = (t ^ ((t + _imul(t ^ (t >> 7), t | 61)) & 0xFFFFFFFF)) & 0xFFFFFFFF
	return float((t ^ (t >> 14)) & 0xFFFFFFFF) / 4294967296.0


func range_f(a: float, b: float) -> float:
	return a + (b - a) * next()


func pick(arr: Array):
	return arr[int(next() * arr.size())]
