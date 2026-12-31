class_name SpriteLib
extends RefCounted

## Loads art manifests and sheets. Pixel data comes from a PNG if that file
## exists, otherwise from ProcArt in the same rectangle layout.
## Nothing in here is faction-specific drawing. Team color is a mask mix.

static var shared: SpriteLib

var units: Dictionary = {}
var buildings: Dictionary = {}
var fx: Dictionary = {}
var terrain: Dictionary = {}
var organic: Dictionary = {}
var decals_doc: Dictionary = {}
var ui: Dictionary = {}
var _sheets: Dictionary = {}
var _tinted: Dictionary = {}
var _fx_tex: Dictionary = {}
var _terrain_tex: Texture2D
var _organic_tex: Texture2D
var _ui_tex: Texture2D
var _legacy_tiles: Dictionary = {}
var _organic_tiles: Dictionary = {}
var _legacy_image: Image
var _organic_image: Image
var _decal_image: Image
var _painter: ProcArt = ProcArt.new()


static func get_shared() -> SpriteLib:
	if shared == null:
		shared = SpriteLib.new()
		shared.load_all()
	return shared


func load_all() -> void:
	units = _load_dir("res://data/art/units")
	buildings = _load_dir("res://data/art/buildings")
	fx = _load_dir("res://data/art/fx")
	terrain = _read_json("res://data/art/terrain.json")
	organic = _read_json("res://data/art/terrain_organic.json")
	decals_doc = _read_json("res://data/art/decals.json")
	ui = _read_json("res://data/art/ui.json")
	_index_terrain()


func unit_spec(type_id: String) -> Dictionary:
	return units.get(type_id, {})


func building_spec(type_id: String) -> Dictionary:
	return buildings.get(type_id, {})


func fx_spec(fx_id: String) -> Dictionary:
	return fx.get(fx_id, {})


func direction_name(dx: int, dy: int, fallback: String) -> String:
	if dx == 0 and dy == 0:
		return fallback
	var ang = atan2(float(dy), float(dx))
	var bin = int(round(ang / (PI / 4.0)))
	bin = posmod(bin, 8)
	var names = ["e", "se", "s", "sw", "w", "nw", "n", "ne"]
	return names[bin]


func direction_index(spec: Dictionary, dir_name: String) -> int:
	var dirs: Array = spec.get("directions", ["s"])
	var found = dirs.find(dir_name)
	if found < 0:
		return 0
	return int(found)


func frame_count(spec: Dictionary, anim: String) -> int:
	var anims: Dictionary = spec.get("animations", {})
	if not anims.has(anim):
		return 1
	return int(anims[anim].get("frames", 1))


func anim_fps(spec: Dictionary, anim: String) -> int:
	var anims: Dictionary = spec.get("animations", {})
	if not anims.has(anim):
		return 8
	return int(anims[anim].get("fps", 8))


func frame_region(spec: Dictionary, anim: String, dir_index: int, frame: int) -> Rect2:
	var size = frame_size_of(spec, anim)
	var fw = int(size.x)
	var fh = int(size.y)
	var count = frame_count(spec, anim)
	var f = frame % maxi(1, count)
	if f < 0:
		f = 0
	return Rect2(f * fw, dir_index * fh, fw, fh)


## Unit-wide frame_size and pivot apply to every animation. An animation may
## override either, so a larger death cell can keep the same foot point.
func pivot_of(spec: Dictionary, anim: String = "") -> Vector2:
	var p = _anim_metric(spec, anim, "pivot", spec.get("pivot", [0, 0]))
	return Vector2(float(p[0]), float(p[1]))


func frame_size_of(spec: Dictionary, anim: String = "") -> Vector2:
	var s = _anim_metric(spec, anim, "frame_size", spec.get("frame_size", [32, 32]))
	return Vector2(float(s[0]), float(s[1]))


