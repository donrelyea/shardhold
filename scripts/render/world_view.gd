class_name WorldView
extends Node2D

## Draws the map and entities from SpriteLib. Positions are interpolated.
## Nothing here is simulated, and no pixel path is special-cased by faction.
##
## Entities are child canvas items sorted by simulation y. Painted Human, Orc,
## Goblin, Elf, and Dwarf buildings, the terrain, and the Human, Orc, Goblin,
## Elf, and Dwarf idle/walk sheets are 2x art drawn at render_scale 1.0, so a source
## pixel is one world pixel. The ground image is baked at TILE_PX. Sheets that
## omit render_scale are nearest-upscaled by SimConst.VISUAL_SCALE. A
## unit animation may set its own frame size, pivot, and render_scale.
## Human, Orc, Goblin, Elf, and Dwarf actions are 2x cells at 1.0, often larger than idle, and
## the pivot is the same ground point so a swing or a fall does not jump.
## A fractional render_scale uses linear filtering.
## A damaged building draws shared flames on its fire anchors. The additive
## child is only the warm glow. Smoke and embers are draw-pen stamps from
## the same painted textures: one particle material cannot crossfade the
## dark and ash pools over a puff's life. Rubble is render-only.
## Construction dust is render-only too. A site puffs along its base when it
## is placed, each time the construct frame advances, and a little harder when
## it finishes. While a worker is on the site, a few khaki motes drift low
## and fade. A paused site emits none. Cancelling still plays the short puff.
## Blood, building chips, cleric pluses, and wizard fireballs are the same
## kind of picture: they watch the world after the tick and never write back.

var sim: SimWorld
var session = null
var terrain_tex: ImageTexture
var fog_tex: ImageTexture
var fog_tick: int = -1
var fog_slot: int = -1
var fog_map_w: int = 0
var fog_map_h: int = 0
var seen_rev: int = -1
var sprites: SpriteLib
var _facing: Dictionary = {}
var _known: Dictionary = {}
var _fx: Array = []
var _bridge_row: PackedByteArray = PackedByteArray()
var _road_row: PackedByteArray = PackedByteArray()
var _shore_mask: PackedInt32Array = PackedInt32Array()
var _ground: GroundLayer
var _fog_layer: FogLayer
var _actor_root: Node2D
var _overlay: OverlayLayer
var _ghost_layer: GhostLayer
var _actors: Dictionary = {}
var _actors_sim: SimWorld
var _art_top: Dictionary = {}
var _fire_lib: Dictionary = {}
var _fire_lib_loaded: bool = false
var _motes: Array = []
var _emit_acc: Dictionary = {}
var _build_stage: Dictionary = {}
var _dust_stamps: Array = []
var _dust_stamps_ready: bool = false
var _rubble_nodes: Dictionary = {}
var _fx_seq: int = 1
var _fx_sim: SimWorld
var _art_rng := RandomNumberGenerator.new()
var _pops: Array = []
var _watch: Dictionary = {}
var _watch_sim: SimWorld
var _trail: Dictionary = {}
var _magic_hits: Dictionary = {}
var _pen: CanvasItem
var _org: Vector2 = Vector2.ZERO
var detail_grass_tiles: int = 0
var open_grass_tiles: int = 0
var decal_placed: int = 0
var decal_hosts: int = 0
var decal_rejected: int = 0

const TREE_EDGE := ["tree_round_0", "tree_round_1", "tree_round_2", "tree_round_3", "tree_round_4", "tree_small_0", "tree_small_1", "tree_big_0"]
const ROCK_BOULDER := [0, 1, 3, 5]


func _ready() -> void:
	_art_rng.randomize()
	sprites = SpriteLib.get_shared()
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_ground = GroundLayer.new()
	_ground.view = self
	_ground.name = "Ground"
	_ground.z_index = 0
	_ground.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	add_child(_ground)
	_fog_layer = FogLayer.new()
	_fog_layer.view = self
	_fog_layer.name = "Fog"
	_fog_layer.z_index = 1
	_fog_layer.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	add_child(_fog_layer)
	_actor_root = Node2D.new()
	_actor_root.name = "Actors"
	_actor_root.z_index = 2
	_actor_root.y_sort_enabled = true
	_actor_root.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	add_child(_actor_root)
	_overlay = OverlayLayer.new()
	_overlay.view = self
	_overlay.name = "Overlay"
	_overlay.z_index = 3
	_overlay.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	add_child(_overlay)
	_ghost_layer = GhostLayer.new()
	_ghost_layer.view = self
	_ghost_layer.name = "Ghost"
	_ghost_layer.z_index = 4
	_ghost_layer.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	add_child(_ghost_layer)


func _process(_delta: float) -> void:
	if sim == null:
		return
	if sprites == null:
		sprites = SpriteLib.get_shared()
	if seen_rev != sim.terrain_rev:
		_rebuild_terrain()
		seen_rev = sim.terrain_rev
	_track_fx(_delta)
	_track_combat(_delta)
	_sync_rubble_nodes()
	_step_motes(_delta)
	_sync_actors()
	_sync_ghost_filter()
	if _ground != null:
		_ground.queue_redraw()
	if _fog_layer != null:
		_fog_layer.queue_redraw()
	if _overlay != null:
		_overlay.queue_redraw()
	if _ghost_layer != null:
		_ghost_layer.queue_redraw()


func _rebuild_terrain() -> void:
	# Native 2x. The sheet cells are 64 px, and the texture is drawn 1:1
	# into world space, so this image is not scaled on the way to the screen.
	var w = sim.map_w * SimConst.TILE_PX
	var h = sim.map_h * SimConst.TILE_PX
	var img = Image.create(w, h, false, Image.FORMAT_RGBA8)
	_cache_terrain_flags()
	_pass_ground(img)
	_pass_rock(img)
	_pass_road(img)
	_pass_fillets(img)
	_pass_shores(img)
	_pass_bridges(img)
	_pass_decals(img)
	_pass_decorations(img)
	if terrain_tex == null or terrain_tex.get_width() != w or terrain_tex.get_height() != h:
		terrain_tex = ImageTexture.create_from_image(img)
	else:
		terrain_tex.update(img)


func _cache_terrain_flags() -> void:
	var n = sim.map_w * sim.map_h
	_bridge_row = PackedByteArray()
	_bridge_row.resize(n)
	_road_row = PackedByteArray()
	_road_row.resize(n)
	_shore_mask = PackedInt32Array()
	_shore_mask.resize(n)
	_shore_mask.fill(-1)
	for y in sim.map_h:
		for x in sim.map_w:
			var i = y * sim.map_w + x
			_bridge_row[i] = 1 if _is_bridge(x, y) else 0
			_road_row[i] = 1 if _road_at(x, y) else 0
	_flare_bridge_approaches()


func _pass_ground(img: Image) -> void:
	detail_grass_tiles = 0
	open_grass_tiles = 0
	for y in sim.map_h:
		for x in sim.map_w:
			var hsh = _vis_hash(x, y)
			var tile: int = sim.terrain[y * sim.map_w + x]
			if tile == SimConst.TILE_WATER or _flag(_bridge_row, x, y):
				# water_3 is on the sheet. The ground still cycles water_0..2.
				_blit_tile(img, "water_%d" % (hsh % 3), x, y)
				continue
			var ground = "grass_%d" % (hsh % 5)
			var open = tile == SimConst.TILE_GRASS and not _flag(_road_row, x, y)
			if open:
				open_grass_tiles += 1
				# Rare detail tiles. Their border matches grass_0, so they
				# sit in the grass set. About 7% of open grass.
				var h2 = _vis_hash(x + 977, y + 131)
				if h2 % 100 < 7:
					ground = "grass_detail_%d" % ((h2 >> 8) % 4)
					detail_grass_tiles += 1
			_blit_tile(img, ground, x, y)
			# Dirt stays on open grass. Skip tiles that touch water so it does not sit on the bank.
			if not open:
				continue
			if hsh % 13 != 0 or _touches_water(x, y):
				continue
			_blit_tile(img, "dirt", x, y)


func _pass_rock(img: Image) -> void:
	for y in sim.map_h:
		for x in sim.map_w:
			if sim.terrain[y * sim.map_w + x] != SimConst.TILE_ROCK:
				continue
			var mask = _autoblock_mask(x, y, "rock")
			var suffix = ""
			if mask == 255:
				var which = (_vis_hash(x, y) >> 5) % 4
				if which == 1:
					suffix = "_b"
				elif which == 2:
					suffix = "_c"
				elif which == 3:
					suffix = "_d"
			_blit_tile(img, "rock_%03d%s" % [mask, suffix], x, y)


func _pass_road(img: Image) -> void:
	for y in sim.map_h:
		for x in sim.map_w:
			if not _flag(_road_row, x, y):
				continue
			var side = _bridge_side(x, y)
			# A wide deck is one span. The single-tile flare piece would stamp a
			# post on every approach tile, so a wide bridge uses the autotile.
			if side != "" and not _bridge_span_wide(x, y, side):
				_blit_tile(img, "road_bridge_%s" % side, x, y)
			else:
				_blit_tile(img, "road_%03d" % _autoblock_mask(x, y, "road"), x, y)


func _pass_fillets(img: Image) -> void:
	# Inside corner of a road bend, drawn on the grass or tree tile. The
	# 128x128 piece is centred on the shared corner. Skip a corner that touches a bridge.
	for y in sim.map_h:
		for x in sim.map_w:
			var tile: int = sim.terrain[y * sim.map_w + x]
			if tile != SimConst.TILE_GRASS and tile != SimConst.TILE_TREE:
				continue
			if _flag(_road_row, x, y) or _flag(_bridge_row, x, y):
				continue
			_try_fillet(img, x, y, "ne", 0, -1, 1, 0, x + 1, y)
			_try_fillet(img, x, y, "nw", 0, -1, -1, 0, x, y)
			_try_fillet(img, x, y, "se", 0, 1, 1, 0, x + 1, y + 1)
			_try_fillet(img, x, y, "sw", 0, 1, -1, 0, x, y + 1)


func _try_fillet(img: Image, x: int, y: int, corner: String, ax: int, ay: int, bx: int, by: int, cx: int, cy: int) -> void:
	var ax2 = x + ax
	var ay2 = y + ay
	var bx2 = x + bx
	var by2 = y + by
	if not _roadish(ax2, ay2) or not _roadish(bx2, by2):
		return
	if _flag(_bridge_row, ax2, ay2) or _flag(_bridge_row, bx2, by2):
		return
	var piece = "road_fillet_%s" % corner
	var rect = sprites.terrain_rect(piece)
	if rect.size.x < 1.0:
		return
	var px = cx * SimConst.TILE_PX - int(rect.size.x) / 2
	var py = cy * SimConst.TILE_PX - int(rect.size.y) / 2
	_blit_top_left(img, piece, px, py)


func _pass_shores(img: Image) -> void:
	for y in sim.map_h:
		for x in sim.map_w:
			var tile: int = sim.terrain[y * sim.map_w + x]
			var bridge = _flag(_bridge_row, x, y)
			if tile != SimConst.TILE_WATER and not bridge:
				continue
			var mask = _autoblock_mask(x, y, "shore")
			_shore_mask[y * sim.map_w + x] = mask
			if mask == 255:
				continue
			_blit_tile(img, "shore_%03d" % mask, x, y)


func _pass_bridges(img: Image) -> void:
	var seen: Dictionary = {}
	for y in sim.map_h:
		for x in sim.map_w:
			if not _flag(_bridge_row, x, y):
				continue
			var key = Vector2i(x, y)
			if seen.has(key):
				continue
			var cells: Array = []
			_gather_bridge(x, y, seen, cells)
			_paint_deck(img, cells)


func _pass_decals(img: Image) -> void:
	# Render only. Seeded from the tile, so every client draws the same litter.
	# Trees and buildings are painted after this and cover anything they overlap.
	decal_placed = 0
	decal_hosts = 0
	decal_rejected = 0
	var sheet = sprites.decal_image()
	var catalog: Array = sprites.decal_list()
	if sheet == null or catalog.is_empty():
		return
	var foot = _footprint_row()
	var orc_halls = _faction_anchors(true)
	var other_halls = _faction_anchors(false)
	var placed: Array = []
	var seq = 0
	for y in sim.map_h:
		for x in sim.map_w:
			if not _decal_host(x, y, foot):
				continue
			var tags = _decal_tags(x, y, orc_halls, other_halls)
			var pools = _decal_pools(catalog, tags)
			var spec: Array = pools[0]
			var open: Array = pools[1]
			decal_hosts += 1
			var dens = _lf_noise(x, y)
			var jitter = float(_vis_hash(x + 3, y + 5) % 100) / 100.0
			# Same noise and the same 0.22 floor, at about half the old
			# slope, capped at 2. Clusters stay where the noise peaks.
			# Forest edges still get one extra, so open steppe is the
			# part that opens up.
			var n = int(maxf(0.0, dens - 0.22) * 3.5 + jitter * 0.8)
			if tags.has("near_forest") and _vis_hash(x + 11, y + 23) % 100 < 60:
				n += 1
			n = mini(n, 2)
			for k in n:
				var h = _vis_hash(x * 31 + k * 7, y * 17 + k * 3)
				var pool: Array = open
				if not spec.is_empty() and (h >> 4) % 3 != 0:
					pool = spec
				if pool.is_empty():
					continue
				var decal: Dictionary = pool[(h >> 6) % pool.size()]
				var px = x * SimConst.TILE_PX + 10 + (h % 44)
				var py = y * SimConst.TILE_PX + 14 + ((h >> 10) % 44)
				var fit = _fit_decal(decal, px, py, x, y, foot)
				if fit.x < -1000:
					decal_rejected += 1
					continue
				placed.append({"py": fit.y, "i": seq, "decal": decal, "px": fit.x})
				seq += 1
	placed.sort_custom(func(a, b):
		if int(a["py"]) != int(b["py"]):
			return int(a["py"]) < int(b["py"])
		return int(a["i"]) < int(b["i"])
	)
	for item in placed:
		var decal: Dictionary = item["decal"]
		var piv: Array = decal.get("pivot", [0, 0])
		var dx = int(item["px"]) - int(piv[0])
		var dy = int(item["py"]) - int(piv[1])
		_blend_sheet_rect(img, sheet, int(decal["x"]), int(decal["y"]), int(decal["w"]), int(decal["h"]), dx, dy)
		decal_placed += 1


func _decal_host(x: int, y: int, foot: PackedByteArray) -> bool:
	if x < 0 or y < 0 or x >= sim.map_w or y >= sim.map_h:
		return false
	if sim.terrain[y * sim.map_w + x] != SimConst.TILE_GRASS:
		return false
	if _flag(_road_row, x, y) or _flag(_bridge_row, x, y):
		return false
	if foot[y * sim.map_w + x] != 0:
		return false
	return true


func _decal_tags(x: int, y: int, orc_halls: Array, other_halls: Array) -> Dictionary:
	var tags = {"open_grass": true}
	if _neighbor_flag(_road_row, x, y):
		tags["near_road"] = true
	if _neighbor_terrain(x, y, SimConst.TILE_TREE):
		tags["near_forest"] = true
	if _neighbor_water_or_bridge(x, y):
		tags["near_water"] = true
	if _orc_territory(x, y, orc_halls, other_halls):
		tags["orc_territory"] = true
	return tags


func _neighbor_flag(row: PackedByteArray, x: int, y: int) -> bool:
	for dy in range(-1, 2):
		for dx in range(-1, 2):
			if dx == 0 and dy == 0:
				continue
			if _flag(row, x + dx, y + dy):
				return true
	return false


func _neighbor_terrain(x: int, y: int, kind: int) -> bool:
	for dy in range(-1, 2):
		for dx in range(-1, 2):
			if dx == 0 and dy == 0:
				continue
			var nx = x + dx
			var ny = y + dy
			if nx < 0 or ny < 0 or nx >= sim.map_w or ny >= sim.map_h:
				continue
			if sim.terrain[ny * sim.map_w + nx] == kind:
				return true
	return false


func _neighbor_water_or_bridge(x: int, y: int) -> bool:
	for dy in range(-1, 2):
		for dx in range(-1, 2):
			if dx == 0 and dy == 0:
				continue
			if _water(x + dx, y + dy) or _flag(_bridge_row, x + dx, y + dy):
				return true
	return false


## Nearer an orc start (town hall, or any building they still hold) than any
## other player's. No orc player means no skulls. An all-orc map is all theirs.
func _orc_territory(x: int, y: int, orc_halls: Array, other_halls: Array) -> bool:
	var orc_d = _nearest_anchor(x, y, orc_halls)
	if orc_d < 0.0:
		return false
	var other_d = _nearest_anchor(x, y, other_halls)
	if other_d < 0.0:
		return true
	return orc_d < other_d


func _nearest_anchor(x: int, y: int, halls: Array) -> float:
	var best = -1.0
	for hall in halls:
		var at: Vector2 = hall
		var dx = float(x) + 0.5 - at.x
		var dy = float(y) + 0.5 - at.y
		var d = dx * dx + dy * dy
		if best < 0.0 or d < best:
			best = d
	return best


func _faction_anchors(orc: bool) -> Array:
	var out: Array = []
	if sim == null:
		return out
	for p in sim.players:
		var player: SimWorld.Player = p
		var is_orc = player.faction == "orc"
		if is_orc != orc:
			continue
		var at = _player_anchor(player.id)
		if at.x < 0.0:
			continue
		out.append(at)
	return out


func _player_anchor(pid: int) -> Vector2:
	var hall = sim.town_hall(pid)
	if hall != null:
		return Vector2(float(hall.tile_x) + float(hall.fw) * 0.5, float(hall.tile_y) + float(hall.fh) * 0.5)
	for e in sim.entities:
		if e == null or not e.alive or e.owner != pid or e.kind != SimEntity.Kind.BUILDING:
			continue
		return Vector2(float(e.tile_x) + float(e.fw) * 0.5, float(e.tile_y) + float(e.fh) * 0.5)
	return Vector2(-1, -1)


func _footprint_row() -> PackedByteArray:
	var n = sim.map_w * sim.map_h
	var foot = PackedByteArray()
	foot.resize(n)
	for e in sim.entities:
		if e == null or not e.alive:
			continue
		# Timber sits on tree tiles, which are already ineligible. Counting
		# every tree as a footprint would block litter on the forest edge.
		if e.kind == SimEntity.Kind.RESOURCE and e.resource_type == SimConst.RES_TIMBER:
			continue
		if e.kind != SimEntity.Kind.BUILDING and e.kind != SimEntity.Kind.RESOURCE:
			continue
		for ty in range(e.tile_y, e.tile_y + e.fh):
			for tx in range(e.tile_x, e.tile_x + e.fw):
				if tx < 0 or ty < 0 or tx >= sim.map_w or ty >= sim.map_h:
					continue
				foot[ty * sim.map_w + tx] = 1
	return foot


func _decal_pools(catalog: Array, tags: Dictionary) -> Array:
	var spec: Array = []
	var open: Array = []
	for decal in catalog:
		var decal_tags: Array = decal.get("tags", [])
		var hit = false
		var special = false
		for tag in decal_tags:
			var name = str(tag)
			if not tags.has(name):
				continue
			hit = true
			if name != "open_grass":
				special = true
		if not hit:
			continue
		if special:
			spec.append(decal)
		if decal_tags.has("open_grass"):
			open.append(decal)
	return [spec, open]


## Value noise on a 5-tile lattice. Smoothstep keeps the clumps soft.
func _lf_noise(x: int, y: int) -> float:
	var gx = float(x) / 5.0
	var gy = float(y) / 5.0
	var ix = int(floor(gx))
	var iy = int(floor(gy))
	var fx = gx - float(ix)
	var fy = gy - float(iy)
	fx = fx * fx * (3.0 - 2.0 * fx)
	fy = fy * fy * (3.0 - 2.0 * fy)
	var v00 = _lattice(ix, iy)
	var v10 = _lattice(ix + 1, iy)
	var v01 = _lattice(ix, iy + 1)
	var v11 = _lattice(ix + 1, iy + 1)
	return (v00 * (1.0 - fx) + v10 * fx) * (1.0 - fy) + (v01 * (1.0 - fx) + v11 * fx) * fy


func _lattice(i: int, j: int) -> float:
	return float(_vis_hash(i * 7 + 7 * 131, j * 13 + 7 * 71) % 1000) / 999.0


## Pull a decal back onto its tile when the sprite would cover a road centre,
## water, the bridge, a footprint, or a forest interior. Ruts may still sit
## on the shoulder of a road. Returns a sentinel x when nothing fits.
func _fit_decal(decal: Dictionary, px: int, py: int, hx: int, hy: int, foot: PackedByteArray) -> Vector2i:
	var tpx = SimConst.TILE_PX
	var cx = hx * tpx + tpx / 2
	var cy = hy * tpx + tpx / 2
	if _decal_clear(decal, px, py, hx, hy, foot):
		return Vector2i(px, py)
	for step in range(1, 8):
		var t = float(step) / 7.0
		var nx = int(round(lerpf(float(px), float(cx), t)))
		var ny = int(round(lerpf(float(py), float(cy), t)))
		if _decal_clear(decal, nx, ny, hx, hy, foot):
			return Vector2i(nx, ny)
	var w = int(decal.get("w", 0))
	var h = int(decal.get("h", 0))
	if w > 0 and h > 0 and w <= tpx and h <= tpx:
		var piv: Array = decal.get("pivot", [0, 0])
		var left = hx * tpx
		var top = hy * tpx
		var dx = clampi(px - int(piv[0]), left, left + tpx - w)
		var dy = clampi(py - int(piv[1]), top, top + tpx - h)
		var cpx = dx + int(piv[0])
		var cpy = dy + int(piv[1])
		if _decal_clear(decal, cpx, cpy, hx, hy, foot):
			return Vector2i(cpx, cpy)
	return Vector2i(-100000, -100000)


