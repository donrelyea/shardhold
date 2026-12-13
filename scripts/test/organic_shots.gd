class_name OrganicShots
extends RefCounted

## Headless capture of the organic terrain renderer for skirmish and the showcase map.

const OUT := "/opt/cursor/artifacts"
var bake_px: int = 32


func run() -> int:
	DirAccess.make_dir_recursive_absolute(OUT)
	var sprites = SpriteLib.get_shared()
	if sprites.terrain_rect("tree_round_0").size.x < 56.0:
		push_error("organic tree piece did not load")
		return 1
	_shoot_map(sprites, "res://data/map_skirmish.json", "skirmish")
	_shoot_map(sprites, "res://data/map_organic.json", "showcase")
	_shoot_units(sprites)
	print("ORGANIC SHOTS done")
	return 0


func _shoot_map(sprites: SpriteLib, map_path: String, tag: String) -> void:
	var sim = SimWorld.new(DataLibrary.load_default(), 12345)
	sim.ai_enabled = false
	sim.setup(map_path)
	var view = _view(sim, sprites)
	var img: Image = view.terrain_tex.get_image()
	bake_px = img.get_width() / sim.map_w
	_bake_shimmer(view, img)
	_save_ascii(sim, "%s/ascii-%s.txt" % [OUT, tag])
	if tag == "skirmish":
		_save(img, "skirmish-fullmap-1x")
		_save_pair(img, "skirmish-wide", 8, 6, 48, 44)
		_save_pair(img, "skirmish-forest-edge", 34, 2, 18, 14)
		_save_pair(img, "skirmish-rock-field", 16, 16, 18, 14)
		_save_pair(img, "skirmish-road", 4, 26, 22, 16)
		_save_pair(img, "skirmish-bridge", 20, 24, 22, 16)
	else:
		_save(img, "showcase-fullmap-1x")
		_save_pair(img, "showcase-forest-edge", 32, 2, 14, 10)
		_save_pair(img, "showcase-rock", 8, 14, 16, 12)
		_save_pair(img, "showcase-road-bend", 8, 10, 22, 14)
		_save_pair(img, "showcase-bridge", 22, 16, 16, 14)
		_save_pair(img, "showcase-pond", 4, 22, 16, 12)


func _shoot_units(sprites: SpriteLib) -> void:
	var sim = SimWorld.new(DataLibrary.load_default(), 12345)
	sim.ai_enabled = false
	sim.setup("res://data/map_organic.json")
	var view = _view(sim, sprites)
	var base: Image = view.terrain_tex.get_image()
	bake_px = base.get_width() / sim.map_w
	_bake_shimmer(view, base)
	var posed = _spawn_spots(sim, [Vector2i(29, 21), Vector2i(30, 21), Vector2i(31, 21), Vector2i(29, 22), Vector2i(30, 22), Vector2i(31, 22)], "human_shieldman")
	var still = base.duplicate()
	_stamp_units(still, sprites, posed, Color(64.0 / 255.0, 118.0 / 255.0, 196.0 / 255.0))
	_save_pair(still, "showcase-bridge-units", 22, 16, 16, 14)
	var marchers = _spawn_spots(sim, [Vector2i(14, 14), Vector2i(15, 14), Vector2i(16, 14), Vector2i(14, 15), Vector2i(15, 15), Vector2i(16, 15)], "human_shieldman")
	var ids: Array = []
	for e in marchers:
		ids.append(e.id)
	sim.issue(0, SimCommand.Type.MOVE, ids, 0, 24, 20, "")
	var frames: Array = []
	for i in 8:
		for _s in 12:
			sim.step()
		var frame = base.duplicate()
		_stamp_units(frame, sprites, marchers, Color(64.0 / 255.0, 118.0 / 255.0, 196.0 / 255.0))
		var crop = _crop(frame, 10, 12, 18, 12)
		var big = crop.duplicate()
		big.resize(crop.get_width() * 2, crop.get_height() * 2, Image.INTERPOLATE_NEAREST)
		var stem = "showcase-bend-frame-%d" % i
		_save(big, stem)
		frames.append(big)
	_save_gif(frames, "showcase-bend-move.gif")
	var cross = _spawn_spots(sim, [Vector2i(29, 17), Vector2i(30, 17), Vector2i(31, 17), Vector2i(29, 18), Vector2i(30, 18), Vector2i(31, 18)], "orc_ravager")
	var cids: Array = []
	for e in cross:
		cids.append(e.id)
	sim.issue(0, SimCommand.Type.MOVE, cids, 0, 30, 26, "")
	var bridge_frames: Array = []
	for i in 8:
		for _s in 8:
			sim.step()
		var frame = base.duplicate()
		_stamp_units(frame, sprites, cross, Color(178.0 / 255.0, 74.0 / 255.0, 46.0 / 255.0))
		var crop = _crop(frame, 22, 16, 16, 14)
		var big = crop.duplicate()
		big.resize(crop.get_width() * 2, crop.get_height() * 2, Image.INTERPOLATE_NEAREST)
		_save(big, "showcase-bridge-frame-%d" % i)
		bridge_frames.append(big)
	_save_gif(bridge_frames, "showcase-bridge-move.gif")


