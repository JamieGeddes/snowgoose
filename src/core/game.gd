extends Node
## Level flow. Autoload name: `Game`.
##
## API for UI (title, pause menu):
##   Game.play()                             title "Play": the furthest unlocked level with a scene
##   Game.start_level(level_id := &"pond", entry := &"start") -> bool   load a level scene
##   Game.travel_to(level_id, entry) -> bool fade out and load a level with the goose at `entry`;
##                                           only from inside a level, false if it has no scene
##   Game.restart_level()                    reload the current level (same entry); progress is kept
##   Game.reset_progress()                   wipe saved progress and restart the current level
##                                           (or just wipe it when called from the title)
##   Game.go_to_title()                      back to res://src/ui/title.tscn (falls back to play())
##   Game.go_to_level_select()               back to the title with its level select already open
##   Game.take_level_select_request() -> bool  title asks once on _ready whether to open the select
##   Game.level_select_entries() -> Array[Dictionary]  {id, name, playable, complete} per level
##   Game.resume_level() -> StringName       the level play() would start (the select's default)
##   Game.has_level_scene(id), next_level(id), previous_level(id), level_name(id)
##   Game.current_level_id: StringName       &"" when not in a level
##   Game.arrival_entry: StringName          entry the current level placed the goose at
##   signal level_started(level_id)
##   signal end_card_shown / end_card_closed
## Any level with a scene can be started from the title's level select, in any order; the
## in-world exit gates still open only when a level is completed.
## Levels ask to travel through Events.travel_requested (LevelBase.add_exit). Level order and
## scene paths live in LevelFlow (src/core/level_flow.gd).
## On Events.level_completed Game plays a short celebration, the level opens its gate, then
## Game shows an end card (dismiss with grab/accept to keep playing): "To be continued" when the
## next level has no scene yet, otherwise a pointer to the open gate.

signal level_started(level_id: StringName)
signal end_card_shown
signal end_card_closed

const TITLE_SCENE := "res://src/ui/title.tscn"
const UI_THEME := "res://src/ui/theme.tres"
## Seconds between the final task completing and the end card.
const END_CARD_DELAY := 4.5
## Seconds of the fade out before a level change (the level fades back in itself).
const TRAVEL_FADE := 0.4
const FADE_COLOUR := Color("#BFE3F5")

var flow := LevelFlow.new()
var current_level_id: StringName = &""
var arrival_entry: StringName = &"start"

var _end_card: CanvasLayer
var _end_card_open := false
var _fade: CanvasLayer
var _travelling := false
var _open_level_select := false


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	Events.level_completed.connect(_on_level_completed)
	Events.travel_requested.connect(func(id: StringName, entry: StringName) -> void: travel_to(id, entry))
	get_tree().scene_changed.connect(_on_scene_changed)
	_on_scene_changed.call_deferred()


func play() -> void:
	var id := resume_level()
	if id != &"":
		start_level(id)


func resume_level() -> StringName:
	return flow.resume_level(TaskManager.current_level(), TaskManager.tracker.unlocked_levels())


func level_select_entries() -> Array[Dictionary]:
	return flow.select_entries(TaskManager.is_level_complete)


func has_level_scene(level_id: StringName) -> bool:
	return flow.has_scene(level_id)


func next_level(level_id: StringName) -> StringName:
	return flow.next_level(level_id)


func previous_level(level_id: StringName) -> StringName:
	return flow.previous_level(level_id)


func level_name(level_id: StringName) -> String:
	return LevelFlow.level_name(level_id)


func start_level(level_id: StringName = &"pond", entry: StringName = &"start") -> bool:
	var path := flow.scene_path(level_id)
	if path == "":
		push_warning("Game: level %s has no scene" % level_id)
		return false
	_close_end_card()
	get_tree().paused = false
	arrival_entry = entry
	get_tree().change_scene_to_file(path)
	return true


## Fades out and loads `level_id` with the goose at `entry`. Ignored (false) when not inside a
## level, while already travelling, or when that level has no scene yet.
func travel_to(level_id: StringName, entry: StringName = &"start") -> bool:
	if _travelling or current_level_id == &"" or not flow.has_scene(level_id):
		return false
	_travelling = true
	_close_end_card()
	_fade = CanvasLayer.new()
	_fade.name = "TravelFade"
	_fade.layer = 100
	var rect := ColorRect.new()
	rect.color = Color(FADE_COLOUR, 0.0)
	rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	_fade.add_child(rect)
	add_child(_fade)
	var tw := create_tween()
	tw.tween_property(rect, "color:a", 1.0, TRAVEL_FADE)
	tw.tween_callback(func() -> void:
		if not start_level(level_id, entry):
			_end_travel())
	return true


func restart_level() -> void:
	_close_end_card()
	get_tree().paused = false
	var path := flow.scene_path(current_level_id)
	if path != "":
		get_tree().change_scene_to_file(path)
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
		_open_level_select = false
		play()


func go_to_level_select() -> void:
	_open_level_select = true
	go_to_title()


## True once after go_to_level_select(), so the title opens on its level select.
func take_level_select_request() -> bool:
	var want := _open_level_select
	_open_level_select = false
	return want


func is_end_card_open() -> bool:
	return _end_card_open


func _on_scene_changed() -> void:
	_end_travel()
	var scene := get_tree().current_scene
	current_level_id = &""
	if scene == null:
		return
	var id := flow.level_for_scene(scene.scene_file_path)
	if id != &"":
		current_level_id = id
		level_started.emit(id)


func _end_travel() -> void:
	_travelling = false
	if is_instance_valid(_fade):
		_fade.queue_free()
	_fade = null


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
	var next := flow.next_level(level_id)
	var next_name := LevelFlow.level_name(next) if next != &"" else ""
	if flow.has_scene(next):
		box.add_child(_label("The gate is open", 96, Color("#F4F7FB")))
		box.add_child(_label("Through it to the %s" % next_name, 64, Color("#FFD98A")))
	else:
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
