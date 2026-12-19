class_name Perception
extends Node3D
## Villager eyes and ears. Place at eye height as a child of the Villager (created
## automatically if missing). Vision: cone + range (shorter when the goose sneaks) +
## line-of-sight ray against world (1) and vision_blocker (6). Hearing: Events.honked.

signal honk_heard(position: Vector3, loudness: float)

const LOS_MASK := (1 << 0) | (1 << 5)

@export var fov_degrees := 110.0
@export var sight_range := 14.0
## Range multiplier while the goose sneaks.
@export var sneak_range_multiplier := 0.45
## Noticed regardless of facing within this radius (unless sneaking).
@export var peripheral_radius := 1.8
@export var hearing_range := 18.0


func _ready() -> void:
	Events.honked.connect(_on_honked)


func forward() -> Vector3:
	return -global_basis.z


## Can this villager see `goose` (a node with `is_sneaking`) right now?
func can_see_goose(goose: Node3D) -> bool:
	if goose == null:
		return false
	var sneaking := bool(goose.get(&"is_sneaking"))
	var target := goose.global_position + Vector3.UP * 0.45
	if not VisionMath.could_see(global_position, forward(), target, fov_degrees, sight_range,
			sneaking, sneak_range_multiplier, peripheral_radius):
		return false
	return has_line_of_sight(target)


## Can this villager see a point (an item) within normal sight range?
func can_see_point(point: Vector3, max_range := -1.0) -> bool:
	var r := sight_range if max_range < 0.0 else max_range
	if not VisionMath.could_see(global_position, forward(), point, fov_degrees, r, false, 1.0, peripheral_radius):
		return false
	return has_line_of_sight(point)


func has_line_of_sight(point: Vector3) -> bool:
	var world := get_world_3d()
	if world == null:
		return true
	var query := PhysicsRayQueryParameters3D.create(global_position, point, LOS_MASK)
	query.hit_from_inside = false
	var hit := world.direct_space_state.intersect_ray(query)
	return hit.is_empty()


func _on_honked(position: Vector3, loudness: float) -> void:
	if VisionMath.can_hear(global_position, position, loudness, hearing_range):
		honk_heard.emit(position, loudness)
