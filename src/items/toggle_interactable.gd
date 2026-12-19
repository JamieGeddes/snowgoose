class_name ToggleInteractable
extends Interactable
## Cycles through `states` on each use (sign OPEN/CLOSED, radio stations) and adds
## `state` to the interacted fact. Art hooks up to `state_changed`.

signal state_changed(state: StringName)

@export var states: PackedStringArray = ["on", "off"]
@export var state_index := 0


func get_state() -> StringName:
	if states.is_empty():
		return &""
	return StringName(states[posmod(state_index, states.size())])


## Sets a state without emitting a fact (level setup, villager quietly fixing it).
func set_state(state: StringName) -> void:
	var i := states.find(str(state))
	if i >= 0 and i != state_index:
		state_index = i
		state_changed.emit(get_state())


func _apply(_by: StringName, data: Dictionary) -> void:
	if not states.is_empty():
		state_index = posmod(state_index + 1, states.size())
		state_changed.emit(get_state())
	data["state"] = get_state()
