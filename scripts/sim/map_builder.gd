class_name MapBuilder
extends RefCounted

## Paints a map from data. No match RNG — the same JSON always yields the same tiles.
## Forests and rock fields are noisy blobs around the authored rectangles, with a
## short fringe of strays. Roads are a visual mask only: they never change movement.

const _CORE := 0.34


static func build(def: Dictionary) -> Dictionary:
	# Editor maps set format to "painted" and store the exact grid.
	# Shipped maps omit it and stay on the procedural painter below.
	if str(def.get("format", "")) == "painted":
		return _build_painted(def)
	var w = int(def["width"])
	var h = int(def["height"])
	var terrain = PackedByteArray()
	terrain.resize(w * h)
	terrain.fill(SimConst.TILE_GRASS)
	var lock = PackedByteArray()
	lock.resize(w * h)
	var border = int(def.get("border_water", 0))
	for y in h:
		for x in w:
			if x < border or y < border or x >= w - border or y >= h - border:
				terrain[y * w + x] = SimConst.TILE_WATER
	var river: Dictionary = def.get("river", {})
	if not river.is_empty():
		var rx = int(river["x"])
		# Shore pieces sit ~6.5 px inside each water tile, so a 1-tile river
		# reads as a thin strip. Keep generated rivers at least two tiles wide.
		var rw = maxi(2, int(river["width"]))
		for y in h:
			for x in range(rx, rx + rw):
				if x >= 0 and x < w:
					terrain[y * w + x] = SimConst.TILE_WATER
		var by = int(river["bridge_y"])
		var bh = int(river["bridge_h"])
		for y in range(by, by + bh):
			if y < 0 or y >= h:
				continue
			for x in range(rx, rx + rw):
				if x < 0 or x >= w:
					continue
				if x < border or y < border or x >= w - border or y >= h - border:
					continue
				terrain[y * w + x] = SimConst.TILE_GRASS
	var course: Dictionary = def.get("river_course", {})
	if not course.is_empty():
		_paint_river_course(terrain, w, h, course)
	for pond in def.get("ponds", []):
		_fill_rect(terrain, w, h, int(pond[0]), int(pond[1]), int(pond[2]), int(pond[3]), SimConst.TILE_WATER, false)
	var blobs: Array = []
	for rock in def.get("rocks", []):
		_paint_blob(terrain, lock, w, h, int(rock[0]), int(rock[1]), int(rock[2]), int(rock[3]), SimConst.TILE_ROCK, blobs)
	for forest in def.get("forests", []):
		_paint_blob(terrain, lock, w, h, int(forest[0]), int(forest[1]), int(forest[2]), int(forest[3]), SimConst.TILE_TREE, blobs)
	var mines: Array = []
	var stones: Array = []
	for mine in def.get("gold_mines", []):
		var mx = int(mine["x"])
		var my = int(mine["y"])
		var mw = int(mine["w"])
		var mh = int(mine["h"])
		_fill_rect(terrain, w, h, mx, my, mw, mh, SimConst.TILE_GOLD, true)
		mines.append({"x": mx, "y": my, "w": mw, "h": mh, "amount": int(mine["amount"])})
	for mine in def.get("stone_mines", []):
		var sx = int(mine["x"])
		var sy = int(mine["y"])
		var sw = int(mine["w"])
		var sh = int(mine["h"])
		_fill_rect(terrain, w, h, sx, sy, sw, sh, SimConst.TILE_STONE, true)
		stones.append({"x": sx, "y": sy, "w": sw, "h": sh, "amount": int(mine["amount"])})
	var halls := _hall_rects(def)
	var pads := _pad_rects(def)
	for start in def.get("starts", []):
		_clear_pad(terrain, w, h, int(start["hall_x"]), int(start["hall_y"]), int(start.get("hall_w", 3)), int(start.get("hall_h", 3)))
	_apply_fringe(terrain, w, h, blobs, halls, pads)
	_break_straights(terrain, lock, w, h)
	var authored: Array = def.get("road_course", [])
	var road: PackedByteArray
	if authored.size() > 1:
		road = _paint_road_course(terrain, w, h, authored)
	else:
		road = _build_roads(terrain, w, h, def, halls, mines, stones, river)
	return {
		"width": w,
		"height": h,
		"terrain": terrain,
		"road": road,
		"mines": mines,
		"stones": stones,
		"timber_per_tree": int(def.get("timber_per_tree", 50)),
		"starts": def.get("starts", []),
		"id": str(def.get("id", "map")),
	}


