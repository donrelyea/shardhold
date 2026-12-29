class_name Hud
extends Control

## Anchor-based HUD. Reads the simulation; never writes it.

signal stop_pressed
signal attack_pressed
signal build_pressed(type_id: String)
signal train_pressed(unit_id: String)
signal upgrade_pressed(type_id: String)
signal research_pressed(tech_id: String)
signal ability_pressed(ability_id: String)
signal sandbox_pressed(action: String)
signal lesson_menu_pressed
signal lesson_next_pressed

var gold_label: Label
var timber_label: Label
var stone_label: Label
var supply_label: Label
var upkeep_label: Label
var debug_label: Label
var debug_panel: Panel
var select_label: Label
var info_label: Label
var hint_label: Label
var _info_text: String = ""
var _info_until: float = 0.0
var _tree_id: String = ""
var banner: Label
var status_label: Label
var button_row: GridContainer
var button_scroll: ScrollContainer
var bottom_panel: Panel
var command_box: VBoxContainer
var minimap: Control
var ai_column: VBoxContainer
var ai_buttons: Dictionary = {}
var button_key: String = ""
var _buttons: Array = []
var portrait: TextureRect
var research_tip: Label
var research_bar: ProgressBar
var tip_layer: CanvasLayer
var tip_panel: PanelContainer
var _panel_h: float = 168.0
var lesson_panel: Panel
var lesson_title: Label
var lesson_objective: Label
var lesson_hint: Label
var lesson_menu: Button
var lesson_next: Button


func _notification(what: int) -> void:
	if what == NOTIFICATION_RESIZED:
		_fit_command_panel()


func _ready() -> void:
	# set_anchors_preset keeps a zero size when this runs before the canvas has a rect.
	_fill(self)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	theme = _make_theme()
	_build()


func _build() -> void:
	var top = Panel.new()
	_pin_top(top, 46.0)
	top.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(top)
	var row = HBoxContainer.new()
	_fill(row)
	row.offset_left = 12
	row.offset_right = -12
	row.add_theme_constant_override("separation", 18)
	top.add_child(row)
	gold_label = _res_label("Gold 0", Color("f0d56a"))
	timber_label = _res_label("Timber 0", Color("8fd18a"))
	stone_label = _res_label("Stone 0", Color("b7b1a6"))
	supply_label = _res_label("Supply 0/160", Color("f3e6c8"))
	upkeep_label = _res_label("Untaxed", Color("f3e6c8"))
	row.add_child(_icon("icon_gold"))
	row.add_child(gold_label)
	row.add_child(_icon("icon_timber"))
	row.add_child(timber_label)
	row.add_child(_icon("icon_stone"))
	row.add_child(stone_label)
	row.add_child(_icon("icon_supply"))
	row.add_child(supply_label)
	row.add_child(upkeep_label)
	var spacer = Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	spacer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(spacer)
	var title = Label.new()
	title.text = "Shardhold"
	title.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(title)

	var bottom = Panel.new()
	bottom_panel = bottom
	_pin_bottom(bottom, 168.0)
	bottom.mouse_filter = Control.MOUSE_FILTER_STOP
	bottom.clip_contents = true
	add_child(bottom)
	var box = VBoxContainer.new()
	command_box = box
	_fill(box)
	box.offset_left = 12
	box.offset_top = 6
	box.offset_right = -16
	box.offset_bottom = -4
	box.add_theme_constant_override("separation", 2)
	bottom.add_child(box)
	portrait = TextureRect.new()
	portrait.custom_minimum_size = Vector2(36, 36)
	portrait.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	portrait.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	portrait.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	box.add_child(portrait)
	select_label = Label.new()
	select_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_child(select_label)
	info_label = Label.new()
	info_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	info_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	info_label.clip_text = false
	info_label.add_theme_font_size_override("font_size", 14)
	info_label.add_theme_color_override("font_color", Color("f0d56a"))
	box.add_child(info_label)
	status_label = Label.new()
	status_label.visible = false
	status_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_child(status_label)
	button_scroll = ScrollContainer.new()
	button_scroll.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	button_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	button_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_SHOW_NEVER
	button_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_SHOW_NEVER
	button_scroll.custom_minimum_size = Vector2(0, 56)
	button_scroll.clip_contents = false
	box.add_child(button_scroll)
	button_row = GridContainer.new()
	button_row.columns = 6
	button_row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	button_row.add_theme_constant_override("h_separation", 6)
	button_row.add_theme_constant_override("v_separation", 2)
	button_scroll.add_child(button_row)
	if not get_viewport().size_changed.is_connected(_fit_command_panel):
		get_viewport().size_changed.connect(_fit_command_panel)
	_fit_command_panel()

	var dbg = Panel.new()
	debug_panel = dbg
	dbg.anchor_left = 0.0
	dbg.anchor_top = 0.0
	dbg.anchor_right = 0.0
	dbg.anchor_bottom = 0.0
	dbg.offset_left = 8
	dbg.offset_top = 50
	dbg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(dbg)
	debug_label = Label.new()
	debug_label.position = Vector2(5, 4)
	debug_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	debug_label.autowrap_mode = TextServer.AUTOWRAP_OFF
	debug_label.clip_text = false
	debug_label.add_theme_font_size_override("font_size", 11)
	debug_label.add_theme_constant_override("line_spacing", 1)
	dbg.add_child(debug_label)
	_size_debug_panel()

	banner = Label.new()
	banner.anchor_left = 0.5
	banner.anchor_right = 0.5
	banner.anchor_top = 0.0
	banner.anchor_bottom = 0.0
	banner.offset_left = -220
	banner.offset_right = 220
	banner.offset_top = 56
	banner.offset_bottom = 92
	banner.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	banner.add_theme_font_size_override("font_size", 22)
	banner.mouse_filter = Control.MOUSE_FILTER_IGNORE
	banner.visible = false
	add_child(banner)
	_build_lesson()

	minimap = Minimap.new()
	minimap.custom_minimum_size = Vector2(148, 148)
	minimap.anchor_left = 1.0
	minimap.anchor_right = 1.0
	minimap.anchor_top = 1.0
	minimap.anchor_bottom = 1.0
	minimap.offset_left = -168.0
	minimap.offset_right = -12.0
	minimap.offset_top = -280.0
	minimap.offset_bottom = -128.0
	minimap.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(minimap)
	_build_ai_column()
	_build_tip_layer()


