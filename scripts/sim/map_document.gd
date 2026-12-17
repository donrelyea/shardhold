class_name MapDocument
extends RefCounted

## Editable painted map. Undo stores whole grids. The simulation never reads this
## object. It reads the JSON MapPaint writes, through MapBuilder.

const MIN_SIZE := 24
const MAX_SIZE := 256
const DEFAULT_SIZE := 48
const HALL := 4
const MINE := 2
const MAT_ROAD := 16
const MAT_ERASE := 17
const UNDO_MAX := 40
const FACTIONS := ["human", "orc", "elf", "dwarf"]

var id: String = "untitled"
var width: int = DEFAULT_SIZE
var height: int = DEFAULT_SIZE
var tiles: PackedByteArray = PackedByteArray()
var roads: PackedByteArray = PackedByteArray()
var gold_mines: Array = []
var stone_mines: Array = []
var starts: Array = []
var timber_per_tree: int = 80
var rev: int = 0

var _undo: Array = []
var _redo: Array = []
var _stroke: bool = false


func blank(w: int, h: int, map_id: String) -> void:
	width = clampi(w, MIN_SIZE, MAX_SIZE)
	height = clampi(h, MIN_SIZE, MAX_SIZE)
	id = map_id if map_id != "" else "untitled"
	tiles = PackedByteArray()
	tiles.resize(width * height)
	tiles.fill(SimConst.TILE_GRASS)
	roads = PackedByteArray()
	roads.resize(width * height)
	gold_mines = []
	stone_mines = []
	starts = []
	timber_per_tree = 80
	_undo = []
	_redo = []
	_stroke = false
	rev += 1


func clear_terrain() -> void:
	tiles.fill(SimConst.TILE_GRASS)
	roads.fill(0)
	gold_mines = []
	stone_mines = []
	starts = []
	rev += 1


func begin_stroke() -> void:
	if _stroke:
		return
	_redo.clear()
	_undo.append(_capture())
	if _undo.size() > UNDO_MAX:
		_undo.pop_front()
	_stroke = true


func end_stroke() -> void:
	_stroke = false


func undo() -> bool:
	if _undo.is_empty():
		return false
	_redo.append(_capture())
	_restore(_undo.pop_back())
	_stroke = false
	return true


func redo() -> bool:
	if _redo.is_empty():
		return false
	_undo.append(_capture())
	_restore(_redo.pop_back())
	_stroke = false
	return true


func touch() -> void:
	rev += 1


func tile_at(x: int, y: int) -> int:
	if not _inside(x, y):
		return SimConst.TILE_GRASS
	return int(tiles[y * width + x])


func road_at(x: int, y: int) -> bool:
	if not _inside(x, y):
		return false
	return roads[y * width + x] != 0


func paint_brush(cx: int, cy: int, brush: int, material: int) -> void:
	var half = maxi(0, brush) >> 1
	var doomed: Array = []
	if material != MAT_ROAD:
		for y in range(cy - half, cy + half + 1):
			for x in range(cx - half, cx + half + 1):
				var hit = _mine_at(x, y)
				if not hit.is_empty():
					doomed.append(hit)
		for hit in doomed:
			_remove_mine(hit["mine"], bool(hit["stone"]))
	for y in range(cy - half, cy + half + 1):
		for x in range(cx - half, cx + half + 1):
			_apply_cell(x, y, material)