## World pixels per source pixel. Painted buildings, and the Human, Orc,
## Goblin, Elf, and Dwarf idle, walk, and action sheets, set 1.0 so a source pixel lands on one
## screen pixel at zoom 1. An animation may set its own scale and pivot.
## The pivot is the ground point in that cell, so a larger attack or death
## frame stays planted on the same foot. Sheets that omit the scale were
## painted for the 32 px grid and are nearest-upscaled. The view multiplies
## the pivot by this scale.
func render_scale_of(spec: Dictionary, anim: String = "") -> float:
	if spec.is_empty():
		return 1.0
	var raw = null
	if anim != "":
		var info: Dictionary = spec.get("animations", {}).get(anim, {})
		if info.has("render_scale"):
			raw = info["render_scale"]
	if raw == null and spec.has("render_scale"):
		raw = spec["render_scale"]
	if raw == null:
		return float(SimConst.VISUAL_SCALE)
	var s = float(raw)
	if s <= 0.0:
		return 1.0
	return s


## Optional overlay scale. When a unit sets chrome_scale, the selection ring,
## health bar, team flag, and click pick follow that number instead of the
## idle cell width. Units that omit it keep the old cell-based chrome.
func chrome_scale_of(spec: Dictionary) -> float:
	if spec.is_empty() or not spec.has("chrome_scale"):
		return 0.0
	var s = float(spec["chrome_scale"])
	if s <= 0.0:
		return 0.0
	return s


func fx_frame(layer: Dictionary, time_sec: float) -> int:
	var fps = maxi(1, int(layer.get("fps", 10)))
	var step = int(time_sec * float(fps))
	if step < 0:
		step = 0
	var order: Array = layer.get("order", [])
	if not order.is_empty():
		return int(order[posmod(step, order.size())])
	var frames = maxi(1, int(layer.get("frames", 1)))
	return step % frames


func fx_region(layer: Dictionary, frame: int) -> Rect2:
	var size = layer.get("frame_size", [32, 32])
	var fw = int(size[0])
	var fh = int(size[1])
	var frames = maxi(1, int(layer.get("frames", 1)))
	var f = posmod(frame, frames)
	return Rect2(f * fw, 0, fw, fh)


func fx_texture(layer: Dictionary) -> Texture2D:
	var path = str(layer.get("file", ""))
	if path == "":
		return null
	if _fx_tex.has(path):
		return _fx_tex[path]
	var img = _load_png(path)
	if img == null:
		return null
	var tex = ImageTexture.create_from_image(img)
	_fx_tex[path] = tex
	return tex


func _anim_metric(spec: Dictionary, anim: String, key: String, fallback):
	if anim != "":
		var info: Dictionary = spec.get("animations", {}).get(anim, {})
		if info.has(key):
			return info[key]
	return fallback


func sheet_texture(spec: Dictionary, anim: String, team: Color) -> Texture2D:
	if spec.is_empty():
		return null
	var use = anim
	if not spec.get("animations", {}).has(use):
		use = "idle"
	var channel = str(spec.get("team_color", {}).get("channel", "r"))
	var key = "%s|%s|%02x%02x%02x" % [str(spec.get("id", "")), use, int(team.r * 255), int(team.g * 255), int(team.b * 255)]
	if channel == "none":
		key = "%s|%s|none" % [str(spec.get("id", "")), use]
	if _tinted.has(key):
		return _tinted[key]
	var pair = _anim_images(spec, use)
	var tinted = pair["image"]
	if channel != "none":
		tinted = _apply_team(pair["image"], pair["mask"], team, channel)
	var tex = ImageTexture.create_from_image(tinted)
	_tinted[key] = tex
	return tex


func terrain_texture() -> Texture2D:
	if _terrain_tex != null:
		return _terrain_tex
	var loaded = _load_png(str(terrain.get("file", "")))
	var img = loaded
	if img == null:
		img = _painter.paint_terrain(terrain)
	_terrain_tex = ImageTexture.create_from_image(img)
	return _terrain_tex


func terrain_rect(tile_name: String) -> Rect2:
	var tile = _terrain_record(tile_name)
	if tile.is_empty():
		return Rect2()
	return Rect2(float(tile["x"]), float(tile["y"]), float(tile["w"]), float(tile["h"]))


func terrain_anchor(tile_name: String) -> String:
	var tile = _terrain_record(tile_name)
	if tile.is_empty():
		return "top"
	return str(tile.get("anchor", "top"))


