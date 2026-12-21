class_name MapEditor
extends CanvasLayer

## Paint a custom map, then save it where skirmish and LAN can pick it up.
## The grid is the painted format. Built-in maps are only opened as copies.

signal closed

const TOOL_PAINT := 0
const TOOL_FILL := 1
const TOOL_GOLD := 2
const TOOL_STONE := 3
const TOOL_BRIDGE := 4
const TOOL_START := 5

const PLAYER_COLOR := [
	Color("4076c4"),
	Color("b0302a"),
	Color("2e8c46"),
	Color("d4b030"),
	Color("7840a8"),
	Color("c4702a"),
	Color("2a96a0"),
	Color("dcdcdc"),
]

var doc := MapDocument.new()
var tool: int = TOOL_PAINT
var material: int = SimConst.TILE_GRASS
var brush: int = 1
var player_no: int = 0

var canvas: MapCanvas
var minimap: MiniMap
var name_edit: LineEdit
var width_spin: SpinBox
var height_spin: SpinBox
var player_spin: SpinBox
var gold_spin: SpinBox
var stone_spin: SpinBox
var timber_spin: SpinBox
var skirmish_box: CheckBox
var hint: Label
var status: Label
var report: Label
var _tool_buttons: Dictionary = {}
var _brush_buttons: Dictionary = {}
var _tool_group := ButtonGroup.new()
var _brush_group := ButtonGroup.new()
var _ui_lock := false
var _last_paint := Vector2i(-99999, -99999)
var _loader: Control
var _did_fit := false


func _ready() -> void:
	layer = 40
	doc.blank(MapDocument.DEFAULT_SIZE, MapDocument.DEFAULT_SIZE, "untitled")
	_build()
	refresh()
	canvas.resized.connect(_on_canvas_resized)


func _on_canvas_resized() -> void:
	if _did_fit or canvas.size.x < 40.0:
		return
	canvas.fit()
	_did_fit = true
	if minimap != null:
		minimap.queue_redraw()


func show_showcase() -> void:
	doc = MapDocument.showcase()
	_did_fit = false
	refresh()
	canvas.fit()
	_did_fit = true


func focus_shot_wide() -> void:
	canvas.fit()
	_press("trees")
	_press_brush(3)
	canvas.hover = Vector2i(6, 8)
	canvas.hover_on = true
	canvas.keep_hover = true
	canvas.queue_redraw()
	minimap.queue_redraw()


func focus_shot_bridge() -> void:
	_press("bridge")
	canvas.zoom = 16.0
	canvas.center_on(23.0, 22.0)
	canvas.hover = Vector2i(22, 18)
	canvas.hover_on = true
	canvas.keep_hover = true
	canvas.queue_redraw()
	minimap.queue_redraw()


func save_current() -> String:
	var named = name_edit.text if name_edit != null else doc.id
	doc.id = MapCatalog.slug(named)
	if name_edit != null:
		_ui_lock = true
		name_edit.text = doc.id
		_ui_lock = false
	var path = MapCatalog.save_path(doc.id)
	if not _write(path):
		status.text = "Could not save the map."
		return ""
	var problems = doc.validate()
	var where = ProjectSettings.globalize_path(path)
	if problems.is_empty():
		status.text = "Saved to %s" % where
	else:
		status.text = "Saved to %s. The map check still has problems." % where
	refresh()
	return path


func refresh() -> void:
	_ui_lock = true
	if name_edit != null:
		name_edit.text = doc.id
	if width_spin != null:
		width_spin.value = doc.width
		height_spin.value = doc.height
		timber_spin.value = doc.timber_per_tree
		skirmish_box.button_pressed = doc.start_enabled(player_no)
	_ui_lock = false
	_show_report()
	_update_hint()
	if canvas != null:
		canvas.queue_redraw()
	if minimap != null:
		minimap.queue_redraw()


func cursor_rect(tile: Vector2i) -> Rect2i:
	if tool == TOOL_PAINT:
		var half = brush >> 1
		return Rect2i(tile.x - half, tile.y - half, brush, brush)
	if tool == TOOL_GOLD or tool == TOOL_STONE:
		var mine = _fit_origin(tile, MapDocument.MINE)
		return Rect2i(mine.x, mine.y, MapDocument.MINE, MapDocument.MINE)
	if tool == TOOL_START:
		var hall = _fit_origin(tile, MapDocument.HALL)
		return Rect2i(hall.x, hall.y, MapDocument.HALL, MapDocument.HALL)
	return Rect2i(tile.x, tile.y, 1, 1)