func _decal_clear(decal: Dictionary, px: int, py: int, hx: int, hy: int, foot: PackedByteArray) -> bool:
	var piv: Array = decal.get("pivot", [0, 0])
	var rect = Rect2i(px - int(piv[0]), py - int(piv[1]), int(decal.get("w", 0)), int(decal.get("h", 0)))
	if rect.size.x < 1 or rect.size.y < 1:
		return false
	var tpx = SimConst.TILE_PX
	var x0 = int(floor(float(rect.position.x) / float(tpx)))
	var y0 = int(floor(float(rect.position.y) / float(tpx)))
	var x1 = int(floor(float(rect.position.x + rect.size.x - 1) / float(tpx)))
	var y1 = int(floor(float(rect.position.y + rect.size.y - 1) / float(tpx)))
	var rut = str(decal.get("category", "")) == "rut"
	for ty in range(y0, y1 + 1):
		for tx in range(x0, x1 + 1):
			if tx == hx and ty == hy:
				continue
			if tx < 0 or ty < 0 or tx >= sim.map_w or ty >= sim.map_h:
				continue
			if _flag(_bridge_row, tx, ty) or _water(tx, ty):
				return false
			if foot[ty * sim.map_w + tx] != 0:
				return false
			if _forest_interior(tx, ty):
				return false
			if not _flag(_road_row, tx, ty):
				continue
			if not rut:
				return false
			for centre in _road_centre_rects(tx, ty):
				var band: Rect2i = centre
				if rect.intersection(band).size.x > 0 and rect.intersection(band).size.y > 0:
					return false
	return true


## Middle band of a road tile. The outer 18 px on the shoulders are the edge
## a wagon rut is allowed to cross. A crossing uses both bands.
func _road_centre_rects(tx: int, ty: int) -> Array:
	var tpx = SimConst.TILE_PX
	var inset = 18
	var inner = tpx - inset * 2
	var x0 = tx * tpx
	var y0 = ty * tpx
	var axis = _road_axis(tx, ty)
	var rects: Array = []
	if axis == "none":
		rects.append(Rect2i(x0 + inset, y0 + inset, inner, inner))
		return rects
	if axis == "h" or axis == "both":
		rects.append(Rect2i(x0, y0 + inset, tpx, inner))
	if axis == "v" or axis == "both":
		rects.append(Rect2i(x0 + inset, y0, inner, tpx))
	return rects


func _road_axis(x: int, y: int) -> String:
	var horiz = _roadish(x + 1, y) or _roadish(x - 1, y)
	var vert = _roadish(x, y - 1) or _roadish(x, y + 1)
	if horiz and vert:
		return "both"
	if horiz:
		return "h"
	if vert:
		return "v"
	return "none"


func _forest_interior(x: int, y: int) -> bool:
	if not _tree_at(x, y):
		return false
	return _tree_at(x, y - 1) and _tree_at(x + 1, y) and _tree_at(x, y + 1) and _tree_at(x - 1, y)


func _pass_decorations(img: Image) -> void:
	# Row-major so a tile lower on the screen overlaps the one above it.
	# Loose boulders, then the tree, on each tile.
	var chosen: Dictionary = {}
	for y in sim.map_h:
		for x in sim.map_w:
			if sim.terrain[y * sim.map_w + x] == SimConst.TILE_WATER or _flag(_bridge_row, x, y):
				continue
			_blit_loose_boulder(img, x, y)
			_blit_tree(img, x, y, chosen)


func _blit_loose_boulder(img: Image, x: int, y: int) -> void:
	var hsh = _vis_hash(x, y)
	if hsh % 3 != 0:
		return
	var tile: int = sim.terrain[y * sim.map_w + x]
	var variant = -1
	if tile == SimConst.TILE_ROCK:
		variant = int(ROCK_BOULDER[(hsh >> 4) % 4])
	elif tile == SimConst.TILE_GRASS and not _flag(_road_row, x, y) and _rock_nearby(x, y):
		variant = 2 + ((hsh >> 3) % 3)
	if variant < 0:
		return
	_blit_tile(img, "boulder_loose_%d" % variant, x, y, (hsh % 9) - 4, 0)


func _blit_tree(img: Image, x: int, y: int, chosen: Dictionary) -> void:
	if sim.terrain[y * sim.map_w + x] != SimConst.TILE_TREE:
		return
	var hsh = _vis_hash(x, y)
	# Off-map is not a tree, so a forest against the border stays an edge.
	var interior = _tree_at(x, y - 1) and _tree_at(x + 1, y) and _tree_at(x, y + 1) and _tree_at(x - 1, y)
	if interior:
		_blit_tile(img, "canopy_fill_%d" % ((hsh >> 3) % 4), x, y, (hsh % 11) - 5, 0)
		return
	var v = (hsh >> 2) % 8
	if v >= 5 and ((hsh >> 9) % 2) == 1:
		v = hsh % 5
	var left = int(chosen.get(Vector2i(x - 1, y), -1))
	var up = int(chosen.get(Vector2i(x, y - 1), -1))
	for _step in 8:
		if left != v and up != v:
			break
		v = (v + 1) % 8
	chosen[Vector2i(x, y)] = v
	var ox = ((hsh >> 7) % 17) - 8
	var oy = ((hsh >> 12) % 7) - 3
	_blit_tile(img, str(TREE_EDGE[v]), x, y, ox, oy)


func _vis_hash(x: int, y: int) -> int:
	var n = x * 374761393 + y * 668265263
	n = (n ^ (n >> 13)) * 1274126177
	return absi(n)


func _road_at(x: int, y: int) -> bool:
	if sim == null or x < 0 or y < 0 or x >= sim.map_w or y >= sim.map_h:
		return false
	if sim.road.is_empty():
		return false
	var i := y * sim.map_w + x
	if i >= sim.road.size():
		return false
	return sim.road[i] != 0


func _flare_bridge_approaches() -> void:
	# One tile of road on each bank, across the whole deck, so the path widens
	# into the bridge. Render only: sim.road and movement are left alone.
	var seen: Dictionary = {}
	for y in sim.map_h:
		for x in sim.map_w:
			if not _flag(_bridge_row, x, y):
				continue
			var key = Vector2i(x, y)
			if seen.has(key):
				continue
			var cells: Array = []
			_gather_bridge(x, y, seen, cells)
			if cells.is_empty():
				continue
			var min_x: int = int(cells[0].x)
			var max_x: int = min_x
			var min_y: int = int(cells[0].y)
			var max_y: int = min_y
			for c in cells:
				var p: Vector2i = c
				min_x = mini(min_x, p.x)
				max_x = maxi(max_x, p.x)
				min_y = mini(min_y, p.y)
				max_y = maxi(max_y, p.y)
			var travel_x: bool = _crossing_east_west(cells)
			if travel_x:
				for ty in range(min_y, max_y + 1):
					_mark_approach(min_x - 1, ty)
					_mark_approach(max_x + 1, ty)
			else:
				for tx in range(min_x, max_x + 1):
					_mark_approach(tx, min_y - 1)
					_mark_approach(tx, max_y + 1)


func _mark_approach(x: int, y: int) -> void:
	if x < 0 or y < 0 or x >= sim.map_w or y >= sim.map_h:
		return
	if sim.terrain[y * sim.map_w + x] != SimConst.TILE_GRASS:
		return
	if _flag(_bridge_row, x, y):
		return
	_road_row[y * sim.map_w + x] = 1


func _gather_bridge(x: int, y: int, seen: Dictionary, cells: Array) -> void:
	var stack: Array = [Vector2i(x, y)]
	while stack.size() > 0:
		var p: Vector2i = stack.pop_back()
		if seen.has(p):
			continue
		if not _flag(_bridge_row, p.x, p.y):
			continue
		seen[p] = true
		cells.append(p)
		stack.append(Vector2i(p.x + 1, p.y))
		stack.append(Vector2i(p.x - 1, p.y))
		stack.append(Vector2i(p.x, p.y + 1))
		stack.append(Vector2i(p.x, p.y - 1))


func _crossing_east_west(cells: Array) -> bool:
	if cells.is_empty():
		return true
	var p: Vector2i = cells[0]
	return _bridge_gap(p.x, p.y, 0, 1)


func _bridge_span_wide(x: int, y: int, side: String) -> bool:
	var bx = x
	var by = y
	if side == "n":
		by -= 1
	elif side == "s":
		by += 1
	elif side == "e":
		bx += 1
	elif side == "w":
		bx -= 1
	if side == "e" or side == "w":
		return _flag(_bridge_row, bx, by - 1) or _flag(_bridge_row, bx, by + 1)
	return _flag(_bridge_row, bx - 1, by) or _flag(_bridge_row, bx + 1, by)


func _paint_deck(img: Image, cells: Array) -> void:
	if cells.is_empty():
		return
	var min_x: int = int(cells[0].x)
	var max_x: int = min_x
	var min_y: int = int(cells[0].y)
	var max_y: int = min_y
	for c in cells:
		var p: Vector2i = c
		min_x = mini(min_x, p.x)
		max_x = maxi(max_x, p.x)
		min_y = mini(min_y, p.y)
		max_y = maxi(max_y, p.y)
	# Troops walk from bank to bank. A north-south channel means an east-west crossing.
	# Planks, rails, and posts are in 2x pixels: 18 px plank period with a 4 px
	# seam, 6 px rails, round posts of radius 7 centred 6 px in from each corner.
	# The approach cells no longer carry posts; these do.
	var travel_x: bool = _crossing_east_west(cells)
	var x0 = min_x * SimConst.TILE_PX
	var y0 = min_y * SimConst.TILE_PX
	var x1 = (max_x + 1) * SimConst.TILE_PX
	var y1 = (max_y + 1) * SimConst.TILE_PX
	var wood = _bridge_wood()
	var plank_img: Image = wood["image"]
	var rail: Color = wood["rail"]
	for py in range(y0, y1):
		for px in range(x0, x1):
			if px < 0 or py < 0 or px >= img.get_width() or py >= img.get_height():
				continue
			var across = (py - y0) if travel_x else (px - x0)
			var sample = plank_img.get_pixel(px % plank_img.get_width(), py % plank_img.get_height())
			var seam = 0.62 if across % 18 < 4 else 1.0
			img.set_pixel(px, py, Color(sample.r * seam, sample.g * seam, sample.b * seam, 1.0))
	var rail_px = 6
	if travel_x:
		_fill_bar(img, x0, y0, x1 - x0, rail_px, rail)
		_fill_bar(img, x0, y1 - rail_px, x1 - x0, rail_px, rail)
	else:
		_fill_bar(img, x0, y0, rail_px, y1 - y0, rail)
		_fill_bar(img, x1 - rail_px, y0, rail_px, y1 - y0, rail)
	var posts = [Vector2i(x0 + 6, y0 + 6), Vector2i(x1 - 6, y0 + 6), Vector2i(x0 + 6, y1 - 6), Vector2i(x1 - 6, y1 - 6)]
	for origin in posts:
		var o: Vector2i = origin
		_paint_post(img, o.x, o.y, rail)


## Graded bridge cell. Rail and the plank seam are 0.62 times that wood.
## Falls back to the old flat brown if the cell is missing.
func _bridge_wood() -> Dictionary:
	var fallback = Color(126.0 / 255.0, 80.0 / 255.0, 48.0 / 255.0)
	var blank = Image.create(64, 64, false, Image.FORMAT_RGBA8)
	blank.fill(fallback)
	var rect = sprites.terrain_rect("bridge")
	var sheet = sprites.terrain_sheet_image("bridge")
	if sheet == null or rect.size.x < 1.0:
		return {"image": blank, "rail": Color(fallback.r * 0.62, fallback.g * 0.62, fallback.b * 0.62)}
	var sw = int(rect.size.x)
	var sh = int(rect.size.y)
	var wood = Image.create(sw, sh, false, Image.FORMAT_RGBA8)
	wood.blit_rect(sheet, Rect2i(int(rect.position.x), int(rect.position.y), sw, sh), Vector2i.ZERO)
	var acc_r = 0.0
	var acc_g = 0.0
	var acc_b = 0.0
	var count = sw * sh
	for py in sh:
		for px in sw:
			var sample = wood.get_pixel(px, py)
			acc_r += sample.r
			acc_g += sample.g
			acc_b += sample.b
	if count < 1:
		count = 1
	var mean = Color(acc_r / float(count), acc_g / float(count), acc_b / float(count))
	return {"image": wood, "rail": Color(mean.r * 0.62, mean.g * 0.62, mean.b * 0.62)}


## Turned corner post. Lit from the top left, ink rim, soft shadow down-right.
## Radius 7 at 2x. The shadow darkens whatever is already on the deck.
func _paint_post(img: Image, cx: int, cy: int, rail: Color) -> void:
	var radius = 7.0
	var pad = 14
	for py in range(cy - pad, cy + pad + 1):
		for px in range(cx - pad, cx + pad + 1):
			if px < 0 or py < 0 or px >= img.get_width() or py >= img.get_height():
				continue
			var ds = sqrt(float(px - cx - 3) * float(px - cx - 3) + float(py - cy - 3) * float(py - cy - 3))
			var sh = clampf((radius + 1.5 - ds) / 2.0, 0.0, 1.0) * 0.5
			var base = img.get_pixel(px, py)
			base = Color(base.r * (1.0 - sh), base.g * (1.0 - sh), base.b * (1.0 - sh), base.a)
			var d = sqrt(float(px - cx) * float(px - cx) + float(py - cy) * float(py - cy))
			var inside = clampf(radius + 0.5 - d, 0.0, 1.0)
			var dl = sqrt(float(px - (cx - 2.5)) * float(px - (cx - 2.5)) + float(py - (cy - 2.5)) * float(py - (cy - 2.5))) / radius
			var shade = clampf(1.25 - 0.55 * dl, 0.55, 1.25)
			var col = Color(rail.r * 1.25 * shade, rail.g * 1.25 * shade, rail.b * 1.25 * shade)
			var rim = clampf((d - (radius - 1.6)) / 1.2, 0.0, 1.0)
			col = Color(col.r * (1.0 - rim) + rail.r * 0.28 * rim, col.g * (1.0 - rim) + rail.g * 0.28 * rim, col.b * (1.0 - rim) + rail.b * 0.28 * rim)
			var cap_d = sqrt(pow((float(px - (cx - 2)) / 3.2), 2.0) + pow((float(py - (cy - 2.2)) / 2.2), 2.0))
			var cap = clampf(1.0 - cap_d, 0.0, 1.0) * 0.35
			col = Color(col.r + cap * rail.r, col.g + cap * rail.g, col.b + cap * rail.b)
			img.set_pixel(px, py, Color(base.r * (1.0 - inside) + clampf(col.r, 0.0, 1.0) * inside, base.g * (1.0 - inside) + clampf(col.g, 0.0, 1.0) * inside, base.b * (1.0 - inside) + clampf(col.b, 0.0, 1.0) * inside, base.a))


func _fill_bar(img: Image, x: int, y: int, w: int, h: int, col: Color) -> void:
	for py in range(y, y + h):
		for px in range(x, x + w):
			if px < 0 or py < 0 or px >= img.get_width() or py >= img.get_height():
				continue
			img.set_pixel(px, py, col)


func _draw_water_shimmer() -> void:
	if sim == null:
		return
	var shift = int(Time.get_ticks_msec() / 160) % 32
	var tick = int(Time.get_ticks_msec() / 160)
	var col = Color(0.78, 0.92, 0.96, 0.38)
	var bounds = _visible_tile_bounds()
	for y in range(bounds.position.y, bounds.position.y + bounds.size.y):
		for x in range(bounds.position.x, bounds.position.x + bounds.size.x):
			var streak = shimmer_rect(x, y, shift, tick)
			if streak.size.x < 1.0:
				continue
			var s = float(SimConst.VISUAL_SCALE)
			_pen.draw_rect(Rect2(streak.position * s, streak.size * s), col)


func _visible_tile_bounds() -> Rect2i:
	if sim == null:
		return Rect2i()
	var cam: Camera2D = null
	if session != null and session.get("camera") != null:
		cam = session.camera
	if cam == null:
		return Rect2i(0, 0, sim.map_w, sim.map_h)
	var vp = get_viewport_rect().size
	var zoom = maxf(cam.zoom.x, 0.001)
	var half = vp / (2.0 * zoom)
	var left = cam.position.x - half.x
	var top = cam.position.y - half.y
	var x0 = clampi(int(floor(left / float(SimConst.TILE_PX))) - 1, 0, sim.map_w)
	var y0 = clampi(int(floor(top / float(SimConst.TILE_PX))) - 1, 0, sim.map_h)
	var x1 = clampi(int(ceil((left + half.x * 2.0) / float(SimConst.TILE_PX))) + 1, 0, sim.map_w)
	var y1 = clampi(int(ceil((top + half.y * 2.0) / float(SimConst.TILE_PX))) + 1, 0, sim.map_h)
	return Rect2i(x0, y0, maxi(0, x1 - x0), maxi(0, y1 - y0))


## One shimmer streak for this water tile, or an empty rect. Interior water
## (shore mask 255) may use the whole tile. Any other water tile is clipped to
## the inner 18x18 so the streak stays off the sand.
func shimmer_rect(x: int, y: int, shift: int, tick: int) -> Rect2:
	if sim == null:
		return Rect2()
	if x < 0 or y < 0 or x >= sim.map_w or y >= sim.map_h:
		return Rect2()
	if sim.terrain[y * sim.map_w + x] != SimConst.TILE_WATER:
		return Rect2()
	if (x + y + tick) % 5 != 0:
		return Rect2()
	var px = x * SimConst.ART_PX + (x * 5 + shift) % 22
	var py = y * SimConst.ART_PX + (y * 3 + shift / 2) % 22
	var streak = Rect2(px, py, 10, 2)
	var mask = -1
	if _shore_mask.size() == sim.map_w * sim.map_h:
		mask = _shore_mask[y * sim.map_w + x]
	if mask == 255:
		return streak
	var inset = (SimConst.ART_PX - 18) / 2
	var inner = Rect2(x * SimConst.ART_PX + inset, y * SimConst.ART_PX + inset, 18, 18)
	streak = streak.intersection(inner)
	if streak.size.x < 1.0 or streak.size.y < 1.0:
		return Rect2()
	return streak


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


func _blit_tile(dest: Image, tile_name: String, tx: int, ty: int, nudge_x: int = 0, nudge_y: int = 0) -> void:
	var rect = sprites.terrain_rect(tile_name)
	if rect.size.x < 1.0:
		return
	var sw = int(rect.size.x)
	var sh = int(rect.size.y)
	var tpx = SimConst.TILE_PX
	var dx = tx * tpx + nudge_x
	var dy = ty * tpx + nudge_y
	if sprites.terrain_anchor(tile_name) == "bottom" and sprites.terrain_has_pivot(tile_name):
		# Pivot is the ground contact, in source pixels. The extra 2 px
		# tucks that contact just above the tile bottom, matching the
		# 2x proof. Trees whose pivot sits 2 px above the sprite bottom
		# land on the tile edge.
		var pivot = sprites.terrain_pivot(tile_name)
		dx = tx * tpx + tpx / 2 - int(pivot.x) + nudge_x
		dy = (ty + 1) * tpx - int(pivot.y) + nudge_y - 2
	else:
		if sw != tpx:
			dx += int((float(tpx) - float(sw)) / 2.0)
		if sprites.terrain_anchor(tile_name) == "bottom":
			dy = (ty + 1) * tpx - sh + nudge_y
	_blend_piece(dest, tile_name, int(rect.position.x), int(rect.position.y), sw, sh, dx, dy)


func _blit_top_left(dest: Image, tile_name: String, dx: int, dy: int) -> void:
	var rect = sprites.terrain_rect(tile_name)
	if rect.size.x < 1.0:
		return
	_blend_piece(dest, tile_name, int(rect.position.x), int(rect.position.y), int(rect.size.x), int(rect.size.y), dx, dy)


func _blend_piece(dest: Image, tile_name: String, sx: int, sy: int, sw: int, sh: int, dx: int, dy: int) -> void:
	var sheet = sprites.terrain_sheet_image(tile_name)
	if sheet == null:
		return
	_blend_sheet_rect(dest, sheet, sx, sy, sw, sh, dx, dy)


func _blend_sheet_rect(dest: Image, sheet: Image, sx: int, sy: int, sw: int, sh: int, dx: int, dy: int) -> void:
	if sheet == null:
		return
	# Clip to the map image. Fillets, decals, and nudged trees hang off the edge.
	if dx < 0:
		sx -= dx
		sw += dx
		dx = 0
	if dy < 0:
		sy -= dy
		sh += dy
		dy = 0
	if dx + sw > dest.get_width():
		sw = dest.get_width() - dx
	if dy + sh > dest.get_height():
		sh = dest.get_height() - dy
	if sw < 1 or sh < 1:
		return
	if sx < 0 or sy < 0 or sx + sw > sheet.get_width() or sy + sh > sheet.get_height():
		return
	dest.blend_rect(sheet, Rect2i(sx, sy, sw, sh), Vector2i(dx, dy))


