class_name WorldView
extends Node2D

## Draws the map and entities from SpriteLib. Positions are interpolated.
## Nothing here is simulated, and no pixel path is special-cased by faction.

var sim: SimWorld
var session = null
var terrain_tex: ImageTexture
var seen_rev: int = -1
var sprites: SpriteLib
var _facing: Dictionary = {}
var _known: Dictionary = {}
var _fx: Array = []


func _ready() -> void:
	sprites = SpriteLib.get_shared()
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST


func _process(_delta: float) -> void:
	if sim == null:
		return
	if sprites == null:
		sprites = SpriteLib.get_shared()
	if seen_rev != sim.terrain_rev:
		_rebuild_terrain()
		seen_rev = sim.terrain_rev
	_track_fx(_delta)
	queue_redraw()


func _rebuild_terrain() -> void:
	var w = sim.map_w * SimConst.TILE_PX
	var h = sim.map_h * SimConst.TILE_PX
	var img = Image.create(w, h, false, Image.FORMAT_RGBA8)
	var sheet = sprites.terrain_texture().get_image()
	for y in sim.map_h:
		for x in sim.map_w:
			var tile: int = sim.terrain[y * sim.map_w + x]
			var name = _ground_name(tile, x, y)
			_blit_tile(img, sheet, name, x, y)
			var soft = _soft_overlay(tile, x, y)
			if soft != "":
				_blit_feathered(img, sheet, soft, x, y)
	for y in sim.map_h:
		for x in sim.map_w:
			var tile: int = sim.terrain[y * sim.map_w + x]
			if tile == SimConst.TILE_WATER:
				continue
			if tile != SimConst.TILE_ROCK:
				_blit_shores(img, sheet, x, y)
				if _is_bridge(x, y):
					_blit_tile(img, sheet, "bridge", x, y, true)
			if tile == SimConst.TILE_ROCK:
				_blit_tile(img, sheet, "boulder_%d" % (_vis_hash(x, y) % 4), x, y, true)
			if tile == SimConst.TILE_TREE:
				var hsh = _vis_hash(x, y)
				var which = "tree_wide_%d" % (hsh % 5)
				if sprites.terrain_rect(which).size.x < 1.0:
					which = "tree_%d" % (hsh % 3)
				# Crowns are wider than a tile. Nudge them so the forest edge is not one cut.
				_blit_tile(img, sheet, which, x, y, true, (hsh % 11) - 5)
	if terrain_tex == null:
		terrain_tex = ImageTexture.create_from_image(img)
	else:
		terrain_tex.update(img)


func _vis_hash(x: int, y: int) -> int:
	var n = x * 374761393 + y * 668265263
	n = (n ^ (n >> 13)) * 1274126177
	return absi(n)


func _ground_name(tile: int, x: int, y: int) -> String:
	var h = _vis_hash(x, y)
	match tile:
		SimConst.TILE_WATER:
			return "water_%d" % (h % 3)
		SimConst.TILE_ROCK:
			return "rock_1" if h % 2 == 0 else "rock"
		SimConst.TILE_GOLD:
			return "gold"
		SimConst.TILE_STONE:
			return "stone"
		SimConst.TILE_TREE:
			return "grass_%d" % (h % 5)
		_:
			return "grass_%d" % (h % 5)


func _soft_overlay(tile: int, x: int, y: int) -> String:
	if tile != SimConst.TILE_GRASS:
		return ""
	if _road_at(x, y):
		return "road"
	if _dirt_at(x, y):
		return "dirt"
	return ""


func _road_at(x: int, y: int) -> bool:
	if x < 0 or y < 0 or x >= sim.map_w or y >= sim.map_h:
		return false
	if sim.road.is_empty():
		return false
	var i := y * sim.map_w + x
	if i >= sim.road.size():
		return false
	return sim.road[i] != 0


func _dirt_at(x: int, y: int) -> bool:
	if not _grass_tile(x, y) or _road_at(x, y):
		return false
	var h := _vis_hash(x, y)
	if _touches_road(x, y) and h % 5 == 0:
		return true
	return h % 13 == 0


func _touches_road(x: int, y: int) -> bool:
	return _road_at(x - 1, y) or _road_at(x + 1, y) or _road_at(x, y - 1) or _road_at(x, y + 1)


