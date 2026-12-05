class_name WorldView
extends Node2D

## Draws the map and entities. Positions are interpolated; nothing here is simulated.

var sim: SimWorld
var session = null
var terrain_tex: ImageTexture
var seen_rev: int = -1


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
	if e.role == "palisade" or e.role == "stone_wall" or e.role == "gate":
		draw_rect(Rect2(px + 4, py + 6, w - 8, h - 16), Color("c4b48a"))
	elif e.role.ends_with("tower"):
		draw_rect(Rect2(px + w * 0.3, py - 10, w * 0.4, 14), col.lightened(0.15))
	if selected:
		draw_rect(Rect2(px - 2, py - 2, w + 4, h), Color("f0d56a"), false, 2.0)
	_draw_bar(px + 4, py - 8, w - 8, e.hp, e.hp_max)


func _draw_unit(e: SimEntity, selected: bool) -> void:
	var p = _unit_px(e)
	var col = _owner_color(e.owner)
	draw_set_transform(p + Vector2(0, 8), 0.0, Vector2(1.0, 0.45))
	draw_circle(Vector2.ZERO, 9.0, Color(0, 0, 0, 0.35))
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
	if e.role == "worker":
		draw_circle(p, 8.0, col.darkened(0.35))
		draw_circle(p, 6.5, col)
	elif e.role == "pike":
		var tip = PackedVector2Array([p + Vector2(0, -10), p + Vector2(8, 8), p + Vector2(-8, 8)])
		draw_colored_polygon(tip, col)
	elif e.role == "cavalry":
		draw_rect(Rect2(p.x - 11, p.y - 6, 22, 12), col)
	elif e.role == "caster":
		draw_circle(p, 7.0, col.lightened(0.2))
		draw_rect(Rect2(p.x - 2, p.y - 8, 4, 16), Color("f2d56a"))
	elif e.role == "healer" or e.role == "support":
		draw_circle(p, 7.0, col)
		draw_rect(Rect2(p.x - 2, p.y - 6, 4, 12), Color("f4f4f4"))
		draw_rect(Rect2(p.x - 6, p.y - 2, 12, 4), Color("f4f4f4"))
	elif e.role == "siege":
		draw_rect(Rect2(p.x - 10, p.y - 8, 20, 16), col.darkened(0.2))
		draw_rect(Rect2(p.x - 4, p.y - 12, 8, 6), Color("6b5a32"))
	elif e.role == "elite":
		draw_rect(Rect2(p.x - 8, p.y - 8, 16, 16), col)
		draw_rect(Rect2(p.x - 3, p.y - 12, 6, 6), Color("f0d56a"))
	elif e.role == "ranged":
		var pts = PackedVector2Array([
			p + Vector2(0, -9),
			p + Vector2(8, 0),
			p + Vector2(0, 9),
			p + Vector2(-8, 0),
		])
		draw_colored_polygon(pts, col)
		var outline = pts.duplicate()
		outline.append(pts[0])
		draw_polyline(outline, col.darkened(0.4), 1.5)
	else:
		draw_rect(Rect2(p.x - 7, p.y - 7, 14, 14), col.darkened(0.4))
		draw_rect(Rect2(p.x - 6, p.y - 6, 12, 12), col)
	if selected:
		draw_arc(p, 12.0, 0.0, TAU, 20, Color("f0d56a"), 2.0)
	_draw_bar(p.x - 10, p.y - 16, 20, e.hp, e.hp_max)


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
	elif session.arming == "attack":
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
	return seen == 2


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