func _flag(row: PackedByteArray, x: int, y: int) -> bool:
	if x < 0 or y < 0 or x >= sim.map_w or y >= sim.map_h:
		return false
	return row[y * sim.map_w + x] != 0


func _roadish(x: int, y: int) -> bool:
	return _flag(_road_row, x, y) or _flag(_bridge_row, x, y)


func _bridge_side(x: int, y: int) -> String:
	if _flag(_bridge_row, x, y - 1):
		return "n"
	if _flag(_bridge_row, x + 1, y):
		return "e"
	if _flag(_bridge_row, x, y + 1):
		return "s"
	if _flag(_bridge_row, x - 1, y):
		return "w"
	return ""


func _tree_at(x: int, y: int) -> bool:
	if x < 0 or y < 0 or x >= sim.map_w or y >= sim.map_h:
		return false
	return sim.terrain[y * sim.map_w + x] == SimConst.TILE_TREE


func _rock_nearby(x: int, y: int) -> bool:
	for dy in range(-1, 2):
		for dx in range(-1, 2):
			if dx == 0 and dy == 0:
				continue
			var nx = x + dx
			var ny = y + dy
			if nx < 0 or ny < 0 or nx >= sim.map_w or ny >= sim.map_h:
				continue
			if sim.terrain[ny * sim.map_w + nx] == SimConst.TILE_ROCK:
				return true
	return false


func _touches_water(x: int, y: int) -> bool:
	for dy in range(-1, 2):
		for dx in range(-1, 2):
			if dx == 0 and dy == 0:
				continue
			if _water(x + dx, y + dy):
				return true
	return false


## 8-bit blob mask. A diagonal bit is set only when both adjacent cardinals are.
## Tiles outside the map count as the same material.
func _autoblock_mask(x: int, y: int, kind: String) -> int:
	var n = _neighbor_same(x, y - 1, kind)
	var e = _neighbor_same(x + 1, y, kind)
	var s = _neighbor_same(x, y + 1, kind)
	var w = _neighbor_same(x - 1, y, kind)
	var mask = 0
	if n:
		mask |= 1
	if e:
		mask |= 2
	if s:
		mask |= 4
	if w:
		mask |= 8
	if n and e and _neighbor_same(x + 1, y - 1, kind):
		mask |= 16
	if e and s and _neighbor_same(x + 1, y + 1, kind):
		mask |= 32
	if s and w and _neighbor_same(x - 1, y + 1, kind):
		mask |= 64
	if w and n and _neighbor_same(x - 1, y - 1, kind):
		mask |= 128
	return mask


func _neighbor_same(x: int, y: int, kind: String) -> bool:
	if x < 0 or y < 0 or x >= sim.map_w or y >= sim.map_h:
		return true
	var tile: int = sim.terrain[y * sim.map_w + x]
	if kind == "rock":
		return tile == SimConst.TILE_ROCK
	if kind == "road":
		return _flag(_road_row, x, y) or _flag(_bridge_row, x, y)
	return tile == SimConst.TILE_WATER or _flag(_bridge_row, x, y)


func _draw() -> void:
	# Ground, fog, actors, and the overlay are child canvas items.
	pass


func _paint_ground(canvas: CanvasItem) -> void:
	_bind(canvas)
	if terrain_tex != null:
		var dest = Rect2(Vector2.ZERO, Vector2(sim.map_w * SimConst.TILE_PX, sim.map_h * SimConst.TILE_PX))
		_pen.draw_texture_rect(terrain_tex, dest, false)
	_draw_water_shimmer()


func _paint_fog(canvas: CanvasItem) -> void:
	_bind(canvas)
	_draw_fog()


func _paint_overlay(canvas: CanvasItem) -> void:
	_bind(canvas)
	_draw_motes("dust", 1.0, "dust")
	_draw_motes("dust", 1.0, "smoke")
	for fx in _fx:
		_draw_fx(fx)
	_draw_paths()
	_draw_pops()


func _paint_ghost(canvas: CanvasItem) -> void:
	_bind(canvas)
	_draw_ghost()


func _paint_actor(canvas: CanvasItem, entity_id: int) -> void:
	_bind(canvas)
	var e = sim.entity_by_id(entity_id) if sim != null else null
	if e == null or not e.alive:
		return
	if e.kind == SimEntity.Kind.RESOURCE:
		_draw_resource(e)
	elif e.kind == SimEntity.Kind.PROJECTILE:
		_draw_projectile(e)
	elif e.kind == SimEntity.Kind.BUILDING:
		_draw_building(e)
	else:
		_draw_unit(e)


func _paint_glow(canvas: CanvasItem, entity_id: int) -> void:
	_bind(canvas)
	var e = sim.entity_by_id(entity_id) if sim != null else null
	if e != null and e.alive and e.kind == SimEntity.Kind.PROJECTILE and _wizard_shot(e):
		_draw_fireball_glow(e)
		return
	if e == null or not e.alive or e.kind != SimEntity.Kind.BUILDING:
		return
	if not e.complete:
		return
	var spec = sprites.building_spec(e.type_id)
	if spec.is_empty():
		return
	var anim = _building_anim(e, spec)
	if anim != "damaged":
		return
	var frame = _building_frame(e, spec, anim)
	var placed = _placed_building(e, spec, anim)
	_draw_fire_glow(e, spec, placed, frame)


func _paint_chrome(canvas: CanvasItem, entity_id: int) -> void:
	_bind(canvas)
	var e = sim.entity_by_id(entity_id) if sim != null else null
	if e == null or not e.alive:
		return
	var selected = session != null and session.selected.has(e.id)
	if e.kind == SimEntity.Kind.BUILDING:
		_draw_building_chrome(e, selected)
	elif e.kind == SimEntity.Kind.UNIT:
		_draw_unit_chrome(e, selected)


## Footprint centre in screen pixels. Same key the old painter's sort used,
## so a unit south of a building draws in front of it and a unit north of it
## draws behind, including under a tall spire.
func _sort_y(e: SimEntity) -> float:
	if e.kind == SimEntity.Kind.BUILDING:
		return _building_draw_xy(e).y
	return float(e.y) / float(SimConst.FP) * float(SimConst.TILE_PX)


func _building_draw_xy(e: SimEntity) -> Vector2:
	var t = 0.0
	if session != null:
		t = clampf(session.alpha, 0.0, 1.0)
	var x = lerpf(float(e.prev_x), float(e.x), t)
	var y = lerpf(float(e.prev_y), float(e.y), t)
	return Vector2(x / float(SimConst.FP) * SimConst.TILE_PX, y / float(SimConst.FP) * SimConst.TILE_PX)


func _building_draw_tile(e: SimEntity) -> Vector2:
	var center = _building_draw_xy(e)
	return Vector2(center.x / float(SimConst.TILE_PX) - float(e.fw) * 0.5, center.y / float(SimConst.TILE_PX) - float(e.fh) * 0.5)


func _sync_actors() -> void:
	if _actor_root == null:
		return
	if _actors_sim != sim:
		for id in _actors.keys():
			var old: Node = _actors[id]
			if is_instance_valid(old):
				old.queue_free()
		_actors.clear()
		_actors_sim = sim
	var live := {}
	for e in sim.entities:
		if not e.alive:
			continue
		if e.kind == SimEntity.Kind.UNIT and e.in_tunnel:
			continue
		# Timber nodes are simulation records only. The trees are baked into
		# the ground image, and _draw_resource returns immediately for them.
		if e.kind == SimEntity.Kind.RESOURCE and e.resource_type == SimConst.RES_TIMBER:
			continue
		live[e.id] = true
		var node: ActorNode = _actors.get(e.id)
		if node == null:
			node = ActorNode.new()
			node.view = self
			node.entity_id = e.id
			node.name = "Actor%d" % e.id
			_actor_root.add_child(node)
			_actors[e.id] = node
		var show = _visible_to_local(e)
		node.visible = show
		node.position = Vector2(0, _sort_y(e))
		if not show:
			continue
		var filt = CanvasItem.TEXTURE_FILTER_NEAREST
		if e.kind == SimEntity.Kind.BUILDING:
			var spec = sprites.building_spec(e.type_id)
			filt = _filter_for_scale(sprites.render_scale_of(spec))
		elif e.kind == SimEntity.Kind.UNIT:
			var spec = sprites.unit_spec(e.type_id)
			filt = _filter_for_scale(sprites.render_scale_of(spec))
		node.texture_filter = filt
		# Shots sit above the y-sort so an arc over a tall hall is not buried in the roof.
		node.z_index = 8 if e.kind == SimEntity.Kind.PROJECTILE else 0
		if node.glow != null:
			node.glow.texture_filter = filt
		node.queue_redraw()
		if node.glow != null:
			node.glow.queue_redraw()
		if node.chrome != null:
			node.chrome.queue_redraw()
	var drop: Array = []
	for id in _actors.keys():
		if not live.has(id):
			drop.append(id)
	for id in drop:
		var gone: Node = _actors[id]
		if is_instance_valid(gone):
			gone.queue_free()
		_actors.erase(id)


func _sync_ghost_filter() -> void:
	if _ghost_layer == null:
		return
	var filt = CanvasItem.TEXTURE_FILTER_NEAREST
	if session != null and session.arming == "build" and sprites != null:
		var spec = sprites.building_spec(str(session.build_type))
		filt = _filter_for_scale(sprites.render_scale_of(spec))
	_ghost_layer.texture_filter = filt


## Integer scales are 1:1 or a nearest pixel-double. Fractional scales resample.
func _filter_for_scale(scale: float) -> CanvasItem.TextureFilter:
	if absf(scale - roundf(scale)) > 0.001:
		return CanvasItem.TEXTURE_FILTER_LINEAR
	return CanvasItem.TEXTURE_FILTER_NEAREST


func _bind(canvas: CanvasItem) -> void:
	_pen = canvas
	_org = _origin_of(canvas)


func _origin_of(canvas: CanvasItem) -> Vector2:
	var node := canvas as Node2D
	if node == null or _actor_root == null:
		return Vector2.ZERO
	if node.get_parent() == _actor_root:
		return node.position
	var parent := node.get_parent() as Node2D
	if parent != null and parent.get_parent() == _actor_root:
		return parent.position
	return Vector2.ZERO


func _p(world: Vector2) -> Vector2:
	return world - _org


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
	var s = sprites.terrain_world_scale()
	_pen.draw_texture_rect_region(tex, Rect2(_p(foot - pivot * s), rect.size * s), rect)


func _building_anim(e: SimEntity, spec: Dictionary) -> String:
	if not e.complete and e.build_time > 0:
		return "construct"
	if e.hp * 100 < e.hp_max * 75:
		return "damaged"
	return "idle"


func _building_frame(e: SimEntity, spec: Dictionary, anim: String) -> int:
	if anim == "construct":
		# Four even stages when the sheet has four frames: progress/build_time * 4.
		var count = sprites.frame_count(spec, anim)
		var ratio = float(e.progress) / float(maxi(1, e.build_time))
		return mini(count - 1, int(ratio * float(count)))
	if anim == "damaged":
		var info: Dictionary = spec.get("animations", {}).get("damaged", {})
		if info.has("hp_below_pct") or int(info.get("fps", 6)) == 0:
			var count = sprites.frame_count(spec, anim)
			return mini(count - 1, _damage_band(e))
		var fps = maxi(1, sprites.anim_fps(spec, anim))
		return int(Time.get_ticks_msec() / 1000.0 * float(fps)) % sprites.frame_count(spec, anim)
	return 0


## 0 light, 1 medium, 2 heavy. Integer compares, so 75% is still healthy.
func _damage_band(e: SimEntity) -> int:
	if e.hp * 100 < e.hp_max * 25:
		return 2
	if e.hp * 100 < e.hp_max * 50:
		return 1
	return 0


## First opaque row of this frame, in source pixels. Cached per building, anim, and frame
## so a short construction stage does not plant the bar on a later roof.
func _frame_art_top(spec: Dictionary, anim: String, frame: int = 0) -> float:
	var key = "%s|%s|%d" % [str(spec.get("id", "")), anim, frame]
	if _art_top.has(key):
		return float(_art_top[key])
	var found = 0
	var tex = sprites.sheet_texture(spec, anim, Color.WHITE)
	if tex != null:
		var img = tex.get_image()
		var region = sprites.frame_region(spec, anim, 0, frame)
		var x0 = int(region.position.x)
		var y0 = int(region.position.y)
		var w = int(region.size.x)
		var h = int(region.size.y)
		for yy in h:
			var opaque = false
			for xx in w:
				if img.get_pixel(x0 + xx, y0 + yy).a > 0.08:
					opaque = true
					break
			if opaque:
				found = yy
				break
	_art_top[key] = found
	return float(found)


## Pivot is in source pixels. render_scale maps those onto world pixels.
## Painted sheets use 1.0, so the 2x file is not resampled.
func _placed_building(e: SimEntity, spec: Dictionary, anim: String) -> Dictionary:
	var scale = sprites.render_scale_of(spec)
	var size = sprites.frame_size_of(spec, anim) * scale
	var pivot = sprites.pivot_of(spec, anim) * scale
	var origin = _building_draw_tile(e)
	var foot = Vector2((origin.x + float(e.fw) * 0.5) * SimConst.TILE_PX, (origin.y + float(e.fh)) * SimConst.TILE_PX)
	return {"scale": scale, "size": size, "pivot": pivot, "foot": foot, "top": foot - pivot}


func _draw_building(e: SimEntity) -> void:
	var spec = sprites.building_spec(e.type_id)
	if spec.is_empty():
		return
	var anim = _building_anim(e, spec)
	var frame = _building_frame(e, spec, anim)
	var tex = sprites.sheet_texture(spec, anim, _owner_color(e.owner))
	if tex == null:
		return
	var placed = _placed_building(e, spec, anim)
	var region = sprites.frame_region(spec, anim, 0, frame)
	var top: Vector2 = placed["top"]
	var size: Vector2 = placed["size"]
	_pen.draw_texture_rect_region(tex, Rect2(_p(top), size), region)
	if anim == "damaged" and e.alive and e.complete:
		var host = "b%d" % e.id
		_draw_motes(host, 1.0, "smoke")
		_draw_flames(e, spec, placed, frame)
		_draw_motes(host, 1.0, "ember")
	if _team_channel(spec) == "none" and _show_building_flag(spec, anim, frame):
		var pole = _building_flag_pole(e)
		var planted = _building_flag_spot(e, spec, anim, placed, frame)
		if spec.has("flag_mount"):
			# Mounts are authored in source pixels. Scale the pole with the
			# sheet, and keep it at least 26 px with the ink outline.
			pole = maxf(26.0, pole * float(placed["scale"]))
			# Pole base sits on the spire tip.
			_draw_team_flag(planted - Vector2(0, pole), _marker_color(e.owner), pole)
		else:
			# Cloth sits just above the roof. The pole foot stays on the paint.
			_draw_team_flag(planted - Vector2(0, pole * 0.42), _marker_color(e.owner), pole)


func _draw_building_chrome(e: SimEntity, selected: bool) -> void:
	var spec = sprites.building_spec(e.type_id)
	if spec.is_empty():
		return
	var anim = _building_anim(e, spec)
	var frame = _building_frame(e, spec, anim)
	var placed = _placed_building(e, spec, anim)
	var foot: Vector2 = placed["foot"]
	var top: Vector2 = placed["top"]
	var s = float(SimConst.VISUAL_SCALE)
	# Painted canvases keep empty sky above the roof. Sit the bar on the
	# first opaque row of this frame, not on that padding.
	var bar_y = top.y + _frame_art_top(spec, anim, frame) * float(placed["scale"]) - 6.0 * s
	if selected:
		var origin = _building_draw_tile(e)
		var box = Rect2(origin.x * SimConst.TILE_PX, origin.y * SimConst.TILE_PX, e.fw * SimConst.TILE_PX, e.fh * SimConst.TILE_PX)
		_pen.draw_rect(Rect2(_p(box.position), box.size), Color("f0d56a"), false, 2.0 * s)
	_draw_bar(foot.x - 16.0 * s, bar_y, 32.0 * s, e.hp, e.hp_max)
	if e.upgrade_to != "" and e.upgrade_time > 0:
		var ratio = clampf(float(e.upgrade_progress) / float(maxi(1, e.upgrade_time)), 0.0, 1.0)
		var bx = foot.x - 16.0 * s
		var by = bar_y - 8.0 * s
		_pen.draw_rect(Rect2(_p(Vector2(bx, by)), Vector2(32.0 * s, 5.0 * s)), Color(0, 0, 0, 0.75))
		_pen.draw_rect(Rect2(_p(Vector2(bx + s, by + s)), Vector2(30.0 * s * ratio, 3.0 * s)), Color("f0c14a"))


const DAMAGE_STATES := ["light", "medium", "heavy"]
const FLAME_SIZES := ["S", "M", "L"]


func _show_building_flag(spec: Dictionary, anim: String, frame: int) -> bool:
	# Human and Orc walls still use the team mask, so they never plant a flag.
	# Painted wall and fence tiles set the channel to none; skip the flag so a
	# long Scrap Fence, Junk Wall, Thorn Hedge, Heartwood Wall, Stone Fence,
	# or Deep Wall does not sprout one pennant per tile.
	var role = str(spec.get("role", ""))
	if role == "palisade" or role == "stone_wall":
		return false
	if anim != "construct":
		return true
	var info: Dictionary = spec.get("animations", {}).get("construct", {})
	return frame >= int(info.get("flag_from_frame", 0))


func _fire_library() -> Dictionary:
	if _fire_lib_loaded:
		return _fire_lib
	_fire_lib_loaded = true
	var path = "res://data/art/fx/building_fire.json"
	if FileAccess.file_exists(path):
		var parsed = JSON.parse_string(FileAccess.get_file_as_string(path))
		if typeof(parsed) == TYPE_DICTIONARY:
			_fire_lib = parsed
	return _fire_lib


func _damage_state_name(band: int) -> String:
	var i = clampi(band, 0, DAMAGE_STATES.size() - 1)
	return DAMAGE_STATES[i]


## size_step -1 draws L as M and M as S. S stays S.
func _flame_size_name(raw: String, step: int) -> String:
	var i = FLAME_SIZES.find(raw)
	if i < 0:
		i = 0
	return FLAME_SIZES[clampi(i + step, 0, FLAME_SIZES.size() - 1)]


func _anchor_points(spec: Dictionary, state: String, key: String) -> Array:
	var anchors: Dictionary = spec.get("fx_anchors", {})
	var listed: Array = anchors.get(key, [])
	var active: Dictionary = anchors.get("active", {}).get(state, {})
	var field = "fires" if key == "fires" else "vents"
	var n = mini(int(active.get(field, 0)), listed.size())
	if n <= 0:
		return []
	return listed.slice(0, n)


func _flame_layer(size_name: String) -> Dictionary:
	var flames: Dictionary = _fire_library().get("flames", {})
	var layer: Dictionary = flames.get(size_name, flames.get("S", {}))
	return layer


func _anchor_world(top: Vector2, scale: float, pt: Array) -> Vector2:
	return top + Vector2(float(pt[0]), float(pt[1])) * scale


func _draw_flames(e: SimEntity, spec: Dictionary, placed: Dictionary, frame: int) -> void:
	var state = _damage_state_name(_damage_band(e))
	var active: Dictionary = spec.get("fx_anchors", {}).get("active", {}).get(state, {})
	var step = int(active.get("size_step", 0))
	var fires = _anchor_points(spec, state, "fires")
	var scale = float(placed["scale"])
	var top: Vector2 = placed["top"]
	var time_sec = Time.get_ticks_msec() / 1000.0
	for k in fires.size():
		var pt: Array = fires[k]
		var size_name = _flame_size_name(str(pt[2]) if pt.size() > 2 else "S", step)
		var layer = _flame_layer(size_name)
		if layer.is_empty():
			continue
		var tex = sprites.fx_texture(layer)
		if tex == null:
			continue
		var fps = maxi(1, int(layer.get("fps", 12)))
		var tick = int(time_sec * float(fps)) + k * 3 + e.id
		var order: Array = layer.get("order", [])
		var cell = 0
		if not order.is_empty():
			cell = int(order[posmod(tick, order.size())])
		else:
			cell = posmod(tick, maxi(1, int(layer.get("frames", 1))))
		var src = layer.get("frame_size", [32, 32])
		var pivot = layer.get("pivot", [float(src[0]) * 0.5, float(src[1])])
		var size = Vector2(float(src[0]), float(src[1])) * scale
		var base = _anchor_world(top, scale, pt)
		var origin = base - Vector2(float(pivot[0]), float(pivot[1])) * scale
		_pen.draw_texture_rect_region(tex, Rect2(_p(origin), size), sprites.fx_region(layer, cell))


func _draw_fire_glow(e: SimEntity, spec: Dictionary, placed: Dictionary, _frame: int) -> void:
	var lib = _fire_library()
	var glow: Dictionary = lib.get("glow", {})
	var tex = sprites.fx_texture(glow)
	if tex == null:
		return
	var state = _damage_state_name(_damage_band(e))
	var active: Dictionary = spec.get("fx_anchors", {}).get("active", {}).get(state, {})
	var step = int(active.get("size_step", 0))
	var fires = _anchor_points(spec, state, "fires")
	var radii: Dictionary = glow.get("radius_px", {})
	var intensity = float(glow.get("intensity", 0.4))
	var scale = float(placed["scale"])
	var top: Vector2 = placed["top"]
	var t = Time.get_ticks_msec() / 1000.0
	for k in fires.size():
		var pt: Array = fires[k]
		var size_name = _flame_size_name(str(pt[2]) if pt.size() > 2 else "S", step)
		var radius = float(radii.get(size_name, 45)) * scale
		var flick = 0.8 + 0.2 * sin(t * 14.0 + float(k) * 1.7) + 0.1 * sin(t * 23.0 + float(k))
		var base = _anchor_world(top, scale, pt)
		var dest = Rect2(_p(base) - Vector2(radius, radius), Vector2(radius * 2.0, radius * 2.0))
		_pen.draw_texture_rect(tex, dest, false, Color(1, 1, 1, intensity * flick))


