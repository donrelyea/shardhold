class_name ProcArt
extends RefCounted

## Paints sheets in the layout described by an art manifest.
## Used only when the PNG named in the manifest is not in the project.
## The renderer never calls this directly; SpriteLib does.

func paint_anims(spec: Dictionary) -> Dictionary:
	var kind = str(spec.get("kind", ""))
	var out = {}
	var anims: Dictionary = spec.get("animations", {})
	for name in anims.keys():
		var sheet = _paint_anim(spec, str(name), kind)
		out[str(name)] = sheet
	return out


func paint_terrain(spec: Dictionary) -> Image:
	var max_x = 1
	var max_y = 1
	for tile in spec.get("tiles", []):
		max_x = maxi(max_x, int(tile["x"]) + int(tile["w"]))
		max_y = maxi(max_y, int(tile["y"]) + int(tile["h"]))
	var img = Image.create(max_x, max_y, false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))
	for tile in spec.get("tiles", []):
		var rect = Rect2i(int(tile["x"]), int(tile["y"]), int(tile["w"]), int(tile["h"]))
		_paint_terrain_cell(img, rect, str(tile["name"]))
	return img


func paint_ui(spec: Dictionary) -> Image:
	var img = Image.create(160, 96, false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))
	for item in spec.get("items", []):
		var rect = Rect2i(int(item["x"]), int(item["y"]), int(item["w"]), int(item["h"]))
		_paint_ui_cell(img, rect, str(item["name"]))
	return img


func _paint_anim(spec: Dictionary, anim: String, kind: String) -> Dictionary:
	var info: Dictionary = spec["animations"][anim]
	var size = info.get("frame_size", spec["frame_size"])
	var fw = int(size[0])
	var fh = int(size[1])
	var frames = int(info["frames"])
	var dirs: Array = spec.get("directions", ["s"])
	var rows = dirs.size()
	var img = Image.create(fw * frames, fh * rows, false, Image.FORMAT_RGBA8)
	var mask = Image.create(fw * frames, fh * rows, false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))
	mask.fill(Color(0, 0, 0, 0))
	for r in rows:
		var mirrored = _mirrored(str(dirs[r]))
		var face = _face_for(str(dirs[r]))
		for f in frames:
			var cell = _blank(fw, fh)
			var cell_mask = _blank(fw, fh)
			if kind == "unit":
				_paint_unit(cell, cell_mask, spec, face, anim, f)
			elif kind == "building":
				_paint_building(cell, cell_mask, spec, anim, f)
			else:
				_paint_fx(cell, str(spec.get("id", "")), anim, f)
			if mirrored:
				cell.flip_x()
				cell_mask.flip_x()
			img.blit_rect(cell, Rect2i(0, 0, fw, fh), Vector2i(f * fw, r * fh))
			mask.blit_rect(cell_mask, Rect2i(0, 0, fw, fh), Vector2i(f * fw, r * fh))
	return {"image": img, "mask": mask}


func _mirrored(dir_name: String) -> bool:
	return dir_name == "w" or dir_name == "sw" or dir_name == "nw"


func _face_for(dir_name: String) -> String:
	if dir_name == "n" or dir_name == "nw":
		return "back" if dir_name == "n" else "b34"
	if dir_name == "e" or dir_name == "w":
		return "side"
	if dir_name == "se" or dir_name == "sw":
		return "f34"
	return "front"


func _blank(w: int, h: int) -> Image:
	var img = Image.create(w, h, false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))
	return img


func _box(img: Image, mask: Image, x: int, y: int, w: int, h: int, col: Color, team: bool) -> void:
	if w < 1 or h < 1:
		return
	var rect = Rect2i(x, y, w, h)
	img.fill_rect(rect, col)
	if team and mask != null:
		mask.fill_rect(rect, Color(1, 0, 0, 1))


func _part(img: Image, mask: Image, x: int, y: int, w: int, h: int, col: Color, team: bool) -> void:
	_box(img, null, x, y, w, h, Color(0.07, 0.05, 0.04, 1), false)
	if w > 2 and h > 2:
		_box(img, mask, x + 1, y + 1, w - 2, h - 2, col, team)
	else:
		_box(img, mask, x, y, w, h, col, team)


func _pal(faction: String) -> Dictionary:
	if faction == "orc":
		return {"cloth": Color("6e2c24"), "trim": Color("e4d2a4"), "metal": Color("8d9288"), "skin": Color("5f8f3c"), "hair": Color("1c1a16"), "roof": Color("8a2418"), "wall": Color("6a5040"), "wood": Color("3d2c1c"), "accent": Color("c4b070")}
	if faction == "elf":
		return {"cloth": Color("2f6b52"), "trim": Color("e6e2c2"), "metal": Color("c5d0c0"), "skin": Color("f3d7b8"), "hair": Color("d2b15e"), "roof": Color("8eae86"), "wall": Color("f3ead4"), "wood": Color("8d7348"), "accent": Color("b7d4a8")}
	if faction == "dwarf":
		return {"cloth": Color("8a4e2c"), "trim": Color("e2b84a"), "metal": Color("c5ccd4"), "skin": Color("e4b494"), "hair": Color("b04a22"), "roof": Color("b45a32"), "wall": Color("8e928c"), "wood": Color("5c3c24"), "accent": Color("d4c4a0")}
	if faction == "goblin":
		return {"cloth": Color("6a6828"), "trim": Color("d06028"), "metal": Color("a09070"), "skin": Color("c2d05e"), "hair": Color("2a2418"), "roof": Color("c8a020"), "wall": Color("6e6a42"), "wood": Color("5a4030"), "accent": Color("d8d070")}
	return {"cloth": Color("3a5e9a"), "trim": Color("d4b45e"), "metal": Color("d5dbe3"), "skin": Color("e8c09a"), "hair": Color("6b3a1f"), "roof": Color("2e4f88"), "wall": Color("e4dccb"), "wood": Color("7a5230"), "accent": Color("f0e2b0")}


