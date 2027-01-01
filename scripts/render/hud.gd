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

const TOP_H := 32.0
const CONSOLE_H := 144.0
const HINT_H := 24.0
const BAND_H := 168.0
const MINIMAP_PX := 128.0
const TRAY_W := 360.0
const TRAY_TEXT_W := 276.0
const PORTRAIT_PX := 56.0
const MINI_PX := 20.0
const ICON_PX := 24.0
const RES_ICON_PX := 16.0
const FILTER := CanvasItem.TEXTURE_FILTER_LINEAR

var gold_label: Label
var timber_label: Label
var stone_label: Label
var supply_label: Label
var upkeep_label: Label
var debug_label: Label
var debug_panel: Panel
var select_label: Label
var select_sub: Label
var stats_label: Label
var hp_bar: ProgressBar
var info_label: Label
var hint_label: Label
var hint_right: Label
var hint_strip: PanelContainer
var _info_text: String = ""
var _info_until: float = 0.0
var _tree_id: String = ""
var banner: Label
var status_label: Label
var button_row: GridContainer
var button_scroll: ScrollContainer
var bottom_panel: Panel
var command_box: VBoxContainer
var command_card: PanelContainer
var selection_tray: PanelContainer
var minimap: Control
var minimap_bay: Control
var ai_column: VBoxContainer
var ai_buttons: Dictionary = {}
var button_key: String = ""
var _buttons: Array = []
var portrait: TextureRect
var portrait_frame: NinePatchRect
var mini_row: HBoxContainer
var research_tip: Label
var research_bar: ProgressBar
var tip_layer: CanvasLayer
var tip_panel: PanelContainer
var tip_icon: TextureRect
var tip_title: Label
var tip_status: Label
var tip_cost: HBoxContainer
var tip_body: VBoxContainer
var _panel_h: float = BAND_H
var lesson_panel: Panel
var lesson_title: Label
var lesson_objective: Label
var lesson_hint: Label
var lesson_menu: Button
var lesson_next: Button
var dev_toggle: Button
var dev_drawer: PanelContainer
var _dev_open: bool = false
var _session = null
var top_bar: PanelContainer


func _notification(what: int) -> void:
	if what == NOTIFICATION_RESIZED:
		_fit_command_panel()


func _ready() -> void:
	_fill(self)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	theme = _make_theme()
	_build()


func _hud() -> HudArt:
	return HudArt.get_shared()


func _linear(c: CanvasItem) -> void:
	c.texture_filter = FILTER


