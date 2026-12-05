class_name MathU
extends RefCounted

## Floor of the integer square root. Deterministic for every non-negative int.
static func isqrt(n: int) -> int:
	if n <= 0:
		return 0
	var x: int = n
	var y: int = (x + 1) >> 1
	while y < x:
		x = y
		y = (x + n / x) >> 1
	return x


## Octile distance with cardinal cost 10 and diagonal cost 14.
static func octile(x0: int, y0: int, x1: int, y1: int) -> int:
	var dx = absi(x0 - x1)
	var dy = absi(y0 - y1)
	var mn = mini(dx, dy)
	var mx = maxi(dx, dy)
	return 14 * mn + 10 * (mx - mn)


## Spiral ring around (0, 0). Index 0 is the origin. Scan order is deterministic.
static func formation_offset(index: int) -> Vector2i:
	if index <= 0:
		return Vector2i.ZERO
	var n = 1
	var ring = 1
	while ring < 20:
		for y in range(-ring, ring + 1):
			for x in range(-ring, ring + 1):
				if absi(x) != ring and absi(y) != ring:
					continue
				if n == index:
					return Vector2i(x, y)
				n += 1
		ring += 1
	return Vector2i.ZERO