func _smoke_bulk(fw: int, fh: int) -> float:
	var n = maxi(fw, fh)
	if n <= 1:
		return 0.55
	if n == 2:
		return 0.7
	if n == 3:
		return 0.85
	return 1.0


func _spawn_mote(host: String, kind: String, at: Vector2, life: float, alpha_mul: float, bulk: float) -> void:
	if _motes.size() > 2000:
		return
	var lib = _fire_library()
	var mote := {
		"host": host,
		"kind": kind,
		"x": at.x,
		"y": at.y,
		"age": 0.0,
		"life": life,
		"alpha_mul": alpha_mul,
		"seed": _art_rng.randf() * TAU,
		"rot": 0.0,
		"tex_i": 0,
		"w": 8.0,
		"h": 8.0,
		"grow": 1.0,
		"vx": 0.0,
		"vy": 0.0,
	}
	if kind == "ember":
		var spec: Dictionary = lib.get("particles", {}).get("embers", {})
		var size = spec.get("size_px", [7, 13])
		var rise = spec.get("rise_px_s", [40, 90])
		var spread = spec.get("spread_px", [-30, 45])
		var px = _art_rng.randf_range(float(size[0]), float(size[1]))
		mote["w"] = px
		mote["h"] = px
		mote["grow"] = 1.0
		mote["vx"] = _art_rng.randf_range(float(spread[0]), float(spread[1]))
		mote["vy"] = -_art_rng.randf_range(float(rise[0]), float(rise[1]))
		mote["tex_i"] = _art_rng.randi_range(0, 15)
		mote["rot"] = _art_rng.randf_range(-0.4, 0.4)
	else:
		var spec: Dictionary = lib.get("particles", {}).get("smoke", {})
		var size = spec.get("scale_px", [8, 40])
		var wind = spec.get("wind_px_s", [12, 0])
		var rot = spec.get("rotation_deg", [-25, 25])
		mote["w"] = float(size[0]) * bulk
		mote["h"] = float(size[0]) * bulk * (88.0 / 96.0)
		mote["grow"] = float(size[1]) / maxf(1.0, float(size[0]))
		mote["vx"] = float(wind[0])
		mote["vy"] = -float(spec.get("rise_px_s", 40))
		mote["tex_i"] = _art_rng.randi_range(0, 4)
		mote["rot"] = deg_to_rad(_art_rng.randf_range(float(rot[0]), float(rot[1])))
	_motes.append(mote)


func _emit_count(key: String, rate: float, delta: float) -> int:
	var acc = float(_emit_acc.get(key, 0.0)) + rate * delta
	var n = int(acc)
	_emit_acc[key] = acc - float(n)
	return mini(n, 6)


func _emit_anchors(host: String, spec: Dictionary, state: String, top: Vector2, scale: float, fw: int, fh: int, delta: float, rate: float, life: float, alpha_mul: float, with_embers: bool) -> void:
	var bulk = _smoke_bulk(fw, fh)
	var vents = _anchor_points(spec, state, "smoke_vents")
	for i in vents.size():
		var n = _emit_count("%s|s%d" % [host, i], rate, delta)
		var at = _anchor_world(top, scale, vents[i])
		for _j in n:
			_spawn_mote(host, "smoke", at, life, alpha_mul, bulk)
	if not with_embers:
		return
	var ember_rate = float(_fire_library().get("particles", {}).get("embers", {}).get("rate_per_fire", 4))
	var ember_life = float(_fire_library().get("particles", {}).get("embers", {}).get("lifetime_s", 1.5))
	var fires = _anchor_points(spec, state, "fires")
	for i in fires.size():
		var n = _emit_count("%s|e%d" % [host, i], ember_rate, delta)
		var at = _anchor_world(top, scale, fires[i])
		for _j in n:
			_spawn_mote(host, "ember", at, ember_life, 1.0, 1.0)


func _step_motes(delta: float) -> void:
	if sim == null or sprites == null:
		return
	var dt = clampf(delta, 0.0, 0.05)
	_track_construction_dust(dt)
	var smoke = _fire_library().get("particles", {}).get("smoke", {})
	var full_rate = float(smoke.get("rate_per_vent", 5.5))
	var full_life = float(smoke.get("lifetime_s", 3.2))
	for e in sim.entities:
		if e.kind != SimEntity.Kind.BUILDING or not e.alive or not e.complete:
			continue
		var spec = sprites.building_spec(e.type_id)
		if spec.is_empty() or not spec.has("fx_anchors"):
			continue
		if _building_anim(e, spec) != "damaged":
			continue
		var state = _damage_state_name(_damage_band(e))
		var placed = _placed_building(e, spec, "damaged")
		var light = state == "light"
		var rate = 3.6 if light else full_rate
		var life = 2.8 if light else full_life
		var alpha_mul = 0.85 if light else 1.0
		_emit_anchors("b%d" % e.id, spec, state, placed["top"], float(placed["scale"]), e.fw, e.fh, dt, rate, life, alpha_mul, not light)
	for fx in _fx:
		if str(fx.get("kind", "")) != "rubble":
			continue
		var spec = sprites.building_spec(str(fx.get("type_id", "")))
		if spec.is_empty() or not spec.has("fx_anchors"):
			continue
		var placed = _placed_snap(fx, spec, "rubble")
		if placed.is_empty():
			continue
		# One or two light vents on the ruin, fading with it.
		var host = "r%d" % int(fx.get("uid", 0))
		var vents: Array = spec.get("fx_anchors", {}).get("smoke_vents", [])
		var keep = mini(2, vents.size())
		if keep <= 0:
			continue
		var trimmed := spec.duplicate(true)
		var anchors: Dictionary = trimmed["fx_anchors"]
		var active: Dictionary = anchors.get("active", {})
		var light: Dictionary = active.get("light", {}).duplicate(true)
		light["vents"] = keep
		light["fires"] = 0
		active["light"] = light
		anchors["active"] = active
		trimmed["fx_anchors"] = anchors
		_emit_anchors(host, trimmed, "light", placed["top"], float(placed["scale"]), int(fx.get("fw", 1)), int(fx.get("fh", 1)), dt, 3.6, 2.8, 0.85, false)
	var kept: Array = []
	for mote in _motes:
		var age = float(mote["age"]) + dt
		if age >= float(mote["life"]):
			continue
		if not _mote_host_live(str(mote["host"])):
			continue
		mote["age"] = age
		mote["x"] = float(mote["x"]) + float(mote["vx"]) * dt
		mote["y"] = float(mote["y"]) + float(mote["vy"]) * dt
		kept.append(mote)
	_motes = kept


func _mote_host_live(host: String) -> bool:
	if host == "dust":
		return true
	if host.begins_with("r"):
		var uid = int(host.substr(1))
		for fx in _fx:
			if str(fx.get("kind", "")) == "rubble" and int(fx.get("uid", -1)) == uid:
				return true
		return false
	if host.begins_with("b") and sim != null:
		var ent = sim.entity_by_id(int(host.substr(1)))
		return ent != null and ent.alive
	return false


func _draw_motes(host: String, extra_alpha: float, kind: String) -> void:
	if _pen == null or extra_alpha <= 0.01:
		return
	var lib = _fire_library()
	var wobble = float(lib.get("particles", {}).get("smoke", {}).get("wobble_px", 7))
	for mote in _motes:
		if str(mote["host"]) != host or str(mote["kind"]) != kind:
			continue
		var t = clampf(float(mote["age"]) / maxf(0.001, float(mote["life"])), 0.0, 1.0)
		var fade_in = clampf(t / 0.1, 0.0, 1.0)
		var fade_out = pow(1.0 - t, 1.15 if kind == "dust" else 1.3)
		var alpha = fade_in * fade_out * float(mote["alpha_mul"]) * extra_alpha
		if kind == "ember":
			alpha *= 0.65 + 0.35 * absf(sin(float(mote["age"]) * TAU * 5.0 + float(mote["seed"])))
		if alpha <= 0.02:
			continue
		var grow = 1.0
		if kind == "smoke" or kind == "dust":
			grow = lerpf(1.0, float(mote["grow"]), t)
		var w = float(mote["w"]) * grow
		var h = float(mote["h"]) * grow
		var wob = 0.0
		if kind == "smoke":
			wob = sin(float(mote["age"]) * 2.4 + float(mote["seed"])) * wobble
		elif kind == "dust":
			wob = sin(float(mote["age"]) * 1.5 + float(mote["seed"])) * 2.5
		var local = _p(Vector2(float(mote["x"]) + wob, float(mote["y"])))
		var tex: Texture2D = _dust_stamp(int(mote["tex_i"])) if kind == "dust" else _mote_texture(kind, int(mote["tex_i"]), t)
		if tex == null:
			continue
		_pen.draw_set_transform(local, float(mote["rot"]), Vector2.ONE)
		if kind == "dust":
			var tint: Color = mote.get("tint", Color(0.73, 0.64, 0.46))
			_pen.draw_texture_rect(tex, Rect2(Vector2(-w, -h) * 0.5, Vector2(w, h)), false, Color(tint.r, tint.g, tint.b, alpha))
		elif kind == "smoke":
			var ash = _mote_texture("ash", int(mote["tex_i"]), t)
			_pen.draw_texture_rect(tex, Rect2(Vector2(-w, -h) * 0.5, Vector2(w, h)), false, Color(1, 1, 1, alpha * (1.0 - t)))
			if ash != null:
				_pen.draw_texture_rect(ash, Rect2(Vector2(-w, -h) * 0.5, Vector2(w, h)), false, Color(1, 1, 1, alpha * t))
		else:
			_pen.draw_texture_rect(tex, Rect2(Vector2(-w, -h) * 0.5, Vector2(w, h)), false, Color(1, 1, 1, alpha))
		_pen.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)


func _mote_texture(kind: String, index: int, _t: float) -> Texture2D:
	var lib = _fire_library()
	var path = ""
	if kind == "ember":
		var files: Array = lib.get("embers", [])
		if files.is_empty():
			return null
		path = str(files[posmod(index, files.size())])
	elif kind == "ash":
		var files: Array = lib.get("smoke", {}).get("ash", [])
		if files.is_empty():
			return null
		path = str(files[posmod(index, files.size())])
	else:
		var files: Array = lib.get("smoke", {}).get("dark", [])
		if files.is_empty():
			return null
		path = str(files[posmod(index, files.size())])
	return sprites.fx_texture({"file": path})


func _puff_dust(snap: Dictionary) -> void:
	var fw = maxi(1, int(snap.get("fw", 1)))
	var fh = maxi(1, int(snap.get("fh", 1)))
	var at = Vector2((float(snap.get("tile_x", 0)) + float(fw) * 0.5) * SimConst.TILE_PX, (float(snap.get("tile_y", 0)) + float(fh) * 0.5) * SimConst.TILE_PX)
	for i in 5:
		_spawn_mote("dust", "smoke", at + Vector2(float(i - 2) * 6.0, 0.0), 1.2, 0.7, _smoke_bulk(fw, fh) * 0.65)


## Ochre Steppe khaki and bone. Rec.601 luma stays under 200. 230+ is flame cores.
const DUST_TONES: Array[Color] = [
	Color(196.0 / 255.0, 168.0 / 255.0, 100.0 / 255.0),
	Color(198.0 / 255.0, 170.0 / 255.0, 102.0 / 255.0),
	Color(204.0 / 255.0, 176.0 / 255.0, 108.0 / 255.0),
	Color(208.0 / 255.0, 184.0 / 255.0, 122.0 / 255.0),
	Color(210.0 / 255.0, 184.0 / 255.0, 116.0 / 255.0),
]


## Placed sites, each construct-frame advance, and a slightly larger puff at the end.
## Drift only while a worker is stood on the site and progress is moving.
func _track_construction_dust(delta: float) -> void:
	var live := {}
	for e in sim.entities:
		if e.kind != SimEntity.Kind.BUILDING or not e.alive:
			continue
		if e.complete:
			if _build_stage.has(e.id):
				_burst_build_dust(e, true)
				_build_stage.erase(e.id)
			continue
		if e.build_time <= 0:
			continue
		live[e.id] = true
		var spec = sprites.building_spec(e.type_id)
		if spec.is_empty():
			continue
		var frame = _building_frame(e, spec, "construct")
		if not _build_stage.has(e.id):
			_build_stage[e.id] = frame
			if frame == 0:
				_burst_build_dust(e, false)
		else:
			var prev = int(_build_stage[e.id])
			if frame > prev:
				_burst_build_dust(e, false)
				_build_stage[e.id] = frame
		if _site_advancing(e):
			_emit_site_dust(e, delta)
	var drop: Array = []
	for id in _build_stage.keys():
		if not live.has(id):
			drop.append(id)
	for id in drop:
		_build_stage.erase(id)


func _burst_build_dust(e: SimEntity, bigger: bool) -> void:
	var fw = maxi(1, e.fw)
	var fh = maxi(1, e.fh)
	var count = clampi(3 + fw + fh, 5, 12)
	var bulk = _smoke_bulk(fw, fh) * 0.82
	if bigger:
		count = clampi(count + 2 + fw / 2, 7, 16)
		bulk *= 1.28
	var span = _base_span(e)
	for i in count:
		var u = 0.5 if count <= 1 else float(i) / float(count - 1)
		var x = span.x + span.z * lerpf(0.06, 0.94, u) + _art_rng.randf_range(-4.0, 4.0)
		var y = span.y - _art_rng.randf_range(0.0, 8.0 + float(fh) * 2.0)
		_spawn_site_dust(Vector2(x, y), bulk, true, bigger)


## South edge of the footprint: x, ground y, width. Dust sits on that base.
func _base_span(e: SimEntity) -> Vector3:
	var fw = maxi(1, e.fw)
	var fh = maxi(1, e.fh)
	var left = float(e.tile_x) * float(SimConst.TILE_PX)
	var ground = float(e.tile_y + fh) * float(SimConst.TILE_PX)
	return Vector3(left, ground, float(fw) * float(SimConst.TILE_PX))


func _site_advancing(b: SimEntity) -> bool:
	for e in sim.entities:
		if not e.alive or e.kind != SimEntity.Kind.UNIT:
			continue
		if e.order != SimEntity.Order.BUILD or e.target_id != b.id:
			continue
		if _beside_building(e, b):
			return true
	return false


## Same ring the sim uses when a worker adds build progress. Read-only.
func _beside_building(unit: SimEntity, building: SimEntity) -> bool:
	var tx = unit.x / SimConst.FP
	var ty = unit.y / SimConst.FP
	var ox = building.tile_x
	var oy = building.tile_y
	var fw = maxi(building.fw, 1)
	var fh = maxi(building.fh, 1)
	if tx >= ox and tx < ox + fw and ty >= oy and ty < oy + fh:
		return false
	return tx >= ox - 1 and tx <= ox + fw and ty >= oy - 1 and ty <= oy + fh


func _emit_site_dust(e: SimEntity, delta: float) -> void:
	var fw = maxi(1, e.fw)
	var fh = maxi(1, e.fh)
	var rate = clampf(2.2 + float(maxi(fw, fh) - 1) * 0.4, 2.2, 3.6)
	var n = _emit_count("cd%d" % e.id, rate, delta)
	if n <= 0:
		return
	var bulk = _smoke_bulk(fw, fh) * 0.72
	var span = _base_span(e)
	for _i in n:
		var x = span.x + span.z * _art_rng.randf_range(0.05, 0.95)
		# In front of the footprint, on the ground the camera sees, not up in the yard.
		var y = span.y + _art_rng.randf_range(8.0, 36.0)
		_spawn_site_dust(Vector2(x, y), bulk, false, false)


func _spawn_site_dust(at: Vector2, bulk: float, kick: bool, bigger: bool) -> void:
	if _motes.size() > 2000:
		return
	var tone: Color = DUST_TONES[_art_rng.randi() % DUST_TONES.size()]
	var span = 0.85 + 0.35 * clampf(bulk, 0.4, 1.6)
	# The stamp is a soft cloud. These sizes are the visible puff, not a speck.
	var px = _art_rng.randf_range(40.0, 64.0) if kick else _art_rng.randf_range(36.0, 58.0)
	if bigger:
		px *= 1.18
	px *= span
	var mote := {
		"host": "dust",
		"kind": "dust",
		"x": at.x,
		"y": at.y,
		"age": 0.0,
		"life": _art_rng.randf_range(1.05, 1.4) if kick else _art_rng.randf_range(1.35, 2.05),
		"alpha_mul": _art_rng.randf_range(0.58, 0.74) if kick else _art_rng.randf_range(0.58, 0.74),
		"seed": _art_rng.randf() * TAU,
		"rot": _art_rng.randf_range(-0.55, 0.55),
		"tex_i": _art_rng.randi_range(0, 4),
		"w": px,
		"h": px * 0.86,
		"grow": _art_rng.randf_range(1.35, 1.75) if kick else _art_rng.randf_range(1.12, 1.4),
		"vx": _art_rng.randf_range(-24.0, 28.0) if kick else _art_rng.randf_range(-12.0, 16.0),
		"vy": _art_rng.randf_range(-34.0, -14.0) if kick else _art_rng.randf_range(-3.0, 10.0),
		"tint": tone,
	}
	if bigger:
		mote["life"] = float(mote["life"]) * 1.12
		mote["vy"] = float(mote["vy"]) * 1.15
	_motes.append(mote)


## Smoke-stamp silhouette, lifted into a 0.72–1 shade so a khaki tint stays mid-tone.
func _dust_stamp(index: int) -> Texture2D:
	_ensure_dust_stamps()
	if _dust_stamps.is_empty():
		return null
	return _dust_stamps[posmod(index, _dust_stamps.size())]


func _ensure_dust_stamps() -> void:
	if _dust_stamps_ready:
		return
	_dust_stamps_ready = true
	var files: Array = _fire_library().get("smoke", {}).get("dark", [])
	for path in files:
		var src = sprites.fx_texture({"file": str(path)})
		if src == null:
			continue
		var img = src.get_image()
		if img == null:
			continue
		img = img.duplicate()
		if img.get_format() != Image.FORMAT_RGBA8:
			img.convert(Image.FORMAT_RGBA8)
		var bytes = img.get_data()
		var i = 0
		while i + 3 < bytes.size():
			var lum = 0.299 * float(bytes[i]) + 0.587 * float(bytes[i + 1]) + 0.114 * float(bytes[i + 2])
			# Keep the puff near the tint. A dark stamp times khaki turns into soot on ochre dirt.
			var shade = clampf(0.92 + lum / 255.0 * 0.08, 0.0, 1.0)
			var s = int(round(shade * 255.0))
			bytes[i] = s
			bytes[i + 1] = s
			bytes[i + 2] = s
			i += 4
		img.set_data(img.get_width(), img.get_height(), false, Image.FORMAT_RGBA8, bytes)
		_dust_stamps.append(ImageTexture.create_from_image(img))


func _unit_pose(e: SimEntity) -> Dictionary:
	var spec = sprites.unit_spec(e.type_id)
	if spec.is_empty():
		return {}
	var aim_x = e.x - e.prev_x
	var aim_y = e.y - e.prev_y
	if e.order == SimEntity.Order.ATTACK:
		var tgt = sim.entity_by_id(e.target_id)
		if tgt != null and tgt.alive:
			aim_x = tgt.x - e.x
			aim_y = tgt.y - e.y
	var dir_name = sprites.direction_name(aim_x, aim_y, str(_facing.get(e.id, "s")))
	_facing[e.id] = dir_name
	var anim = _unit_anim(e, spec)
	var fps = maxi(1, sprites.anim_fps(spec, anim))
	var frame = int((Time.get_ticks_msec() / 1000.0 + float(e.id) * 0.17) * float(fps)) % sprites.frame_count(spec, anim)
	if anim == "attack" and e.attack_range > 2000:
		frame = _ranged_release_frame(spec, e, anim)
	# Every animation is anchored on this foot. A wider attack cell or a
	# longer death cell uses its own pivot, which is the same ground point,
	# so the body does not jump when the anim changes. The 10 px drop is a
	# world nudge, not a sprite scale. Death FX uses that same nudged point.
	var scale = sprites.render_scale_of(spec, anim)
	var size = sprites.frame_size_of(spec, anim) * scale
	var pivot = sprites.pivot_of(spec, anim) * scale
	var ground = _unit_px(e) + Vector2(0, 10.0 * float(SimConst.VISUAL_SCALE))
	# A flying body hangs above that ground point. The pivot stays the
	# basket's contact, and the shadow sits on the same ground.
	var foot = ground - Vector2(0, _fly_lift(e))
	return {
		"spec": spec,
		"anim": anim,
		"frame": frame,
		"dir": dir_name,
		"scale": scale,
		"size": size,
		"ground": ground,
		"foot": foot,
		"top": foot - pivot,
	}


## Render-only hover for a flying unit. The simulation still walks the tile.
func _fly_lift(e: SimEntity) -> float:
	if e != null and e.kind == SimEntity.Kind.UNIT and e.ability == "flying":
		return 16.0
	return 0.0