static func _fill_rect(terrain: PackedByteArray, w: int, h: int, x0: int, y0: int, rw: int, rh: int, value: int, overwrite_water: bool) -> void:
	for y in range(y0, y0 + rh):
		for x in range(x0, x0 + rw):
			if x < 0 or y < 0 or x >= w or y >= h:
				continue
			var i = y * w + x
			if not overwrite_water and terrain[i] == SimConst.TILE_WATER:
				continue
			terrain[i] = value


static func _clear_pad(terrain: PackedByteArray, w: int, h: int, hx: int, hy: int, fw: int, fh: int) -> void:
	for y in range(hy - 2, hy + fh + 3):
		for x in range(hx - 2, hx + fw + 3):
			if x < 0 or y < 0 or x >= w or y >= h:
				continue
			var i = y * w + x
			if terrain[i] == SimConst.TILE_WATER or terrain[i] == SimConst.TILE_GOLD or terrain[i] == SimConst.TILE_STONE:
				continue
			terrain[i] = SimConst.TILE_GRASS


static func _hall_rects(def: Dictionary) -> Array:
	var halls: Array = []
	for start in def.get("starts", []):
		halls.append({
			"x": int(start["hall_x"]),
			"y": int(start["hall_y"]),
			"w": int(start.get("hall_w", 3)),
			"h": int(start.get("hall_h", 3)),
		})
	return halls


static func _pad_rects(def: Dictionary) -> Array:
	var pads: Array = []
	for start in def.get("starts", []):
		var hx = int(start["hall_x"])
		var hy = int(start["hall_y"])
		var fw = int(start.get("hall_w", 3))
		var fh = int(start.get("hall_h", 3))
		pads.append({"x": hx - 2, "y": hy - 2, "w": fw + 5, "h": fh + 5})
	return pads


static func _hash(x: int, y: int, salt: int) -> int:
	var n: int = x * 374761393 + y * 668265263 + salt * 1442695041
	n = (n ^ (n >> 13)) * 1274126177
	return absi(n)


static func _smooth(x: int, y: int, salt: int) -> float:
	var sum := 0.0
	sum += float(_hash(x, y, salt) % 1000) * 2.0
	sum += float(_hash(x - 1, y, salt) % 1000)
	sum += float(_hash(x + 1, y, salt) % 1000)
	sum += float(_hash(x, y - 1, salt) % 1000)
	sum += float(_hash(x, y + 1, salt) % 1000)
	return (sum / 6000.0) * 2.0 - 1.0


static func _paint_blob(terrain: PackedByteArray, lock: PackedByteArray, w: int, h: int, x0: int, y0: int, rw: int, rh: int, value: int, blobs: Array) -> void:
	var cx := float(x0) + float(rw - 1) * 0.5
	var cy := float(y0) + float(rh - 1) * 0.5
	var hx := maxf(float(rw) * 0.5, 1.0)
	var hy := maxf(float(rh) * 0.5, 1.0)
	var salt := 17 + value * 41 + x0 * 3 + y0 * 13
	var fringe: Array = []
	var seen := {}
	for y in range(y0, y0 + rh):
		for x in range(x0, x0 + rw):
			if not _grass(terrain, w, h, x, y):
				continue
			var nx := (float(x) - cx) / hx
			var ny := (float(y) - cy) / hy
			var d2 := nx * nx + ny * ny
			var wobble := _smooth(x, y, salt)
			var rad := 0.96 + wobble * 0.38
			var keep := d2 <= _CORE or d2 <= rad * rad
			if keep:
				terrain[y * w + x] = value
				if d2 <= _CORE:
					lock[y * w + x] = 1
	for y in range(y0, y0 + rh):
		for x in range(x0, x0 + rw):
			if y < 0 or x < 0 or y >= h or x >= w:
				continue
			if terrain[y * w + x] != value:
				continue
			if _hash(x, y, salt + 4) % 6 != 0:
				continue
			for step in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
				var fx := x + int(step.x) * 2
				var fy := y + int(step.y) * 2
				var mx := x + int(step.x)
				var my := y + int(step.y)
				if fx >= x0 and fy >= y0 and fx < x0 + rw and fy < y0 + rh:
					continue
				if not _grass(terrain, w, h, mx, my) or not _grass(terrain, w, h, fx, fy):
					continue
				var key := "%d,%d" % [fx, fy]
				if seen.has(key):
					continue
				seen[key] = true
				fringe.append({"x": fx, "y": fy, "h": _hash(fx, fy, salt + 2)})
	blobs.append({
		"fringe": fringe,
		"value": value,
	})