func _build() -> void:
	top_bar = PanelContainer.new()
	_pin_top(top_bar, TOP_H)
	top_bar.mouse_filter = Control.MOUSE_FILTER_STOP
	_linear(top_bar)
	top_bar.add_theme_stylebox_override("panel", _hud().panel_style("panel_top_bar", 10, 4, 10, 4))
	add_child(top_bar)
	var row = HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	top_bar.add_child(row)
	gold_label = _res_label("Gold 0", Color("f0d56a"))
	timber_label = _res_label("Timber 0", Color("8fd18a"))
	stone_label = _res_label("Stone 0", Color("b7b1a6"))
	supply_label = _res_label("Supply 0/160", Color("f3e6c8"))
	upkeep_label = _res_label("Untaxed", Color("f3e6c8"))
	row.add_child(_res_icon("res_gold"))
	row.add_child(gold_label)
	row.add_child(_res_icon("res_timber"))
	row.add_child(timber_label)
	row.add_child(_res_icon("res_stone"))
	row.add_child(stone_label)
	row.add_child(_res_icon("res_supply"))
	row.add_child(supply_label)
	row.add_child(upkeep_label)
	var spacer = Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	spacer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(spacer)
	dev_toggle = Button.new()
	dev_toggle.text = "Dev ▾"
	dev_toggle.focus_mode = Control.FOCUS_NONE
	dev_toggle.custom_minimum_size = Vector2(64, 22)
	dev_toggle.add_theme_font_size_override("font_size", 13)
	_linear(dev_toggle)
	dev_toggle.pressed.connect(_toggle_dev)
	row.add_child(dev_toggle)
	var title = Label.new()
	title.text = "Shardhold"
	title.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(title)

	_build_dev_drawer()

	bottom_panel = Panel.new()
	_pin_bottom(bottom_panel, BAND_H)
	bottom_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bottom_panel.clip_contents = false
	var empty = StyleBoxEmpty.new()
	bottom_panel.add_theme_stylebox_override("panel", empty)
	add_child(bottom_panel)

	var console = PanelContainer.new()
	console.anchor_left = 0.0
	console.anchor_right = 1.0
	console.anchor_top = 1.0
	console.anchor_bottom = 1.0
	console.offset_left = 0.0
	console.offset_right = 0.0
	console.offset_top = -CONSOLE_H
	console.offset_bottom = 0.0
	console.mouse_filter = Control.MOUSE_FILTER_STOP
	_linear(console)
	console.add_theme_stylebox_override("panel", _hud().panel_style("panel_console_frame", 8, 8, 8, 8))
	bottom_panel.add_child(console)

	var bays = HBoxContainer.new()
	bays.set_anchors_preset(Control.PRESET_FULL_RECT)
	bays.offset_left = 8
	bays.offset_right = -8
	bays.offset_top = 0
	bays.offset_bottom = -8
	bays.add_theme_constant_override("separation", 6)
	bays.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bottom_panel.add_child(bays)

	var left = VBoxContainer.new()
	left.add_theme_constant_override("separation", 0)
	left.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bays.add_child(left)
	var left_spacer = Control.new()
	left_spacer.custom_minimum_size = Vector2(0, HINT_H)
	left_spacer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	left.add_child(left_spacer)
	var left_bays = HBoxContainer.new()
	left_bays.add_theme_constant_override("separation", 6)
	left_bays.size_flags_vertical = Control.SIZE_EXPAND_FILL
	left_bays.mouse_filter = Control.MOUSE_FILTER_IGNORE
	left.add_child(left_bays)

	minimap_bay = Control.new()
	minimap_bay.custom_minimum_size = Vector2(MINIMAP_PX, MINIMAP_PX)
	minimap_bay.mouse_filter = Control.MOUSE_FILTER_STOP
	left_bays.add_child(minimap_bay)
	minimap = Minimap.new()
	minimap.set_anchors_preset(Control.PRESET_FULL_RECT)
	minimap.offset_left = 8
	minimap.offset_top = 8
	minimap.offset_right = -8
	minimap.offset_bottom = -8
	minimap.mouse_filter = Control.MOUSE_FILTER_STOP
	minimap_bay.add_child(minimap)
	var map_frame = NinePatchRect.new()
	_hud().apply_nine_patch(map_frame, "panel_minimap_frame")
	map_frame.set_anchors_preset(Control.PRESET_FULL_RECT)
	map_frame.mouse_filter = Control.MOUSE_FILTER_IGNORE
	minimap_bay.add_child(map_frame)

	selection_tray = PanelContainer.new()
	selection_tray.custom_minimum_size = Vector2(TRAY_W, 0)
	selection_tray.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	selection_tray.clip_contents = true
	selection_tray.mouse_filter = Control.MOUSE_FILTER_STOP
	_linear(selection_tray)
	selection_tray.add_theme_stylebox_override("panel", _hud().panel_style("panel_selection_tray", 8, 6, 8, 6))
	left_bays.add_child(selection_tray)
	var tray = VBoxContainer.new()
	tray.add_theme_constant_override("separation", 4)
	tray.mouse_filter = Control.MOUSE_FILTER_IGNORE
	selection_tray.add_child(tray)
	var top_sel = HBoxContainer.new()
	top_sel.add_theme_constant_override("separation", 8)
	top_sel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	tray.add_child(top_sel)
	var port_slot = Control.new()
	port_slot.custom_minimum_size = Vector2(PORTRAIT_PX, PORTRAIT_PX)
	port_slot.mouse_filter = Control.MOUSE_FILTER_IGNORE
	top_sel.add_child(port_slot)
	portrait = TextureRect.new()
	portrait.set_anchors_preset(Control.PRESET_FULL_RECT)
	portrait.offset_left = 4
	portrait.offset_top = 4
	portrait.offset_right = -4
	portrait.offset_bottom = -4
	portrait.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	portrait.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	_linear(portrait)
	portrait.mouse_filter = Control.MOUSE_FILTER_IGNORE
	port_slot.add_child(portrait)
	portrait_frame = NinePatchRect.new()
	_hud().apply_nine_patch(portrait_frame, "panel_portrait_frame")
	portrait_frame.set_anchors_preset(Control.PRESET_FULL_RECT)
	port_slot.add_child(portrait_frame)
	var text_col = VBoxContainer.new()
	text_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	text_col.custom_minimum_size = Vector2(TRAY_TEXT_W, 0)
	text_col.add_theme_constant_override("separation", 1)
	text_col.mouse_filter = Control.MOUSE_FILTER_IGNORE
	text_col.clip_contents = true
	top_sel.add_child(text_col)
	select_label = Label.new()
	select_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	select_label.add_theme_font_size_override("font_size", 16)
	select_label.add_theme_color_override("font_color", Color("f3e6c8"))
	_lock_tray_label(select_label, 22, false)
	text_col.add_child(select_label)
	select_sub = Label.new()
	select_sub.mouse_filter = Control.MOUSE_FILTER_IGNORE
	select_sub.add_theme_font_size_override("font_size", 12)
	select_sub.add_theme_color_override("font_color", Color("c8b48a"))
	_lock_tray_label(select_sub, 16, false)
	text_col.add_child(select_sub)
	hp_bar = ProgressBar.new()
	hp_bar.custom_minimum_size = Vector2(0, 8)
	hp_bar.max_value = 100
	hp_bar.show_percentage = false
	hp_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var hp_fill = StyleBoxFlat.new()
	hp_fill.bg_color = Color("5dbe4a")
	hp_bar.add_theme_stylebox_override("fill", hp_fill)
	var hp_back = StyleBoxFlat.new()
	hp_back.bg_color = Color(0, 0, 0, 0.55)
	hp_bar.add_theme_stylebox_override("background", hp_back)
	text_col.add_child(hp_bar)
	stats_label = Label.new()
	stats_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	stats_label.add_theme_font_size_override("font_size", 12)
	_lock_tray_label(stats_label, 40)
	stats_label.custom_minimum_size = Vector2(TRAY_W - 24.0, 40)
	tray.add_child(stats_label)
	status_label = Label.new()
	status_label.visible = false
	status_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	tray.add_child(status_label)
	mini_row = HBoxContainer.new()
	mini_row.add_theme_constant_override("separation", 3)
	mini_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	tray.add_child(mini_row)

	var right = VBoxContainer.new()
	right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right.size_flags_stretch_ratio = 1.0
	right.size_flags_vertical = Control.SIZE_EXPAND_FILL
	right.add_theme_constant_override("separation", 0)
	right.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bays.add_child(right)
	command_card = PanelContainer.new()
	command_card.size_flags_vertical = Control.SIZE_EXPAND_FILL
	command_card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	command_card.clip_contents = true
	command_card.mouse_filter = Control.MOUSE_FILTER_STOP
	_linear(command_card)
	command_card.add_theme_stylebox_override("panel", _hud().panel_style("panel_command_card", 6, 6, 6, 6))
	command_box = VBoxContainer.new()
	command_box.add_theme_constant_override("separation", 2)
	command_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	command_card.add_child(command_box)
	button_scroll = ScrollContainer.new()
	button_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	button_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	button_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_SHOW_NEVER
	button_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	button_scroll.clip_contents = true
	command_box.add_child(button_scroll)
	button_row = GridContainer.new()
	button_row.columns = 6
	button_row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	button_row.add_theme_constant_override("h_separation", 4)
	button_row.add_theme_constant_override("v_separation", 3)
	button_scroll.add_child(button_row)

	hint_strip = PanelContainer.new()
	hint_strip.custom_minimum_size = Vector2(0, HINT_H)
	hint_strip.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hint_strip.mouse_filter = Control.MOUSE_FILTER_STOP
	_linear(hint_strip)
	hint_strip.add_theme_stylebox_override("panel", _hud().panel_style("panel_hint_strip", 10, 2, 10, 2))
	right.add_child(hint_strip)
	right.add_child(command_card)
	var hint_row = HBoxContainer.new()
	hint_row.add_theme_constant_override("separation", 12)
	hint_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hint_strip.add_child(hint_row)
	info_label = Label.new()
	hint_label = info_label
	info_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	info_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	info_label.clip_text = true
	info_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	info_label.add_theme_font_size_override("font_size", 13)
	info_label.add_theme_color_override("font_color", Color("f0d56a"))
	hint_row.add_child(info_label)
	hint_right = Label.new()
	hint_right.text = "Right-click for build tree"
	hint_right.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hint_right.size_flags_horizontal = Control.SIZE_SHRINK_END
	hint_right.custom_minimum_size = Vector2(168, 0)
	hint_right.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	hint_right.add_theme_font_size_override("font_size", 13)
	hint_right.add_theme_color_override("font_color", Color("f0d56a"))
	hint_row.add_child(hint_right)

	if not get_viewport().size_changed.is_connected(_fit_command_panel):
		get_viewport().size_changed.connect(_fit_command_panel)
	_fit_command_panel()

	banner = Label.new()
	banner.anchor_left = 0.5
	banner.anchor_right = 0.5
	banner.anchor_top = 0.0
	banner.anchor_bottom = 0.0
	banner.offset_left = -220
	banner.offset_right = 220
	banner.offset_top = 42
	banner.offset_bottom = 78
	banner.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	banner.add_theme_font_size_override("font_size", 22)
	banner.mouse_filter = Control.MOUSE_FILTER_IGNORE
	banner.visible = false
	add_child(banner)
	_build_lesson()
	_build_tip_layer()