func player_color(pid: int) -> Color:
	if pid < 0:
		return Color.WHITE
	return PLAYER_COLOR[pid % PLAYER_COLOR.size()]


func _build() -> void:
	var root := Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(root)
	var backdrop := ColorRect.new()
	backdrop.set_anchors_preset(Control.PRESET_FULL_RECT)
	backdrop.color = Color("0c0b09")
	backdrop.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(backdrop)
	var margin := MarginContainer.new()
	margin.set_anchors_preset(Control.PRESET_FULL_RECT)
	margin.add_theme_constant_override("margin_left", 10)
	margin.add_theme_constant_override("margin_right", 10)
	margin.add_theme_constant_override("margin_top", 8)
	margin.add_theme_constant_override("margin_bottom", 8)
	root.add_child(margin)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.size_flags_vertical = Control.SIZE_EXPAND_FILL
	margin.add_child(row)
	row.add_child(_tools())
	canvas = MapCanvas.new()
	canvas.editor = self
	canvas.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	canvas.size_flags_vertical = Control.SIZE_EXPAND_FILL
	canvas.custom_minimum_size = Vector2(320, 240)
	row.add_child(_wrap(canvas))
	row.add_child(_side())


func _tools() -> Control:
	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.custom_minimum_size = Vector2(236, 0)
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	var box := VBoxContainer.new()
	box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	box.add_theme_constant_override("separation", 6)
	scroll.add_child(box)
	var title := Label.new()
	title.text = "Map editor"
	title.add_theme_font_size_override("font_size", 22)
	title.add_theme_color_override("font_color", Color("f0d56a"))
	box.add_child(title)
	box.add_child(_label("Name"))
	name_edit = LineEdit.new()
	name_edit.placeholder_text = "untitled"
	name_edit.text = doc.id
	name_edit.text_changed.connect(func(value: String) -> void:
		if _ui_lock:
			return
		doc.id = value.strip_edges()
	)
	box.add_child(name_edit)
	box.add_child(_label("Size"))
	var size_row := HBoxContainer.new()
	size_row.add_theme_constant_override("separation", 6)
	width_spin = _spin(MapDocument.MIN_SIZE, MapDocument.MAX_SIZE, doc.width)
	height_spin = _spin(MapDocument.MIN_SIZE, MapDocument.MAX_SIZE, doc.height)
	size_row.add_child(width_spin)
	size_row.add_child(_label("x"))
	size_row.add_child(height_spin)
	var apply := Button.new()
	apply.text = "Apply"
	apply.pressed.connect(_apply_size)
	size_row.add_child(apply)
	box.add_child(size_row)
	var grid := GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 6)
	grid.add_theme_constant_override("v_separation", 4)
	box.add_child(grid)
	_add_tool(grid, "Grass  1", "grass", TOOL_PAINT, SimConst.TILE_GRASS)
	_add_tool(grid, "Water  2", "water", TOOL_PAINT, SimConst.TILE_WATER)
	_add_tool(grid, "Trees  3", "trees", TOOL_PAINT, SimConst.TILE_TREE)
	_add_tool(grid, "Rock  4", "rock", TOOL_PAINT, SimConst.TILE_ROCK)
	_add_tool(grid, "Road  5", "road", TOOL_PAINT, MapDocument.MAT_ROAD)
	_add_tool(grid, "Eraser  6", "erase", TOOL_PAINT, MapDocument.MAT_ERASE)
	_add_tool(grid, "Fill  7", "fill", TOOL_FILL, -1)
	_add_tool(grid, "Gold  8", "gold", TOOL_GOLD, -1)
	_add_tool(grid, "Stone  9", "stone", TOOL_STONE, -1)
	_add_tool(grid, "Bridge  0", "bridge", TOOL_BRIDGE, -1)
	_add_tool(grid, "Start  P", "start", TOOL_START, -1)
	box.add_child(_label("Brush"))
	var brushes := HBoxContainer.new()
	brushes.add_theme_constant_override("separation", 6)
	for size in [1, 3, 5]:
		_add_brush(brushes, size)
	box.add_child(brushes)
	box.add_child(_label("Player"))
	player_spin = _spin(1, 4, 1)
	player_spin.value_changed.connect(func(value: float) -> void:
		if _ui_lock:
			return
		player_no = int(value) - 1
		_ui_lock = true
		skirmish_box.button_pressed = doc.start_enabled(player_no)
		_ui_lock = false
		_update_hint()
	)
	box.add_child(player_spin)
	skirmish_box = CheckBox.new()
	skirmish_box.text = "Open in skirmish"
	skirmish_box.button_pressed = true
	skirmish_box.toggled.connect(func(on: bool) -> void:
		if _ui_lock:
			return
		var found = false
		for start in doc.starts:
			if int(start["player"]) == player_no:
				found = true
		if not found:
			return
		doc.begin_stroke()
		doc.set_start_enabled(player_no, on)
		doc.end_stroke()
		_show_report()
	)
	box.add_child(skirmish_box)
	box.add_child(_label("Gold in a mine"))
	gold_spin = _spin(1000, 100000, 20000)
	gold_spin.step = 1000
	box.add_child(gold_spin)
	box.add_child(_label("Stone in a mine"))
	stone_spin = _spin(1000, 100000, 8000)
	stone_spin.step = 1000
	box.add_child(stone_spin)
	box.add_child(_label("Timber per tree"))
	timber_spin = _spin(10, 500, doc.timber_per_tree)
	timber_spin.value_changed.connect(func(value: float) -> void:
		if _ui_lock:
			return
		doc.timber_per_tree = int(value)
	)
	box.add_child(timber_spin)
	hint = _label("Left drag paints. Right drag pans. Wheel zooms.")
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	box.add_child(hint)
	status = _label("")
	status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	box.add_child(status)
	_ui_lock = true
	_tool_buttons["grass"].button_pressed = true
	_brush_buttons[1].button_pressed = true
	_ui_lock = false
	return _wrap(scroll)


