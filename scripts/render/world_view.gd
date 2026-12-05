class_name WorldView
extends Node2D

## Draws the map and entities. Positions are interpolated; nothing here is simulated.

var sim: SimWorld
var session = null
var terrain_tex: ImageTexture
var seen_rev: int = -1
var _sprites: Dictionary = {}


func _process(_delta: float) -> void:
	if sim == null:
		return
	if seen_rev != sim.terrain_rev:
		_rebuild_terrain()
		seen_rev = sim.terrain_rev
	queue_redraw()


func _rebuild_terrain() -> void:
	var w = sim.map_w * SimConst.TILE_PX
	var h = sim.map_h * SimConst.TILE_PX
	var img = Image.create(w, h, false, Image.FORMAT_RGBA8)
	for y in sim.map_h:
		for x in sim.map_w:
			var tile: int = sim.terrain[y * sim.map_w + x]
			var col = _terrain_color(tile, x, y)
			img.fill_rect(Rect2i(x * SimConst.TILE_PX, y * SimConst.TILE_PX, SimConst.TILE_PX, SimConst.TILE_PX), col)
			if tile == SimConst.TILE_TREE:
				img.fill_rect(Rect2i(x * SimConst.TILE_PX + 13, y * SimConst.TILE_PX + 18, 6, 8), Color("3a2814"))
			elif tile == SimConst.TILE_GOLD:
				img.fill_rect(Rect2i(x * SimConst.TILE_PX + 7, y * SimConst.TILE_PX + 7, 18, 18), Color("f2d56a"))
			var edge = col.darkened(0.18)
			img.fill_rect(Rect2i(x * SimConst.TILE_PX, y * SimConst.TILE_PX, SimConst.TILE_PX, 1), edge)
			img.fill_rect(Rect2i(x * SimConst.TILE_PX, y * SimConst.TILE_PX, 1, SimConst.TILE_PX), edge)
	if terrain_tex == null:
		terrain_tex = ImageTexture.create_from_image(img)
	else:
		terrain_tex.update(img)


func _draw() -> void:
	if sim == null:
		return
	if terrain_tex != null:
		draw_texture(terrain_tex, Vector2.ZERO)
	var list: Array = sim.entities.duplicate()
	list.sort_custom(func(a, b):
		if a.y == b.y:
			return a.id < b.id
		return a.y < b.y
	)
	_draw_fog()
	for e in list:
		if not e.alive:
			continue
		if not _visible_to_local(e):
			continue
		_draw_entity(e)
	_draw_paths()
	_draw_ghost()


func _draw_entity(e: SimEntity) -> void:
	if e.kind == SimEntity.Kind.RESOURCE:
		return
	if e.kind == SimEntity.Kind.PROJECTILE:
		var pp = _unit_px(e)
		draw_circle(pp, 3.5, Color("f2d56a"))
		return
	var selected = false
	if session != null:
		selected = session.selected.has(e.id)
	if e.kind == SimEntity.Kind.BUILDING:
		_draw_building(e, selected)
	else:
		_draw_unit(e, selected)


func _draw_building(e: SimEntity, selected: bool) -> void:
	var px = float(e.tile_x * SimConst.TILE_PX)
	var py = float(e.tile_y * SimConst.TILE_PX)
	var w = float(e.fw * SimConst.TILE_PX)
	var h = float(e.fh * SimConst.TILE_PX)
	var col = _owner_color(e.owner).darkened(0.15)
	if not e.complete and e.build_time > 0:
		var f = clampf(float(e.progress) / float(e.build_time), 0.05, 1.0)
		col = col.lerp(Color("6b5a32"), 1.0 - f)
	draw_rect(Rect2(px + 2, py + 4, w - 4, h - 4), Color(0, 0, 0, 0.35))
	draw_rect(Rect2(px, py, w, h - 4), col)
	draw_rect(Rect2(px, py, w, 6), col.lightened(0.22))
	draw_rect(Rect2(px, py + h - 10, w, 6), col.darkened(0.28))
	draw_rect(Rect2(px, py, w, h - 4), Color(0, 0, 0, 0.85), false, 2.0)
	_draw_building_face(e, px, py, w, h, col)
	if selected:
		draw_rect(Rect2(px - 2, py - 2, w + 4, h), Color("f0d56a"), false, 2.0)
	_draw_bar(px + 4, py - 8, w - 8, e.hp, e.hp_max)