func _grass_tile(x: int, y: int) -> bool:
	if x < 0 or y < 0 or x >= sim.map_w or y >= sim.map_h:
		return false
	return sim.terrain[y * sim.map_w + x] == SimConst.TILE_GRASS


func _surface(x: int, y: int) -> String:
	if x < 0 or y < 0 or x >= sim.map_w or y >= sim.map_h:
		return "solid"
	var tile: int = sim.terrain[y * sim.map_w + x]
	if tile == SimConst.TILE_WATER or tile == SimConst.TILE_ROCK or tile == SimConst.TILE_GOLD or tile == SimConst.TILE_STONE:
		return "solid"
	if tile == SimConst.TILE_TREE:
		return "grass"
	if _road_at(x, y):
		return "road"
	if _dirt_at(x, y):
		return "dirt"
	return "grass"


func _blit_feathered(dest: Image, sheet: Image, tile_name: String, tx: int, ty: int) -> void:
	var rect = sprites.terrain_rect(tile_name)
	if rect.size.x < 1.0:
		return
	var src = Rect2i(int(rect.position.x), int(rect.position.y), int(rect.size.x), int(rect.size.y))
	var stamp := Image.create(src.size.x, src.size.y, false, Image.FORMAT_RGBA8)
	stamp.blit_rect(sheet, src, Vector2i.ZERO)
	var feather := 7
	var fade_n := _feather_side(tx, ty - 1)
	var fade_e := _feather_side(tx + 1, ty)
	var fade_s := _feather_side(tx, ty + 1)
	var fade_w := _feather_side(tx - 1, ty)
	if fade_n or fade_e or fade_s or fade_w:
		for py in stamp.get_height():
			for px in stamp.get_width():
				var alpha := 255
				if fade_n:
					alpha = mini(alpha, _feather_alpha(py, feather))
				if fade_s:
					alpha = mini(alpha, _feather_alpha(stamp.get_height() - 1 - py, feather))
				if fade_w:
					alpha = mini(alpha, _feather_alpha(px, feather))
				if fade_e:
					alpha = mini(alpha, _feather_alpha(stamp.get_width() - 1 - px, feather))
				if alpha < 255:
					var c := stamp.get_pixel(px, py)
					c.a = c.a * (float(alpha) / 255.0)
					stamp.set_pixel(px, py, c)
	dest.blend_rect(stamp, Rect2i(0, 0, stamp.get_width(), stamp.get_height()), Vector2i(tx * SimConst.TILE_PX, ty * SimConst.TILE_PX))


func _feather_side(x: int, y: int) -> bool:
	var surface := _surface(x, y)
	return surface == "grass"


func _feather_alpha(dist: int, feather: int) -> int:
	if dist >= feather:
		return 255
	var t := float(dist) / float(feather)
	t = t * t * (3.0 - 2.0 * t)
	return int(48.0 + 207.0 * t)


func _draw_water_shimmer() -> void:
	if sim == null:
		return
	var shift = int(Time.get_ticks_msec() / 160) % 32
	var tick = int(Time.get_ticks_msec() / 160)
	for y in sim.map_h:
		for x in sim.map_w:
			if sim.terrain[y * sim.map_w + x] != SimConst.TILE_WATER:
				continue
			if (x + y + tick) % 5 != 0:
				continue
			var px = x * SimConst.TILE_PX + (x * 5 + shift) % 22
			var py = y * SimConst.TILE_PX + (y * 3 + shift / 2) % 22
			draw_rect(Rect2(px, py, 10, 2), Color(0.78, 0.92, 0.96, 0.38))


func _is_bridge(x: int, y: int) -> bool:
	if sim.terrain[y * sim.map_w + x] != SimConst.TILE_GRASS:
		return false
	# Grass sandwiched in a short gap of a water channel, including a span
	# wider than one tile. A long walk from the map border to a pond is not a crossing.
	return _bridge_gap(x, y, 1, 0) or _bridge_gap(x, y, 0, 1)


func _bridge_gap(x: int, y: int, dx: int, dy: int) -> bool:
	var neg = _grass_until_water(x, y, -dx, -dy)
	var pos = _grass_until_water(x, y, dx, dy)
	if neg < 0 or pos < 0:
		return false
	return neg + pos + 1 <= 4


