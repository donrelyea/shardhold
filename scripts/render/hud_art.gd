class_name HudArt
extends RefCounted

## Loads Option 2 HUD art from data/art/hud.json. Portraits and icons are
## resolved by filename so a later paint pass can drop in replacements.

const DOC_PATH := "res://data/art/hud.json"
const FILTER := CanvasItem.TEXTURE_FILTER_LINEAR

static var shared: HudArt

var doc: Dictionary = {}
var _tex: Dictionary = {}
var _half: Dictionary = {}
var _images: Dictionary = {}


static func get_shared() -> HudArt:
	if shared == null:
		shared = HudArt.new()
		shared.load_all()
	return shared


func load_all() -> void:
	doc = _read_json(DOC_PATH)
	_tex.clear()
	_half.clear()
	_images.clear()


func portrait_path(unit_id: String) -> String:
	var mapped = str(doc.get("portraits", {}).get(unit_id, ""))
	if mapped != "":
		return mapped
	return "res://art/ui/portraits/portrait_%s.png" % unit_id


func icon_path(icon_id: String) -> String:
	var mapped = str(doc.get("icons", {}).get(icon_id, ""))
	if mapped != "":
		return mapped
	if icon_id.begins_with("res_"):
		return "res://art/ui/icons/icon_%s.png" % icon_id
	if icon_id.begins_with("cmd_") or icon_id.begins_with("ability_") or icon_id.begins_with("upgrade_") or icon_id.begins_with("tech_"):
		return "res://art/ui/icons/icon_%s.png" % icon_id
	return "res://art/ui/icons/icon_%s.png" % icon_id


func panel_path(panel_name: String) -> String:
	var row = doc.get("panels", {}).get(panel_name, {})
	if typeof(row) == TYPE_DICTIONARY:
		var mapped = str(row.get("file", ""))
		if mapped != "":
			return mapped
	return "res://art/ui/panels/%s.png" % panel_name


func panel_margin(panel_name: String) -> PackedInt32Array:
	var row = doc.get("panels", {}).get(panel_name, {})
	var out = PackedInt32Array([8, 8, 8, 8])
	if typeof(row) == TYPE_DICTIONARY:
		var m = row.get("margin", [])
		if typeof(m) == TYPE_ARRAY and m.size() >= 4:
			out[0] = int(m[0])
			out[1] = int(m[1])
			out[2] = int(m[2])
			out[3] = int(m[3])
	return out


func has_portrait(unit_id: String) -> bool:
	return _image(portrait_path(unit_id)) != null


func has_icon(icon_id: String) -> bool:
	return _image(icon_path(icon_id)) != null


func portrait_texture(unit_id: String) -> Texture2D:
	return _texture(portrait_path(unit_id), false)


func icon_texture(icon_id: String) -> Texture2D:
	return _texture(icon_path(icon_id), false)


func panel_texture(panel_name: String, half_scale: bool = true) -> Texture2D:
	return _texture(panel_path(panel_name), half_scale)


func panel_style(panel_name: String, pad_l: float = 8.0, pad_t: float = 6.0, pad_r: float = 8.0, pad_b: float = 6.0) -> StyleBoxTexture:
	var box = StyleBoxTexture.new()
	box.texture = panel_texture(panel_name, true)
	var m = panel_margin(panel_name)
	box.texture_margin_left = m[0]
	box.texture_margin_top = m[1]
	box.texture_margin_right = m[2]
	box.texture_margin_bottom = m[3]
	box.content_margin_left = pad_l
	box.content_margin_top = pad_t
	box.content_margin_right = pad_r
	box.content_margin_bottom = pad_b
	box.draw_center = true
	return box


func apply_nine_patch(patch: NinePatchRect, panel_name: String) -> void:
	patch.texture = panel_texture(panel_name, true)
	var m = panel_margin(panel_name)
	patch.patch_margin_left = m[0]
	patch.patch_margin_top = m[1]
	patch.patch_margin_right = m[2]
	patch.patch_margin_bottom = m[3]
	patch.texture_filter = FILTER
	patch.mouse_filter = Control.MOUSE_FILTER_IGNORE


func button_icon_id(kind: String, id: String) -> String:
	if kind == "stop":
		return "cmd_stop"
	if kind == "attack":
		return "cmd_attack_move"
	if kind == "move":
		return "cmd_move"
	if kind == "build" or kind == "upgrade":
		return id
	if kind == "train":
		return id
	if kind == "ability":
		return "ability_" + id
	if kind == "research":
		if has_icon("upgrade_" + id):
			return "upgrade_" + id
		if has_icon("tech_" + id):
			return "tech_" + id
		if has_icon("ability_" + id):
			return "ability_" + id
		return id
	if kind == "sandbox" and id == "uproot":
		return "ability_uproot"
	if kind == "sandbox" and id == "root":
		return "ability_uproot"
	if kind == "sandbox" and id == "tunnel_enter":
		return "cmd_tunnel_enter"
	if kind == "sandbox" and id == "tunnel_emerge":
		return "cmd_tunnel_emerge"
	if kind == "sandbox" and id == "tunnel_travel":
		return "cmd_tunnel_travel"
	return id


func command_texture(kind: String, id: String) -> Texture2D:
	if kind == "train":
		var portrait = portrait_texture(id)
		if portrait != null:
			return portrait
		return icon_texture(id)
	var icon_id = button_icon_id(kind, id)
	var tex = icon_texture(icon_id)
	if tex != null:
		return tex
	if kind == "build" or kind == "upgrade":
		return icon_texture(id)
	return null


func _texture(path: String, half_scale: bool) -> Texture2D:
	if path == "":
		return null
	var key = path + ("|half" if half_scale else "|full")
	if half_scale and _half.has(key):
		return _half[key]
	if not half_scale and _tex.has(key):
		return _tex[key]
	var img = _image(path)
	if img == null:
		return null
	if half_scale:
		var scaled = img.duplicate()
		var w = maxi(1, int(scaled.get_width() / 2))
		var h = maxi(1, int(scaled.get_height() / 2))
		scaled.resize(w, h, Image.INTERPOLATE_BILINEAR)
		var half_tex = ImageTexture.create_from_image(scaled)
		_half[key] = half_tex
		return half_tex
	var tex = ImageTexture.create_from_image(img)
	_tex[key] = tex
	return tex


func _image(path: String) -> Image:
	if path == "":
		return null
	if _images.has(path):
		return _images[path]
	var img = _load_png(path)
	_images[path] = img
	return img


func _load_png(path: String) -> Image:
	if path == "":
		return null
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


func _read_json(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		return {}
	var parsed = JSON.parse_string(FileAccess.get_file_as_string(path))
	if typeof(parsed) != TYPE_DICTIONARY:
		return {}
	return parsed
