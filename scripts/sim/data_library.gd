class_name DataLibrary
extends RefCounted

## Balance data loaded from JSON. Every number is cast to int before it can touch the sim.

class UnitDef:
	var id: String = ""
	var display_name: String = ""
	var faction: String = ""
	var role: String = ""
	var hp: int = 1
	var armor: int = 0
	var armor_type: String = "unarmored"
	var speed: int = 100
	var damage: int = 1
	var attack_type: String = "melee"
	var attack_range: int = 1024
	var attack_cooldown: int = 20
	var acquire_range: int = 0
	var auto_acquire: bool = false
	var supply: int = 1
	var gold: int = 0
	var timber: int = 0
	var stone: int = 0
	var train_time: int = 100
	var carry_gold: int = 0
	var carry_timber: int = 0
	var carry_stone: int = 0
	var tier: int = 1
	var sight: int = 7
	var min_range: int = 0
	var splash: int = 0
	var line_attack: bool = false
	var ability: String = ""
	var ability_implemented: bool = false
	var domain: String = "ground"


class BuildingDef:
	var id: String = ""
	var display_name: String = ""
	var faction: String = ""
	var role: String = ""
	var fw: int = 1
	var fh: int = 1
	var hp: int = 1
	var armor: int = 0
	var armor_type: String = "fortified"
	var gold: int = 0
	var timber: int = 0
	var stone: int = 0
	var build_time: int = 100
	var dropoff: bool = false
	var buildable: bool = false
	var trains: Array = []
	var tier: int = 1
	var requires: Array = []
	var requires_any: Array = []
	var tech_req: String = ""
	var supply_provided: int = 0
	var drop_gold: bool = false
	var drop_timber: bool = false
	var drop_stone: bool = false
	var upgrade_of: String = ""
	var sight: int = 7
	var attack_damage: int = 0
	var attack_type: String = "pierce"
	var attack_range: int = 0
	var min_range: int = 0
	var splash: int = 0
	var line_attack: bool = false
	var attack_cooldown: int = 24
	var target_domain: String = "all"


class FactionDef:
	var id: String = ""
	var display_name: String = ""
	var worker: String = ""
	var melee: String = ""
	var ranged: String = ""
	var town_hall: String = ""
	var barracks: String = ""
	var color_r: int = 255
	var color_g: int = 255
	var color_b: int = 255
	var trade_return: int = 70
	var fury: bool = false
	var haul_all: bool = false
	var tend_timber: bool = false
	var building_regen: int = 0
	var mobile_buildings: bool = false
	var stone_bonus: int = 0
	var units_by_role: Dictionary = {}
	var buildings_by_role: Dictionary = {}


class ResourceDef:
	var id: int = 0
	var key: String = ""
	var display_name: String = ""
	var gather_ticks: int = 30
	var stub: bool = false


class BandDef:
	var max_supply: int = 0
	var keep: int = 100
	var label: String = ""


var units: Dictionary = {}
var buildings: Dictionary = {}
var factions: Dictionary = {}
var resources: Dictionary = {}
var resource_by_id: Dictionary = {}
var bands: Array = []
var supply_cap: int = 160
var armor_k: int = 10
var damage_table: Dictionary = {}
var abilities: Array = []
var upgrades: Dictionary = {}
var techs: Dictionary = {}
var ai_profiles: Dictionary = {}


static func load_default() -> DataLibrary:
	var lib = DataLibrary.new()
	lib._load_units("res://data/units.json")
	lib._load_buildings("res://data/buildings.json")
	lib._load_factions("res://data/factions.json")
	lib._load_resources("res://data/resources.json")
	lib._load_upkeep("res://data/upkeep.json")
	lib._load_combat("res://data/combat.json")
	lib._load_abilities("res://data/abilities.json")
	lib._load_upgrades("res://data/upgrades.json")
	lib._load_techs("res://data/techs.json")
	lib._load_ai("res://data/ai.json")
	return lib


func unit(id: String):
	return units.get(id, null)


func building(id: String):
	return buildings.get(id, null)


func faction(id: String):
	return factions.get(id, null)


func resource(res_id: int):
	return resource_by_id.get(res_id, null)


func compute_damage(base: int, attack_type: String, armor_type: String, armor: int) -> int:
	var row: Dictionary = damage_table.get(attack_type, {})
	var mod = int(row.get(armor_type, 100))
	var numer = base * mod * armor_k
	var denom = 100 * (armor_k + armor)
	if denom <= 0:
		return 0
	return numer / denom


