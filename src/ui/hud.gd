class_name Hud
extends CanvasLayer
## In-game HUD: to-do note, task toasts, button prompt, first-seconds controls hint, and on the
## Frozen Pond the control tips (TutorialTips), which start once the controls hint has gone.
## Builds its widgets in _ready; the pause menu and level-complete card are child scenes.

const UI_THEME := preload("res://src/ui/theme.tres")
const PAPER := Color("FBF3DC")
const INK := Color("26222B")
const NOTE_WIDTH := 680.0
const TOAST_HOLD := 2.5
const HINT_SECONDS := 12.0
const HOLD_TO_PEEK := 0.35

var _safe: Control
var _note: PanelContainer
var _note_box: VBoxContainer
var _note_open := false
var _note_toggled := false
var _note_press_time := 0.0
var _note_tween: Tween

var _toast: PanelContainer
var _toast_tick: TickMark
var _toast_label: Label
var _toast_queue: Array[String] = []
var _toast_running := false

var _prompt_wrap: CenterContainer
var _prompt: PanelContainer
var _prompt_icon: GlyphIcon
var _prompt_label: Label
var _prompt_action: StringName = &""
var _prompt_tween: Tween

var _hints: PanelContainer
var _hint_tween: Tween
var _hint_icons: Array[GlyphIcon] = []
var _hint_actions: Array[StringName] = []

var _tips: TutorialTips

var _use_pad := false


func _ready() -> void:
	layer = 10
	_use_pad = not Input.get_connected_joypads().is_empty()
	_build_safe_area()
	_build_note()
	_build_toast()
	_build_prompt()
	_build_hints()
	_sync_tips()
	var settings := get_node_or_null("/root/Settings")
	if settings != null and settings.has_signal(&"changed"):
		settings.connect(&"changed", _sync_tips)
	Events.task_completed.connect(_on_task_completed)
	Events.task_revealed.connect(func(_id: StringName) -> void: _refresh_note())
	Events.prompt_changed.connect(_on_prompt_changed)
	if has_node("/root/TaskManager"):
		TaskManager.progress_changed.connect(_refresh_note)
	Input.joy_connection_changed.connect(_on_joy_changed)
	_refresh_note()
	_refresh_glyphs()
	_start_hint_timer()
	if has_node("/root/Game"):
		get_node("/root/Game").connect("level_started", func(_id: StringName) -> void: _start_hint_timer())


func _build_safe_area() -> void:
	_safe = Control.new()
	_safe.name = "Safe"
	_safe.theme = UI_THEME
	_safe.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_safe.anchor_left = 0.05
	_safe.anchor_right = 0.95
	_safe.anchor_top = 0.05
	_safe.anchor_bottom = 0.95
	add_child(_safe)
	move_child(_safe, 0)


# ---------------------------------------------------------------- to-do note

func _build_note() -> void:
	_note = PanelContainer.new()
	_note.name = "TodoNote"
	var sb := StyleBoxFlat.new()
	sb.bg_color = PAPER
	sb.set_corner_radius_all(14)
	sb.content_margin_left = 36
	sb.content_margin_right = 36
	sb.content_margin_top = 28
	sb.content_margin_bottom = 32
	sb.shadow_color = Color(0.1, 0.12, 0.2, 0.35)
	sb.shadow_size = 22
	sb.shadow_offset = Vector2(8, 12)
	sb.border_color = Color("E6D9B5")
	sb.set_border_width_all(3)
	_note.add_theme_stylebox_override("panel", sb)
	_note.custom_minimum_size.x = NOTE_WIDTH
	_note.rotation_degrees = -1.8
	_note.visible = false
	_note.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_note_box = VBoxContainer.new()
	_note_box.add_theme_constant_override("separation", 12)
	_note.add_child(_note_box)
	_safe.add_child(_note)


## The level being played (the HUD sits in its scene), else the furthest unlocked one.
func _level_id() -> StringName:
	var n := get_parent()
	while n != null:
		if n.has_method(&"_level_id"):
			return n.call(&"_level_id")
		n = n.get_parent()
	if has_node("/root/TaskManager"):
		return TaskManager.current_level()
	return &"pond"


