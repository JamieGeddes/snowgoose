class_name Goose
extends CharacterBody3D
## The player goose: camera-relative analogue movement, sneak/run, honk, flap and grab/drop.
## Talks to other systems only through `Events` and the Item/Interactable method contracts.

const LOOPING: Array[StringName] = [&"idle", &"walk", &"run", &"sneak_idle", &"sneak_walk"]
const LOCO: Array[StringName] = [&"idle", &"walk", &"run", &"sneak_idle", &"sneak_walk"]
## Speed (m/s) at which each moving animation plays at 1x.
const ANIM_REF_SPEED := {&"walk": 1.3, &"run": 3.2, &"sneak_walk": 0.6}
## Bones each one-shot animation drives; everything else keeps walking underneath.
const UPPER_BONES: Array[StringName] = [&"neck_1", &"neck_2", &"neck_3", &"neck_4", &"neck_5", &"head",
	&"jaw", &"eye_L", &"eye_R", &"hat_pom", &"wing_L", &"wing_R", &"scarf_L", &"scarf_R", &"tail"]
const GRAB_EXTRA_BONES: Array[StringName] = [&"body"]
## Where the beak holds things, in the head bone's rest space (Godot axes, metres).
const BEAK_HOLD_POINT := Vector3(0.0, 0.615, -0.20)
## Seconds into the grab animations when the beak closes on the target.
const GRAB_CONTACT_TIME := 0.22
const GRAB_HIGH_CONTACT_TIME := 0.36
## Goose ink outline width at 1080p (the world's shared outline is 3 px).
const OUTLINE_PX := 4.5
## Visual layer the goose's own meshes use, so its contact shadow does not land on itself.
const GOOSE_VISUAL_LAYER := 1 << 1

@export_group("Movement")
@export var walk_speed := 1.7
@export var run_speed := 3.6
@export var sneak_speed := 0.8
@export var acceleration := 9.0
@export var deceleration := 12.0
@export var turn_speed := 11.0
@export var gravity := 14.0
@export var flap_hop := 1.9
@export var drag_speed_factor := 0.55
## Cap (kg) on the mass the goose can shove at full walking pace.
@export var push_strength := 0.6
@export var push_radius := 0.24

@export_group("Actions")
## Horizontal reach of the beak, measured from a point just in front of the chest.
@export var beak_reach := 0.6
## Highest an item can be (above the goose's feet) and still be snatched. A seated
## villager's cap (head_top about 1.31 m) is in reach; a standing adult's (1.60 m+) is not.
@export var max_reach_height := 1.38
## Targets higher than this (above the feet) use the hop-and-stretch grab_high animation.
@export var high_grab_height := 0.5
@export var interact_reach := 0.95
@export var look_radius := 2.6
@export var honk_cooldown := 0.35
@export var honk_loudness := 1.0

## Read by other systems (NPC perception, camera, UI).
var is_sneaking := false
var is_running := false
var held_item: Node3D = null
## Set false to freeze player input (cutscenes, menus, sandbox shots).
var input_enabled := true

var _anim_tree: AnimationTree
var _anim_player: AnimationPlayer
var _skeleton: Skeleton3D
var _head_bone := -1
var _beak_offset := Transform3D.IDENTITY
var _look: GooseLook
var _loco_state: StringName = &"idle"
var _honk_timer := 0.0
var _busy_timer := 0.0
var _target: Node3D = null
var _prompt_text := "-"
var _look_yaw := 0.0
var _look_pitch := 0.0
var _look_amount := 0.0
var _flapping := 0.0
var _action_timer := 0.0

@onready var model: Node3D = $Model
@onready var beak: Node3D = $Beak