static func _apply_fringe(terrain: PackedByteArray, w: int, h: int, blobs: Array, halls: Array, pads: Array) -> void:
	for blob in blobs:
		var fringe: Array = blob["fringe"]
		fringe.sort_custom(func(a, b):
			if int(a["h"]) != int(b["h"]):
				return int(a["h"]) < int(b["h"])
			if int(a["y"]) != int(b["y"]):
				return int(a["y"]) < int(b["y"])
			return int(a["x"]) < int(b["x"])
		)
		var value := int(blob["value"])
		var added := 0
		for item in fringe:
			if added >= 3:
				break
			var x := int(item["x"])
			var y := int(item["y"])
			if _place_stray(terrain, w, h, x, y, value, halls, pads):
				added += 1


static func _place_stray(terrain: PackedByteArray, w: int, h: int, x: int, y: int, value: int, halls: Array, pads: Array) -> bool:
	if not _grass(terrain, w, h, x, y):
		return false
	if _in_rects(x, y, pads) or _in_rects(x, y, halls):
		return false
	if not _fringe_clear(terrain, w, h, x, y, value):
		return false
	if not _detour_ok(terrain, w, h, halls, x, y):
		return false
	terrain[y * w + x] = value
	return true


static func _break_straights(terrain: PackedByteArray, lock: PackedByteArray, w: int, h: int) -> void:
	for value in [SimConst.TILE_TREE, SimConst.TILE_ROCK]:
		for side in 4:
			var ox := 0
			var oy := -1
			if side == 1:
				ox = 1
				oy = 0
			elif side == 2:
				ox = 0
				oy = 1
			elif side == 3:
				ox = -1
				oy = 0
			if oy != 0:
				for y in h:
					var run: Array = []
					for x in range(w + 1):
						if x < w and _exposed(terrain, w, h, x, y, ox, oy, value):
							run.append(x)
						else:
							_notch(terrain, lock, w, run, y, true)
							run = []
			else:
				for x in w:
					var run: Array = []
					for y in range(h + 1):
						if y < h and _exposed(terrain, w, h, x, y, ox, oy, value):
							run.append(y)
						else:
							_notch(terrain, lock, w, run, x, false)
							run = []


static func _notch(terrain: PackedByteArray, lock: PackedByteArray, w: int, run: Array, fixed: int, horizontal: bool) -> void:
	if run.size() < 4:
		return
	for i in run.size():
		if i % 3 != 1:
			continue
		var x := fixed
		var y := fixed
		if horizontal:
			x = int(run[i])
		else:
			y = int(run[i])
		var i_tile := y * w + x
		if lock[i_tile] == 0:
			terrain[i_tile] = SimConst.TILE_GRASS


static func _exposed(terrain: PackedByteArray, w: int, h: int, x: int, y: int, ox: int, oy: int, value: int) -> bool:
	if terrain[y * w + x] != value:
		return false
	var nx := x + ox
	var ny := y + oy
	if nx < 0 or ny < 0 or nx >= w or ny >= h:
		return true
	return terrain[ny * w + nx] != value


static func _walkable(terrain: PackedByteArray, w: int, h: int, halls: Array, x: int, y: int) -> bool:
	return not _blocked(terrain, w, h, halls, x, y)


static func _detour_ok(terrain: PackedByteArray, w: int, h: int, halls: Array, x: int, y: int) -> bool:
	# Placing an obstacle here only lengthens a 4-connected path by two steps
	# when every pair of open sides already has a one-tile bypass.
	var n := _walkable(terrain, w, h, halls, x, y - 1)
	var e := _walkable(terrain, w, h, halls, x + 1, y)
	var s := _walkable(terrain, w, h, halls, x, y + 1)
	var wv := _walkable(terrain, w, h, halls, x - 1, y)
	var ne := _walkable(terrain, w, h, halls, x + 1, y - 1)
	var se := _walkable(terrain, w, h, halls, x + 1, y + 1)
	var sw := _walkable(terrain, w, h, halls, x - 1, y + 1)
	var nw := _walkable(terrain, w, h, halls, x - 1, y - 1)
	if n and e and not ne:
		return false
	if e and s and not se:
		return false
	if s and wv and not sw:
		return false
	if wv and n and not nw:
		return false
	if n and s and not ((e and ne and se) or (wv and nw and sw)):
		return false
	if e and wv and not ((n and ne and nw) or (s and se and sw)):
		return false
	return true


static func _fringe_clear(terrain: PackedByteArray, w: int, h: int, x: int, y: int, value: int) -> bool:
	var blocked_cross := 0
	for d in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
		var nx: int = x + int(d.x)
		var ny: int = y + int(d.y)
		if nx < 0 or ny < 0 or nx >= w or ny >= h:
			return false
		var t := int(terrain[ny * w + nx])
		if t == SimConst.TILE_WATER or t == SimConst.TILE_GOLD or t == SimConst.TILE_STONE:
			return false
		if t != SimConst.TILE_GRASS and t != value:
			return false
		if t != SimConst.TILE_GRASS:
			blocked_cross += 1
	if _solid(terrain, w, h, x - 1, y) and _solid(terrain, w, h, x + 1, y):
		return false
	if _solid(terrain, w, h, x, y - 1) and _solid(terrain, w, h, x, y + 1):
		return false
	return blocked_cross < 3