func keep_percent(supply: int) -> int:
	for band in bands:
		if supply <= band.max_supply:
			return band.keep
	if bands.is_empty():
		return 100
	return bands[bands.size() - 1].keep


func keep_gold(amount: int, supply: int) -> int:
	if amount <= 0:
		return 0
	return amount * keep_percent(supply) / 100


func upkeep_label(supply: int) -> String:
	for band in bands:
		if supply <= band.max_supply:
			return band.label
	if bands.is_empty():
		return "Untaxed"
	return bands[bands.size() - 1].label


func _load_units(path: String) -> void:
	for row in _read_array(path):
		var u = UnitDef.new()
		u.id = str(row["id"])
		u.display_name = str(row["name"])
		u.faction = str(row["faction"])
		u.role = str(row["role"])
		u.hp = int(row["hp"])
		u.armor = int(row["armor"])
		u.armor_type = str(row["armor_type"])
		u.speed = int(row["speed"])
		u.damage = int(row["damage"])
		u.attack_type = str(row["attack_type"])
		u.attack_range = int(row["attack_range"])
		u.attack_cooldown = int(row["attack_cooldown"])
		u.acquire_range = int(row["acquire_range"])
		u.auto_acquire = bool(row["auto_acquire"])
		u.supply = int(row["supply"])
		u.gold = int(row["gold"])
		u.timber = int(row["timber"])
		u.stone = int(row["stone"])
		u.train_time = int(row["train_time"])
		u.carry_gold = int(row["carry_gold"])
		u.carry_timber = int(row["carry_timber"])
		u.carry_stone = int(row["carry_stone"])
		u.tier = int(row.get("tier", 1))
		u.sight = int(row.get("sight", 7))
		u.min_range = int(row.get("min_range", 0))
		u.splash = int(row.get("splash", 0))
		u.line_attack = bool(row.get("line", false))
		u.ability = str(row.get("ability", ""))
		u.ability_implemented = bool(row.get("ability_implemented", false))
		u.domain = str(row.get("domain", "ground"))
		units[u.id] = u


func _load_buildings(path: String) -> void:
	for row in _read_array(path):
		var b = BuildingDef.new()
		b.id = str(row["id"])
		b.display_name = str(row["name"])
		b.faction = str(row["faction"])
		b.role = str(row["role"])
		var fp = row["footprint"]
		b.fw = int(fp[0])
		b.fh = int(fp[1])
		b.hp = int(row["hp"])
		b.armor = int(row["armor"])
		b.armor_type = str(row["armor_type"])
		b.gold = int(row["gold"])
		b.timber = int(row["timber"])
		b.stone = int(row["stone"])
		b.build_time = int(row["build_time"])
		b.dropoff = bool(row["dropoff"])
		b.buildable = bool(row["buildable"])
		for t in row["trains"]:
			b.trains.append(str(t))
		b.tier = int(row.get("tier", 1))
		for req in row.get("requires", []):
			b.requires.append(str(req))
		for req in row.get("requires_any", []):
			b.requires_any.append(str(req))
		b.tech_req = str(row.get("tech_req", ""))
		b.supply_provided = int(row.get("supply", 0))
		b.drop_gold = bool(row.get("drop_gold", false))
		b.drop_timber = bool(row.get("drop_timber", false))
		b.drop_stone = bool(row.get("drop_stone", false))
		b.upgrade_of = str(row.get("upgrade_of", ""))
		b.sight = int(row.get("sight", 7))
		b.attack_damage = int(row.get("attack_damage", 0))
		b.attack_type = str(row.get("attack_type", "pierce"))
		b.attack_range = int(row.get("attack_range", 0))
		b.min_range = int(row.get("min_range", 0))
		b.splash = int(row.get("splash", 0))
		b.line_attack = bool(row.get("line", false))
		b.attack_cooldown = int(row.get("attack_cooldown", 24))
		b.target_domain = str(row.get("target_domain", ""))
		if b.target_domain == "":
			b.target_domain = "surface" if b.role == "bombard_tower" else "all"
		buildings[b.id] = b


