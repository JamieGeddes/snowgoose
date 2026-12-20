class_name TitleScreen
extends Control
## Title screen: game name, "Press A to start" with a code-drawn glyph, falling snow.
## Pressing start opens the level select: every level with a scene can be chosen, in any order,
## with a tick on completed ones. Focus starts on the level "Play" would resume; cancel goes back.
## Opens straight on the select after Game.go_to_level_select(), or with the user arg
## `--level-select` (for screenshots).

const UI_THEME := preload("res://src/ui/theme.tres")
const SKY := Color("BFE3F5")
const SNOW := Color("F4F7FB")
const SNOW_SHADOW := Color("C9D6EA")
const PINE := Color("2F6B4A")
const INK := Color("26222B")
const PAPER := Color("FBF3DC")
const TEAL := Color("2B6F8A")
const HAT_GREEN := Color("4C9A3F")
const TITLE_SIZE := 190
const TITLE_SIZE_SELECT := 128
const FLAKES := 70

@export_file("*.tscn") var next_scene := "res://src/levels/01_pond/pond_level.tscn"

var _flakes: Array[Dictionary] = []
var _icon: GlyphIcon
var _title: Label
var _prompt_row: HBoxContainer
var _press_parts: Array[Control] = []
var _select: PanelContainer
var _level_buttons: Array[Button] = []
var _accept_icon: GlyphIcon
var _back_icon: GlyphIcon
var _selecting := false
var _use_pad := false
var _starting := false
var _time := 0.0


func _ready() -> void:
	theme = UI_THEME
	set_anchors_preset(Control.PRESET_FULL_RECT)
	_use_pad = not Input.get_connected_joypads().is_empty()
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	for i in FLAKES:
		_flakes.append({
			x = rng.randf(), y = rng.randf(), r = rng.randf_range(3.0, 9.0),
			v = rng.randf_range(0.03, 0.08), ph = rng.randf() * TAU,
		})
	_build()
	Input.joy_connection_changed.connect(func(_d: int, _c: bool) -> void:
		_use_pad = not Input.get_connected_joypads().is_empty()
		_refresh_glyph())
	_refresh_glyph()
	resized.connect(queue_redraw)
	var game := get_node_or_null("/root/Game")
	var want_select := "--level-select" in OS.get_cmdline_user_args()
	if game != null and bool(game.call("take_level_select_request")):
		want_select = true
	if want_select and game != null:
		open_level_select()


func _build() -> void:
	var centre := CenterContainer.new()
	centre.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(centre)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 40)
	v.alignment = BoxContainer.ALIGNMENT_CENTER
	centre.add_child(v)
	_title = Label.new()
	_title.text = "Snow Goose"
	_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_title.add_theme_font_size_override("font_size", TITLE_SIZE)
	_title.add_theme_color_override("font_color", Color("FBFAF5"))
	_title.add_theme_color_override("font_outline_color", INK)
	_title.add_theme_constant_override("outline_size", 24)
	_title.add_theme_color_override("font_shadow_color", Color(INK, 0.35))
	_title.add_theme_constant_override("shadow_offset_y", 14)
	_title.add_theme_constant_override("shadow_offset_x", 6)
	v.add_child(_title)
	var sub := Label.new()
	sub.text = "A snowy little menace"
	sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	sub.add_theme_font_size_override("font_size", 48)
	sub.add_theme_color_override("font_color", Color("2B6F8A"))
	v.add_child(sub)
	var spacer := Control.new()
	spacer.custom_minimum_size = Vector2(0, 90)
	v.add_child(spacer)
	_press_parts.assign([sub, spacer])
	_prompt_row = HBoxContainer.new()
	_prompt_row.alignment = BoxContainer.ALIGNMENT_CENTER
	_prompt_row.add_theme_constant_override("separation", 20)
	v.add_child(_prompt_row)
	var a := Label.new()
	a.text = "Press"
	a.add_theme_font_size_override("font_size", 56)
	_prompt_row.add_child(a)
	_icon = GlyphIcon.new()
	_icon.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_prompt_row.add_child(_icon)
	var b := Label.new()
	b.text = "to start"
	b.add_theme_font_size_override("font_size", 56)
	_prompt_row.add_child(b)
	_press_parts.append(_prompt_row)
	_select = _build_select()
	_select.visible = false
	v.add_child(_select)


