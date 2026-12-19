class_name TitleScreen
extends Control
## Title screen: game name, "Press A to start" with a code-drawn glyph, falling snow.

const UI_THEME := preload("res://src/ui/theme.tres")
const SKY := Color("BFE3F5")
const SNOW := Color("F4F7FB")
const SNOW_SHADOW := Color("C9D6EA")
const PINE := Color("2F6B4A")
const INK := Color("26222B")
const FLAKES := 70

@export_file("*.tscn") var next_scene := "res://src/levels/01_pond/pond_level.tscn"

var _flakes: Array[Dictionary] = []
var _icon: GlyphIcon
var _title: Label
var _prompt_row: HBoxContainer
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


func _build() -> void:
	var centre := CenterContainer.new()
	centre.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(centre)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 40)
	v.alignment = BoxContainer.ALIGNMENT_CENTER
	centre.add_child(v)
	_title = Label.new()
	_title.text = "Goose 2"
	_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_title.add_theme_font_size_override("font_size", 190)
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


func _refresh_glyph() -> void:
	var joy := ""
	if _use_pad:
		var pads := Input.get_connected_joypads()
		if not pads.is_empty():
			joy = Input.get_joy_name(pads[0])
			if joy == "":
				joy = "Xbox Controller"
	_icon.set_glyph(Glyphs.glyph_for(&"grab", joy), 76.0)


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
	if event.is_action_pressed(&"grab") or event.is_action_pressed(&"ui_accept"):
		get_viewport().set_input_as_handled()
		start_game()


func start_game() -> void:
	if _starting:
		return
	var use_game := has_node("/root/Game")
	if not use_game and not ResourceLoader.exists(next_scene):
		push_warning("Title: next scene missing: %s" % next_scene)
		return
	_starting = true
	var fade := ColorRect.new()
	fade.color = Color(SKY, 0.0)
	fade.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(fade)
	var tw := create_tween()
	tw.tween_property(fade, "color:a", 1.0, 0.4)
	tw.tween_callback(func() -> void:
		if use_game:
			get_node("/root/Game").call("start_level", &"pond")
		else:
			get_tree().change_scene_to_file(next_scene))