func _build_dev_drawer() -> void:
	dev_drawer = PanelContainer.new()
	dev_drawer.visible = false
	dev_drawer.anchor_left = 1.0
	dev_drawer.anchor_right = 1.0
	dev_drawer.anchor_top = 0.0
	dev_drawer.anchor_bottom = 0.0
	dev_drawer.offset_left = -196
	dev_drawer.offset_right = -8
	dev_drawer.offset_top = TOP_H + 4
	dev_drawer.offset_bottom = TOP_H + 280
	dev_drawer.mouse_filter = Control.MOUSE_FILTER_STOP
	_linear(dev_drawer)
	var frame = StyleBoxFlat.new()
	frame.bg_color = Color("16130f")
	frame.border_color = Color("8d7344")
	frame.set_border_width_all(2)
	frame.content_margin_left = 8
	frame.content_margin_right = 8
	frame.content_margin_top = 8
	frame.content_margin_bottom = 8
	dev_drawer.add_theme_stylebox_override("panel", frame)
	add_child(dev_drawer)
	var box = VBoxContainer.new()
	box.add_theme_constant_override("separation", 6)
	dev_drawer.add_child(box)
	debug_panel = Panel.new()
	debug_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	debug_panel.custom_minimum_size = Vector2(168, 92)
	box.add_child(debug_panel)
	debug_label = Label.new()
	debug_label.position = Vector2(5, 4)
	debug_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	debug_label.autowrap_mode = TextServer.AUTOWRAP_OFF
	debug_label.clip_text = false
	debug_label.add_theme_font_size_override("font_size", 11)
	debug_label.add_theme_constant_override("line_spacing", 1)
	debug_panel.add_child(debug_label)
	_size_debug_panel()
	ai_column = VBoxContainer.new()
	ai_column.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ai_column.add_theme_constant_override("separation", 4)
	ai_column.visible = false
	box.add_child(ai_column)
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
		btn.custom_minimum_size = Vector2(168, 26)
		btn.add_theme_font_size_override("font_size", 13)
		_linear(btn)
		var action = str(pair[0])
		btn.pressed.connect(func(): sandbox_pressed.emit(action))
		ai_column.add_child(btn)
		ai_buttons[action] = btn


func _toggle_dev() -> void:
	_dev_open = not _dev_open
	if dev_drawer != null:
		dev_drawer.visible = _dev_open
	if dev_toggle != null:
		dev_toggle.text = "Dev ▴" if _dev_open else "Dev ▾"


func sync(session) -> void:
	_session = session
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
	_sync_selection(session, slot)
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
	_sync_minis(session, slot)
	_sync_lesson(session)
	minimap.sim = sim
	minimap.session = session
	minimap.queue_redraw()
	_fit_command_panel()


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
	lesson_panel.offset_top = TOP_H
	lesson_panel.offset_bottom = TOP_H + 184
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
	lesson_panel.offset_top = TOP_H
	lesson_panel.offset_bottom = TOP_H + 184.0


func _enemies_defeated(sim, slot: int) -> bool:
	var any = false
	for other in sim.players:
		if other.id == slot:
			continue
		any = true
		if not other.defeated:
			return false
	return any


func _sync_selection(session, slot: int) -> void:
	var sim = session.sim
	var ids: Array = session.selected
	if ids.is_empty():
		select_label.text = "Nothing selected"
		if session.get("tutorial") != null:
			select_sub.text = ""
		else:
			select_sub.text = "Workers gather gold and timber"
		stats_label.text = ""
		hp_bar.visible = false
		return
	if ids.size() == 1:
		var e = sim.entity_by_id(int(ids[0]))
		if e == null:
			select_label.text = ""
			select_sub.text = ""
			stats_label.text = ""
			hp_bar.visible = false
			return
		_fill_one(sim, e, slot)
		return
	var n_units = 0
	for id in ids:
		var e = sim.entity_by_id(int(id))
		if e != null and e.kind == SimEntity.Kind.UNIT:
			n_units += 1
	select_label.text = "%d selected" % ids.size()
	select_sub.text = "%d units" % n_units
	stats_label.text = ""
	hp_bar.visible = false


