class_name PauseMenu
extends CanvasLayer
## Pause overlay. Opened by the `pause` action; pauses the tree and keeps running itself.
## "Choose level" returns to the title's level select (Game.go_to_level_select).
## Pages: main, controls, settings, confirm-reset. Navigate with d-pad/stick, A accepts, B goes back.
## Controls lists every action with its controller button and keyboard key side by side, so it
## needs no guess at which the player is using.

const UI_THEME := preload("res://src/ui/theme.tres")
const INK := Color("26222B")
const PAPER := Color("FBF3DC")
## Rows of the controls page: [action, what it does].
const CONTROLS := [
	[&"move", "Move"], [&"look", "Camera"], [&"grab", "Grab / drop"], [&"honk", "Honk"],
	[&"flap", "Flap"], [&"sneak", "Sneak"], [&"run", "Run"], [&"todo", "To-do list"],
	[&"pause", "Pause"]]
## The pad style shown when no controller is connected.
const DEFAULT_PAD := "Xbox Controller"

var _root: Control
var _dim: ColorRect
var _panel: PanelContainer
var _pages: Dictionary = {}
var _page: StringName = &"main"
var _scale_slider: HSlider
var _scale_value: Label
var _vsync_button: Button
var _fullscreen_button: Button
var _tips_button: Button
var _pad_icons: Array[GlyphIcon] = []
var _open := false
var _tween: Tween


func _ready() -> void:
	layer = 20
	process_mode = Node.PROCESS_MODE_ALWAYS
	_build()
	_root.visible = false


func is_open() -> bool:
	return _open


func _build() -> void:
	_root = Control.new()
	_root.theme = UI_THEME
	_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(_root)
	_dim = ColorRect.new()
	_dim.color = Color(0.1, 0.13, 0.22, 0.6)
	_dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	_root.add_child(_dim)
	var centre := CenterContainer.new()
	centre.set_anchors_preset(Control.PRESET_FULL_RECT)
	_root.add_child(centre)
	_panel = PanelContainer.new()
	_panel.custom_minimum_size = Vector2(760, 0)
	centre.add_child(_panel)

	var main := _page_box(&"main")
	var title := _title("Paused")
	main.add_child(title)
	_add_button(main, "Resume", close)
	_add_button(main, "Restart level", _on_restart)
	_add_button(main, "Choose level", _on_choose_level)
	_add_button(main, "Controls", func() -> void: _show_page(&"controls"))
	_add_button(main, "Settings", func() -> void: _show_page(&"settings"))
	_add_button(main, "Reset progress", func() -> void: _show_page(&"confirm"))
	_add_button(main, "Quit to title", _on_quit)

	var st := _page_box(&"settings")
	st.add_child(_title("Settings"))
	st.add_child(_build_scale_row())
	_vsync_button = _add_button(st, "VSync: On", _on_vsync_pressed)
	_vsync_button.toggle_mode = false
	if OS.has_feature("web"):
		# The browser owns vsync; what a player wants there is to fill the screen.
		_vsync_button.visible = false
		_fullscreen_button = _add_button(st, "Fullscreen: Off", _on_fullscreen_pressed)
		# Entering or leaving fullscreen resizes the window.
		get_window().size_changed.connect(_refresh_fullscreen_label)
	_tips_button = _add_button(st, "Tips: On", _on_tips_pressed)
	_add_button(st, "Back", func() -> void: _show_page(&"main"))

	var ct := _page_box(&"controls")
	ct.add_child(_title("Controls"))
	ct.add_child(_build_controls_grid())
	_add_button(ct, "Back", func() -> void: _show_page(&"main"))

	var cf := _page_box(&"confirm")
	cf.add_child(_title("Reset all progress?"))
	var msg := Label.new()
	msg.text = "Every finished task will be wiped."
	msg.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	cf.add_child(msg)
	_add_button(cf, "Keep my progress", func() -> void: _show_page(&"main"))
	_add_button(cf, "Yes, reset", _on_reset_confirmed)
	_show_page(&"main", false)


func _page_box(id: StringName) -> VBoxContainer:
	var b := VBoxContainer.new()
	b.add_theme_constant_override("separation", 20)
	_panel.add_child(b)
	_pages[id] = b
	return b


func _title(text: String) -> Label:
	var l := Label.new()
	l.text = text
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.add_theme_font_size_override("font_size", 64)
	l.add_theme_color_override("font_color", Color("2B6F8A"))
	return l


func _add_button(parent: Control, text: String, cb: Callable) -> Button:
	var b := Button.new()
	b.text = text
	b.focus_mode = Control.FOCUS_ALL
	b.pressed.connect(cb)
	parent.add_child(b)
	return b


