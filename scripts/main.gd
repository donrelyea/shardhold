extends Node

## Boots either the headless checks or the playable skirmish.

func _ready() -> void:
	var args = OS.get_cmdline_user_args()
	if args.has("--determinism-test"):
		var code = DeterminismTest.new().run()
		get_tree().quit(code)
		return
	if args.has("--organic-shots"):
		var code = OrganicShots.new().run()
		get_tree().quit(code)
		return
	if args.has("--organic-move"):
		var code = OrganicMoveTest.new().run()
		get_tree().quit(code)
		return
	if args.has("--smoke"):
		var code = DeterminismTest.new().smoke()
		get_tree().quit(code)
		return
	if args.has("--lan-test"):
		var code = LanTest.new().run()
		get_tree().quit(code)
		return
	if args.has("--ranged-fire-test"):
		var code = RangedFireTest.new().run()
		get_tree().quit(code)
		return
	if args.has("--faction-test"):
		var code = FactionPickTest.new().run()
		get_tree().quit(code)
		return
	if args.has("--tutorial-test"):
		var code = TutorialTest.new().run()
		get_tree().quit(code)
		return
	if args.has("--art-sheets-test"):
		var code = ArtSheetsTest.new().run()
		get_tree().quit(code)
		return
	if args.has("--map-editor-test"):
		var code = MapEditorTest.new().run()
		get_tree().quit(code)
		return
	if args.has("--formation-test"):
		var code = FormationTest.new().run()
		get_tree().quit(code)
		return
	if args.has("--tunnel-test"):
		var code = TunnelTest.new().run()
		get_tree().quit(code)
		return
	if args.has("--perf-test"):
		var code = PerfTest.new().run()
		get_tree().quit(code)
		return
	if args.has("--replay-setup-test"):
		var code = ReplaySetupTest.new().run()
		get_tree().quit(code)
		return
	if args.has("--replay-check"):
		var code = ReplaySetupTest.new().check_file(args)
		get_tree().quit(code)
		return
	if args.has("--hud-test"):
		var test = HudTest.new()
		test.name = "HudTest"
		add_child(test)
		return
	if args.has("--uproot-test"):
		var uproot = UprootTest.new()
		uproot.name = "UprootTest"
		add_child(uproot)
		return
	if args.has("--combat-fx-shots"):
		var shots = CombatFxShots.new()
		shots.name = "CombatFx"
		add_child(shots)
		return
	if args.has("--projectile-shots"):
		var flight = CombatFxShots.new()
		flight.flight_only = true
		flight.name = "ProjectileShots"
		add_child(flight)
		return
	if args.has("--impact-shots"):
		var impacts = CombatFxShots.new()
		impacts.impact_only = true
		impacts.name = "ImpactShots"
		add_child(impacts)
		return
	if args.has("--lan-discover-test"):
		var test = LanDiscoverTest.new()
		test.name = "LanDiscover"
		add_child(test)
		return
	if args.has("--lan-beacon"):
		var beacon = LanBeaconPeer.new()
		beacon.name = "LanBeacon"
		add_child(beacon)
		return
	if args.has("--lan-peer"):
		var peer = LanPeer.new()
		peer.name = "LanPeer"
		add_child(peer)
		return
	var session = GameSession.new()
	session.demo_mode = args.has("--demo")
	session.shots_mode = args.has("--shots")
	session.path_shots = args.has("--path-shots")
	session.phase4d_shots = args.has("--phase4d-shots")
	session.art_shots = args.has("--art-shots")
	session.review_shots = args.has("--review-shots")
	session.terrain_shots = args.has("--terrain-shots")
	session.showcase_shots = args.has("--showcase-shots")
	session.lan_ui_shots = args.has("--lan-ui-shots")
	session.ranged_shots = args.has("--ranged-shots")
	session.gather_shots = args.has("--gather-shots")
	session.ochre_stills = args.has("--ochre-stills")
	session.build_ui_shots = args.has("--build-ui-shots")
	session.editor_shots = args.has("--editor-shots")
	session.art_ui_shots = args.has("--art-ui-shots")
	session.hud_shots = args.has("--hud-shots")
	session.tunnel_shots = args.has("--tunnel-shots")
	session.tutorial_shots = args.has("--tutorial-shots")
	session.painted_bases = args.has("--painted-bases")
	session.orc_size_shots = args.has("--orc-size-shots")
	var stills_at = args.find("--scale-stills")
	if stills_at >= 0:
		session.scale_stills = "stills"
		if stills_at + 1 < args.size() and not str(args[stills_at + 1]).begins_with("--"):
			session.scale_stills = str(args[stills_at + 1])
	var replay_at = args.find("--replay")
	if replay_at >= 0 and replay_at + 1 < args.size():
		session.replay_path = str(args[replay_at + 1])
	var factions_at = args.find("--factions")
	if factions_at >= 0 and factions_at + 1 < args.size():
		session.replay_factions = str(args[factions_at + 1])
	session.name = "Session"
	add_child(session)