func _fill_one(sim, e, slot: int) -> void:
	var name = e.type_id
	var faction_name = ""
	if slot >= 0 and slot < sim.players.size():
		faction_name = str(sim.players[slot].faction).capitalize()
	if e.kind == SimEntity.Kind.UNIT:
		var u = sim.lib.unit(e.type_id)
		if u != null:
			name = u.display_name
		select_label.text = _titled_name(faction_name, name)
		select_sub.text = "%s unit  ·  Selected" % faction_name
		hp_bar.visible = true
		hp_bar.max_value = maxi(1, e.hp_max)
		hp_bar.value = e.hp
		var dmg = 0
		if u != null:
			dmg = int(u.damage)
		stats_label.text = "HP %d/%d · Arm %d · Dmg %d · %s" % [e.hp, e.hp_max, e.armor, dmg, _order_name(sim, e)]
		return
	if e.kind == SimEntity.Kind.BUILDING:
		var b = sim.lib.building(e.type_id)
		if b != null:
			name = b.display_name
		select_label.text = name
		select_sub.text = "%s building" % faction_name
		hp_bar.visible = true
		hp_bar.max_value = maxi(1, e.hp_max)
		hp_bar.value = e.hp
		if e.role == "tunnel":
			stats_label.text = "HP %d/%d · Network %d/%d · %d in transit" % [e.hp, e.hp_max, sim.tunnel_count(e.owner), SimConst.TUNNEL_CAPACITY, sim.tunnel_transit_count(e.owner)]
		else:
			stats_label.text = "HP %d/%d · Arm %d · %s" % [e.hp, e.hp_max, e.armor, _order_name(sim, e)]
		return
	if e.kind == SimEntity.Kind.RESOURCE:
		if e.resource_type == SimConst.RES_GOLD:
			name = "Gold mine"
		elif e.resource_type == SimConst.RES_STONE:
			name = "Stone"
		else:
			name = "Timber"
		select_label.text = name
		select_sub.text = "%d left" % e.resource_left
		stats_label.text = ""
		hp_bar.visible = false
		return
	select_label.text = name
	select_sub.text = ""
	stats_label.text = _one_line(sim, e)
	hp_bar.visible = false


func _sync_portrait(session, slot: int) -> void:
	if portrait == null:
		return
	var shown = null
	for id in session.selected:
		var e = session.sim.entity_by_id(int(id))
		if e != null and e.alive and e.owner == slot and (e.kind == SimEntity.Kind.UNIT or e.kind == SimEntity.Kind.BUILDING):
			shown = e
			break
	if shown == null:
		portrait.texture = null
		return
	if shown.kind == SimEntity.Kind.UNIT:
		var painted = _hud().portrait_texture(shown.type_id)
		if painted != null:
			portrait.texture = painted
			return
		portrait.texture = _sprite_portrait(session, shown, slot)
		return
	var icon = _hud().icon_texture(shown.type_id)
	if icon != null:
		portrait.texture = icon
		return
	portrait.texture = _building_sprite_portrait(session, shown, slot)


func _sync_minis(session, slot: int) -> void:
	if mini_row == null:
		return
	for child in mini_row.get_children():
		child.queue_free()
	var ids: Array = session.selected
	if ids.size() <= 1:
		return
	var n = 0
	for id in ids:
		if n >= 12:
			break
		var e = session.sim.entity_by_id(int(id))
		if e == null or not e.alive:
			continue
		var tex: Texture2D = null
		if e.kind == SimEntity.Kind.UNIT:
			tex = _hud().portrait_texture(e.type_id)
			if tex == null:
				tex = _sprite_portrait(session, e, slot)
		elif e.kind == SimEntity.Kind.BUILDING:
			tex = _hud().icon_texture(e.type_id)
		if tex == null:
			continue
		var cell = TextureRect.new()
		cell.custom_minimum_size = Vector2(MINI_PX, MINI_PX)
		cell.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		cell.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
		cell.texture = tex
		_linear(cell)
		cell.mouse_filter = Control.MOUSE_FILTER_IGNORE
		mini_row.add_child(cell)
		n += 1


## Missing painted portrait: crop the top 65% of the south-idle sprite.
func _sprite_portrait(session, shown, slot: int) -> Texture2D:
	var lib = SpriteLib.get_shared()
	var spec = lib.unit_spec(shown.type_id)
	if spec.is_empty():
		return null
	var tex = lib.sheet_texture(spec, "idle", _team_color(session.sim, slot))
	var atlas = AtlasTexture.new()
	atlas.atlas = tex
	var south = lib.direction_index(spec, "s")
	var region = lib.frame_region(spec, "idle", south, 0)
	region.size.y = maxf(1.0, region.size.y * 0.65)
	atlas.region = region
	return atlas


func _building_sprite_portrait(session, shown, slot: int) -> Texture2D:
	var lib = SpriteLib.get_shared()
	var spec = lib.building_spec(shown.type_id)
	if spec.is_empty():
		return null
	var tex = lib.sheet_texture(spec, "idle", _team_color(session.sim, slot))
	return tex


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


func _res_icon(item_name: String) -> TextureRect:
	var icon = TextureRect.new()
	icon.custom_minimum_size = Vector2(RES_ICON_PX, RES_ICON_PX)
	icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_linear(icon)
	var tex = _hud().icon_texture(item_name)
	if tex == null:
		var legacy = item_name.replace("res_", "icon_")
		icon.texture = SpriteLib.get_shared().ui_atlas(legacy)
		icon.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	else:
		icon.texture = tex
	icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return icon


