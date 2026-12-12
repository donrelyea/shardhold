class_name MapBuilder
extends RefCounted

## Paints the test map from data. No RNG — the same JSON always yields the same tiles.

static func build(def: Dictionary) -> Dictionary:
	var w = int(def["width"])
	var h = int(def["height"])
	var terrain = PackedByteArray()
	terrain.resize(w * h)
	terrain.fill(SimConst.TILE_GRASS)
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
				if x >= 0 and x < w and terrain[y * w + x] != SimConst.TILE_WATER:
					terrain[y * w + x] = SimConst.TILE_WATER
				elif x >= 0 and x < w:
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
	for pond in def.get("ponds", []):
		_fill_rect(terrain, w, h, int(pond[0]), int(pond[1]), int(pond[2]), int(pond[3]), SimConst.TILE_WATER, false)
	for rock in def.get("rocks", []):
		_fill_if(terrain, w, h, int(rock[0]), int(rock[1]), int(rock[2]), int(rock[3]), SimConst.TILE_ROCK, SimConst.TILE_GRASS)
	for forest in def.get("forests", []):
		_fill_if(terrain, w, h, int(forest[0]), int(forest[1]), int(forest[2]), int(forest[3]), SimConst.TILE_TREE, SimConst.TILE_GRASS)
	var mines: Array = []
	var stones: Array = []
	for mine in def.get("gold_mines", []):
		var mx = int(mine["x"])
		var my = int(mine["y"])
		var mw = int(mine["w"])
		var mh = int(mine["h"])
		_fill_rect(terrain, w, h, mx, my, mw, mh, SimConst.TILE_GOLD, true)
		mines.append({
			"x": mx,
			"y": my,
			"w": mw,
			"h": mh,
			"amount": int(mine["amount"]),
		})
	for mine in def.get("stone_mines", []):
		var sx = int(mine["x"])
		var sy = int(mine["y"])
		var sw = int(mine["w"])
		var sh = int(mine["h"])
		_fill_rect(terrain, w, h, sx, sy, sw, sh, SimConst.TILE_STONE, true)
		stones.append({"x": sx, "y": sy, "w": sw, "h": sh, "amount": int(mine["amount"])})
	for start in def.get("starts", []):
		var hx = int(start["hall_x"])
		var hy = int(start["hall_y"])
		var hw = int(start.get("hall_w", 3))
		var hh = int(start.get("hall_h", 3))
		# Clear a pad so the hall, its workers, and a nearby barracks sit on grass.
		_clear_pad(terrain, w, h, hx, hy, hw, hh)
	return {
		"width": w,
		"height": h,
		"terrain": terrain,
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


static func _fill_if(terrain: PackedByteArray, w: int, h: int, x0: int, y0: int, rw: int, rh: int, value: int, only: int) -> void:
	for y in range(y0, y0 + rh):
		for x in range(x0, x0 + rw):
			if x < 0 or y < 0 or x >= w or y >= h:
				continue
			var i = y * w + x
			if terrain[i] == only:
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
