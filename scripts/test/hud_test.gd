class_name HudTest
extends RefCounted

## Every unit and building resolves a painted portrait or icon, or a clean fallback.


func run() -> int:
	var art = HudArt.get_shared()
	var lib = SpriteLib.get_shared()
	var failed = false
	var units = _read_array("res://data/units.json")
	var buildings = _read_array("res://data/buildings.json")
	if units.is_empty() or buildings.is_empty():
		print("HUD FAIL data")
		return 1
	for row in units:
		var uid = str(row.get("id", ""))
		if uid == "":
			print("HUD FAIL unit missing id")
			failed = true
			continue
		var painted = art.portrait_texture(uid)
		if painted != null:
			continue
		var spec = lib.unit_spec(uid)
		if spec.is_empty():
			print("HUD FAIL unit %s has no portrait and no sprite fallback" % uid)
			failed = true
		else:
			print("HUD fallback portrait %s" % uid)
	for row in buildings:
		var bid = str(row.get("id", ""))
		if bid == "":
			print("HUD FAIL building missing id")
			failed = true
			continue
		var icon = art.icon_texture(bid)
		if icon != null:
			continue
		# Missing command icon: the button stays text-only.
		print("HUD fallback icon %s" % bid)
		var spec_b = lib.building_spec(bid)
		if spec_b.is_empty():
			print("HUD FAIL building %s has no icon and no sprite fallback" % bid)
			failed = true
	for panel_name in art.doc.get("panels", {}).keys():
		if art.panel_texture(str(panel_name), true) == null:
			print("HUD FAIL panel %s" % panel_name)
			failed = true
	for res_id in ["res_gold", "res_timber", "res_stone", "res_supply"]:
		if art.icon_texture(res_id) == null:
			print("HUD FAIL resource %s" % res_id)
			failed = true
	for cmd in ["cmd_stop", "cmd_attack_move"]:
		if art.icon_texture(cmd) == null:
			print("HUD FAIL command %s" % cmd)
			failed = true
	if failed:
		print("HUD FAIL")
		return 1
	print("HUD PASS")
	return 0


func _read_array(path: String) -> Array:
	if not FileAccess.file_exists(path):
		return []
	var parsed = JSON.parse_string(FileAccess.get_file_as_string(path))
	if typeof(parsed) != TYPE_ARRAY:
		return []
	return parsed
