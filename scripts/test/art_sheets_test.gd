class_name ArtSheetsTest
extends RefCounted

## Painted and 3D sheets stay on screen, and they are not recolored by the team mask.

const UPGRADED := [
	"human_shieldman", "human_peasant", "human_longbowman",
	"orc_ravager", "orc_drudge", "orc_axe_thrower",
	"goblin_grubber", "goblin_cutter", "goblin_slinger", "goblin_gasbag",
	"elf_grovetender", "elf_bladedancer", "elf_sylvan_archer", "elf_stagrider",
	"dwarf_delver", "dwarf_ironshield", "dwarf_arbalester", "dwarf_bombardier",
	"human_town_hall", "human_barracks", "human_farm", "human_archery",
	"orc_town_hall", "orc_barracks", "orc_farm", "orc_archery",
	"goblin_town_hall", "goblin_barracks", "goblin_farm", "goblin_market",
	"elf_town_hall", "elf_barracks", "elf_farm", "elf_market",
	"dwarf_town_hall", "dwarf_barracks", "dwarf_farm", "dwarf_market",
]

## Human, Orc, Goblin, Elf, and Dwarf idle, walk, and actions are 2x sheets at render_scale 1.
## Walk, attack, and death cells may differ from idle. The pivot is that
## cell's ground point, drawn at scale 1, so the foot does not move.
## human_trebuchet and orc_war_wagon are art-only sheets. They are checked
## here and are not units in data/units.json.
const ROSTER := [
	"human_peasant", "human_shieldman", "human_halberdier", "human_longbowman",
	"human_knight", "human_battlemage", "human_cleric", "human_ballista",
	"human_bannerguard", "human_mangonel", "human_battering_ram", "human_trebuchet",
	"orc_drudge", "orc_ravager", "orc_spearbiter", "orc_axe_thrower",
	"orc_boar_rider", "orc_bone_shaman", "orc_war_drummer", "orc_spike_launcher",
	"orc_ogre_brute", "orc_rock_hurler", "orc_skullram", "orc_war_wagon",
	"goblin_grubber", "goblin_cutter", "goblin_prodder", "goblin_slinger",
	"goblin_wolf_rider", "goblin_hexer", "goblin_stitcher", "goblin_boom_barrel",
	"goblin_junk_lobber", "goblin_repeater", "goblin_gasbag",
	"elf_grovetender", "elf_bladedancer", "elf_thornwarden", "elf_sylvan_archer",
	"elf_stagrider", "elf_starweaver", "elf_dawnsinger", "elf_rootbreaker",
	"elf_thornspitter", "elf_glaive_thrower", "elf_shadow_ranger",
	"dwarf_delver", "dwarf_ironshield", "dwarf_pikeguard", "dwarf_arbalester",
	"dwarf_ramrider", "dwarf_runesmith", "dwarf_brewmaster", "dwarf_iron_ram",
	"dwarf_trebuchet", "dwarf_battery", "dwarf_bombardier",
]

## Siege v2 cells, as width, height, pivot x, pivot y. These replace the
## shared 128×128 cart at pivot [64, 100].
const SIEGE_CELLS := {
	"human_battering_ram": {
		"idle": [120, 128, 60, 88],
		"walk": [120, 128, 60, 88],
		"attack": [152, 140, 76, 89],
		"death": [180, 168, 90, 100],
	},
	"human_mangonel": {
		"idle": [164, 148, 82, 92],
		"walk": [164, 152, 82, 94],
		"attack": [164, 160, 82, 100],
		"death": [204, 180, 102, 113],
	},
	"human_ballista": {
		"idle": [96, 104, 48, 68],
		"walk": [100, 104, 50, 69],
		"attack": [156, 132, 78, 86],
		"death": [160, 144, 80, 77],
	},
	"orc_skullram": {
		"idle": [128, 128, 64, 85],
		"walk": [128, 128, 64, 84],
		"attack": [156, 140, 78, 85],
		"death": [164, 164, 82, 96],
	},
	"orc_rock_hurler": {
		"idle": [152, 132, 76, 90],
		"walk": [156, 132, 78, 91],
		"attack": [128, 132, 64, 92],
		"death": [164, 156, 82, 88],
	},
	"orc_spike_launcher": {
		"idle": [104, 104, 52, 67],
		"walk": [108, 104, 54, 68],
		"attack": [168, 140, 84, 91],
		"death": [168, 148, 84, 77],
	},
	"human_trebuchet": {
		"idle": [160, 152, 80, 85],
		"walk": [160, 152, 80, 86],
		"attack": [160, 220, 80, 154],
		"death": [252, 216, 126, 134],
	},
	"orc_war_wagon": {
		"idle": [108, 124, 54, 82],
		"walk": [112, 124, 56, 83],
		"attack": [116, 124, 58, 81],
		"death": [168, 164, 84, 96],
	},
}