func _grass_until_water(x: int, y: int, dx: int, dy: int) -> int:
	var nx = x + dx
	var ny = y + dy
	var steps = 0
	while steps < 6:
		if nx < 0 or ny < 0 or nx >= sim.map_w or ny >= sim.map_h:
			return -1
		var tile: int = sim.terrain[ny * sim.map_w + nx]
		if tile == SimConst.TILE_WATER:
			return steps
		if tile != SimConst.TILE_GRASS:
			return -1
		nx += dx
		ny += dy
		steps += 1
	return -1


func _water(x: int, y: int) -> bool:
	if x < 0 or y < 0 or x >= sim.map_w or y >= sim.map_h:
		return false
	return sim.terrain[y * sim.map_w + x] == SimConst.TILE_WATER


func _blit_tile(dest: Image, sheet: Image, tile_name: String, tx: int, ty: int, blend: bool = false, nudge_x: int = 0) -> void:
	var rect = sprites.terrain_rect(tile_name)
	if rect.size.x < 1.0:
		return
	var src = Rect2i(int(rect.position.x), int(rect.position.y), int(rect.size.x), int(rect.size.y))
	var dx = tx * SimConst.TILE_PX + nudge_x
	var dy = ty * SimConst.TILE_PX
	if src.size.x != SimConst.TILE_PX:
		dx += int((float(SimConst.TILE_PX) - float(src.size.x)) / 2.0)
	if sprites.terrain_anchor(tile_name) == "bottom":
		dy = (ty + 1) * SimConst.TILE_PX - src.size.y
	if blend:
		dest.blend_rect(sheet, src, Vector2i(dx, dy))
	else:
		dest.blit_rect(sheet, src, Vector2i(dx, dy))


func _blit_shores(dest: Image, sheet: Image, x: int, y: int) -> void:
	var n = _water(x, y - 1)
	var e = _water(x + 1, y)
	var s = _water(x, y + 1)
	var w = _water(x - 1, y)
	if n or e or s or w:
		var name = "shore_"
		if n:
			name += "n"
		if s:
			name += "s"
		if w:
			name += "w"
		if e:
			name += "e"
		if sprites.terrain_rect(name).size.x < 1.0:
			if n:
				_blit_tile(dest, sheet, "shore_n", x, y, true)
			if s:
				_blit_tile(dest, sheet, "shore_s", x, y, true)
			if w:
				_blit_tile(dest, sheet, "shore_w", x, y, true)
			if e:
				_blit_tile(dest, sheet, "shore_e", x, y, true)
		else:
			_blit_tile(dest, sheet, name, x, y, true)
	# Water that only touches on a diagonal. Cardinal shores do not cover it,
	# so the beach would end in a square step.
	if _water(x + 1, y - 1) and not n and not e:
		_blit_tile(dest, sheet, "shore_outer_ne", x, y, true)
	if _water(x - 1, y - 1) and not n and not w:
		_blit_tile(dest, sheet, "shore_outer_nw", x, y, true)
	if _water(x + 1, y + 1) and not s and not e:
		_blit_tile(dest, sheet, "shore_outer_se", x, y, true)
	if _water(x - 1, y + 1) and not s and not w:
		_blit_tile(dest, sheet, "shore_outer_sw", x, y, true)


func _draw() -> void:
	if sim == null or sprites == null:
		return
	if terrain_tex != null:
		draw_texture(terrain_tex, Vector2.ZERO)
	_draw_water_shimmer()
	_draw_fog()
	var list: Array = sim.entities.duplicate()
	list.sort_custom(func(a, b):
		if a.y == b.y:
			return a.id < b.id
		return a.y < b.y
	)
	for e in list:
		if not e.alive:
			continue
		if not _visible_to_local(e):
			continue
		_draw_entity(e)
	for fx in _fx:
		_draw_fx(fx)
	_draw_paths()
	_draw_ghost()


func _draw_entity(e: SimEntity) -> void:
	if e.kind == SimEntity.Kind.RESOURCE:
		_draw_resource(e)
		return
	var selected = false
	if session != null:
		selected = session.selected.has(e.id)
	if e.kind == SimEntity.Kind.PROJECTILE:
		_draw_projectile(e)
		return
	if e.kind == SimEntity.Kind.BUILDING:
		_draw_building(e, selected)
	else:
		_draw_unit(e, selected)