func sync(session) -> void:
	var sim = session.sim
	if sim == null or sim.players.is_empty() or bool(session.get("hide_chrome")):
		visible = false
		if tip_panel != null:
			tip_panel.visible = false
		return
	visible = true
	var slot = int(session.local_slot)
	if slot < 0 or slot >= sim.players.size():
		slot = 0
	var p = sim.players[slot]
	gold_label.text = "Gold  %d" % p.gold
	timber_label.text = "Timber  %d" % p.timber
	stone_label.text = "Stone  %d" % p.stone
	supply_label.text = "Supply  %d/%d" % [p.supply, sim.lib.supply_cap]
	upkeep_label.text = sim.lib.upkeep_label(p.supply)
	var fps = int(Engine.get_frames_per_second())
	var ping = ""
	if session.lan != null and session.lan.state == "playing":
		ping = "\nping  %d ms\ndelay  %d" % [session.lan.ping_ms, session.lan.input_delay]
	debug_label.text = "tick  %d\nhash  %s\nfps  %d\nseed  %d\nsupply  %d/%d\n%s%s" % [
		sim.tick,
		StateHash.hex(sim.last_hash),
		fps,
		sim.seed,
		p.supply,
		sim.lib.supply_cap,
		sim.lib.upkeep_label(p.supply),
		ping,
	]
	_fit_debug_height()
	_sync_ai_column(session)
	select_label.text = _selection_text(session)
	status_label.text = _status_text(session)
	_sync_buttons(session)
	_show_research_tip(session)
	banner.visible = false
	banner.text = ""
	if session.playing_replay:
		banner.visible = true
		banner.text = "REPLAY"
		if session.replay_done:
			banner.text = "REPLAY ENDED"
	elif session.paused:
		banner.visible = true
		banner.text = "PAUSED"
	elif session.lan != null and session.lan.state == "desync":
		banner.visible = true
		banner.text = "DESYNC DETECTED"
	elif session.lan != null and session.lan.opponent_left:
		banner.visible = true
		banner.text = "WAITING FOR PLAYER"
	elif p.defeated:
		banner.visible = true
		banner.text = "DEFEAT"
	elif _enemies_defeated(sim, slot):
		banner.visible = true
		banner.text = "VICTORY"
	if session.status_text != "":
		status_label.text = session.status_text
	_sync_portrait(session, slot)
	_sync_lesson(session)
	minimap.sim = sim
	minimap.session = session
	minimap.queue_redraw()


func _build_lesson() -> void:
	lesson_panel = Panel.new()
	lesson_panel.name = "Lesson"
	lesson_panel.visible = false
	lesson_panel.anchor_left = 0.5
	lesson_panel.anchor_right = 0.5
	lesson_panel.anchor_top = 0.0
	lesson_panel.anchor_bottom = 0.0
	lesson_panel.offset_left = -340
	lesson_panel.offset_right = 340
	# Flush with the bottom of the 46 px resource bar. No gap, no overlap.
	lesson_panel.offset_top = 46
	lesson_panel.offset_bottom = 230
	lesson_panel.mouse_filter = Control.MOUSE_FILTER_STOP
	var frame = StyleBoxFlat.new()
	frame.bg_color = Color("16130f")
	frame.border_color = Color("8d7344")
	frame.set_border_width_all(2)
	frame.content_margin_left = 12
	frame.content_margin_right = 12
	frame.content_margin_top = 8
	frame.content_margin_bottom = 8
	lesson_panel.add_theme_stylebox_override("panel", frame)
	add_child(lesson_panel)
	var box = VBoxContainer.new()
	_fill(box)
	box.offset_left = 12
	box.offset_top = 8
	box.offset_right = -12
	box.offset_bottom = -8
	box.add_theme_constant_override("separation", 4)
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	lesson_panel.add_child(box)
	lesson_title = Label.new()
	lesson_title.add_theme_font_size_override("font_size", 18)
	lesson_title.add_theme_color_override("font_color", Color("f3e6c8"))
	lesson_title.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_child(lesson_title)
	lesson_objective = Label.new()
	lesson_objective.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	lesson_objective.add_theme_font_size_override("font_size", 15)
	lesson_objective.add_theme_color_override("font_color", Color("f0d56a"))
	lesson_objective.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_child(lesson_objective)
	lesson_hint = Label.new()
	lesson_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	lesson_hint.add_theme_font_size_override("font_size", 13)
	lesson_hint.add_theme_color_override("font_color", Color("e7d7b8"))
	lesson_hint.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_child(lesson_hint)
	var row = HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_child(row)
	lesson_menu = Button.new()
	lesson_menu.text = "Tutorial menu"
	lesson_menu.focus_mode = Control.FOCUS_NONE
	lesson_menu.pressed.connect(func(): lesson_menu_pressed.emit())
	row.add_child(lesson_menu)
	lesson_next = Button.new()
	lesson_next.text = "Next lesson"
	lesson_next.focus_mode = Control.FOCUS_NONE
	lesson_next.visible = false
	lesson_next.pressed.connect(func(): lesson_next_pressed.emit())
	row.add_child(lesson_next)


func clear_lesson_chrome() -> void:
	_info_text = ""
	_info_until = 0.0
	_tree_id = ""
	if tip_panel != null:
		tip_panel.visible = false


func _sync_lesson(session) -> void:
	if lesson_panel == null:
		return
	var lesson = session.get("tutorial")
	if lesson == null or session.sim == null:
		lesson_panel.visible = false
		return
	lesson_panel.visible = true
	lesson_title.text = "%d  %s" % [int(lesson.index) + 1, str(lesson.title)]
	lesson_objective.text = lesson.objective_text(session.sim)
	lesson_hint.text = lesson.hint_text(session.sim)
	var finished = bool(session.get("tutorial_saved"))
	lesson_next.visible = finished
	lesson_menu.visible = true
	if finished and int(lesson.index) + 1 >= TutorialLesson.count():
		lesson_next.text = "Skirmish"
	else:
		lesson_next.text = "Next lesson"
	lesson_panel.offset_top = 46.0
	lesson_panel.offset_bottom = 230.0


func _enemies_defeated(sim, slot: int) -> bool:
	var any = false
	for other in sim.players:
		if other.id == slot:
			continue
		any = true
		if not other.defeated:
			return false
	return any