## Enlarged Orc foot cells: idle/walk width, height, pivot x, pivot y, chrome_scale.
## Attack and death keep their own cells; those are checked against the sheet size.
const ORC_FOOT := {
	"orc_drudge": [80, 104, 40, 77, 1.475],
	"orc_ravager": [184, 168, 89, 112, 1.475],
	"orc_spearbiter": [136, 176, 68, 134, 1.475],
	"orc_axe_thrower": [120, 128, 57, 89, 1.475],
	"orc_bone_shaman": [104, 144, 50, 113, 1.475],
	"orc_war_drummer": [112, 128, 55, 93, 1.475],
	"orc_ogre_brute": [136, 176, 66, 128, 1.967],
}

## Goblin idle/walk cells: width, height, pivot x, pivot y, chrome_scale.
## Attack, death, work, and carry keep their own cells; those are checked
## against the sheet size in the roster pass.
const GOBLIN_FOOT := {
	"goblin_grubber": [120, 104, 60, 68, 0.95],
	"goblin_cutter": [96, 96, 45, 71, 0.95],
	"goblin_prodder": [112, 120, 56, 98, 0.95],
	"goblin_slinger": [96, 88, 48, 69, 0.95],
	"goblin_wolf_rider": [128, 120, 64, 86, 1.1],
	"goblin_hexer": [88, 104, 43, 79, 0.95],
	"goblin_stitcher": [88, 96, 43, 70, 0.95],
	"goblin_boom_barrel": [88, 96, 42, 74, 1.0],
	"goblin_junk_lobber": [96, 112, 47, 71, 1.15],
	"goblin_repeater": [96, 104, 45, 67, 1.0],
	"goblin_gasbag": [112, 112, 55, 95, 1.1],
}

## Elf idle/walk cells: width, height, pivot x, pivot y, chrome_scale.
## Attack, death, work, and carry keep their own cells; those are checked
## against the sheet size in the roster pass.
const ELF_FOOT := {
	"elf_grovetender": [104, 120, 50, 96, 0.95],
	"elf_bladedancer": [128, 112, 63, 80, 1.0],
	"elf_thornwarden": [120, 128, 57, 109, 1.0],
	"elf_sylvan_archer": [104, 104, 49, 76, 0.95],
	"elf_stagrider": [160, 152, 78, 116, 1.15],
	"elf_starweaver": [112, 128, 56, 104, 1.0],
	"elf_dawnsinger": [72, 96, 33, 73, 1.0],
	"elf_rootbreaker": [120, 128, 59, 93, 1.2],
	"elf_thornspitter": [104, 120, 49, 78, 1.15],
	"elf_glaive_thrower": [128, 112, 63, 79, 1.15],
	"elf_shadow_ranger": [112, 104, 53, 80, 1.0],
}