func _side() -> Control:
	var box := VBoxContainer.new()
	box.custom_minimum_size = Vector2(180, 0)
	box.size_flags_vertical = Control.SIZE_EXPAND_FILL
	box.add_theme_constant_override("separation", 6)
	box.add_child(_label("Minimap"))
	minimap = MiniMap.new()
	minimap.editor = self
	minimap.custom_minimum_size = Vector2(176, 176)
	box.add_child(minimap)
	box.add_child(_label("Map check"))
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	report = Label.new()
	report.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	report.custom_minimum_size = Vector2(168, 0)
	report.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(report)
	box.add_child(scroll)
	var check := Button.new()
	check.text = "Check map"
	check.pressed.connect(_show_report)
	box.add_child(check)
	var undo_row := HBoxContainer.new()
	undo_row.add_theme_constant_override("separation", 6)
	undo_row.add_child(_action("Undo", _do_undo))
	undo_row.add_child(_action("Redo", _do_redo))
	box.add_child(undo_row)
	var file_row := HBoxContainer.new()
	file_row.add_theme_constant_override("separation", 6)
	file_row.add_child(_action("New", _new_map))
	file_row.add_child(_action("Load", _show_loader))
	file_row.add_child(_action("Save", func() -> void: save_current()))
	box.add_child(file_row)
	var back := Button.new()
	back.text = "Back to menu"
	back.pressed.connect(func() -> void: closed.emit())
	box.add_child(back)
	return _wrap(box)


func _wrap(inner: Control) -> PanelContainer:
	var panel := PanelContainer.new()
	panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	var style := StyleBoxFlat.new()
	style.bg_color = Color("16130f")
	style.border_color = Color("8d7344")
	style.set_border_width_all(1)
	style.set_content_margin_all(8)
	panel.add_theme_stylebox_override("panel", style)
	panel.add_child(inner)
	return panel


func _label(text: String) -> Label:
	var lab := Label.new()
	lab.text = text
	return lab


func _spin(lo: int, hi: int, value: int) -> SpinBox:
	var spin := SpinBox.new()
	spin.min_value = lo
	spin.max_value = hi
	spin.value = value
	spin.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	spin.rounded = true
	return spin


