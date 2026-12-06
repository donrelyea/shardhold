class_name AudioDirector
extends Node

## Presentation-only audio. Buses, procedural SFX, and a music folder
## Don can drop real tracks into. Nothing here touches the simulation.

const RATE := 22050

var session = null
var streams: Dictionary = {}
var pool: Array = []
var music: AudioStreamPlayer
var voice_until: float = 0.0
var alert_until: float = 0.0
var hit_until: float = 0.0
var gather_until: float = 0.0
var shot_until: float = 0.0
var prev: Dictionary = {}
var prev_selected: Array = []
var prev_trained: Dictionary = {}
var prev_defeated: Dictionary = {}
var saw_match: bool = false
var noise_state: int = 123456789


func _ready() -> void:
	_ensure_buses()
	_load_settings()
	_build_streams()
	music = AudioStreamPlayer.new()
	music.bus = "Music"
	music.name = "Music"
	add_child(music)
	for i in 12:
		var player = AudioStreamPlayer.new()
		player.bus = "SFX"
		add_child(player)
		pool.append(player)
	play_bed("menu")


func _ensure_buses() -> void:
	for bus_name in ["Music", "SFX", "Voice", "UI"]:
		var found = false
		for i in AudioServer.bus_count:
			if AudioServer.get_bus_name(i) == bus_name:
				found = true
				break
		if found:
			continue
		AudioServer.add_bus()
		var idx = AudioServer.bus_count - 1
		AudioServer.set_bus_name(idx, bus_name)
		AudioServer.set_bus_send(idx, "Master")


func bus_linear(bus_name: String) -> float:
	var idx = AudioServer.get_bus_index(bus_name)
	if idx < 0:
		return 1.0
	return db_to_linear(AudioServer.get_bus_volume_db(idx))


func set_bus_linear(bus_name: String, value: float) -> void:
	var idx = AudioServer.get_bus_index(bus_name)
	if idx < 0:
		return
	var v = clampf(value, 0.0, 1.0)
	if v <= 0.001:
		AudioServer.set_bus_volume_db(idx, -80.0)
	else:
		AudioServer.set_bus_volume_db(idx, linear_to_db(v))
	_save_settings()


func play_bed(which: String) -> void:
	var stream = _music_file(which)
	if stream == null:
		stream = streams.get("bed_" + which, null)
	if stream == null or music == null:
		return
	if music.stream == stream and music.playing:
		return
	music.stream = stream
	music.play()


func observe(sim: SimWorld) -> void:
	if sim == null or sim.players.is_empty():
		if saw_match:
			play_bed("menu")
			saw_match = false
		return
	if not saw_match:
		saw_match = true
		play_bed("match")
		prev.clear()
	var slot = 0
	if session != null:
		slot = int(session.local_slot)
	var now = {}
	for e in sim.entities:
		if not e.alive:
			continue
		now[e.id] = true
		var row = prev.get(e.id, {})
		var pos = _entity_pos(e)
		if row.is_empty():
			if e.kind == SimEntity.Kind.BUILDING and not e.complete:
				play_at("SFX", "place", pos)
			if e.kind == SimEntity.Kind.PROJECTILE:
				_play_shot(e, pos)
		else:
			if e.kind == SimEntity.Kind.BUILDING and not bool(row.get("complete", true)) and e.complete:
				play_at("SFX", "built", pos)
			if e.kind == SimEntity.Kind.UNIT and int(row.get("order", -1)) != e.order and e.owner == slot:
				_ack(e, pos)
			if e.was_hit:
				_hit(e, pos, slot)
			if e.order == SimEntity.Order.GATHER and e.owner == slot and int(row.get("gather", -1)) != e.gather_timer:
				_gather(e, pos)
		prev[e.id] = {"order": e.order, "complete": e.complete, "gather": e.gather_timer, "kind": e.kind}
	for id in prev.keys():
		if now.has(id):
			continue
		var gone = prev[id]
		if int(gone.get("kind", 0)) == SimEntity.Kind.UNIT:
			play_at("SFX", "death", Vector2.ZERO)
		prev.erase(id)
	for p in sim.players:
		var was = bool(prev_defeated.get(p.id, false))
		if p.defeated and not was:
			if p.id == slot:
				play_bus("UI", "defeat")
			else:
				var any_left = false
				for other in sim.players:
					if other.id != slot and not other.defeated:
						any_left = true
				if not any_left:
					play_bus("UI", "victory")
		prev_defeated[p.id] = p.defeated
		var trained = p.units_trained
		if p.id == slot and int(prev_trained.get(p.id, trained)) < trained:
			play_bus("UI", "trained")
		prev_trained[p.id] = trained
	if session != null:
		var selected: Array = session.selected
		if selected.size() != prev_selected.size() or (not selected.is_empty() and selected[0] != (prev_selected[0] if not prev_selected.is_empty() else -1)):
			if not selected.is_empty():
				play_bus("UI", "select")
		prev_selected = selected.duplicate()


