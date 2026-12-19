class_name Glyphs
extends RefCounted
## Maps an input action to a drawable button glyph description.
## `glyph_for` is pure for pad names: pass joy_name "" for keyboard.
## Returned Dictionary keys:
##   style:  "xbox" | "playstation" | "nintendo" | "keyboard"
##   kind:   "face" | "trigger" | "stick" | "menu" | "key"
##   label:  text drawn on the glyph ("A", "RT", "Space"...); empty when `symbol` is used
##   symbol: "" | "cross" | "circle" | "square" | "triangle" (PlayStation face buttons)
##   color:  Color of the button disc (or symbol colour on PlayStation)

const INK := Color("26222B")
const GREEN := Color("4C9A3F")
const RED := Color("C4553F")
const BLUE := Color("2B6F8A")
const YELLOW := Color("E3B341")
const PS_BLUE := Color("5B8FD6")
const PS_RED := Color("E0657A")
const PS_PINK := Color("D58AC4")
const PS_GREEN := Color("55B98A")
const GREY := Color("6B6F7E")

## Physical face position of each action on a pad: bottom, right, left, top.
const FACE_POSITION := {
	&"grab": "bottom", &"ui_accept": "bottom",
	&"flap": "right", &"ui_cancel": "right",
	&"honk": "left",
	&"todo": "top",
}


static func style_for_joy(joy_name: String) -> String:
	var n := joy_name.to_lower()
	for key in ["playstation", "ps3", "ps4", "ps5", "dualshock", "dualsense", "sony"]:
		if n.contains(key):
			return "playstation"
	for key in ["nintendo", "switch", "joy-con", "joycon", "pro controller"]:
		if n.contains(key):
			return "nintendo"
	return "xbox"


static func glyph_for(action: StringName, joy_name: String) -> Dictionary:
	if joy_name == "":
		return _keyboard(action)
	var style := style_for_joy(joy_name)
	if FACE_POSITION.has(action):
		return _face(style, FACE_POSITION[action])
	match action:
		&"run":
			return _simple(style, "trigger", {"xbox": "RT", "playstation": "R2", "nintendo": "ZR"}[style])
		&"sneak":
			return _simple(style, "trigger", {"xbox": "LT", "playstation": "L2", "nintendo": "ZL"}[style])
		&"pause":
			return _simple(style, "menu", {"xbox": "Menu", "playstation": "Options", "nintendo": "+"}[style])
		&"move_left", &"move_right", &"move_forward", &"move_back", &"move":
			return _simple(style, "stick", "L")
		&"look_left", &"look_right", &"look_up", &"look_down", &"look":
			return _simple(style, "stick", "R")
	return _simple(style, "key", String(action))


static func _face(style: String, pos: String) -> Dictionary:
	match style:
		"playstation":
			var sym: String = {"bottom": "cross", "right": "circle", "left": "square", "top": "triangle"}[pos]
			var col: Color = {"bottom": PS_BLUE, "right": PS_RED, "left": PS_PINK, "top": PS_GREEN}[pos]
			return {style = style, kind = "face", label = "", symbol = sym, color = col}
		"nintendo":
			# Nintendo labels: bottom B, right A, left Y, top X.
			var lab: String = {"bottom": "B", "right": "A", "left": "Y", "top": "X"}[pos]
			return {style = style, kind = "face", label = lab, symbol = "", color = GREY}
		_:
			var lab2: String = {"bottom": "A", "right": "B", "left": "X", "top": "Y"}[pos]
			var col2: Color = {"bottom": GREEN, "right": RED, "left": BLUE, "top": YELLOW}[pos]
			return {style = style, kind = "face", label = lab2, symbol = "", color = col2}


static func _simple(style: String, kind: String, label: String) -> Dictionary:
	return {style = style, kind = kind, label = label, symbol = "", color = GREY}


static func _keyboard(action: StringName) -> Dictionary:
	var label := key_label(action)
	match action:
		&"move":
			label = _key_group([&"move_forward", &"move_left", &"move_back", &"move_right"])
		&"look":
			label = _key_group([&"look_up", &"look_left", &"look_down", &"look_right"])
	return {style = "keyboard", kind = "key", label = label, symbol = "", color = Color("FBF3DC")}


static func _key_group(actions: Array) -> String:
	var s := ""
	for a: StringName in actions:
		s += key_label(a)
	return s


## First keyboard key bound to `action`, as short text. "?" when none.
static func key_label(action: StringName) -> String:
	var act := action
	if act == &"ui_accept":
		act = &"grab"
	elif act == &"ui_cancel":
		act = &"flap"
	if not InputMap.has_action(act):
		return "?"
	for ev in InputMap.action_get_events(act):
		if ev is InputEventKey:
			var k := ev as InputEventKey
			var code: Key = k.physical_keycode if k.physical_keycode != KEY_NONE else k.keycode
			var s := OS.get_keycode_string(code)
			return s if s != "" else "?"
	return "?"