func _draw_unit(e: SimEntity) -> void:
	var pose = _unit_pose(e)
	if pose.is_empty():
		return
	var spec: Dictionary = pose["spec"]
	var tex = sprites.sheet_texture(spec, str(pose["anim"]), _owner_color(e.owner))
	if tex == null:
		return
	var top: Vector2 = pose["top"]
	var size: Vector2 = pose["size"]
	var lift = _fly_lift(e)
	if lift > 0.0:
		_draw_fly_shadow(pose["ground"], _unit_chrome_bulk(spec))
	_pen.texture_filter = _filter_for_scale(float(pose["scale"]))
	var region = sprites.frame_region(spec, str(pose["anim"]), sprites.direction_index(spec, str(pose["dir"])), int(pose["frame"]))
	_pen.draw_texture_rect_region(tex, Rect2(_p(top), size), region)
	if _team_channel(spec) == "none":
		_draw_team_flag(_unit_flag_at(pose), _marker_color(e.owner))
	if e.was_hit:
		_draw_hit(_unit_px(e) - Vector2(0, lift))


## Soft blob under a hovering Gas-Bag. Same stamp the boulder uses, flattened
## onto the ground point so the basket reads as airborne.
func _draw_fly_shadow(ground: Vector2, bulk: float) -> void:
	var s = float(SimConst.VISUAL_SCALE)
	_pen.draw_set_transform(_p(ground + Vector2(0, 2.0 * s)), 0.0, Vector2(1.35 * bulk, 0.48))
	_pen.draw_circle(Vector2.ZERO, 11.0 * s, Color(0.05, 0.04, 0.03, 0.34))
	_pen.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)


func _draw_unit_chrome(e: SimEntity, selected: bool) -> void:
	var pose = _unit_pose(e)
	if pose.is_empty():
		return
	var foot: Vector2 = pose["foot"]
	var ground: Vector2 = pose.get("ground", foot)
	var top: Vector2 = pose["top"]
	var spec: Dictionary = pose["spec"]
	var s = float(SimConst.VISUAL_SCALE)
	# Ring and bar width follow the idle body, not the current cell. An
	# attack frame is wider because the weapon reaches, and sizing the ring
	# from that cell makes it jump. The bar's top still tracks this frame
	# so it clears a raised weapon. Mounts and siege are wider than 96 px.
	# A unit that sets chrome_scale opts out of the idle-cell measure, so a
	# larger painted body with a padded cell still gets a matching ring.
	# A flying unit keeps the ring on the ground under the shadow.
	var bulk = _unit_chrome_bulk(spec)
	if selected:
		_pen.draw_arc(_p(ground + Vector2(0, -6.0 * s)), 14.0 * s * bulk, 0.0, TAU, 28, Color("f0d56a"), 2.0 * s)
	var bar_w = 24.0 * s * bulk
	var bar_y = top.y - 4.0 * s
	if sprites.chrome_scale_of(spec) > 0.0:
		# New cells keep transparent padding above the paint. Sit the bar on
		# the first opaque row of this frame, the same way buildings do.
		var dir_i = sprites.direction_index(spec, str(pose["dir"]))
		bar_y = top.y + _unit_frame_art_top(spec, str(pose["anim"]), dir_i, int(pose["frame"])) * float(pose["scale"]) - 4.0 * s
	_draw_bar(foot.x - bar_w * 0.5, bar_y, bar_w, e.hp, e.hp_max)


func _unit_chrome_bulk(spec: Dictionary) -> float:
	var chrome = sprites.chrome_scale_of(spec)
	if chrome > 0.0:
		return chrome
	var s = float(SimConst.VISUAL_SCALE)
	var body = sprites.frame_size_of(spec, "idle") * sprites.render_scale_of(spec, "idle")
	return maxf(1.0, body.x / (48.0 * s))


## Default flag sits on the current cell's top-right. A chrome_scale unit
## plants it on the painted body so a wide or padded cell does not push it off.
func _unit_flag_at(pose: Dictionary) -> Vector2:
	var spec: Dictionary = pose["spec"]
	var top: Vector2 = pose["top"]
	var size: Vector2 = pose["size"]
	if sprites.chrome_scale_of(spec) <= 0.0:
		return Vector2(top.x + size.x - 8.0, top.y + 1.0)
	var dir_i = sprites.direction_index(spec, str(pose["dir"]))
	var box = _unit_opaque_box(spec, str(pose["anim"]), dir_i, int(pose["frame"]))
	var scale = float(pose["scale"])
	return Vector2(top.x + (box.position.x + box.size.x) * scale + 1.0, top.y + box.position.y * scale + 1.0)


## The shot leaves the hand on this frame of the attack sheet. The cooldown
## plays the rest of the cycle and returns to the windup just before the next shot.
func _ranged_release_frame(spec: Dictionary, e: SimEntity, anim: String) -> int:
	var count = maxi(1, sprites.frame_count(spec, anim))
	var release = clampi(int(spec.get("release_frame", 1)), 0, count - 1)
	var cd = maxi(1, e.attack_cooldown)
	var since = clampi(cd - e.attack_cd, 0, cd)
	var slot = int(float(since) * float(count) / float(cd))
	if slot >= count:
		slot = count - 1
	return (release + slot) % count


func _unit_anim(e: SimEntity, spec: Dictionary) -> String:
	var moving = e.x != e.prev_x or e.y != e.prev_y
	var anim = "idle"
	# A unit that is still traveling keeps the walk cycle. Attack and idle
	# loops wait until it has stopped, and a swing waits until the target
	# is actually inside weapon range.
	if moving:
		anim = "walk"
	elif e.order == SimEntity.Order.ATTACK and _attack_anim_ready(e):
		anim = "attack"
	if e.cargo > 0 and e.role == "worker" and anim != "death":
		var carry = "carry_gold"
		if e.cargo_type == SimConst.RES_TIMBER:
			carry = "carry_timber"
		elif e.cargo_type == SimConst.RES_STONE:
			carry = "carry_stone"
		if spec.get("animations", {}).has(carry):
			anim = carry
	elif anim == "idle" and _gathering_in_place(e) and spec.get("animations", {}).has("work"):
		anim = "work"
	return anim


func _attack_anim_ready(e: SimEntity) -> bool:
	if sim == null:
		return false
	var tgt = sim.entity_by_id(e.target_id)
	if tgt == null or not tgt.alive:
		return false
	return sim._in_range(e, tgt)


## A worker chopping, mining, or quarrying stands still on a gather order.
## Units with no work sheet keep idle. Cargo still uses the carry sheets.
func _gathering_in_place(e: SimEntity) -> bool:
	if e.role != "worker" or e.order != SimEntity.Order.GATHER:
		return false
	if e.x != e.prev_x or e.y != e.prev_y:
		return false
	var node = sim.entity_by_id(e.target_id)
	if node == null or not node.alive or node.kind != SimEntity.Kind.RESOURCE or node.resource_left <= 0:
		return false
	var kind = node.resource_type
	if kind != SimConst.RES_GOLD and kind != SimConst.RES_TIMBER and kind != SimConst.RES_STONE:
		return false
	return sim._adjacent_to_entity(e, node)


func _draw_projectile(e: SimEntity) -> void:
	var pose = _projectile_pose(e)
	if not _fx_visible(pose["pos"]):
		return
	match _shot_style(e):
		"fireball":
			_draw_fireball(e)
		"boulder":
			_draw_boulder(e, pose)
		"tower":
			_draw_shaft(pose, 16.0, 3.2, true)
		"ballista":
			_draw_shaft(pose, 22.0, 2.6, false)
		"javelin":
			_draw_javelin(pose)
		"axe":
			_draw_axe(e, pose)
		"stone":
			_draw_sling_stone(pose)
		_:
			_draw_arrow(pose)


## View arc only. The sim still flies in a straight integer line. Siege stones
## climb higher; tower bolts stay flatter so a volley and a keep read apart.
func _projectile_pose(e: SimEntity) -> Dictionary:
	var t = 0.0
	if session != null:
		t = clampf(session.alpha, 0.0, 1.0)
	var x = lerpf(float(e.prev_x), float(e.x), t)
	var y = lerpf(float(e.prev_y), float(e.y), t)
	var ox = float(e.proj_sx)
	var oy = float(e.proj_sy)
	var dx = float(e.proj_x) - ox
	var dy = float(e.proj_y) - oy
	var total = sqrt(dx * dx + dy * dy)
	var done = sqrt((x - ox) * (x - ox) + (y - oy) * (y - oy))
	var along = 0.0
	if total > 1.0:
		along = clampf(done / total, 0.0, 1.0)
	var start_px = Vector2(ox / float(SimConst.FP) * SimConst.TILE_PX, oy / float(SimConst.FP) * SimConst.TILE_PX)
	var dest_px = _aim_px(e)
	var travel = dest_px - start_px
	var glen = travel.length()
	var arc = _arc_scale(e)
	var cap = 50.0 * float(SimConst.VISUAL_SCALE)
	if arc > 1.4:
		cap = 78.0 * float(SimConst.VISUAL_SCALE)
	var amp = minf(glen * 0.30 * arc, cap)
	var lift = sin(along * PI) * amp
	# Sim still flies at the building's center. The picture slides that
	# endpoint across the sprite, and along stays the sim's own progress.
	var ground = start_px.lerp(dest_px, along)
	var pos = ground + Vector2(0, -lift)
	var flat = travel
	if flat.length() < 1.0:
		flat = Vector2(maxf(glen, 1.0), 0)
	var tangent = flat + Vector2(0, -cos(along * PI) * PI * amp)
	if tangent.length() < 0.001:
		tangent = Vector2(1, 0)
	return {
		"pos": pos,
		"rot": atan2(tangent.y, tangent.x),
		"along": along,
		"lift": lift,
		"ground": ground,
		"amp": amp,
	}


## What the picture is. Read off the shot the sim already stored.
func _shot_style(e: SimEntity) -> String:
	if e.attack_type == "magic":
		return "fireball"
	if e.attack_type == "siege" or e.ability == "hurl_boulder" or e.ability == "flaming_rock":
		return "boulder"
	if e.ability == "hurl_spear" or e.attack_type == "spear":
		return "javelin"
	if e.ability == "twin_axes":
		return "axe"
	if e.ability == "swarm":
		return "stone"
	if e.role == "arrow_tower":
		return "tower"
	if e.line_attack or e.role == "siege":
		return "ballista"
	return "arrow"


func _arc_scale(e: SimEntity) -> float:
	var style = _shot_style(e)
	if style == "boulder":
		return 1.85
	if style == "tower":
		return 0.72
	if style == "fireball":
		return 1.12
	if style == "ballista":
		return 0.85
	return 1.0


## Where the picture should land. Buildings keep the sim's center, and the
## view picks a spot on the sprite from the shot id so two arrows do not
## share one hole.
func _aim_px(e: SimEntity) -> Vector2:
	var sim_dest = _fp_to_px(e.proj_x, e.proj_y)
	if sim == null or e.target_id == 0:
		return sim_dest
	var b = sim.entity_by_id(e.target_id)
	if b == null or not b.alive or b.kind != SimEntity.Kind.BUILDING:
		return sim_dest
	return _varied_building_point(e.id, b)


func _varied_building_point(shot_id: int, b: SimEntity) -> Vector2:
	var box = _building_hit_bounds(b)
	var u = _fx_u(shot_id * 17 + b.id * 3 + 5)
	var v = _fx_u(shot_id * 29 + b.tile_x * 13 + b.tile_y + 9)
	return Vector2(lerpf(box.position.x, box.end.x, u), lerpf(box.position.y, box.end.y, v))


func _building_hit_bounds(b: SimEntity) -> Rect2:
	var spec = sprites.building_spec(b.type_id) if sprites != null else {}
	if spec.is_empty():
		return _footprint_hit_box(b.tile_x, b.tile_y, b.fw, b.fh)
	var anim = _building_anim(b, spec)
	var frame = _building_frame(b, spec, anim)
	var placed = _placed_building(b, spec, anim)
	var opaque = _frame_opaque_box(spec, anim, frame)
	var scale = float(placed["scale"])
	var top: Vector2 = placed["top"]
	var box = Rect2(top + opaque.position * scale, opaque.size * scale)
	if box.size.x < 8.0 or box.size.y < 8.0:
		return _footprint_hit_box(b.tile_x, b.tile_y, b.fw, b.fh)
	var inset = box.size * 0.12
	return Rect2(box.position + inset, box.size - inset * 2.0)


## First opaque row of a unit frame, in source pixels. Cached per unit, anim,
## direction, and frame so a padded cell does not float the health bar.
func _unit_frame_art_top(spec: Dictionary, anim: String, dir_index: int, frame: int) -> float:
	var key = "u|%s|%s|%d|%d" % [str(spec.get("id", "")), anim, dir_index, frame]
	if _art_top.has(key):
		return float(_art_top[key])
	var found = 0.0
	var tex = sprites.sheet_texture(spec, anim, Color.WHITE)
	if tex != null:
		var img = tex.get_image()
		var region = sprites.frame_region(spec, anim, dir_index, frame)
		var x0 = int(region.position.x)
		var y0 = int(region.position.y)
		var w = int(region.size.x)
		var h = int(region.size.y)
		for yy in h:
			var opaque = false
			for xx in w:
				if img.get_pixel(x0 + xx, y0 + yy).a > 0.08:
					opaque = true
					break
			if opaque:
				found = float(yy)
				break
	_art_top[key] = found
	return found


func _unit_opaque_box(spec: Dictionary, anim: String, dir_index: int, frame: int) -> Rect2:
	var key = "uopa|%s|%s|%d|%d" % [str(spec.get("id", "")), anim, dir_index, frame]
	if _art_top.has(key):
		return _art_top[key]
	var size = sprites.frame_size_of(spec, anim)
	var box = Rect2(0, 0, size.x, size.y)
	var tex = sprites.sheet_texture(spec, anim, Color.WHITE) if sprites != null else null
	if tex != null:
		var img = tex.get_image()
		var region = sprites.frame_region(spec, anim, dir_index, frame)
		var x0 = int(region.position.x)
		var y0 = int(region.position.y)
		var w = int(region.size.x)
		var h = int(region.size.y)
		var min_x = w
		var min_y = h
		var max_x = 0
		var max_y = 0
		var any = false
		for yy in h:
			for xx in w:
				if img.get_pixel(x0 + xx, y0 + yy).a <= 0.15:
					continue
				any = true
				min_x = mini(min_x, xx)
				min_y = mini(min_y, yy)
				max_x = maxi(max_x, xx)
				max_y = maxi(max_y, yy)
		if any:
			box = Rect2(float(min_x), float(min_y), float(max_x - min_x + 1), float(max_y - min_y + 1))
	_art_top[key] = box
	return box


func _frame_opaque_box(spec: Dictionary, anim: String, frame: int) -> Rect2:
	var key = "opa|%s|%s|%d" % [str(spec.get("id", "")), anim, frame]
	if _art_top.has(key):
		return _art_top[key]
	var box = Rect2(0, 0, 32, 32)
	var tex = sprites.sheet_texture(spec, anim, Color.WHITE) if sprites != null else null
	if tex != null:
		var img = tex.get_image()
		var region = sprites.frame_region(spec, anim, 0, frame)
		var x0 = int(region.position.x)
		var y0 = int(region.position.y)
		var w = int(region.size.x)
		var h = int(region.size.y)
		var min_x = w
		var min_y = h
		var max_x = 0
		var max_y = 0
		var any = false
		for yy in h:
			for xx in w:
				if img.get_pixel(x0 + xx, y0 + yy).a <= 0.15:
					continue
				any = true
				min_x = mini(min_x, xx)
				min_y = mini(min_y, yy)
				max_x = maxi(max_x, xx)
				max_y = maxi(max_y, yy)
		if any:
			box = Rect2(float(min_x), float(min_y), float(max_x - min_x + 1), float(max_y - min_y + 1))
	_art_top[key] = box
	return box


func _footprint_hit_box(tx: int, ty: int, fw: int, fh: int) -> Rect2:
	var tile = float(SimConst.TILE_PX)
	var w = float(maxi(1, fw)) * tile
	var h = float(maxi(1, fh)) * tile
	return Rect2(Vector2(float(tx) * tile + w * 0.15, float(ty) * tile - h * 0.25), Vector2(w * 0.7, h * 0.95))


func _shot_impact_point(shot: Dictionary, buildings: Array) -> Vector2:
	var tid = int(shot.get("target_id", 0))
	for row in buildings:
		if int(row.get("id", -1)) == tid:
			return _varied_building_row(int(shot.get("id", 0)), row)
	if not buildings.is_empty():
		return _varied_building_row(int(shot.get("id", 0)), buildings[0])
	var live = sim.entity_by_id(tid) if tid != 0 and sim != null else null
	if live != null and live.alive and live.kind == SimEntity.Kind.UNIT:
		return _hit_pos(live)
	var body = shot.get("body", null)
	if body is Vector2:
		return body
	return _fp_to_px(int(shot.get("proj_x", 0)), int(shot.get("proj_y", 0)))


func _varied_building_row(shot_id: int, row: Dictionary) -> Vector2:
	var live = sim.entity_by_id(int(row.get("id", 0))) if sim != null else null
	if live != null and live.alive and live.kind == SimEntity.Kind.BUILDING:
		return _varied_building_point(shot_id, live)
	var box = _footprint_hit_box(int(row.get("tile_x", 0)), int(row.get("tile_y", 0)), int(row.get("fw", 1)), int(row.get("fh", 1)))
	var u = _fx_u(shot_id * 17 + int(row.get("id", 0)) * 3 + 5)
	var v = _fx_u(shot_id * 29 + int(row.get("tile_x", 0)) * 13 + 9)
	return Vector2(lerpf(box.position.x, box.end.x, u), lerpf(box.position.y, box.end.y, v))


func _draw_arrow(pose: Dictionary) -> void:
	var at: Vector2 = _p(pose["pos"])
	_pen.draw_set_transform(at, float(pose["rot"]), Vector2.ONE)
	_pen.draw_line(Vector2(-20, 0), Vector2(-9, 0), Color(0.93, 0.95, 0.9, 0.35), 1.6)
	_pen.draw_line(Vector2(-8, 0), Vector2(6, 0), Color(0.42, 0.26, 0.12), 2.2)
	_pen.draw_line(Vector2(-8, -0.7), Vector2(5, -0.7), Color(0.66, 0.46, 0.22), 1.0)
	_pen.draw_colored_polygon(PackedVector2Array([
		Vector2(11.5, 0), Vector2(5.2, -2.6), Vector2(5.2, 2.6),
	]), Color(0.78, 0.8, 0.84))
	_pen.draw_colored_polygon(PackedVector2Array([
		Vector2(10.2, 0), Vector2(6.0, -1.2), Vector2(6.0, 1.2),
	]), Color(0.96, 0.97, 0.98))
	_pen.draw_colored_polygon(PackedVector2Array([
		Vector2(-7, 0), Vector2(-15.5, -4.8), Vector2(-5.5, -0.5),
	]), Color(0.93, 0.9, 0.74))
	_pen.draw_colored_polygon(PackedVector2Array([
		Vector2(-7, 0), Vector2(-15.5, 4.8), Vector2(-5.5, 0.5),
	]), Color(0.58, 0.26, 0.16))
	_pen.draw_line(Vector2(-12, -1.2), Vector2(-7, 0), Color(0.95, 0.93, 0.82), 1.3)
	_pen.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)


## Guard-tower bolts are longer and iron. Ballista bolts keep a wooden shaft
## but a heavier head, so neither one reads as an archer's arrow.
func _draw_shaft(pose: Dictionary, length: float, thick: float, iron: bool) -> void:
	var at: Vector2 = _p(pose["pos"])
	_pen.draw_set_transform(at, float(pose["rot"]), Vector2.ONE)
	var tail = -length * 0.55
	var tip = length * 0.42
	if iron:
		_pen.draw_line(Vector2(tail - 12.0, 0), Vector2(tail, 0), Color(1.0, 0.78, 0.35, 0.55), 2.4)
		_pen.draw_line(Vector2(tail - 8.0, 0), Vector2(tail - 2.0, 0), Color(1.0, 0.95, 0.7, 0.4), 1.2)
		_pen.draw_line(Vector2(tail, 0), Vector2(tip - 2.0, 0), Color(0.28, 0.26, 0.24), thick)
		_pen.draw_line(Vector2(tail + 1.0, -0.8), Vector2(tip - 4.0, -0.8), Color(0.55, 0.52, 0.48), 1.1)
	else:
		_pen.draw_line(Vector2(tail - 10.0, 0), Vector2(tail, 0), Color(0.9, 0.92, 0.88, 0.3), 2.0)
		_pen.draw_line(Vector2(tail, 0), Vector2(tip - 3.0, 0), Color(0.4, 0.26, 0.12), thick)
		_pen.draw_line(Vector2(tail + 1.0, -0.7), Vector2(tip - 5.0, -0.7), Color(0.62, 0.42, 0.2), 1.0)
	var head = Color(0.72, 0.74, 0.78) if iron else Color(0.62, 0.64, 0.68)
	_pen.draw_colored_polygon(PackedVector2Array([
		Vector2(tip + 5.0, 0), Vector2(tip - 2.0, -thick), Vector2(tip - 2.0, thick),
	]), head)
	_pen.draw_rect(Rect2(Vector2(tip + 1.0, -1.1), Vector2(2.2, 2.2)), Color(1, 1, 0.92, 0.95))
	if not iron:
		_pen.draw_line(Vector2(tail, -2.2), Vector2(tail + 4.0, 0), Color(0.35, 0.22, 0.12), 1.4)
		_pen.draw_line(Vector2(tail, 2.2), Vector2(tail + 4.0, 0), Color(0.35, 0.22, 0.12), 1.4)
	_pen.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)