func _action(text: String, callback: Callable) -> Button:
	var button := Button.new()
	button.text = text
	button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	button.pressed.connect(callback)
	return button


func _add_tool(parent: Node, text: String, key: String, next_tool: int, next_material: int) -> void:
	var button := Button.new()
	button.text = text
	button.toggle_mode = true
	button.button_group = _tool_group
	button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	button.custom_minimum_size = Vector2(0, 28)
	button.focus_mode = Control.FOCUS_NONE
	var captured_tool = next_tool
	var captured_material = next_material
	button.toggled.connect(func(on: bool) -> void:
		if _ui_lock or not on:
			return
		tool = captured_tool
		if captured_material >= 0:
			material = captured_material
		_update_hint()
		if canvas != null:
			canvas.queue_redraw()
	)
	parent.add_child(button)
	_tool_buttons[key] = button


func _add_brush(parent: Node, size: int) -> void:
	var button := Button.new()
	button.text = str(size)
	button.toggle_mode = true
	button.button_group = _brush_group
	button.custom_minimum_size = Vector2(36, 28)
	button.focus_mode = Control.FOCUS_NONE
	button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var captured = size
	button.toggled.connect(func(on: bool) -> void:
		if _ui_lock or not on:
			return
		brush = captured
		_update_hint()
		if canvas != null:
			canvas.queue_redraw()
	)
	parent.add_child(button)
	_brush_buttons[size] = button


func _press(key: String) -> void:
	if not _tool_buttons.has(key):
		return
	var button: Button = _tool_buttons[key]
	if button.button_pressed:
		button.toggled.emit(true)
	else:
		button.button_pressed = true


func _press_brush(size: int) -> void:
	if not _brush_buttons.has(size):
		return
	var button: Button = _brush_buttons[size]
	if button.button_pressed:
		button.toggled.emit(true)
	else:
		button.button_pressed = true


func _update_hint() -> void:
	if hint == null:
		return
	var name := _material_name()
	if tool == TOOL_FILL:
		hint.text = "Fill with %s. Right drag pans, wheel zooms." % name
	elif tool == TOOL_GOLD:
		hint.text = "Click the top-left of a 2x2 gold mine. Amount is the gold box."
	elif tool == TOOL_STONE:
		hint.text = "Click the top-left of a 2x2 stone mine."
	elif tool == TOOL_BRIDGE:
		hint.text = "Click water. The deck runs along the channel, at most 4 tiles, with water left on both sides."
	elif tool == TOOL_START:
		hint.text = "Click the top-left of player %d's 4x4 hall." % [player_no + 1]
	else:
		hint.text = "%s, brush %d. Left drag paints. Right drag pans. Wheel zooms." % [name, brush]


func _material_name() -> String:
	match material:
		SimConst.TILE_GRASS:
			return "Grass"
		SimConst.TILE_WATER:
			return "Water"
		SimConst.TILE_TREE:
			return "Trees"
		SimConst.TILE_ROCK:
			return "Rock"
		MapDocument.MAT_ROAD:
			return "Road"
		MapDocument.MAT_ERASE:
			return "Eraser"
		_:
			return "Grass"


func _show_report() -> void:
	if report == null:
		return
	var problems = doc.validate()
	if problems.is_empty():
		var text = "Ready to play. Each start can reach gold and timber."
		if not doc.stone_mines.is_empty():
			text = "Ready to play. Each start can reach gold, timber, and stone."
		var extra = false
		for start in doc.starts:
			if int(start["player"]) >= 2:
				extra = true
		if extra:
			text += "\n\nPlayers 3 and 4 stay closed in a skirmish. A LAN game opens them when the host picks that many players."
		report.text = text
		report.add_theme_color_override("font_color", Color("c6d7a8"))
	else:
		report.text = "\n".join(problems)
		report.add_theme_color_override("font_color", Color("e7b1a4"))


func _apply_size() -> void:
	doc.begin_stroke()
	doc.resize_to(int(width_spin.value), int(height_spin.value))
	doc.end_stroke()
	canvas.fit()
	refresh()


func _new_map() -> void:
	doc.begin_stroke()
	doc.clear_terrain()
	doc.end_stroke()
	status.text = "Cleared to grass."
	refresh()