func _icon(item_name: String) -> TextureRect:
	return _res_icon(item_name.replace("icon_", "res_"))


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
		if e.uprooted:
			if e.order == SimEntity.Order.MOVE:
				return "Walking"
			return "Uprooted"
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
	if session.arming == "tunnel_travel":
		return "Click a Tunnel Mouth. Selected units ride there underground."
	if session.arming == "walk":
		return "Right-click where this building should walk."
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
			btn.alignment = HORIZONTAL_ALIGNMENT_LEFT
			btn.add_theme_font_size_override("font_size", 12)
			btn.custom_minimum_size = Vector2(120, 32)
			btn.gui_input.connect(_on_button_gui.bind(btn))
			btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			btn.size_flags_vertical = Control.SIZE_SHRINK_CENTER
			_linear(btn)
			var kind = str(spec["kind"])
			var id = str(spec["id"])
			var icon_tex = _hud().command_texture(kind, id)
			if icon_tex != null:
				btn.icon = icon_tex
				btn.expand_icon = true
				btn.add_theme_constant_override("icon_max_width", int(ICON_PX))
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
			btn.set_meta("id", id)
			btn.set_meta("kind", kind)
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
			_buttons.append({"button": btn, "spec": spec})
		_fit_command_panel()
	for i in _buttons.size():
		var btn: Button = _buttons[i]["button"]
		if not is_instance_valid(btn) or i >= specs.size():
			continue
		var spec = specs[i]
		_buttons[i]["spec"] = spec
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
		specs.append({"kind": "stop", "id": "", "text": _hotkey_label("S", "Stop"), "enabled": true})
		specs.append({"kind": "attack", "id": "", "text": _hotkey_label("A", "Attack-move"), "enabled": true})
		var seen_ability = {}
		var labels = {"shield_wall": "Shield Wall", "berserk": "Berserk", "flame_burst": "Flame Burst", "starfall": "Starfall"}
		for u in units:
			if not labels.has(u.ability) or seen_ability.has(u.ability):
				continue
			seen_ability[u.ability] = true
			specs.append({"kind": "ability", "id": u.ability, "text": str(labels[u.ability]), "enabled": true})
		if sim.players.size() > 0 and str(sim.players[int(session.local_slot)].faction) == "dwarf":
			var mouths = sim.completed_ids_with_role(int(session.local_slot), "tunnel")
			if not mouths.is_empty():
				specs.append({"kind": "sandbox", "id": "tunnel_enter", "text": _hotkey_label("N", "Enter tunnel"), "enabled": true})
				specs.append({"kind": "sandbox", "id": "tunnel_travel", "text": "Send through", "enabled": true})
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
				var label = _hotkey_label(letter, b.display_name)
				specs.append({
					"kind": "build",
					"id": b.id,
					"text": label,
					"enabled": gate == "",
					"line": sim.requirement_line(slot, b),
					"tip": sim.requirement_card(slot, b),
					"hotkey": letter,
				})
	var owned_buildings = _selected_owned_buildings(session)
	if not owned_buildings.is_empty() and units.is_empty() and sim.players.size() > 0:
		var walk_fac = sim.lib.faction(sim.players[int(session.local_slot)].faction)
		if walk_fac != null and walk_fac.mobile_buildings:
			var any_rooted = false
			var any_uprooted = false
			for grove in owned_buildings:
				if grove.complete and grove.uprooted:
					any_uprooted = true
				elif grove.complete:
					any_rooted = true
			if any_rooted:
				specs.append({"kind": "sandbox", "id": "uproot", "text": "Uproot (walk)", "enabled": true})
			if any_uprooted:
				specs.append({"kind": "sandbox", "id": "root", "text": "Root", "enabled": true})
	var only = _single_owned_building(session)
	if only != null and only.complete and units.is_empty() and only.role == "tunnel":
		var waiting = sim.tunnel_waiting_count(only.owner)
		specs.append({"kind": "sandbox", "id": "tunnel_emerge", "text": _hotkey_label("N", "Emerge here"), "enabled": waiting > 0})
	if only != null and only.complete and units.is_empty():
		var b = sim.lib.building(only.type_id)
		if b != null:
			for unit_id in b.trains:
				var u = sim.lib.unit(str(unit_id))
				if u == null:
					continue
				var reason = sim.train_block_reason(only.id, u.id)
				var hot = "T" if b.trains.find(unit_id) == 0 else ("R" if b.trains.find(unit_id) == 1 else "")
				var label = _hotkey_label(hot, "Train " + u.display_name)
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
	_linear(tip_panel)
	tip_panel.add_theme_stylebox_override("panel", _hud().panel_style("panel_requirements_card", 12, 10, 12, 10))
	tip_layer.add_child(tip_panel)
	var tip_box = VBoxContainer.new()
	tip_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	tip_box.add_theme_constant_override("separation", 4)
	tip_panel.add_child(tip_box)
	var head = HBoxContainer.new()
	head.add_theme_constant_override("separation", 8)
	head.mouse_filter = Control.MOUSE_FILTER_IGNORE
	tip_box.add_child(head)
	tip_icon = TextureRect.new()
	tip_icon.custom_minimum_size = Vector2(36, 36)
	tip_icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	tip_icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_linear(tip_icon)
	tip_icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	head.add_child(tip_icon)
	var titles = VBoxContainer.new()
	titles.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	titles.mouse_filter = Control.MOUSE_FILTER_IGNORE
	head.add_child(titles)
	tip_title = Label.new()
	tip_title.mouse_filter = Control.MOUSE_FILTER_IGNORE
	tip_title.add_theme_font_size_override("font_size", 18)
	tip_title.add_theme_color_override("font_color", Color("3a2410"))
	titles.add_child(tip_title)
	tip_status = Label.new()
	tip_status.mouse_filter = Control.MOUSE_FILTER_IGNORE
	tip_status.add_theme_font_size_override("font_size", 13)
	tip_status.add_theme_color_override("font_color", Color("8a2a1a"))
	titles.add_child(tip_status)
	tip_cost = HBoxContainer.new()
	tip_cost.add_theme_constant_override("separation", 10)
	tip_cost.mouse_filter = Control.MOUSE_FILTER_IGNORE
	tip_box.add_child(tip_cost)
	tip_body = VBoxContainer.new()
	tip_body.mouse_filter = Control.MOUSE_FILTER_IGNORE
	tip_body.add_theme_constant_override("separation", 2)
	tip_box.add_child(tip_body)
	research_tip = Label.new()
	research_tip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	research_tip.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	research_tip.custom_minimum_size = Vector2(360, 0)
	research_tip.add_theme_font_size_override("font_size", 13)
	research_tip.add_theme_color_override("font_color", Color("3a2410"))
	tip_body.add_child(research_tip)
	research_bar = ProgressBar.new()
	research_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	research_bar.custom_minimum_size = Vector2(260, 10)
	research_bar.max_value = 100
	research_bar.show_percentage = false
	research_bar.visible = false
	var fill = StyleBoxFlat.new()
	fill.bg_color = Color("f0c14a")
	research_bar.add_theme_stylebox_override("fill", fill)
	var back = StyleBoxFlat.new()
	back.bg_color = Color(0, 0, 0, 0.35)
	research_bar.add_theme_stylebox_override("background", back)
	tip_box.add_child(research_bar)