func _paint_unit(img: Image, mask: Image, spec: Dictionary, face: String, anim: String, frame: int) -> void:
	var role = str(spec.get("role", ""))
	var faction = str(spec.get("faction", ""))
	var id = str(spec.get("id", ""))
	var pal = _pal(faction)
	_box(img, null, 12, 40, 24, 5, Color(0, 0, 0, 0.35), false)
	if anim == "death" and frame >= 3:
		_paint_corpse(img, mask, pal, frame)
		return
	var drop = 0
	if anim == "death":
		drop = frame * 4
	var stride = 0
	if anim == "walk":
		var cycle = [-3, -1, 1, 3, 1, -1]
		stride = int(cycle[frame % 6])
	var bob = 0
	if anim == "idle" and frame % 2 == 1:
		bob = 1
	if id.find("gasbag") >= 0:
		_paint_gasbag(img, mask, pal, frame, anim)
		return
	if role == "siege":
		_paint_siege(img, mask, pal, face, frame, anim)
		return
	if role == "cavalry":
		_paint_mount(img, mask, pal, face, stride, drop)
	var reach = 0
	if anim == "attack":
		reach = frame * 3
	_paint_body(img, mask, pal, faction, role, face, stride, bob + drop, reach)


func _paint_corpse(img: Image, mask: Image, pal: Dictionary, frame: int) -> void:
	var wide = 26 + frame
	_part(img, mask, 8, 34, wide, 8, pal["cloth"], true)
	_part(img, null, 10, 32, 8, 6, pal["skin"], false)
	_part(img, null, 18, 36, 6, 4, pal["metal"], false)


func _paint_body(img: Image, mask: Image, pal: Dictionary, faction: String, role: String, face: String, stride: int, bob: int, reach: int) -> void:
	var y = bob
	var side = face == "side" or face == "f34" or face == "b34"
	var back = face == "back" or face == "b34"
	if role != "cavalry":
		_part(img, null, 16 + stride, 32 + y, 6, 12, Color("2a2420"), false)
		_part(img, null, 26 - stride, 32 + y, 6, 12, Color("2a2420"), false)
		_part(img, null, 16 + stride, 42 + y, 6, 3, Color("1a1410"), false)
		_part(img, null, 26 - stride, 42 + y, 6, 3, Color("1a1410"), false)
	var torso_y = 20 + y
	if role == "cavalry":
		torso_y = 14 + y
	_part(img, mask, 16, torso_y, 16, 14, pal["cloth"], true)
	_part(img, null, 16, torso_y, 16, 3, pal["trim"], false)
	if not back:
		_paint_head(img, pal, faction, 18, torso_y - 10, face)
	else:
		_part(img, null, 18, torso_y - 10, 12, 10, pal["hair"], false)
		if faction == "elf":
			_part(img, null, 14, torso_y - 6, 4, 3, pal["skin"], false)
			_part(img, null, 30, torso_y - 6, 4, 3, pal["skin"], false)
	_paint_weapon(img, mask, pal, role, face, torso_y, reach, side, back)


func _paint_head(img: Image, pal: Dictionary, faction: String, x: int, y: int, face: String) -> void:
	_part(img, null, x, y, 12, 10, pal["skin"], false)
	_part(img, null, x + 1, y - 3, 10, 4, pal["hair"], false)
	if faction == "dwarf":
		_part(img, null, x + 1, y + 6, 10, 6, pal["hair"], false)
	if faction == "orc" and face != "back":
		_part(img, null, x - 1, y + 6, 3, 3, Color("e8e4d8"), false)
		_part(img, null, x + 10, y + 6, 3, 3, Color("e8e4d8"), false)
	if faction == "elf":
		_part(img, null, x - 3, y + 2, 4, 3, pal["skin"], false)
		_part(img, null, x + 11, y + 2, 4, 3, pal["skin"], false)
	if faction == "goblin":
		_part(img, null, x - 4, y + 1, 5, 4, pal["skin"], false)
		_part(img, null, x + 11, y + 1, 5, 4, pal["skin"], false)
	if face == "side":
		_box(img, null, x + 8, y + 3, 2, 2, Color("1a140f"), false)
	elif face != "back":
		_box(img, null, x + 3, y + 3, 2, 2, Color("1a140f"), false)
		_box(img, null, x + 8, y + 3, 2, 2, Color("1a140f"), false)


func _paint_weapon(img: Image, mask: Image, pal: Dictionary, role: String, face: String, torso_y: int, reach: int, side: bool, back: bool) -> void:
	var metal = pal["metal"]
	var wood = pal["wood"]
	if role == "worker":
		_part(img, null, 32 + reach, torso_y + 2, 3, 14, wood, false)
		_part(img, null, 28 + reach, torso_y, 10, 4, metal, false)
		return
	if role == "pike":
		var lean = 0 if back else -8
		_part(img, null, 30, torso_y + lean, 2, 26, wood, false)
		_part(img, null, 28, torso_y + lean - 4, 6, 5, metal, false)
		return
	if role == "ranged":
		_part(img, null, 33 + reach, torso_y - 2, 2, 16, wood, false)
		_part(img, null, 30 + reach, torso_y + 4, 8, 2, wood, false)
		return
	if role == "caster" or role == "healer":
		_part(img, null, 32 + reach, torso_y - 6, 3, 22, wood, false)
		var glow = Color("7ec8e3") if role == "caster" else Color("f4f4f4")
		_part(img, null, 30 + reach, torso_y - 8, 7, 5, glow, false)
		return
	if role == "elite":
		_part(img, mask, 8, torso_y - 12, 4, 16, pal["trim"], true)
		_part(img, null, 6, torso_y - 2, 8, 3, metal, false)
	if role == "infantry" or role == "elite" or role == "cavalry":
		if not back:
			_part(img, mask, 8, torso_y + 1, 8, 12, pal["trim"], true)
			_part(img, null, 9, torso_y + 2, 6, 9, metal, false)
		_part(img, null, 32 + reach, torso_y - 2, 3, 14 - reach / 2, metal, false)
		return
	_part(img, null, 32, torso_y, 8, 3, metal, false)


