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
	session.painted_bases = args.has("--painted-bases")
	var stills_at = args.find("--scale-stills")
	if stills_at >= 0:
		session.scale_stills = "stills"
		if stills_at + 1 < args.size() and not str(args[stills_at + 1]).begins_with("--"):
			session.scale_stills = str(args[stills_at + 1])
	var replay_at = args.find("--replay")
	if replay_at >= 0 and replay_at + 1 < args.size():
		session.replay_path = str(args[replay_at + 1])
	session.name = "Session"
	add_child(session)