func _on_button_gui(ev: InputEvent, btn: Button) -> void:
	if ev is InputEventMouseButton and ev.pressed and ev.button_index == MOUSE_BUTTON_RIGHT:
		_tree_id = str(btn.get_meta("id")) if btn.has_meta("id") else ""
		btn.accept_event()


func _default_hint(session) -> String:
	var ids: Array = session.selected
	if ids.size() == 1:
		var e = session.sim.entity_by_id(int(ids[0]))
		if e != null:
			var name = e.type_id
			if e.kind == SimEntity.Kind.UNIT:
				var u = session.sim.lib.unit(e.type_id)
				if u != null:
					name = u.display_name
			elif e.kind == SimEntity.Kind.BUILDING:
				var b = session.sim.lib.building(e.type_id)
				if b != null:
					name = b.display_name
			var faction_name = ""
			var slot = int(session.local_slot)
			if slot >= 0 and slot < session.sim.players.size():
				faction_name = str(session.sim.players[slot].faction).capitalize()
			if e.kind == SimEntity.Kind.UNIT:
				name = _titled_name(faction_name, name)
			return "%s: hover any locked button for requirements" % name
	if ids.size() > 1:
		return "%d selected: hover any locked button for requirements" % ids.size()
	return "Hover any locked button for requirements"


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
		_info_text = line
		_info_until = now + 5.0
	elif str(session.status_text) != "" and now < float(session.status_until):
		_info_text = str(session.status_text)
		_info_until = float(session.status_until)
	if now > _info_until and forced == "" and hovered_id == "":
		_info_text = ""
	if _info_text != "":
		info_label.text = _info_text
	else:
		info_label.text = _default_hint(session)
	_place_tree_popup(session)


func _place_tree_popup(session) -> void:
	if tip_panel == null or research_tip == null:
		return
	var anchor: Control = null
	var text = ""
	var kind = ""
	var item_id = ""
	var allowed = true
	if _tree_id != "":
		for entry in _buttons:
			if str(entry["spec"].get("id", "")) == _tree_id and is_instance_valid(entry["button"]):
				text = str(entry["spec"].get("tip", ""))
				anchor = entry["button"]
				kind = str(entry["spec"].get("kind", ""))
				item_id = str(entry["spec"].get("id", ""))
				allowed = bool(entry["spec"].get("enabled", true))
				break
	if text == "" or anchor == null:
		tip_panel.visible = false
		return
	_fill_tip_card(text, kind, item_id, allowed)
	if research_bar != null:
		research_bar.visible = false
	tip_panel.visible = true
	tip_panel.reset_size()
	var sz = tip_panel.get_combined_minimum_size()
	if sz.x < 280:
		sz.x = 280
	tip_panel.size = sz
	var vp = get_viewport_rect().size
	var rect = anchor.get_global_rect()
	var x = rect.position.x
	var hint_top = BAND_H
	if hint_strip != null:
		hint_top = hint_strip.get_global_rect().position.y
	var y = hint_top - sz.y - 7.0
	if y < 4.0:
		y = 4.0
	# Keep the card above the HUD band whenever it fits.
	if y + sz.y > hint_top - 2.0 and hint_top - sz.y - 7.0 >= 4.0:
		y = hint_top - sz.y - 7.0
	tip_panel.position = Vector2(clampf(x, 4.0, maxf(4.0, vp.x - sz.x - 4.0)), y)