static func _solid(terrain: PackedByteArray, w: int, h: int, x: int, y: int) -> bool:
	if x < 0 or y < 0 or x >= w or y >= h:
		return true
	return terrain[y * w + x] != SimConst.TILE_GRASS


static func _first_grass(terrain: PackedByteArray, w: int, h: int, x0: int, y0: int, rw: int, rh: int) -> Vector2i:
	for y in range(y0, y0 + rh):
		for x in range(x0, x0 + rw):
			if _grass(terrain, w, h, x, y):
				return Vector2i(x, y)
	return Vector2i(-1, -1)


static func _approach(terrain: PackedByteArray, w: int, h: int, x0: int, y0: int, rw: int, rh: int, toward: Vector2i) -> Vector2i:
	var best := Vector2i(-1, -1)
	var best_d := 1 << 30
	for y in range(y0 - 1, y0 + rh + 1):
		for x in range(x0 - 1, x0 + rw + 1):
			var inside := x >= x0 and x < x0 + rw and y >= y0 and y < y0 + rh
			if inside:
				continue
			var along_x := x >= x0 and x < x0 + rw and (y == y0 - 1 or y == y0 + rh)
			var along_y := y >= y0 and y < y0 + rh and (x == x0 - 1 or x == x0 + rw)
			if not along_x and not along_y:
				continue
			if not _grass(terrain, w, h, x, y):
				continue
			var d := MathU.octile(x, y, toward.x, toward.y)
			if d < best_d or (d == best_d and (y < best.y or (y == best.y and x < best.x))):
				best = Vector2i(x, y)
				best_d = d
	if best.x >= 0:
		return best
	return _first_grass(terrain, w, h, x0, y0, rw, rh)


static func _blocked(terrain: PackedByteArray, w: int, h: int, halls: Array, x: int, y: int) -> bool:
	if not _grass(terrain, w, h, x, y):
		return true
	return _in_rects(x, y, halls)


static func _in_rects(x: int, y: int, rects: Array) -> bool:
	for r in rects:
		var rx := int(r["x"])
		var ry := int(r["y"])
		if x >= rx and y >= ry and x < rx + int(r["w"]) and y < ry + int(r["h"]):
			return true
	return false


static func _build_roads(terrain: PackedByteArray, w: int, h: int, def: Dictionary, halls: Array, mines: Array, stones: Array, river: Dictionary) -> PackedByteArray:
	var road := PackedByteArray()
	road.resize(w * h)
	var legs: Array = []
	var starts: Array = def.get("starts", [])
	var center := Vector2i(w >> 1, h >> 1)
	var bridge := Vector2i(-1, -1)
	if not river.is_empty():
		bridge = _first_grass(terrain, w, h, int(river["x"]), int(river["bridge_y"]), int(river["width"]), int(river["bridge_h"]))
	var hub := _hub_mine(mines, center)
	for start in starts:
		var hall := {
			"x": int(start["hall_x"]),
			"y": int(start["hall_y"]),
			"w": int(start.get("hall_w", 3)),
			"h": int(start.get("hall_h", 3)),
		}
		var gold := _nearest_mine(mines, hall)
		var stone := _nearest_mine(stones, hall)
		if not gold.is_empty():
			_queue_leg(legs, hall, gold)
		if not stone.is_empty():
			_queue_leg(legs, hall, stone)
		if bridge.x >= 0:
			_queue_leg(legs, hall, {"x": bridge.x, "y": bridge.y, "w": 1, "h": 1, "point": true})
		elif not hub.is_empty():
			_queue_leg(legs, hall, hub)
	legs.sort_custom(func(a, b):
		return int(a["dist"]) > int(b["dist"])
	)
	for leg in legs:
		_route_leg(terrain, road, w, h, halls, leg["a"], leg["b"])
	_bulge_roads(terrain, road, w, h, halls)
	_seal_diagonal_roads(terrain, road, w, h)
	return road


static func _hub_mine(mines: Array, center: Vector2i) -> Dictionary:
	var best: Dictionary = {}
	var best_d := 1 << 30
	for mine in mines:
		var cx := int(mine["x"]) + int(int(mine["w"]) / 2)
		var cy := int(mine["y"]) + int(int(mine["h"]) / 2)
		var d := MathU.octile(cx, cy, center.x, center.y)
		if d < best_d:
			best_d = d
			best = mine
	return best