func _sync_portrait(session, slot: int) -> void:
	if portrait == null:
		return
	var shown = null
	for id in session.selected:
		var e = session.sim.entity_by_id(int(id))
		if e != null and e.alive and e.owner == slot and e.kind == SimEntity.Kind.UNIT:
			shown = e
			break
	if shown == null:
		portrait.texture = null
		return
	var lib = SpriteLib.get_shared()
	var spec = lib.unit_spec(shown.type_id)
	if spec.is_empty():
		return
	var tex = lib.sheet_texture(spec, "idle", _team_color(session.sim, slot))
	var atlas = AtlasTexture.new()
	atlas.atlas = tex
	var south = lib.direction_index(spec, "s")
	var region = lib.frame_region(spec, "idle", south, 0)
	if lib.chrome_scale_of(spec) > 0.0:
		region = _portrait_crop(tex, region)
	atlas.region = region
	portrait.texture = atlas


## The 36×36 portrait fits the whole idle cell. A chrome_scale unit's cell
## is often taller or wider than the body, so crop to the painted pixels.
func _portrait_crop(tex: Texture2D, region: Rect2) -> Rect2:
	if tex == null:
		return region
	var img = tex.get_image()
	if img == null:
		return region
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
			if img.get_pixel(x0 + xx, y0 + yy).a <= 0.08:
				continue
			any = true
			min_x = mini(min_x, xx)
			min_y = mini(min_y, yy)
			max_x = maxi(max_x, xx)
			max_y = maxi(max_y, yy)
	if not any:
		return region
	var pad = 2
	min_x = maxi(0, min_x - pad)
	min_y = maxi(0, min_y - pad)
	max_x = mini(w - 1, max_x + pad)
	max_y = mini(h - 1, max_y + pad)
	return Rect2(float(x0 + min_x), float(y0 + min_y), float(max_x - min_x + 1), float(max_y - min_y + 1))


func _team_color(sim, owner: int) -> Color:
	if owner < 0 or owner >= sim.players.size():
		return Color.WHITE
	var p = sim.players[owner]
	if int(p.team_r) >= 0:
		return Color(float(p.team_r) / 255.0, float(p.team_g) / 255.0, float(p.team_b) / 255.0)
	var faction = sim.lib.faction(p.faction)
	if faction == null:
		return Color.WHITE
	return Color(faction.color_r / 255.0, faction.color_g / 255.0, faction.color_b / 255.0)


func _icon(item_name: String) -> TextureRect:
	var icon = TextureRect.new()
	icon.custom_minimum_size = Vector2(16, 16)
	icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	icon.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	icon.texture = SpriteLib.get_shared().ui_atlas(item_name)
	icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return icon


func _selection_text(session) -> String:
	var sim = session.sim
	var ids: Array = session.selected
	if ids.is_empty():
		if session.get("tutorial") != null:
			return "Nothing selected."
		return "Nothing selected. Workers gather gold and timber, then haul it back to the hall."
	if ids.size() == 1:
		var e = sim.entity_by_id(int(ids[0]))
		if e == null:
			return ""
		return _one_line(sim, e)
	var n_units = 0
	for id in ids:
		var e = sim.entity_by_id(int(id))
		if e != null and e.kind == SimEntity.Kind.UNIT:
			n_units += 1
	return "%d selected  ·  %d units" % [ids.size(), n_units]


func _one_line(sim, e) -> String:
	var name = e.type_id
	if e.kind == SimEntity.Kind.UNIT:
		var u = sim.lib.unit(e.type_id)
		if u != null:
			name = u.display_name
	elif e.kind == SimEntity.Kind.BUILDING:
		var b = sim.lib.building(e.type_id)
		if b != null:
			name = b.display_name
	elif e.kind == SimEntity.Kind.RESOURCE:
		if e.resource_type == SimConst.RES_GOLD:
			name = "Gold mine"
		else:
			name = "Timber"
		return "%s   %d left" % [name, e.resource_left]
	var order = _order_name(sim, e)
	return "%s   HP %d/%d   Armor %d   %s" % [name, e.hp, e.hp_max, e.armor, order]


func _order_name(sim, e) -> String:
	if e.kind == SimEntity.Kind.BUILDING:
		if not e.complete and e.build_time > 0:
			var pct = int(e.progress * 100 / maxi(1, e.build_time))
			return "Constructing %d%%" % pct
		if e.queue.is_empty():
			return "Idle"
		var u = sim.lib.unit(str(e.queue[0]))
		var uname = str(e.queue[0])
		var total = 1
		if u != null:
			uname = u.display_name
			total = u.train_time
		var left = maxi(0, total - e.train_progress)
		var extra = ""
		if e.queue.size() > 1:
			extra = "  +%d queued" % (e.queue.size() - 1)
		return "Training %s  %0.1fs%s" % [uname, float(left) / float(SimConst.TICK_RATE), extra]
	match e.order:
		SimEntity.Order.MOVE:
			return "Moving"
		SimEntity.Order.ATTACK_MOVE:
			return "Attack-moving"
		SimEntity.Order.ATTACK:
			return "Attacking"
		SimEntity.Order.GATHER:
			if e.last_res == SimConst.RES_GOLD:
				return "Mining gold"
			return "Chopping timber"
		SimEntity.Order.RETURN:
			return "Returning cargo (%d)" % e.cargo
		SimEntity.Order.BUILD:
			return "Building"
		_:
			return "Idle"


func _status_text(session) -> String:
	if session.arming == "build":
		return "Place the barracks. Green footprint is legal. Right-click or Esc cancels."
	if session.arming == "attack":
		return "Attack-move: left-click the ground. Units will fight anything they meet."
	return ""