func fill_at(x: int, y: int, material: int) -> void:
	if not _inside(x, y):
		return
	var source = tile_at(x, y)
	if material == MAT_ROAD and source != SimConst.TILE_GRASS:
		return
	if material != MAT_ROAD and material != MAT_ERASE and source == material:
		return
	var seen := PackedByteArray()
	seen.resize(width * height)
	var stack: Array = [Vector2i(x, y)]
	var cells: Array = []
	while stack.size() > 0:
		var p: Vector2i = stack.pop_back()
		if not _inside(p.x, p.y):
			continue
		var i = p.y * width + p.x
		if seen[i] != 0 or tile_at(p.x, p.y) != source:
			continue
		seen[i] = 1
		cells.append(p)
		stack.append(Vector2i(p.x + 1, p.y))
		stack.append(Vector2i(p.x - 1, p.y))
		stack.append(Vector2i(p.x, p.y + 1))
		stack.append(Vector2i(p.x, p.y - 1))
	if material != MAT_ROAD:
		var doomed: Array = []
		for p in cells:
			var hit = _mine_at(p.x, p.y)
			if not hit.is_empty():
				doomed.append(hit)
		for hit in doomed:
			_remove_mine(hit["mine"], bool(hit["stone"]))
	for p in cells:
		_apply_cell(p.x, p.y, material)
	rev += 1


func paint_rect(x0: int, y0: int, rw: int, rh: int, tile: int) -> void:
	for y in range(y0, y0 + rh):
		for x in range(x0, x0 + rw):
			if not _inside(x, y):
				continue
			_put(x, y, tile)
			if tile != SimConst.TILE_GRASS:
				_set_road(x, y, 0)
	rev += 1


func paint_road_line(x0: int, y0: int, x1: int, y1: int) -> void:
	var dx = absi(x1 - x0)
	var dy = absi(y1 - y0)
	var sx = 1 if x0 < x1 else -1
	var sy = 1 if y0 < y1 else -1
	var err = dx - dy
	var guard = 0
	while guard < width * height:
		guard += 1
		if _inside(x0, y0) and tile_at(x0, y0) == SimConst.TILE_GRASS:
			_set_road(x0, y0, 1)
		if x0 == x1 and y0 == y1:
			break
		var e2 = err * 2
		if e2 > -dy:
			err -= dy
			x0 += sx
		if e2 < dx:
			err += dx
			y0 += sy
	rev += 1


func place_mine(stone: bool, x: int, y: int, amount: int) -> String:
	if x < 0 or y < 0 or x + MINE > width or y + MINE > height:
		return "That mine does not fit on the map."
	for start in starts:
		if _rects_overlap(x, y, MINE, MINE, int(start["hall_x"]), int(start["hall_y"]), int(start["hall_w"]), int(start["hall_h"])):
			return "That mine overlaps a player start."
	_remove_mines_touching(x, y, MINE, MINE)
	var rec = {"x": x, "y": y, "w": MINE, "h": MINE, "amount": maxi(0, amount)}
	if stone:
		stone_mines.append(rec)
	else:
		gold_mines.append(rec)
	for ty in range(y, y + MINE):
		for tx in range(x, x + MINE):
			_put(tx, ty, SimConst.TILE_STONE if stone else SimConst.TILE_GOLD)
			_set_road(tx, ty, 0)
	rev += 1
	return ""


func place_start(player: int, x: int, y: int, enabled: bool) -> String:
	player = clampi(player, 0, 7)
	x = clampi(x, 0, width - HALL)
	y = clampi(y, 0, height - HALL)
	for ty in range(y, y + HALL):
		for tx in range(x, x + HALL):
			var tile = tile_at(tx, ty)
			if tile == SimConst.TILE_WATER or tile == SimConst.TILE_GOLD or tile == SimConst.TILE_STONE:
				return "Place the hall on grass. Water and mines stay put."
	for start in starts:
		if int(start["player"]) == player:
			continue
		if _rects_overlap(x, y, HALL, HALL, int(start["hall_x"]), int(start["hall_y"]), int(start["hall_w"]), int(start["hall_h"])):
			return "That hall overlaps another start."
	var kept: Array = []
	var prev: Dictionary = {}
	for start in starts:
		if int(start["player"]) == player:
			prev = start
		else:
			kept.append(start)
	starts = kept
	_clear_pad(x, y, HALL, HALL)
	var start := prev.duplicate() if not prev.is_empty() else _default_start(player)
	start["player"] = player
	start["hall_x"] = x
	start["hall_y"] = y
	start["hall_w"] = HALL
	start["hall_h"] = HALL
	start["enabled"] = enabled
	starts.append(start)
	starts.sort_custom(func(a, b):
		return int(a["player"]) < int(b["player"])
	)
	rev += 1
	return ""