static func _nearest_mine(mines: Array, hall: Dictionary) -> Dictionary:
	var best: Dictionary = {}
	var best_d := 1 << 30
	var hx := int(hall["x"]) + int(int(hall["w"]) / 2)
	var hy := int(hall["y"]) + int(int(hall["h"]) / 2)
	for mine in mines:
		var cx := int(mine["x"]) + int(int(mine["w"]) / 2)
		var cy := int(mine["y"]) + int(int(mine["h"]) / 2)
		var d := MathU.octile(hx, hy, cx, cy)
		if d < best_d or (d == best_d and not best.is_empty() and (int(mine["y"]) < int(best["y"]) or (int(mine["y"]) == int(best["y"]) and int(mine["x"]) < int(best["x"])))):
			best_d = d
			best = mine
	return best


static func _queue_leg(legs: Array, a: Dictionary, b: Dictionary) -> void:
	var ax := int(a["x"])
	var ay := int(a["y"])
	var bx := int(b["x"])
	var by := int(b["y"])
	var key := "%d,%d:%d,%d" % [mini(ax, bx), mini(ay, by), maxi(ax, bx), maxi(ay, by)]
	for leg in legs:
		if str(leg["key"]) == key:
			return
	var dist := MathU.octile(ax, ay, bx, by)
	legs.append({"a": a, "b": b, "dist": dist, "key": key})


static func _route_leg(terrain: PackedByteArray, road: PackedByteArray, w: int, h: int, halls: Array, a: Dictionary, b: Dictionary) -> void:
	var ac := Vector2i(int(a["x"]) + int(int(a["w"]) / 2), int(a["y"]) + int(int(a["h"]) / 2))
	var bc := Vector2i(int(b["x"]) + int(int(b["w"]) / 2), int(b["y"]) + int(int(b["h"]) / 2))
	var a_pt: Vector2i
	var b_pt: Vector2i
	if bool(a.get("point", false)):
		a_pt = Vector2i(int(a["x"]), int(a["y"]))
	else:
		a_pt = _approach(terrain, w, h, int(a["x"]), int(a["y"]), int(a["w"]), int(a["h"]), bc)
	if bool(b.get("point", false)):
		b_pt = Vector2i(int(b["x"]), int(b["y"]))
	else:
		b_pt = _approach(terrain, w, h, int(b["x"]), int(b["y"]), int(b["w"]), int(b["h"]), ac)
	if a_pt.x < 0 or b_pt.x < 0:
		return
	var elbow := _elbow(a_pt, b_pt)
	if elbow.x >= 0 and not _road_blocked(terrain, w, h, halls, elbow.x, elbow.y):
		_stamp(terrain, road, w, h, halls, a_pt, elbow)
		_stamp(terrain, road, w, h, halls, elbow, b_pt)
	else:
		_stamp(terrain, road, w, h, halls, a_pt, b_pt)


static func _elbow(a: Vector2i, b: Vector2i) -> Vector2i:
	if absi(a.x - b.x) + absi(a.y - b.y) <= 12:
		return Vector2i(-1, -1)
	var h := _hash(a.x, a.y, b.x + b.y * 17)
	var horiz_first := h % 2 == 0
	var ex := a.x
	var ey := a.y
	if horiz_first:
		ex = b.x
	else:
		ey = b.y
	var j := int(h % 5) - 2
	if horiz_first:
		ey = clampi(ey + j, mini(a.y, b.y), maxi(a.y, b.y))
	else:
		ex = clampi(ex + j, mini(a.x, b.x), maxi(a.x, b.x))
	return Vector2i(ex, ey)


static func _stamp(terrain: PackedByteArray, road: PackedByteArray, w: int, h: int, halls: Array, start: Vector2i, goal: Vector2i) -> void:
	if start == goal:
		if not _road_blocked(terrain, w, h, halls, start.x, start.y):
			road[start.y * w + start.x] = 1
		return
	var path := _road_astar(terrain, road, w, h, halls, start, goal)
	var prev := Vector2i(-1000, -1000)
	for p in path:
		var t: Vector2i = p
		if prev.x > -100:
			_bridge_diagonal(terrain, road, w, h, prev.x, prev.y, t.x, t.y)
		road[t.y * w + t.x] = 1
		prev = t


