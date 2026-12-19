class_name LevelComplete
extends CanvasLayer
## Centred card shown when Events.level_completed fires; dismisses itself after 4 s.

const UI_THEME := preload("res://src/ui/theme.tres")
const SHOW_SECONDS := 4.0

var _root: Control
var _card: PanelContainer
var _title: Label
var _sub: Label
var _tween: Tween


func _ready() -> void:
	layer = 15
	_build()
	_root.visible = false
	Events.level_completed.connect(show_for)


func _build() -> void:
	_root = Control.new()
	_root.theme = UI_THEME
	_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_root)
	var centre := CenterContainer.new()
	centre.set_anchors_preset(Control.PRESET_FULL_RECT)
	centre.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(centre)
	_card = PanelContainer.new()
	_card.custom_minimum_size = Vector2(1000, 0)
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color("FBF3DC")
	sb.set_corner_radius_all(40)
	sb.set_content_margin_all(56)
	sb.border_color = Color("E3B341")
	sb.set_border_width_all(10)
	sb.shadow_color = Color(0, 0, 0, 0.35)
	sb.shadow_size = 30
	sb.shadow_offset = Vector2(0, 14)
	_card.add_theme_stylebox_override("panel", sb)
	centre.add_child(_card)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 20)
	_card.add_child(v)
	_title = Label.new()
	_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_title.add_theme_font_size_override("font_size", 80)
	_title.add_theme_color_override("font_color", Color("4C9A3F"))
	v.add_child(_title)
	_sub = Label.new()
	_sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_sub.add_theme_font_size_override("font_size", 48)
	v.add_child(_sub)


func show_for(level_id: StringName) -> void:
	if has_node("/root/Game") and bool(get_node("/root/Game").call("is_end_card_open")):
		return
	var done := 0
	var total := 0
	if has_node("/root/TaskManager"):
		for r in TaskManager.tasks_for_level(level_id):
			total += 1
			if r.done:
				done += 1
	var level_name: String = Hud.LEVEL_NAMES.get(level_id, String(level_id).capitalize())
	_title.text = "%s complete!" % level_name
	_sub.text = "%d of %d tasks done" % [done, total] if total > 0 else "All done!"
	_root.visible = true
	_card.reset_size()
	_card.pivot_offset = _card.size * 0.5
	_card.modulate.a = 0.0
	_card.scale = Vector2(0.8, 0.8)
	if _tween:
		_tween.kill()
	_tween = create_tween()
	_tween.tween_property(_card, "modulate:a", 1.0, 0.25)
	_tween.parallel().tween_property(_card, "scale", Vector2.ONE, 0.35) \
			.set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	_tween.tween_interval(SHOW_SECONDS - 0.9)
	_tween.tween_property(_card, "modulate:a", 0.0, 0.4)
	_tween.tween_callback(func() -> void: _root.visible = false)
