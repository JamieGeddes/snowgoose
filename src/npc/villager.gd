class_name Villager
extends CharacterBody3D
## A townsperson. Walks a data-driven routine (Array[RoutineStep]) and reacts to the goose
## via VillagerBrain. This node only senses and acts; decisions live in VillagerBrain.
##
## Optional children (created if missing): `Model` (instanced .glb with an AnimationPlayer;
## a capsule placeholder is used without it), `Perception`, `NavigationAgent3D`, `Hand` and
## `Head` attachment points (searched for anywhere below the villager first, so a model's
## BoneAttachment3D named Hand/Head is used automatically), `CollisionShape3D`.
##
## Emits facts: npc_state {npc, state} on every state change, honk_heard {npc}.
## Emits Events.goose_spotted / goose_lost.

signal state_changed(state: StringName)

const LAYER_NPC := 1 << 2
const MASK_WORLD := 1 << 0
const GRAVITY := 9.8

@export var npc_id: StringName
@export var routine: Array[RoutineStep] = []
@export var routine_loops := true
## Zone ids this villager shoos the goose out of.
@export var protected_zones: Array[StringName] = []
## Interactable target_ids that summon this villager (the service bell).
@export var responds_to: Array[StringName] = []
@export var walk_speed := 1.6
@export var run_speed := 3.6
## Speed while carrying an item home.
@export var carry_speed := 0.8
@export var turn_speed := 8.0
## Skater: falls when startled while moving at fall_speed or when skating into a loose item.
@export var can_fall := false
@export var fall_speed := 3.0
@export var startle_radius := 3.0
## Owned items away from home are noticed when the villager is within this distance of home.
@export var notice_missing_radius := 7.0
@export var catch_distance := 1.3
## After only stopping to look at the goose (noticing), carry on with the routine step instead
## of starting it again. Off by default (Level 1's villagers restart the step); without it a
## goose standing in view can stall long steps for ever.
@export var keep_step_after_notice := false
## Replaces walk/run while moving (the skater uses `skate`). Empty: walk/run by speed.
@export var move_animation: StringName = &""
@export var placeholder_colour := Color("#7A4B7A")
@export var show_debug_label := false

var brain := VillagerBrain.new()
var runner: RoutineRunner
var held_item: Item = null
var model: Node3D
var anim: AnimationPlayer
var perception: Perception
var nav: NavigationAgent3D

var _hand: Node3D
var _head: Node3D
var _goose: Node3D
var _owned: Array[Item] = []
var _sees_goose := false
var _last_goose_pos := Vector3.ZERO
var _arrived := false
var _used_step := false
var _current_anim: StringName = &""
var _nav_target := Vector3.INF
var _label: Label3D


func _ready() -> void:
	add_to_group(&"villager")
	collision_layer = LAYER_NPC
	collision_mask = MASK_WORLD
	_ensure_collision()
	_setup_model()
	_setup_children()
	brain.can_fall = can_fall
	brain.fall_speed = fall_speed
	brain.startle_radius = startle_radius
	brain.state_changed.connect(_on_brain_state_changed)
	runner = RoutineRunner.new(routine, routine_loops)
	perception.honk_heard.connect(_on_honk_heard)
	Events.fact.connect(_on_fact)
	_collect_owned.call_deferred()
	_play(&"idle")


# --- Public API ------------------------------------------------------------------------

func get_hand_attach() -> Node3D:
	return _hand


func get_head_attach() -> Node3D:
	return _head


func state_name() -> StringName:
	return brain.state_name()


func sees_goose() -> bool:
	return _sees_goose


func owned_items() -> Array[Item]:
	return _owned.filter(func(i: Item) -> bool: return is_instance_valid(i))


# --- Main loop ---------------------------------------------------------------------------