## Dwarf idle/walk cells: width, height, pivot x, pivot y, chrome_scale.
## Attack, death, work, and carry keep their own cells; those are checked
## against the sheet size in the roster pass.
const DWARF_FOOT := {
	"dwarf_delver": [104, 104, 49, 79, 0.95],
	"dwarf_ironshield": [96, 96, 48, 70, 0.95],
	"dwarf_pikeguard": [120, 128, 60, 103, 0.95],
	"dwarf_arbalester": [80, 88, 40, 63, 0.95],
	"dwarf_ramrider": [112, 120, 56, 91, 1.1],
	"dwarf_runesmith": [96, 112, 46, 89, 0.95],
	"dwarf_brewmaster": [80, 88, 39, 63, 0.95],
	"dwarf_iron_ram": [104, 120, 52, 80, 1.15],
	"dwarf_trebuchet": [96, 112, 48, 79, 1.15],
	"dwarf_battery": [104, 112, 52, 72, 1.05],
	"dwarf_bombardier": [88, 88, 42, 66, 1.05],
}

const DIRS := ["s", "sw", "w", "nw", "n", "ne", "e", "se"]


func run() -> int:
	var lib = SpriteLib.new()
	lib.load_all()
	var failed = false
	for id in UPGRADED:
		var spec = lib.unit_spec(id)
		if spec.is_empty():
			spec = lib.building_spec(id)
		if spec.is_empty():
			print("ART FAIL missing spec ", id)
			failed = true
			continue
		if str(spec.get("team_color", {}).get("channel", "")) != "none":
			print("ART FAIL channel ", id)
			failed = true
		var anims: Dictionary = spec.get("animations", {})
		for anim_name in anims.keys():
			var info: Dictionary = anims[anim_name]
			var path = str(info.get("file", ""))
			if not FileAccess.file_exists(path):
				print("ART FAIL file ", id, " ", anim_name, " ", path)
				failed = true
				continue
			var loaded = load(path)
			if not loaded is Texture2D:
				print("ART FAIL import ", path)
				failed = true
				continue
			var disk = (loaded as Texture2D).get_image()
			var red = lib.sheet_texture(spec, anim_name, Color.RED)
			var blue = lib.sheet_texture(spec, anim_name, Color.BLUE)
			if red == null or blue == null:
				print("ART FAIL texture ", id, " ", anim_name)
				failed = true
				continue
			if not _same(red.get_image(), blue.get_image()):
				print("ART FAIL tint ", id, " ", anim_name)
				failed = true
			if not _same(red.get_image(), disk):
				print("ART FAIL pixels ", id, " ", anim_name)
				failed = true
			var size = lib.frame_size_of(spec, anim_name)
			var expect_w = int(size.x) * int(info.get("frames", 1))
			var expect_h = int(size.y) * spec.get("directions", ["s"]).size()
			if red.get_width() != expect_w or red.get_height() != expect_h:
				print("ART FAIL size ", id, " ", anim_name, " ", red.get_width(), "x", red.get_height())
				failed = true
	for id in lib.buildings.keys():
		var painted: Dictionary = lib.building_spec(str(id))
		if float(painted.get("render_scale", 0.0)) != 1.0:
			continue
		var fac = str(painted.get("faction", ""))
		if fac != "human" and fac != "orc" and fac != "goblin" and fac != "elf" and fac != "dwarf":
			continue
		if str(painted.get("team_color", {}).get("channel", "")) != "none":
			print("ART FAIL painted channel ", id)
			failed = true
			continue
		var idle = lib.sheet_texture(painted, "idle", Color.RED)
		var other = lib.sheet_texture(painted, "idle", Color.BLUE)
		if idle == null or other == null or not _same(idle.get_image(), other.get_image()):
			print("ART FAIL painted tint ", id)
			failed = true
			continue
		var disk_path = str(painted.get("animations", {}).get("idle", {}).get("file", ""))
		var disk = load(disk_path)
		if not disk is Texture2D or not _same(idle.get_image(), (disk as Texture2D).get_image()):
			print("ART FAIL painted pixels ", id)
			failed = true
	if _check_flag_mounts(lib):
		failed = true
	for id in ROSTER:
		var spec = lib.unit_spec(id)
		if spec.is_empty():
			print("ART FAIL roster missing ", id)
			failed = true
			continue
		if absf(float(spec.get("render_scale", 0.0)) - 1.0) > 0.001:
			print("ART FAIL roster scale ", id)
			failed = true
		if absf(lib.render_scale_of(spec, "idle") - 1.0) > 0.001:
			print("ART FAIL idle scale ", id)
			failed = true
		if str(spec.get("team_color", {}).get("channel", "")) != "none":
			print("ART FAIL roster channel ", id)
			failed = true
		var dirs: Array = spec.get("directions", [])
		if dirs.size() != DIRS.size():
			print("ART FAIL roster dirs ", id)
			failed = true
		else:
			for i in DIRS.size():
				if str(dirs[i]) != DIRS[i]:
					print("ART FAIL roster dirs ", id)
					failed = true
					break
		if spec.has("release_frame") and int(spec["release_frame"]) != 1:
			print("ART FAIL release frame ", id)
			failed = true
		var anims: Dictionary = spec.get("animations", {})
		var idle_pivot = lib.pivot_of(spec, "idle") * lib.render_scale_of(spec, "idle")
		for anim_name in anims.keys():
			var info: Dictionary = anims[anim_name]
			var name = str(anim_name)
			if absf(lib.render_scale_of(spec, name) - 1.0) > 0.001:
				print("ART FAIL anim scale ", id, " ", name)
				failed = true
			if info.has("mask"):
				print("ART FAIL mask ", id, " ", name)
				failed = true
			var want_frames = 4
			if name == "walk" or name == "work" or name.begins_with("carry_"):
				want_frames = 6
			elif name == "death":
				want_frames = 5
			if int(info.get("frames", 0)) != want_frames:
				print("ART FAIL roster frames ", id, " ", name)
				failed = true
			var want_fps = 8
			if name == "walk" or name == "work" or name.begins_with("carry_"):
				want_fps = 10
			elif name == "attack":
				want_fps = 12
			if int(info.get("fps", 0)) != want_fps:
				print("ART FAIL roster fps ", id, " ", name)
				failed = true
			# The view subtracts pivot * scale from one shared foot. Scale 1
			# keeps that subtraction in source pixels, so a bigger cell stays put.
			var planted = lib.pivot_of(spec, name) * lib.render_scale_of(spec, name)
			if planted.x < 1.0 or planted.y < 1.0:
				print("ART FAIL pivot ", id, " ", name)
				failed = true
			if name != "idle" and planted.is_equal_approx(idle_pivot) and lib.frame_size_of(spec, name) != lib.frame_size_of(spec, "idle"):
				print("ART FAIL pivot not on the new cell ", id, " ", name)
				failed = true
			var path = str(info.get("file", ""))
			if not FileAccess.file_exists(path):
				print("ART FAIL roster file ", id, " ", name, " ", path)
				failed = true
				continue
			var loaded = load(path)
			if not loaded is Texture2D:
				print("ART FAIL roster import ", path)
				failed = true
				continue
			var sheet = lib.sheet_texture(spec, name, Color.RED)
			var other = lib.sheet_texture(spec, name, Color.BLUE)
			if sheet == null or other == null or not _same(sheet.get_image(), other.get_image()):
				print("ART FAIL roster tint ", id, " ", name)
				failed = true
				continue
			if not _same(sheet.get_image(), (loaded as Texture2D).get_image()):
				print("ART FAIL roster pixels ", id, " ", name)
				failed = true
			var size = lib.frame_size_of(spec, name)
			var expect_w = int(size.x) * int(info.get("frames", 1))
			var expect_h = int(size.y) * dirs.size()
			if sheet.get_width() != expect_w or sheet.get_height() != expect_h:
				print("ART FAIL roster size ", id, " ", name, " ", sheet.get_width(), "x", sheet.get_height())
				failed = true
	var foot = lib.unit_spec("human_shieldman")
	var death = lib.frame_size_of(foot, "death")
	if int(death.x) != 256 or int(death.y) != 136:
		print("ART FAIL footman death cell ", death)
		failed = true
	var death_pivot = lib.pivot_of(foot, "death")
	if int(death_pivot.x) != 128 or int(death_pivot.y) != 113:
		print("ART FAIL footman death pivot ", death_pivot)
		failed = true
	if absf(lib.render_scale_of(foot, "death") - 1.0) > 0.001:
		print("ART FAIL footman death scale")
		failed = true
	if lib.chrome_scale_of(foot) != 0.0:
		print("ART FAIL human chrome should stay default")
		failed = true
	for id in ORC_FOOT.keys():
		var orc = lib.unit_spec(str(id))
		if orc.is_empty():
			print("ART FAIL orc foot spec ", id)
			failed = true
			continue
		var want: Array = ORC_FOOT[id]
		var cell = lib.frame_size_of(orc, "idle")
		var walk = lib.frame_size_of(orc, "walk")
		var piv = lib.pivot_of(orc, "idle")
		if int(cell.x) != int(want[0]) or int(cell.y) != int(want[1]) or int(piv.x) != int(want[2]) or int(piv.y) != int(want[3]):
			print("ART FAIL orc foot cell ", id, " ", cell, " ", piv)
			failed = true
		if int(walk.x) != int(want[0]) or int(walk.y) != int(want[1]):
			print("ART FAIL orc walk cell ", id, " ", walk)
			failed = true
		if absf(lib.chrome_scale_of(orc) - float(want[4])) > 0.001:
			print("ART FAIL orc chrome ", id, " ", lib.chrome_scale_of(orc))
			failed = true
		if absf(lib.render_scale_of(orc, "idle") - 1.0) > 0.001:
			print("ART FAIL orc foot scale ", id)
			failed = true
	var rider = lib.unit_spec("orc_boar_rider")
	if rider.is_empty() or lib.chrome_scale_of(rider) != 0.0:
		print("ART FAIL boar rider chrome should stay default")
		failed = true
	for id in GOBLIN_FOOT.keys():
		var gob = lib.unit_spec(str(id))
		if gob.is_empty():
			print("ART FAIL goblin spec ", id)
			failed = true
			continue
		var want: Array = GOBLIN_FOOT[id]
		var cell = lib.frame_size_of(gob, "idle")
		var walk = lib.frame_size_of(gob, "walk")
		var piv = lib.pivot_of(gob, "idle")
		if int(cell.x) != int(want[0]) or int(cell.y) != int(want[1]) or int(piv.x) != int(want[2]) or int(piv.y) != int(want[3]):
			print("ART FAIL goblin cell ", id, " ", cell, " ", piv)
			failed = true
		if int(walk.x) != int(want[0]) or int(walk.y) != int(want[1]):
			print("ART FAIL goblin walk cell ", id, " ", walk)
			failed = true
		if absf(lib.chrome_scale_of(gob) - float(want[4])) > 0.001:
			print("ART FAIL goblin chrome ", id, " ", lib.chrome_scale_of(gob))
			failed = true
		if absf(lib.render_scale_of(gob, "idle") - 1.0) > 0.001:
			print("ART FAIL goblin scale ", id)
			failed = true
		if str(gob.get("team_color", {}).get("channel", "")) != "none":
			print("ART FAIL goblin channel ", id)
			failed = true
	var grubber = lib.unit_spec("goblin_grubber")
	var grubber_anims: Dictionary = grubber.get("animations", {})
	for anim_name in ["work", "carry_gold", "carry_timber", "carry_stone"]:
		if not grubber_anims.has(anim_name):
			print("ART FAIL grubber missing ", anim_name)
			failed = true
	for id in ELF_FOOT.keys():
		var elf_unit = lib.unit_spec(str(id))
		if elf_unit.is_empty():
			print("ART FAIL elf spec ", id)
			failed = true
			continue
		var want: Array = ELF_FOOT[id]
		var cell = lib.frame_size_of(elf_unit, "idle")
		var walk = lib.frame_size_of(elf_unit, "walk")
		var piv = lib.pivot_of(elf_unit, "idle")
		if int(cell.x) != int(want[0]) or int(cell.y) != int(want[1]) or int(piv.x) != int(want[2]) or int(piv.y) != int(want[3]):
			print("ART FAIL elf cell ", id, " ", cell, " ", piv)
			failed = true
		if int(walk.x) != int(want[0]) or int(walk.y) != int(want[1]):
			print("ART FAIL elf walk cell ", id, " ", walk)
			failed = true
		if absf(lib.chrome_scale_of(elf_unit) - float(want[4])) > 0.001:
			print("ART FAIL elf chrome ", id, " ", lib.chrome_scale_of(elf_unit))
			failed = true
		if absf(lib.render_scale_of(elf_unit, "idle") - 1.0) > 0.001:
			print("ART FAIL elf scale ", id)
			failed = true
		if str(elf_unit.get("team_color", {}).get("channel", "")) != "none":
			print("ART FAIL elf channel ", id)
			failed = true
	var grovetender = lib.unit_spec("elf_grovetender")
	var grovetender_anims: Dictionary = grovetender.get("animations", {})
	for anim_name in ["work", "carry_gold", "carry_timber", "carry_stone"]:
		if not grovetender_anims.has(anim_name):
			print("ART FAIL grovetender missing ", anim_name)
			failed = true
	for id in DWARF_FOOT.keys():
		var dw = lib.unit_spec(str(id))
		if dw.is_empty():
			print("ART FAIL dwarf spec ", id)
			failed = true
			continue
		var want: Array = DWARF_FOOT[id]
		var cell = lib.frame_size_of(dw, "idle")
		var walk = lib.frame_size_of(dw, "walk")
		var piv = lib.pivot_of(dw, "idle")
		if int(cell.x) != int(want[0]) or int(cell.y) != int(want[1]) or int(piv.x) != int(want[2]) or int(piv.y) != int(want[3]):
			print("ART FAIL dwarf cell ", id, " ", cell, " ", piv)
			failed = true
		if int(walk.x) != int(want[0]) or int(walk.y) != int(want[1]):
			print("ART FAIL dwarf walk cell ", id, " ", walk)
			failed = true
		if absf(lib.chrome_scale_of(dw) - float(want[4])) > 0.001:
			print("ART FAIL dwarf chrome ", id, " ", lib.chrome_scale_of(dw))
			failed = true
		if absf(lib.render_scale_of(dw, "idle") - 1.0) > 0.001:
			print("ART FAIL dwarf scale ", id)
			failed = true
		if str(dw.get("team_color", {}).get("channel", "")) != "none":
			print("ART FAIL dwarf channel ", id)
			failed = true
	var delver = lib.unit_spec("dwarf_delver")
	var delver_anims: Dictionary = delver.get("animations", {})
	for anim_name in ["work", "carry_gold", "carry_timber", "carry_stone"]:
		if not delver_anims.has(anim_name):
			print("ART FAIL delver missing ", anim_name)
			failed = true
	for id in SIEGE_CELLS.keys():
		var siege = lib.unit_spec(str(id))
		if siege.is_empty():
			print("ART FAIL siege spec ", id)
			failed = true
			continue
		var cells: Dictionary = SIEGE_CELLS[id]
		for anim_name in ["idle", "walk", "attack", "death"]:
			var want: Array = cells[anim_name]
			var cell = lib.frame_size_of(siege, anim_name)
			var piv = lib.pivot_of(siege, anim_name)
			if int(cell.x) != int(want[0]) or int(cell.y) != int(want[1]) or int(piv.x) != int(want[2]) or int(piv.y) != int(want[3]):
				print("ART FAIL siege cell ", id, " ", anim_name, " ", cell, " ", piv)
				failed = true
			if absf(lib.render_scale_of(siege, anim_name) - 1.0) > 0.001:
				print("ART FAIL siege scale ", id, " ", anim_name)
				failed = true
	if _check_building_states(lib):
		failed = true
	if failed:
		print("ART SHEETS FAIL")
		return 1
	print("ART SHEETS PASS")
	return 0