func terrain_pivot(tile_name: String) -> Vector2:
	var tile = _terrain_record(tile_name)
	if tile.is_empty():
		return Vector2.ZERO
	if tile.has("pivot"):
		var p = tile["pivot"]
		return Vector2(float(p[0]), float(p[1]))
	return Vector2(float(tile["w"]) * 0.5, float(tile["h"]))


func terrain_has_pivot(tile_name: String) -> bool:
	return _terrain_record(tile_name).has("pivot")


## World pixels per source pixel for cells on the terrain sheet. A 64 px
## sheet is already at TILE_PX, so gold mines draw at 1.0. A 32 px sheet
## is still nearest-doubled.
func terrain_world_scale() -> float:
	var tile = int(terrain.get("tile_size", SimConst.ART_PX))
	if tile <= 0:
		return float(SimConst.VISUAL_SCALE)
	return float(SimConst.TILE_PX) / float(tile)


func decal_list() -> Array:
	return decals_doc.get("decals", [])


func decal_image() -> Image:
	if _decal_image != null:
		return _decal_image
	var loaded = _load_png(str(decals_doc.get("file", "")))
	if loaded == null:
		return null
	_ensure_rgba(loaded)
	_decal_image = loaded
	return _decal_image


## Organic names win. Anything missing there still comes from the locked terrain sheet.
func terrain_sheet_image(tile_name: String) -> Image:
	if _organic_tiles.has(tile_name):
		if _organic_image == null:
			organic_texture()
		return _organic_image
	if _legacy_image == null:
		var tex = terrain_texture()
		if tex == null:
			return null
		_legacy_image = tex.get_image()
		_ensure_rgba(_legacy_image)
	return _legacy_image


func organic_texture() -> Texture2D:
	if _organic_tex != null:
		return _organic_tex
	var loaded = _load_png(str(organic.get("file", "")))
	if loaded == null:
		push_error("Organic terrain sheet missing: %s" % str(organic.get("file", "")))
		return null
	_ensure_rgba(loaded)
	_organic_image = loaded
	_organic_tex = ImageTexture.create_from_image(loaded)
	return _organic_tex


func _index_terrain() -> void:
	_legacy_tiles.clear()
	_organic_tiles.clear()
	for tile in terrain.get("tiles", []):
		_legacy_tiles[str(tile.get("name", ""))] = tile
	for tile in organic.get("tiles", []):
		_organic_tiles[str(tile.get("name", ""))] = tile


func _terrain_record(tile_name: String) -> Dictionary:
	if _organic_tiles.has(tile_name):
		return _organic_tiles[tile_name]
	return _legacy_tiles.get(tile_name, {})


func _ensure_rgba(img: Image) -> void:
	if img != null and img.get_format() != Image.FORMAT_RGBA8:
		img.convert(Image.FORMAT_RGBA8)


func ui_texture() -> Texture2D:
	if _ui_tex != null:
		return _ui_tex
	var loaded = _load_png(str(ui.get("file", "")))
	var img = loaded
	if img == null:
		img = _painter.paint_ui(ui)
	_ui_tex = ImageTexture.create_from_image(img)
	return _ui_tex


func ui_rect(item_name: String) -> Rect2:
	for item in ui.get("items", []):
		if str(item.get("name", "")) == item_name:
			return Rect2(float(item["x"]), float(item["y"]), float(item["w"]), float(item["h"]))
	return Rect2()


func ui_atlas(item_name: String) -> AtlasTexture:
	var atlas = AtlasTexture.new()
	atlas.atlas = ui_texture()
	atlas.region = ui_rect(item_name)
	return atlas


func cursor_image(item_name: String) -> Image:
	var tex = ui_texture()
	var src: Image = tex.get_image()
	var rect = ui_rect(item_name)
	return src.get_region(Rect2i(int(rect.position.x), int(rect.position.y), int(rect.size.x), int(rect.size.y)))