func _draw_resource(e: SimEntity) -> void:
	var name = ""
	if e.resource_type == SimConst.RES_GOLD:
		name = "gold_mine"
	elif e.resource_type == SimConst.RES_STONE:
		name = "quarry"
	else:
		return
	var rect = sprites.terrain_rect(name)
	if rect.size.x < 1.0:
		return
	var tex = sprites.terrain_texture()
	if tex == null:
		return
	var pivot = sprites.terrain_pivot(name)
	var foot = Vector2((float(e.tile_x) + float(e.fw) * 0.5) * SimConst.TILE_PX, float(e.tile_y + e.fh) * SimConst.TILE_PX)
	draw_texture_rect_region(tex, Rect2(foot - pivot, rect.size), rect)


func _draw_building(e: SimEntity, selected: bool) -> void:
	var spec = sprites.building_spec(e.type_id)
	if spec.is_empty():
		return
	var anim = "idle"
	var frame = 0
	if not e.complete and e.build_time > 0:
		anim = "construct"
		var ratio = float(e.progress) / float(maxi(1, e.build_time))
		frame = mini(sprites.frame_count(spec, anim) - 1, int(ratio * float(sprites.frame_count(spec, anim))))
	elif e.hp * 100 < e.hp_max * 45:
		anim = "damaged"
		var fps = maxi(1, sprites.anim_fps(spec, anim))
		frame = int(Time.get_ticks_msec() / 1000.0 * float(fps)) % sprites.frame_count(spec, anim)
	var tex = sprites.sheet_texture(spec, anim, _owner_color(e.owner))
	if tex == null:
		return
	var size = sprites.frame_size_of(spec)
	var pivot = sprites.pivot_of(spec)
	var foot = Vector2((float(e.tile_x) + float(e.fw) * 0.5) * SimConst.TILE_PX, float(e.tile_y + e.fh) * SimConst.TILE_PX)
	var top = foot - pivot
	var region = sprites.frame_region(spec, anim, 0, frame)
	draw_texture_rect_region(tex, Rect2(top, size), region)
	if selected:
		draw_rect(Rect2(e.tile_x * SimConst.TILE_PX, e.tile_y * SimConst.TILE_PX, e.fw * SimConst.TILE_PX, e.fh * SimConst.TILE_PX), Color("f0d56a"), false, 2.0)
	_draw_bar(foot.x - 16, top.y - 6, 32, e.hp, e.hp_max)
	if e.upgrade_to != "" and e.upgrade_time > 0:
		var ratio = clampf(float(e.upgrade_progress) / float(maxi(1, e.upgrade_time)), 0.0, 1.0)
		var bx = foot.x - 16
		var by = top.y - 14
		draw_rect(Rect2(bx, by, 32, 5), Color(0, 0, 0, 0.75))
		draw_rect(Rect2(bx + 1, by + 1, 30.0 * ratio, 3), Color("f0c14a"))


func _draw_unit(e: SimEntity, selected: bool) -> void:
	var spec = sprites.unit_spec(e.type_id)
	if spec.is_empty():
		return
	var dir_name = sprites.direction_name(e.x - e.prev_x, e.y - e.prev_y, str(_facing.get(e.id, "s")))
	_facing[e.id] = dir_name
	var anim = "idle"
	if e.order == SimEntity.Order.ATTACK:
		anim = "attack"
	elif e.order == SimEntity.Order.MOVE or e.order == SimEntity.Order.ATTACK_MOVE or e.order == SimEntity.Order.GATHER or e.order == SimEntity.Order.RETURN or e.order == SimEntity.Order.BUILD:
		if e.x != e.prev_x or e.y != e.prev_y:
			anim = "walk"
	if e.cargo > 0 and e.role == "worker" and anim != "death":
		var carry = "carry_gold"
		if e.cargo_type == SimConst.RES_TIMBER:
			carry = "carry_timber"
		elif e.cargo_type == SimConst.RES_STONE:
			carry = "carry_stone"
		if spec.get("animations", {}).has(carry):
			anim = carry
	var fps = maxi(1, sprites.anim_fps(spec, anim))
	var frame = int((Time.get_ticks_msec() / 1000.0 + float(e.id) * 0.17) * float(fps)) % sprites.frame_count(spec, anim)
	var tex = sprites.sheet_texture(spec, anim, _owner_color(e.owner))
	if tex == null:
		return
	var size = sprites.frame_size_of(spec)
	var pivot = sprites.pivot_of(spec)
	var foot = _unit_px(e) + Vector2(0, 10)
	var top = foot - pivot
	var region = sprites.frame_region(spec, anim, sprites.direction_index(spec, dir_name), frame)
	draw_texture_rect_region(tex, Rect2(top, size), region)
	if e.was_hit:
		_draw_hit(_unit_px(e))
	if selected:
		draw_arc(foot + Vector2(0, -6), 14.0, 0.0, TAU, 24, Color("f0d56a"), 2.0)
	_draw_bar(foot.x - 12, top.y - 4, 24, e.hp, e.hp_max)