func _refresh_note() -> void:
	if _note_box == null:
		return
	for c in _note_box.get_children():
		c.queue_free()
		_note_box.remove_child(c)
	var level := _level_id()
	var title := Label.new()
	title.text = LevelFlow.level_name(level)
	title.add_theme_font_size_override("font_size", 46)
	title.add_theme_color_override("font_color", Color("2B6F8A"))
	_note_box.add_child(title)
	_note_box.add_child(_rule(false))
	var rows: Array[Dictionary] = []
	if has_node("/root/TaskManager"):
		rows = TaskManager.tasks_for_level(level)
	var inner_w := NOTE_WIDTH - 72.0
	var final_added := false
	for r in rows:
		if not r.visible:
			continue
		if r.is_final and not final_added:
			_note_box.add_child(_rule(true))
			final_added = true
		var row := TaskRow.new()
		_note_box.add_child(row)
		row.setup(String(r.text), r.done, int(r.progress), int(r.count), inner_w)
	if rows.is_empty():
		var empty := Label.new()
		empty.text = "Nothing to do yet."
		_note_box.add_child(empty)
	_note.reset_size()
	if not _note_open:
		_note.position.x = -(_note.size.x + 200.0)


func _rule(dashed: bool) -> Control:
	var c := Control.new()
	c.custom_minimum_size = Vector2(0, 14)
	c.draw.connect(func() -> void:
		var y := c.size.y * 0.5
		if dashed:
			var x := 0.0
			while x < c.size.x:
				c.draw_line(Vector2(x, y), Vector2(minf(x + 18.0, c.size.x), y), INK, 3.0, true)
				x += 30.0
		else:
			c.draw_line(Vector2(0, y), Vector2(c.size.x, y), Color(INK, 0.5), 3.0, true))
	return c


func set_note_open(open: bool) -> void:
	if open == _note_open:
		return
	_note_open = open
	if _note_tween:
		_note_tween.kill()
	_note_tween = create_tween()
	_note.position.y = 20.0
	if open:
		_refresh_note()
		_note.visible = true
		_note.position.x = -(_note.size.x + 200.0)
		_note_tween.tween_property(_note, "position:x", 14.0, 0.35) \
				.set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	else:
		_note_tween.tween_property(_note, "position:x", -(_note.size.x + 200.0), 0.25) \
				.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN)
		_note_tween.tween_callback(func() -> void: _note.visible = _note_open)


func _input(event: InputEvent) -> void:
	var want := _use_pad
	if event is InputEventKey and event.pressed:
		want = false
	elif (event is InputEventJoypadButton and event.pressed) \
			or (event is InputEventJoypadMotion and absf(event.axis_value) > 0.6):
		want = not Input.get_connected_joypads().is_empty()
	if want != _use_pad:
		_use_pad = want
		_refresh_glyphs()
	if event.is_action_pressed(&"todo") and not event.is_echo():
		if _note_open:
			_note_toggled = false
			set_note_open(false)
		else:
			_note_press_time = Time.get_ticks_msec() / 1000.0
			_note_toggled = false
			set_note_open(true)
	elif event.is_action_released(&"todo") and _note_open:
		var held := Time.get_ticks_msec() / 1000.0 - _note_press_time
		if held >= HOLD_TO_PEEK:
			set_note_open(false)
		else:
			_note_toggled = true


# --------------------------------------------------------------------- toast

