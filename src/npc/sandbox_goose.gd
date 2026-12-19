extends CharacterBody3D
## Stand-in goose for the NPC sandbox and scenario tests. Same contract as the real goose:
## group `goose`, `Beak` attachment, `is_sneaking`, `is_running`, `held_item`, emits
## Events.honked. Driven by the input actions, or by `scripted_move` from tests.

const GRAVITY := 9.8

@export var walk_speed := 2.2
@export var run_speed := 4.5
@export var sneak_speed := 1.0
@export var reach := 1.2

var is_sneaking := false
var is_running := false
var held_item: Item = null
## When non-zero, overrides input (world-space direction, length <= 1).
var scripted_move := Vector3.ZERO
var use_input := true

@onready var beak: Node3D = $Beak


func _ready() -> void:
	add_to_group(&"goose")
	collision_layer = 1 << 1
	collision_mask = 1 << 0


func _physics_process(delta: float) -> void:
	var dir := scripted_move
	if use_input and dir == Vector3.ZERO:
		var v := Input.get_vector(&"move_left", &"move_right", &"move_forward", &"move_back")
		dir = Vector3(v.x, 0.0, v.y)
		is_sneaking = Input.is_action_pressed(&"sneak")
		is_running = Input.is_action_pressed(&"run") and not is_sneaking
		if Input.is_action_just_pressed(&"grab"):
			grab_or_drop()
		if Input.is_action_just_pressed(&"honk"):
			honk()
	var speed := sneak_speed if is_sneaking else (run_speed if is_running else walk_speed)
	if held_item != null and held_item.is_heavy():
		speed *= 0.5
	velocity.x = dir.x * speed
	velocity.z = dir.z * speed
	if not is_on_floor():
		velocity.y -= GRAVITY * delta
	if dir.length_squared() > 0.01:
		rotation.y = atan2(-dir.x, -dir.z)
	move_and_slide()


func honk(loudness := 1.0) -> void:
	Events.honked.emit(global_position, loudness)


func grab_or_drop() -> void:
	if held_item != null:
		drop_item()
		return
	var target := _nearest_interactable()
	var item := nearest_item()
	if item != null:
		grab(item)
	elif target != null:
		target.interact(&"goose")


func grab(item: Item) -> void:
	if held_item != null:
		drop_item()
	item.pick_up(beak)
	held_item = item
	item.released.connect(_on_item_released.bind(item), CONNECT_ONE_SHOT)


func drop_item() -> void:
	if held_item == null:
		return
	var item := held_item
	held_item = null
	item.drop()


func nearest_item() -> Item:
	var best: Item = null
	var best_d := reach
	for n in get_tree().get_nodes_in_group(&"item"):
		var i := n as Item
		if i == null or i.is_consumed or i == held_item:
			continue
		var d := beak.global_position.distance_to(i.global_position)
		if i.is_worn():
			d = Vector2(beak.global_position.x - i.global_position.x, beak.global_position.z - i.global_position.z).length()
		if d < best_d:
			best_d = d
			best = i
	return best


func _nearest_interactable() -> Interactable:
	var best: Interactable = null
	var best_d := reach + 0.5
	for n in get_tree().get_nodes_in_group(&"interactable"):
		var i := n as Interactable
		var d := global_position.distance_to(i.global_position)
		if d < best_d:
			best_d = d
			best = i
	return best


func _on_item_released(_by: StringName, item: Item) -> void:
	if held_item == item:
		held_item = null