func _ready() -> void:
	add_to_group(&"goose")
	Toon.apply(model)
	# White on white snow: a heavier outline and a soft contact shadow keep the goose readable.
	Toon.set_outline_width(model, OUTLINE_PX)
	_add_contact_shadow()
	_anim_player = model.find_child("AnimationPlayer", true, false) as AnimationPlayer
	_skeleton = model.find_child("Skeleton3D", true, false) as Skeleton3D
	if _anim_player:
		_setup_animation()
	if _skeleton:
		_head_bone = _skeleton.find_bone("head")
		var hold := Transform3D(Basis.IDENTITY, BEAK_HOLD_POINT)
		_beak_offset = _skeleton.get_bone_global_rest(_head_bone).affine_inverse() * hold
		_look = GooseLook.new()
		_look.name = "GooseLook"
		_skeleton.add_child(_look)
		_skeleton.skeleton_updated.connect(_update_beak)
	_set_prompt("")


func _physics_process(delta: float) -> void:
	_honk_timer = maxf(0.0, _honk_timer - delta)
	_busy_timer = maxf(0.0, _busy_timer - delta)
	_flapping = maxf(0.0, _flapping - delta)
	_action_timer = maxf(0.0, _action_timer - delta)

	var stick := Vector2.ZERO
	if input_enabled:
		stick = Input.get_vector(&"move_left", &"move_right", &"move_forward", &"move_back")
		is_sneaking = Input.get_action_strength(&"sneak") > 0.4
		is_running = not is_sneaking and Input.get_action_strength(&"run") > 0.4
	else:
		is_sneaking = false
		is_running = false

	_move(stick, delta)
	_update_target()
	_update_look(delta)
	_update_animation()

	if input_enabled:
		if Input.is_action_just_pressed(&"honk"):
			honk()
		if Input.is_action_just_pressed(&"flap"):
			flap()
		if Input.is_action_just_pressed(&"grab"):
			grab_or_drop()


func _add_contact_shadow() -> void:
	for n in model.find_children("*", "VisualInstance3D", true, false):
		(n as VisualInstance3D).layers = GOOSE_VISUAL_LAYER
	var grad := Gradient.new()
	grad.set_color(0, Color(Toon.INK, 0.5))
	grad.set_color(1, Color(Toon.INK, 0.0))
	var tex := GradientTexture2D.new()
	tex.gradient = grad
	tex.fill = GradientTexture2D.FILL_RADIAL
	tex.fill_from = Vector2(0.5, 0.5)
	tex.fill_to = Vector2(0.5, 0.0)
	tex.width = 64
	tex.height = 64
	var decal := Decal.new()
	decal.name = "ContactShadow"
	decal.texture_albedo = tex
	decal.size = Vector3(0.62, 0.7, 0.75)
	decal.position = Vector3(0.0, 0.1, -0.03)
	decal.cull_mask = 0xFFFFF & ~GOOSE_VISUAL_LAYER
	decal.upper_fade = 0.2
	decal.lower_fade = 0.3
	add_child(decal)


# --------------------------------------------------------------------------- movement

func _move(stick: Vector2, delta: float) -> void:
	var dir := _camera_relative(stick)
	var top_speed := walk_speed
	if is_sneaking:
		top_speed = sneak_speed
	elif is_running:
		top_speed = run_speed
	if held_item and float(held_item.get(&"weight") if &"weight" in held_item else 0.0) >= 1.0:
		top_speed *= drag_speed_factor

	var flat := Vector3(velocity.x, 0.0, velocity.z)
	var want := dir * top_speed
	var rate := acceleration if want.length() > flat.length() else deceleration
	flat = flat.move_toward(want, rate * delta)

	if dir.length_squared() > 0.0025:
		var target_yaw := atan2(-dir.x, -dir.z)
		rotation.y = rotate_toward(rotation.y, target_yaw, turn_speed * delta)
		# carry momentum round the turn instead of sliding sideways
		var fwd := -global_basis.z
		var along := flat.length() * clampf(fwd.dot(flat.normalized()) * 0.5 + 0.5, 0.35, 1.0) if flat.length() > 0.01 else 0.0
		flat = flat.lerp(fwd * along, clampf(6.0 * delta, 0.0, 1.0))

	var vy := velocity.y
	if is_on_floor():
		vy = minf(vy, 0.0)
	else:
		vy -= gravity * (0.45 if _flapping > 0.0 and vy < 0.0 else 1.0) * delta
	velocity = Vector3(flat.x, vy, flat.z)
	move_and_slide()

	_push_items(want, flat)


