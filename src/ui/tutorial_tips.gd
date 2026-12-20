class_name TutorialTips
extends CenterContainer
## The Frozen Pond's control tips: one small pill at the bottom of the screen, "[glyph] Look around".
## Which tip shows and when is decided by TutorialCoach; this node feeds it time, control use
## (read from the input actions and Events) and moments (spotted, chased), and draws the result.
## Tips done are saved through the Settings autoload, so a replay does not teach them again.
## Pauses with the tree. The HUD adds it on the pond only, when Settings.tips is on.

const PAPER := Color("FBF3DC")
const INK := Color("26222B")
## Seconds of use that count as having tried a held control (moving, looking, sneaking, running).
const HOLD_TO_LEARN := 0.5

var coach: TutorialCoach
## While true (the HUD's controls bar is up) no tip shows and the coach's clock stands still,
## but using a control still counts, so it is not taught afterwards.
var waiting := false
var _pill: PanelContainer
var _icon: GlyphIcon
var _label: Label
var _tween: Tween
var _joy := ""
var _held: Dictionary = {}
var _saved: Dictionary = {}


func _init(already_done: Array = []) -> void:
	coach = TutorialCoach.new(already_done)
	for id in coach.done:
		_saved[id] = true
	name = "TutorialTips"
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	anchor_left = 0.0
	anchor_right = 1.0
	anchor_top = 1.0
	anchor_bottom = 1.0
	offset_top = -110.0
	offset_bottom = -10.0
	_pill = PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(INK, 0.78)
	sb.set_corner_radius_all(44)
	sb.content_margin_left = 18
	sb.content_margin_right = 36
	sb.content_margin_top = 10
	sb.content_margin_bottom = 10
	_pill.add_theme_stylebox_override("panel", sb)
	_pill.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_pill.visible = false
	add_child(_pill)
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 18)
	_pill.add_child(h)
	_icon = GlyphIcon.new()
	_icon.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	h.add_child(_icon)
	_label = Label.new()
	_label.add_theme_font_size_override("font_size", 40)
	_label.add_theme_color_override("font_color", Color.WHITE)
	h.add_child(_label)


func _ready() -> void:
	Events.honked.connect(func(_p: Vector3, _l: float) -> void: _used(&"honk"))
	Events.goose_spotted.connect(func(_npc: StringName) -> void: coach.trigger(&"spotted"))
	Events.fact.connect(_on_fact)


## "" for keyboard, else the pad's name (as Glyphs.glyph_for takes it).
func set_joy_name(joy: String) -> void:
	_joy = joy
	if coach.current != &"":
		_icon.set_glyph(Glyphs.glyph_for(coach.current, _joy), 52.0)


func _on_fact(fact_name: StringName, data: Dictionary) -> void:
	if fact_name == &"npc_state" and StringName(str(data.get("state", ""))) == &"chasing":
		coach.trigger(&"chased")


func _input(event: InputEvent) -> void:
	if event.is_action_pressed(&"todo") and not event.is_echo():
		_used(&"todo")


## Longest frame the coach is told about: a load or shader-compile hitch must not run a tip's
## time out before anyone could read it.
const MAX_STEP := 0.1


func _process(raw_delta: float) -> void:
	var delta := minf(raw_delta, MAX_STEP)
	_track(&"move", Input.get_vector(&"move_left", &"move_right", &"move_forward", &"move_back").length() > 0.3, delta)
	_track(&"look", Input.get_vector(&"look_left", &"look_right", &"look_up", &"look_down").length() > 0.3, delta)
	_track(&"sneak", Input.is_action_pressed(&"sneak"), delta)
	_track(&"run", Input.is_action_pressed(&"run"), delta)
	if not waiting and coach.update(delta):
		_show(coach.current)
	_save_new()


func _track(id: StringName, active: bool, delta: float) -> void:
	if coach.done.has(id):
		return
	var t: float = (float(_held.get(id, 0.0)) + delta) if active else 0.0
	_held[id] = t
	if t >= HOLD_TO_LEARN:
		_used(id)


func _used(id: StringName) -> void:
	var was_current := coach.current == id
	if coach.used(id) and was_current:
		_show(&"")


## Tips finished (used, or shown and ignored) are saved so a replay does not repeat them.
func _save_new() -> void:
	var s := get_node_or_null("/root/Settings")
	for id: StringName in coach.done:
		if _saved.has(id):
			continue
		_saved[id] = true
		if s != null and s.has_method(&"mark_tip_done"):
			s.call(&"mark_tip_done", id)


func _show(id: StringName) -> void:
	if _tween:
		_tween.kill()
	_tween = create_tween()
	if id == &"":
		_tween.tween_property(_pill, "modulate:a", 0.0, 0.3)
		_tween.tween_callback(func() -> void: _pill.visible = false)
		return
	_icon.set_glyph(Glyphs.glyph_for(id, _joy), 52.0)
	_label.text = String(TutorialCoach.tip(id).text)
	_pill.visible = true
	_pill.modulate.a = 0.0
	_pill.pivot_offset = _pill.size * 0.5
	_pill.scale = Vector2(0.9, 0.9)
	_tween.set_parallel(true)
	_tween.tween_property(_pill, "modulate:a", 1.0, 0.25)
	_tween.tween_property(_pill, "scale", Vector2.ONE, 0.3) \
			.set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