func _physics_process(delta: float) -> void:
	if _goose == null or not is_instance_valid(_goose):
		_goose = get_tree().get_first_node_in_group(&"goose") as Node3D
	var s := _sense()
	if s.sees_goose != _sees_goose:
		_sees_goose = s.sees_goose
		if _sees_goose:
			Events.goose_spotted.emit(npc_id)
		else:
			Events.goose_lost.emit(npc_id)
	brain.update(delta, s)
	_act(delta)
	if not is_on_floor():
		velocity.y -= GRAVITY * delta
	else:
		velocity.y = minf(velocity.y, 0.0)
	move_and_slide()
	if _label:
		_label.text = "%s\n%s  sus %.2f" % [npc_id, brain.state_name(), brain.suspicion]


func _sense() -> VillagerSenses:
	var s := VillagerSenses.new()
	if _goose != null:
		s.sees_goose = perception.can_see_goose(_goose)
		s.goose_distance = global_position.distance_to(_goose.global_position)
		if s.sees_goose:
			_last_goose_pos = _goose.global_position
			var held: Variant = _goose.get(&"held_item")
			if held is Item and is_instance_valid(held) and (held as Item).owner_npc == npc_id:
				s.goose_holding_owned = (held as Item).item_id
		s.goose_in_protected_zone = _goose_in_protected_zone()
	var best_loose := INF
	for item in owned_items():
		if item == held_item or item.is_at_home():
			continue
		if item.is_consumed:
			if _can_see_home_of(item):
				s.missing_owned = item.item_id
			continue
		var loose := not item.is_held() and not item.is_worn()
		if loose:
			var d := global_position.distance_to(item.global_position)
			if d < best_loose and perception.can_see_point(item.global_position + Vector3.UP * 0.1):
				best_loose = d
				s.visible_loose_owned = item.item_id
		# Something worn is missed at once; anything else only once its empty spot is seen.
		var my_worn := item.worn_by_npc == npc_id
		if my_worn or _can_see_home_of(item):
			s.missing_owned = item.item_id
	if held_item != null and is_instance_valid(held_item):
		s.holding = held_item.item_id
	s.arrived = _arrived
	s.speed = Vector2(velocity.x, velocity.z).length()
	if brain.target_item != &"":
		var t := _owned_item(brain.target_item)
		s.target_available = t != null and not t.is_consumed and (t == held_item or (not t.is_held() and not t.is_worn()) or (t.is_held() and t.holder_id == &"goose" and s.sees_goose))
	return s


func _act(delta: float) -> void:
	_arrived = false
	match brain.state:
		VillagerBrain.State.ROUTINE:
			_do_routine(delta)
		VillagerBrain.State.NOTICE:
			_stop()
			_face(_last_goose_pos, delta)
			_play(&"idle" if _sees_goose else &"look_around")
		VillagerBrain.State.SHOO:
			if _goose != null and _move_to(_goose.global_position, walk_speed * 1.4, 1.6, delta):
				_face(_goose.global_position, delta)
				_play(&"shoo")
		VillagerBrain.State.CHASE:
			_do_chase(delta)
		VillagerBrain.State.RETRIEVE:
			_do_retrieve(delta)
		VillagerBrain.State.RETURN_ITEM:
			_do_return(delta)
		VillagerBrain.State.SEARCH:
			if _move_to(_search_point(), walk_speed, 1.0, delta):
				_arrived = true
				rotate_y(delta * 0.8)
				_play(&"look_around")
		VillagerBrain.State.STARTLED:
			_stop()
			_play(&"startled")
		VillagerBrain.State.FALLEN:
			_stop()
			_play(&"fall")
		VillagerBrain.State.GET_UP:
			_stop()
			_play(&"get_up")
		VillagerBrain.State.RESPOND:
			var target := _find_interactable(brain.respond_target)
			var pos := target.global_position if target != null else global_position
			if _move_to(pos, walk_speed * 1.2, 1.2, delta):
				_arrived = true
				_face(pos, delta)
				_play(&"reach")