func _draw_projectile(e: SimEntity) -> void:
	var fx_id = "arrow"
	if e.attack_type == "siege":
		fx_id = "boulder"
	elif e.attack_type == "magic":
		fx_id = "orb"
	elif e.attack_type == "pierce" or e.line_attack:
		fx_id = "bolt"
	var spec = sprites.fx_spec(fx_id)
	if spec.is_empty():
		draw_circle(_unit_px(e), 3.0, Color("f2d56a"))
		return
	var fps = maxi(1, sprites.anim_fps(spec, "idle"))
	var frame = int(Time.get_ticks_msec() / 1000.0 * float(fps)) % sprites.frame_count(spec, "idle")
	var tex = sprites.sheet_texture(spec, "idle", Color.WHITE)
	var size = sprites.frame_size_of(spec)
	var pivot = sprites.pivot_of(spec)
	var top = _unit_px(e) - pivot
	draw_texture_rect_region(tex, Rect2(top, size), sprites.frame_region(spec, "idle", 0, frame))


func _draw_hit(at: Vector2) -> void:
	var spec = sprites.fx_spec("spark")
	if spec.is_empty():
		return
	var tex = sprites.sheet_texture(spec, "idle", Color.WHITE)
	var size = sprites.frame_size_of(spec)
	var pivot = sprites.pivot_of(spec)
	draw_texture_rect_region(tex, Rect2(at - pivot, size), sprites.frame_region(spec, "idle", 0, 0))


func _draw_fx(fx: Dictionary) -> void:
	var spec = sprites.unit_spec(str(fx.get("type_id", "")))
	var anim = "death"
	if str(fx.get("kind", "")) == "blast":
		spec = sprites.fx_spec("blast")
		anim = "idle"
	if spec.is_empty():
		return
	var age = float(fx.get("age", 0.0))
	var fps = maxi(1, sprites.anim_fps(spec, anim))
	var count = sprites.frame_count(spec, anim)
	var frame = mini(count - 1, int(age * float(fps)))
	var tex = sprites.sheet_texture(spec, anim, fx.get("color", Color.WHITE))
	if tex == null:
		return
	var size = sprites.frame_size_of(spec)
	var pivot = sprites.pivot_of(spec)
	var top = fx["pos"] - pivot
	var alpha = 1.0
	if age > 0.8:
		alpha = clampf(1.0 - (age - 0.8) / 0.9, 0.0, 1.0)
	draw_texture_rect_region(tex, Rect2(top, size), sprites.frame_region(spec, anim, int(fx.get("dir", 0)), frame), Color(1, 1, 1, alpha))


func _track_fx(delta: float) -> void:
	var now = {}
	for e in sim.entities:
		if not e.alive:
			continue
		now[e.id] = true
		if _known.has(e.id):
			_known[e.id]["pos"] = _unit_px(e) if e.kind != SimEntity.Kind.BUILDING else Vector2((e.tile_x + e.fw) * SimConst.TILE_PX, (e.tile_y + e.fh) * SimConst.TILE_PX)
		else:
			_known[e.id] = {
				"pos": _unit_px(e),
				"type_id": e.type_id,
				"kind": e.kind,
				"owner": e.owner,
				"dir": sprites.direction_index(sprites.unit_spec(e.type_id), str(_facing.get(e.id, "s"))),
				"attack": e.attack_type,
			}
	var gone: Array = []
	for id in _known.keys():
		if now.has(id):
			continue
		var snap = _known[id]
		if int(snap["kind"]) == SimEntity.Kind.UNIT:
			_fx.append({
				"kind": "death",
				"type_id": snap["type_id"],
				"pos": snap["pos"],
				"dir": snap["dir"],
				"age": 0.0,
				"color": _owner_color(int(snap["owner"])),
			})
		elif int(snap["kind"]) == SimEntity.Kind.PROJECTILE:
			_fx.append({
				"kind": "blast",
				"type_id": "",
				"pos": snap["pos"],
				"dir": 0,
				"age": 0.0,
				"color": Color.WHITE,
			})
		gone.append(id)
	for id in gone:
		_known.erase(id)
		_facing.erase(id)
	var kept: Array = []
	for fx in _fx:
		fx["age"] = float(fx["age"]) + delta
		if float(fx["age"]) < 1.7:
			kept.append(fx)
	_fx = kept