func _build_select() -> PanelContainer:
	var panel := PanelContainer.new()
	panel.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 18)
	panel.add_child(box)
	var head := Label.new()
	head.text = "Choose a level"
	head.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	head.add_theme_font_size_override("font_size", 60)
	head.add_theme_color_override("font_color", TEAL)
	box.add_child(head)
	var list := VBoxContainer.new()
	list.add_theme_constant_override("separation", 14)
	box.add_child(list)
	var hints := HBoxContainer.new()
	hints.alignment = BoxContainer.ALIGNMENT_CENTER
	hints.add_theme_constant_override("separation", 16)
	box.add_child(hints)
	_accept_icon = GlyphIcon.new()
	_accept_icon.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	hints.add_child(_accept_icon)
	hints.add_child(_hint_label("Play"))
	var gap := Control.new()
	gap.custom_minimum_size = Vector2(36, 0)
	hints.add_child(gap)
	_back_icon = GlyphIcon.new()
	_back_icon.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	hints.add_child(_back_icon)
	hints.add_child(_hint_label("Back"))
	panel.set_meta(&"list", list)
	return panel


func _hint_label(text: String) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", 40)
	return l


## Rebuilds the level rows from Game.level_select_entries() and returns the default row index.
func _fill_levels() -> int:
	var list: VBoxContainer = _select.get_meta(&"list")
	for c in list.get_children():
		c.queue_free()
	_level_buttons.clear()
	var game := get_node("/root/Game")
	var entries: Array[Dictionary] = []
	entries.assign(game.call("level_select_entries"))
	for i in entries.size():
		var e: Dictionary = entries[i]
		var btn := _level_button(i + 1, e)
		list.add_child(btn)
		_level_buttons.append(btn)
	var playable := _level_buttons.filter(func(b: Button) -> bool: return not b.disabled)
	if playable.size() > 1:
		(playable[0] as Button).focus_neighbor_top = (playable[-1] as Button).get_path()
		(playable[-1] as Button).focus_neighbor_bottom = (playable[0] as Button).get_path()
	return LevelFlow.select_default(entries, game.call("resume_level"))


func _level_button(n: int, e: Dictionary) -> Button:
	var btn := Button.new()
	btn.text = "%d   %s" % [n, e.name]
	btn.alignment = HORIZONTAL_ALIGNMENT_LEFT
	btn.custom_minimum_size = Vector2(900, 88)
	btn.set_meta(&"level_id", e.id)
	if e.playable:
		btn.focus_mode = Control.FOCUS_ALL
		btn.pressed.connect(func() -> void: _choose(e.id))
	else:
		btn.disabled = true
		btn.focus_mode = Control.FOCUS_NONE
		var off := StyleBoxFlat.new()
		off.bg_color = SNOW_SHADOW
		off.border_color = Color(INK, 0.35)
		off.set_border_width_all(4)
		off.border_width_bottom = 8
		off.set_corner_radius_all(28)
		off.content_margin_left = 36.0
		off.content_margin_right = 36.0
		off.content_margin_top = 14.0
		off.content_margin_bottom = 14.0
		btn.add_theme_stylebox_override("disabled", off)
		btn.add_theme_color_override("font_disabled_color", Color(INK, 0.55))
		var soon := Label.new()
		soon.text = "Coming soon"
		soon.add_theme_font_size_override("font_size", 34)
		soon.add_theme_color_override("font_color", Color(INK, 0.6))
		soon.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		soon.set_anchors_and_offsets_preset(Control.PRESET_RIGHT_WIDE)
		soon.grow_horizontal = Control.GROW_DIRECTION_BEGIN
		soon.offset_right = -36.0
		soon.offset_bottom = -4.0  # the button's thicker bottom border
		btn.add_child(soon)
	if e.complete:
		var tick := TickMark.new()
		tick.ink = HAT_GREEN
		tick.line_width = 9.0
		tick.custom_minimum_size = Vector2(52, 52)
		tick.set_anchors_and_offsets_preset(Control.PRESET_CENTER_RIGHT)
		tick.offset_left = -36.0 - 52.0
		tick.offset_right = -36.0
		tick.offset_top = -26.0
		tick.offset_bottom = 26.0
		tick.mouse_filter = Control.MOUSE_FILTER_IGNORE
		btn.add_child(tick)
	return btn


func open_level_select() -> void:
	if _selecting or _starting:
		return
	_selecting = true
	for c in _press_parts:
		c.visible = false
	_title.add_theme_font_size_override("font_size", TITLE_SIZE_SELECT)
	_select.visible = true
	var i := _fill_levels()
	if i >= 0:
		_level_buttons[i].grab_focus.call_deferred()


func close_level_select() -> void:
	if not _selecting or _starting:
		return
	_selecting = false
	_select.visible = false
	_title.add_theme_font_size_override("font_size", TITLE_SIZE)
	for c in _press_parts:
		c.visible = true
	get_viewport().gui_release_focus()


func is_level_select_open() -> bool:
	return _selecting


func _refresh_glyph() -> void:
	var joy := ""
	if _use_pad:
		var pads := Input.get_connected_joypads()
		if not pads.is_empty():
			joy = Input.get_joy_name(pads[0])
			if joy == "":
				joy = "Xbox Controller"
	_icon.set_glyph(Glyphs.glyph_for(&"grab", joy), 76.0)
	_accept_icon.set_glyph(Glyphs.glyph_for(&"grab", joy), 60.0)
	_back_icon.set_glyph(Glyphs.glyph_for(&"ui_cancel", joy), 60.0)