func set_start_enabled(player: int, enabled: bool) -> void:
	for start in starts:
		if int(start["player"]) == player:
			start["enabled"] = enabled
			rev += 1
			return


func start_enabled(player: int) -> bool:
	for start in starts:
		if int(start["player"]) == player:
			return bool(start["enabled"])
	return player < 2


func remove_start(player: int) -> void:
	var kept: Array = []
	for start in starts:
		if int(start["player"]) != player:
			kept.append(start)
	starts = kept
	rev += 1


func place_bridge(x: int, y: int, deck: int) -> String:
	if not _inside(x, y) or tile_at(x, y) != SimConst.TILE_WATER:
		return "Click a water tile to place a bridge."
	var horiz = _water_span(x, y, 1, 0)
	var vert = _water_span(x, y, 0, 1)
	var hlen = horiz.y - horiz.x + 1
	var vlen = vert.y - vert.x + 1
	var along_x = hlen >= vlen
	var along = horiz if along_x else vert
	var along_len = along.y - along.x + 1
	if along_len < 3:
		return "That water is too small for a bridge."
	var span = mini(clampi(deck, 1, 4), along_len - 2)
	if span < 1:
		return "That water is too small for a bridge."
	var at = x if along_x else y
	var start = clampi(at - int(span / 2), along.x + 1, along.y - span)
	var cells: Array = []
	var banks: Array = []
	for i in span:
		var ax = start + i if along_x else x
		var ay = y if along_x else start + i
		var cross = _water_span(ax, ay, 0 if along_x else 1, 1 if along_x else 0)
		for c in range(cross.x, cross.y + 1):
			var tx = ax if along_x else c
			var ty = c if along_x else ay
			cells.append(Vector2i(tx, ty))
		var before = cross.x - 1
		var after = cross.y + 1
		banks.append(Vector2i(ax if along_x else before, before if along_x else ay))
		banks.append(Vector2i(ax if along_x else after, after if along_x else ay))
	for p in cells:
		_put(p.x, p.y, SimConst.TILE_GRASS)
		_set_road(p.x, p.y, 1)
	for p in banks:
		if _inside(p.x, p.y) and tile_at(p.x, p.y) == SimConst.TILE_GRASS:
			_set_road(p.x, p.y, 1)
	rev += 1
	return ""


func resize_to(nw: int, nh: int) -> void:
	nw = clampi(nw, MIN_SIZE, MAX_SIZE)
	nh = clampi(nh, MIN_SIZE, MAX_SIZE)
	if nw == width and nh == height:
		return
	var next := PackedByteArray()
	next.resize(nw * nh)
	next.fill(SimConst.TILE_GRASS)
	var nroad := PackedByteArray()
	nroad.resize(nw * nh)
	var copy_w = mini(nw, width)
	var copy_h = mini(nh, height)
	for y in copy_h:
		for x in copy_w:
			next[y * nw + x] = tiles[y * width + x]
			nroad[y * nw + x] = roads[y * width + x]
	tiles = next
	roads = nroad
	width = nw
	height = nh
	gold_mines = _mines_that_fit(gold_mines)
	stone_mines = _mines_that_fit(stone_mines)
	var kept: Array = []
	for start in starts:
		var hx = int(start["hall_x"])
		var hy = int(start["hall_y"])
		var hw = int(start["hall_w"])
		var hh = int(start["hall_h"])
		if hx >= 0 and hy >= 0 and hx + hw <= width and hy + hh <= height:
			kept.append(start)
	starts = kept
	MapPaint.apply_mines(tiles, roads, width, height, gold_mines, stone_mines)
	rev += 1