func _sync_buttons(session) -> void:
	var specs = _button_specs(session)
	var key = _signature_of(specs)
	if key != button_key:
		button_key = key
		for child in button_row.get_children():
			child.queue_free()
		_buttons.clear()
		for spec in specs:
			var btn = Button.new()
			btn.text = str(spec["text"])
			btn.focus_mode = Control.FOCUS_NONE
			btn.autowrap_mode = TextServer.AUTOWRAP_OFF
			btn.clip_text = true
			btn.add_theme_font_size_override("font_size", 13)
			btn.custom_minimum_size = Vector2(108, 30)
			btn.gui_input.connect(_on_button_gui.bind(btn))
			btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			btn.size_flags_vertical = Control.SIZE_SHRINK_CENTER
			if int(spec.get("progress", -1)) >= 0:
				var bar = ProgressBar.new()
				bar.max_value = 100
				bar.value = float(spec["progress"])
				bar.show_percentage = false
				bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
				bar.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
				bar.offset_left = 4
				bar.offset_right = -4
				bar.offset_top = -8
				bar.offset_bottom = -3
				var fill = StyleBoxFlat.new()
				fill.bg_color = Color("f0c14a")
				bar.add_theme_stylebox_override("fill", fill)
				var back = StyleBoxFlat.new()
				back.bg_color = Color(0, 0, 0, 0.65)
				bar.add_theme_stylebox_override("background", back)
				btn.add_child(bar)
			var kind = str(spec["kind"])
			var id = str(spec["id"])
			btn.set_meta("id", id)
			btn.set_meta("line", str(spec.get("line", "")))
			btn.set_meta("tip", str(spec.get("tip", "")))
			if kind == "stop":
				btn.pressed.connect(func(): stop_pressed.emit())
			elif kind == "attack":
				btn.pressed.connect(func(): attack_pressed.emit())
			elif kind == "build":
				btn.pressed.connect(func(): build_pressed.emit(id))
			elif kind == "train":
				btn.pressed.connect(func(): train_pressed.emit(id))
			elif kind == "upgrade":
				btn.pressed.connect(func(): upgrade_pressed.emit(id))
			elif kind == "research":
				btn.pressed.connect(func(): research_pressed.emit(id))
			elif kind == "ability":
				btn.pressed.connect(func(): ability_pressed.emit(id))
			elif kind == "sandbox":
				btn.pressed.connect(func(): sandbox_pressed.emit(id))
			button_row.add_child(btn)
			_tighten_button(btn)
			_buttons.append({"button": btn, "spec": spec})
		_fit_command_panel()
	for i in _buttons.size():
		var btn: Button = _buttons[i]["button"]
		if not is_instance_valid(btn) or i >= specs.size():
			continue
		var spec = specs[i]
		_buttons[i]["spec"] = spec
		# Disabled buttons do not receive hover, so locked items stay clickable
		# and the tooltip can explain the requirement. The action checks the flag.
		btn.disabled = false
		btn.set_meta("allowed", bool(spec["enabled"]))
		btn.modulate = Color.WHITE if bool(spec["enabled"]) else Color(0.62, 0.6, 0.55)
		btn.set_meta("line", str(spec.get("line", "")))
		btn.set_meta("tip", str(spec.get("tip", "")))
		var pct = int(spec.get("progress", -1))
		for child in btn.get_children():
			if child is ProgressBar and pct >= 0:
				child.value = pct


func _signature_of(specs: Array) -> String:
	var parts: PackedStringArray = PackedStringArray()
	for spec in specs:
		var bar = "1" if int(spec.get("progress", -1)) >= 0 else "0"
		var flag = "1" if bool(spec.get("enabled", true)) else "0"
		parts.append(str(spec["kind"]) + ":" + str(spec["id"]) + ":" + str(spec["text"]) + ":" + bar + ":" + flag)
	return "|".join(parts)


func _button_specs(session) -> Array:
	var sim = session.sim
	var specs: Array = []
	var units = _selected_units(session)
	var workers = _selected_workers(session)
	if not units.is_empty():
		specs.append({"kind": "stop", "id": "", "text": "Stop  (S)", "enabled": true})
		specs.append({"kind": "attack", "id": "", "text": "Attack-move  (A)", "enabled": true})
		var seen_ability = {}
		var labels = {"shield_wall": "Shield Wall", "berserk": "Berserk", "flame_burst": "Flame Burst", "starfall": "Starfall"}
		for u in units:
			if not labels.has(u.ability) or seen_ability.has(u.ability):
				continue
			seen_ability[u.ability] = true
			specs.append({"kind": "ability", "id": u.ability, "text": str(labels[u.ability]), "enabled": true})
	if not workers.is_empty():
		var slot = int(session.local_slot)
		var faction = sim.lib.faction(sim.players[slot].faction)
		if faction != null:
			var roles = faction.buildings_by_role.keys()
			roles.sort()
			for role in roles:
				var bid = str(faction.buildings_by_role[role])
				var b = sim.lib.building(bid)
				if b == null or not b.buildable:
					continue
				if b.role == "town_hall" and sim._hall_count(slot) > 0:
					continue
				var gate = sim.build_gate(slot, b.id)
				var letter = _build_hotkey(b.role)
				var label = b.display_name
				if letter != "":
					label = letter + " " + label
				specs.append({
					"kind": "build",
					"id": b.id,
					"text": label,
					"enabled": gate == "",
					"line": sim.requirement_line(slot, b),
					"tip": sim.requirement_card(slot, b),
					"hotkey": letter,
				})
	var only = _single_owned_building(session)
	if only != null and only.complete and units.is_empty() and sim.players.size() > 0:
		var walk_fac = sim.lib.faction(sim.players[int(session.local_slot)].faction)
		if walk_fac != null and walk_fac.mobile_buildings:
			specs.append({"kind": "sandbox", "id": "uproot", "text": "Uproot (walk)", "enabled": true})
	if only != null and only.complete and units.is_empty():
		var b = sim.lib.building(only.type_id)
		if b != null:
			for unit_id in b.trains:
				var u = sim.lib.unit(str(unit_id))
				if u == null:
					continue
				var reason = sim.train_block_reason(only.id, u.id)
				var hot = "T" if b.trains.find(unit_id) == 0 else ("R" if b.trains.find(unit_id) == 1 else "")
				var label = "Train " + u.display_name
				if hot != "":
					label = hot + " " + label
				specs.append({
					"kind": "train",
					"id": u.id,
					"text": label,
					"enabled": reason == "",
					"line": sim.train_line(only.id, u.id),
					"tip": sim.train_card(only.id, u.id),
				})
			var faction = sim.lib.faction(sim.players[int(session.local_slot)].faction)
			if faction != null:
				for role in faction.buildings_by_role.keys():
					var nid = str(faction.buildings_by_role[role])
					var nxt = sim.lib.building(nid)
					if nxt != null and nxt.upgrade_of == b.role:
						var gate = sim.build_gate(only.owner, nxt.id)
						var label = "Upgrade " + nxt.display_name
						specs.append({
							"kind": "upgrade",
							"id": nxt.id,
							"text": label,
							"enabled": gate == "",
							"line": sim.requirement_line(only.owner, nxt),
							"tip": sim.requirement_card(only.owner, nxt),
						})
			for tid in sim.lib.techs.keys():
				var tech = sim.lib.techs[tid]
				var hallish = b.role == "town_hall" or b.role == "keep" or b.role == "citadel"
				if str(tech.get("building_role", "")) != b.role and not (hallish and str(tech.get("building_role", "")) == "town_hall"):
					continue
				if str(tech.get("faction", "")) != sim.players[int(session.local_slot)].faction:
					continue
				specs.append({
					"kind": "research",
					"id": str(tid),
					"text": str(tech.get("name", tid)),
					"enabled": bool(tech.get("implemented", false)),
				})
			for uid in sim.lib.upgrades.keys():
				var up = sim.lib.upgrades[uid]
				if str(up.get("building_role", "")) != b.role:
					continue
				var tip = _upgrade_tip(sim, only, str(uid))
				var busy = only.research_id == str(uid)
				var pct = 0
				if busy and only.research_time > 0:
					pct = int(only.research_progress * 100 / only.research_time)
				var label = str(up.get("name", uid))
				specs.append({
					"kind": "research",
					"id": str(uid),
					"text": label,
					"enabled": not busy and _upgrade_ready(sim, only, str(uid)),
					"line": tip.replace("\n", "  "),
					"tip": tip,
					"progress": pct if busy else -1,
				})
	return specs