func _fill_tip_card(text: String, kind: String, item_id: String, allowed: bool) -> void:
	var lines = text.split("\n")
	var title = lines[0] if lines.size() > 0 else item_id
	tip_title.text = title
	tip_status.text = "Ready" if allowed else "Locked"
	tip_status.add_theme_color_override("font_color", Color("2f6b28") if allowed else Color("8a2a1a"))
	var icon_tex: Texture2D = null
	if kind != "":
		icon_tex = _hud().command_texture(kind, item_id)
	tip_icon.texture = icon_tex
	tip_icon.visible = icon_tex != null
	for child in tip_cost.get_children():
		child.queue_free()
	for child in tip_body.get_children():
		if child != research_tip:
			child.queue_free()
	research_tip.visible = false
	var cost_line = ""
	var unlocks = ""
	var reqs: PackedStringArray = PackedStringArray()
	var extras: PackedStringArray = PackedStringArray()
	var in_req = false
	for i in range(1, lines.size()):
		var line = str(lines[i]).strip_edges()
		if line.begins_with("Cost:"):
			cost_line = line.substr(5).strip_edges()
			in_req = false
		elif line == "Requires:":
			in_req = true
		elif line.begins_with("Unlocks:"):
			unlocks = line.substr(8).strip_edges()
			in_req = false
		elif in_req:
			reqs.append(line)
		elif line != "":
			extras.append(line)
	_fill_cost_row(cost_line)
	if reqs.size() > 0:
		var req_h = Label.new()
		req_h.text = "Requires"
		req_h.mouse_filter = Control.MOUSE_FILTER_IGNORE
		req_h.add_theme_font_size_override("font_size", 13)
		req_h.add_theme_color_override("font_color", Color("3a2410"))
		tip_body.add_child(req_h)
		for req in reqs:
			tip_body.add_child(_req_row(req))
	for extra in extras:
		var lab = Label.new()
		lab.text = extra
		lab.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		lab.mouse_filter = Control.MOUSE_FILTER_IGNORE
		lab.add_theme_font_size_override("font_size", 12)
		lab.add_theme_color_override("font_color", Color("3a2410"))
		tip_body.add_child(lab)
	if unlocks != "":
		var un = Label.new()
		un.text = "Unlocks: " + unlocks
		un.mouse_filter = Control.MOUSE_FILTER_IGNORE
		un.add_theme_font_size_override("font_size", 12)
		un.add_theme_color_override("font_color", Color("3a2410"))
		tip_body.add_child(un)
	if cost_line == "" and reqs.is_empty() and extras.is_empty() and unlocks == "":
		research_tip.visible = true
		research_tip.text = text


func _fill_cost_row(cost_line: String) -> void:
	var tag = Label.new()
	tag.text = "Cost"
	tag.mouse_filter = Control.MOUSE_FILTER_IGNORE
	tag.add_theme_font_size_override("font_size", 13)
	tag.add_theme_color_override("font_color", Color("3a2410"))
	tip_cost.add_child(tag)
	if cost_line == "":
		return
	var gold = _cost_amount(cost_line, "gold")
	var timber = _cost_amount(cost_line, "lumber")
	if timber < 0:
		timber = _cost_amount(cost_line, "timber")
	var stone = _cost_amount(cost_line, "stone")
	_add_cost_chip("res_gold", gold if gold >= 0 else 0)
	_add_cost_chip("res_timber", timber if timber >= 0 else 0)
	_add_cost_chip("res_stone", stone if stone >= 0 else 0)


func _cost_amount(text: String, word: String) -> int:
	var idx = text.find(word)
	if idx < 0:
		return -1
	var head = text.substr(0, idx).strip_edges()
	var parts = head.split(" ")
	if parts.is_empty():
		return -1
	var last = str(parts[parts.size() - 1]).replace(",", "")
	if last.is_valid_int():
		return int(last)
	return -1


func _add_cost_chip(icon_id: String, amount: int) -> void:
	var chip = HBoxContainer.new()
	chip.add_theme_constant_override("separation", 3)
	chip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	chip.add_child(_res_icon(icon_id))
	var lab = Label.new()
	lab.text = str(amount)
	lab.mouse_filter = Control.MOUSE_FILTER_IGNORE
	lab.add_theme_font_size_override("font_size", 13)
	lab.add_theme_color_override("font_color", Color("3a2410"))
	chip.add_child(lab)
	tip_cost.add_child(chip)


func _req_row(raw: String) -> Control:
	var row = HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var met = raw.find("[x]") >= 0
	var body = raw.replace("[x]", "").replace("[ ]", "").strip_edges()
	var name = body
	var detail = "Met" if met else "Missing"
	var dash = body.find(" — ")
	if dash >= 0:
		name = body.substr(0, dash)
		detail = body.substr(dash + 3)
		if not met:
			detail = "Missing — " + detail
	var mark = Label.new()
	mark.text = "✓" if met else "✕"
	mark.mouse_filter = Control.MOUSE_FILTER_IGNORE
	mark.add_theme_color_override("font_color", Color("2f6b28") if met else Color("8a2a1a"))
	row.add_child(mark)
	var left = Label.new()
	left.text = name
	left.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	left.mouse_filter = Control.MOUSE_FILTER_IGNORE
	left.add_theme_font_size_override("font_size", 13)
	left.add_theme_color_override("font_color", Color("2f6b28") if met else Color("8a2a1a"))
	row.add_child(left)
	var right = Label.new()
	right.text = detail
	right.mouse_filter = Control.MOUSE_FILTER_IGNORE
	right.add_theme_font_size_override("font_size", 12)
	right.add_theme_color_override("font_color", Color("5a4630"))
	row.add_child(right)
	return row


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
		if e != null and e.alive and e.owner == int(session.local_slot) and e.kind == SimEntity.Kind.UNIT and not e.in_tunnel:
			out.append(e)
	return out


func _selected_workers(session) -> Array:
	var out: Array = []
	for e in _selected_units(session):
		if e.role == "worker":
			out.append(e)
	return out


func _selected_owned_buildings(session) -> Array:
	var out: Array = []
	if session.sim == null:
		return out
	for id in session.selected:
		var e = session.sim.entity_by_id(int(id))
		if e == null or not e.alive:
			continue
		if e.kind == SimEntity.Kind.UNIT:
			return []
		if e.kind == SimEntity.Kind.BUILDING and e.owner == int(session.local_slot):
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
	_panel_h = BAND_H
	if bottom_panel != null:
		_pin_bottom(bottom_panel, BAND_H)
	if button_row == null:
		return
	var card_w = 720.0
	if command_card != null and command_card.size.x > 80.0:
		card_w = command_card.size.x
	var longest = 0.0
	for entry in _buttons:
		var probe: Button = entry["button"]
		if is_instance_valid(probe):
			probe.add_theme_font_size_override("font_size", 12)
			longest = maxf(longest, command_label_width(probe))
	var cols = 6
	var btn_w = _command_button_width(card_w, cols)
	while cols > 3 and btn_w + 0.5 < longest:
		cols -= 1
		btn_w = _command_button_width(card_w, cols)
	button_row.columns = cols
	for entry in _buttons:
		var btn: Button = entry["button"]
		if is_instance_valid(btn):
			btn.custom_minimum_size = Vector2(btn_w, 32)
			_fit_button_font(btn, btn_w)