## Items are not solid to the goose (so it never climbs onto them); instead it
## shoves loose ones aside. Light things match its pace, heavy ones barely budge.
func _push_items(want: Vector3, flat: Vector3) -> void:
	if flat.length() < 0.05:
		return
	for node in get_tree().get_nodes_in_group(&"item"):
		var body := node as RigidBody3D
		if body == null or body == held_item or body.freeze:
			continue
		var to := body.global_position - global_position
		to.y = 0.0
		var d := to.length()
		if d > push_radius or d < 0.001 or body.global_position.y - global_position.y > 0.5:
			continue
		var push_dir := (to / d).lerp(flat.normalized(), 0.4).normalized()
		if push_dir.dot(flat) <= 0.0:
			continue
		var dv := maxf(0.0, want.length() * 0.9 - body.linear_velocity.dot(push_dir))
		body.apply_central_impulse(push_dir * dv * minf(body.mass, push_strength))


func _camera_relative(stick: Vector2) -> Vector3:
	var cam := get_viewport().get_camera_3d()
	var b := cam.global_basis if cam else global_basis
	var fwd := Vector3(-b.z.x, 0.0, -b.z.z).normalized()
	var right := Vector3(b.x.x, 0.0, b.x.z).normalized()
	var dir := right * stick.x - fwd * stick.y
	return dir.limit_length(1.0)


# --------------------------------------------------------------------------- actions

func honk() -> void:
	if _honk_timer > 0.0:
		return
	_honk_timer = honk_cooldown
	_fire(&"honk")
	Events.honked.emit(beak.global_position, honk_loudness)


func flap() -> void:
	_fire(&"flap")
	Events.emit_fact(&"goose_flapped", {})
	_flapping = 0.8
	if is_on_floor():
		velocity.y = flap_hop


func grab_or_drop() -> void:
	if _busy_timer > 0.0:
		return
	if held_item and _target and _target.has_method(&"interact"):
		# e.g. carrying the keys to the gate: use them rather than dropping them
		_fire(&"grab")
		_busy_timer = 0.45
		_target.interact(&"goose")
		return
	if held_item:
		var item := held_item
		held_item = null
		if item.has_method(&"drop"):
			item.drop()
		_update_target()
		return
	if _target == null:
		_fire(&"grab")  # a hopeful peck at nothing
		_busy_timer = 0.3
		return
	var target := _target
	var high := target.global_position.y - global_position.y > high_grab_height
	_fire(&"grab_high" if high else &"grab")
	_busy_timer = 0.8 if high else 0.45
	await get_tree().create_timer(GRAB_HIGH_CONTACT_TIME if high else GRAB_CONTACT_TIME).timeout
	if not is_instance_valid(target):
		return
	if target.is_in_group(&"item") and target.has_method(&"pick_up"):
		held_item = target
		# Pick up first: snatching a worn or held item emits `released` for its previous
		# holder, which must not be mistaken for the item leaving our own beak.
		target.pick_up(beak)
		# the item tells us if it leaves the beak for any other reason (snatched, consumed...)
		if target.has_signal(&"released"):
			target.connect(&"released", _on_held_released.bind(target), CONNECT_ONE_SHOT)
	elif target.has_method(&"interact"):
		target.interact(&"goose")
	_update_target()


func _on_held_released(_by: StringName, item: Node3D) -> void:
	if held_item == item:
		held_item = null


# --------------------------------------------------------------------------- targeting

func _reach_point() -> Vector3:
	return global_position - global_basis.z * 0.32 + Vector3.UP * 0.1