func _do_routine(delta: float) -> void:
	var step := runner.current()
	if step == null:
		_stop()
		_play(&"idle")
		return
	var target := get_node_or_null(step.target) as Node3D if not step.target.is_empty() else null
	if runner.needs_travel():
		if target == null:
			runner.arrived = true
		else:
			var speed := step.speed if step.speed > 0.0 else walk_speed
			var stop := 1.0 if step.action == RoutineStep.Action.USE else 0.6
			if _move_to(target.global_position, speed, stop, delta):
				runner.arrived = true
				if step.action == RoutineStep.Action.SIT:
					global_position = target.global_position
					rotation.y = target.global_rotation.y
		if runner.needs_travel():
			return
	_stop()
	match step.action:
		RoutineStep.Action.ANIMATE:
			_play(step.animation)
		RoutineStep.Action.SIT:
			_play(&"sit")
		RoutineStep.Action.USE:
			if not _used_step:
				_used_step = true
				if target is Interactable:
					(target as Interactable).interact(npc_id)
				_play(&"reach")
		_:
			_play(&"idle")
	if runner.tick(delta):
		_used_step = false


func _do_chase(delta: float) -> void:
	if _goose == null:
		return
	var target_pos := _goose.global_position if _sees_goose else _last_goose_pos
	_move_to(target_pos, run_speed, 0.3, delta)
	if _sees_goose and global_position.distance_to(_goose.global_position) <= catch_distance:
		var held: Variant = _goose.get(&"held_item")
		if held is Item and is_instance_valid(held) and (held as Item).item_id == brain.target_item:
			_take(held)


func _do_retrieve(delta: float) -> void:
	var item := _owned_item(brain.target_item)
	if item == null or item.is_consumed or item.is_held() or item.is_worn():
		_stop()
		return
	if _move_to(item.global_position, walk_speed * 1.3, 0.9, delta):
		_play(&"reach")
		_take(item)


func _do_return(delta: float) -> void:
	var item := held_item
	if item == null:
		_stop()
		return
	if item.worn_by_npc == npc_id:
		held_item = null
		_disconnect_held(item)
		item.wear(self)
		brain.notify_item_returned()
		return
	if _move_to(item.home_position(), carry_speed, 0.9, delta):
		held_item = null
		_disconnect_held(item)
		item.return_home()
		brain.notify_item_returned()


# --- Reactions -----------------------------------------------------------------------

func _on_brain_state_changed(old_state: VillagerBrain.State, new_state: VillagerBrain.State) -> void:
	var state := VillagerBrain.STATE_NAMES[new_state] as StringName
	match new_state:
		VillagerBrain.State.STARTLED:
			_drop_held()
		VillagerBrain.State.FALLEN:
			_drop_held()
			_knock_off_worn()
		VillagerBrain.State.ROUTINE:
			if keep_step_after_notice and old_state == VillagerBrain.State.NOTICE:
				runner.continue_step()
			else:
				runner.resume()
				_used_step = false
	if old_state == VillagerBrain.State.ROUTINE:
		_nav_target = Vector3.INF
	state_changed.emit(state)
	Events.emit_fact(&"npc_state", {npc = npc_id, state = state})


func _on_honk_heard(position: Vector3, _loudness: float) -> void:
	Events.emit_fact(&"honk_heard", {npc = npc_id})
	var speed := Vector2(velocity.x, velocity.z).length()
	brain.on_honk(global_position.distance_to(position), speed)
	_last_goose_pos = position


func _on_fact(fact_name: StringName, data: Dictionary) -> void:
	if fact_name != &"interacted":
		return
	var target := StringName(str(data.get("target", "")))
	if target in responds_to and StringName(str(data.get("by", ""))) != npc_id:
		brain.on_bell(target)


func _on_feet_body_entered(body: Node3D) -> void:
	if body is Item:
		var item := body as Item
		if item.is_held() or item.is_worn() or item == held_item:
			return
		brain.on_trip(Vector2(velocity.x, velocity.z).length())


func _drop_held() -> void:
	if held_item != null and is_instance_valid(held_item):
		var item := held_item
		held_item = null
		_disconnect_held(item)
		item.drop()


