class_name MapPaint
extends RefCounted

## Exact tile grids for the map editor.
##
## Shipped maps omit "format" and stay on MapBuilder's procedural painter.
## A custom map sets "format" to "painted" and stores one character per tile.
## Gold and stone in the grid are rewritten from gold_mines and stone_mines.
## Those lists are the resource footprints the simulation spawns.
##
## Tile characters: . grass, ~ water, # rock, T tree, G gold, S stone.
## Road characters: . none, + road. A road is kept only on grass.
## A bridge is not its own tile. It is grass across a water gap of at most
## four tiles, which is the shape the view already draws as a deck.

const FORMAT := "painted"
const MIN_EDGE := 8
const MAX_EDGE := 256
const TILE_CHARS := ".~#TGS"


static func is_painted(def: Dictionary) -> bool:
	return str(def.get("format", "")) == FORMAT


static func encode(map_id: String, width: int, height: int, timber: int, tiles: PackedByteArray, roads: PackedByteArray, gold: Array, stone: Array, starts: Array) -> Dictionary:
	return {
		"id": map_id,
		"format": FORMAT,
		"width": width,
		"height": height,
		"timber_per_tree": timber,
		"tiles": _encode_tiles(tiles, width, height),
		"roads": _encode_roads(roads, width, height),
		"gold_mines": gold.duplicate(true),
		"stone_mines": stone.duplicate(true),
		"starts": starts.duplicate(true),
	}


static func decode(def: Dictionary) -> Dictionary:
	var width = int(def.get("width", 0))
	var height = int(def.get("height", 0))
	if width < MIN_EDGE or height < MIN_EDGE or width > MAX_EDGE or height > MAX_EDGE:
		return {"ok": false, "error": "Map size must be %d to %d tiles." % [MIN_EDGE, MAX_EDGE]}
	var rows: Variant = def.get("tiles", [])
	if typeof(rows) != TYPE_ARRAY or rows.size() != height:
		return {"ok": false, "error": "Tile rows do not match the height."}
	var tiles := PackedByteArray()
	tiles.resize(width * height)
	for y in height:
		var row = str(rows[y])
		if row.length() != width:
			return {"ok": false, "error": "Tile row %d should be %d characters." % [y + 1, width]}
		for x in width:
			var tile = TILE_CHARS.find(row[x])
			if tile < 0:
				return {"ok": false, "error": "Unknown tile '%s' at row %d column %d." % [row[x], y + 1, x + 1]}
			tiles[y * width + x] = tile
	var roads := PackedByteArray()
	roads.resize(width * height)
	var road_rows: Variant = def.get("roads", [])
	if typeof(road_rows) == TYPE_ARRAY and road_rows.size() > 0:
		if road_rows.size() != height:
			return {"ok": false, "error": "Road rows do not match the height."}
		for y in height:
			var row = str(road_rows[y])
			if row.length() != width:
				return {"ok": false, "error": "Road row %d should be %d characters." % [y + 1, width]}
			for x in width:
				var ch = row[x]
				if ch == "+" or ch == "1":
					roads[y * width + x] = 1
				elif ch == "." or ch == "0":
					roads[y * width + x] = 0
				else:
					return {"ok": false, "error": "Unknown road '%s' at row %d column %d." % [ch, y + 1, x + 1]}
	var gold = _mines(def.get("gold_mines", []))
	var stone = _mines(def.get("stone_mines", []))
	apply_mines(tiles, roads, width, height, gold, stone)
	return {
		"ok": true,
		"error": "",
		"id": str(def.get("id", "map")),
		"width": width,
		"height": height,
		"timber_per_tree": maxi(1, int(def.get("timber_per_tree", 80))),
		"tiles": tiles,
		"roads": roads,
		"gold_mines": gold,
		"stone_mines": stone,
		"starts": _starts(def.get("starts", [])),
	}


static func apply_mines(tiles: PackedByteArray, roads: PackedByteArray, width: int, height: int, gold: Array, stone: Array) -> void:
	for i in tiles.size():
		if tiles[i] == SimConst.TILE_GOLD or tiles[i] == SimConst.TILE_STONE:
			tiles[i] = SimConst.TILE_GRASS
			roads[i] = 0
	_stamp(tiles, roads, width, height, gold, SimConst.TILE_GOLD)
	_stamp(tiles, roads, width, height, stone, SimConst.TILE_STONE)
	for i in tiles.size():
		if tiles[i] != SimConst.TILE_GRASS:
			roads[i] = 0


static func _encode_tiles(tiles: PackedByteArray, width: int, height: int) -> Array:
	var rows: Array = []
	for y in height:
		var row := ""
		for x in width:
			var tile = int(tiles[y * width + x])
			if tile < 0 or tile >= TILE_CHARS.length():
				tile = SimConst.TILE_GRASS
			row += TILE_CHARS[tile]
		rows.append(row)
	return rows


static func _encode_roads(roads: PackedByteArray, width: int, height: int) -> Array:
	var rows: Array = []
	for y in height:
		var row := ""
		for x in width:
			row += "+" if roads[y * width + x] != 0 else "."
		rows.append(row)
	return rows


static func _stamp(tiles: PackedByteArray, roads: PackedByteArray, width: int, height: int, mines: Array, tile_value: int) -> void:
	for mine in mines:
		var x0 = int(mine["x"])
		var y0 = int(mine["y"])
		for y in range(y0, y0 + int(mine["h"])):
			for x in range(x0, x0 + int(mine["w"])):
				if x < 0 or y < 0 or x >= width or y >= height:
					continue
				var i = y * width + x
				tiles[i] = tile_value
				roads[i] = 0


static func _mines(raw: Variant) -> Array:
	var out: Array = []
	if typeof(raw) != TYPE_ARRAY:
		return out
	for item in raw:
		if typeof(item) != TYPE_DICTIONARY:
			continue
		out.append({
			"x": int(item.get("x", 0)),
			"y": int(item.get("y", 0)),
			"w": maxi(1, int(item.get("w", 2))),
			"h": maxi(1, int(item.get("h", 2))),
			"amount": maxi(0, int(item.get("amount", 0))),
		})
	return out


static func _starts(raw: Variant) -> Array:
	var out: Array = []
	if typeof(raw) != TYPE_ARRAY:
		return out
	for item in raw:
		if typeof(item) != TYPE_DICTIONARY:
			continue
		out.append({
			"player": int(item.get("player", 0)),
			"faction": str(item.get("faction", "human")),
			"hall_x": int(item.get("hall_x", 0)),
			"hall_y": int(item.get("hall_y", 0)),
			"hall_w": int(item.get("hall_w", 4)),
			"hall_h": int(item.get("hall_h", 4)),
			"gold": int(item.get("gold", 2000)),
			"timber": int(item.get("timber", 1000)),
			"stone": int(item.get("stone", 400)),
			"workers": int(item.get("workers", 7)),
			"enabled": bool(item.get("enabled", true)),
		})
	return out