func _do_undo() -> void:
	if doc.undo():
		status.text = "Undid the last change."
		refresh()
	else:
		status.text = "Nothing to undo."


func _do_redo() -> void:
	if doc.redo():
		status.text = "Redid the last change."
		refresh()
	else:
		status.text = "Nothing to redo."


func begin_paint(tile: Vector2i) -> void:
	doc.begin_stroke()
	_last_paint = tile
	_paint_segment(tile, tile)
	doc.touch()
	canvas.queue_redraw()
	minimap.queue_redraw()


func paint_to(tile: Vector2i) -> void:
	if tile == _last_paint:
		return
	_paint_segment(_last_paint, tile)
	_last_paint = tile
	doc.touch()
	canvas.queue_redraw()
	minimap.queue_redraw()


func end_paint() -> void:
	doc.end_stroke()
	refresh()


func click_tool(tile: Vector2i) -> void:
	var origin = tile
	if tool == TOOL_GOLD or tool == TOOL_STONE or tool == TOOL_START:
		var span = MapDocument.HALL if tool == TOOL_START else MapDocument.MINE
		origin = _fit_origin(tile, span)
	doc.begin_stroke()
	var err := ""
	if tool == TOOL_FILL:
		doc.fill_at(tile.x, tile.y, material)
	elif tool == TOOL_GOLD:
		err = doc.place_mine(false, origin.x, origin.y, int(gold_spin.value))
	elif tool == TOOL_STONE:
		err = doc.place_mine(true, origin.x, origin.y, int(stone_spin.value))
	elif tool == TOOL_BRIDGE:
		var deck = 1 if brush < 3 else (3 if brush < 5 else 4)
		err = doc.place_bridge(tile.x, tile.y, deck)
	elif tool == TOOL_START:
		err = doc.place_start(player_no, origin.x, origin.y, skirmish_box.button_pressed)
	doc.end_stroke()
	if err != "":
		doc.undo()
		status.text = err
	refresh()


func _paint_segment(a: Vector2i, b: Vector2i) -> void:
	var steps = maxi(absi(a.x - b.x), absi(a.y - b.y))
	if steps == 0:
		doc.paint_brush(a.x, a.y, brush, material)
		return
	for i in steps + 1:
		var x = a.x + (b.x - a.x) * i / steps
		var y = a.y + (b.y - a.y) * i / steps
		doc.paint_brush(x, y, brush, material)


func _fit_origin(tile: Vector2i, span: int) -> Vector2i:
	return Vector2i(clampi(tile.x, 0, doc.width - span), clampi(tile.y, 0, doc.height - span))


func _write(path: String) -> bool:
	var file = FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		return false
	file.store_string(doc.to_json())
	file.close()
	return true


func _show_loader() -> void:
	_close_loader()
	_loader = Panel.new()
	_loader.set_anchors_preset(Control.PRESET_FULL_RECT)
	var dim := StyleBoxFlat.new()
	dim.bg_color = Color(0, 0, 0, 0.55)
	_loader.add_theme_stylebox_override("panel", dim)
	add_child(_loader)
	var card := PanelContainer.new()
	card.set_anchors_preset(Control.PRESET_CENTER)
	card.offset_left = -220
	card.offset_top = -200
	card.offset_right = 220
	card.offset_bottom = 200
	var frame := StyleBoxFlat.new()
	frame.bg_color = Color("16130f")
	frame.border_color = Color("8d7344")
	frame.set_border_width_all(2)
	frame.set_content_margin_all(12)
	card.add_theme_stylebox_override("panel", frame)
	_loader.add_child(card)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 6)
	card.add_child(box)
	var title := Label.new()
	title.text = "Open a map"
	title.add_theme_font_size_override("font_size", 18)
	box.add_child(title)
	box.add_child(_loader_button("Copy of River skirmish", func() -> void: _open_path(MapCatalog.RIVER)))
	box.add_child(_loader_button("Copy of Crossroads", func() -> void: _open_path(MapCatalog.CROSSROADS)))
	box.add_child(_loader_button(MapCatalog.DARK_FOREST_LABEL, func() -> void: _open_path(MapCatalog.DARK_FOREST)))
	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size = Vector2(0, 180)
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	var list := VBoxContainer.new()
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(list)
	box.add_child(scroll)
	var any = false
	for entry in MapCatalog.list_maps(false):
		var path = str(entry["path"])
		if path.begins_with("res://"):
			continue
		any = true
		var captured = path
		list.add_child(_loader_button(str(entry["label"]), func() -> void: _open_path(captured)))
	if not any:
		var empty := Label.new()
		empty.text = "No saved maps yet. Save writes into the maps folder, or open a copy of a built-in map."
		empty.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		list.add_child(empty)
	box.add_child(_loader_button("Browse…", _browse))
	box.add_child(_loader_button("Cancel", _close_loader))