func _draw_javelin(pose: Dictionary) -> void:
	var at: Vector2 = _p(pose["pos"])
	_pen.draw_set_transform(at, float(pose["rot"]), Vector2.ONE)
	_pen.draw_line(Vector2(-16, 0), Vector2(-8, 0), Color(0.9, 0.92, 0.86, 0.28), 1.4)
	_pen.draw_line(Vector2(-10, 0), Vector2(8, 0), Color(0.48, 0.32, 0.14), 2.0)
	_pen.draw_colored_polygon(PackedVector2Array([
		Vector2(13, 0), Vector2(7, -1.8), Vector2(7, 1.8),
	]), Color(0.75, 0.73, 0.62))
	_pen.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)


func _draw_axe(e: SimEntity, pose: Dictionary) -> void:
	var at: Vector2 = _p(pose["pos"])
	var spin = float(pose["along"]) * TAU * 2.6 + float(e.id) * 0.4
	_pen.draw_set_transform(at, spin, Vector2.ONE)
	_pen.draw_line(Vector2(-5, 1), Vector2(3, -1), Color(0.45, 0.28, 0.12), 2.0)
	_pen.draw_colored_polygon(PackedVector2Array([
		Vector2(2, -4.5), Vector2(7, -1), Vector2(3, 2), Vector2(1, -1),
	]), Color(0.72, 0.74, 0.76))
	_pen.draw_colored_polygon(PackedVector2Array([
		Vector2(3, -3.2), Vector2(6, -1.2), Vector2(3.2, 0.4),
	]), Color(0.92, 0.93, 0.9))
	_pen.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)


func _draw_sling_stone(pose: Dictionary) -> void:
	var at: Vector2 = _p(pose["pos"])
	var dir = Vector2.RIGHT.rotated(float(pose["rot"]))
	_pen.draw_line(at - dir * 10.0, at - dir * 4.0, Color(0.85, 0.82, 0.7, 0.35), 1.5)
	_pen.draw_circle(at + Vector2(0.6, 0.8), 3.4, Color(0.32, 0.3, 0.26))
	_pen.draw_circle(at, 2.6, Color(0.62, 0.58, 0.5))
	_pen.draw_circle(at + Vector2(-0.8, -0.8), 1.1, Color(0.86, 0.82, 0.72))


func _draw_boulder(e: SimEntity, pose: Dictionary) -> void:
	var ground: Vector2 = pose["ground"]
	if _fx_visible(ground):
		var lift = float(pose["lift"])
		var shade = clampf(0.16 + lift / 220.0, 0.16, 0.42)
		var widen = 1.15 + lift / 90.0
		_pen.draw_set_transform(_p(ground + Vector2(0, 4)), 0.0, Vector2(widen, 0.48))
		_pen.draw_circle(Vector2.ZERO, 11.0, Color(0.05, 0.04, 0.03, shade))
		_pen.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
	var at: Vector2 = _p(pose["pos"])
	var spin = float(pose["along"]) * TAU * 2.1 + float(e.id)
	_pen.draw_set_transform(at, spin, Vector2.ONE)
	var rock: PackedVector2Array = PackedVector2Array()
	for i in 7:
		var ang = float(i) / 7.0 * TAU
		var wob = 0.78 + _fx_u(e.id * 5 + i * 3) * 0.4
		rock.append(Vector2(cos(ang), sin(ang)) * 12.0 * wob)
	_pen.draw_colored_polygon(rock, Color(0.38, 0.36, 0.32))
	var lit: PackedVector2Array = PackedVector2Array()
	for i in 4:
		lit.append(rock[i] * 0.62)
	_pen.draw_colored_polygon(lit, Color(0.62, 0.58, 0.5))
	_pen.draw_circle(Vector2(-2.2, -2.4), 2.1, Color(0.78, 0.74, 0.64, 0.9))
	if e.ability == "flaming_rock":
		_pen.draw_circle(Vector2(3.0, 1.5), 1.6, Color(1.0, 0.55, 0.15, 0.9))
	_pen.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
	var back = Vector2.LEFT.rotated(float(pose["rot"]))
	_pen.draw_circle(at + back * 14.0, 3.2, Color(0.62, 0.52, 0.36, 0.55))
	_pen.draw_circle(at + back * 22.0, 2.1, Color(0.5, 0.42, 0.28, 0.4))


func _draw_hit(at: Vector2) -> void:
	var spec = sprites.fx_spec("spark")
	if spec.is_empty():
		return
	var tex = sprites.sheet_texture(spec, "idle", Color.WHITE)
	var s = float(SimConst.VISUAL_SCALE)
	var size = sprites.frame_size_of(spec) * s
	var pivot = sprites.pivot_of(spec) * s
	_pen.draw_texture_rect_region(tex, Rect2(_p(at - pivot), size), sprites.frame_region(spec, "idle", 0, 0))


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
	var scale = sprites.render_scale_of(spec, anim)
	var size = sprites.frame_size_of(spec, anim) * scale
	var pivot = sprites.pivot_of(spec, anim) * scale
	var top = fx["pos"] - pivot
	var alpha = 1.0
	if age > 0.8:
		alpha = clampf(1.0 - (age - 0.8) / 0.9, 0.0, 1.0)
	_pen.draw_texture_rect_region(tex, Rect2(_p(top), size), sprites.frame_region(spec, anim, int(fx.get("dir", 0)), frame), Color(1, 1, 1, alpha))
	if bool(fx.get("teamless", false)):
		var flag_at = Vector2(top.x + size.x - 8.0, top.y + 1.0)
		if sprites.chrome_scale_of(spec) > 0.0:
			var box = _unit_opaque_box(spec, anim, int(fx.get("dir", 0)), frame)
			flag_at = Vector2(top.x + (box.position.x + box.size.x) * scale + 1.0, top.y + box.position.y * scale + 1.0)
		_draw_team_flag(flag_at, fx.get("marker", Color.WHITE))


func _track_fx(delta: float) -> void:
	if _fx_sim != sim:
		_fx_sim = sim
		_known.clear()
		_fx.clear()
		_motes.clear()
		_emit_acc.clear()
		_build_stage.clear()
		_clear_rubble_nodes()
		_pops.clear()
		_watch.clear()
		_trail.clear()
		_magic_hits.clear()
		_watch_sim = sim
	var now = {}
	for e in sim.entities:
		if not e.alive:
			continue
		now[e.id] = true
		var row = _known.get(e.id, {})
		row["pos"] = _tracked_pos(e)
		row["type_id"] = e.type_id
		row["kind"] = e.kind
		row["owner"] = e.owner
		row["dir"] = sprites.direction_index(sprites.unit_spec(e.type_id), str(_facing.get(e.id, "s")))
		row["attack"] = e.attack_type
		if e.kind == SimEntity.Kind.BUILDING:
			row["tile_x"] = e.tile_x
			row["tile_y"] = e.tile_y
			row["fw"] = e.fw
			row["fh"] = e.fh
			row["complete"] = e.complete
			row["sort_y"] = _sort_y(e)
		_known[e.id] = row
	var gone: Array = []
	for id in _known.keys():
		if now.has(id):
			continue
		var snap = _known[id]
		if int(snap["kind"]) == SimEntity.Kind.UNIT:
			var dead_spec = sprites.unit_spec(str(snap["type_id"]))
			_fx.append({
				"kind": "death",
				"type_id": snap["type_id"],
				"pos": snap["pos"],
				"dir": snap["dir"],
				"age": 0.0,
				"color": _owner_color(int(snap["owner"])),
				"teamless": _team_channel(dead_spec) == "none",
				"marker": _marker_color(int(snap["owner"])),
			})
		elif int(snap["kind"]) == SimEntity.Kind.BUILDING:
			if bool(snap.get("complete", false)) and _has_rubble(str(snap.get("type_id", ""))):
				var timing = _rubble_timing(str(snap.get("type_id", "")))
				_fx.append({
					"kind": "rubble",
					"uid": _fx_seq,
					"type_id": snap["type_id"],
					"tile_x": snap.get("tile_x", 0),
					"tile_y": snap.get("tile_y", 0),
					"fw": snap.get("fw", 1),
					"fh": snap.get("fh", 1),
					"owner": snap.get("owner", 0),
					"sort_y": snap.get("sort_y", 0.0),
					"age": 0.0,
					"linger": timing.x,
					"fade": timing.y,
				})
				_fx_seq += 1
			else:
				_puff_dust(snap)
		gone.append(id)
	for id in gone:
		_known.erase(id)
		_facing.erase(id)
	var kept: Array = []
	for fx in _fx:
		fx["age"] = float(fx["age"]) + delta
		var limit = 1.7
		if str(fx.get("kind", "")) == "rubble":
			limit = float(fx.get("linger", 6.0)) + float(fx.get("fade", 1.5))
		if float(fx["age"]) < limit:
			kept.append(fx)
	_fx = kept


func _has_rubble(type_id: String) -> bool:
	var spec = sprites.building_spec(type_id)
	return spec.get("animations", {}).has("rubble")


func _rubble_timing(type_id: String) -> Vector2:
	var info: Dictionary = sprites.building_spec(type_id).get("animations", {}).get("rubble", {})
	return Vector2(float(info.get("linger_s", 6.0)), float(info.get("fade_s", 1.5)))


func _rubble_alpha(fx: Dictionary) -> float:
	var age = float(fx.get("age", 0.0))
	var linger = float(fx.get("linger", 6.0))
	var fade = maxf(0.001, float(fx.get("fade", 1.5)))
	if age <= linger:
		return 1.0
	return clampf(1.0 - (age - linger) / fade, 0.0, 1.0)


func _placed_snap(fx: Dictionary, spec: Dictionary, anim: String) -> Dictionary:
	if not spec.get("animations", {}).has(anim):
		return {}
	var scale = sprites.render_scale_of(spec, anim)
	var size = sprites.frame_size_of(spec, anim) * scale
	var pivot = sprites.pivot_of(spec, anim) * scale
	var fw = float(fx.get("fw", 1))
	var fh = float(fx.get("fh", 1))
	var foot = Vector2((float(fx.get("tile_x", 0)) + fw * 0.5) * SimConst.TILE_PX, (float(fx.get("tile_y", 0)) + fh) * SimConst.TILE_PX)
	return {"scale": scale, "size": size, "pivot": pivot, "foot": foot, "top": foot - pivot}


func _sync_rubble_nodes() -> void:
	if _actor_root == null:
		return
	var live := {}
	for fx in _fx:
		if str(fx.get("kind", "")) != "rubble":
			continue
		var uid = int(fx.get("uid", 0))
		live[uid] = true
		var node: RubbleNode = _rubble_nodes.get(uid)
		if node == null:
			node = RubbleNode.new()
			node.view = self
			node.uid = uid
			node.name = "Rubble%d" % uid
			node.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
			_actor_root.add_child(node)
			_rubble_nodes[uid] = node
		# A hair north of the old sort key, so a unit on the footprint draws in front.
		node.position = Vector2(0, float(fx.get("sort_y", 0.0)) - 1.0)
		node.visible = _rubble_visible(fx)
		node.queue_redraw()
	var drop: Array = []
	for uid in _rubble_nodes.keys():
		if not live.has(int(uid)):
			drop.append(uid)
	for uid in drop:
		var gone: Node = _rubble_nodes[uid]
		if is_instance_valid(gone):
			gone.queue_free()
		_rubble_nodes.erase(uid)


func _clear_rubble_nodes() -> void:
	for uid in _rubble_nodes.keys():
		var gone: Node = _rubble_nodes[uid]
		if is_instance_valid(gone):
			gone.queue_free()
	_rubble_nodes.clear()


func _rubble_visible(fx: Dictionary) -> bool:
	if sim == null or sim.players.is_empty():
		return true
	var tx = int(fx.get("tile_x", 0))
	var ty = int(fx.get("tile_y", 0))
	return sim.fog_at(_local_slot(), tx, ty) >= 1


func _paint_rubble(canvas: CanvasItem, uid: int) -> void:
	_bind(canvas)
	var fx: Dictionary = {}
	for row in _fx:
		if str(row.get("kind", "")) == "rubble" and int(row.get("uid", -1)) == uid:
			fx = row
			break
	if fx.is_empty() or sprites == null:
		return
	var spec = sprites.building_spec(str(fx.get("type_id", "")))
	var placed = _placed_snap(fx, spec, "rubble")
	if placed.is_empty():
		return
	var tex = sprites.sheet_texture(spec, "rubble", Color.WHITE)
	if tex == null:
		return
	var alpha = _rubble_alpha(fx)
	var top: Vector2 = placed["top"]
	var size: Vector2 = placed["size"]
	var region = sprites.frame_region(spec, "rubble", 0, 0)
	_pen.draw_texture_rect_region(tex, Rect2(_p(top), size), region, Color(1, 1, 1, alpha))
	_draw_motes("r%d" % uid, alpha, "smoke")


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
			var shifted = PackedVector2Array()
			for pt in pts:
				shifted.append(_p(pt))
			_pen.draw_polyline(shifted, Color(1, 1, 1, 0.45), 1.5 * float(SimConst.VISUAL_SCALE))
	_draw_move_preview()
	_draw_tunnel_preview()
	_draw_flash_tiles()
	_draw_tutorial_marker()


func _draw_move_preview() -> void:
	if session == null or session.move_preview.is_empty():
		return
	var col = _owner_color(session.local_slot)
	col.a = 0.9
	for row in session.move_preview:
		var tile = Vector2i(int(row[1]), int(row[2]))
		var inset = 2.0 * float(SimConst.VISUAL_SCALE)
		var rect = Rect2(tile.x * SimConst.TILE_PX + inset, tile.y * SimConst.TILE_PX + inset, SimConst.TILE_PX - inset * 2.0, SimConst.TILE_PX - inset * 2.0)
		var mark = col
		var e = sim.entity_by_id(int(row[0]))
		if e != null and sim.is_back_rank(e):
			mark = Color("7eb6e0")
		else:
			mark = Color("f0c14a")
		_pen.draw_rect(Rect2(_p(rect.position), rect.size), Color(mark.r, mark.g, mark.b, 0.28))
		_pen.draw_rect(Rect2(_p(rect.position), rect.size), mark, false, 2.0 * float(SimConst.VISUAL_SCALE))
		if e == null:
			continue
		var here = Vector2i(e.x / SimConst.FP, e.y / SimConst.FP)
		if here != tile and sim._line_clear(here, tile, e.owner):
			_pen.draw_line(_p(_unit_px(e)), _p(_tile_center(tile.x, tile.y)), Color(mark.r, mark.g, mark.b, 0.28), 1.0 * float(SimConst.VISUAL_SCALE))


func _draw_tunnel_preview() -> void:
	if session == null or session.tunnel_preview.is_empty() or sim == null:
		return
	var mark = Color("c9a227")
	for id in session.tunnel_preview:
		var mouth = sim.entity_by_id(int(id))
		if mouth == null or not mouth.alive:
			continue
		var inset = 1.0 * float(SimConst.VISUAL_SCALE)
		var rect = Rect2(
			mouth.tile_x * SimConst.TILE_PX - inset,
			mouth.tile_y * SimConst.TILE_PX - inset,
			mouth.fw * SimConst.TILE_PX + inset * 2.0,
			mouth.fh * SimConst.TILE_PX + inset * 2.0
		)
		_pen.draw_rect(Rect2(_p(rect.position), rect.size), Color(mark.r, mark.g, mark.b, 0.22))
		_pen.draw_rect(Rect2(_p(rect.position), rect.size), mark, false, 3.0 * float(SimConst.VISUAL_SCALE))


func _draw_tutorial_marker() -> void:
	if session == null:
		return
	var lesson = session.get("tutorial")
	if lesson == null:
		return
	var rect: Rect2i = lesson.marker
	if rect.size.x <= 0 or rect.size.y <= 0:
		return
	var px := Rect2(float(rect.position.x) * SimConst.TILE_PX, float(rect.position.y) * SimConst.TILE_PX, float(rect.size.x) * SimConst.TILE_PX, float(rect.size.y) * SimConst.TILE_PX)
	var fill := Color("f0d56a")
	fill.a = 0.34
	_pen.draw_rect(Rect2(_p(px.position), px.size), fill)
	_pen.draw_rect(Rect2(_p(px.position), px.size), Color("f0d56a"), false, 3.0)
	var cx = rect.position.x + rect.size.x / 2
	var cy = rect.position.y + rect.size.y / 2
	_draw_team_flag(_tile_center(cx, cy) + Vector2(0, -36), Color("f0d56a"), 28.0)


func clear_match() -> void:
	sim = null
	seen_rev = -1
	fog_tex = null
	fog_tick = -1
	fog_slot = -1
	for id in _actors.keys():
		var old: Node = _actors[id]
		if is_instance_valid(old):
			old.queue_free()
	_actors.clear()
	_actors_sim = null
	if _ground != null:
		_ground.queue_redraw()
	if _fog_layer != null:
		_fog_layer.queue_redraw()
	if _overlay != null:
		_overlay.queue_redraw()
	if _ghost_layer != null:
		_ghost_layer.queue_redraw()


func _draw_flash_tiles() -> void:
	if session == null or session.flash_tiles.is_empty():
		return
	if Time.get_ticks_msec() / 1000.0 > session.flash_until:
		session.flash_tiles.clear()
		return
	var col = _owner_color(session.local_slot)
	for tile in session.flash_tiles:
		var inset = 3.0 * float(SimConst.VISUAL_SCALE)
		var rect = Rect2(tile.x * SimConst.TILE_PX + inset, tile.y * SimConst.TILE_PX + inset, SimConst.TILE_PX - inset * 2.0, SimConst.TILE_PX - inset * 2.0)
		_pen.draw_rect(Rect2(_p(rect.position), rect.size), Color(col.r, col.g, col.b, 0.35))
		_pen.draw_rect(Rect2(_p(rect.position), rect.size), col, false, 2.0 * float(SimConst.VISUAL_SCALE))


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
		var gate = sim.build_gate(slot, session.build_type)
		var ok: bool = gate == "" and sim.can_place(slot, session.build_type, tile.x, tile.y)
		var col = Color(0.25, 0.8, 0.3, 0.35)
		if not ok:
			col = Color(0.85, 0.2, 0.15, 0.4)
		var rect = Rect2(tile.x * SimConst.TILE_PX, tile.y * SimConst.TILE_PX, b.fw * SimConst.TILE_PX, b.fh * SimConst.TILE_PX)
		_pen.draw_rect(Rect2(_p(rect.position), rect.size), col)
		var spec = sprites.building_spec(session.build_type)
		if not spec.is_empty():
			var tex = sprites.sheet_texture(spec, "idle", _owner_color(slot))
			var scale = sprites.render_scale_of(spec)
			var size = sprites.frame_size_of(spec) * scale
			var pivot = sprites.pivot_of(spec) * scale
			var foot = Vector2((float(tile.x) + float(b.fw) * 0.5) * SimConst.TILE_PX, float(tile.y + b.fh) * SimConst.TILE_PX)
			_pen.draw_texture_rect_region(tex, Rect2(_p(foot - pivot), size), sprites.frame_region(spec, "idle", 0, 0), Color(1, 1, 1, 0.55))
		_pen.draw_rect(Rect2(_p(rect.position), rect.size), Color(1, 1, 1, 0.8), false, 2.0 * float(SimConst.VISUAL_SCALE))
	elif session.arming == "attack" or session.arming == "ai_attack" or session.arming.begins_with("spawn"):
		var tile: Vector2i = session.hover_tile
		var c = _tile_center(tile.x, tile.y)
		var arm = 8.0 * float(SimConst.VISUAL_SCALE)
		var width = 2.0 * float(SimConst.VISUAL_SCALE)
		_pen.draw_line(_p(c + Vector2(-arm, -arm)), _p(c + Vector2(arm, arm)), Color("e23b2f"), width)
		_pen.draw_line(_p(c + Vector2(-arm, arm)), _p(c + Vector2(arm, -arm)), Color("e23b2f"), width)


func _draw_bar(x: float, y: float, w: float, hp: int, hp_max: int) -> void:
	if hp_max <= 0:
		return
	var ratio = clampf(float(hp) / float(hp_max), 0.0, 1.0)
	var at = _p(Vector2(x, y))
	var h = 4.0 * float(SimConst.VISUAL_SCALE)
	_pen.draw_rect(Rect2(at, Vector2(w, h)), Color(0, 0, 0, 0.7))
	var fill = Color("c0392b")
	if ratio > 0.6:
		fill = Color("3d9e4a")
	elif ratio > 0.3:
		fill = Color("d4a017")
	_pen.draw_rect(Rect2(at, Vector2(w * ratio, h)), fill)


func _unit_px(e: SimEntity) -> Vector2:
	var t = 0.0
	if session != null:
		t = clampf(session.alpha, 0.0, 1.0)
	var x = lerpf(float(e.prev_x), float(e.x), t)
	var y = lerpf(float(e.prev_y), float(e.y), t)
	return Vector2(x / float(SimConst.FP) * SimConst.TILE_PX, y / float(SimConst.FP) * SimConst.TILE_PX)