func _build_tip_layer() -> void:
	tip_layer = CanvasLayer.new()
	tip_layer.layer = 40
	add_child(tip_layer)
	tip_panel = PanelContainer.new()
	tip_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	tip_panel.visible = false
	tip_panel.set_anchors_preset(Control.PRESET_TOP_LEFT)
	var style = StyleBoxFlat.new()
	style.bg_color = Color("1c160f")
	style.border_color = Color("d4b06a")
	style.set_border_width_all(1)
	style.content_margin_left = 8
	style.content_margin_right = 8
	style.content_margin_top = 6
	style.content_margin_bottom = 6
	tip_panel.add_theme_stylebox_override("panel", style)
	tip_layer.add_child(tip_panel)
	var tip_box = VBoxContainer.new()
	tip_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	tip_panel.add_child(tip_box)
	research_tip = Label.new()
	research_tip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	research_tip.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	research_tip.custom_minimum_size = Vector2(420, 0)
	research_tip.add_theme_font_size_override("font_size", 15)
	research_tip.add_theme_color_override("font_color", Color("fff6df"))
	tip_box.add_child(research_tip)
	research_bar = ProgressBar.new()
	research_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	research_bar.custom_minimum_size = Vector2(260, 10)
	research_bar.max_value = 100
	research_bar.show_percentage = false
	var fill = StyleBoxFlat.new()
	fill.bg_color = Color("f0c14a")
	research_bar.add_theme_stylebox_override("fill", fill)
	var back = StyleBoxFlat.new()
	back.bg_color = Color(0, 0, 0, 0.65)
	research_bar.add_theme_stylebox_override("background", back)
	tip_box.add_child(research_bar)


func _on_button_gui(ev: InputEvent, btn: Button) -> void:
	if ev is InputEventMouseButton and ev.pressed and ev.button_index == MOUSE_BUTTON_RIGHT:
		_tree_id = str(btn.get_meta("id")) if btn.has_meta("id") else ""
		btn.accept_event()


func _show_research_tip(session) -> void:
	if info_label == null:
		return
	var now = Time.get_ticks_msec() / 1000.0
	var forced = str(session.get("forced_tip"))
	var line = ""
	var hovered_id = ""
	if forced != "":
		for entry in _buttons:
			if str(entry["spec"].get("id", "")) == forced:
				line = str(entry["spec"].get("line", ""))
				break
		if bool(session.get("force_tree")):
			_tree_id = forced
	else:
		var hovered = get_viewport().gui_get_hovered_control()
		if hovered is Button and hovered.has_meta("line"):
			hovered_id = str(hovered.get_meta("id")) if hovered.has_meta("id") else ""
			line = str(hovered.get_meta("line"))
			if _tree_id != "" and hovered_id != _tree_id:
				_tree_id = ""
	if line != "":
		if not line.ends_with("build tree"):
			line += "    Right-click for build tree"
		_info_text = line
		_info_until = now + 5.0
	elif str(session.status_text) != "" and now < float(session.status_until):
		_info_text = str(session.status_text)
		_info_until = float(session.status_until)
	if now > _info_until and forced == "" and hovered_id == "":
		_info_text = ""
	info_label.text = _info_text
	_place_tree_popup(session)


func _place_tree_popup(session) -> void:
	if tip_panel == null or research_tip == null:
		return
	var anchor: Control = null
	var text = ""
	if _tree_id != "":
		for entry in _buttons:
			if str(entry["spec"].get("id", "")) == _tree_id and is_instance_valid(entry["button"]):
				text = str(entry["spec"].get("tip", ""))
				anchor = entry["button"]
				break
	if text == "" or anchor == null:
		tip_panel.visible = false
		return
	research_tip.text = text
	if research_bar != null:
		research_bar.visible = false
	tip_panel.visible = true
	tip_panel.reset_size()
	var sz = tip_panel.get_combined_minimum_size()
	var vp = get_viewport_rect().size
	var rect = anchor.get_global_rect()
	var x = rect.position.x
	var y = rect.position.y - sz.y - 6.0
	tip_panel.position = Vector2(clampf(x, 4.0, maxf(4.0, vp.x - sz.x - 4.0)), clampf(y, 4.0, maxf(4.0, vp.y - sz.y - 4.0)))


func _upgrade_ready(sim, building, uid: String) -> bool:
	if building.research_id != "":
		return false
	var up = sim.lib.upgrades.get(uid, {})
	var levels = up.get("levels", [])
	var have = sim.lib.tech_level(sim.players[building.owner].techs, uid)
	if have >= levels.size():
		return false
	var row = levels[have]
	if int(row.get("tier", 1)) > sim.player_tier(building.owner):
		return false
	var req = str(row.get("tech_req", ""))
	if req != "":
		var parts = req.split("=")
		if parts.size() == 2 and sim.lib.tech_level(sim.players[building.owner].techs, parts[0]) < int(parts[1]):
			return false
	var g = int(row.get("gold", 0))
	var t = sim.timber_price(building.owner, int(row.get("timber", 0)))
	var s = int(row.get("stone", 0))
	var p = sim.players[building.owner]
	return p.gold >= g and p.timber >= t and p.stone >= s