func _loader_button(text: String, callback: Callable) -> Button:
	var button := Button.new()
	button.text = text
	button.alignment = HORIZONTAL_ALIGNMENT_LEFT
	button.pressed.connect(callback)
	return button


func _close_loader() -> void:
	if _loader != null:
		_loader.queue_free()
		_loader = null


func _browse() -> void:
	var dialog := FileDialog.new()
	dialog.file_mode = FileDialog.FILE_MODE_OPEN_FILE
	dialog.access = FileDialog.ACCESS_FILESYSTEM
	dialog.filters = PackedStringArray(["*.json ; Shardhold map"])
	dialog.file_selected.connect(func(path: String) -> void:
		_open_path(path)
		dialog.queue_free()
	)
	dialog.canceled.connect(func() -> void: dialog.queue_free())
	add_child(dialog)
	dialog.popup_centered_ratio(0.7)


func _open_path(path: String) -> void:
	var text = FileAccess.get_file_as_string(path)
	if text == "":
		status.text = "Could not read that map."
		return
	var loaded = MapDocument.from_text(text)
	if not bool(loaded["ok"]):
		status.text = str(loaded["error"])
		return
	doc = loaded["doc"]
	_close_loader()
	_did_fit = false
	refresh()
	canvas.fit()
	_did_fit = true
	if bool(loaded["baked"]):
		status.text = "Opened a painted copy. The original map file was not changed."
	else:
		status.text = "Opened %s." % doc.id


func _input(event: InputEvent) -> void:
	if not (event is InputEventKey):
		return
	if _typing():
		return
	var key := event as InputEventKey
	if key.echo or not key.pressed:
		return
	var ctrl = key.ctrl_pressed or key.meta_pressed
	if ctrl and key.keycode == KEY_Z:
		if key.shift_pressed:
			_do_redo()
		else:
			_do_undo()
		get_viewport().set_input_as_handled()
		return
	if ctrl and key.keycode == KEY_Y:
		_do_redo()
		get_viewport().set_input_as_handled()
		return
	if ctrl and key.keycode == KEY_S:
		save_current()
		get_viewport().set_input_as_handled()
		return
	var picked := ""
	match key.keycode:
		KEY_1:
			picked = "grass"
		KEY_2:
			picked = "water"
		KEY_3:
			picked = "trees"
		KEY_4:
			picked = "rock"
		KEY_5:
			picked = "road"
		KEY_6:
			picked = "erase"
		KEY_7:
			picked = "fill"
		KEY_8:
			picked = "gold"
		KEY_9:
			picked = "stone"
		KEY_0:
			picked = "bridge"
		KEY_P:
			picked = "start"
		KEY_BRACKETLEFT:
			if brush >= 5:
				_press_brush(3)
			else:
				_press_brush(1)
			get_viewport().set_input_as_handled()
			return
		KEY_BRACKETRIGHT:
			if brush < 3:
				_press_brush(3)
			else:
				_press_brush(5)
			get_viewport().set_input_as_handled()
			return
		_:
			return
	if picked != "":
		_press(picked)
		get_viewport().set_input_as_handled()


func _typing() -> bool:
	var focus = get_viewport().gui_get_focus_owner()
	return focus is LineEdit or focus is TextEdit


