class_name OrganicShots
extends RefCounted

## Headless capture of the organic terrain renderer. Saves the WorldView terrain
## image (the texture the match draws) plus nearest-neighbour 2x crops.

const MAP := "res://data/map_skirmish.json"
const OUT := "/opt/cursor/artifacts"


func run() -> int:
	var sim = SimWorld.new(DataLibrary.load_default(), 12345)
	sim.ai_enabled = false
	sim.setup(MAP)
	var view = WorldView.new()
	view.sim = sim
	view.sprites = SpriteLib.get_shared()
	if view.sprites.terrain_rect("tree_round_0").size.x < 56.0:
		push_error("organic tree piece did not load")
		return 1
	if view.sprites.terrain_rect("road_fillet_ne").size.x < 64.0:
		push_error("organic fillet did not load")
		return 1
	if view.sprites.terrain_rect("grass_0").size.x < 32.0:
		push_error("legacy grass fallback missing")
		return 1
	if view.sprites.terrain_sheet_image("tree_round_0") == null:
		push_error("organic sheet image missing")
		return 1
	if view.sprites.terrain_sheet_image("bridge") == null:
		push_error("legacy bridge sheet missing")
		return 1
	view._rebuild_terrain()
	var img: Image = view.terrain_tex.get_image()
	if img == null or img.get_width() < 32:
		push_error("terrain image was not built")
		return 1
	_bake_shimmer(view, img)
	DirAccess.make_dir_recursive_absolute(OUT)
	_save(img, "organic-fullmap-1x")
	# Forest at (38, 6), with grass around the canopy edge.
	_save_pair(img, "organic-forest-edge", 34, 2, 14, 12)
	# Rock field at (22, 18) and the loose boulders on the grass around it.
	_save_pair(img, "organic-rock-field", 18, 14, 16, 12)
	# East-west road meets the bridge deck. Live maps have no bent road, so this
	# junction is the road piece that changes (road_bridge flare onto the deck).
	_save_pair(img, "organic-road-turn", 22, 28, 16, 10)
	# River, rounded banks, and the bridge deck.
	_save_pair(img, "organic-bridge-river", 24, 24, 14, 16)
	# Pond at (40, 50).
	_save_pair(img, "organic-pond", 36, 46, 16, 12)
	# Wide centre of the skirmish map: river, bridge, road, forest, rock.
	_save_pair(img, "organic-wide", 12, 8, 40, 40)
	print("ORGANIC SHOTS map %dx%d image %dx%d" % [sim.map_w, sim.map_h, img.get_width(), img.get_height()])
	return 0


func _bake_shimmer(view: WorldView, img: Image) -> void:
	var col = Color(0.78, 0.92, 0.96, 0.38)
	var shift = 8
	var tick = 2
	for y in view.sim.map_h:
		for x in view.sim.map_w:
			var streak = view.shimmer_rect(x, y, shift, tick)
			if streak.size.x < 1.0:
				continue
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
			var out = Color(
				col.r * col.a + base.r * (1.0 - col.a),
				col.g * col.a + base.g * (1.0 - col.a),
				col.b * col.a + base.b * (1.0 - col.a),
				base.a
			)
			img.set_pixel(px, py, out)


func _save_pair(img: Image, stem: String, tx: int, ty: int, tw: int, th: int) -> void:
	var crop = _crop(img, tx, ty, tw, th)
	_save(crop, stem + "-1x")
	var big = crop.duplicate()
	big.resize(crop.get_width() * 2, crop.get_height() * 2, Image.INTERPOLATE_NEAREST)
	_save(big, stem + "-2x")


func _crop(img: Image, tx: int, ty: int, tw: int, th: int) -> Image:
	var x = tx * SimConst.TILE_PX
	var y = ty * SimConst.TILE_PX
	var w = tw * SimConst.TILE_PX
	var h = th * SimConst.TILE_PX
	if x + w > img.get_width():
		w = img.get_width() - x
	if y + h > img.get_height():
		h = img.get_height() - y
	return img.get_region(Rect2i(x, y, w, h))


func _save(img: Image, stem: String) -> void:
	var path = "%s/%s.png" % [OUT, stem]
	var err = img.save_png(path)
	print("SHOT %s (%d)" % [path, err])