func _draw_unit(e: SimEntity, selected: bool) -> void:
	var p = _unit_px(e)
	var frame = 0
	if e.order == SimEntity.Order.MOVE or e.order == SimEntity.Order.ATTACK_MOVE or e.order == SimEntity.Order.GATHER or e.order == SimEntity.Order.RETURN:
		frame = int((sim.tick / 6 + e.id) % 2)
	var tex = _unit_sprite(e.role, e.owner, frame)
	var bob = 1.0 if frame == 1 else 0.0
	draw_set_transform(p + Vector2(0, 10), 0.0, Vector2(1.0, 0.4))
	draw_circle(Vector2.ZERO, 11.0, Color(0, 0, 0, 0.35))
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
	if tex != null:
		draw_texture(tex, p - Vector2(16, 28 + bob))
	if selected:
		draw_arc(p, 14.0, 0.0, TAU, 24, Color("f0d56a"), 2.0)
	_draw_bar(p.x - 12, p.y - 30, 24, e.hp, e.hp_max)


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


func _draw_ghost() -> void:
	if session == null:
		return
	if session.arming == "build":
		var b = sim.lib.building(session.build_type)
		if b == null:
			return
		var tile: Vector2i = session.hover_tile
		var ok: bool = sim.can_place(0, session.build_type, tile.x, tile.y) and sim.can_afford_building(0, session.build_type)
		var col = Color(0.25, 0.8, 0.3, 0.4)
		if not ok:
			col = Color(0.85, 0.2, 0.15, 0.45)
		var rect = Rect2(tile.x * SimConst.TILE_PX, tile.y * SimConst.TILE_PX, b.fw * SimConst.TILE_PX, b.fh * SimConst.TILE_PX)
		draw_rect(rect, col)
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


func _draw_fog() -> void:
	if sim == null or sim.players.is_empty():
		return
	for y in sim.map_h:
		for x in sim.map_w:
			var seen = sim.fog_at(0, x, y)
			if seen == 2:
				continue
			var shade = Color(0.05, 0.06, 0.07, 0.45)
			if seen == 0:
				shade = Color(0.02, 0.025, 0.03, 0.94)
			draw_rect(Rect2(x * SimConst.TILE_PX, y * SimConst.TILE_PX, SimConst.TILE_PX, SimConst.TILE_PX), shade)


func _visible_to_local(e: SimEntity) -> bool:
	if sim == null or sim.players.is_empty():
		return true
	if e.owner == 0:
		return true
	var tx = e.tile_x
	var ty = e.tile_y
	if e.kind == SimEntity.Kind.UNIT or e.kind == SimEntity.Kind.PROJECTILE:
		tx = e.x / SimConst.FP
		ty = e.y / SimConst.FP
	var seen = sim.fog_at(0, tx, ty)
	if e.kind == SimEntity.Kind.BUILDING or e.kind == SimEntity.Kind.RESOURCE:
		return seen >= 1
	if seen != 2:
		return false
	if e.ability == "stealth":
		return _ally_near(e, 2 * 1024)
	return true


func _ally_near(e: SimEntity, reach: int) -> bool:
	for o in sim.entities:
		if not o.alive or o.owner != 0 or o.kind != SimEntity.Kind.UNIT:
			continue
		var dx = o.x - e.x
		var dy = o.y - e.y
		if dx * dx + dy * dy <= reach * reach:
			return true
	return false


func _owner_color(owner: int) -> Color:
	if owner < 0 or owner >= sim.players.size():
		return Color("d4b03a")
	var faction = sim.lib.faction(sim.players[owner].faction)
	if faction == null:
		return Color.WHITE
	return Color(faction.color_r / 255.0, faction.color_g / 255.0, faction.color_b / 255.0)


func _terrain_color(tile: int, x: int, y: int) -> Color:
	match tile:
		SimConst.TILE_WATER:
			if (x + y) % 2 == 0:
				return Color("1d4d68")
			return Color("24587a")
		SimConst.TILE_ROCK:
			return Color("5c5a56")
		SimConst.TILE_TREE:
			if (x * 3 + y) % 2 == 0:
				return Color("1b4a28")
			return Color("246336")
		SimConst.TILE_GOLD:
			return Color("a8842a")
		_:
			if (x + y) % 2 == 0:
				return Color("3f6b34")
			return Color("46783a")