func _knock_off_worn() -> void:
	for c in _head.get_children():
		if c is Item:
			(c as Item).knock_off()


func _take(item: Item) -> void:
	_drop_held()
	item.pick_up(_hand)
	held_item = item
	item.released.connect(_on_held_released.bind(item), CONNECT_ONE_SHOT)


func _on_held_released(_by: StringName, item: Item) -> void:
	if held_item == item:
		held_item = null


func _disconnect_held(item: Item) -> void:
	for conn in item.released.get_connections():
		if conn.callable.get_object() == self:
			item.released.disconnect(conn.callable)


# --- Movement ----------------------------------------------------------------------------

## Moves towards `pos`. Returns true once within `stop_distance` (and stops).
func _move_to(pos: Vector3, speed: float, stop_distance: float, delta: float) -> bool:
	var flat := Vector3(pos.x - global_position.x, 0.0, pos.z - global_position.z)
	if flat.length() <= stop_distance:
		_stop()
		return true
	if _nav_target.distance_to(pos) > 0.3:
		_nav_target = pos
		nav.target_position = pos
	var dir := _steer_direction(pos)
	if dir == Vector3.ZERO:
		dir = flat
	dir = dir.normalized()
	velocity.x = dir.x * speed
	velocity.z = dir.z * speed
	_face(global_position + dir, delta)
	if held_item != null:
		_play(&"carry_walk")
	elif move_animation != &"" and brain.state == VillagerBrain.State.ROUTINE:
		_play(move_animation)
	else:
		_play(&"run" if speed > 2.5 else &"walk")
	return false


## Direction to the next path corner that is not already underfoot. Compares on the
## horizontal plane so navmesh height offsets cannot stall the agent.
func _steer_direction(pos: Vector3) -> Vector3:
	if not _nav_ready():
		return Vector3.ZERO
	nav.get_next_path_position()  # updates the path and index
	var path := nav.get_current_navigation_path()
	if path.is_empty():
		return Vector3.ZERO
	for i in range(nav.get_current_navigation_path_index(), path.size()):
		var p := path[i]
		var d := Vector3(p.x - global_position.x, 0.0, p.z - global_position.z)
		if d.length() > 0.35:
			return d
	return Vector3.ZERO


func _stop() -> void:
	velocity.x = 0.0
	velocity.z = 0.0


func _face(point: Vector3, delta: float) -> void:
	var d := Vector3(point.x - global_position.x, 0.0, point.z - global_position.z)
	if d.length_squared() < 0.0001:
		return
	var yaw := atan2(-d.x, -d.z)
	rotation.y = lerp_angle(rotation.y, yaw, clampf(turn_speed * delta, 0.0, 1.0))


func _nav_ready() -> bool:
	var map := nav.get_navigation_map()
	return map.is_valid() and NavigationServer3D.map_get_iteration_id(map) > 0


func _search_point() -> Vector3:
	var item := _owned_item(brain.target_item)
	if item != null and not item.is_consumed and not item.is_held() and not item.is_worn():
		return item.global_position
	if _last_goose_pos != Vector3.ZERO and brain.state_time < 0.1:
		return _last_goose_pos
	if item != null and item.worn_by_npc == &"":
		return item.home_position()
	return _last_goose_pos if _last_goose_pos != Vector3.ZERO else global_position


# --- Helpers ----------------------------------------------------------------------------------

func _goose_in_protected_zone() -> bool:
	if protected_zones.is_empty():
		return false
	for z in get_tree().get_nodes_in_group(&"zone"):
		if z is Zone and (z as Zone).zone_id in protected_zones and (z as Zone).contains_goose():
			return true
	return false


## Close enough to the item's home, and looking at it, to notice it is not there.
func _can_see_home_of(item: Item) -> bool:
	var home := item.home_position()
	return global_position.distance_to(home) <= notice_missing_radius \
			and perception.can_see_point(home + Vector3.UP * 0.1)


func _owned_item(item_id: StringName) -> Item:
	for i in owned_items():
		if i.item_id == item_id:
			return i
	return null