func to_dict() -> Dictionary:
	MapPaint.apply_mines(tiles, roads, width, height, gold_mines, stone_mines)
	rev += 1
	return MapPaint.encode(id, width, height, timber_per_tree, tiles, roads, gold_mines, stone_mines, starts)


func to_json() -> String:
	return JSON.stringify(to_dict(), "\t")


static func from_text(text: String) -> Dictionary:
	var parsed = JSON.parse_string(text)
	if typeof(parsed) != TYPE_DICTIONARY:
		return {"ok": false, "error": "That file is not a map.", "doc": null, "baked": false}
	var def: Dictionary = parsed
	if MapPaint.is_painted(def):
		var decoded = MapPaint.decode(def)
		if not bool(decoded.get("ok", false)):
			return {"ok": false, "error": str(decoded.get("error", "Bad map.")), "doc": null, "baked": false}
		var doc := MapDocument.new()
		doc._apply_decoded(decoded)
		return {"ok": true, "error": "", "doc": doc, "baked": false}
	var copy := from_baked(def)
	return {"ok": true, "error": "", "doc": copy, "baked": true}


static func from_baked(def: Dictionary) -> MapDocument:
	var built: Dictionary = MapBuilder.build(def)
	var doc := MapDocument.new()
	doc.id = str(built.get("id", "map"))
	if not doc.id.ends_with("_copy"):
		doc.id += "_copy"
	doc.width = int(built["width"])
	doc.height = int(built["height"])
	doc.tiles = (built["terrain"] as PackedByteArray).duplicate()
	doc.roads = (built["road"] as PackedByteArray).duplicate()
	doc.gold_mines = (built["mines"] as Array).duplicate(true)
	doc.stone_mines = (built["stones"] as Array).duplicate(true)
	doc.starts = (built["starts"] as Array).duplicate(true)
	doc.timber_per_tree = int(built["timber_per_tree"])
	doc.rev = 1
	return doc


static func showcase() -> MapDocument:
	var doc := MapDocument.new()
	doc.blank(48, 48, "ford")
	doc.paint_rect(22, 2, 2, 44, SimConst.TILE_WATER)
	doc.paint_rect(10, 16, 4, 3, SimConst.TILE_WATER)
	doc.paint_rect(4, 6, 6, 5, SimConst.TILE_TREE)
	doc.paint_rect(36, 30, 7, 6, SimConst.TILE_TREE)
	doc.paint_rect(14, 8, 4, 3, SimConst.TILE_ROCK)
	doc.paint_rect(28, 36, 4, 3, SimConst.TILE_ROCK)
	doc.place_mine(false, 8, 24, 20000)
	doc.place_mine(false, 34, 16, 20000)
	doc.place_mine(true, 8, 36, 8000)
	doc.place_mine(true, 34, 20, 8000)
	doc.place_start(0, 4, 28, true)
	doc.place_start(1, 38, 8, true)
	doc.place_bridge(22, 23, 3)
	doc.paint_road_line(8, 30, 21, 23)
	doc.paint_road_line(24, 23, 38, 12)
	return doc