func _paint_mount(img: Image, mask: Image, pal: Dictionary, face: String, stride: int, drop: int) -> void:
	var y = 26 + drop
	var col = pal["cloth"].darkened(0.25)
	if face == "side" or face == "f34" or face == "b34":
		_part(img, null, 6, y, 30, 10, col, false)
		_part(img, null, 30, y - 6, 10, 8, col, false)
		_part(img, null, 8 + stride, y + 8, 4, 8, Color("2a2420"), false)
		_part(img, null, 24 - stride, y + 8, 4, 8, Color("2a2420"), false)
	else:
		_part(img, null, 10, y, 28, 12, col, false)
		_part(img, null, 12 + stride, y + 10, 5, 7, Color("2a2420"), false)
		_part(img, null, 30 - stride, y + 10, 5, 7, Color("2a2420"), false)
	_part(img, mask, 18, y - 2, 10, 3, pal["trim"], true)


func _paint_siege(img: Image, mask: Image, pal: Dictionary, face: String, frame: int, anim: String) -> void:
	var kick = 0
	if anim == "attack":
		kick = frame * 2
	var wood = pal["wood"]
	_part(img, null, 6, 22, 32, 12, wood, false)
	_part(img, null, 10, 14 - kick, 18, 10, wood.lightened(0.08), false)
	_part(img, mask, 16, 10 - kick, 8, 5, pal["trim"], true)
	_part(img, null, 8, 34, 7, 7, Color("2a2420"), false)
	_part(img, null, 30, 34, 7, 7, Color("2a2420"), false)
	if face != "back":
		_part(img, null, 18, 16, 5, 5, pal["skin"], false)


func _paint_gasbag(img: Image, mask: Image, pal: Dictionary, frame: int, anim: String) -> void:
	var bob = 0
	if anim == "walk" or anim == "idle":
		bob = 1 if frame % 2 == 0 else -1
	_part(img, mask, 8, 6 + bob, 32, 22, pal["cloth"], true)
	_part(img, null, 14, 10 + bob, 8, 6, pal["skin"], false)
	_part(img, null, 26, 10 + bob, 8, 6, pal["skin"], false)
	_part(img, null, 18, 28 + bob, 12, 8, pal["wood"], false)
	if anim == "attack":
		_part(img, null, 16, 36, 16, 6, Color("e07030"), false)


func _paint_building(img: Image, mask: Image, spec: Dictionary, anim: String, frame: int) -> void:
	var faction = str(spec.get("faction", ""))
	if faction == "human" or faction == "orc":
		_paint_roster_building(img, mask, spec, anim, frame)
		return
	var role = str(spec.get("role", ""))
	var pal = _pal(faction)
	var w = img.get_width()
	var h = img.get_height()
	var bx = 8
	var by = 22
	var bw = w - 16
	var bh = h - 28
	_box(img, null, bx, by + bh - 6, bw, 8, Color(0, 0, 0, 0.28), false)
	if anim == "construct" and frame == 0:
		_box(img, null, bx, by + bh - 8, bw, 8, Color("6a5434"), false)
		_part(img, null, bx + 2, by + 8, 4, bh - 8, pal["wood"], false)
		_part(img, null, bx + bw - 6, by + 8, 4, bh - 8, pal["wood"], false)
		_part(img, null, bx + bw / 2, by + 4, 3, bh, pal["wood"], false)
		return
	if anim == "construct" and frame == 1:
		_draw_walls(img, mask, pal, role, bx, by + bh / 2, bw, bh / 2, false)
		return
	var ruined = anim == "damaged"
	_draw_walls(img, mask, pal, role, bx, by, bw, bh, true)
	if ruined:
		_box(img, null, bx + 6, by + 8, 8, 6, Color(0.08, 0.07, 0.06, 0.85), false)
		_box(img, null, bx + bw - 16, by + 4, 7, 5, Color(0.08, 0.07, 0.06, 0.75), false)
		var flame = Color("e07020") if frame % 2 == 0 else Color("f0c040")
		_box(img, null, bx + bw / 2 - 3, by - 10, 6, 8, flame, false)
		_box(img, null, bx + 10, by - 6, 4, 5, flame.darkened(0.1), false)


func _paint_roster_building(img: Image, mask: Image, spec: Dictionary, anim: String, frame: int) -> void:
	var role = str(spec.get("role", ""))
	var orc = str(spec.get("faction", "")) == "orc"
	var w = img.get_width()
	var h = img.get_height()
	var bx = 8
	var by = 22
	var bw = w - 16
	var bh = h - 28
	_box(img, null, bx + 2, by + bh - 4, bw - 4, 6, Color(0, 0, 0, 0.35), false)
	if anim == "construct" and frame == 0:
		_roster_foundation(img, orc, bx, by + bh - 8, bw)
		return
	var roof = true
	var partial = false
	if anim == "construct" and frame == 1:
		by += bh / 2
		bh = bh / 2
		roof = false
	elif anim == "construct":
		partial = true
	_roster_body(img, mask, role, orc, bx, by, bw, bh, roof, partial)
	if anim == "damaged":
		_box(img, null, bx + 4, by + 6, 7, 5, Color(0.08, 0.06, 0.05, 0.9), false)
		_box(img, null, bx + bw - 12, by + 2, 6, 4, Color(0.08, 0.06, 0.05, 0.8), false)
		var flame = Color("e07020") if frame % 2 == 0 else Color("f0c040")
		_box(img, null, bx + bw / 2 - 3, by - 8, 6, 8, flame, false)
		_box(img, null, bx + 8, by - 4, 4, 5, flame.darkened(0.15), false)
		if orc:
			_box(img, null, bx + bw - 6, by - 6, 2, 7, Color("1a1614"), false)


func _roster_foundation(img: Image, orc: bool, x: int, y: int, w: int) -> void:
	if orc:
		_box(img, null, x, y, w, 6, Color("3a2c20"), false)
		_box(img, null, x + 3, y - 8, 2, 10, Color("2a2016"), false)
		_box(img, null, x + w - 6, y - 5, 2, 8, Color("2a2016"), false)
		return
	_box(img, null, x, y, w, 6, Color("c8c2b4"), false)
	_box(img, null, x, y, w, 2, Color("8a5a32"), false)
	_box(img, null, x + 4, y + 2, 4, 3, Color("e4dfd4"), false)
	_box(img, null, x + w - 8, y + 2, 4, 3, Color("e4dfd4"), false)


