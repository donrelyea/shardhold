class_name InputRouter
extends Node

## Turns mouse and keyboard into abstract events. The simulation never reads Input directly.

var events: Array = []
var held: Dictionary = {}
var mouse: Vector2 = Vector2.ZERO


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		var mb = event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_WHEEL_UP or mb.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			if mb.pressed:
				var dir = -1
				if mb.button_index == MOUSE_BUTTON_WHEEL_UP:
					dir = 1
				events.append({"t": "wheel", "dir": dir, "pos": mb.position})
				get_viewport().set_input_as_handled()
			return
		var button = ""
		if mb.button_index == MOUSE_BUTTON_LEFT:
			button = "left"
		elif mb.button_index == MOUSE_BUTTON_RIGHT:
			button = "right"
		elif mb.button_index == MOUSE_BUTTON_MIDDLE:
			button = "middle"
		else:
			return
		mouse = mb.position
		events.append({
			"t": "down" if mb.pressed else "up",
			"button": button,
			"pos": mb.position,
			"shift": mb.shift_pressed,
			"ctrl": mb.ctrl_pressed or mb.meta_pressed,
		})
		get_viewport().set_input_as_handled()
	elif event is InputEventMouseMotion:
		var mm = event as InputEventMouseMotion
		mouse = mm.position
		if mm.button_mask & MOUSE_BUTTON_MASK_MIDDLE:
			events.append({"t": "mmove", "rel": mm.relative, "pos": mm.position})
	elif event is InputEventKey:
		var key = event as InputEventKey
		if key.echo:
			return
		# Command shortcuts belong to the menu bar: Quit, Close, Minimize, Full Screen, Hide.
		# Leaving them unhandled lets macOS and the native menu do the usual thing, and
		# keeps Cmd+W from panning the camera.
		if key.meta_pressed and (key.keycode == KEY_Q or key.keycode == KEY_W or key.keycode == KEY_M or key.keycode == KEY_F or key.keycode == KEY_H):
			return
		if key.pressed:
			held[key.keycode] = true
		else:
			held.erase(key.keycode)
		events.append({
			"t": "key",
			"key": key.keycode,
			"pressed": key.pressed,
			"shift": key.shift_pressed,
			"ctrl": key.ctrl_pressed or key.meta_pressed,
		})
		get_viewport().set_input_as_handled()


func drain() -> Array:
	var out: Array = events.duplicate()
	events.clear()
	return out


func is_held(key: int) -> bool:
	return bool(held.get(key, false))


func edge_vector() -> Vector2:
	var vp = get_viewport().get_visible_rect().size
	mouse = get_viewport().get_mouse_position()
	if mouse.x < 0.0 or mouse.y < 0.0 or mouse.x > vp.x or mouse.y > vp.y:
		return Vector2.ZERO
	var hovered = get_viewport().gui_get_hovered_control()
	if hovered != null and hovered.mouse_filter != Control.MOUSE_FILTER_IGNORE:
		return Vector2.ZERO
	var v = Vector2.ZERO
	var margin = 8.0
	if mouse.x <= margin:
		v.x = -1.0
	elif mouse.x >= vp.x - margin:
		v.x = 1.0
	if mouse.y <= margin:
		v.y = -1.0
	elif mouse.y >= vp.y - margin:
		v.y = 1.0
	return v