func _find_interactable(target_id: StringName) -> Node3D:
	for n in get_tree().get_nodes_in_group(&"interactable"):
		if n is Interactable and (n as Interactable).target_id == target_id:
			return n
	return null


func _collect_owned() -> void:
	_owned.clear()
	for n in get_tree().get_nodes_in_group(&"item"):
		if n is Item and (n as Item).owner_npc == npc_id:
			_owned.append(n)


func _play(anim_name: StringName) -> void:
	if anim == null or anim_name == _current_anim:
		return
	var resolved := _resolve_anim(anim_name)
	if resolved == &"":
		return
	_current_anim = anim_name
	anim.play(resolved, 0.2)


func _resolve_anim(anim_name: StringName) -> StringName:
	if anim.has_animation(anim_name):
		return anim_name
	for lib in anim.get_animation_library_list():
		var full := StringName("%s/%s" % [lib, anim_name])
		if anim.has_animation(full):
			return full
	return &""


func _ensure_collision() -> void:
	for c in get_children():
		if c is CollisionShape3D:
			return
	var cs := CollisionShape3D.new()
	cs.name = "CollisionShape3D"
	var cap := CapsuleShape3D.new()
	cap.radius = 0.3
	cap.height = 1.7
	cs.shape = cap
	cs.position.y = 0.85
	add_child(cs)


func _setup_model() -> void:
	model = get_node_or_null(^"Model") as Node3D
	if model != null:
		anim = model.find_child("AnimationPlayer", true, false) as AnimationPlayer
		if anim == null:
			for c in model.find_children("*", "AnimationPlayer", true, false):
				anim = c
				break
		return
	# Placeholder: capsule body with a beak-like nose to show facing.
	var body := MeshInstance3D.new()
	body.name = "Placeholder"
	var cap := CapsuleMesh.new()
	cap.radius = 0.3
	cap.height = 1.7
	var mat := StandardMaterial3D.new()
	mat.albedo_color = placeholder_colour
	cap.material = mat
	body.mesh = cap
	body.position.y = 0.85
	add_child(body)
	var nose := MeshInstance3D.new()
	var box := BoxMesh.new()
	box.size = Vector3(0.12, 0.12, 0.2)
	nose.mesh = box
	nose.position = Vector3(0.0, 1.5, -0.32)
	add_child(nose)


func _setup_children() -> void:
	perception = get_node_or_null(^"Perception") as Perception
	if perception == null:
		perception = Perception.new()
		perception.name = "Perception"
		perception.position = Vector3(0.0, 1.6, 0.0)
		add_child(perception)
	nav = get_node_or_null(^"NavigationAgent3D") as NavigationAgent3D
	if nav == null:
		nav = NavigationAgent3D.new()
		nav.name = "NavigationAgent3D"
		nav.path_desired_distance = 0.75
		nav.target_desired_distance = 0.75
		add_child(nav)
	_hand = find_child("Hand", true, false) as Node3D
	if _hand == null:
		_hand = Marker3D.new()
		_hand.name = "Hand"
		_hand.position = Vector3(0.3, 1.0, -0.35)
		add_child(_hand)
	_head = find_child("Head", true, false) as Node3D
	if _head == null:
		_head = Marker3D.new()
		_head.name = "Head"
		_head.position = Vector3(0.0, 1.78, 0.0)
		add_child(_head)
	var feet := Area3D.new()
	feet.name = "FeetSensor"
	feet.collision_layer = 0
	feet.collision_mask = Item.LAYER_ITEM
	var fs := CollisionShape3D.new()
	var sphere := SphereShape3D.new()
	sphere.radius = 0.45
	fs.shape = sphere
	feet.add_child(fs)
	feet.position.y = 0.2
	add_child(feet)
	feet.body_entered.connect(_on_feet_body_entered)
	if show_debug_label:
		_label = Label3D.new()
		_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		_label.position.y = 2.2
		_label.font_size = 48
		_label.pixel_size = 0.01
		add_child(_label)