func _view(sim: SimWorld, sprites: SpriteLib) -> WorldView:
	var view = WorldView.new()
	view.sim = sim
	view.sprites = sprites
	view._rebuild_terrain()
	return view


func _spawn_spots(sim: SimWorld, spots: Array, type_id: String) -> Array:
	var out: Array = []
	for s in spots:
		var p: Vector2i = s
		if not sim.is_walkable(p.x, p.y):
			continue
		var e = sim.debug_spawn(0, type_id, p.x, p.y)
		if e == null:
			continue
		e.auto_acquire = false
		out.append(e)
	return out


func _stamp_units(img: Image, sprites: SpriteLib, units: Array, team: Color) -> void:
	for e in units:
		var spec = sprites.unit_spec(e.type_id)
		if spec.is_empty():
			continue
		var tex = sprites.sheet_texture(spec, "idle", team)
		if tex == null:
			continue
		var sheet = tex.get_image()
		var region = sprites.frame_region(spec, "idle", 0, 0)
		var pivot = sprites.pivot_of(spec)
		var scale = 1
		if bake_px > SimConst.ART_PX:
			scale = bake_px / SimConst.ART_PX
		var foot = Vector2(float(e.x) / float(SimConst.FP) * float(SimConst.ART_PX * scale), float(e.y) / float(SimConst.FP) * float(SimConst.ART_PX * scale) + 10.0 * float(scale))
		var top = foot - pivot * float(scale)
		var piece = sheet.get_region(Rect2i(int(region.position.x), int(region.position.y), int(region.size.x), int(region.size.y)))
		if scale != 1:
			piece.resize(int(region.size.x) * scale, int(region.size.y) * scale, Image.INTERPOLATE_NEAREST)
		var sx = 0
		var sy = 0
		var sw = piece.get_width()
		var sh = piece.get_height()
		var dx = int(top.x)
		var dy = int(top.y)
		if dx < 0:
			sx -= dx
			sw += dx
			dx = 0
		if dy < 0:
			sy -= dy
			sh += dy
			dy = 0
		if dx + sw > img.get_width():
			sw = img.get_width() - dx
		if dy + sh > img.get_height():
			sh = img.get_height() - dy
		if sw < 1 or sh < 1:
			continue
		img.blend_rect(piece, Rect2i(sx, sy, sw, sh), Vector2i(dx, dy))