func _check_flag_mounts(lib: SpriteLib) -> bool:
	var failed = false
	for id in lib.buildings.keys():
		var spec: Dictionary = lib.building_spec(str(id))
		var fac = str(spec.get("faction", ""))
		var role = str(spec.get("role", ""))
		if (fac == "elf" or fac == "dwarf") and role != "palisade" and role != "stone_wall" and not spec.has("flag_mount"):
			print("ART FAIL missing flag_mount ", id)
			failed = true
		if not spec.has("flag_mount"):
			continue
		var mount = spec.get("flag_mount", [])
		if typeof(mount) != TYPE_ARRAY or mount.size() < 2:
			print("ART FAIL flag_mount shape ", id)
			failed = true
			continue
		var size = lib.frame_size_of(spec, "idle")
		var mx = int(mount[0])
		var my = int(mount[1])
		if mx < 0 or my < 0 or mx >= int(size.x) or my >= int(size.y):
			print("ART FAIL flag_mount frame ", id, " ", mx, ",", my)
			failed = true
			continue
		var tex = lib.sheet_texture(spec, "idle", Color.WHITE)
		if tex == null:
			print("ART FAIL flag_mount sheet ", id)
			failed = true
			continue
		var img = tex.get_image()
		var near = false
		for dy in range(-4, 5):
			for dx in range(-4, 5):
				var xx = mx + dx
				var yy = my + dy
				if xx < 0 or yy < 0 or xx >= img.get_width() or yy >= img.get_height():
					continue
				if img.get_pixel(xx, yy).a > 0.08:
					near = true
					break
			if near:
				break
		if not near:
			print("ART FAIL flag_mount paint ", id, " ", mx, ",", my)
			failed = true
	return failed


