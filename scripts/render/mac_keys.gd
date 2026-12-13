class_name MacKeys
extends RefCounted

## Decides what a key does before the match sees it. Display settings are not involved.

enum Action { GAME, QUIT, CLOSE, MINIMIZE, TOGGLE_FULLSCREEN, LEAVE_FULLSCREEN }


static func action_for(keycode: int, meta: bool, _ctrl: bool, fullscreen: bool) -> Action:
	# Cmd+F and Ctrl+Cmd+F are the same toggle. Ctrl is ignored on purpose.
	if meta and keycode == KEY_Q:
		return Action.QUIT
	if meta and keycode == KEY_W:
		return Action.CLOSE
	if meta and keycode == KEY_M:
		return Action.MINIMIZE
	if meta and keycode == KEY_F:
		return Action.TOGGLE_FULLSCREEN
	if keycode == KEY_ESCAPE and fullscreen:
		return Action.LEAVE_FULLSCREEN
	return Action.GAME