func _roster_body(img: Image, mask: Image, role: String, orc: bool, x: int, y: int, w: int, h: int, roof: bool, partial: bool) -> void:
	if role == "palisade":
		_roster_stakes(img, orc, x, y, w, h)
		return
	if role == "stone_wall":
		_roster_wall(img, orc, x, y, w, h)
		return
	if role == "gate":
		_roster_gate(img, mask, orc, x, y, w, h, roof)
		return
	if role.ends_with("tower") or role == "mage_tower":
		_roster_tower(img, mask, role, orc, x, y, w, h, roof, partial)
		return
	if role == "farm":
		_roster_farm(img, mask, orc, x, y, w, h, roof)
		return
	if orc:
		_orc_logs(img, x, y, w, h)
	else:
		_human_stone(img, x, y, w, h)
	_roster_door(img, orc, x, y, w, h)
	if roof and role != "farm":
		var rh = 10 if partial else 16
		if orc:
			_orc_roof(img, mask, x, y - rh, w, rh, role == "town_hall" or role == "keep" or role == "citadel")
		else:
			_human_roof(img, mask, x - 2, y - rh, w + 4, rh, true)
		if role == "keep" or role == "citadel" or role == "town_hall":
			_roster_hall_crown(img, mask, role, orc, x, y, w)
	_roster_signature(img, mask, role, orc, x, y, w, h, roof, partial)


func _human_stone(img: Image, x: int, y: int, w: int, h: int) -> void:
	_box(img, null, x, y, w, h, Color("e6e1d4"), false)
	var i = 5
	while i < h:
		_box(img, null, x, y + i, w, 1, Color("c9c1b2"), false)
		i += 6
	_box(img, null, x, y, 3, h, Color("7a4e2a"), false)
	_box(img, null, x + w - 3, y, 3, h, Color("7a4e2a"), false)


func _orc_logs(img: Image, x: int, y: int, w: int, h: int) -> void:
	_box(img, null, x, y, w, h, Color("24180f"), false)
	var i = 0
	while i < h:
		var sag = 2 if (i / 5) % 2 == 0 else 0
		_box(img, null, x + sag, y + i, w - sag, 3, Color("5a3c26"), false)
		i += 5
	_box(img, null, x + 1, y, 2, h, Color("1a120c"), false)


func _roster_door(img: Image, orc: bool, x: int, y: int, w: int, h: int) -> void:
	var dw = maxi(6, w / 7)
	var wood = Color("3a2416") if orc else Color("6b4428")
	_box(img, null, x + w / 2 - dw / 2, y + h / 2, dw, h / 2, wood, false)
	if orc:
		_box(img, null, x + w / 2 - 2, y + h / 2 - 6, 4, 4, Color("e6dcc8"), false)


func _human_roof(img: Image, mask: Image, x: int, y: int, w: int, rh: int, banner: bool) -> void:
	_stepped_roof(img, Color("2c4d86"), x, y, w, rh)
	_box(img, null, x, y + rh - 3, w, 3, Color("f7f4ee"), false)
	if banner:
		_box(img, null, x + w / 2 - 1, y - 8, 2, 10, Color("7a4e2a"), false)
		_box(img, mask, x + w / 2 + 1, y - 8, 8, 5, Color("f4f7fb"), true)


func _orc_roof(img: Image, mask: Image, x: int, y: int, w: int, rh: int, banner: bool) -> void:
	_stepped_roof(img, Color("6a2018"), x + 4, y + 2, w - 3, rh)
	_box(img, null, x + 6, y + rh - 2, w / 2, 3, Color("14100e"), false)
	_box(img, null, x + 8, y - 3, 2, 7, Color("1a1614"), false)
	_box(img, null, x + w - 12, y - 1, 2, 6, Color("1a1614"), false)
	if banner:
		_box(img, null, x + w / 3, y - 6, 2, 8, Color("2a2016"), false)
		_box(img, mask, x + w / 3 + 2, y - 6, 7, 4, Color("e6dcc8"), true)


func _roster_hall_crown(img: Image, mask: Image, role: String, orc: bool, x: int, y: int, w: int) -> void:
	var stone = Color("4a3424") if orc else Color("e6e1d4")
	var roof = Color("6a2018") if orc else Color("2c4d86")
	_box(img, null, x + 8, y - 18, 12, 20, stone, false)
	_box(img, null, x + 6, y - 22, 16, 5, roof, false)
	_box(img, mask, x + 20, y - 20, 8, 4, Color("ffffff"), true)
	if role == "keep" or role == "citadel":
		_box(img, null, x + w - 22, y - 18, 14, 20, stone, false)
		_box(img, null, x + w - 24, y - 22, 18, 5, roof, false)
	if role == "citadel":
		_box(img, null, x + w / 2 - 8, y - 22, 16, 24, stone, false)
		_box(img, null, x + w / 2 - 10, y - 22, 20, 6, roof, false)
		_box(img, mask, x + w / 2 + 8, y - 20, 8, 4, Color("ffffff"), true)
		if orc:
			_box(img, null, x + 4, y - 8, 2, 10, Color("1a1614"), false)
			_box(img, null, x + w - 6, y - 6, 2, 10, Color("1a1614"), false)


func _roster_stakes(img: Image, orc: bool, x: int, y: int, w: int, h: int) -> void:
	var wood = Color("5a3c26") if orc else Color("b08958")
	var step = 5 if orc else 4
	var i = 0
	while i < w:
		var extra = 0
		if orc and (i / step) % 2 == 0:
			extra = 6
		_box(img, null, x + i, y + 2 - extra, 3, h - 2 + extra, wood, false)
		if not orc:
			_box(img, null, x + i, y + 2 - extra, 3, 2, Color("e6dcc8"), false)
		i += step


func _roster_wall(img: Image, orc: bool, x: int, y: int, w: int, h: int) -> void:
	if orc:
		_box(img, null, x, y + 4, w, h - 4, Color("5c564e"), false)
		_box(img, null, x + 2, y, 4, 8, Color("3a3834"), false)
		_box(img, null, x + w - 5, y + 2, 3, 6, Color("2a2824"), false)
		_box(img, null, x + w / 2, y - 4, 2, 8, Color("1a1614"), false)
		return
	_box(img, null, x, y + 4, w, h - 4, Color("d9d3c6"), false)
	_box(img, null, x + 2, y, 5, 6, Color("cfc8b8"), false)
	_box(img, null, x + w - 7, y, 5, 6, Color("cfc8b8"), false)
	_box(img, null, x, y + 4, w, 2, Color("f7f4ee"), false)


