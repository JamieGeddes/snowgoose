class_name Zone
extends Area3D
## Trigger volume. Emits goose_in_zone {zone}, npc_in_zone {npc, zone} on entry, and
## item_in_zone {item, zone} once a loose item has settled inside. When a reported item is
## picked up or leaves, emits item_left_zone {item, zone} (used by multi-part tasks).
## With `consumes_items`, settled items vanish (the fishing hole).

signal goose_entered
signal goose_exited
signal item_settled(item: Item)

const LAYER_ZONE := 1 << 4
const MASK := (1 << 1) | (1 << 2) | (1 << 3)  # goose, npc, item

@export var zone_id: StringName
@export var consumes_items := false

var _goose_inside := false
var _items: Array[Item] = []
var _reported: Dictionary = {}  # Item -> true
var _npcs: Array[Node3D] = []


func _ready() -> void:
	add_to_group(&"zone")
	collision_layer = LAYER_ZONE
	collision_mask = MASK
	monitoring = true
	body_entered.connect(_on_body_entered)
	body_exited.connect(_on_body_exited)


func contains_goose() -> bool:
	return _goose_inside


func items_inside() -> Array[Item]:
	return _items.filter(func(i: Item) -> bool: return is_instance_valid(i))


func has_item(item_id: StringName) -> bool:
	for i in items_inside():
		if i.item_id == item_id and not i.is_held():
			return true
	return false


func npcs_inside() -> Array[Node3D]:
	return _npcs.filter(func(n: Node3D) -> bool: return is_instance_valid(n))


func _physics_process(_delta: float) -> void:
	for item in _items.duplicate():
		if not is_instance_valid(item):
			_items.erase(item)
			_reported.erase(item)
			continue
		var reported := _reported.has(item)
		if item.is_held() or item.is_worn():
			if reported:
				_left(item)
			continue  # keep watching until it is put down somewhere
		if not item.is_inside_tree() or not overlaps_body(item):
			if item.is_inside_tree():
				if reported and not item.is_consumed:
					_left(item)
				_items.erase(item)
			continue
		if not reported and item.is_settled():
			_reported[item] = true
			item_settled.emit(item)
			Events.emit_fact(&"item_in_zone", {item = item.item_id, zone = zone_id})
			if consumes_items:
				item.consume()
				Events.emit_fact(&"item_consumed", {item = item.item_id, zone = zone_id})
				_items.erase(item)


func _on_body_entered(body: Node3D) -> void:
	if body.is_in_group(&"goose"):
		_goose_inside = true
		goose_entered.emit()
		Events.emit_fact(&"goose_in_zone", {zone = zone_id})
	elif body.is_in_group(&"villager"):
		if not body in _npcs:
			_npcs.append(body)
		Events.emit_fact(&"npc_in_zone", {npc = StringName(str(body.get(&"npc_id"))), zone = zone_id})
	elif body is Item:
		if not body in _items:
			_items.append(body)


func _on_body_exited(body: Node3D) -> void:
	if body.is_in_group(&"goose"):
		_goose_inside = false
		goose_exited.emit()
	elif body.is_in_group(&"villager"):
		_npcs.erase(body)
	# Items are handled in _physics_process (bodies also "exit" while being reparented).


func _left(item: Item) -> void:
	_reported.erase(item)
	Events.emit_fact(&"item_left_zone", {item = item.item_id, zone = zone_id})