func _update_target() -> void:
	var best: Node3D = null
	var origin := _reach_point()
	if held_item:
		# only interactables that want the item we are carrying
		var held_id: Variant = held_item.get(&"item_id")
		for node in get_tree().get_nodes_in_group(&"interactable"):
			var it := node as Node3D
			if it == null or not it.is_visible_in_tree():
				continue
			if it.has_method(&"can_interact") and not it.call(&"can_interact", &"goose"):
				continue
			var need: Variant = it.get(&"required_item_id")
			if need == null or StringName(str(need)) == &"" or need != held_id:
				continue
			if origin.distance_to(it.global_position) < interact_reach:
				best = it
	else:
		var best_d := INF
		for node in get_tree().get_nodes_in_group(&"item"):
			var item := node as Node3D
			if item == null or not item.is_visible_in_tree() or item.get(&"is_consumed") == true:
				continue
			var rise := item.global_position.y - global_position.y
			if rise > max_reach_height or rise < -0.4:
				continue
			var d := _flat_distance(origin, item.global_position)
			if d < beak_reach and d < best_d:
				best_d = d
				best = item
		for node in get_tree().get_nodes_in_group(&"interactable"):
			var it := node as Node3D
			if it == null or not it.is_visible_in_tree():
				continue
			if it.has_method(&"can_interact") and not it.call(&"can_interact", &"goose"):
				continue
			var need: Variant = it.get(&"required_item_id")
			if need != null and StringName(str(need)) != &"":
				continue  # needs something in the beak first
			var d := origin.distance_to(it.global_position) + 0.05  # items win ties
			if d < interact_reach and d < best_d:
				best_d = d
				best = it
	_target = best
	var text := ""
	if held_item and best == null:
		text = "Drop"
	elif best and best.is_in_group(&"item"):
		text = "Grab"
	elif best:
		var p: Variant = best.get(&"prompt") if &"prompt" in best else null
		text = str(p) if p != null and str(p) != "" else "Use"
	_set_prompt(text)


func _flat_distance(a: Vector3, b: Vector3) -> float:
	return Vector2(a.x - b.x, a.z - b.z).length()


func _set_prompt(text: String) -> void:
	if text == _prompt_text:
		return
	_prompt_text = text
	Events.prompt_changed.emit(&"grab", text)


func _interest_point() -> Variant:
	if _target:
		return _target.global_position
	var best: Variant = null
	var best_d := look_radius
	var fwd := -global_basis.z
	for group in [&"item", &"interactable", &"villager"]:
		for node in get_tree().get_nodes_in_group(group):
			var n := node as Node3D
			if n == null or n == held_item:
				continue
			var to := n.global_position - global_position
			to.y = 0.0
			var d := to.length()
			if d < best_d and d > 0.05 and fwd.dot(to / d) > -0.2:
				best_d = d
				best = n.global_position
	return best


func _update_look(delta: float) -> void:
	if _look == null:
		return
	var want_yaw := 0.0
	var want_pitch := 0.0
	var want_amount := 0.0
	var point: Variant = _interest_point()
	# let honks, flaps and pecks play out without the look-at fighting them
	if point != null and held_item == null and _action_timer <= 0.0:
		var local: Vector3 = global_transform.affine_inverse() * (point as Vector3)
		var head_local := Vector3(0.0, 0.62, -0.08)
		var to := local - head_local
		want_yaw = clampf(atan2(-to.x, -to.z), -1.3, 1.3)
		want_pitch = clampf(atan2(to.y, Vector2(to.x, to.z).length()), -0.6, 0.35)
		want_amount = 1.0
	var k := 1.0 - exp(-6.0 * delta)
	_look_yaw = lerpf(_look_yaw, want_yaw, k)
	_look_pitch = lerpf(_look_pitch, want_pitch, k)
	_look_amount = lerpf(_look_amount, want_amount, 1.0 - exp(-(12.0 if _action_timer > 0.0 else 3.0) * delta))
	_look.yaw = _look_yaw
	_look.pitch = _look_pitch
	_look.amount = _look_amount


func _update_beak() -> void:
	if _head_bone < 0 or not is_inside_tree():
		return  # the skeleton can still update while the level is being freed
	beak.global_transform = _skeleton.global_transform * _skeleton.get_bone_global_pose(_head_bone) * _beak_offset