func _draw_paths() -> void:
	if session == null:
		return
	for id in session.selected:
		var e = sim.entity_by_id(int(id))
		if e == null or e.kind != SimEntity.Kind.UNIT or e.path.is_empty():
			continue
		var pts = PackedVector2Array()
		pts.append(_unit_px(e))
		for i in range(e.path_i, e.path.size()):
			var t: Vector2i = e.path[i]
			pts.append(_tile_center(t.x, t.y))
		if pts.size() >= 2:
			draw_polyline(pts, Color(1, 1, 1, 0.45), 1.5)
	_draw_move_preview()
	_draw_flash_tiles()


func _draw_move_preview() -> void:
	if session == null or session.move_preview.is_empty():
		return
	var col = _owner_color(session.local_slot)
	col.a = 0.9
	for row in session.move_preview:
		var tile = Vector2i(int(row[1]), int(row[2]))
		var rect = Rect2(tile.x * SimConst.TILE_PX + 2, tile.y * SimConst.TILE_PX + 2, SimConst.TILE_PX - 4, SimConst.TILE_PX - 4)
		var mark = col
		var e = sim.entity_by_id(int(row[0]))
		if e != null and sim.is_back_rank(e):
			mark = Color("7eb6e0")
		else:
			mark = Color("f0c14a")
		draw_rect(rect, Color(mark.r, mark.g, mark.b, 0.28))
		draw_rect(rect, mark, false, 2.0)
		if e == null:
			continue
		var here = Vector2i(e.x / SimConst.FP, e.y / SimConst.FP)
		if here != tile and sim._line_clear(here, tile, e.owner):
			draw_line(_unit_px(e), _tile_center(tile.x, tile.y), Color(mark.r, mark.g, mark.b, 0.28), 1.0)


func _draw_flash_tiles() -> void:
	if session == null or session.flash_tiles.is_empty():
		return
	if Time.get_ticks_msec() / 1000.0 > session.flash_until:
		session.flash_tiles.clear()
		return
	var col = _owner_color(session.local_slot)
	for tile in session.flash_tiles:
		var rect = Rect2(tile.x * SimConst.TILE_PX + 3, tile.y * SimConst.TILE_PX + 3, SimConst.TILE_PX - 6, SimConst.TILE_PX - 6)
		draw_rect(rect, Color(col.r, col.g, col.b, 0.35))
		draw_rect(rect, col, false, 2.0)


func _draw_ghost() -> void:
	if session == null:
		return
	if session.arming == "build":
		var b = sim.lib.building(session.build_type)
		if b == null:
			return
		var tile: Vector2i = session.hover_tile
		var slot = 0
		if session.get("local_slot") != null:
			slot = int(session.local_slot)
		var ok: bool = sim.can_place(slot, session.build_type, tile.x, tile.y) and sim.can_afford_building(slot, session.build_type)
		var col = Color(0.25, 0.8, 0.3, 0.35)
		if not ok:
			col = Color(0.85, 0.2, 0.15, 0.4)
		var rect = Rect2(tile.x * SimConst.TILE_PX, tile.y * SimConst.TILE_PX, b.fw * SimConst.TILE_PX, b.fh * SimConst.TILE_PX)
		draw_rect(rect, col)
		var spec = sprites.building_spec(session.build_type)
		if not spec.is_empty():
			var tex = sprites.sheet_texture(spec, "idle", _owner_color(slot))
			var size = sprites.frame_size_of(spec)
			var pivot = sprites.pivot_of(spec)
			var foot = Vector2((float(tile.x) + float(b.fw) * 0.5) * SimConst.TILE_PX, float(tile.y + b.fh) * SimConst.TILE_PX)
			draw_texture_rect_region(tex, Rect2(foot - pivot, size), sprites.frame_region(spec, "idle", 0, 0), Color(1, 1, 1, 0.55))
		draw_rect(rect, Color(1, 1, 1, 0.8), false, 2.0)
	elif session.arming == "attack" or session.arming == "ai_attack" or session.arming.begins_with("spawn"):
		var tile: Vector2i = session.hover_tile
		var c = _tile_center(tile.x, tile.y)
		draw_line(c + Vector2(-8, -8), c + Vector2(8, 8), Color("e23b2f"), 2.0)
		draw_line(c + Vector2(-8, 8), c + Vector2(8, -8), Color("e23b2f"), 2.0)


