class_name StateHash
extends RefCounted

## 32-bit FNV-1a. Every step is masked so the result does not depend on 64-bit overflow.

const OFFSET := 2166136261
const PRIME := 16777619

static func mix(h: int, v: int) -> int:
	h = (h ^ (v & 0xFFFFFFFF)) & 0xFFFFFFFF
	h = (h * PRIME) & 0xFFFFFFFF
	h = (h ^ ((v >> 32) & 0xFFFFFFFF)) & 0xFFFFFFFF
	h = (h * PRIME) & 0xFFFFFFFF
	return h


static func text(h: int, s: String) -> int:
	h = mix(h, s.length())
	for i in s.length():
		h = (h ^ s.unicode_at(i)) & 0xFFFFFFFF
		h = (h * PRIME) & 0xFFFFFFFF
	return h


static func hex(h: int) -> String:
	return "%08x" % (h & 0xFFFFFFFF)
