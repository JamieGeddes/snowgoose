extends Node
## Registers every input action in code so the controller map lives in one readable place.
## Actions: move_left/right/forward/back, look_left/right/up/down, grab, honk, run, sneak,
## flap, todo, pause, ui navigation uses Godot's built-in ui_* actions.
## The web build swaps the keys a browser keeps for itself: see `sneak_keys` and `pause_keys`.

const DEADZONE := 0.2


func _enter_tree() -> void:
	_axis(&"move_left", JOY_AXIS_LEFT_X, -1.0, [KEY_A, KEY_LEFT])
	_axis(&"move_right", JOY_AXIS_LEFT_X, 1.0, [KEY_D, KEY_RIGHT])
	_axis(&"move_forward", JOY_AXIS_LEFT_Y, -1.0, [KEY_W, KEY_UP])
	_axis(&"move_back", JOY_AXIS_LEFT_Y, 1.0, [KEY_S, KEY_DOWN])
	_axis(&"look_left", JOY_AXIS_RIGHT_X, -1.0, [KEY_J])
	_axis(&"look_right", JOY_AXIS_RIGHT_X, 1.0, [KEY_L])
	_axis(&"look_up", JOY_AXIS_RIGHT_Y, -1.0, [KEY_I])
	_axis(&"look_down", JOY_AXIS_RIGHT_Y, 1.0, [KEY_K])
	_axis(&"run", JOY_AXIS_TRIGGER_RIGHT, 1.0, [KEY_SHIFT])
	_axis(&"sneak", JOY_AXIS_TRIGGER_LEFT, 1.0, sneak_keys(OS.has_feature("web")))
	_button(&"grab", JOY_BUTTON_A, [KEY_SPACE])
	_button(&"honk", JOY_BUTTON_X, [KEY_H])
	_button(&"flap", JOY_BUTTON_B, [KEY_F])
	_button(&"todo", JOY_BUTTON_Y, [KEY_TAB])
	_button(&"pause", JOY_BUTTON_START, pause_keys(OS.has_feature("web")))


## In a browser Ctrl+W closes the tab and Ctrl+S/D open dialogs, so sneak is C alone there.
static func sneak_keys(web: bool) -> Array:
	return [KEY_C] if web else [KEY_CTRL, KEY_C]


## A browser takes Escape to leave fullscreen, so the web build pauses on P first.
static func pause_keys(web: bool) -> Array:
	return [KEY_P, KEY_ESCAPE] if web else [KEY_ESCAPE]


func _axis(action: StringName, axis: JoyAxis, value: float, keys: Array) -> void:
	_ensure(action)
	var ev := InputEventJoypadMotion.new()
	ev.axis = axis
	ev.axis_value = value
	InputMap.action_add_event(action, ev)
	_keys(action, keys)


func _button(action: StringName, button: JoyButton, keys: Array) -> void:
	_ensure(action)
	var ev := InputEventJoypadButton.new()
	ev.button_index = button
	InputMap.action_add_event(action, ev)
	_keys(action, keys)


func _keys(action: StringName, keys: Array) -> void:
	for key: Key in keys:
		var ev := InputEventKey.new()
		ev.physical_keycode = key
		InputMap.action_add_event(action, ev)


func _ensure(action: StringName) -> void:
	if not InputMap.has_action(action):
		InputMap.add_action(action, DEADZONE)
