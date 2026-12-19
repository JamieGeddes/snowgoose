class_name VillagerBrain
extends RefCounted
## Villager reaction state machine. Pure logic: the Villager node fills a VillagerSenses
## each physics tick, calls `update`, forwards events (honks, trips, bells) and acts on
## `state`. No nodes here so every transition can be unit-tested.
##
## Priority (highest first): FALLEN/GET_UP/STARTLED (timed, uninterruptible) > CHASE
## (goose seen carrying an owned item) > RETRIEVE (owned item seen lying away from home)
## > SEARCH (owned item noticed missing) > SHOO (goose in a protected zone) > RESPOND (bell)
## > NOTICE (suspicion built up) > ROUTINE.

signal state_changed(old_state: State, new_state: State)

enum State { ROUTINE, NOTICE, SHOO, SEARCH, CHASE, RETRIEVE, RETURN_ITEM, STARTLED, FALLEN, GET_UP, RESPOND }

## Names used in npc_state facts.
const STATE_NAMES := {
	State.ROUTINE: &"routine",
	State.NOTICE: &"noticing",
	State.SHOO: &"shooing",
	State.SEARCH: &"searching",
	State.CHASE: &"chasing",
	State.RETRIEVE: &"retrieving",
	State.RETURN_ITEM: &"returning",
	State.STARTLED: &"startled",
	State.FALLEN: &"fallen",
	State.GET_UP: &"getting_up",
	State.RESPOND: &"responding",
}

# Tunables (the Villager node copies its exports into these).
var suspicion_rise := 1.5        ## per second while the goose is in view
var suspicion_decay := 0.3       ## per second while it is not
var notice_threshold := 0.3
var startle_radius := 3.0
var can_fall := false
var fall_speed := 3.0            ## m/s; moving at least this fast when startled or tripping = fall
var startle_time := 1.0
var fall_time := 2.5
var get_up_time := 1.3
var search_time := 6.0
var chase_lose_time := 3.0       ## seconds without seeing the goose before giving up the chase
var chase_max_time := 20.0
## After a chase runs out of time, ignore the goose carrying that item for this long
## (an exhausted pursuer). 0 = chase again as soon as the goose is seen.
var chase_rest_time := 0.0
var shoo_calm_time := 1.0
var shoo_max_time := 10.0
var retrieve_max_time := 20.0
var respond_wait := 2.5
var notice_max_time := 3.0       ## how long a villager stops to stare at the goose
var notice_cooldown := 8.0       ## after staring, ignore a merely visible goose this long
var respond_max_time := 25.0
var give_up_memory := 30.0       ## after a fruitless search, ignore that missing item this long

var state: State = State.ROUTINE
var state_time := 0.0
var suspicion := 0.0
var target_item: StringName = &""
var respond_target: StringName = &""

var _clock := 0.0
var _unseen_time := 0.0
var _calm_time := 0.0
var _arrived_at := -1.0
var _returned := false
var _notice_blocked_until := 0.0
var _given_up: Dictionary = {}  # item_id -> clock time
var _chase_rest_until := 0.0


func state_name() -> StringName:
	return STATE_NAMES[state]


func is_busy() -> bool:
	return state != State.ROUTINE


func update(delta: float, s: VillagerSenses) -> void:
	_clock += delta
	state_time += delta
	_update_suspicion(delta, s)

	match state:
		State.STARTLED:
			if state_time >= startle_time:
				suspicion = 1.0
				_change_state(State.NOTICE)
			return
		State.FALLEN:
			if state_time >= fall_time:
				_change_state(State.GET_UP)
			return
		State.GET_UP:
			if state_time >= get_up_time:
				_change_state(State.ROUTINE)
			return

	if _interrupt(s):
		return

	match state:
		State.ROUTINE:
			if s.sees_goose and suspicion >= notice_threshold and _clock >= _notice_blocked_until:
				_change_state(State.NOTICE)
		State.NOTICE:
			if suspicion <= 0.0:
				_change_state(State.ROUTINE)
			elif state_time >= notice_max_time:
				_notice_blocked_until = _clock + notice_cooldown
				_change_state(State.ROUTINE)
		State.SHOO:
			if s.sees_goose and s.goose_in_protected_zone:
				_calm_time = 0.0
			else:
				_calm_time += delta
			if _calm_time >= shoo_calm_time or state_time >= shoo_max_time:
				_change_state(State.NOTICE)
		State.CHASE:
			_update_chase(delta, s)
		State.RETRIEVE:
			if s.holding == target_item and target_item != &"":
				_change_state(State.RETURN_ITEM)
			elif not s.target_available:
				_change_state(State.SEARCH)
			elif state_time >= retrieve_max_time:
				_give_up(target_item)
				_change_state(State.ROUTINE)
		State.RETURN_ITEM:
			if _returned:
				_returned = false
				_given_up.erase(target_item)
				target_item = &""
				_change_state(State.ROUTINE)
			elif s.holding == &"":
				_change_state(State.RETRIEVE)
		State.SEARCH:
			if state_time >= search_time:
				_give_up(target_item)
				_change_state(State.ROUTINE)
			elif s.missing_owned == &"" and s.visible_loose_owned == &"":
				# Nothing missing any more (or we were searching after losing the goose).
				if state_time >= search_time * 0.5:
					_change_state(State.ROUTINE)
		State.RESPOND:
			if s.arrived and _arrived_at < 0.0:
				_arrived_at = state_time
			if (_arrived_at >= 0.0 and state_time - _arrived_at >= respond_wait) or state_time >= respond_max_time:
				respond_target = &""
				_change_state(State.ROUTINE)