func _draw_building_face(e: SimEntity, px: float, py: float, w: float, h: float, col: Color) -> void:
	var wood = Color("6b4a2a")
	var roof = col.darkened(0.25)
	if e.role == "palisade" or e.role == "stone_wall":
		draw_rect(Rect2(px + 3, py + 4, w - 6, h - 12), Color("cbb98a") if e.role == "palisade" else Color("8d8a84"))
		return
	if e.role == "gate":
		draw_rect(Rect2(px + w * 0.35, py + h * 0.35, w * 0.3, h * 0.5), wood.darkened(0.2))
		return
	if e.role.ends_with("tower"):
		draw_rect(Rect2(px + w * 0.28, py - 14, w * 0.44, 18), col.lightened(0.12))
		draw_rect(Rect2(px + w * 0.18, py - 18, w * 0.64, 5), roof)
		return
	if e.role == "farm":
		draw_rect(Rect2(px + 4, py + 6, w - 8, h - 14), Color("7a9a3a"))
		draw_rect(Rect2(px + w * 0.4, py + 2, 4, h * 0.4), wood)
		return
	var roof_pts = PackedVector2Array([
		Vector2(px - 2, py + h * 0.42),
		Vector2(px + w * 0.5, py - 8),
		Vector2(px + w + 2, py + h * 0.42),
	])
	draw_colored_polygon(roof_pts, roof)
	draw_rect(Rect2(px + w * 0.4, py + h * 0.45, w * 0.2, h * 0.4), wood.darkened(0.15))
	if e.role == "town_hall" or e.role == "keep" or e.role == "citadel":
		draw_rect(Rect2(px + w * 0.42, py - 16, w * 0.16, 12), col.lightened(0.2))


func _unit_sprite(role: String, owner: int, frame: int) -> Texture2D:
	var key = "%s:%d:%d" % [role, owner, frame]
	if _sprites.has(key):
		return _sprites[key]
	var img = Image.create(32, 40, false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))
	var body = _owner_color(owner)
	var skin = Color("e2b48a")
	var ink = Color(0.08, 0.07, 0.06, 1)
	var wood = Color("6b4124")
	var steel = Color("d5d8df")
	var leg = 1 if frame == 1 else 0
	match role:
		"worker":
			_pix(img, 12, 16 + leg, 8, 12, body)
			_pix(img, 13, 8, 6, 7, skin)
			_pix(img, 20, 18, 6, 4, wood)
			_pix(img, 11, 28, 3, 6, ink)
			_pix(img, 18, 28, 3, 6, ink)
		"pike":
			_pix(img, 15, 2, 2, 22, steel)
			_pix(img, 13, 16, 6, 12, body)
			_pix(img, 13, 8, 6, 6, skin)
			_pix(img, 10, 28 + leg, 3, 7, ink)
			_pix(img, 19, 28, 3, 7, ink)
		"cavalry":
			_pix(img, 4, 18, 22, 8, body.darkened(0.15))
			_pix(img, 20, 12, 6, 8, body)
			_pix(img, 21, 8, 5, 5, skin)
			_pix(img, 6, 26 + leg, 3, 6, ink)
			_pix(img, 18, 26, 3, 6, ink)
		"ranged":
			_pix(img, 12, 14, 7, 14, body)
			_pix(img, 13, 7, 6, 6, skin)
			_pix(img, 20, 12, 2, 16, wood)
			_pix(img, 18, 14, 6, 2, wood)
			_pix(img, 11, 28 + leg, 3, 6, ink)
		"caster":
			_pix(img, 11, 14, 10, 16, body.darkened(0.1))
			_pix(img, 12, 4, 8, 8, body.lightened(0.15))
			_pix(img, 14, 12, 4, 4, skin)
			_pix(img, 22, 10, 2, 18, Color("7ec8e3"))
		"healer", "support":
			_pix(img, 12, 14, 8, 14, body)
			_pix(img, 13, 7, 6, 6, skin)
			_pix(img, 15, 16, 2, 10, Color("f4f4f4"))
			_pix(img, 12, 19, 8, 2, Color("f4f4f4"))
		"siege":
			_pix(img, 4, 16, 24, 12, wood)
			_pix(img, 8, 10, 16, 6, wood.lightened(0.1))
			_pix(img, 6, 28, 5, 5, ink)
			_pix(img, 20, 28, 5, 5, ink)
			_pix(img, 14, 8, 4, 6, body)
		"elite":
			_pix(img, 8, 14, 16, 14, body)
			_pix(img, 10, 6, 12, 8, steel.darkened(0.1))
			_pix(img, 13, 8, 6, 5, skin)
			_pix(img, 6, 12, 4, 8, body.darkened(0.2))
			_pix(img, 22, 12, 4, 8, body.darkened(0.2))
			_pix(img, 14, 2, 4, 4, Color("f0d56a"))
		_:
			_pix(img, 11, 12, 10, 14, body)
			_pix(img, 13, 6, 6, 6, skin)
			_pix(img, 10, 18, 4, 8, body.lightened(0.1))
			_pix(img, 11, 28 + leg, 3, 6, ink)
			_pix(img, 18, 28, 3, 6, ink)
	var tex = ImageTexture.create_from_image(img)
	_sprites[key] = tex
	return tex


func _pix(img: Image, x: int, y: int, w: int, h: int, col: Color) -> void:
	img.fill_rect(Rect2i(x, y, w, h), col)