func validate() -> PackedStringArray:
	var problems := PackedStringArray()
	if starts.is_empty():
		problems.append("Add a start for every player.")
	var ids := {}
	for start in starts:
		var pid = int(start["player"])
		if pid > 3:
			problems.append("Player %d is past the 4 player limit." % [pid + 1])
		if ids.has(pid):
			problems.append("Player %d is listed twice." % [pid + 1])
		ids[pid] = true
		var hx = int(start["hall_x"])
		var hy = int(start["hall_y"])
		var hw = int(start.get("hall_w", HALL))
		var hh = int(start.get("hall_h", HALL))
		if hx < 0 or hy < 0 or hx + hw > width or hy + hh > height:
			problems.append("Player %d's hall is off the map." % [pid + 1])
			continue
		var on_grass = true
		for y in hh:
			for x in hw:
				if tile_at(hx + x, hy + y) != SimConst.TILE_GRASS:
					on_grass = false
		if not on_grass:
			problems.append("Player %d's hall is not on grass." % [pid + 1])
		var seeds = _ring_seeds(hx, hy, hw, hh)
		if seeds.is_empty():
			problems.append("Player %d has no ground for workers." % [pid + 1])
			continue
		var seen = _flood(seeds)
		if gold_mines.is_empty():
			pass
		elif not _reaches_rect(seen, gold_mines):
			problems.append("Player %d cannot reach a gold mine." % [pid + 1])
		if not _reaches_trees(seen):
			problems.append("Player %d cannot reach timber." % [pid + 1])
		if not stone_mines.is_empty() and not _reaches_rect(seen, stone_mines):
			problems.append("Player %d cannot reach a stone mine." % [pid + 1])
	if not ids.is_empty():
		var max_id = 0
		for key in ids.keys():
			max_id = maxi(max_id, int(key))
		for i in mini(max_id + 1, 4):
			if not ids.has(i):
				problems.append("Player %d has no start." % [i + 1])
	if gold_mines.is_empty():
		problems.append("Place at least one gold mine.")
	var trees = 0
	for tile in tiles:
		if int(tile) == SimConst.TILE_TREE:
			trees += 1
	if trees == 0:
		problems.append("Place some trees so workers can harvest timber.")
	for mine in gold_mines:
		if not _mine_fits(mine):
			problems.append("A gold mine sits off the map.")
	for mine in stone_mines:
		if not _mine_fits(mine):
			problems.append("A stone mine sits off the map.")
	return problems


func _flood(seeds: Array) -> PackedByteArray:
	var seen := PackedByteArray()
	seen.resize(width * height)
	var walk = _walk_grid()
	var stack: Array = []
	for seed in seeds:
		var s: Vector2i = seed
		var i = s.y * width + s.x
		if walk[i] != 0:
			continue
		seen[i] = 1
		stack.append(s)
	var dirs := [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1), Vector2i(1, 1), Vector2i(1, -1), Vector2i(-1, 1), Vector2i(-1, -1)]
	while stack.size() > 0:
		var p: Vector2i = stack.pop_back()
		for d in dirs:
			var step: Vector2i = d
			var nx = p.x + step.x
			var ny = p.y + step.y
			if not _inside(nx, ny):
				continue
			var ni = ny * width + nx
			if seen[ni] != 0 or walk[ni] != 0:
				continue
			if step.x != 0 and step.y != 0:
				if walk[p.y * width + nx] != 0 or walk[ny * width + p.x] != 0:
					continue
			seen[ni] = 1
			stack.append(Vector2i(nx, ny))
	return seen


func _walk_grid() -> PackedByteArray:
	var walk := PackedByteArray()
	walk.resize(width * height)
	for i in walk.size():
		walk[i] = 0 if int(tiles[i]) == SimConst.TILE_GRASS else 1
	for start in starts:
		var hx = int(start["hall_x"])
		var hy = int(start["hall_y"])
		var hw = int(start.get("hall_w", HALL))
		var hh = int(start.get("hall_h", HALL))
		for y in range(hy, hy + hh):
			for x in range(hx, hx + hw):
				if _inside(x, y):
					walk[y * width + x] = 1
	return walk


func _ring_seeds(hx: int, hy: int, hw: int, hh: int) -> Array:
	var walk = _walk_grid()
	var seeds: Array = []
	for y in range(hy - 1, hy + hh + 1):
		for x in range(hx - 1, hx + hw + 1):
			var inside = x >= hx and x < hx + hw and y >= hy and y < hy + hh
			if inside or not _inside(x, y):
				continue
			if walk[y * width + x] == 0:
				seeds.append(Vector2i(x, y))
	return seeds


func _reaches_rect(seen: PackedByteArray, mines: Array) -> bool:
	for mine in mines:
		var x0 = int(mine["x"])
		var y0 = int(mine["y"])
		var rw = int(mine["w"])
		var rh = int(mine["h"])
		for y in range(y0 - 1, y0 + rh + 1):
			for x in range(x0 - 1, x0 + rw + 1):
				var inside = x >= x0 and x < x0 + rw and y >= y0 and y < y0 + rh
				if inside or not _inside(x, y):
					continue
				if seen[y * width + x] != 0:
					return true
	return false


