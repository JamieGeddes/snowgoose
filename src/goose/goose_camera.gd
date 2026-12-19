class_name GooseCamera
extends Node3D
## Third-person follow camera: right-stick orbit, smoothed follow, SpringArm3D collision,
## gentle auto-recentre behind the goose while moving, and a wider pull-back when running.
## Scene layout: GooseCamera (yaw) > Pivot (pitch) > SpringArm3D > Camera3D.

@export var target: Node3D
@export var height := 0.5
@export var distance := 2.3
@export var run_distance := 2.7
@export var sneak_distance := 1.9
@export var fov := 50.0
@export var run_fov := 54.0
@export var yaw_speed := 2.8
@export var pitch_speed := 1.8
@export var invert_y := false
@export var min_pitch_deg := -60.0
@export var max_pitch_deg := 12.0
@export var default_pitch_deg := -14.0
@export var follow_sharpness := 9.0
@export var recentre_delay := 1.0
@export var recentre_sharpness := 1.6

var _yaw := 0.0
var _pitch := 0.0
var _idle_look := 0.0
var _yaw_vel := 0.0
var _pitch_vel := 0.0

@onready var pivot: Node3D = $Pivot
@onready var spring: SpringArm3D = $Pivot/SpringArm3D
@onready var camera: Camera3D = $Pivot/SpringArm3D/Camera3D


func _ready() -> void:
	top_level = true
	if target == null:
		target = get_tree().get_first_node_in_group(&"goose") as Node3D
	_pitch = deg_to_rad(default_pitch_deg)
	if target:
		_yaw = target.global_rotation.y
		global_position = _anchor()
		if target is CollisionObject3D:
			spring.add_excluded_object((target as CollisionObject3D).get_rid())
	spring.spring_length = distance
	camera.fov = fov
	camera.current = true
	_apply()


func _process(delta: float) -> void:
	if target == null:
		return
	var look := Input.get_vector(&"look_left", &"look_right", &"look_up", &"look_down")
	# ease stick response so small deflections give fine aim
	var want_yaw_vel := -look.x * absf(look.x) * yaw_speed
	var want_pitch_vel := (look.y if invert_y else -look.y) * absf(look.y) * pitch_speed
	var k := 1.0 - exp(-14.0 * delta)
	_yaw_vel = lerpf(_yaw_vel, want_yaw_vel, k)
	_pitch_vel = lerpf(_pitch_vel, want_pitch_vel, k)
	_yaw += _yaw_vel * delta
	_pitch = clampf(_pitch + _pitch_vel * delta, deg_to_rad(min_pitch_deg), deg_to_rad(max_pitch_deg))

	_idle_look = 0.0 if look.length() > 0.1 else _idle_look + delta
	var flat_speed := 0.0
	if target is CharacterBody3D:
		var v := (target as CharacterBody3D).velocity
		flat_speed = Vector2(v.x, v.z).length()
	if _idle_look > recentre_delay and flat_speed > 0.4:
		var r := 1.0 - exp(-recentre_sharpness * clampf(flat_speed / 2.0, 0.3, 1.5) * delta)
		_yaw = lerp_angle(_yaw, target.global_rotation.y, r)
		_pitch = lerpf(_pitch, deg_to_rad(default_pitch_deg), r * 0.5)

	var running: bool = target.get(&"is_running") == true and flat_speed > 2.0
	var sneaking: bool = target.get(&"is_sneaking") == true
	var want_len := run_distance if running else (sneak_distance if sneaking else distance)
	spring.spring_length = lerpf(spring.spring_length, want_len, 1.0 - exp(-2.5 * delta))
	camera.fov = lerpf(camera.fov, run_fov if running else fov, 1.0 - exp(-2.5 * delta))

	var anchor := _anchor()
	global_position = global_position.lerp(anchor, 1.0 - exp(-follow_sharpness * delta))
	_apply()


func _anchor() -> Vector3:
	var h := height
	if target.get(&"is_sneaking") == true:
		h -= 0.15
	return target.get_global_transform_interpolated().origin + Vector3.UP * h


func _apply() -> void:
	rotation = Vector3(0.0, _yaw, 0.0)
	pivot.rotation = Vector3(_pitch, 0.0, 0.0)


## Snap behind the goose immediately (level start, respawn).
func snap_behind() -> void:
	if target == null:
		return
	_yaw = target.global_rotation.y
	_pitch = deg_to_rad(default_pitch_deg)
	global_position = _anchor()
	_apply()