func _check_building_states(lib: SpriteLib) -> bool:
	var failed = false
	var counted = 0
	for id in lib.buildings.keys():
		var spec: Dictionary = lib.building_spec(str(id))
		var anims: Dictionary = spec.get("animations", {})
		if not anims.has("rubble"):
			continue
		counted += 1
		if int(anims["construct"].get("frames", 0)) != 4:
			print("ART FAIL construct frames ", id)
			failed = true
		if int(anims["construct"].get("flag_from_frame", -1)) != 2:
			print("ART FAIL flag frame ", id)
			failed = true
		if int(anims["damaged"].get("frames", 0)) != 3 or int(anims["damaged"].get("fps", -1)) != 0:
			print("ART FAIL damaged frames ", id)
			failed = true
		var bands: Array = anims["damaged"].get("hp_below_pct", [])
		if bands.size() != 3 or int(bands[0]) != 75 or int(bands[1]) != 50 or int(bands[2]) != 25:
			print("ART FAIL damage bands ", id)
			failed = true
		if int(anims["rubble"].get("frames", 0)) != 1:
			print("ART FAIL rubble frames ", id)
			failed = true
		if absf(float(anims["rubble"].get("linger_s", 0.0)) - 6.0) > 0.01:
			print("ART FAIL rubble linger ", id)
			failed = true
		if absf(float(anims["rubble"].get("fade_s", 0.0)) - 1.5) > 0.01:
			print("ART FAIL rubble fade ", id)
			failed = true
		if spec.has("fx"):
			print("ART FAIL old fx strip ", id)
			failed = true
		if not spec.has("fx_anchors"):
			print("ART FAIL anchors ", id)
			failed = true
		for anim_name in ["construct", "damaged", "rubble", "idle"]:
			var info: Dictionary = anims[anim_name]
			var path = str(info.get("file", ""))
			if not FileAccess.file_exists(path) or not FileAccess.file_exists(str(info.get("mask", ""))):
				print("ART FAIL state file ", id, " ", anim_name)
				failed = true
				continue
			var loaded = load(path)
			if not loaded is Texture2D:
				print("ART FAIL state import ", path)
				failed = true
				continue
			var sheet = loaded as Texture2D
			var size = lib.frame_size_of(spec, anim_name)
			var expect_w = int(size.x) * int(info.get("frames", 1))
			var expect_h = int(size.y) * spec.get("directions", ["s"]).size()
			if sheet.get_width() != expect_w or sheet.get_height() != expect_h:
				print("ART FAIL state size ", id, " ", anim_name, " ", sheet.get_width(), "x", sheet.get_height())
				failed = true
	# Painted Human, Orc, Goblin, Elf, and Dwarf main buildings ship rubble and fx anchors.
	# Walls, fences, and gates omit rubble, so they are not in this count.
	var expect_states = 0
	for id in lib.buildings.keys():
		var spec: Dictionary = lib.building_spec(str(id))
		var fac = str(spec.get("faction", ""))
		var role = str(spec.get("role", ""))
		if fac != "human" and fac != "orc" and fac != "goblin" and fac != "elf" and fac != "dwarf":
			continue
		if role == "palisade" or role == "stone_wall" or role == "gate":
			continue
		expect_states += 1
		if not spec.get("animations", {}).has("rubble"):
			print("ART FAIL missing rubble ", id)
			failed = true
		if float(spec.get("render_scale", 0.0)) != 1.0:
			print("ART FAIL painted scale ", id)
			failed = true
	if counted != expect_states:
		print("ART FAIL building state count ", counted, " expected ", expect_states)
		failed = true
	var fire = JSON.parse_string(FileAccess.get_file_as_string("res://data/art/fx/building_fire.json"))
	if typeof(fire) != TYPE_DICTIONARY:
		print("ART FAIL fire library")
		return true
	for size_name in ["S", "M", "L"]:
		var flame: Dictionary = fire.get("flames", {}).get(size_name, {})
		var path = str(flame.get("file", ""))
		if not FileAccess.file_exists(path):
			print("ART FAIL flame ", size_name)
			failed = true
			continue
		var tex = load(path)
		if not tex is Texture2D:
			print("ART FAIL flame import ", path)
			failed = true
			continue
		var cell = flame.get("frame_size", [0, 0])
		var want_w = int(cell[0]) * int(flame.get("frames", 1))
		var want_h = int(cell[1])
		if (tex as Texture2D).get_width() != want_w or (tex as Texture2D).get_height() != want_h:
			print("ART FAIL flame size ", size_name)
			failed = true
	for group in ["dark", "ash"]:
		for path in fire.get("smoke", {}).get(group, []):
			if not FileAccess.file_exists(str(path)):
				print("ART FAIL smoke ", path)
				failed = true
	for path in fire.get("embers", []):
		if not FileAccess.file_exists(str(path)):
			print("ART FAIL ember ", path)
			failed = true
	if not FileAccess.file_exists(str(fire.get("glow", {}).get("file", ""))):
		print("ART FAIL glow")
		failed = true
	return failed


func _same(a: Image, b: Image) -> bool:
	if a == null or b == null:
		return false
	if a.get_width() != b.get_width() or a.get_height() != b.get_height():
		return false
	if a.get_format() != Image.FORMAT_RGBA8:
		a.convert(Image.FORMAT_RGBA8)
	if b.get_format() != Image.FORMAT_RGBA8:
		b.convert(Image.FORMAT_RGBA8)
	var step = 4
	for y in range(0, a.get_height(), step):
		for x in range(0, a.get_width(), step):
			var pa = a.get_pixel(x, y)
			var pb = b.get_pixel(x, y)
			if absf(pa.r - pb.r) + absf(pa.g - pb.g) + absf(pa.b - pb.b) + absf(pa.a - pb.a) > 0.08:
				return false
	return true