func _draw_bar(x: float, y: float, w: float, hp: int, hp_max: int) -> void:
	if hp_max <= 0:
		return
	var ratio = clampf(float(hp) / float(hp_max), 0.0, 1.0)
	draw_rect(Rect2(x, y, w, 4), Color(0, 0, 0, 0.7))
	var fill = Color("c0392b")
	if ratio > 0.6:
		fill = Color("3d9e4a")
	elif ratio > 0.3:
		fill = Color("d4a017")
	draw_rect(Rect2(x, y, w * ratio, 4), fill)


func _unit_px(e: SimEntity) -> Vector2:
	var t = 0.0
	if session != null:
		t = clampf(session.alpha, 0.0, 1.0)
	var x = lerpf(float(e.prev_x), float(e.x), t)
	var y = lerpf(float(e.prev_y), float(e.y), t)
	return Vector2(x / float(SimConst.FP) * SimConst.TILE_PX, y / float(SimConst.FP) * SimConst.TILE_PX)


func _tile_center(tx: int, ty: int) -> Vector2:
	return Vector2((float(tx) + 0.5) * SimConst.TILE_PX, (float(ty) + 0.5) * SimConst.TILE_PX)


func _local_slot() -> int:
	if session != null and session.get("local_slot") != null:
		return int(session.local_slot)
	return 0


func _draw_fog() -> void:
	if sim == null or sim.players.is_empty():
		return
	var slot = _local_slot()
	for y in sim.map_h:
		for x in sim.map_w:
			var seen = sim.fog_at(slot, x, y)
			if seen == 2:
				continue
			var shade = Color(0.05, 0.06, 0.07, 0.45)
			if seen == 0:
				shade = Color(0.02, 0.025, 0.03, 0.94)
			draw_rect(Rect2(x * SimConst.TILE_PX, y * SimConst.TILE_PX, SimConst.TILE_PX, SimConst.TILE_PX), shade)


func _visible_to_local(e: SimEntity) -> bool:
	if sim == null or sim.players.is_empty():
		return true
	var slot = _local_slot()
	if e.owner == slot:
		return true
	var tx = e.tile_x
	var ty = e.tile_y
	if e.kind == SimEntity.Kind.UNIT or e.kind == SimEntity.Kind.PROJECTILE:
		tx = e.x / SimConst.FP
		ty = e.y / SimConst.FP
	var seen = sim.fog_at(slot, tx, ty)
	if e.kind == SimEntity.Kind.BUILDING or e.kind == SimEntity.Kind.RESOURCE:
		return seen >= 1
	if seen != 2:
		return false
	if e.ability == "stealth":
		return _ally_near(e, 2 * 1024, slot)
	return true


func _ally_near(e: SimEntity, reach: int, slot: int) -> bool:
	for o in sim.entities:
		if not o.alive or o.owner != slot or o.kind != SimEntity.Kind.UNIT:
			continue
		var dx = o.x - e.x
		var dy = o.y - e.y
		if dx * dx + dy * dy <= reach * reach:
			return true
	return false


func _owner_color(owner: int) -> Color:
	if sim == null or owner < 0 or owner >= sim.players.size():
		return Color("d4b03a")
	var p = sim.players[owner]
	if int(p.team_r) >= 0:
		return Color(float(p.team_r) / 255.0, float(p.team_g) / 255.0, float(p.team_b) / 255.0)
	var faction = sim.lib.faction(p.faction)
	if faction == null:
		return Color.WHITE
	return Color(faction.color_r / 255.0, faction.color_g / 255.0, faction.color_b / 255.0)