func _save_ascii(sim: SimWorld, path: String) -> void:
	var f = FileAccess.open(path, FileAccess.WRITE)
	f.store_line("%s %dx%d" % [sim.map_id, sim.map_w, sim.map_h])
	f.store_line(". grass  T tree  # rock  ~ water  G gold  S stone  = road")
	for y in sim.map_h:
		var line = ""
		for x in sim.map_w:
			var t: int = sim.terrain[y * sim.map_w + x]
			var road = sim.road.size() == sim.map_w * sim.map_h and sim.road[y * sim.map_w + x] != 0
			var ch = "."
			if t == SimConst.TILE_WATER:
				ch = "~"
			elif t == SimConst.TILE_ROCK:
				ch = "#"
			elif t == SimConst.TILE_TREE:
				ch = "T"
			elif t == SimConst.TILE_GOLD:
				ch = "G"
			elif t == SimConst.TILE_STONE:
				ch = "S"
			if road and t == SimConst.TILE_GRASS:
				ch = "="
			line += ch
		f.store_line(line)
	f.close()
	print("ASCII ", path)


func _save_gif(frames: Array, name: String) -> void:
	if frames.is_empty():
		return
	var dir = "/tmp/organic-gif-%s" % name.get_basename()
	DirAccess.make_dir_recursive_absolute(dir)
	for i in frames.size():
		var frame: Image = frames[i]
		frame.save_png("%s/%02d.png" % [dir, i])
	var tool = "/tmp/mk_gif.py"
	if not FileAccess.file_exists(tool):
		var script = FileAccess.open(tool, FileAccess.WRITE)
		script.store_string("import glob,sys\nfrom PIL import Image\nfs=sorted(glob.glob(sys.argv[1]+'/*.png'))\nims=[Image.open(f).convert('RGBA') for f in fs]\nims[0].save(sys.argv[2], save_all=True, append_images=ims[1:], duration=140, loop=0)\n")
		script.close()
	var code = OS.execute("python3", [tool, dir, "%s/%s" % [OUT, name]])
	print("GIF %s/%s (%d)" % [OUT, name, code])


func _bake_shimmer(view: WorldView, img: Image) -> void:
	var col = Color(0.78, 0.92, 0.96, 0.38)
	for y in view.sim.map_h:
		for x in view.sim.map_w:
			var streak = view.shimmer_rect(x, y, 8, 2)
			if streak.size.x < 1.0:
				continue
			var scale = 1.0
			if view.sim.map_w > 0:
				scale = float(img.get_width()) / float(view.sim.map_w * SimConst.ART_PX)
			streak.position *= scale
			streak.size *= scale
			_blend_color(img, streak, col)


func _blend_color(img: Image, rect: Rect2, col: Color) -> void:
	var x0 = int(floor(rect.position.x))
	var y0 = int(floor(rect.position.y))
	var x1 = int(ceil(rect.position.x + rect.size.x))
	var y1 = int(ceil(rect.position.y + rect.size.y))
	for py in range(y0, y1):
		for px in range(x0, x1):
			if px < 0 or py < 0 or px >= img.get_width() or py >= img.get_height():
				continue
			var base = img.get_pixel(px, py)
			img.set_pixel(px, py, Color(col.r * col.a + base.r * (1.0 - col.a), col.g * col.a + base.g * (1.0 - col.a), col.b * col.a + base.b * (1.0 - col.a), base.a))


func _save_pair(img: Image, stem: String, tx: int, ty: int, tw: int, th: int) -> void:
	var crop = _crop(img, tx, ty, tw, th)
	_save(crop, stem + "-1x")
	var big = crop.duplicate()
	big.resize(crop.get_width() * 2, crop.get_height() * 2, Image.INTERPOLATE_NEAREST)
	_save(big, stem + "-2x")


func _crop(img: Image, tx: int, ty: int, tw: int, th: int) -> Image:
	var px = bake_px if bake_px > 0 else SimConst.ART_PX
	var x = tx * px
	var y = ty * px
	var w = mini(tw * px, img.get_width() - x)
	var h = mini(th * px, img.get_height() - y)
	return img.get_region(Rect2i(x, y, w, h))


func _save(img: Image, stem: String) -> void:
	var path = "%s/%s.png" % [OUT, stem]
	var err = img.save_png(path)
	print("SHOT %s (%d)" % [path, err])