func _upgrade_tip(sim, building, uid: String) -> String:
	var up = sim.lib.upgrades.get(uid, {})
	var name = str(up.get("name", uid))
	var levels = up.get("levels", [])
	var have = sim.lib.tech_level(sim.players[building.owner].techs, uid)
	if have >= levels.size():
		return "%s is fully researched." % name
	var row = levels[have]
	var lines: PackedStringArray = PackedStringArray()
	lines.append("%s, level %d" % [name, int(row.get("level", have + 1))])
	var cost = "%dg" % int(row.get("gold", 0))
	var timber = sim.timber_price(building.owner, int(row.get("timber", 0)))
	if timber > 0:
		cost += "  %dt" % timber
	if int(row.get("stone", 0)) > 0:
		cost += "  %ds" % int(row.get("stone", 0))
	lines.append("Cost  " + cost)
	lines.append("Time  %0.1fs" % (float(int(row.get("time", 0))) / float(SimConst.TICK_RATE)))
	var tier = int(row.get("tier", 1))
	if tier > 1:
		if sim.player_tier(building.owner) >= tier:
			lines.append("Hall tier %d (met)" % tier)
		else:
			lines.append("MISSING: hall tier %d" % tier)
	var req = str(row.get("tech_req", ""))
	if req != "":
		var parts = req.split("=")
		var need_name = parts[0].replace("_", " ")
		var need_lv = 1
		if parts.size() == 2:
			need_lv = int(parts[1])
		var got = sim.lib.tech_level(sim.players[building.owner].techs, parts[0])
		if got >= need_lv:
			lines.append("Requires %s %d (met)" % [need_name, need_lv])
		else:
			lines.append("MISSING: %s %d" % [need_name, need_lv])
	else:
		lines.append("No earlier research required")
	if _smith_note(uid):
		lines.append("Infantry and pike: 10% less gold, 20% faster training")
	if building.research_id == uid and building.research_time > 0:
		var pct = int(building.research_progress * 100 / building.research_time)
		lines.append("In progress  %d%%" % pct)
	return "\n".join(lines)


func _smith_note(uid: String) -> bool:
	return uid == "melee_weapons"


func _selected_units(session) -> Array:
	var out: Array = []
	for id in session.selected:
		var e = session.sim.entity_by_id(int(id))
		if e != null and e.alive and e.owner == int(session.local_slot) and e.kind == SimEntity.Kind.UNIT:
			out.append(e)
	return out


func _selected_workers(session) -> Array:
	var out: Array = []
	for e in _selected_units(session):
		if e.role == "worker":
			out.append(e)
	return out


func _single_owned_building(session):
	var found = null
	var count = 0
	for id in session.selected:
		var e = session.sim.entity_by_id(int(id))
		if e == null or not e.alive:
			continue
		if e.kind == SimEntity.Kind.UNIT:
			return null
		if e.kind == SimEntity.Kind.BUILDING and e.owner == int(session.local_slot):
			found = e
			count += 1
	if count == 1:
		return found
	return null


func _fit_command_panel() -> void:
	if bottom_panel == null or button_row == null or button_scroll == null:
		return
	var vp = get_viewport_rect().size
	if vp.x < 64 or vp.y < 64:
		return
	var btn_h = 30.0
	var gap = 2.0
	# Portrait, the selection line, a two-line info row, and a little padding.
	var chrome = 118.0
	var reserve = 196.0 if ai_column != null and ai_column.visible else 24.0
	if command_box != null:
		command_box.offset_right = -reserve
	var n = maxi(1, _buttons.size())
	var usable = vp.x - reserve - 28.0
	if usable < 160.0:
		usable = maxf(80.0, vp.x - 24.0)
	var min_w = 148.0
	var max_cols = int(usable / (min_w + 6.0))
	if max_cols < 2:
		max_cols = 2
	var panel_h = minf(260.0, maxf(140.0, vp.y * 0.32))
	var rows_fit = int((panel_h - chrome) / (btn_h + gap))
	if rows_fit < 1:
		rows_fit = 1
	var cols = int((n + rows_fit - 1) / float(rows_fit))
	if cols < 2 and n > 1:
		cols = 2
	if cols > max_cols:
		cols = max_cols
	var rows = int((n + cols - 1) / float(cols))
	panel_h = chrome + float(rows) * (btn_h + gap) + 8.0
	panel_h = minf(panel_h, vp.y * 0.46)
	_panel_h = panel_h
	_pin_bottom(bottom_panel, panel_h)
	var btn_w = usable / float(cols) - 6.0
	if btn_w < 96.0:
		btn_w = 96.0
	button_row.columns = cols
	for entry in _buttons:
		var btn: Button = entry["button"]
		if is_instance_valid(btn):
			btn.custom_minimum_size = Vector2(btn_w, btn_h)
	_place_corner()


func _build_ai_column() -> void:
	ai_column = VBoxContainer.new()
	ai_column.anchor_left = 1.0
	ai_column.anchor_right = 1.0
	ai_column.anchor_top = 1.0
	ai_column.anchor_bottom = 1.0
	ai_column.offset_left = -168.0
	ai_column.offset_right = -12.0
	ai_column.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ai_column.add_theme_constant_override("separation", 4)
	ai_column.visible = false
	add_child(ai_column)
	var actions = [
		["attack", "AI: Attack now"],
		["attack_point", "AI: Attack point"],
		["hold", "AI: Retreat/Hold"],
		["spawn_ally", "Spawn your soldier"],
		["spawn_enemy", "Spawn AI soldier"],
	]
	for pair in actions:
		var btn = Button.new()
		btn.text = pair[1]
		btn.focus_mode = Control.FOCUS_NONE
		btn.autowrap_mode = TextServer.AUTOWRAP_OFF
		btn.clip_text = true
		btn.custom_minimum_size = Vector2(156, 30)
		btn.add_theme_font_size_override("font_size", 13)
		var action = str(pair[0])
		btn.pressed.connect(func(): sandbox_pressed.emit(action))
		ai_column.add_child(btn)
		_tighten_button(btn)
		ai_buttons[action] = btn