## Living units are drawn 10 px below the sim point so the feet sit on the tile.
## A corpse has to start on that same point, or the body jumps when death begins.
## Buildings and projectiles do not use the nudge.
func _tracked_pos(e: SimEntity) -> Vector2:
	if e.kind == SimEntity.Kind.BUILDING:
		var origin = _building_draw_tile(e)
		return Vector2((origin.x + float(e.fw)) * SimConst.TILE_PX, (origin.y + float(e.fh)) * SimConst.TILE_PX)
	var at = _unit_px(e)
	if e.kind == SimEntity.Kind.UNIT:
		at.y += 10.0 * float(SimConst.VISUAL_SCALE)
		at.y -= _fly_lift(e)
	return at


func _tile_center(tx: int, ty: int) -> Vector2:
	return Vector2((float(tx) + 0.5) * SimConst.TILE_PX, (float(ty) + 0.5) * SimConst.TILE_PX)


func _local_slot() -> int:
	if session != null and session.get("local_slot") != null:
		return int(session.local_slot)
	return 0


func _draw_fog() -> void:
	if sim == null or sim.players.is_empty():
		return
	_ensure_fog_tex()
	if fog_tex == null:
		return
	var dest = Rect2(Vector2.ZERO, Vector2(sim.map_w * SimConst.TILE_PX, sim.map_h * SimConst.TILE_PX))
	_pen.draw_texture_rect(fog_tex, dest, false)


func _ensure_fog_tex() -> void:
	var slot = _local_slot()
	if fog_tex != null and fog_tick == sim.tick and fog_slot == slot and fog_map_w == sim.map_w and fog_map_h == sim.map_h:
		return
	var img = Image.create(sim.map_w, sim.map_h, false, Image.FORMAT_RGBA8)
	for y in sim.map_h:
		for x in sim.map_w:
			var seen = sim.fog_at(slot, x, y)
			if seen == 2:
				img.set_pixel(x, y, Color(0, 0, 0, 0))
			elif seen == 0:
				img.set_pixel(x, y, Color(0.02, 0.025, 0.03, 0.94))
			else:
				img.set_pixel(x, y, Color(0.05, 0.06, 0.07, 0.45))
	if fog_tex == null or fog_tex.get_width() != sim.map_w or fog_tex.get_height() != sim.map_h:
		fog_tex = ImageTexture.create_from_image(img)
	else:
		fog_tex.update(img)
	fog_tick = sim.tick
	fog_slot = slot
	fog_map_w = sim.map_w
	fog_map_h = sim.map_h


func _visible_to_local(e: SimEntity) -> bool:
	if sim == null or sim.players.is_empty():
		return true
	if e.kind == SimEntity.Kind.UNIT and e.in_tunnel:
		return false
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
		if not o.alive or o.owner != slot or o.kind != SimEntity.Kind.UNIT or o.in_tunnel:
			continue
		var dx = o.x - e.x
		var dy = o.y - e.y
		if dx * dx + dy * dy <= reach * reach:
			return true
	return false


func _team_channel(spec: Dictionary) -> String:
	return str(spec.get("team_color", {}).get("channel", "r"))


## Painted and 3D sheets keep their own colours. A small flag is the team mark
## so two humans, or two orcs, can still be told apart.
func _marker_color(owner: int) -> Color:
	var palette = [
		Color("4076c4"), Color("b0302a"), Color("2e8c46"), Color("d4b030"),
		Color("7840a8"), Color("c4702a"), Color("2a96a0"), Color("dcdcdc"),
	]
	if sim == null or owner < 0 or owner >= sim.players.size():
		return palette[0]
	var p = sim.players[owner]
	if int(p.team_r) >= 0:
		return Color(float(p.team_r) / 255.0, float(p.team_g) / 255.0, float(p.team_b) / 255.0)
	return palette[owner % palette.size()]


## Where the pole is planted. A thin spire is not the roof: the first row
## with a real run of paint is. The empty sky above that row shows the grass.
## An optional flag_mount is the spire tip in this frame's source pixels.
## The pole base sits on that point. Construct frames whose spire is still
## short drop the mount onto the paint that is actually there.
func _building_flag_spot(e: SimEntity, spec: Dictionary, anim: String, placed: Dictionary, frame: int = 0) -> Vector2:
	if spec.has("flag_mount"):
		return _building_flag_mount_spot(spec, anim, placed, frame)
	var top: Vector2 = placed["top"]
	var foot: Vector2 = placed["foot"]
	var roof = top.y + _frame_roof(spec, anim, frame) * float(placed["scale"])
	var left = float(e.tile_x) * float(SimConst.TILE_PX)
	var span = float(maxi(e.fw, 1)) * float(SimConst.TILE_PX)
	var x = clampf(foot.x + span * 0.16, left + 10.0, left + span - 12.0)
	return Vector2(x, roof + 4.0)


func _building_flag_mount_spot(spec: Dictionary, anim: String, placed: Dictionary, frame: int) -> Vector2:
	var mount: Array = spec.get("flag_mount", [0, 0])
	var mx = float(mount[0]) if mount.size() > 0 else 0.0
	var my = float(mount[1]) if mount.size() > 1 else 0.0
	if anim == "construct" and not _frame_paint_near(spec, anim, frame, mx, my, 4):
		var tip_y = _frame_tip_near(spec, anim, frame, mx, 8)
		if tip_y >= 0.0:
			my = tip_y
	var scale = float(placed["scale"])
	var top: Vector2 = placed["top"]
	return top + Vector2(mx, my) * scale


func _frame_paint_near(spec: Dictionary, anim: String, frame: int, mx: float, my: float, radius: int) -> bool:
	var tex = sprites.sheet_texture(spec, anim, Color.WHITE)
	if tex == null:
		return false
	var img = tex.get_image()
	var region = sprites.frame_region(spec, anim, 0, frame)
	var x0 = int(region.position.x)
	var y0 = int(region.position.y)
	var w = int(region.size.x)
	var h = int(region.size.y)
	var cx = int(round(mx))
	var cy = int(round(my))
	for dy in range(-radius, radius + 1):
		for dx in range(-radius, radius + 1):
			var xx = cx + dx
			var yy = cy + dy
			if xx < 0 or yy < 0 or xx >= w or yy >= h:
				continue
			if img.get_pixel(x0 + xx, y0 + yy).a > 0.08:
				return true
	return false


func _frame_tip_near(spec: Dictionary, anim: String, frame: int, mx: float, band: int) -> float:
	var key = "%s|%s|%d|tip|%d" % [str(spec.get("id", "")), anim, frame, int(round(mx))]
	if _art_top.has(key):
		return float(_art_top[key])
	var found = -1.0
	var tex = sprites.sheet_texture(spec, anim, Color.WHITE)
	if tex != null:
		var img = tex.get_image()
		var region = sprites.frame_region(spec, anim, 0, frame)
		var x0 = int(region.position.x)
		var y0 = int(region.position.y)
		var w = int(region.size.x)
		var h = int(region.size.y)
		var cx = int(round(mx))
		for yy in h:
			for xx in range(maxi(0, cx - band), mini(w, cx + band + 1)):
				if img.get_pixel(x0 + xx, y0 + yy).a > 0.08:
					found = float(yy)
					break
			if found >= 0.0:
				break
	_art_top[key] = found
	return found


func _frame_roof(spec: Dictionary, anim: String, frame: int = 0) -> float:
	var key = "%s|%s|%d|roof" % [str(spec.get("id", "")), anim, frame]
	if _art_top.has(key):
		return float(_art_top[key])
	var found = _frame_art_top(spec, anim, frame)
	var tex = sprites.sheet_texture(spec, anim, Color.WHITE)
	if tex != null:
		var img = tex.get_image()
		var region = sprites.frame_region(spec, anim, 0, frame)
		var x0 = int(region.position.x)
		var y0 = int(region.position.y)
		var w = int(region.size.x)
		var h = int(region.size.y)
		var need = maxi(6, int(float(w) * 0.06))
		for yy in h:
			var run = 0
			var best = 0
			for xx in w:
				if img.get_pixel(x0 + xx, y0 + yy).a > 0.08:
					run += 1
					if run > best:
						best = run
				else:
					run = 0
			if best >= need:
				found = float(yy)
				break
	_art_top[key] = found
	return found


## At least a 26 px pole. A wider footprint gets a slightly taller flag.
func _building_flag_pole(e: SimEntity) -> float:
	var bulk = clampf(float(e.fw + e.fh) / 5.0, 1.0, 1.4)
	return 26.0 * bulk


func _draw_team_flag(at: Vector2, team: Color, pole_h: float = 13.0) -> void:
	if _pen == null:
		return
	if pole_h > 14.0:
		_draw_building_flag(at, team, pole_h)
		return
	var pole_top = _p(at)
	var pole_bot = _p(at + Vector2(0, 13))
	_pen.draw_line(pole_top, pole_bot, Color(0.05, 0.04, 0.03, 0.95), 2.0)
	var shadow = PackedVector2Array([
		_p(at + Vector2(1, 0)),
		_p(at + Vector2(12, 4)),
		_p(at + Vector2(1, 9)),
	])
	var cloth = PackedVector2Array([
		_p(at + Vector2(2, 1)),
		_p(at + Vector2(10, 4)),
		_p(at + Vector2(2, 8)),
	])
	_pen.draw_colored_polygon(shadow, Color(0, 0, 0, 0.88))
	_pen.draw_colored_polygon(cloth, team)


## House style for the building mark. pole_h is the on-screen pole at zoom 1.
## The body stays the saturated team colour. Light comes from the top left.
func _draw_building_flag(at: Vector2, team: Color, pole_h: float) -> void:
	var k = pole_h / 26.0
	var ink = Color("2b1a12")
	var wood = Color("6b4228")
	var wood_lit = Color("c49262")
	var top = _p(at)
	var bot = _p(at + Vector2(0, pole_h))
	_pen.draw_line(top, bot, ink, 5.0 * k)
	_pen.draw_line(top + Vector2(-0.7 * k, 0), bot + Vector2(-0.7 * k, 0), wood_lit, 1.8 * k)
	_pen.draw_line(top + Vector2(0.8 * k, 0), bot + Vector2(0.8 * k, 0), wood, 1.6 * k)
	# Pennant about 16 by 15 px when the pole is 26.
	var hoist_top = at + Vector2(2.0 * k, 0.4 * k)
	var fly = at + Vector2(16.0 * k, 6.2 * k)
	var hoist_bot = at + Vector2(2.0 * k, 14.6 * k)
	var drop = Vector2(2.0 * k, 2.2 * k)
	_pen.draw_colored_polygon(PackedVector2Array([
		_p(hoist_top + drop), _p(fly + drop), _p(hoist_bot + drop),
	]), Color(ink.r, ink.g, ink.b, 0.4))
	var outline = PackedVector2Array([_p(hoist_top), _p(fly), _p(hoist_bot), _p(hoist_top)])
	_pen.draw_polyline(outline, ink, 2.4 * k)
	_pen.draw_colored_polygon(PackedVector2Array([_p(hoist_top), _p(fly), _p(hoist_bot)]), team)
	var lit = team.lerp(Color(1, 1, 1), 0.38)
	_pen.draw_colored_polygon(PackedVector2Array([
		_p(hoist_top),
		_p(hoist_top.lerp(fly, 0.5)),
		_p(hoist_top.lerp(hoist_bot, 0.45)),
	]), lit)


## Render-only combat picture. Diffs the world once per frame. Nothing here
## is written back into the simulation, and a pop on a hidden tile is not drawn.
func _track_combat(delta: float) -> void:
	if _watch_sim != sim:
		_watch_sim = sim
		_watch.clear()
		_pops.clear()
		_trail.clear()
		_magic_hits.clear()
	_step_pops(delta)
	if sim == null:
		return
	_mark_magic_hits()
	var living := {}
	for e in sim.entities:
		if not e.alive:
			continue
		living[e.id] = true
		var prev = _watch.get(e.id, {})
		if not prev.is_empty():
			_note_combat_change(e, prev)
		if e.kind == SimEntity.Kind.PROJECTILE:
			var style = _shot_style(e)
			if style == "fireball":
				_trail_fireball(e)
			elif style == "boulder":
				_trail_boulder(e)
			elif style == "arrow" or style == "tower" or style == "ballista" or style == "javelin":
				_trail_wind(e)
	for id in _watch.keys():
		if living.has(int(id)):
			continue
		_note_combat_gone(_watch[id])
	var fresh := {}
	for e in sim.entities:
		if e.alive:
			fresh[e.id] = _combat_snap(e)
	_watch = fresh


func _note_combat_change(e: SimEntity, prev: Dictionary) -> void:
	if e.kind == SimEntity.Kind.UNIT and e.hp < int(prev.get("hp", e.hp)):
		if not _magic_hits.has(e.id):
			_emit_blood(_hit_pos(e), e.id)
	if e.kind == SimEntity.Kind.UNIT and _cleric_just_cast(e, prev):
		_emit_cleric_pluses(e)


func _note_combat_gone(prev: Dictionary) -> void:
	var kind = int(prev.get("kind", 0))
	if kind == SimEntity.Kind.UNIT:
		var id = int(prev.get("id", 0))
		if not _magic_hits.has(id):
			_emit_blood(prev.get("hit", Vector2.ZERO), id)
		return
	if kind != SimEntity.Kind.PROJECTILE:
		return
	var buildings = _struck_buildings(prev)
	var heavy = str(prev.get("attack_type", "")) == "siege" or str(prev.get("attack_type", "")) == "magic"
	var magic = str(prev.get("attack_type", "")) == "magic"
	var struck = _shot_impact_point(prev, buildings)
	for row in buildings:
		var at = struck
		if int(row.get("id", -1)) != int(prev.get("target_id", 0)):
			at = _varied_building_row(int(prev.get("id", 0)) * 13 + int(row.get("id", 0)), row)
		_emit_impact(at, heavy, _stone_building(str(row.get("type_id", ""))), int(prev.get("id", 0)))
	if magic:
		_emit_arcane(struck, int(prev.get("id", 0)))
	else:
		_emit_hit_sparks(struck, int(prev.get("id", 0)))


func _cleric_just_cast(e: SimEntity, prev: Dictionary) -> bool:
	if e.type_id.find("cleric") < 0:
		return false
	var was = int(prev.get("attack_cd", 0))
	return e.attack_cd == e.attack_cooldown and e.attack_cd > 0 and was < e.attack_cd


func _emit_cleric_pluses(caster: SimEntity) -> void:
	var best: SimEntity = null
	var best_missing = -1
	var reach = caster.attack_range
	for o in sim.entities:
		if not o.alive or o.kind != SimEntity.Kind.UNIT or o.owner != caster.owner:
			continue
		var row = _watch.get(o.id, {})
		if row.is_empty():
			continue
		var dx = o.x - caster.x
		var dy = o.y - caster.y
		if dx * dx + dy * dy > reach * reach:
			continue
		var missing = int(row.get("hp_max", o.hp_max)) - int(row.get("hp", o.hp))
		if missing <= 0:
			continue
		if best == null or missing > best_missing or (missing == best_missing and o.id < best.id):
			best = o
			best_missing = missing
	if best == null:
		return
	var head = _head_pos(best)
	if not _fx_visible(head):
		return
	# Spaced so three pluses stay three pluses instead of locking into one grid.
	var slots = [Vector2(-20, 2), Vector2(0, -12), Vector2(20, -4)]
	for i in 3:
		var spot: Vector2 = slots[i]
		_push_pop({
			"kind": "plus",
			"x": head.x + spot.x,
			"y": head.y + spot.y,
			"vx": 0.0,
			"vy": -22.0 - float(i) * 6.0,
			"grav": 0.0,
			"age": 0.0,
			"life": 0.8,
			"w": 7.0,
			"h": 3.0,
			"rot": 0.0,
			"spin": 0.0,
			"grow": 1.0,
			"r": 0.45, "g": 0.95, "b": 0.32, "a": 1.0,
		})


func _mark_magic_hits() -> void:
	_magic_hits.clear()
	var living := {}
	for e in sim.entities:
		if e.alive:
			living[e.id] = true
	for id in _watch.keys():
		if living.has(int(id)):
			continue
		var shot: Dictionary = _watch[id]
		if int(shot.get("kind", 0)) != SimEntity.Kind.PROJECTILE:
			continue
		if str(shot.get("attack_type", "")) != "magic":
			continue
		var tid = int(shot.get("target_id", 0))
		if tid != 0:
			_magic_hits[tid] = true
		var splash = int(shot.get("splash", 0))
		if splash <= 0:
			continue
		var sx = int(shot.get("proj_x", 0))
		var sy = int(shot.get("proj_y", 0))
		var reach = splash * splash
		for oid in _watch.keys():
			var row: Dictionary = _watch[oid]
			if int(row.get("kind", 0)) != SimEntity.Kind.UNIT:
				continue
			var dx = int(row.get("x", 0)) - sx
			var dy = int(row.get("y", 0)) - sy
			if dx * dx + dy * dy <= reach:
				_magic_hits[int(oid)] = true


func _struck_buildings(shot: Dictionary) -> Array:
	var hits: Array = []
	var seen := {}
	var tid = int(shot.get("target_id", 0))
	var direct = _building_row(tid)
	if not direct.is_empty():
		hits.append(direct)
		seen[tid] = true
	var splash = int(shot.get("splash", 0))
	var line = bool(shot.get("line_attack", false))
	if splash <= 0 and not line:
		return hits
	for id in _watch.keys():
		var row: Dictionary = _watch[id]
		if int(row.get("kind", 0)) != SimEntity.Kind.BUILDING or seen.has(int(id)):
			continue
		if not _building_was_hurt(int(id), row):
			continue
		if not _shot_reaches_building(shot, row):
			continue
		hits.append(row)
		seen[int(id)] = true
	return hits


func _building_row(id: int) -> Dictionary:
	if id == 0:
		return {}
	var live = sim.entity_by_id(id)
	if live != null and live.alive and live.kind == SimEntity.Kind.BUILDING:
		return _combat_snap(live)
	var row = _watch.get(id, {})
	if row.is_empty() or int(row.get("kind", 0)) != SimEntity.Kind.BUILDING:
		return {}
	return row


func _building_was_hurt(id: int, row: Dictionary) -> bool:
	var live = sim.entity_by_id(id)
	if live == null or not live.alive:
		return true
	return live.kind == SimEntity.Kind.BUILDING and live.hp < int(row.get("hp", live.hp))


func _shot_reaches_building(shot: Dictionary, row: Dictionary) -> bool:
	var splash = int(shot.get("splash", 0))
	if splash > 0:
		var dx = int(row.get("x", 0)) - int(shot.get("proj_x", 0))
		var dy = int(row.get("y", 0)) - int(shot.get("proj_y", 0))
		if dx * dx + dy * dy <= splash * splash:
			return true
	if not bool(shot.get("line_attack", false)):
		return false
	var x0 = int(shot.get("x", 0)) / SimConst.FP
	var y0 = int(shot.get("y", 0)) / SimConst.FP
	var x1 = int(shot.get("proj_x", 0)) / SimConst.FP
	var y1 = int(shot.get("proj_y", 0)) / SimConst.FP
	var tx = int(row.get("tile_x", 0))
	var ty = int(row.get("tile_y", 0))
	var fw = maxi(1, int(row.get("fw", 1)))
	var fh = maxi(1, int(row.get("fh", 1)))
	var steps = maxi(1, maxi(absi(x1 - x0), absi(y1 - y0)))
	for i in steps + 1:
		var u = float(i) / float(steps)
		var sx = int(round(lerpf(float(x0), float(x1), u)))
		var sy = int(round(lerpf(float(y0), float(y1), u)))
		if sx >= tx and sy >= ty and sx < tx + fw and sy < ty + fh:
			return true
	return false


func _building_strike(row: Dictionary, from: Vector2) -> Vector2:
	var tile = float(SimConst.TILE_PX)
	var x0 = float(row.get("tile_x", 0)) * tile
	var y0 = float(row.get("tile_y", 0)) * tile
	var x1 = x0 + float(maxi(1, int(row.get("fw", 1)))) * tile
	var y1 = y0 + float(maxi(1, int(row.get("fh", 1)))) * tile
	var px = clampf(from.x, x0, x1)
	var py = clampf(from.y, y0, y1)
	var center = Vector2((x0 + x1) * 0.5, (y0 + y1) * 0.5)
	var dir = center - Vector2(px, py)
	if dir.length() < 1.0:
		dir = Vector2(0, -1)
	else:
		dir = dir.normalized()
	return Vector2(px, py) + dir * 8.0


func _arcane_point(shot: Dictionary, buildings: Array) -> Vector2:
	var tid = int(shot.get("target_id", 0))
	for row in buildings:
		if int(row.get("id", -1)) == tid:
			return _building_strike(row, shot.get("body", Vector2.ZERO))
	if not buildings.is_empty():
		return _building_strike(buildings[0], shot.get("body", Vector2.ZERO))
	var live = sim.entity_by_id(tid) if tid != 0 else null
	if live != null and live.alive and live.kind == SimEntity.Kind.UNIT:
		return _hit_pos(live)
	var row = _watch.get(tid, {})
	if not row.is_empty() and int(row.get("kind", 0)) == SimEntity.Kind.UNIT:
		return row.get("hit", Vector2.ZERO)
	return _fp_to_px(int(shot.get("proj_x", 0)), int(shot.get("proj_y", 0)))


func _stone_building(type_id: String) -> bool:
	if sim == null or type_id == "":
		return false
	var data = sim.lib.building(type_id)
	return data != null and int(data.stone) > 0


func _wizard_shot(e: SimEntity) -> bool:
	# Battlemages, shamans, and the arcane spires. Their shot is magic.
	return e.attack_type == "magic"