func _roster_gate(img: Image, mask: Image, orc: bool, x: int, y: int, w: int, h: int, roof: bool) -> void:
	if orc:
		_orc_logs(img, x, y, w, h)
		_box(img, null, x + w / 2 - 4, y + h / 3, 8, h / 2, Color("1a120c"), false)
		_box(img, null, x + w / 2 - 3, y + h / 3 - 4, 6, 4, Color("e6dcc8"), false)
	else:
		_human_stone(img, x, y, w, h)
		_box(img, null, x + w / 2 - 5, y + h / 3, 10, h / 2, Color("3a2416"), false)
		_box(img, null, x + w / 2 - 1, y + h / 3, 2, h / 2, Color("8a9098"), false)
	if roof:
		if orc:
			_orc_roof(img, mask, x, y - 10, w, 10, true)
		else:
			_human_roof(img, mask, x - 1, y - 12, w + 2, 12, true)


func _roster_farm(img: Image, mask: Image, orc: bool, x: int, y: int, w: int, h: int, roof: bool) -> void:
	_box(img, null, x, y + h / 2, w, h / 2, Color("6a8a32"), false)
	_box(img, null, x + 2, y + h / 2 + 3, w - 4, 2, Color("c2a050"), false)
	if orc:
		_orc_logs(img, x + w / 5, y + h / 5, w / 2, h / 2)
		_box(img, null, x + w / 2, y + 4, w / 3, 3, Color("6a2018"), false)
		_box(img, null, x + 2, y + h - 6, 3, 6, Color("2a2016"), false)
	else:
		_human_stone(img, x + 2, y + h / 4, w - 8, h / 2)
		if roof:
			_human_roof(img, mask, x, y + h / 4 - 12, w - 4, 12, true)
		_box(img, null, x, y + h / 2, 2, h / 2, Color("b08958"), false)
		_box(img, null, x + w - 2, y + h / 2, 2, h / 2, Color("b08958"), false)


func _roster_tower(img: Image, mask: Image, role: String, orc: bool, x: int, y: int, w: int, h: int, roof: bool, partial: bool) -> void:
	var stone = Color("4a3424") if orc else Color("e6e1d4")
	var lean = 3 if orc else 0
	var shaft_w = 12
	var extra = 16
	if role == "watchtower":
		shaft_w = 10
		extra = 18
	elif role == "arrow_tower":
		shaft_w = 14
		extra = 14
	elif role == "bombard_tower":
		shaft_w = 16
		extra = 4
	elif role == "arcane_tower" or role == "mage_tower":
		shaft_w = 10
		extra = 22
	if partial:
		extra = extra / 2
	var sx = x + (w - shaft_w) / 2 + lean
	var sy = y - extra
	_box(img, null, sx, sy, shaft_w, h + extra, stone, false)
	if not orc:
		_box(img, null, sx, sy, shaft_w, 2, Color("f7f4ee"), false)
		_box(img, null, sx + 2, sy + 8, shaft_w - 4, 2, Color("2c4d86"), false)
	else:
		_box(img, null, sx - 2, sy + 4, 2, 8, Color("1a1614"), false)
		_box(img, null, sx + shaft_w, sy + 6, 2, 7, Color("1a1614"), false)
	if role == "watchtower":
		_box(img, null, sx - 1, sy - 3, shaft_w + 2, 3, stone, false)
		if roof:
			_box(img, mask, sx + shaft_w / 2, sy - 8, 6, 4, Color("ffffff"), true)
	elif role == "arrow_tower":
		_box(img, null, sx - 3, sy + 2, shaft_w + 6, 4, Color("7a4e2a") if not orc else Color("3a2416"), false)
		_box(img, null, sx + 2, sy + 10, 2, 4, Color("1a1614"), false)
		_box(img, null, sx + shaft_w - 4, sy + 10, 2, 4, Color("1a1614"), false)
	elif role == "bombard_tower":
		_box(img, null, sx + shaft_w - 2, sy + h / 2, 10, 4, Color("2a2c30"), false)
		_box(img, null, sx + shaft_w + 6, sy + h / 2, 3, 4, Color("1a1c20"), false)
		_box(img, null, sx + 2, sy + 4, shaft_w - 4, 3, Color("6a2018") if orc else Color("2c4d86"), false)
	elif role == "arcane_tower" or role == "mage_tower":
		var gem = Color("7ec8e3") if not orc else Color("c04028")
		_box(img, null, sx + shaft_w / 2 - 3, sy - 8, 6, 8, gem, false)
		if roof:
			_box(img, mask, sx - 2, sy + 2, 4, 3, Color("ffffff"), true)
	if orc and roof:
		_box(img, null, sx + shaft_w / 2 - 2, sy - 2, 4, 3, Color("e6dcc8"), false)