func _ack(e: SimEntity, pos: Vector2) -> void:
	var now = Time.get_ticks_msec() / 1000.0
	if e.order == SimEntity.Order.MOVE or e.order == SimEntity.Order.ATTACK_MOVE or e.order == SimEntity.Order.GATHER:
		play_at("SFX", "move", pos)
		if now >= voice_until:
			voice_until = now + 1.1
			play_bus("Voice", _voice_key(e, "yes"))
	elif e.order == SimEntity.Order.ATTACK:
		play_at("SFX", "attack", pos)
		if now >= voice_until:
			voice_until = now + 1.1
			play_bus("Voice", _voice_key(e, "attack"))


func _voice_key(e: SimEntity, which: String) -> String:
	var faction = "human"
	if session != null and session.sim != null and e.owner >= 0 and e.owner < session.sim.players.size():
		faction = session.sim.players[e.owner].faction
	var key = "voice_%s_%s" % [faction, which]
	if streams.has(key):
		return key
	return "voice_human_" + which


func _hit(e: SimEntity, pos: Vector2, slot: int) -> void:
	var now = Time.get_ticks_msec() / 1000.0
	if now >= hit_until:
		hit_until = now + 0.07
		var key = "hit_melee"
		if e.attack_type == "pierce":
			key = "hit_pierce"
		elif e.attack_type == "siege":
			key = "hit_siege"
		elif e.attack_type == "magic":
			key = "hit_magic"
		play_at("SFX", key, pos)
	if e.owner == slot and now >= alert_until:
		alert_until = now + 8.0
		play_bus("UI", "alert")


func _gather(e: SimEntity, pos: Vector2) -> void:
	if e.gather_timer % 12 != 0:
		return
	var now = Time.get_ticks_msec() / 1000.0
	if now < gather_until:
		return
	gather_until = now + 0.35
	var key = "chop"
	if e.last_res == SimConst.RES_GOLD or e.last_res == SimConst.RES_STONE:
		key = "mine"
	play_at("SFX", key, pos)


func _play_shot(e: SimEntity, pos: Vector2) -> void:
	var now = Time.get_ticks_msec() / 1000.0
	if now < shot_until:
		return
	shot_until = now + 0.08
	var key = "shot_arrow"
	if e.attack_type == "siege":
		key = "shot_siege"
	elif e.attack_type == "magic":
		key = "shot_magic"
	play_at("SFX", key, pos)


func play_bus(bus_name: String, key: String) -> void:
	play_at(bus_name, key, null)


func play_at(bus_name: String, key: String, world_pos) -> void:
	if not streams.has(key):
		return
	var db = 0.0
	if world_pos != null:
		db = _attenuate(world_pos)
		if db < -50.0:
			return
	var player = _take_player()
	player.bus = bus_name
	player.stream = streams[key]
	player.volume_db = db
	player.play()


func _attenuate(world_pos: Vector2) -> float:
	if session == null or session.camera == null:
		return 0.0
	var zoom = maxf(session.camera.zoom.x, 0.35)
	var vp = get_viewport().get_visible_rect().size / zoom
	var reach = vp.length() * 0.42
	var dist = session.camera.position.distance_to(world_pos)
	if dist >= reach:
		return -80.0
	var remain = 1.0 - dist / reach
	return linear_to_db(clampf(remain, 0.001, 1.0))


func _entity_pos(e: SimEntity) -> Vector2:
	if e.kind == SimEntity.Kind.BUILDING:
		return Vector2((e.tile_x + e.fw * 0.5) * SimConst.TILE_PX, (e.tile_y + e.fh * 0.5) * SimConst.TILE_PX)
	return Vector2(float(e.x) / float(SimConst.FP) * SimConst.TILE_PX, float(e.y) / float(SimConst.FP) * SimConst.TILE_PX)


func _take_player() -> AudioStreamPlayer:
	for player in pool:
		if not player.playing:
			return player
	return pool[0]


func _music_file(which: String) -> AudioStream:
	var path = "res://audio/music/%s.ogg" % which
	if not FileAccess.file_exists(path):
		path = "res://audio/music/%s.wav" % which
	if not FileAccess.file_exists(path):
		return null
	var stream = load(path)
	if stream is AudioStream:
		return stream
	return null


