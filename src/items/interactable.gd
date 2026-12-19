class_name Interactable
extends Area3D
## Something the goose (or a villager) can use: bell, gate, sign, radio.
## `interact(by)` emits the fact interacted {target, by} plus any extra keys from subclasses.
## With `required_item_id`, the actor must be holding that item (keys for the gate).

signal used(by: StringName)

const LAYER_ZONE := 1 << 4

@export var target_id: StringName
@export var prompt := "Use"
## The actor must hold an item with this id to interact. Empty: no requirement.
@export var required_item_id: StringName
@export var cooldown := 0.4
@export var enabled := true

var _last_use_ms := -100000


func _ready() -> void:
	add_to_group(&"interactable")
	collision_layer = LAYER_ZONE
	collision_mask = 0
	monitoring = false
	monitorable = true


func can_interact(by: StringName) -> bool:
	if not enabled:
		return false
	if Time.get_ticks_msec() - _last_use_ms < int(cooldown * 1000.0):
		return false
	if required_item_id != &"" and _held_item_id(by) != required_item_id:
		return false
	return true


## Returns true if the interaction happened.
func interact(by: StringName) -> bool:
	if not can_interact(by):
		return false
	_last_use_ms = Time.get_ticks_msec()
	var data := {target = target_id, by = by}
	_apply(by, data)
	used.emit(by)
	Events.emit_fact(&"interacted", data)
	return true


## Override in subclasses: change state and add keys to the fact data.
func _apply(_by: StringName, _data: Dictionary) -> void:
	pass


func _held_item_id(by: StringName) -> StringName:
	var actor: Node = null
	if by == &"goose":
		actor = get_tree().get_first_node_in_group(&"goose")
	else:
		for v in get_tree().get_nodes_in_group(&"villager"):
			if StringName(str(v.get(&"npc_id"))) == by:
				actor = v
				break
	if actor == null:
		return &""
	var held: Variant = actor.get(&"held_item")
	if held is Item and is_instance_valid(held):
		return (held as Item).item_id
	return &""