class MapCanvas extends Control:
	var editor: MapEditor
	var origin := Vector2.ZERO
	var zoom := 12.0
	var hover := Vector2i(-1, -1)
	var hover_on := false
	var keep_hover := false
	var painting := false
	var panning := false
	var tex: ImageTexture
	var tex_rev := -1

	const TILE_COLOR := {
		SimConst.TILE_GRASS: Color("4a7a3a"),
		SimConst.TILE_WATER: Color("1e6ea8"),
		SimConst.TILE_ROCK: Color("6b6560"),
		SimConst.TILE_TREE: Color("163d1e"),
		SimConst.TILE_GOLD: Color("e6c14a"),
		SimConst.TILE_STONE: Color("b7bcc2"),
	}
	const ROAD_COLOR := Color("a07840")


	func _ready() -> void:
		texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		mouse_filter = Control.MOUSE_FILTER_STOP
		clip_contents = true
		mouse_exited.connect(_on_exit)


	func fit() -> void:
		var map := editor.doc
		if size.x < 40.0 or size.y < 40.0 or map.width < 1:
			return
		zoom = minf(size.x / float(map.width), size.y / float(map.height)) * 0.94
		zoom = clampf(zoom, 2.0, 48.0)
		origin = (size - Vector2(map.width, map.height) * zoom) / 2.0
		queue_redraw()


	func center_on(tx: float, ty: float) -> void:
		origin = size * 0.5 - Vector2(tx, ty) * zoom
		queue_redraw()
		if editor.minimap != null:
			editor.minimap.queue_redraw()


	func _gui_input(event: InputEvent) -> void:
		if event is InputEventMouseMotion:
			var motion := event as InputEventMouseMotion
			hover = _tile_at(motion.position)
			hover_on = true
			if panning:
				origin += motion.relative
				if editor.minimap != null:
					editor.minimap.queue_redraw()
			elif painting:
				editor.paint_to(hover)
			queue_redraw()
			accept_event()
			return
		if event is InputEventMouseButton:
			var button := event as InputEventMouseButton
			if button.button_index == MOUSE_BUTTON_WHEEL_UP or button.button_index == MOUSE_BUTTON_WHEEL_DOWN:
				if button.pressed:
					var factor = 1.12 if button.button_index == MOUSE_BUTTON_WHEEL_UP else 1.0 / 1.12
					_zoom_at(button.position, factor)
				accept_event()
				return
			if button.button_index == MOUSE_BUTTON_RIGHT or button.button_index == MOUSE_BUTTON_MIDDLE:
				panning = button.pressed
				accept_event()
				return
			if button.button_index == MOUSE_BUTTON_LEFT:
				hover = _tile_at(button.position)
				hover_on = true
				if button.pressed:
					if editor.tool == MapEditor.TOOL_PAINT:
						painting = true
						editor.begin_paint(hover)
					else:
						editor.click_tool(hover)
				elif painting:
					painting = false
					editor.end_paint()
				queue_redraw()
				accept_event()


	func _zoom_at(at: Vector2, factor: float) -> void:
		var before = (at - origin) / zoom
		zoom = clampf(zoom * factor, 2.0, 48.0)
		origin = at - before * zoom
		queue_redraw()
		if editor.minimap != null:
			editor.minimap.queue_redraw()


	func _tile_at(pos: Vector2) -> Vector2i:
		var local = (pos - origin) / zoom
		return Vector2i(floori(local.x), floori(local.y))


	func _on_exit() -> void:
		if keep_hover:
			return
		hover_on = false
		if painting:
			painting = false
			editor.end_paint()
		queue_redraw()


	func _draw() -> void:
		draw_rect(Rect2(Vector2.ZERO, size), Color("10140f"))
		var map := editor.doc
		_ensure_tex(map)
		if tex != null:
			draw_texture_rect(tex, Rect2(origin, Vector2(map.width, map.height) * zoom), false)
		if zoom >= 14.0:
			var grid := Color(0, 0, 0, 0.22)
			for x in map.width + 1:
				var px = origin.x + float(x) * zoom
				draw_line(Vector2(px, origin.y), Vector2(px, origin.y + float(map.height) * zoom), grid)
			for y in map.height + 1:
				var py = origin.y + float(y) * zoom
				draw_line(Vector2(origin.x, py), Vector2(origin.x + float(map.width) * zoom, py), grid)
		var font := ThemeDB.fallback_font
		for start in map.starts:
			var hx = int(start["hall_x"])
			var hy = int(start["hall_y"])
			var hw = int(start["hall_w"])
			var hh = int(start["hall_h"])
			var pid = int(start["player"])
			var color: Color = editor.player_color(pid)
			var rect := Rect2(origin + Vector2(hx, hy) * zoom, Vector2(hw, hh) * zoom)
			draw_rect(rect, Color(color.r, color.g, color.b, 0.38))
			draw_rect(rect, color, false, 2.0)
			if font != null:
				draw_string(font, rect.position + Vector2(4, mini(18.0, zoom)), str(pid + 1), HORIZONTAL_ALIGNMENT_LEFT, -1, int(mini(18, zoom)), color)
		if hover_on:
			var ghost: Rect2i = editor.cursor_rect(hover)
			var cursor := Rect2(origin + Vector2(ghost.position) * zoom, Vector2(ghost.size) * zoom)
			draw_rect(cursor, Color(1, 1, 1, 0.16))
			draw_rect(cursor, Color("f0d56a"), false, 2.0)


	func _ensure_tex(map: MapDocument) -> void:
		var sized = tex != null and tex.get_width() == map.width and tex.get_height() == map.height
		if sized and tex_rev == map.rev:
			return
		var image := Image.create(map.width, map.height, false, Image.FORMAT_RGBA8)
		for y in map.height:
			for x in map.width:
				var tile = int(map.tiles[y * map.width + x])
				var color: Color = TILE_COLOR.get(tile, TILE_COLOR[SimConst.TILE_GRASS])
				if tile == SimConst.TILE_GRASS and map.roads[y * map.width + x] != 0:
					color = ROAD_COLOR
				image.set_pixel(x, y, color)
		# ImageTexture.update refuses a different size. Apply 48→96 used to
		# leave the old grass stamp stretched over the new map, so paint,
		# mines, trees, and bridges vanished while start markers still drew.
		if not sized:
			tex = ImageTexture.create_from_image(image)
		else:
			tex.update(image)
		tex_rev = map.rev