func _build_controls_grid() -> Control:
	var grid := GridContainer.new()
	grid.columns = 3
	grid.add_theme_constant_override("h_separation", 48)
	grid.add_theme_constant_override("v_separation", 8)
	for head in ["", "Controller", "Keyboard"]:
		var l := Label.new()
		l.text = head
		l.add_theme_font_size_override("font_size", 32)
		l.add_theme_color_override("font_color", Color("2B6F8A"))
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		grid.add_child(l)
	for row in CONTROLS:
		var l := Label.new()
		l.text = row[1]
		l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		grid.add_child(l)
		var pad := GlyphIcon.new()
		pad.set_meta(&"action", row[0])
		pad.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
		grid.add_child(pad)
		_pad_icons.append(pad)
		var key := GlyphIcon.new()
		key.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
		key.set_glyph(Glyphs.glyph_for(row[0], ""), 52.0)
		grid.add_child(key)
	_refresh_pad_glyphs()
	return grid


## Shows the connected controller's own buttons (Xbox, PlayStation or Nintendo), else Xbox.
func _refresh_pad_glyphs() -> void:
	var joy := DEFAULT_PAD
	var pads := Input.get_connected_joypads()
	if not pads.is_empty() and Input.get_joy_name(pads[0]) != "":
		joy = Input.get_joy_name(pads[0])
	for icon in _pad_icons:
		icon.set_glyph(Glyphs.glyph_for(icon.get_meta(&"action"), joy), 52.0)


func _build_scale_row() -> Control:
	var row := PanelContainer.new()
	var normal := StyleBoxFlat.new()
	normal.bg_color = Color(0, 0, 0, 0)
	normal.set_corner_radius_all(28)
	normal.set_content_margin_all(14)
	normal.border_color = Color(0, 0, 0, 0)
	normal.set_border_width_all(4)
	var focused := normal.duplicate() as StyleBoxFlat
	focused.bg_color = Color("E3B341", 0.35)
	focused.border_color = INK
	row.add_theme_stylebox_override("panel", normal)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 10)
	row.add_child(v)
	var head := HBoxContainer.new()
	v.add_child(head)
	var l := Label.new()
	l.text = "Render scale"
	l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(l)
	_scale_value = Label.new()
	_scale_value.text = "100%"
	head.add_child(_scale_value)
	_scale_slider = HSlider.new()
	_scale_slider.min_value = 0
	_scale_slider.max_value = _steps().size() - 1
	_scale_slider.step = 1
	_scale_slider.value = _steps().size() - 1
	_scale_slider.custom_minimum_size = Vector2(0, 56)
	_scale_slider.focus_mode = Control.FOCUS_ALL
	_scale_slider.add_theme_icon_override("grabber", _grabber_icon(Color.WHITE))
	_scale_slider.add_theme_icon_override("grabber_highlight", _grabber_icon(Color("E3B341")))
	_scale_slider.add_theme_icon_override("grabber_disabled", _grabber_icon(Color.GRAY))
	_scale_slider.value_changed.connect(_on_scale_changed)
	_scale_slider.focus_entered.connect(func() -> void: row.add_theme_stylebox_override("panel", focused))
	_scale_slider.focus_exited.connect(func() -> void: row.add_theme_stylebox_override("panel", normal))
	v.add_child(_scale_slider)
	return row


static func _grabber_icon(col: Color) -> Texture2D:
	var n := 56
	var img := Image.create(n, n, false, Image.FORMAT_RGBA8)
	var c := Vector2(n, n) * 0.5
	for y in n:
		for x in n:
			var d := Vector2(x + 0.5, y + 0.5).distance_to(c)
			if d <= 27.0 - 0.0:
				var edge := d > 21.5
				img.set_pixel(x, y, INK if edge else col)
	return ImageTexture.create_from_image(img)


func _settings() -> Node:
	return get_node_or_null("/root/Settings")


func _steps() -> Array[float]:
	var s := _settings()
	if s != null and "RENDER_SCALE_STEPS" in s:
		return s.RENDER_SCALE_STEPS
	return [0.5, 0.67, 0.75, 0.85, 1.0]


func _step_text(i: int) -> String:
	return "< %d%% >" % int(roundf(_steps()[i] * 100.0))


func _sync_settings_widgets() -> void:
	var s := _settings()
	var cur := 1.0
	var vsync := true
	if s != null:
		cur = float(s.get("render_scale"))
		vsync = bool(s.get("vsync"))
	var best := 0
	var steps := _steps()
	for i in steps.size():
		if absf(steps[i] - cur) < absf(steps[best] - cur):
			best = i
	_scale_slider.set_value_no_signal(best)
	_scale_value.text = _step_text(best)
	_vsync_button.text = "VSync: " + ("On" if vsync else "Off")
	_refresh_tips_label()
	_refresh_fullscreen_label()


func _refresh_tips_label() -> void:
	var s := _settings()
	var on := s == null or bool(s.get("tips"))
	_tips_button.text = "Tips: " + ("On" if on else "Off")