static func _road_astar(terrain: PackedByteArray, road: PackedByteArray, w: int, h: int, halls: Array, start: Vector2i, goal: Vector2i) -> Array:
	var n := w * h
	var gscore := PackedInt32Array()
	gscore.resize(n)
	gscore.fill(1 << 30)
	var parent := PackedInt32Array()
	parent.resize(n)
	parent.fill(-1)
	var pdir := PackedByteArray()
	pdir.resize(n)
	pdir.fill(255)
	var heap: Array = []
	var si := start.y * w + start.x
	gscore[si] = 0
	_heap_push(heap, _road_key(MathU.octile(start.x, start.y, goal.x, goal.y), 0, start.x, start.y))
	var dirs := [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1), Vector2i(1, 1), Vector2i(1, -1), Vector2i(-1, 1), Vector2i(-1, -1)]
	var guard := 0
	while heap.size() > 0 and guard < n * 8:
		guard += 1
		var packed: int = _heap_pop(heap)
		var x := int(packed % 100)
		var y := int(packed / 100) % 100
		var g := int(packed / 10000) % 10000
		var i := y * w + x
		if g != int(gscore[i]):
			continue
		if x == goal.x and y == goal.y:
			return _road_rebuild(parent, w, si, i)
		for di in dirs.size():
			var d: Vector2i = dirs[di]
			var nx: int = x + d.x
			var ny: int = y + d.y
			if _road_blocked(terrain, w, h, halls, nx, ny):
				continue
			if d.x != 0 and d.y != 0:
				if _road_blocked(terrain, w, h, halls, x + d.x, y) or _road_blocked(terrain, w, h, halls, x, y + d.y):
					continue
			var step := 12
			if road[ny * w + nx] != 0:
				step = 10
			if d.x != 0 and d.y != 0:
				step += 16
			var prev := int(pdir[i])
			if prev != 255 and prev != di:
				step += 4
			var ng := g + step
			var ni := ny * w + nx
			if ng >= int(gscore[ni]):
				continue
			gscore[ni] = ng
			parent[ni] = i
			pdir[ni] = di
			var hf := ng + absi(nx - goal.x) * 10 + absi(ny - goal.y) * 10
			_heap_push(heap, _road_key(hf, ng, nx, ny))
	return []


static func _road_key(f: int, g: int, x: int, y: int) -> int:
	return f * 100000000 + g * 10000 + y * 100 + x


static func _road_rebuild(parent: PackedInt32Array, w: int, start_i: int, goal_i: int) -> Array:
	var out: Array = []
	var i := goal_i
	var guard := 0
	while i != start_i and i >= 0 and guard < parent.size():
		out.append(Vector2i(i % w, int(i / w)))
		i = int(parent[i])
		guard += 1
	if i != start_i:
		return []
	out.append(Vector2i(start_i % w, int(start_i / w)))
	out.reverse()
	return out


static func _heap_push(heap: Array, value: int) -> void:
	heap.append(value)
	var i := heap.size() - 1
	while i > 0:
		var p := (i - 1) >> 1
		if int(heap[i]) >= int(heap[p]):
			break
		var tmp = heap[p]
		heap[p] = heap[i]
		heap[i] = tmp
		i = p


static func _heap_pop(heap: Array) -> int:
	var n := heap.size()
	var top := int(heap[0])
	if n == 1:
		heap.remove_at(0)
		return top
	heap[0] = heap[n - 1]
	heap.resize(n - 1)
	var i := 0
	while true:
		var l := i * 2 + 1
		var r := l + 1
		var smallest := i
		var hs := heap.size()
		if l < hs and int(heap[l]) < int(heap[smallest]):
			smallest = l
		if r < hs and int(heap[r]) < int(heap[smallest]):
			smallest = r
		if smallest == i:
			break
		var tmp = heap[i]
		heap[i] = heap[smallest]
		heap[smallest] = tmp
		i = smallest
	return top


static func _bulge_roads(terrain: PackedByteArray, road: PackedByteArray, w: int, h: int, halls: Array) -> void:
	var extra: Array = []
	for y in h:
		for x in w:
			if road[y * w + x] == 0:
				continue
			if _hash(x, y, 77) % 7 != 0:
				continue
			var horiz := _road_at(road, w, h, x - 1, y) or _road_at(road, w, h, x + 1, y)
			var vert := _road_at(road, w, h, x, y - 1) or _road_at(road, w, h, x, y + 1)
			if horiz == vert:
				continue
			var dx := 0
			var dy := 0
			if horiz:
				dy = -1 if _hash(x, y, 91) % 2 == 0 else 1
			else:
				dx = -1 if _hash(x, y, 91) % 2 == 0 else 1
			extra.append(Vector2i(x + dx, y + dy))
	for p in extra:
		var t: Vector2i = p
		if _road_blocked(terrain, w, h, halls, t.x, t.y):
			continue
		if _near_water(terrain, w, h, t.x, t.y):
			continue
		road[t.y * w + t.x] = 1