func _process(delta: float) -> void:
	_time += delta
	for f in _flakes:
		f.y += f.v * delta
		if f.y > 1.05:
			f.y = -0.05
	_prompt_row.modulate.a = 0.75 + 0.25 * sin(_time * 3.0)
	_title.rotation = sin(_time * 1.2) * 0.012
	_title.pivot_offset = _title.size * 0.5
	queue_redraw()


func _draw() -> void:
	var s := size
	draw_rect(Rect2(Vector2.ZERO, s), SKY)
	# Rolling snow hills.
	_hill(Vector2(s.x * 0.2, s.y * 0.93), s.x * 0.75, s.y * 0.2, SNOW_SHADOW)
	_hill(Vector2(s.x * 0.8, s.y * 0.95), s.x * 0.8, s.y * 0.22, SNOW_SHADOW)
	_hill(Vector2(s.x * 0.5, s.y), s.x * 0.9, s.y * 0.2, SNOW)
	for px in [0.07, 0.13, 0.89, 0.94]:
		_pine(Vector2(s.x * px, s.y * (0.86 + 0.02 * sin(px * 40.0))), s.y * 0.2)
	for f in _flakes:
		var x: float = f.x * s.x + sin(_time * 0.8 + f.ph) * 24.0
		draw_circle(Vector2(x, f.y * s.y), f.r, Color(1, 1, 1, 0.9))


func _hill(c: Vector2, w: float, h: float, col: Color) -> void:
	var pts := PackedVector2Array()
	for i in 41:
		var t := float(i) / 40.0
		var x := c.x - w * 0.5 + w * t
		pts.append(Vector2(x, c.y - sin(t * PI) * h))
	pts.append(Vector2(c.x + w * 0.5, size.y + 10))
	pts.append(Vector2(c.x - w * 0.5, size.y + 10))
	draw_colored_polygon(pts, col)


func _pine(base: Vector2, h: float) -> void:
	draw_rect(Rect2(base + Vector2(-h * 0.05, -h * 0.12), Vector2(h * 0.1, h * 0.14)), Color("6B4A33"))
	for i in 3:
		var y := base.y - h * 0.12 - i * h * 0.27
		var w := h * (0.36 - i * 0.07)
		draw_colored_polygon(PackedVector2Array([
			Vector2(base.x, y - h * 0.38), Vector2(base.x + w, y), Vector2(base.x - w, y)]), PINE)
		draw_colored_polygon(PackedVector2Array([
			Vector2(base.x, y - h * 0.38), Vector2(base.x + w * 0.38, y - h * 0.24),
			Vector2(base.x - w * 0.38, y - h * 0.24)]), SNOW)


func _input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and _use_pad:
		_use_pad = false
		_refresh_glyph()
	elif (event is InputEventJoypadButton and event.pressed) and not _use_pad \
			and not Input.get_connected_joypads().is_empty():
		_use_pad = true
		_refresh_glyph()
	if _starting or event.is_echo():
		return
	if _selecting:
		if event.is_action_pressed(&"grab") or event.is_action_pressed(&"ui_accept"):
			get_viewport().set_input_as_handled()
			var focused := get_viewport().gui_get_focus_owner()
			if focused in _level_buttons and not (focused as Button).disabled:
				_choose(focused.get_meta(&"level_id"))
		elif event.is_action_pressed(&"ui_cancel") or event.is_action_pressed(&"flap"):
			# Flap is the cancel the Back glyph shows (F on keyboard; B on pad is both).
			get_viewport().set_input_as_handled()
			close_level_select()
		return
	if event.is_action_pressed(&"grab") or event.is_action_pressed(&"ui_accept"):
		get_viewport().set_input_as_handled()
		start_game()


## "Press to start": opens the level select (or, without the Game autoload, loads next_scene).
func start_game() -> void:
	if _starting:
		return
	var use_game := has_node("/root/Game")
	if use_game:
		open_level_select()
		return
	if not ResourceLoader.exists(next_scene):
		push_warning("Title: next scene missing: %s" % next_scene)
		return
	_fade_out(func() -> void: get_tree().change_scene_to_file(next_scene))


func _choose(level_id: StringName) -> void:
	if _starting:
		return
	_fade_out(func() -> void: get_node("/root/Game").call("start_level", level_id))


func _fade_out(then: Callable) -> void:
	_starting = true
	var fade := ColorRect.new()
	fade.color = Color(SKY, 0.0)
	fade.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(fade)
	var tw := create_tween()
	tw.tween_property(fade, "color:a", 1.0, 0.4)
	tw.tween_callback(then)