func _sync_ai_column(session) -> void:
	if ai_column == null:
		return
	var sim = session.sim
	var show = sim != null and sim.sandbox
	var was = ai_column.visible
	ai_column.visible = show
	if show:
		var hold: Button = ai_buttons.get("hold")
		if hold != null:
			hold.text = "AI: Release hold" if sim.ai_hold else "AI: Retreat/Hold"
	if was != show:
		_fit_command_panel()
	else:
		_place_corner()


func _place_corner() -> void:
	if minimap == null:
		return
	var map_h = 148.0
	var gap = 6.0
	if ai_column != null and ai_column.visible:
		var stack_h = ai_column.get_combined_minimum_size().y
		if stack_h < 40.0:
			stack_h = 166.0
		ai_column.offset_bottom = -8.0
		ai_column.offset_top = -8.0 - stack_h
		var map_bottom = -8.0 - stack_h - gap
		minimap.offset_bottom = map_bottom
		minimap.offset_top = map_bottom - map_h
	else:
		var map_bottom = -_panel_h - gap
		minimap.offset_bottom = map_bottom
		minimap.offset_top = map_bottom - map_h


func _tighten_button(btn: Button) -> void:
	for state in ["normal", "hover", "pressed", "disabled", "focus"]:
		var box = btn.get_theme_stylebox(state, "Button")
		if box == null:
			continue
		var copy = box.duplicate()
		copy.content_margin_top = 2
		copy.content_margin_bottom = 2
		copy.content_margin_left = 8
		copy.content_margin_right = 8
		btn.add_theme_stylebox_override(state, copy)


func command_band_height() -> float:
	if _panel_h > 40.0:
		return _panel_h
	return 168.0


func _size_debug_panel() -> void:
	if debug_label == null or debug_panel == null:
		return
	# Width stays on the longest line the box can show, so a later upkeep band still fits.
	debug_label.text = "Tithe (keep 40% gold)"
	var wide = debug_label.get_minimum_size().x
	debug_panel.offset_right = debug_panel.offset_left + wide + 10.0
	_fit_debug_height()


func _fit_debug_height() -> void:
	if debug_label == null or debug_panel == null:
		return
	var tall = debug_label.get_minimum_size().y
	debug_panel.offset_bottom = debug_panel.offset_top + tall + 8.0


func _build_hotkey(role: String) -> String:
	var keys = {
		"barracks": "B",
		"farm": "F",
		"lumber_mill": "L",
		"watchtower": "V",
		"mage_tower": "M",
		"blacksmith": "K",
		"archery": "Y",
		"stable": "H",
		"temple": "C",
		"siege": "G",
		"storehouse": "U",
		"market": "O",
		"elite_hall": "N",
		"palisade": "X",
		"stone_wall": "Z",
		"gate": "J",
	}
	return str(keys.get(role, ""))


func _fill(c: Control) -> void:
	c.set_anchor(SIDE_LEFT, 0.0, false)
	c.set_anchor(SIDE_TOP, 0.0, false)
	c.set_anchor(SIDE_RIGHT, 1.0, false)
	c.set_anchor(SIDE_BOTTOM, 1.0, false)
	c.offset_left = 0.0
	c.offset_top = 0.0
	c.offset_right = 0.0
	c.offset_bottom = 0.0


func _pin_top(c: Control, height: float) -> void:
	c.set_anchor(SIDE_LEFT, 0.0, false)
	c.set_anchor(SIDE_RIGHT, 1.0, false)
	c.set_anchor(SIDE_TOP, 0.0, false)
	c.set_anchor(SIDE_BOTTOM, 0.0, false)
	c.offset_left = 0.0
	c.offset_right = 0.0
	c.offset_top = 0.0
	c.offset_bottom = height


func _pin_bottom(c: Control, height: float) -> void:
	c.set_anchor(SIDE_LEFT, 0.0, false)
	c.set_anchor(SIDE_RIGHT, 1.0, false)
	c.set_anchor(SIDE_TOP, 1.0, false)
	c.set_anchor(SIDE_BOTTOM, 1.0, false)
	c.offset_left = 0.0
	c.offset_right = 0.0
	c.offset_bottom = 0.0
	c.offset_top = -height


func _res_label(text: String, color: Color) -> Label:
	var lab = Label.new()
	lab.text = text
	lab.modulate = color
	lab.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return lab


func _make_theme() -> Theme:
	var theme_res = Theme.new()
	var framed = StyleBoxTexture.new()
	framed.texture = SpriteLib.get_shared().ui_atlas("panel")
	var margin = SpriteLib.get_shared().panel_margin()
	framed.texture_margin_left = margin
	framed.texture_margin_right = margin
	framed.texture_margin_top = margin
	framed.texture_margin_bottom = margin
	framed.content_margin_left = 8
	framed.content_margin_right = 8
	framed.content_margin_top = 4
	framed.content_margin_bottom = 4
	theme_res.set_stylebox("panel", "Panel", framed)
	var normal = _button_box(Color("2a241c"), Color("8d7344"))
	var hover = _button_box(Color("3a3226"), Color("d4b06a"))
	var pressed = _button_box(Color("4a3c22"), Color("f0d56a"))
	var disabled = _button_box(Color("1a1714"), Color("4a453c"))
	theme_res.set_stylebox("normal", "Button", normal)
	theme_res.set_stylebox("hover", "Button", hover)
	theme_res.set_stylebox("pressed", "Button", pressed)
	theme_res.set_stylebox("disabled", "Button", disabled)
	theme_res.set_color("font_color", "Button", Color("f3e6c8"))
	theme_res.set_color("font_hover_color", "Button", Color("fff6df"))
	theme_res.set_color("font_pressed_color", "Button", Color("fff6df"))
	theme_res.set_color("font_disabled_color", "Button", Color("6e6758"))
	theme_res.set_color("font_color", "Label", Color("f3e6c8"))
	theme_res.set_font_size("font_size", "Label", 15)
	theme_res.set_font_size("font_size", "Button", 13)
	return theme_res


func _button_box(bg: Color, border: Color) -> StyleBoxFlat:
	var box = StyleBoxFlat.new()
	box.bg_color = bg
	box.border_color = border
	box.set_border_width_all(1)
	box.content_margin_left = 8
	box.content_margin_right = 8
	box.content_margin_top = 4
	box.content_margin_bottom = 4
	return box