func _reaches_trees(seen: PackedByteArray) -> bool:
	for y in height:
		for x in width:
			if tile_at(x, y) != SimConst.TILE_TREE:
				continue
			for ny in range(y - 1, y + 2):
				for nx in range(x - 1, x + 2):
					if nx == x and ny == y:
						continue
					if _inside(nx, ny) and seen[ny * width + nx] != 0:
						return true
	return false


func _apply_decoded(decoded: Dictionary) -> void:
	id = str(decoded["id"])
	width = int(decoded["width"])
	height = int(decoded["height"])
	timber_per_tree = int(decoded["timber_per_tree"])
	tiles = (decoded["tiles"] as PackedByteArray).duplicate()
	roads = (decoded["roads"] as PackedByteArray).duplicate()
	gold_mines = (decoded["gold_mines"] as Array).duplicate(true)
	stone_mines = (decoded["stone_mines"] as Array).duplicate(true)
	starts = (decoded["starts"] as Array).duplicate(true)
	_undo = []
	_redo = []
	_stroke = false
	rev += 1


func _capture() -> Dictionary:
	return {
		"w": width,
		"h": height,
		"tiles": tiles.duplicate(),
		"roads": roads.duplicate(),
		"gold": gold_mines.duplicate(true),
		"stone": stone_mines.duplicate(true),
		"starts": starts.duplicate(true),
		"timber": timber_per_tree,
	}


func _restore(snap: Dictionary) -> void:
	width = int(snap["w"])
	height = int(snap["h"])
	tiles = (snap["tiles"] as PackedByteArray).duplicate()
	roads = (snap["roads"] as PackedByteArray).duplicate()
	gold_mines = (snap["gold"] as Array).duplicate(true)
	stone_mines = (snap["stone"] as Array).duplicate(true)
	starts = (snap["starts"] as Array).duplicate(true)
	timber_per_tree = int(snap["timber"])
	rev += 1


func _apply_cell(x: int, y: int, material: int) -> void:
	if not _inside(x, y):
		return
	if material == MAT_ERASE:
		var pid = _start_at(x, y)
		if pid >= 0:
			remove_start(pid)
			return
		_put(x, y, SimConst.TILE_GRASS)
		_set_road(x, y, 0)
		return
	if material == MAT_ROAD:
		if tile_at(x, y) == SimConst.TILE_GRASS:
			_set_road(x, y, 1)
		return
	var standing = _start_at(x, y)
	if standing >= 0 and material != SimConst.TILE_GRASS:
		remove_start(standing)
	_put(x, y, material)
	if material != SimConst.TILE_GRASS:
		_set_road(x, y, 0)


func _default_start(player: int) -> Dictionary:
	return {
		"player": player,
		"faction": FACTIONS[player % FACTIONS.size()],
		"hall_x": 0,
		"hall_y": 0,
		"hall_w": HALL,
		"hall_h": HALL,
		"gold": 2000,
		"timber": 1000,
		"stone": 400,
		"workers": 7,
		"enabled": player < 2,
	}


func _clear_pad(hx: int, hy: int, hw: int, hh: int) -> void:
	for y in range(hy - 2, hy + hh + 3):
		for x in range(hx - 2, hx + hw + 3):
			if not _inside(x, y):
				continue
			if _start_at(x, y) >= 0:
				continue
			var tile = tile_at(x, y)
			if tile == SimConst.TILE_WATER or tile == SimConst.TILE_GOLD or tile == SimConst.TILE_STONE:
				continue
			_put(x, y, SimConst.TILE_GRASS)
			_set_road(x, y, 0)