class MiniMap extends Control:
	var editor: MapEditor


	func _ready() -> void:
		texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		mouse_filter = Control.MOUSE_FILTER_STOP


	func _gui_input(event: InputEvent) -> void:
		if event is InputEventMouseButton:
			var button := event as InputEventMouseButton
			if button.button_index == MOUSE_BUTTON_LEFT and button.pressed:
				_jump(button.position)
				accept_event()
		elif event is InputEventMouseMotion:
			var motion := event as InputEventMouseMotion
			if motion.button_mask & MOUSE_BUTTON_MASK_LEFT:
				_jump(motion.position)
				accept_event()


	func _jump(pos: Vector2) -> void:
		var fit := _fit_rect()
		if fit.size.x < 1.0 or not fit.has_point(pos):
			return
		var map := editor.doc
		var tx = (pos.x - fit.position.x) / fit.size.x * float(map.width)
		var ty = (pos.y - fit.position.y) / fit.size.y * float(map.height)
		editor.canvas.center_on(tx, ty)


	func _draw() -> void:
		draw_rect(Rect2(Vector2.ZERO, size), Color("10140f"))
		if editor.canvas == null or editor.canvas.tex == null:
			editor.canvas._ensure_tex(editor.doc)
		var fit := _fit_rect()
		if editor.canvas.tex != null:
			draw_texture_rect(editor.canvas.tex, fit, false)
		var map := editor.doc
		var scale = fit.size / Vector2(map.width, map.height)
		var t0 = -editor.canvas.origin / editor.canvas.zoom
		var view = editor.canvas.size / editor.canvas.zoom
		var a = fit.position + Vector2(t0.x, t0.y) * scale
		var b = a + Vector2(view.x, view.y) * scale
		var shown := Rect2(a, b - a).intersection(Rect2(fit.position, fit.size))
		if shown.size.x > 1.0 and shown.size.y > 1.0:
			draw_rect(shown, Color(1, 1, 1, 0.85), false, 1.0)


	func _fit_rect() -> Rect2:
		var map := editor.doc
		if map.width < 1 or map.height < 1 or size.x < 4.0:
			return Rect2()
		var scale := minf(size.x / float(map.width), size.y / float(map.height))
		var drawn := Vector2(float(map.width) * scale, float(map.height) * scale)
		return Rect2((size - drawn) * 0.5, drawn)