func _build_streams() -> void:
	streams["select"] = _tone(880, 40, "square", 0.35)
	streams["move"] = _chord([523, 659], 70, "square", 0.3)
	streams["attack"] = _chord([392, 311], 80, "square", 0.35)
	streams["place"] = _tone(140, 90, "noise", 0.4)
	streams["built"] = _chord([523, 659, 784], 160, "square", 0.35)
	streams["trained"] = _chord([659, 880], 120, "square", 0.3)
	streams["chop"] = _tone(180, 50, "noise", 0.28)
	streams["mine"] = _tone(520, 40, "square", 0.22)
	streams["death"] = _chord([330, 220, 140], 180, "square", 0.35)
	streams["alert"] = _chord([880, 698, 880], 220, "square", 0.4)
	streams["victory"] = _chord([523, 659, 784, 1046], 360, "square", 0.4)
	streams["defeat"] = _chord([392, 311, 247, 196], 400, "square", 0.4)
	streams["hit_melee"] = _tone(160, 40, "noise", 0.4)
	streams["hit_pierce"] = _tone(980, 30, "square", 0.25)
	streams["hit_siege"] = _tone(70, 120, "noise", 0.55)
	streams["hit_magic"] = _chord([740, 988], 70, "square", 0.28)
	streams["shot_arrow"] = _tone(640, 40, "square", 0.18)
	streams["shot_siege"] = _tone(90, 80, "noise", 0.4)
	streams["shot_magic"] = _tone(420, 60, "square", 0.22)
	var motifs = {
		"human": {"yes": [523, 659], "attack": [440, 349]},
		"orc": {"yes": [196, 247], "attack": [165, 130]},
		"elf": {"yes": [880, 1174], "attack": [784, 988]},
		"dwarf": {"yes": [220, 277], "attack": [196, 165]},
		"goblin": {"yes": [466, 349, 523], "attack": [392, 311, 466]},
	}
	for faction in motifs.keys():
		for which in motifs[faction].keys():
			streams["voice_%s_%s" % [faction, which]] = _chord(motifs[faction][which], 90, "square", 0.32)
	streams["bed_menu"] = _loop(_arpeggio([220, 277, 330, 277], 180, 0.12))
	streams["bed_match"] = _loop(_arpeggio([110, 165, 196, 165], 220, 0.08))


func _tone(freq: float, ms: int, wave: String, vol: float) -> AudioStreamWAV:
	return _chord([freq], ms, wave, vol)


func _chord(freqs: Array, ms: int, wave: String, vol: float) -> AudioStreamWAV:
	var chunks: Array = []
	for freq in freqs:
		chunks.append(_render(float(freq), ms, wave, vol))
	var total = 0
	for chunk in chunks:
		total += chunk.size()
	var data = PackedByteArray()
	data.resize(total)
	var at = 0
	for chunk in chunks:
		for i in chunk.size():
			data[at + i] = chunk[i]
		at += chunk.size()
	return _wav(data)


func _arpeggio(freqs: Array, ms: int, vol: float) -> PackedByteArray:
	var data = PackedByteArray()
	for freq in freqs:
		var chunk = _render(float(freq), ms, "square", vol)
		var at = data.size()
		data.resize(at + chunk.size())
		for i in chunk.size():
			data[at + i] = chunk[i]
	return data


func _render(freq: float, ms: int, wave: String, vol: float) -> PackedByteArray:
	var n = maxi(1, int(RATE * float(ms) / 1000.0))
	var data = PackedByteArray()
	data.resize(n * 2)
	for i in n:
		var t = float(i) / float(RATE)
		var env = 1.0 - float(i) / float(n)
		env = env * env
		var s = 0.0
		if wave == "noise":
			s = _noise()
		elif wave == "square":
			s = 1.0 if fmod(t * freq, 1.0) < 0.5 else -1.0
		else:
			s = sin(TAU * freq * t)
		var sample = int(clampf(s * env * vol, -1.0, 1.0) * 32000.0)
		data.encode_s16(i * 2, sample)
	return data


func _noise() -> float:
	noise_state = int(noise_state * 1103515245 + 12345) & 0x7fffffff
	return float((noise_state % 2000) - 1000) / 1000.0


func _wav(data: PackedByteArray) -> AudioStreamWAV:
	var stream = AudioStreamWAV.new()
	stream.format = AudioStreamWAV.FORMAT_16_BITS
	stream.mix_rate = RATE
	stream.stereo = false
	stream.data = data
	return stream


func _loop(data: PackedByteArray) -> AudioStreamWAV:
	var stream = _wav(data)
	stream.loop_mode = AudioStreamWAV.LOOP_FORWARD
	stream.loop_begin = 0
	stream.loop_end = data.size() / 2
	return stream


func _load_settings() -> void:
	var cfg = ConfigFile.new()
	var defaults = {"Master": 1.0, "Music": 0.55, "SFX": 0.8, "Voice": 0.75, "UI": 0.8}
	if cfg.load("user://settings.cfg") == OK:
		for bus_name in defaults.keys():
			var value = float(cfg.get_value("audio", bus_name, defaults[bus_name]))
			set_bus_linear(bus_name, value)
	else:
		for bus_name in defaults.keys():
			set_bus_linear(bus_name, float(defaults[bus_name]))


func _save_settings() -> void:
	var cfg = ConfigFile.new()
	cfg.load("user://settings.cfg")
	for bus_name in ["Master", "Music", "SFX", "Voice", "UI"]:
		cfg.set_value("audio", bus_name, bus_linear(bus_name))
	cfg.save("user://settings.cfg")