func _roster_signature(img: Image, mask: Image, role: String, orc: bool, x: int, y: int, w: int, h: int, roof: bool, _partial: bool) -> void:
	if role == "blacksmith":
		var cx = x + w - 16
		if orc:
			_box(img, null, cx + 3, y - 14, 6, 16, Color("2a2824"), false)
			_box(img, null, cx + 1, y - 18, 8, 5, Color("1a1a1a"), false)
			_box(img, null, cx + 4, y - 8, 3, 4, Color("3a3a3a"), false)
		else:
			_box(img, null, cx, y - 20, 8, 22, Color("c8c2b4"), false)
			_box(img, null, cx - 2, y - 22, 12, 4, Color("8a8680"), false)
		_box(img, null, x + w / 2 - 4, y + h / 2, 12, 6, Color("e07020"), false)
		_box(img, null, x + 8, y + h - 10, 12, 5, Color("6a6e74"), false)
	elif role == "lumber_mill":
		_box(img, null, x + 4, y + h / 2, w / 2, 4, Color("8a5a32"), false)
		_box(img, null, x + 6, y + h / 2 - 5, w / 3, 4, Color("c4a06a"), false)
		_box(img, null, x + w / 2 + 2, y + h / 3, 8, 8, Color("c8ccd0"), false)
		_box(img, null, x + w / 2 + 4, y + h / 3 + 3, 4, 2, Color("8a9098"), false)
		if orc:
			_box(img, null, x + 4, y + 4, 3, 8, Color("e6dcc8"), false)
	elif role == "archery":
		_box(img, null, x + w - 16, y + 6, 10, 12, Color("f4f1ea"), false)
		_box(img, null, x + w - 13, y + 9, 4, 6, Color("a82828"), false)
		_box(img, null, x + w - 12, y + 11, 2, 2, Color("f0d056"), false)
		_box(img, null, x + 4, y + h / 2, 8, 2, Color("6b4428"), false)
		if orc:
			_box(img, null, x + 2, y + 2, w / 3, 3, Color("6a2018"), false)
	elif role == "barracks" or role == "elite_hall":
		_box(img, null, x + 5, y + h / 2, 2, h / 3, Color("c8ccd4"), false)
		_box(img, null, x + 8, y + h / 2 + 2, 2, h / 3, Color("8a3030") if orc else Color("2c4d86"), false)
		if roof:
			_box(img, mask, x + 4, y + 2, 10, 4, Color("ffffff"), true)
	elif role == "stable":
		_box(img, null, x + 4, y + h / 2, w / 3, h / 2 - 2, Color(0.12, 0.09, 0.06, 0.7), false)
		_box(img, null, x + w - 14, y + h / 3, 8, 8, Color("c8ccd4") if not orc else Color("e6dcc8"), false)
	elif role == "market":
		_box(img, mask, x + 3, y + 4, w - 6, 5, Color("ffffff"), true)
		_box(img, null, x + 6, y + h / 2, 6, 5, Color("c4a06a"), false)
		_box(img, null, x + w - 14, y + h / 2 + 2, 6, 4, Color("8a5a32"), false)
	elif role == "temple":
		_box(img, null, x + w / 2 - 4, y + 6, 8, 10, Color("f7f4ee") if not orc else Color("e6dcc8"), false)
		_box(img, null, x + w / 2 - 1, y + 4, 2, 12, Color("d4b45e"), false)
	elif role == "siege":
		_box(img, null, x + w - 16, y - 8, 3, 18, Color("6b4428"), false)
		_box(img, null, x + w - 22, y - 8, 12, 3, Color("6b4428"), false)
		_box(img, null, x + 6, y + h - 8, 10, 5, Color("5c564e"), false)
	elif role == "storehouse":
		_box(img, null, x + 4, y + h / 2, 8, 6, Color("c4a06a"), false)
		_box(img, null, x + 14, y + h / 2 + 2, 8, 5, Color("8a5a32"), false)
		_box(img, null, x + w - 14, y + h / 2, 8, 7, Color("6b4428"), false)
	elif role == "mage_tower":
		pass


func _roster_damage(img: Image, _orc: bool, _x: int, _y: int) -> void:
	pass


func _draw_walls(img: Image, mask: Image, pal: Dictionary, role: String, x: int, y: int, w: int, h: int, with_roof: bool) -> void:
	if role == "palisade":
		for i in range(0, w, 6):
			_part(img, null, x + i, y + 4, 4, h - 4, pal["wood"].lightened(0.12), false)
		return
	if role == "stone_wall" or role == "gate":
		_part(img, null, x, y + 2, w, h - 2, Color("8a8884"), false)
		_box(img, null, x, y + 2, w, 4, Color("b4b2ac"), false)
		if role == "gate":
			_part(img, null, x + w / 3, y + h / 3, w / 3, h / 2, pal["wood"].darkened(0.15), false)
		return
	if role.ends_with("tower") or role == "mage_tower":
		var shaft_w = maxi(10, w * 2 / 5)
		var sx = x + (w - shaft_w) / 2
		_part(img, null, sx, y - 16, shaft_w, h + 16, pal["wall"], false)
		_box(img, null, sx, y - 16, shaft_w, 4, pal["wall"].lightened(0.15), false)
		if with_roof:
			_part(img, null, sx - 3, y - 22, shaft_w + 6, 6, pal["roof"], false)
			_part(img, mask, sx + shaft_w / 2 - 2, y - 30, 4, 10, pal["trim"], true)
		if role == "bombard_tower" or role == "arcane_tower" or role == "arrow_tower":
			_part(img, null, sx + 2, y + 4, shaft_w - 4, 4, pal["metal"], false)
		return
	if role == "farm":
		_box(img, null, x, y + h / 3, w, h * 2 / 3, Color("6a8a32"), false)
		_box(img, null, x + 2, y + h / 3 + 2, w - 4, 2, Color("c2a050"), false)
		_part(img, null, x + w / 2, y, 8, h / 2, pal["wood"], false)
		_part(img, mask, x + w / 2 - 1, y - 6, 10, 6, pal["trim"], true)
		return
	_part(img, null, x, y, w, h, pal["wall"], false)
	_box(img, null, x, y, w, 4, pal["wall"].lightened(0.16), false)
	_box(img, null, x, y + h - 5, w, 5, pal["wall"].darkened(0.18), false)
	var door_w = maxi(6, w / 6)
	_part(img, null, x + w / 2 - door_w / 2, y + h / 2, door_w, h / 2, pal["wood"].darkened(0.1), false)
	if w > 28:
		_part(img, null, x + 6, y + h / 4, 6, 6, Color("8ec4d8"), false)
		_part(img, null, x + w - 12, y + h / 4, 6, 6, Color("8ec4d8"), false)
	if role == "lumber_mill":
		_part(img, null, x + 4, y + h / 2, w - 8, 4, pal["wood"].darkened(0.05), false)
		_part(img, null, x + 6, y + h / 2 - 6, w / 3, 5, pal["wood"].lightened(0.12), false)
		_part(img, null, x + w / 2, y + h / 3, 3, h / 3, Color("c8c8c4"), false)
	if role == "blacksmith":
		_part(img, null, x + w - 14, y - 14, 8, 16, Color("5a5a58"), false)
		_box(img, null, x + w - 12, y + h / 3, 6, 4, Color("e07020"), false)
	if role == "barracks" or role == "elite_hall":
		_part(img, null, x + 4, y + h / 2, 3, h / 3, pal["metal"], false)
		_part(img, null, x + 8, y + h / 2 - 4, 3, h / 3, pal["wood"], false)
	if role == "stable":
		_box(img, null, x + 4, y + h / 2, w / 3, h / 2 - 2, Color(0.15, 0.12, 0.08, 0.65), false)
	if role == "market":
		_part(img, mask, x + 4, y + 4, w - 8, 5, pal["trim"], true)
	if role == "temple":
		_part(img, null, x + w / 2 - 5, y + h / 5, 10, 10, pal["accent"], false)
	if role == "siege":
		_part(img, null, x + w - 10, y - 18, 4, 20, pal["wood"], false)
		_part(img, null, x + w - 18, y - 18, 16, 3, pal["wood"], false)
	if with_roof and role != "farm":
		_stepped_roof(img, pal["roof"], x - 2, y - 16, w + 4, 16)
		_part(img, mask, x + w / 2 - 3, y - 26, 6, 12, pal["trim"], true)
		if role == "keep" or role == "citadel" or role == "town_hall":
			_part(img, null, x + w / 5, y - 28, 8, 20, pal["wall"], false)
			_part(img, null, x + w / 5 - 2, y - 32, 12, 5, pal["roof"], false)
		if role == "citadel":
			_part(img, null, x + w * 3 / 5, y - 24, 8, 16, pal["wall"], false)