static func _road_at(road: PackedByteArray, w: int, h: int, x: int, y: int) -> bool:
	if x < 0 or y < 0 or x >= w or y >= h:
		return false
	return road[y * w + x] != 0


static func _road_blocked(terrain: PackedByteArray, w: int, h: int, halls: Array, x: int, y: int) -> bool:
	return _blocked(terrain, w, h, halls, x, y)


static func _near_water(terrain: PackedByteArray, w: int, h: int, x: int, y: int) -> bool:
	for d in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
		var nx: int = x + int(d.x)
		var ny: int = y + int(d.y)
		if nx < 0 or ny < 0 or nx >= w or ny >= h:
			continue
		if terrain[ny * w + nx] == SimConst.TILE_WATER:
			return true
	return false


static func _grass(terrain: PackedByteArray, w: int, h: int, x: int, y: int) -> bool:
	if x < 0 or y < 0 or x >= w or y >= h:
		return false
	return terrain[y * w + x] == SimConst.TILE_GRASS


## Optional showcase river. Existing maps omit river_course, so they are unchanged.
## width is the thickness in tiles. bridge_segment cuts a grass span across the
## channel; bridge_width is how many tiles that span runs along the channel.
static func _paint_river_course(terrain: PackedByteArray, w: int, h: int, course: Dictionary) -> void:
	var pts: Array = course.get("points", [])
	if pts.size() < 2:
		return
	var thick = maxf(2.0, float(course.get("width", 2)))
	var rad = thick * 0.5
	var segs: Array = []
	for i in range(pts.size() - 1):
		var a: Array = pts[i]
		var b: Array = pts[i + 1]
		segs.append([float(a[0]) + 0.5, float(a[1]) + 0.5, float(b[0]) + 0.5, float(b[1]) + 0.5])
	for y in h:
		for x in w:
			var d = _dist_to_segs(float(x) + 0.5, float(y) + 0.5, segs)
			if d <= rad:
				terrain[y * w + x] = SimConst.TILE_WATER
	var seg_i = clampi(int(course.get("bridge_segment", 0)), 0, segs.size() - 1)
	var bw = maxi(3, int(course.get("bridge_width", 3)))
	_cut_bridge(terrain, w, h, segs[seg_i], bw, rad)


static func _cut_bridge(terrain: PackedByteArray, w: int, h: int, seg: Array, bridge_w: int, rad: float) -> void:
	var ax = float(seg[0])
	var ay = float(seg[1])
	var bx = float(seg[2])
	var by = float(seg[3])
	var vx = bx - ax
	var vy = by - ay
	var length = sqrt(vx * vx + vy * vy)
	if length < 0.001:
		return
	vx /= length
	vy /= length
	var mx = (ax + bx) * 0.5
	var my = (ay + by) * 0.5
	var half = float(bridge_w - 1) * 0.5
	for y in h:
		for x in w:
			var dx = float(x) + 0.5 - mx
			var dy = float(y) + 0.5 - my
			var along = dx * vx + dy * vy
			var across = dx * -vy + dy * vx
			if absf(along) <= half and absf(across) <= rad + 0.55:
				if terrain[y * w + x] == SimConst.TILE_WATER or terrain[y * w + x] == SimConst.TILE_GRASS:
					terrain[y * w + x] = SimConst.TILE_GRASS


static func _dist_to_segs(px: float, py: float, segs: Array) -> float:
	var best = 1000000.0
	for seg in segs:
		var s: Array = seg
		best = minf(best, _dist_point_seg(px, py, float(s[0]), float(s[1]), float(s[2]), float(s[3])))
	return best


static func _dist_point_seg(px: float, py: float, ax: float, ay: float, bx: float, by: float) -> float:
	var vx = bx - ax
	var vy = by - ay
	var len2 = vx * vx + vy * vy
	if len2 < 0.0001:
		var dx0 = px - ax
		var dy0 = py - ay
		return sqrt(dx0 * dx0 + dy0 * dy0)
	var t = clampf(((px - ax) * vx + (py - ay) * vy) / len2, 0.0, 1.0)
	var qx = ax + t * vx
	var qy = ay + t * vy
	var dx = px - qx
	var dy = py - qy
	return sqrt(dx * dx + dy * dy)


static func _paint_road_course(terrain: PackedByteArray, w: int, h: int, points: Array) -> PackedByteArray:
	var road := PackedByteArray()
	road.resize(w * h)
	for i in range(points.size() - 1):
		var a: Array = points[i]
		var b: Array = points[i + 1]
		_stamp_line(terrain, road, w, h, int(a[0]), int(a[1]), int(b[0]), int(b[1]))
	_seal_diagonal_roads(terrain, road, w, h)
	return road