func cursor_hotspot(item_name: String) -> Vector2:
	var spots: Dictionary = ui.get("hotspots", {})
	if not spots.has(item_name):
		return Vector2.ZERO
	var pair = spots[item_name]
	return Vector2(float(pair[0]), float(pair[1]))


func panel_margin() -> int:
	return int(ui.get("panel_margin", 8))


func _anim_images(spec: Dictionary, anim: String) -> Dictionary:
	var key = "%s|%s" % [str(spec.get("id", "")), anim]
	if _sheets.has(key):
		return _sheets[key]
	var info: Dictionary = spec["animations"][anim]
	var color_img = _load_png(str(info.get("file", "")))
	var mask_img = _load_png(str(info.get("mask", "")))
	if color_img != null and mask_img == null:
		mask_img = Image.create(color_img.get_width(), color_img.get_height(), false, Image.FORMAT_RGBA8)
		mask_img.fill(Color(0, 0, 0, 0))
	if color_img == null or mask_img == null:
		var painted = _painter.paint_anims(spec)
		var anims: Dictionary = spec.get("animations", {})
		for anim_name in painted.keys():
			var anim_info: Dictionary = anims.get(anim_name, {})
			if _load_png(str(anim_info.get("file", ""))) != null:
				continue
			var slot = "%s|%s" % [str(spec.get("id", "")), str(anim_name)]
			if not _sheets.has(slot):
				_sheets[slot] = painted[anim_name]
		if _sheets.has(key):
			return _sheets[key]
		color_img = _blank_fallback(spec, anim)
		mask_img = _blank_fallback(spec, anim)
	var pair = {"image": color_img, "mask": mask_img}
	_sheets[key] = pair
	return pair


func _blank_fallback(spec: Dictionary, anim: String) -> Image:
	var size = frame_size_of(spec, anim)
	var fw = int(size.x)
	var fh = int(size.y)
	var frames = frame_count(spec, anim)
	var rows = spec.get("directions", ["s"]).size()
	var img = Image.create(fw * frames, fh * rows, false, Image.FORMAT_RGBA8)
	img.fill(Color(0.4, 0.3, 0.2, 1))
	return img


func _apply_team(img: Image, mask: Image, team: Color, channel: String) -> Image:
	var out = img.duplicate()
	if mask == null or channel == "none":
		return out
	var w = mini(out.get_width(), mask.get_width())
	var h = mini(out.get_height(), mask.get_height())
	for y in h:
		for x in w:
			var sample = mask.get_pixel(x, y)
			var amount = sample.r
			if channel == "g":
				amount = sample.g
			elif channel == "b":
				amount = sample.b
			elif channel == "a":
				amount = sample.a
			if amount <= 0.004:
				continue
			var base = out.get_pixel(x, y)
			var mixed = base.lerp(Color(team.r, team.g, team.b, base.a), amount)
			mixed.a = base.a
			out.set_pixel(x, y, mixed)
	return out


func _load_dir(path: String) -> Dictionary:
	var out = {}
	var dir = DirAccess.open(path)
	if dir == null:
		return out
	for name in dir.get_files():
		if not str(name).ends_with(".json"):
			continue
		var spec = _read_json(path + "/" + str(name))
		if typeof(spec) != TYPE_DICTIONARY:
			continue
		# The shared building fire library is not a projectile sheet.
		if str(spec.get("kind", "")) == "fx_library":
			continue
		out[str(spec.get("id", name))] = spec
	return out


func _read_json(path: String):
	if not FileAccess.file_exists(path):
		return {}
	var parsed = JSON.parse_string(FileAccess.get_file_as_string(path))
	if typeof(parsed) != TYPE_DICTIONARY:
		return {}
	return parsed


func _load_png(path: String) -> Image:
	if path == "":
		return null
	# Prefer the imported texture so a packed export still has the pixels.
	# Image.load on a res:// PNG warns, and does not survive export.
	if ResourceLoader.exists(path):
		var res = load(path)
		if res is Texture2D:
			var from_tex = (res as Texture2D).get_image()
			if from_tex != null:
				return from_tex
	if not FileAccess.file_exists(path):
		return null
	var img = Image.new()
	var err = img.load(path)
	if err != OK:
		return null
	return img