func _emit_blood(at: Vector2, salt: int) -> void:
	if not _fx_visible(at):
		return
	for i in 26:
		var u = _fx_u(salt * 41 + i * 19 + sim.tick)
		var u2 = _fx_u(salt * 7 + i * 23 + 3)
		var ang = u * TAU
		var splat = i >= 18
		var spd = (28.0 + u2 * 36.0) if splat else (95.0 + u2 * 120.0)
		var tone = 0.72 + u2 * 0.28
		_push_pop({
			"kind": "blood",
			"x": at.x,
			"y": at.y,
			"vx": cos(ang) * spd,
			"vy": sin(ang) * spd * 0.65 - (16.0 if splat else 40.0),
			"grav": 140.0 if splat else 220.0,
			"age": 0.0,
			"life": 0.42 + u * 0.08,
			"w": 9.0 + u2 * 4.0 if splat else 5.0 + u2 * 3.0,
			"h": 7.0 if splat else 4.0 + u * 2.0,
			"rot": ang * 0.25,
			"spin": (u2 - 0.5) * 4.0,
			"grow": 1.0,
			"r": tone, "g": 0.04 + u2 * 0.06, "b": 0.04, "a": 1.0,
		})


func _emit_hit_sparks(at: Vector2, salt: int) -> void:
	if not _fx_visible(at):
		return
	_push_pop({
		"kind": "flash",
		"x": at.x, "y": at.y,
		"vx": 0.0, "vy": 0.0, "grav": 0.0,
		"age": 0.0, "life": 0.12,
		"w": 3.0, "h": 13.0,
		"rot": 0.0, "spin": 0.0, "grow": 1.0,
		"r": 1.0, "g": 0.96, "b": 0.82, "a": 1.0,
	})
	for i in 10:
		var u = _fx_u(salt * 19 + i * 7 + 2)
		var ang = u * TAU
		var spd = 70.0 + u * 130.0
		_push_pop({
			"kind": "spark",
			"x": at.x, "y": at.y,
			"vx": cos(ang) * spd,
			"vy": sin(ang) * spd * 0.7 - 20.0,
			"grav": 60.0,
			"age": 0.0,
			"life": 0.16 + u * 0.08,
			"w": 6.0 + u * 3.0,
			"h": 2.2,
			"rot": ang,
			"spin": 0.0,
			"grow": 1.0,
			"r": 1.0, "g": 0.92, "b": 0.55, "a": 1.0,
		})


func _emit_impact(at: Vector2, heavy: bool, stone: bool, salt: int) -> void:
	if not _fx_visible(at):
		return
	var chips = 30 if heavy else 20
	var dusts = 14 if heavy else 9
	var sparks = 22 if heavy else 14
	var kick = 1.45 if heavy else 1.2
	for i in chips:
		var u = _fx_u(salt * 43 + i * 11 + 1)
		var u2 = _fx_u(salt * 9 + i * 27 + 8)
		var ang = u * TAU
		var spd = (100.0 + u2 * 120.0) * kick
		var col = _chip_color(stone, u2)
		if u > 0.65:
			col = Color(0.96, 0.9, 0.72) if not stone else Color(0.94, 0.93, 0.88)
		_push_pop({
			"kind": "chip",
			"x": at.x, "y": at.y,
			"vx": cos(ang) * spd,
			"vy": sin(ang) * spd * 0.55 - 48.0 * kick,
			"grav": 220.0,
			"age": 0.0,
			"life": 0.4 + u * 0.12,
			"w": 5.0 + u2 * 4.0,
			"h": 3.0 + u * 2.0,
			"rot": ang,
			"spin": (u2 - 0.5) * 14.0,
			"grow": 1.0,
			"r": col.r, "g": col.g, "b": col.b, "a": 1.0,
		})
	for i in dusts:
		var u = _fx_u(salt * 17 + i * 13 + 4)
		var ang = u * TAU
		var col = Color(0.62, 0.6, 0.56) if stone else Color(0.62, 0.5, 0.32)
		_push_pop({
			"kind": "dust",
			"x": at.x, "y": at.y,
			"vx": cos(ang) * (18.0 + u * 22.0),
			"vy": -16.0 - u * 20.0,
			"grav": -12.0,
			"age": 0.0,
			"life": 0.34 + u * 0.12,
			"w": 7.0 + u * 5.0,
			"h": 6.0,
			"rot": 0.0,
			"spin": 0.0,
			"grow": 1.8,
			"r": col.r, "g": col.g, "b": col.b, "a": 0.55,
		})
	for i in sparks:
		var u = _fx_u(salt * 23 + i * 31 + 6)
		var ang = u * TAU
		var spd = (70.0 + u * 110.0) * kick
		_push_pop({
			"kind": "spark",
			"x": at.x, "y": at.y,
			"vx": cos(ang) * spd,
			"vy": sin(ang) * spd * 0.65 - 40.0,
			"grav": 90.0,
			"age": 0.0,
			"life": 0.32 + u * 0.1,
			"w": 6.0 + u * 4.0,
			"h": 2.5,
			"rot": ang,
			"spin": 0.0,
			"grow": 1.0,
			"r": 1.0, "g": 0.86, "b": 0.45, "a": 1.0,
		})


func _chip_color(stone: bool, u: float) -> Color:
	if stone:
		return Color(0.62 + u * 0.28, 0.6 + u * 0.26, 0.55 + u * 0.22)
	# Pale splinters, so they read on a dark timber wall.
	return Color(0.72 + u * 0.22, 0.48 + u * 0.22, 0.18 + u * 0.08)


func _emit_arcane(at: Vector2, salt: int) -> void:
	if not _fx_visible(at):
		return
	_push_pop({
		"kind": "flash",
		"x": at.x, "y": at.y,
		"vx": 0.0, "vy": 0.0, "grav": 0.0,
		"age": 0.0, "life": 0.22,
		"w": 14.0, "h": 30.0,
		"rot": 0.0, "spin": 0.0, "grow": 1.0,
		"r": 0.85, "g": 0.95, "b": 1.0, "a": 1.0,
	})
	_push_pop({
		"kind": "ring",
		"x": at.x, "y": at.y,
		"vx": 0.0, "vy": 0.0, "grav": 0.0,
		"age": 0.0, "life": 0.32,
		"w": 10.0, "h": 46.0,
		"rot": 0.0, "spin": 0.0, "grow": 1.0,
		"r": 0.4, "g": 0.78, "b": 1.0, "a": 1.0,
	})
	for i in 16:
		var u = _fx_u(salt * 37 + i * 15 + 2)
		var ang = float(i) / 16.0 * TAU + u * 0.2
		var spd = 60.0 + u * 150.0
		_push_pop({
			"kind": "spark",
			"x": at.x, "y": at.y,
			"vx": cos(ang) * spd,
			"vy": sin(ang) * spd * 0.85 - 10.0,
			"grav": 40.0,
			"age": 0.0,
			"life": 0.28 + u * 0.1,
			"w": 7.0 + u * 4.0,
			"h": 2.5,
			"rot": ang,
			"spin": 0.0,
			"grow": 1.0,
			"r": 0.55 + u * 0.45, "g": 0.82, "b": 1.0, "a": 1.0,
		})


func _trail_fireball(e: SimEntity) -> void:
	var pose = _projectile_pose(e)
	var pos: Vector2 = pose["pos"]
	if not _fx_visible(pos):
		return
	var row = _trail.get(e.id, {})
	var last: Vector2 = row.get("pos", pos)
	if last.distance_to(pos) < 5.0 and not row.is_empty():
		return
	var dir = pos - last
	if dir.length() < 0.5:
		dir = Vector2.RIGHT.rotated(float(pose["rot"]))
	else:
		dir = dir.normalized()
	_trail[e.id] = {"pos": pos}
	for i in 4:
		var u = _fx_u(e.id * 19 + i * 11 + sim.tick)
		var side = Vector2(-dir.y, dir.x) * (u - 0.5) * 8.0
		_push_pop({
			"kind": "flame",
			"x": pos.x - dir.x * (8.0 + float(i) * 5.0) + side.x,
			"y": pos.y - dir.y * (8.0 + float(i) * 5.0) + side.y,
			"vx": -dir.x * (12.0 + u * 14.0),
			"vy": -dir.y * (12.0 + u * 14.0) - 6.0,
			"grav": -8.0,
			"age": 0.0,
			"life": 0.4 + u * 0.08,
			"w": 5.0 + u * 3.0,
			"h": 4.0,
			"rot": 0.0,
			"spin": 0.0,
			"grow": 0.7,
			"r": 0.35 + u * 0.4, "g": 0.7 + u * 0.2, "b": 1.0, "a": 0.95,
		})


func _trail_wind(e: SimEntity) -> void:
	var pose = _projectile_pose(e)
	var pos: Vector2 = pose["pos"]
	if not _fx_visible(pos):
		return
	if not _trail_due(e.id, pos, 7.0):
		return
	var dir = Vector2.RIGHT.rotated(float(pose["rot"]))
	_push_pop({
		"kind": "dust",
		"x": pos.x - dir.x * 12.0,
		"y": pos.y - dir.y * 12.0,
		"vx": -dir.x * 8.0,
		"vy": -dir.y * 8.0,
		"grav": 0.0,
		"age": 0.0,
		"life": 0.16,
		"w": 3.0,
		"h": 2.0,
		"rot": 0.0,
		"spin": 0.0,
		"grow": 1.4,
		"r": 0.86, "g": 0.88, "b": 0.82, "a": 0.35,
	})


func _trail_boulder(e: SimEntity) -> void:
	var pose = _projectile_pose(e)
	var pos: Vector2 = pose["pos"]
	if not _fx_visible(pos):
		return
	if not _trail_due(e.id, pos, 6.0):
		return
	var dir = Vector2.RIGHT.rotated(float(pose["rot"]))
	for i in 2:
		var u = _fx_u(e.id * 11 + i * 7 + sim.tick)
		var side = Vector2(-dir.y, dir.x) * (u - 0.5) * 6.0
		_push_pop({
			"kind": "dust" if i == 0 else "chip",
			"x": pos.x - dir.x * (10.0 + float(i) * 6.0) + side.x,
			"y": pos.y - dir.y * (10.0 + float(i) * 6.0) + side.y,
			"vx": -dir.x * 14.0,
			"vy": -dir.y * 10.0,
			"grav": 30.0,
			"age": 0.0,
			"life": 0.32 + u * 0.08,
			"w": 5.0 + u * 3.0,
			"h": 3.0,
			"rot": u * TAU,
			"spin": 2.0,
			"grow": 1.5,
			"r": 0.55, "g": 0.48, "b": 0.36, "a": 0.55,
		})


func _trail_due(id: int, pos: Vector2, gap: float) -> bool:
	var row = _trail.get(id, {})
	var last: Vector2 = row.get("pos", pos)
	if not row.is_empty() and last.distance_to(pos) < gap:
		return false
	_trail[id] = {"pos": pos}
	return true


func _draw_fireball(e: SimEntity) -> void:
	var pose = _projectile_pose(e)
	var pos: Vector2 = pose["pos"]
	if not _fx_visible(pos):
		return
	var at = _p(pos)
	var src = _fp_to_px(e.proj_sx, e.proj_sy)
	var back_dir = src - pos
	if back_dir.length() < 1.0:
		back_dir = Vector2.LEFT.rotated(float(pose["rot"]))
	else:
		back_dir = back_dir.normalized()
	var flick = 0.9 + 0.1 * sin(float(Time.get_ticks_msec()) * 0.02 + float(e.id))
	for i in 5:
		var back = at + back_dir * (8.0 + float(i) * 6.0)
		var rad = (7.5 - float(i) * 1.1) * flick
		var alpha = 0.7 - float(i) * 0.1
		_pen.draw_circle(back, rad, Color(0.15, 0.4, 1.0, alpha))
		_pen.draw_circle(back, maxf(1.5, rad * 0.4), Color(0.7, 0.9, 1.0, alpha))
	_pen.draw_circle(at, 7.0 * flick, Color(0.25, 0.62, 1.0, 1.0))
	_pen.draw_circle(at, 4.0 * flick, Color(0.82, 0.96, 1.0, 1.0))
	_pen.draw_rect(Rect2(at - Vector2(2, 2), Vector2(4, 4)), Color(1, 1, 1, 1))


func _draw_fireball_glow(e: SimEntity) -> void:
	var pose = _projectile_pose(e)
	var pos: Vector2 = pose["pos"]
	if not _fx_visible(pos):
		return
	var at = _p(pos)
	var flick = 0.86 + 0.14 * sin(float(Time.get_ticks_msec()) * 0.02 + float(e.id))
	_pen.draw_circle(at, 18.0 * flick, Color(0.2, 0.45, 1.0, 0.55))
	_pen.draw_circle(at, 11.0 * flick, Color(0.45, 0.75, 1.0, 0.8))


func _step_pops(delta: float) -> void:
	var dt = clampf(delta, 0.0, 0.05)
	var kept: Array = []
	for pop in _pops:
		var age = float(pop["age"]) + dt
		if age >= float(pop["life"]):
			continue
		pop["age"] = age
		pop["x"] = float(pop["x"]) + float(pop["vx"]) * dt
		pop["y"] = float(pop["y"]) + float(pop["vy"]) * dt
		pop["vy"] = float(pop["vy"]) + float(pop["grav"]) * dt
		pop["rot"] = float(pop["rot"]) + float(pop["spin"]) * dt
		kept.append(pop)
	_pops = kept


func _draw_pops() -> void:
	if _pen == null:
		return
	for pop in _pops:
		var at = Vector2(float(pop["x"]), float(pop["y"]))
		if not _fx_visible(at):
			continue
		var t = clampf(float(pop["age"]) / maxf(0.001, float(pop["life"])), 0.0, 1.0)
		var alpha = float(pop["a"]) * (1.0 - t)
		if alpha <= 0.02:
			continue
		var kind = str(pop["kind"])
		var col = Color(float(pop["r"]), float(pop["g"]), float(pop["b"]), alpha)
		if kind == "plus":
			_draw_plus(_p(at), float(pop["w"]), alpha)
		elif kind == "flash":
			var rad = lerpf(float(pop["w"]), float(pop["h"]), t)
			_pen.draw_circle(_p(at), rad, Color(float(pop["r"]), float(pop["g"]), float(pop["b"]), alpha * 0.9))
			_pen.draw_circle(_p(at), rad * 0.45, Color(1.0, 1.0, 1.0, alpha))
		elif kind == "ring":
			var rad = lerpf(float(pop["w"]), float(pop["h"]), t)
			_pen.draw_arc(_p(at), rad, 0.0, TAU, 32, Color(col.r, col.g, col.b, alpha), 3.5)
		elif kind == "dust":
			var grow = lerpf(1.0, float(pop["grow"]), t)
			var w = float(pop["w"]) * grow
			_pen.draw_rect(Rect2(_p(at) - Vector2(w, w) * 0.5, Vector2(w, w)), col)
		elif kind == "flame":
			var rad = float(pop["w"]) * lerpf(1.0, float(pop["grow"]), t)
			_pen.draw_circle(_p(at), rad, col)
			_pen.draw_circle(_p(at), maxf(1.0, rad * 0.4), Color(0.9, 0.97, 1.0, alpha))
		else:
			var w = float(pop["w"])
			var h = float(pop["h"])
			_pen.draw_set_transform(_p(at), float(pop["rot"]), Vector2.ONE)
			_pen.draw_rect(Rect2(Vector2(-w, -h) * 0.5, Vector2(w, h)), col)
			if kind == "spark":
				_pen.draw_rect(Rect2(Vector2(-1, -1), Vector2(2, 2)), Color(1, 1, 0.9, alpha))
			_pen.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)


func _draw_plus(at: Vector2, arm: float, alpha: float) -> void:
	var thick = 3.0
	_pen.draw_rect(Rect2(at.x - arm - 1.0, at.y - thick * 0.5 - 1.0, arm * 2.0 + 2.0, thick + 2.0), Color(0.02, 0.16, 0.04, alpha))
	_pen.draw_rect(Rect2(at.x - thick * 0.5 - 1.0, at.y - arm - 1.0, thick + 2.0, arm * 2.0 + 2.0), Color(0.02, 0.16, 0.04, alpha))
	_pen.draw_rect(Rect2(at.x - arm, at.y - thick * 0.5, arm * 2.0, thick), Color(0.4, 0.95, 0.32, alpha))
	_pen.draw_rect(Rect2(at.x - thick * 0.5, at.y - arm, thick, arm * 2.0), Color(0.4, 0.95, 0.32, alpha))
	_pen.draw_rect(Rect2(at.x - thick * 0.5, at.y - thick * 0.5, thick, thick), Color(0.9, 1.0, 0.85, alpha))


func _push_pop(pop: Dictionary) -> void:
	if _pops.size() > 480:
		_pops.pop_front()
	_pops.append(pop)


func combat_count(kind: String) -> int:
	var n = 0
	for pop in _pops:
		if str(pop.get("kind", "")) == kind:
			n += 1
	return n


func combat_peak_age(kind: String) -> float:
	var best = -1.0
	for pop in _pops:
		if str(pop.get("kind", "")) != kind:
			continue
		best = maxf(best, float(pop.get("age", 0.0)))
	return best


func _combat_snap(e: SimEntity) -> Dictionary:
	var hit = _tracked_pos(e)
	var body = hit
	if e.kind == SimEntity.Kind.UNIT:
		hit = _hit_pos(e)
		body = hit
	elif e.kind == SimEntity.Kind.PROJECTILE:
		body = _projectile_pose(e)["pos"]
		hit = body
	elif e.kind == SimEntity.Kind.BUILDING:
		body = Vector2((float(e.tile_x) + float(e.fw) * 0.5) * SimConst.TILE_PX, (float(e.tile_y) + float(e.fh) * 0.5) * SimConst.TILE_PX)
		hit = body
	return {
		"id": e.id,
		"kind": e.kind,
		"type_id": e.type_id,
		"hp": e.hp,
		"hp_max": e.hp_max,
		"attack_cd": e.attack_cd,
		"attack_type": e.attack_type,
		"target_id": e.target_id,
		"splash": e.splash,
		"line_attack": e.line_attack,
		"role": e.role,
		"x": e.x,
		"y": e.y,
		"proj_x": e.proj_x,
		"proj_y": e.proj_y,
		"tile_x": e.tile_x,
		"tile_y": e.tile_y,
		"fw": e.fw,
		"fh": e.fh,
		"hit": hit,
		"body": body,
	}


func _hit_pos(e: SimEntity) -> Vector2:
	return _unit_px(e) + Vector2(0, -28.0 - _fly_lift(e))


func _head_pos(e: SimEntity) -> Vector2:
	return _unit_px(e) + Vector2(0, -78.0 - _fly_lift(e))


func _fp_to_px(x: int, y: int) -> Vector2:
	return Vector2(float(x) / float(SimConst.FP) * SimConst.TILE_PX, float(y) / float(SimConst.FP) * SimConst.TILE_PX)


func _fx_visible(at: Vector2) -> bool:
	if sim == null or sim.players.is_empty():
		return true
	var tx = int(floor(at.x / float(SimConst.TILE_PX)))
	var ty = int(floor(at.y / float(SimConst.TILE_PX)))
	return sim.fog_at(_local_slot(), tx, ty) == 2


func _fx_u(n: int) -> float:
	var x = n & 0x7fffffff
	if x == 0:
		x = 1
	x = (x ^ (x << 13)) & 0x7fffffff
	x = (x ^ (x >> 17)) & 0x7fffffff
	x = (x ^ (x << 5)) & 0x7fffffff
	return float(x % 10000) / 9999.0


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


class GroundLayer:
	extends Node2D
	var view: WorldView

	func _draw() -> void:
		if view != null and view.sim != null:
			view._paint_ground(self)


class FogLayer:
	extends Node2D
	var view: WorldView

	func _draw() -> void:
		if view != null and view.sim != null:
			view._paint_fog(self)


class OverlayLayer:
	extends Node2D
	var view: WorldView

	func _draw() -> void:
		if view != null and view.sim != null:
			view._paint_overlay(self)


class GhostLayer:
	extends Node2D
	var view: WorldView

	func _draw() -> void:
		if view != null and view.sim != null:
			view._paint_ghost(self)


class GlowNode:
	extends Node2D
	var view: WorldView
	var entity_id: int = -1

	func _draw() -> void:
		if view != null:
			view._paint_glow(self, entity_id)


class ChromeNode:
	extends Node2D
	var view: WorldView
	var entity_id: int = -1

	func _draw() -> void:
		if view != null:
			view._paint_chrome(self, entity_id)


class ActorNode:
	extends Node2D
	var view: WorldView
	var entity_id: int = -1
	var glow: GlowNode
	var chrome: ChromeNode

	func _ready() -> void:
		glow = GlowNode.new()
		glow.view = view
		glow.entity_id = entity_id
		glow.z_index = 1
		var mat := CanvasItemMaterial.new()
		mat.blend_mode = CanvasItemMaterial.BLEND_MODE_ADD
		glow.material = mat
		add_child(glow)
		chrome = ChromeNode.new()
		chrome.view = view
		chrome.entity_id = entity_id
		chrome.z_index = 2
		add_child(chrome)

	func _draw() -> void:
		if view != null:
			view._paint_actor(self, entity_id)


class RubbleNode:
	extends Node2D
	var view: WorldView
	var uid: int = -1

	func _draw() -> void:
		if view != null:
			view._paint_rubble(self, uid)