func _command_button_width(card_w: float, cols: int) -> float:
	return maxf(118.0, (card_w - 24.0) / float(maxi(1, cols)) - 4.0)


func command_label_width(btn: Button) -> float:
	if btn == null:
		return 0.0
	var font = btn.get_theme_font("font")
	var fs = btn.get_theme_font_size("font_size")
	var text_w = 0.0
	if font != null:
		text_w = font.get_string_size(btn.text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
	var style = btn.get_theme_stylebox("normal")
	var pad = 12.0
	if style != null:
		pad = style.get_margin(SIDE_LEFT) + style.get_margin(SIDE_RIGHT)
	var icon_w = 0.0
	if btn.icon != null:
		icon_w = float(btn.get_theme_constant("icon_max_width"))
		if icon_w <= 0.0:
			icon_w = ICON_PX
		icon_w += float(btn.get_theme_constant("h_separation"))
	return pad + icon_w + text_w


func _fit_button_font(btn: Button, btn_w: float) -> void:
	var size = 12
	btn.add_theme_font_size_override("font_size", size)
	while size > 8 and command_label_width(btn) > btn_w + 0.5:
		size -= 1
		btn.add_theme_font_size_override("font_size", size)


func _place_hint_strip() -> void:
	pass


func _lock_tray_label(lab: Label, min_h: float, wrap: bool = true) -> void:
	# Name lines stay on one line. Font 16 plus wrap and clip_text reports
	# zero visible lines inside the locked tray height, so the title vanished.
	lab.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART if wrap else TextServer.AUTOWRAP_OFF
	lab.clip_text = true
	lab.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	lab.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	lab.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	# Width stays inside the tray. Height is fixed so wrapped lines stay
	# visible and a long queue string cannot stretch the console.
	lab.custom_minimum_size = Vector2(TRAY_TEXT_W, min_h)
	lab.max_lines_visible = 2 if wrap else 1


func command_button_rects() -> Array:
	var out: Array = []
	for entry in _buttons:
		var btn: Button = entry["button"]
		if is_instance_valid(btn):
			out.append(btn.get_global_rect())
	return out


func console_rects() -> Dictionary:
	var out = {}
	if minimap_bay != null:
		out["minimap"] = minimap_bay.get_global_rect()
	if selection_tray != null:
		out["tray"] = selection_tray.get_global_rect()
	if command_card != null:
		out["card"] = command_card.get_global_rect()
	return out


func _titled_name(faction_name: String, name: String) -> String:
	if faction_name == "":
		return name
	if name.to_lower().begins_with(faction_name.to_lower()):
		return name
	return "%s %s" % [faction_name, name]


func _sync_ai_column(session) -> void:
	if ai_column == null:
		return
	var sim = session.sim
	var show = sim != null and sim.sandbox
	ai_column.visible = show
	if show:
		var hold: Button = ai_buttons.get("hold")
		if hold != null:
			hold.text = "AI: Release hold" if sim.ai_hold else "AI: Retreat/Hold"
	if dev_drawer != null:
		dev_drawer.visible = _dev_open
		var tall = 120.0
		if show:
			tall = 280.0
		dev_drawer.offset_bottom = TOP_H + 4.0 + tall


func _size_debug_panel() -> void:
	if debug_label == null or debug_panel == null:
		return
	debug_label.text = "Tithe (keep 40% gold)"
	var wide = debug_label.get_minimum_size().x
	debug_panel.custom_minimum_size = Vector2(wide + 10.0, 92.0)
	debug_panel.offset_right = debug_panel.offset_left + wide + 10.0
	_fit_debug_height()


func _fit_debug_height() -> void:
	if debug_label == null or debug_panel == null:
		return
	var tall = debug_label.get_minimum_size().y
	debug_panel.custom_minimum_size.y = tall + 8.0
	debug_panel.offset_bottom = debug_panel.offset_top + tall + 8.0


func command_band_height() -> float:
	return BAND_H


func _hotkey_label(letter: String, name: String) -> String:
	if letter == "":
		return name
	return letter + " " + name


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
	var framed = _hud().panel_style("panel_console_frame", 8, 4, 8, 4)
	theme_res.set_stylebox("panel", "Panel", framed)
	theme_res.set_stylebox("panel", "PanelContainer", framed)
	var normal = _hud().panel_style("panel_btn_normal", 6, 3, 6, 3)
	var hover = _hud().panel_style("panel_btn_hover", 6, 3, 6, 3)
	var pressed = _hud().panel_style("panel_btn_pressed", 6, 3, 6, 3)
	var disabled = _hud().panel_style("panel_btn_disabled", 6, 3, 6, 3)
	theme_res.set_stylebox("normal", "Button", normal)
	theme_res.set_stylebox("hover", "Button", hover)
	theme_res.set_stylebox("pressed", "Button", pressed)
	theme_res.set_stylebox("disabled", "Button", disabled)
	theme_res.set_stylebox("focus", "Button", hover)
	theme_res.set_color("font_color", "Button", Color("f3e6c8"))
	theme_res.set_color("font_hover_color", "Button", Color("fff6df"))
	theme_res.set_color("font_pressed_color", "Button", Color("fff6df"))
	theme_res.set_color("font_disabled_color", "Button", Color("6e6758"))
	theme_res.set_color("font_color", "Label", Color("f3e6c8"))
	theme_res.set_font_size("font_size", "Label", 15)
	theme_res.set_font_size("font_size", "Button", 12)
	theme_res.set_constant("icon_max_width", "Button", int(ICON_PX))
	return theme_res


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