class Minimap extends Control:
	var sim: SimWorld
	var session = null
	var _bg: ImageTexture
	var _bg_rev: int = -999
	var _fog: ImageTexture
	var _fog_tick: int = -1
	var _fog_slot: int = -1

	func _ready() -> void:
		mouse_filter = Control.MOUSE_FILTER_STOP

	func _gui_input(event: InputEvent) -> void:
		if event is InputEventMouseButton:
			var mb = event as InputEventMouseButton
			if mb.button_index == MOUSE_BUTTON_LEFT and mb.pressed and session != null:
				_jump(mb.position)
				accept_event()
		elif event is InputEventMouseMotion:
			var mm = event as InputEventMouseMotion
			if mm.button_mask & MOUSE_BUTTON_MASK_LEFT and session != null:
				_jump(mm.position)
				accept_event()

	func _jump(pos: Vector2) -> void:
		if sim == null or size.x <= 1.0:
			return
		var tx = pos.x / size.x * float(sim.map_w * SimConst.TILE_PX)
		var ty = pos.y / size.y * float(sim.map_h * SimConst.TILE_PX)
		session.center_camera(Vector2(tx, ty))

	func _ensure_bg() -> void:
		if sim == null:
			return
		if _bg != null and _bg_rev == sim.terrain_rev:
			return
		var img = Image.create(sim.map_w, sim.map_h, false, Image.FORMAT_RGBA8)
		for y in sim.map_h:
			for x in sim.map_w:
				var tile: int = sim.terrain[y * sim.map_w + x]
				var col = Color("3f6b34")
				if tile == SimConst.TILE_WATER:
					col = Color("24587a")
				elif tile == SimConst.TILE_ROCK:
					col = Color("5c5a56")
				elif tile == SimConst.TILE_TREE:
					col = Color("1b4a28")
				elif tile == SimConst.TILE_GOLD:
					col = Color("e2c15a")
				elif tile == SimConst.TILE_STONE:
					col = Color("9a9a9a")
				img.set_pixel(x, y, col)
		if _bg == null or _bg.get_width() != sim.map_w or _bg.get_height() != sim.map_h:
			_bg = ImageTexture.create_from_image(img)
		else:
			_bg.update(img)
		_bg_rev = sim.terrain_rev

	func _ensure_fog() -> void:
		if sim == null or session == null:
			return
		var slot = int(session.local_slot)
		if _fog != null and _fog_tick == sim.tick and _fog_slot == slot and _fog.get_width() == sim.map_w and _fog.get_height() == sim.map_h:
			return
		var img = Image.create(sim.map_w, sim.map_h, false, Image.FORMAT_RGBA8)
		for y in sim.map_h:
			for x in sim.map_w:
				var seen = sim.fog_at(slot, x, y)
				if seen == 2:
					img.set_pixel(x, y, Color(0, 0, 0, 0))
				elif seen == 0:
					img.set_pixel(x, y, Color(0.02, 0.02, 0.03, 0.92))
				else:
					img.set_pixel(x, y, Color(0, 0, 0, 0.45))
		if _fog == null or _fog.get_width() != sim.map_w or _fog.get_height() != sim.map_h:
			_fog = ImageTexture.create_from_image(img)
		else:
			_fog.update(img)
		_fog_tick = sim.tick
		_fog_slot = slot

	func _draw() -> void:
		draw_rect(Rect2(Vector2.ZERO, size), Color("10140f"))
		if sim == null or session == null:
			return
		_ensure_bg()
		if _bg != null:
			draw_texture_rect(_bg, Rect2(Vector2.ZERO, size), false)
		_ensure_fog()
		if _fog != null:
			draw_texture_rect(_fog, Rect2(Vector2.ZERO, size), false)
		for e in sim.entities:
			if not e.alive or e.kind == SimEntity.Kind.RESOURCE or e.kind == SimEntity.Kind.PROJECTILE:
				continue
			var etx = e.tile_x
			var ety = e.tile_y
			if e.kind == SimEntity.Kind.UNIT:
				etx = e.x / SimConst.FP
				ety = e.y / SimConst.FP
			var seen_e = sim.fog_at(int(session.local_slot), etx, ety)
			if e.owner != int(session.local_slot) and e.kind == SimEntity.Kind.UNIT and seen_e != 2:
				continue
			if e.owner != int(session.local_slot) and e.kind == SimEntity.Kind.BUILDING and seen_e < 1:
				continue
			var palette = [Color("4076c4"), Color("b0302a"), Color("2e8c46"), Color("d4b030"), Color("7840a8"), Color("c4702a"), Color("2a96a0"), Color("dcdcdc")]
			var col = Color("e2c15a")
			if e.owner >= 0 and e.owner < sim.players.size():
				var p = sim.players[e.owner]
				if int(p.team_r) >= 0:
					col = Color(float(p.team_r) / 255.0, float(p.team_g) / 255.0, float(p.team_b) / 255.0)
				else:
					col = palette[e.owner % palette.size()]
			elif e.owner >= 0:
				col = palette[e.owner % palette.size()]
			var px = float(e.x) / float(SimConst.FP) / float(sim.map_w) * size.x
			var py = float(e.y) / float(SimConst.FP) / float(sim.map_h) * size.y
			var s = 3.0
			if e.kind == SimEntity.Kind.BUILDING:
				s = 5.0
			draw_rect(Rect2(px - s * 0.5, py - s * 0.5, s, s), col)
		if session != null and session.camera != null:
			var cam: Camera2D = session.camera
			var vp = get_viewport_rect().size
			var half = vp / (2.0 * cam.zoom.x)
			var left = (cam.position.x - half.x) / float(sim.map_w * SimConst.TILE_PX) * size.x
			var top = (cam.position.y - half.y) / float(sim.map_h * SimConst.TILE_PX) * size.y
			var rw = (half.x * 2.0) / float(sim.map_w * SimConst.TILE_PX) * size.x
			var rh = (half.y * 2.0) / float(sim.map_h * SimConst.TILE_PX) * size.y
			draw_rect(Rect2(left, top, rw, rh), Color(1, 1, 1, 0.9), false, 1.0)
		draw_rect(Rect2(Vector2.ZERO, size), Color("8d7344"), false, 1.0)
