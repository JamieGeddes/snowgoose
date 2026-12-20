class_name TutorialCoach
extends RefCounted
## Pure logic for the Frozen Pond's control tips: which tip shows, and when. No nodes, so it is
## unit-testable; `TutorialTips` (the view) feeds it time, control use and events.
##
## Rules, to teach without nagging:
## - One tip at a time, with a short gap between tips.
## - A tip goes as soon as the player uses that control, or after SHOW_SECONDS if ignored; either
##   way it is done and never shown again.
## - A control the player has already used is never taught.
## - Sequenced tips follow one another (each `delay` seconds after the one before is done).
##   Event tips (sneak when spotted, run when chased) show only while the moment is fresh, only
##   once `needs` is done (villagers can glance at the nest as the level opens), and step in front
##   of a sequenced tip, which comes back later.
##
## Use: `update(delta)` each frame (true when `current` changed), `used(id)` when the player uses
## a control (true when that newly marks it done), `trigger(event)` for &"spotted" / &"chased".

const SHOW_SECONDS := 9.0
const GAP_SECONDS := 1.5
## How long after its event an event tip is still worth showing.
const EVENT_SHELF_LIFE := 4.0

## id: the input action taught, also used for its glyph. after/delay: sequenced tips.
## event/needs: event tips, and the tip that must be done first.
const TIPS: Array[Dictionary] = [
	{id = &"move", text = "Waddle about", after = &"", delay = 1.5},
	{id = &"look", text = "Look around", after = &"move", delay = 1.5},
	{id = &"todo", text = "Check your to-do list", after = &"look", delay = 3.0},
	{id = &"honk", text = "Honk!", after = &"todo", delay = 5.0},
	{id = &"sneak", text = "Sneak to stay unnoticed", event = &"spotted", needs = &"move"},
	{id = &"run", text = "Run for it!", event = &"chased", needs = &"move"},
]

## Tip ids that are done: learned, or shown and dismissed.
var done: Dictionary = {}
## The tip on screen, or &"".
var current: StringName = &""

var _elapsed := 0.0
var _shown_for := 0.0
var _gap := 0.0
var _done_at: Dictionary = {}
var _events: Dictionary = {}


## `already_done`: tip ids done on an earlier visit.
func _init(already_done: Array = []) -> void:
	for id in already_done:
		done[StringName(id)] = true
		_done_at[StringName(id)] = 0.0


static func tip(id: StringName) -> Dictionary:
	for t in TIPS:
		if t.id == id:
			return t
	return {}


## True while a sequenced tip is still to come (the HUD's start-of-level controls bar steps aside).
func has_intro_left() -> bool:
	for t in TIPS:
		if t.has("after") and not done.has(t.id):
			return true
	return false


func has_tips_left() -> bool:
	for t in TIPS:
		if not done.has(t.id):
			return true
	return false


func used(id: StringName) -> bool:
	if done.has(id) or tip(id).is_empty():
		return false
	_finish(id)
	return true


func trigger(event: StringName) -> void:
	_events[event] = _elapsed


func update(delta: float) -> bool:
	_elapsed += delta
	var before := current
	if current != &"":
		_shown_for += delta
		if _shown_for >= SHOW_SECONDS:
			_finish(current)
		elif not tip(current).has("event"):
			# Something urgent happened: put the sequenced tip back and show that instead.
			var urgent := _due_event_tip()
			if urgent != &"":
				_show(urgent)
	else:
		_gap = maxf(0.0, _gap - delta)
		if _gap <= 0.0:
			var next := _due_event_tip()
			if next == &"":
				next = _due_sequenced_tip()
			if next != &"":
				_show(next)
	return current != before


func _show(id: StringName) -> void:
	current = id
	_shown_for = 0.0


func _finish(id: StringName) -> void:
	done[id] = true
	_done_at[id] = _elapsed
	if current == id:
		current = &""
		_gap = GAP_SECONDS


func _due_event_tip() -> StringName:
	for t in TIPS:
		if not t.has("event") or done.has(t.id) or not _events.has(t.event):
			continue
		if not done.has(t.needs):
			continue
		if _elapsed - float(_events[t.event]) <= EVENT_SHELF_LIFE:
			return t.id
	return &""


func _due_sequenced_tip() -> StringName:
	for t in TIPS:
		if not t.has("after") or done.has(t.id):
			continue
		var after: StringName = t.after
		var since := _elapsed
		if after != &"":
			if not done.has(after):
				continue
			since = _elapsed - float(_done_at[after])
		if since >= float(t.delay):
			return t.id
	return &""
