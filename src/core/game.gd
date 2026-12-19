extends Node
## Level flow. Autoload name: `Game`.
##
## API for UI (title, pause menu):
##   Game.start_level(level_id := &"pond")   load a level scene (title "Play" calls this)
##   Game.restart_level()                    reload the current level; task progress is kept
##   Game.reset_progress()                   wipe saved progress and restart the current level
##                                           (or just wipe it when called from the title)
##   Game.go_to_title()                      back to res://src/ui/title.tscn (falls back to the level)
##   Game.current_level_id: StringName       &"" when not in a level
##   signal level_started(level_id)
##   signal end_card_shown / end_card_closed
## On Events.level_completed Game plays a short celebration, the level opens its gate, then
## Game shows a simple "To be continued" end card (dismiss with grab/accept to keep playing).

signal level_started(level_id: StringName)
signal end_card_shown
signal end_card_closed

const TITLE_SCENE := "res://src/ui/title.tscn"
const UI_THEME := "res://src/ui/theme.tres"
const LEVEL_SCENES := {
	&"pond": "res://src/levels/01_pond/pond_level.tscn",
}
const NEXT_LEVEL_NAMES := {
	&"pond": "Winter Market",
}
## Seconds between the final task completing and the end card.
const END_CARD_DELAY := 4.5

var current_level_id: StringName = &""

var _end_card: CanvasLayer
var _end_card_open := false


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	Events.level_completed.connect(_on_level_completed)
	get_tree().scene_changed.connect(_on_scene_changed)
	_on_scene_changed.call_deferred()


func start_level(level_id: StringName = &"pond") -> void:
	var path: String = LEVEL_SCENES.get(level_id, "")
	if path == "":
		push_error("Game: unknown level %s" % level_id)
		return
	_close_end_card()
	get_tree().paused = false
	get_tree().change_scene_to_file(path)


func restart_level() -> void:
	_close_end_card()
	get_tree().paused = false
	if current_level_id != &"":
		get_tree().change_scene_to_file(LEVEL_SCENES[current_level_id])
	else:
		get_tree().reload_current_scene()


func reset_progress() -> void:
	TaskManager.reset_progress()
	if current_level_id != &"":
		restart_level()


func go_to_title() -> void:
	_close_end_card()
	get_tree().paused = false
	if ResourceLoader.exists(TITLE_SCENE):
		get_tree().change_scene_to_file(TITLE_SCENE)
	else:
		start_level(&"pond")


func is_end_card_open() -> bool:
	return _end_card_open


func _on_scene_changed() -> void:
	var scene := get_tree().current_scene
	current_level_id = &""
	if scene == null:
		return
	for id: StringName in LEVEL_SCENES:
		if scene.scene_file_path == LEVEL_SCENES[id]:
			current_level_id = id
			level_started.emit(id)
			return


func _on_level_completed(level_id: StringName) -> void:
	if level_id != current_level_id:
		return
	await get_tree().create_timer(END_CARD_DELAY).timeout
	if current_level_id == level_id:
		_show_end_card(level_id)


func _show_end_card(level_id: StringName) -> void:
	if _end_card_open:
		return
	_end_card_open = true
	_end_card = CanvasLayer.new()
	_end_card.name = "EndCard"
	_end_card.layer = 50
	add_child(_end_card)

	var dim := ColorRect.new()
	dim.color = Color(0.149, 0.133, 0.169, 0.0)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	dim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_end_card.add_child(dim)

	var box := VBoxContainer.new()
	box.set_anchors_preset(Control.PRESET_CENTER)
	box.grow_horizontal = Control.GROW_DIRECTION_BOTH
	box.grow_vertical = Control.GROW_DIRECTION_BOTH
	box.alignment = BoxContainer.ALIGNMENT_CENTER
	box.modulate.a = 0.0
	if ResourceLoader.exists(UI_THEME):
		box.theme = load(UI_THEME)
	_end_card.add_child(box)
	var next_name: String = NEXT_LEVEL_NAMES.get(level_id, "")
	box.add_child(_label("To be continued", 96, Color("#F4F7FB")))
	if next_name != "":
		box.add_child(_label(next_name, 64, Color("#FFD98A")))
	box.add_child(_label("Press grab to keep honking about", 32, Color("#C9D6EA")))

	var tw := create_tween().set_parallel()
	tw.tween_property(dim, "color:a", 0.72, 1.2)
	tw.tween_property(box, "modulate:a", 1.0, 1.2).set_delay(0.4)
	end_card_shown.emit()


func _label(text: String, size: int, colour: Color) -> Label:
	var l := Label.new()
	l.text = text
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", colour)
	l.add_theme_color_override("font_outline_color", Color("#26222B"))
	l.add_theme_constant_override("outline_size", maxi(4, size / 8))
	return l


func _unhandled_input(event: InputEvent) -> void:
	if not _end_card_open:
		return
	if event.is_action_pressed(&"grab") or event.is_action_pressed(&"ui_accept"):
		get_viewport().set_input_as_handled()
		_close_end_card()


func _close_end_card() -> void:
	if not _end_card_open:
		return
	_end_card_open = false
	if is_instance_valid(_end_card):
		_end_card.queue_free()
	_end_card = null
	end_card_closed.emit()