func _build_toast() -> void:
	_toast = PanelContainer.new()
	_toast.name = "Toast"
	var sb := StyleBoxFlat.new()
	sb.bg_color = PAPER
	sb.set_corner_radius_all(12)
	sb.content_margin_left = 28
	sb.content_margin_right = 36
	sb.content_margin_top = 14
	sb.content_margin_bottom = 14
	sb.border_color = Color("4C9A3F")
	sb.border_width_bottom = 8
	sb.shadow_color = Color(0.1, 0.12, 0.2, 0.35)
	sb.shadow_size = 16
	sb.shadow_offset = Vector2(0, 8)
	_toast.add_theme_stylebox_override("panel", sb)
	_toast.visible = false
	_toast.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 20)
	_toast.add_child(h)
	_toast_tick = TickMark.new()
	_toast_tick.custom_minimum_size = Vector2(52, 52)
	_toast_tick.ink = Color("4C9A3F")
	_toast_tick.line_width = 9.0
	_toast_tick.progress = 0.0
	h.add_child(_toast_tick)
	_toast_label = Label.new()
	_toast_label.add_theme_font_size_override("font_size", 40)
	h.add_child(_toast_label)
	_safe.add_child(_toast)


func _on_task_completed(task_id: StringName) -> void:
	var text := String(task_id).replace("_", " ")
	if has_node("/root/TaskManager"):
		var def := TaskManager.get_task(task_id)
		if def != null:
			text = def.text
	_toast_queue.append(text)
	if not _toast_running:
		_run_toasts()


func _run_toasts() -> void:
	_toast_running = true
	while not _toast_queue.is_empty():
		_toast_label.text = _toast_queue.pop_front()
		_toast_tick.progress = 0.0
		_toast.reset_size()
		await get_tree().process_frame
		_toast.reset_size()
		var x := (_safe.size.x - _toast.size.x) * 0.5
		var rest_y := 8.0
		_toast.position = Vector2(x, -_toast.size.y - 80.0)
		_toast.visible = true
		var tw := create_tween()
		tw.tween_property(_toast, "position:y", rest_y, 0.35) \
				.set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
		tw.tween_property(_toast_tick, "progress", 1.0, 0.4).set_trans(Tween.TRANS_SINE)
		tw.tween_interval(TOAST_HOLD)
		tw.tween_property(_toast, "position:y", -_toast.size.y - 80.0, 0.3) \
				.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN)
		await tw.finished
	_toast.visible = false
	_toast_running = false


# -------------------------------------------------------------------- prompt

func _build_prompt() -> void:
	_prompt_wrap = CenterContainer.new()
	_prompt_wrap.anchor_left = 0.0
	_prompt_wrap.anchor_right = 1.0
	_prompt_wrap.anchor_top = 1.0
	_prompt_wrap.anchor_bottom = 1.0
	_prompt_wrap.offset_left = 0.0
	_prompt_wrap.offset_right = 0.0
	_prompt_wrap.offset_top = -250.0
	_prompt_wrap.offset_bottom = -140.0
	_prompt_wrap.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_safe.add_child(_prompt_wrap)
	_prompt = PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(PAPER, 0.95)
	sb.set_corner_radius_all(48)
	sb.content_margin_left = 18
	sb.content_margin_right = 40
	sb.content_margin_top = 10
	sb.content_margin_bottom = 10
	sb.shadow_color = Color(0.1, 0.12, 0.2, 0.35)
	sb.shadow_size = 14
	sb.shadow_offset = Vector2(0, 6)
	_prompt.add_theme_stylebox_override("panel", sb)
	_prompt.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_prompt.modulate.a = 0.0
	_prompt.visible = false
	_prompt_wrap.add_child(_prompt)
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 20)
	h.alignment = BoxContainer.ALIGNMENT_CENTER
	_prompt.add_child(h)
	_prompt_icon = GlyphIcon.new()
	_prompt_icon.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	h.add_child(_prompt_icon)
	_prompt_label = Label.new()
	_prompt_label.add_theme_font_size_override("font_size", 44)
	h.add_child(_prompt_label)


func _on_prompt_changed(action: StringName, text: String) -> void:
	if _prompt_tween:
		_prompt_tween.kill()
	_prompt_tween = create_tween()
	if text == "":
		_prompt_tween.tween_property(_prompt, "modulate:a", 0.0, 0.15)
		_prompt_tween.tween_callback(func() -> void: _prompt.visible = false)
		return
	_prompt_action = action
	_prompt_label.text = text
	_prompt_icon.set_glyph(Glyphs.glyph_for(action, _joy_name()), 64.0)
	_prompt.visible = true
	_prompt.reset_size()
	_prompt.pivot_offset = _prompt.get_combined_minimum_size() * 0.5
	_prompt.scale = Vector2(0.85, 0.85)
	_prompt_tween.set_parallel(true)
	_prompt_tween.tween_property(_prompt, "modulate:a", 1.0, 0.15)
	_prompt_tween.tween_property(_prompt, "scale", Vector2.ONE, 0.2) \
			.set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)