func _remove_mines_touching(x: int, y: int, rw: int, rh: int) -> void:
	var gold_hit: Array = []
	var stone_hit: Array = []
	for mine in gold_mines:
		if _rects_overlap(x, y, rw, rh, int(mine["x"]), int(mine["y"]), int(mine["w"]), int(mine["h"])):
			gold_hit.append(mine)
	for mine in stone_mines:
		if _rects_overlap(x, y, rw, rh, int(mine["x"]), int(mine["y"]), int(mine["w"]), int(mine["h"])):
			stone_hit.append(mine)
	for mine in gold_hit:
		_remove_mine(mine, false)
	for mine in stone_hit:
		_remove_mine(mine, true)


func _remove_mine(mine: Dictionary, stone: bool) -> void:
	var src: Array = stone_mines if stone else gold_mines
	var kept: Array = []
	for other in src:
		if int(other["x"]) == int(mine["x"]) and int(other["y"]) == int(mine["y"]) and int(other["w"]) == int(mine["w"]) and int(other["h"]) == int(mine["h"]):
			continue
		kept.append(other)
	if stone:
		stone_mines = kept
	else:
		gold_mines = kept
	var tile = SimConst.TILE_STONE if stone else SimConst.TILE_GOLD
	for y in range(int(mine["y"]), int(mine["y"]) + int(mine["h"])):
		for x in range(int(mine["x"]), int(mine["x"]) + int(mine["w"])):
			if _inside(x, y) and tile_at(x, y) == tile:
				_put(x, y, SimConst.TILE_GRASS)


func _mine_at(x: int, y: int) -> Dictionary:
	for mine in gold_mines:
		if _in_mine(x, y, mine):
			return {"mine": mine, "stone": false}
	for mine in stone_mines:
		if _in_mine(x, y, mine):
			return {"mine": mine, "stone": true}
	return {}


func _in_mine(x: int, y: int, mine: Dictionary) -> bool:
	return x >= int(mine["x"]) and y >= int(mine["y"]) and x < int(mine["x"]) + int(mine["w"]) and y < int(mine["y"]) + int(mine["h"])


func _start_at(x: int, y: int) -> int:
	for start in starts:
		var hx = int(start["hall_x"])
		var hy = int(start["hall_y"])
		var hw = int(start["hall_w"])
		var hh = int(start["hall_h"])
		if x >= hx and y >= hy and x < hx + hw and y < hy + hh:
			return int(start["player"])
	return -1


func _mine_fits(mine: Dictionary) -> bool:
	var x = int(mine["x"])
	var y = int(mine["y"])
	var rw = int(mine["w"])
	var rh = int(mine["h"])
	return x >= 0 and y >= 0 and x + rw <= width and y + rh <= height


func _mines_that_fit(mines: Array) -> Array:
	var kept: Array = []
	for mine in mines:
		if _mine_fits(mine):
			kept.append(mine)
	return kept


func _water_span(x: int, y: int, dx: int, dy: int) -> Vector2i:
	var back = 0
	var fx = x - dx
	var fy = y - dy
	while _inside(fx, fy) and tile_at(fx, fy) == SimConst.TILE_WATER:
		back += 1
		fx -= dx
		fy -= dy
	var fore = 0
	fx = x + dx
	fy = y + dy
	while _inside(fx, fy) and tile_at(fx, fy) == SimConst.TILE_WATER:
		fore += 1
		fx += dx
		fy += dy
	var origin = x if dx != 0 else y
	return Vector2i(origin - back, origin + fore)


func _rects_overlap(ax: int, ay: int, aw: int, ah: int, bx: int, by: int, bw: int, bh: int) -> bool:
	return ax < bx + bw and ax + aw > bx and ay < by + bh and ay + ah > by


func _put(x: int, y: int, tile: int) -> void:
	tiles[y * width + x] = tile


func _set_road(x: int, y: int, value: int) -> void:
	roads[y * width + x] = value


func _inside(x: int, y: int) -> bool:
	return x >= 0 and y >= 0 and x < width and y < height