# --------------------------------------------------------------------------- animation

func _setup_animation() -> void:
	for lib_name in _anim_player.get_animation_library_list():
		var lib := _anim_player.get_animation_library(lib_name)
		for anim_name in lib.get_animation_list():
			if anim_name in LOOPING:
				lib.get_animation(anim_name).loop_mode = Animation.LOOP_LINEAR

	var bt := AnimationNodeBlendTree.new()
	var loco := AnimationNodeTransition.new()
	loco.xfade_time = 0.22
	for i in LOCO.size():
		loco.add_input(LOCO[i])
		var a := AnimationNodeAnimation.new()
		a.animation = LOCO[i]
		bt.add_node(LOCO[i], a)
	bt.add_node(&"loco", loco)
	for i in LOCO.size():
		bt.connect_node(&"loco", i, LOCO[i])
	bt.add_node(&"speed", AnimationNodeTimeScale.new())
	bt.connect_node(&"speed", 0, &"loco")

	var prev: StringName = &"speed"
	for shot in [&"honk", &"flap", &"grab", &"grab_high"]:
		var a := AnimationNodeAnimation.new()
		a.animation = shot
		bt.add_node(StringName("%s_anim" % shot), a)
		var os := AnimationNodeOneShot.new()
		os.fadein_time = 0.08
		os.fadeout_time = 0.18
		# grab_high is a whole-body hop, the rest only drive the upper body
		os.filter_enabled = shot != &"grab_high"
		var bones := UPPER_BONES.duplicate()
		if shot == &"grab":
			bones.append_array(GRAB_EXTRA_BONES)
		var anim := _anim_player.get_animation(shot)
		for t in anim.get_track_count():
			var path := anim.track_get_path(t)
			if path.get_subname_count() > 0 and StringName(path.get_subname(0)) in bones:
				os.set_filter_path(path, true)
		var node_name := StringName("%s_shot" % shot)
		bt.add_node(node_name, os)
		bt.connect_node(node_name, 0, prev)
		bt.connect_node(node_name, 1, StringName("%s_anim" % shot))
		prev = node_name
	bt.connect_node(&"output", 0, prev)

	_anim_tree = AnimationTree.new()
	_anim_tree.name = "AnimationTree"
	_anim_tree.tree_root = bt
	_anim_player.get_parent().add_child(_anim_tree)
	_anim_tree.anim_player = _anim_tree.get_path_to(_anim_player)
	_anim_tree.active = true


func _update_animation() -> void:
	if _anim_tree == null:
		return
	var speed := Vector2(velocity.x, velocity.z).length()
	var moving := speed > 0.12
	var state: StringName = &"idle"
	if is_sneaking:
		state = &"sneak_walk" if moving else &"sneak_idle"
	elif moving:
		state = &"run" if is_running and speed > walk_speed * 1.05 else &"walk"
	if state != _loco_state:
		_loco_state = state
		_anim_tree.set(&"parameters/loco/transition_request", String(state))
	var scale := 1.0
	if ANIM_REF_SPEED.has(state):
		scale = clampf(speed / float(ANIM_REF_SPEED[state]), 0.55, 1.6)
	_anim_tree.set(&"parameters/speed/scale", scale)


func _fire(shot: StringName) -> void:
	if _anim_player and _anim_player.has_animation(shot):
		_action_timer = _anim_player.get_animation(shot).length
	if _anim_tree:
		_anim_tree.set(StringName("parameters/%s_shot/request" % shot), AnimationNodeOneShot.ONE_SHOT_REQUEST_FIRE)


## Dev/sandbox helper: stop the tree and hold one animation at a fixed time.
func debug_pose(anim_name: StringName, time: float) -> void:
	input_enabled = false
	if _anim_tree:
		_anim_tree.active = false
	_anim_player.play(anim_name)
	_anim_player.seek(time, true)
	_anim_player.pause()


## Name of the current locomotion animation (for tests and debug overlays).
func get_locomotion_state() -> StringName:
	return _loco_state