# --------------------------------------------------------------------- hints

func _build_hints() -> void:
	_hints = PanelContainer.new()
	_hints.name = "ControlsHint"
	_hints.anchor_left = 0.5
	_hints.anchor_right = 0.5
	_hints.anchor_top = 1.0
	_hints.anchor_bottom = 1.0
	_hints.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_hints.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_hints.offset_bottom = -10.0
	_hints.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(INK, 0.72)
	sb.set_corner_radius_all(40)
	sb.content_margin_left = 30
	sb.content_margin_right = 30
	sb.content_margin_top = 10
	sb.content_margin_bottom = 10
	_hints.add_theme_stylebox_override("panel", sb)
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 22)
	_hints.add_child(h)
	var entries := [
		[&"move", "Move"], [&"look", "Camera"], [&"grab", "Grab"], [&"honk", "Honk"],
		[&"sneak", "Sneak"], [&"run", "Run"], [&"todo", "To-do list"]]
	for e in entries:
		var item := HBoxContainer.new()
		item.add_theme_constant_override("separation", 12)
		var icon := GlyphIcon.new()
		icon.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		item.add_child(icon)
		var lab := Label.new()
		lab.text = e[1]
		lab.add_theme_font_size_override("font_size", 36)
		lab.add_theme_color_override("font_color", Color.WHITE)
		item.add_child(lab)
		h.add_child(item)
		_hint_icons.append(icon)
		_hint_actions.append(e[0])
	_safe.add_child(_hints)


func _start_hint_timer() -> void:
	if _hint_tween:
		_hint_tween.kill()
	_hints.visible = true
	_hints.modulate.a = 1.0
	var tw := create_tween()
	_hint_tween = tw
	tw.tween_interval(HINT_SECONDS)
	tw.tween_property(_hints, "modulate:a", 0.0, 1.0)
	tw.tween_callback(func() -> void: _hints.visible = false)
	# The tips share the bottom of the screen with the bar, so they wait for it.
	if _tips != null:
		_tips.waiting = true
		tw.tween_callback(func() -> void:
			if _tips != null:
				_tips.waiting = false)


# ---------------------------------------------------------------------- tips

## Tips show on the pond only, and only while Settings.tips is on (switchable from the pause menu).
func _sync_tips() -> void:
	var settings := get_node_or_null("/root/Settings")
	var on := settings != null and bool(settings.get(&"tips")) and _level_id() == &"pond"
	if on and _tips == null:
		_tips = TutorialTips.new(settings.get(&"tips_done"))
		_safe.add_child(_tips)
		_tips.set_joy_name(_joy_name())
	elif not on and _tips != null:
		_tips.queue_free()
		_tips = null


# --------------------------------------------------------------------- glyphs

func _joy_name() -> String:
	if not _use_pad:
		return ""
	var pads := Input.get_connected_joypads()
	if pads.is_empty():
		return ""
	var n := Input.get_joy_name(pads[0])
	return n if n != "" else "Xbox Controller"


func _on_joy_changed(_device: int, _connected: bool) -> void:
	_use_pad = not Input.get_connected_joypads().is_empty()
	_refresh_glyphs()


func _refresh_glyphs() -> void:
	var joy := _joy_name()
	if _tips != null:
		_tips.set_joy_name(joy)
	for i in _hint_icons.size():
		_hint_icons[i].set_glyph(Glyphs.glyph_for(_hint_actions[i], joy), 52.0)
	if _prompt_label != null and _prompt_label.text != "":
		_prompt_icon.set_glyph(Glyphs.glyph_for(_prompt_action, joy), 64.0)
