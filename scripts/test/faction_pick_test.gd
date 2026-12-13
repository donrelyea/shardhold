class_name FactionPickTest
extends RefCounted

## The skirmish menu used to list the opponent as Orcs in the first row while
## item id 0 meant human. The player's own list was in id order, so choosing
## Orcs for yourself and leaving the opponent on its default row started a human AI.


func run() -> int:
	var failed = false
	if GameSession.faction_id_for_item(0) != "human":
		print("FACTION FAIL id 0")
		failed = true
	if GameSession.faction_id_for_item(1) != "orc":
		print("FACTION FAIL id 1")
		failed = true
	if GameSession.faction_id_for_item(2) != "elf":
		print("FACTION FAIL id 2")
		failed = true
	if GameSession.faction_id_for_item(4) != "goblin":
		print("FACTION FAIL id 4")
		failed = true
	if GameSession.FACTION_IDS.size() != GameSession.FACTION_LABELS.size():
		print("FACTION FAIL label count")
		failed = true
	if GameSession.FACTION_IDS.size() != GameSession.FACTION_SHORT.size():
		print("FACTION FAIL short count")
		failed = true
	# The opponent control selects item id 1, which is the Orcs row, not "first row".
	var player = GameSession.faction_id_for_item(1)
	var opponent = GameSession.faction_id_for_item(1)
	var human_opponent = GameSession.faction_id_for_item(0)
	if player != "orc" or opponent != "orc" or human_opponent != "human":
		print("FACTION FAIL menu ids")
		failed = true
	if not _match("orc", "human", "orc_town_hall", "human_town_hall"):
		failed = true
	if not _match("orc", "orc", "orc_town_hall", "orc_town_hall"):
		failed = true
	if not _match("human", "orc", "human_town_hall", "orc_town_hall"):
		failed = true
	# Map slots alone are human then orc. An empty override must not invent a faction.
	if not _match("", "", "human_town_hall", "orc_town_hall"):
		failed = true
	if MacKeys.action_for(KEY_Q, true, false, false) != MacKeys.Action.QUIT:
		print("KEYS FAIL quit")
		failed = true
	if MacKeys.action_for(KEY_Q, true, false, true) != MacKeys.Action.QUIT:
		print("KEYS FAIL quit in match")
		failed = true
	if MacKeys.action_for(KEY_W, true, false, true) != MacKeys.Action.CLOSE:
		print("KEYS FAIL close")
		failed = true
	if MacKeys.action_for(KEY_M, true, false, false) != MacKeys.Action.MINIMIZE:
		print("KEYS FAIL minimize")
		failed = true
	if MacKeys.action_for(KEY_F, true, false, false) != MacKeys.Action.TOGGLE_FULLSCREEN:
		print("KEYS FAIL cmd f")
		failed = true
	if MacKeys.action_for(KEY_F, true, true, true) != MacKeys.Action.TOGGLE_FULLSCREEN:
		print("KEYS FAIL ctrl cmd f")
		failed = true
	if MacKeys.action_for(KEY_ESCAPE, false, false, true) != MacKeys.Action.LEAVE_FULLSCREEN:
		print("KEYS FAIL esc fullscreen")
		failed = true
	if MacKeys.action_for(KEY_ESCAPE, false, false, false) != MacKeys.Action.GAME:
		print("KEYS FAIL esc windowed")
		failed = true
	if MacKeys.action_for(KEY_W, false, false, false) != MacKeys.Action.GAME:
		print("KEYS FAIL plain w")
		failed = true
	if MacKeys.action_for(KEY_Q, false, false, true) != MacKeys.Action.GAME:
		print("KEYS FAIL plain q")
		failed = true
	if failed:
		print("FACTION PICK FAIL")
		return 1
	print("FACTION PICK PASS")
	return 0


func _match(p1: String, p2: String, hall0: String, hall1: String) -> bool:
	var sim = SimWorld.new(DataLibrary.load_default(), 12345)
	if p1 != "":
		sim.faction_override[0] = p1
	if p2 != "":
		sim.faction_override[1] = p2
	sim.setup("res://data/map_skirmish.json")
	if sim.players.size() < 2:
		print("FACTION FAIL players")
		return false
	if p1 != "" and sim.players[0].faction != p1:
		print("FACTION FAIL player ", sim.players[0].faction)
		return false
	if p2 != "" and sim.players[1].faction != p2:
		print("FACTION FAIL opponent ", sim.players[1].faction)
		return false
	if p1 == "" and sim.players[0].faction != "human":
		print("FACTION FAIL map player ", sim.players[0].faction)
		return false
	if p2 == "" and sim.players[1].faction != "orc":
		print("FACTION FAIL map opponent ", sim.players[1].faction)
		return false
	var got0 = ""
	var got1 = ""
	for e in sim.entities:
		if not e.alive or e.role != "town_hall":
			continue
		if e.owner == 0:
			got0 = e.type_id
		elif e.owner == 1:
			got1 = e.type_id
	if got0 != hall0 or got1 != hall1:
		print("FACTION FAIL halls ", got0, " ", got1, " wanted ", hall0, " ", hall1)
		return false
	return true