## Frozen Pond control tips. Turning them back on shows every tip again.
func _on_tips_pressed() -> void:
	var s := _settings()
	if s != null and s.has_method("set_tips"):
		s.call("set_tips", not bool(s.get("tips")))
	_refresh_tips_label()


func _is_fullscreen() -> bool:
	return DisplayServer.window_get_mode() == DisplayServer.WINDOW_MODE_FULLSCREEN


## Web only. A browser grants fullscreen only from inside an input event, which a button press
## is, and may still refuse; the player can also leave it with Escape. So the label follows the
## window's real mode (see `_refresh_fullscreen_label`) instead of assuming the request worked.
func _on_fullscreen_pressed() -> void:
	DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED if _is_fullscreen()
			else DisplayServer.WINDOW_MODE_FULLSCREEN)


func _refresh_fullscreen_label() -> void:
	if _fullscreen_button:
		_fullscreen_button.text = "Fullscreen: " + ("On" if _is_fullscreen() else "Off")


func _on_scale_changed(v: float) -> void:
	var i := clampi(int(v), 0, _steps().size() - 1)
	_scale_value.text = _step_text(i)
	var s := _settings()
	if s != null and s.has_method("set_render_scale"):
		s.call("set_render_scale", _steps()[i])
	else:
		get_viewport().scaling_3d_scale = _steps()[i]


func _on_vsync_pressed() -> void:
	var s := _settings()
	var on := true
	if s != null and s.has_method("set_vsync"):
		on = not bool(s.get("vsync"))
		s.call("set_vsync", on)
	else:
		on = DisplayServer.window_get_vsync_mode() == DisplayServer.VSYNC_DISABLED
		DisplayServer.window_set_vsync_mode(
				DisplayServer.VSYNC_ENABLED if on else DisplayServer.VSYNC_DISABLED)
	_vsync_button.text = "VSync: " + ("On" if on else "Off")


func _on_restart() -> void:
	close()
	if has_node("/root/Game"):
		get_node("/root/Game").call("restart_level")
	else:
		get_tree().reload_current_scene()


func _on_choose_level() -> void:
	close()
	if has_node("/root/Game"):
		get_node("/root/Game").call("go_to_level_select")
	else:
		get_tree().quit()


func _on_quit() -> void:
	close()
	if has_node("/root/Game"):
		get_node("/root/Game").call("go_to_title")
	else:
		get_tree().quit()


func _on_reset_confirmed() -> void:
	if has_node("/root/Game"):
		close()
		get_node("/root/Game").call("reset_progress")
		return
	if has_node("/root/TaskManager"):
		TaskManager.reset_progress()
	_show_page(&"main")


func _end_card_open() -> bool:
	return has_node("/root/Game") and bool(get_node("/root/Game").call("is_end_card_open"))


func _show_page(id: StringName, focus: bool = true) -> void:
	_page = id
	for k: StringName in _pages:
		_pages[k].visible = (k == id)
	if id == &"settings":
		_sync_settings_widgets()
	elif id == &"controls":
		_refresh_pad_glyphs()
	_panel.reset_size()
	if focus:
		_focus_first.call_deferred()


func _focus_first() -> void:
	var page: Control = _pages[_page]
	var target := _first_focusable(page)
	if target:
		target.grab_focus()


func _first_focusable(n: Node) -> Control:
	for c in n.get_children():
		if c is Control and c.visible:
			if (c as Control).focus_mode == Control.FOCUS_ALL:
				return c
			var deeper := _first_focusable(c)
			if deeper:
				return deeper
	return null


func open() -> void:
	if _open:
		return
	_open = true
	get_tree().paused = true
	_show_page(&"main")
	_root.visible = true
	if _tween:
		_tween.kill()
	_tween = create_tween()
	_dim.modulate.a = 0.0
	_panel.modulate.a = 0.0
	_panel.pivot_offset = _panel.size * 0.5
	_panel.scale = Vector2(0.92, 0.92)
	_tween.set_parallel(true)
	_tween.tween_property(_dim, "modulate:a", 1.0, 0.2)
	_tween.tween_property(_panel, "modulate:a", 1.0, 0.2)
	_tween.tween_property(_panel, "scale", Vector2.ONE, 0.25) \
			.set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)


func close() -> void:
	if not _open:
		return
	_open = false
	get_tree().paused = false
	_root.visible = false


func _unhandled_input(event: InputEvent) -> void:
	if event.is_echo():
		return
	if event.is_action_pressed(&"pause"):
		if _end_card_open():
			return
		if _open:
			close()
		else:
			open()
		get_viewport().set_input_as_handled()
	elif _open and event.is_action_pressed(&"ui_cancel"):
		if _page == &"main":
			close()
		else:
			_show_page(&"main")
		get_viewport().set_input_as_handled()