## Higher-priority reactions that can cut into the current state. Returns true if it switched.
func _interrupt(s: VillagerSenses) -> bool:
	var interruptible_by_item := state in [State.ROUTINE, State.NOTICE, State.SEARCH, State.SHOO, State.RESPOND]
	if state != State.CHASE and state != State.RETURN_ITEM and s.sees_goose and s.goose_holding_owned != &"" \
			and _clock >= _chase_rest_until:
		target_item = s.goose_holding_owned
		_change_state(State.CHASE)
		return true
	if interruptible_by_item and s.visible_loose_owned != &"":
		target_item = s.visible_loose_owned
		_given_up.erase(target_item)
		_change_state(State.RETRIEVE)
		return true
	var calm := state in [State.ROUTINE, State.NOTICE, State.RESPOND]
	if calm and s.missing_owned != &"" and not _has_given_up(s.missing_owned):
		target_item = s.missing_owned
		_change_state(State.SEARCH)
		return true
	if calm and s.sees_goose and s.goose_in_protected_zone:
		_change_state(State.SHOO)
		return true
	return false


func _update_chase(delta: float, s: VillagerSenses) -> void:
	if s.holding == target_item and target_item != &"":
		_change_state(State.RETURN_ITEM)
		return
	if s.sees_goose:
		_unseen_time = 0.0
		if s.goose_holding_owned != target_item:
			# The goose dropped it: go and pick it up.
			_change_state(State.RETRIEVE)
			return
	else:
		_unseen_time += delta
	if state_time >= chase_max_time:
		_chase_rest_until = _clock + chase_rest_time
		_change_state(State.SEARCH)
	elif _unseen_time >= chase_lose_time:
		_change_state(State.SEARCH)


func _update_suspicion(delta: float, s: VillagerSenses) -> void:
	if s.sees_goose:
		var rate := suspicion_rise * (2.0 if s.goose_distance < 4.0 else 1.0)
		suspicion = minf(1.0, suspicion + rate * delta)
	else:
		suspicion = maxf(0.0, suspicion - suspicion_decay * delta)


# --- Events from the node -----------------------------------------------------------------

## A honk was heard `distance` metres away while moving at `speed`.
## Returns the reaction: &"fallen", &"startled", &"heard" or &"" (ignored).
func on_honk(distance: float, speed: float) -> StringName:
	if state in [State.FALLEN, State.GET_UP]:
		return &""
	if distance <= startle_radius:
		if can_fall and speed >= fall_speed:
			_change_state(State.FALLEN)
			return &"fallen"
		if state == State.STARTLED:
			return &""
		_change_state(State.STARTLED)
		return &"startled"
	suspicion = maxf(suspicion, notice_threshold)
	if state == State.ROUTINE:
		_change_state(State.NOTICE)
	return &"heard"


## Walked into a loose item at `speed`. Returns true if the villager fell.
func on_trip(speed: float) -> bool:
	if not can_fall or speed < fall_speed or state in [State.FALLEN, State.GET_UP]:
		return false
	_change_state(State.FALLEN)
	return true


## An interactable this villager answers (service bell) was used.
func on_bell(target: StringName) -> bool:
	if not state in [State.ROUTINE, State.NOTICE]:
		return false
	respond_target = target
	_change_state(State.RESPOND)
	return true


## The node has put `target_item` back home.
func notify_item_returned() -> void:
	_returned = true


## Debug / tests.
func force_state(s: State) -> void:
	_change_state(s)


func _give_up(item: StringName) -> void:
	if item != &"":
		_given_up[item] = _clock
	target_item = &""


func _has_given_up(item: StringName) -> bool:
	return _given_up.has(item) and _clock - float(_given_up[item]) < give_up_memory


func _change_state(new_state: State) -> void:
	if new_state == state:
		return
	var old := state
	state = new_state
	state_time = 0.0
	_unseen_time = 0.0
	_calm_time = 0.0
	_arrived_at = -1.0
	state_changed.emit(old, new_state)