func _stepped_roof(img: Image, col: Color, x: int, y: int, w: int, h: int) -> void:
	for i in h:
		var inset = i * w / (h * 3)
		_box(img, null, x + inset, y + i, w - inset * 2, 1, col, false)


func _paint_fx(img: Image, id: String, _anim: String, frame: int) -> void:
	if id == "arrow":
		_part(img, null, 4, 11, 16, 2, Color("c8b48a"), false)
		_part(img, null, 16, 9, 5, 6, Color("d0d4dc"), false)
	elif id == "bolt":
		_part(img, null, 2, 10, 18, 4, Color("8a5a32"), false)
		_part(img, null, 16, 8, 6, 8, Color("d8dce4"), false)
	elif id == "boulder":
		_part(img, null, 4, 4, 16, 16, Color("6a6864"), false)
		_box(img, null, 7, 7, 5, 4, Color("8a8680"), false)
	elif id == "orb":
		var glow = Color("7ec8e3") if frame % 2 == 0 else Color("d0f0ff")
		_part(img, null, 6, 6, 12, 12, glow, false)
	elif id == "spark":
		var c = Color("f0d56a") if frame % 2 == 0 else Color("fff6d0")
		_box(img, null, 10, 4, 4, 16, c, false)
		_box(img, null, 4, 10, 16, 4, c, false)
	elif id == "blast":
		var rad = 4 + frame * 3
		_part(img, null, 12 - rad / 2, 12 - rad / 2, rad, rad, Color("e07020"), false)
		_box(img, null, 10, 10, 4, 4, Color("f8e0a0"), false)


func _paint_terrain_cell(img: Image, rect: Rect2i, name: String) -> void:
	var x = rect.position.x
	var y = rect.position.y
	var w = rect.size.x
	var h = rect.size.y
	if name.begins_with("grass"):
		_box(img, null, x, y, w, h, Color("3f6b34"), false)
		var n = 0
		var tail = name.substr(name.length() - 1, 1)
		if tail.is_valid_int():
			n = int(tail)
		_box(img, null, x + 4, y + 6 + n, 6, 3, Color("4e7c40"), false)
		_box(img, null, x + 18, y + 16, 7, 3, Color("2f5528"), false)
		_box(img, null, x + 10, y + 22, 4, 3, Color("6a8a38"), false)
		_box(img, null, x + 24, y + 20, 3, 5, Color("2a4a24"), false)
		if n == 2 or n == 4:
			_box(img, null, x + 22, y + 8, 3, 3, Color("d0c060"), false)
			_box(img, null, x + 8, y + 14, 2, 2, Color("e07070"), false)
		if n == 3:
			_box(img, null, x + 14, y + 8, 8, 2, Color("2f5528"), false)
			_box(img, null, x + 6, y + 18, 3, 4, Color("4e7c40"), false)
		if n >= 3:
			_box(img, null, x + 20, y + 24, 5, 2, Color("6a8a38"), false)
	elif name == "dirt":
		_box(img, null, x, y, w, h, Color("8a6a3c"), false)
		_box(img, null, x + 6, y + 8, 8, 3, Color("6e522c"), false)
		_box(img, null, x + 16, y + 18, 10, 3, Color("a88448"), false)
	elif name == "road":
		_box(img, null, x, y, w, h, Color("9a7848"), false)
		_box(img, null, x, y + 6, w, 2, Color("c4a46a"), false)
		_box(img, null, x, y + 22, w, 2, Color("6e522c"), false)
		_box(img, null, x + 4, y + 12, 6, 2, Color("7a5a34"), false)
		_box(img, null, x + 18, y + 14, 8, 2, Color("b89058"), false)
		_box(img, null, x + 10, y + 4, 3, 2, Color("5c4630"), false)
	elif name.begins_with("water"):
		var deep = name.ends_with("1")
		var mid = name.ends_with("2")
		var base = Color("17486a")
		if deep:
			base = Color("12384f")
		elif mid:
			base = Color("1d5c78")
		_box(img, null, x, y, w, h, base, false)
		var ripple = 4 if deep else 0
		if mid:
			ripple = 8
		_box(img, null, x + 2, y + 6 + ripple, 18, 2, Color("8ec8dc"), false)
		_box(img, null, x + 8, y + 16, 16, 2, Color("0e3044"), false)
		_box(img, null, x + 12, y + 24, 10, 1, Color("d4eef4"), false)
	elif name.begins_with("rock"):
		_box(img, null, x, y, w, h, Color("4a5240"), false)
		if name.ends_with("1"):
			_part(img, null, x + 2, y + 10, 18, 14, Color("6a6862"), false)
			_part(img, null, x + 14, y + 4, 14, 16, Color("3e3c38"), false)
			_box(img, null, x + 18, y + 6, 6, 3, Color("8a8882"), false)
		else:
			_part(img, null, x + 4, y + 8, 14, 12, Color("7a7872"), false)
			_part(img, null, x + 16, y + 14, 12, 10, Color("4a4844"), false)
			_box(img, null, x + 6, y + 10, 5, 3, Color("9a9892"), false)
	elif name == "gold":
		_box(img, null, x, y, w, h, Color("5a5044"), false)
		_part(img, null, x + 4, y + 6, 24, 18, Color("6a5a40"), false)
		_box(img, null, x + 8, y + 10, 14, 6, Color("f0d056"), false)
		_box(img, null, x + 12, y + 16, 8, 8, Color("1a140c"), false)
		_box(img, null, x + 6, y + 8, 4, 3, Color("ffe080"), false)
	elif name == "stone":
		_box(img, null, x, y, w, h, Color("3e463c"), false)
		_part(img, null, x + 2, y + 14, 16, 10, Color("9aa098"), false)
		_part(img, null, x + 12, y + 6, 16, 14, Color("7a8078"), false)
		_box(img, null, x + 4, y + 18, 10, 2, Color("c8c4bc"), false)
		_box(img, null, x + 16, y + 8, 8, 2, Color("5c605c"), false)
	elif name == "bridge":
		_box(img, null, x, y, w, h, Color("6a4a2c"), false)
		for i in range(0, w, 6):
			_box(img, null, x + i, y, 1, h, Color("3a2814"), false)
		_box(img, null, x, y, w, 3, Color("c4a060"), false)
		_box(img, null, x, y + h - 3, w, 3, Color("c4a060"), false)
	elif name.begins_with("shore"):
		_paint_shore(img, x, y, w, h, name)
	elif name.begins_with("tree"):
		_box(img, null, x + 13, y + 28, 6, 16, Color("5a3a22"), false)
		var leaf = Color("1e5a30")
		if name.ends_with("1"):
			leaf = Color("2a6a38")
		elif name.ends_with("2"):
			leaf = Color("1a4a32")
			_box(img, null, x + 14, y + 22, 4, 22, Color("4a3020"), false)
			_part(img, null, x + 6, y + 4, 20, 24, leaf, false)
			_part(img, null, x + 10, y, 12, 10, leaf.lightened(0.08), false)
			return
		_part(img, null, x + 2, y + 10, 28, 20, leaf, false)
		_part(img, null, x + 8, y + 2, 16, 14, leaf.lightened(0.12), false)
		_box(img, null, x + 10, y + 10, 6, 4, leaf.lightened(0.22), false)
		if name.ends_with("1"):
			_part(img, null, x, y + 16, 10, 10, leaf.darkened(0.08), false)