func _load_factions(path: String) -> void:
	var raw = _read_any(path)
	for key in raw.keys():
		var row = raw[key]
		var f = FactionDef.new()
		f.id = str(key)
		f.display_name = str(row["name"])
		f.worker = str(row["worker"])
		f.town_hall = str(row["town_hall"])
		f.barracks = str(row["barracks"])
		f.trade_return = int(row.get("trade_return", 70))
		f.fury = bool(row.get("fury", false))
		f.haul_all = bool(row.get("haul_all", false))
		f.tend_timber = bool(row.get("tend_timber", false))
		f.building_regen = int(row.get("building_regen", 0))
		f.mobile_buildings = bool(row.get("mobile_buildings", false))
		f.stone_bonus = int(row.get("stone_bonus", 0))
		var umap = row.get("units", {})
		for rk in umap.keys():
			f.units_by_role[str(rk)] = str(umap[rk])
		var bmap = row.get("buildings", {})
		for rk in bmap.keys():
			f.buildings_by_role[str(rk)] = str(bmap[rk])
		f.melee = str(f.units_by_role.get("infantry", ""))
		f.ranged = str(f.units_by_role.get("ranged", ""))
		var c = row["color"]
		f.color_r = int(c[0])
		f.color_g = int(c[1])
		f.color_b = int(c[2])
		factions[f.id] = f


func _load_resources(path: String) -> void:
	var raw = _read_any(path)
	for key in raw.keys():
		var row = raw[key]
		var r = ResourceDef.new()
		r.key = str(key)
		r.id = int(row["id"])
		r.display_name = str(row["name"])
		r.gather_ticks = int(row["gather_ticks"])
		r.stub = bool(row["stub"])
		resources[r.key] = r
		resource_by_id[r.id] = r


func _load_upkeep(path: String) -> void:
	var raw = _read_any(path)
	supply_cap = int(raw["supply_cap"])
	for row in raw["bands"]:
		var b = BandDef.new()
		b.max_supply = int(row["max_supply"])
		b.keep = int(row["keep_percent"])
		b.label = str(row["label"])
		bands.append(b)
	bands.sort_custom(func(a, b):
		return a.max_supply < b.max_supply
	)


func _load_combat(path: String) -> void:
	var raw = _read_any(path)
	armor_k = int(raw["armor_k"])
	var attacks = raw["attack_types"]
	for atk in attacks.keys():
		var row: Dictionary = {}
		for arm in attacks[atk].keys():
			row[str(arm)] = int(attacks[atk][arm])
		damage_table[str(atk)] = row


func _load_abilities(path: String) -> void:
	for row in _read_array(path):
		abilities.append(row)


func _load_upgrades(path: String) -> void:
	for row in _read_array(path):
		upgrades[str(row["id"])] = row


func _load_techs(path: String) -> void:
	for row in _read_array(path):
		techs[str(row["id"])] = row


func _load_ai(path: String) -> void:
	var raw = _read_any(path)
	for key in raw.keys():
		ai_profiles[str(key)] = raw[key]


func tech_level(known: Array, id: String) -> int:
	var prefix = id + "="
	for entry in known:
		var s = str(entry)
		if s.begins_with(prefix):
			return int(s.substr(prefix.length()))
	return 0


func has_tech(known: Array, id: String) -> bool:
	for entry in known:
		if str(entry) == id or str(entry).begins_with(id + "="):
			return true
	return false


func damage_bonus(known: Array, role: String, attack_type: String) -> int:
	var bonus = 0
	if role in ["infantry", "pike", "cavalry", "elite", "worker", "support"] and attack_type in ["normal", "spear"]:
		bonus += tech_level(known, "melee_weapons") * 2
	if role in ["ranged", "siege"] and attack_type == "pierce":
		bonus += tech_level(known, "ranged_weapons") * 2
	return bonus


func armor_bonus(known: Array, role: String) -> int:
	if role in ["infantry", "pike", "cavalry", "elite"]:
		return tech_level(known, "melee_armor")
	if role in ["ranged", "siege"]:
		return tech_level(known, "ranged_armor")
	return 0


func _read_array(path: String) -> Array:
	var data = _read_any(path)
	if typeof(data) != TYPE_ARRAY:
		push_error("Expected array in " + path)
		return []
	return data


func _read_any(path: String):
	var text = FileAccess.get_file_as_string(path)
	if text.is_empty():
		push_error("Missing or empty data file: " + path)
		return {}
	var data = JSON.parse_string(text)
	if data == null:
		push_error("Invalid JSON: " + path)
		return {}
	return data
