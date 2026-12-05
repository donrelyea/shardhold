class_name SimRng
extends RefCounted

## xorshift32. The only random source the simulation is allowed to use.
var state: int = 0

func _init(seed_value: int) -> void:
	state = seed_value & 0xFFFFFFFF
	if state == 0:
		state = 0x6D2B79F5
	next_u32()


func next_u32() -> int:
	var x: int = state
	x = (x ^ ((x << 13) & 0xFFFFFFFF)) & 0xFFFFFFFF
	x = (x ^ (x >> 17)) & 0xFFFFFFFF
	x = (x ^ ((x << 5) & 0xFFFFFFFF)) & 0xFFFFFFFF
	state = x
	return state


func below(n: int) -> int:
	if n <= 1:
		return 0
	return next_u32() % n