static func _stamp_line(terrain: PackedByteArray, road: PackedByteArray, w: int, h: int, x0: int, y0: int, x1: int, y1: int) -> void:
	var dx = absi(x1 - x0)
	var dy = absi(y1 - y0)
	var sx = 1 if x0 < x1 else -1
	var sy = 1 if y0 < y1 else -1
	var err = dx - dy
	var guard = 0
	while guard < w * h:
		guard += 1
		_stamp_road_tile(terrain, road, w, h, x0, y0)
		if x0 == x1 and y0 == y1:
			return
		var ox = x0
		var oy = y0
		var e2 = err * 2
		var step_x = false
		var step_y = false
		if e2 > -dy:
			err -= dy
			x0 += sx
			step_x = true
		if e2 < dx:
			err += dx
			y0 += sy
			step_y = true
		# A pure diagonal step leaves each tile with no cardinal neighbour,
		# so the road autotile draws a dot. Insert one elbow tile.
		if step_x and step_y:
			_bridge_diagonal(terrain, road, w, h, ox, oy, x0, y0)


static func _stamp_road_tile(terrain: PackedByteArray, road: PackedByteArray, w: int, h: int, x: int, y: int) -> void:
	if x < 0 or y < 0 or x >= w or y >= h:
		return
	if terrain[y * w + x] != SimConst.TILE_GRASS:
		return
	road[y * w + x] = 1


## One cardinal tile between a diagonal pair, so the mask is 4-connected.
## Horizontal elbow first. Skips a pair that already shares a cardinal road tile.
static func _bridge_diagonal(terrain: PackedByteArray, road: PackedByteArray, w: int, h: int, x0: int, y0: int, x1: int, y1: int) -> void:
	if absi(x1 - x0) != 1 or absi(y1 - y0) != 1:
		return
	if _road_at(road, w, h, x1, y0) or _road_at(road, w, h, x0, y1):
		return
	if _grass(terrain, w, h, x1, y0):
		_stamp_road_tile(terrain, road, w, h, x1, y0)
	elif _grass(terrain, w, h, x0, y1):
		_stamp_road_tile(terrain, road, w, h, x0, y1)


## Catch diagonal touches left by a later bulge or by two routes meeting at a corner.
static func _seal_diagonal_roads(terrain: PackedByteArray, road: PackedByteArray, w: int, h: int) -> void:
	for _round in 4:
		var added := 0
		for y in h:
			for x in w:
				if road[y * w + x] == 0:
					continue
				for d in [Vector2i(1, 1), Vector2i(1, -1)]:
					var nx := x + int(d.x)
					var ny := y + int(d.y)
					if not _road_at(road, w, h, nx, ny):
						continue
					if _road_at(road, w, h, nx, y) or _road_at(road, w, h, x, ny):
						continue
					if _grass(terrain, w, h, nx, y):
						_stamp_road_tile(terrain, road, w, h, nx, y)
						added += 1
					elif _grass(terrain, w, h, x, ny):
						_stamp_road_tile(terrain, road, w, h, x, ny)
						added += 1
		if added == 0:
			return


## Exact grid from the map editor. Mine lists overwrite G and S in the rows.
## Missing "format": "painted" never reaches this function.
static func _build_painted(def: Dictionary) -> Dictionary:
	var decoded: Dictionary = MapPaint.decode(def)
	if not bool(decoded.get("ok", false)):
		push_error("Painted map: " + str(decoded.get("error", "bad map")))
		var w = clampi(int(def.get("width", 32)), MapPaint.MIN_EDGE, MapPaint.MAX_EDGE)
		var h = clampi(int(def.get("height", 32)), MapPaint.MIN_EDGE, MapPaint.MAX_EDGE)
		var terrain := PackedByteArray()
		terrain.resize(w * h)
		terrain.fill(SimConst.TILE_GRASS)
		var road := PackedByteArray()
		road.resize(w * h)
		return {
			"width": w,
			"height": h,
			"terrain": terrain,
			"road": road,
			"mines": [],
			"stones": [],
			"timber_per_tree": int(def.get("timber_per_tree", 50)),
			"starts": [],
			"id": str(def.get("id", "map")),
		}
	return {
		"width": int(decoded["width"]),
		"height": int(decoded["height"]),
		"terrain": decoded["tiles"],
		"road": decoded["roads"],
		"mines": decoded["gold_mines"],
		"stones": decoded["stone_mines"],
		"timber_per_tree": int(decoded["timber_per_tree"]),
		"starts": decoded["starts"],
		"id": str(decoded["id"]),
	}