func _paint_shore(img: Image, x: int, y: int, w: int, h: int, name: String) -> void:
	var sand = Color("d8c48a")
	var foam = Color("e8f4f4")
	var edge = name.trim_prefix("shore_")
	var north = edge == "n" or edge == "ne" or edge == "nw"
	var south = edge == "s" or edge == "se" or edge == "sw"
	var west = edge == "w" or edge == "nw" or edge == "sw"
	var east = edge == "e" or edge == "ne" or edge == "se"
	var grass = Color("3f6b34")
	if north:
		_box(img, null, x, y, w, 7, sand, false)
		_box(img, null, x, y, w, 2, foam, false)
		_box(img, null, x + 4, y + 5, 4, 2, grass, false)
		_box(img, null, x + 18, y + 6, 3, 2, Color("6a5a3a"), false)
	if south:
		_box(img, null, x, y + h - 7, w, 7, sand, false)
		_box(img, null, x, y + h - 2, w, 2, foam, false)
		_box(img, null, x + 8, y + h - 7, 5, 2, grass, false)
	if west:
		_box(img, null, x, y, 7, h, sand, false)
		_box(img, null, x, y, 2, h, foam, false)
		_box(img, null, x + 5, y + 10, 2, 4, grass, false)
	if east:
		_box(img, null, x + w - 7, y, 7, h, sand, false)
		_box(img, null, x + w - 2, y, 2, h, foam, false)
		_box(img, null, x + w - 7, y + 16, 2, 4, grass, false)


func _paint_ui_cell(img: Image, rect: Rect2i, name: String) -> void:
	var x = rect.position.x
	var y = rect.position.y
	var w = rect.size.x
	var h = rect.size.y
	if name == "icon_gold":
		_part(img, null, x + 3, y + 3, 10, 10, Color("f0d056"), false)
	elif name == "icon_timber":
		_part(img, null, x + 6, y + 2, 4, 12, Color("6b4124"), false)
		_part(img, null, x + 2, y + 1, 12, 6, Color("2f6a34"), false)
	elif name == "icon_stone":
		_part(img, null, x + 2, y + 4, 12, 9, Color("9aa098"), false)
	elif name == "icon_supply":
		_part(img, null, x + 3, y + 2, 10, 12, Color("c4b48a"), false)
		_box(img, null, x + 6, y + 5, 4, 3, Color("6a5230"), false)
	elif name == "cursor_pointer":
		_box(img, null, x + 2, y + 2, 2, 14, Color("f4efe4"), false)
		_box(img, null, x + 2, y + 2, 10, 2, Color("f4efe4"), false)
		_box(img, null, x + 4, y + 8, 8, 2, Color("f4efe4"), false)
	elif name == "cursor_move":
		_box(img, null, x + 14, y + 4, 4, 24, Color("d8c878"), false)
		_box(img, null, x + 4, y + 14, 24, 4, Color("d8c878"), false)
	elif name == "cursor_attack":
		_box(img, null, x + 14, y + 2, 4, 22, Color("e8e8f0"), false)
		_box(img, null, x + 8, y + 18, 16, 4, Color("8a3030"), false)
	elif name == "cursor_gather":
		_part(img, null, x + 14, y + 6, 4, 18, Color("6b4124"), false)
		_part(img, null, x + 6, y + 4, 16, 6, Color("c8ccd4"), false)
	elif name == "panel":
		_box(img, null, x, y, w, h, Color("2a2118"), false)
		_box(img, null, x, y, w, 8, Color("8d7344"), false)
		_box(img, null, x, y + h - 8, w, 8, Color("8d7344"), false)
		_box(img, null, x, y, 8, h, Color("8d7344"), false)
		_box(img, null, x + w - 8, y, 8, h, Color("8d7344"), false)
		_box(img, null, x + 10, y + 10, w - 20, h - 20, Color("16130f"), false)
