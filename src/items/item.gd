class_name Item
extends RigidBody3D
## A carriable prop. Light items (weight 0) attach to the holder node (goose Beak, villager
## Hand); heavy items (weight 1) stay physical and are dragged towards the holder.
## Items remember their home transform and owner, can be worn by a villager (cap, earmuffs),
## knocked off, consumed (dropped down a hole) and returned home.
##
## Facts: item_picked_up {item, by}, item_dropped {item, by}. Zones emit item_in_zone.

## Emitted whenever the item leaves its holder for any reason: dropped, snatched by
## someone else, knocked off, consumed, returned home. Holders (the goose) should clear
## their reference to the item when they receive it.
signal released(by: StringName)
signal picked_up(by: StringName)
signal consumed

enum Weight { LIGHT = 0, HEAVY = 1 }

const LAYER_ITEM := 1 << 3
const MASK_FREE := (1 << 0) | (1 << 3)  # world + items
const SETTLE_SPEED := 0.15
const SETTLE_TIME := 0.35

@export var item_id: StringName
@export_enum("Light:0", "Heavy:1") var weight: int = Weight.LIGHT
## Villager npc_id that owns this item, or empty.
@export var owner_npc: StringName
## If set, the item starts worn by that villager (attached to its head) and its "home"
## is being worn by them.
@export var worn_by_npc: StringName
## Distance from the home position that still counts as "at home".
@export var home_tolerance := 1.5
## Local offset when attached to a holder.
@export var carry_offset := Vector3.ZERO
## Heavy items: how hard they are pulled towards the holder, and the slack before pulling.
@export var drag_strength := 6.0
@export var drag_slack := 0.5
@export var drag_max_speed := 3.0

var holder: Node3D = null
var holder_id: StringName = &""
var wearer: Node3D = null
var home_transform: Transform3D
var is_consumed := false

var _level_parent: Node
var _still_time := 0.0
var _last_position := Vector3.ZERO
var _grip: Variant = null
var _grip_cached := false


func _ready() -> void:
	add_to_group(&"item")
	collision_layer = LAYER_ITEM
	collision_mask = MASK_FREE
	continuous_cd = true
	_ensure_placeholder()
	home_transform = global_transform
	_last_position = global_position
	_level_parent = get_parent()
	if worn_by_npc != &"":
		_wear_initial.call_deferred()


func _physics_process(delta: float) -> void:
	# Measure how far the item actually moved rather than trusting linear_velocity: a light,
	# flat item resting on a trimesh (the terrain) can sit perfectly still while the physics
	# engine keeps reporting a constant non-zero velocity for it, so it would never settle.
	var pos := global_position
	var moved_speed := pos.distance_to(_last_position) / delta if delta > 0.0 else 0.0
	_last_position = pos
	if is_held() or is_worn() or is_consumed or freeze:
		_still_time = 0.0
	elif moved_speed < SETTLE_SPEED or sleeping:
		_still_time += delta
	else:
		_still_time = 0.0
	if is_held() and weight == Weight.HEAVY:
		_drag()


# --- Contract API -----------------------------------------------------------------

func pick_up(new_holder: Node3D) -> void:
	if is_consumed or new_holder == null:
		return
	var by := actor_id_of(new_holder)
	if is_held() or is_worn():
		var old := holder_id if is_held() else actor_id_of(wearer)
		_detach(false)
		released.emit(old)
	holder = new_holder
	holder_id = by
	if weight == Weight.LIGHT:
		_attach_to(new_holder, 0)
		if _held_by_villager(new_holder) and _grip_offset() != null:
			transform = (_grip_offset() as Transform3D).affine_inverse()
	else:
		sleeping = false
	picked_up.emit(by)
	Events.emit_fact(&"item_picked_up", {item = item_id, by = by})


func drop() -> void:
	if not is_held():
		return
	var by := holder_id
	var vel := Vector3.ZERO
	if holder is Node3D:
		var body := _body_of(holder)
		if body is CharacterBody3D:
			vel = (body as CharacterBody3D).velocity * 0.5
	_detach(true)
	linear_velocity = vel
	released.emit(by)
	Events.emit_fact(&"item_dropped", {item = item_id, by = by})


# --- Wearing --------------------------------------------------------------------------

func wear(villager: Node3D, attach: Node3D = null) -> void:
	if is_consumed or villager == null:
		return
	if is_held() or is_worn():
		var old := holder_id if is_held() else actor_id_of(wearer)
		_detach(false)
		released.emit(old)
	wearer = villager
	var point := attach
	if point == null and villager.has_method(&"get_head_attach"):
		point = villager.call(&"get_head_attach")
	_attach_to(point if point != null else villager, LAYER_ITEM)


## Falls off the wearer (villager fell over, startled...). Emits item_dropped by the wearer.
func knock_off(impulse := Vector3(0.0, 2.0, 0.0)) -> void:
	if not is_worn():
		return
	var by := actor_id_of(wearer)
	_detach(true)
	linear_velocity = impulse + Vector3(randf_range(-0.8, 0.8), 0.0, randf_range(-0.8, 0.8))
	released.emit(by)
	Events.emit_fact(&"item_dropped", {item = item_id, by = by})


# --- State queries ------------------------------------------------------------------

func is_held() -> bool:
	return holder != null and is_instance_valid(holder)


func is_worn() -> bool:
	return wearer != null and is_instance_valid(wearer)


func is_heavy() -> bool:
	return weight == Weight.HEAVY


## Loose and at rest (zones use this before emitting item_in_zone).
func is_settled() -> bool:
	return not is_held() and not is_worn() and not is_consumed and _still_time >= SETTLE_TIME


func is_at_home() -> bool:
	if is_consumed:
		return false
	if worn_by_npc != &"":
		return is_worn() and actor_id_of(wearer) == worn_by_npc
	return not is_held() and global_position.distance_to(home_transform.origin) <= home_tolerance


func home_position() -> Vector3:
	return home_transform.origin


## Puts the item back where it belongs: worn again by its wearer, or placed at home.
func return_home() -> void:
	if is_consumed:
		return
	if worn_by_npc != &"":
		var v := _find_villager(worn_by_npc)
		if v != null:
			wear(v)
			return
	var by := holder_id
	var was_held := is_held() or is_worn()
	_detach(true)
	global_transform = home_transform
	linear_velocity = Vector3.ZERO
	angular_velocity = Vector3.ZERO
	if was_held:
		released.emit(by)


## Removes the item from play (down the fishing hole).
func consume() -> void:
	if is_consumed:
		return
	var by := holder_id
	var was_held := is_held() or is_worn()
	_detach(true)
	is_consumed = true
	freeze = true
	collision_layer = 0
	collision_mask = 0
	visible = false
	if was_held:
		released.emit(by)
	consumed.emit()


## Brings a consumed item back into play at home (worn again by its wearer if it has one),
## so a level can never lose an item a task needs.
func restore() -> void:
	if not is_consumed:
		return
	is_consumed = false
	visible = true
	freeze = false
	collision_layer = LAYER_ITEM
	collision_mask = MASK_FREE
	return_home()


## "goose" for the goose, the npc_id for a villager, otherwise the node name.
static func actor_id_of(node: Node) -> StringName:
	var n := node
	while n != null:
		if n.is_in_group(&"goose"):
			return &"goose"
		if n.is_in_group(&"villager"):
			return StringName(str(n.get(&"npc_id")))
		n = n.get_parent()
	return StringName(node.name) if node != null else &""


# --- Internals --------------------------------------------------------------------------

static func _held_by_villager(node: Node) -> bool:
	var n := node
	while n != null:
		if n.is_in_group(&"goose"):
			return false
		if n.is_in_group(&"villager"):
			return true
		n = n.get_parent()
	return false


## Transform of the optional `Grip` node (hand point, anywhere in the item's model)
## relative to the item root, or null if the item has none. Cached on first use.
func _grip_offset() -> Variant:
	if not _grip_cached:
		_grip_cached = true
		var grip := find_child("Grip", true, false) as Node3D
		if grip != null:
			var t := Transform3D.IDENTITY
			var n: Node = grip
			while n != null and n != self:
				if n is Node3D:
					t = (n as Node3D).transform * t
				n = n.get_parent()
			_grip = t
	return _grip


func _attach_to(point: Node3D, layer: int) -> void:
	freeze_mode = RigidBody3D.FREEZE_MODE_STATIC
	freeze = true
	collision_layer = layer
	collision_mask = 0
	_still_time = 0.0
	if get_parent() != point:
		reparent(point, false)
	transform = Transform3D(Basis(), carry_offset)


func _detach(to_world: bool) -> void:
	var was_attached := get_parent() != _level_parent and _level_parent != null
	holder = null
	holder_id = &""
	wearer = null
	if was_attached and is_instance_valid(_level_parent):
		var t := global_transform
		reparent(_level_parent, false)
		global_transform = t
	if to_world and not is_consumed:
		freeze = false
		collision_layer = LAYER_ITEM
		collision_mask = MASK_FREE
		sleeping = false
	_still_time = 0.0


func _drag() -> void:
	var to := holder.global_position - global_position
	to.y = 0.0
	var dist := to.length()
	if dist > 4.0:
		drop()  # snagged on something
		return
	if dist <= drag_slack:
		return
	var v := to.normalized() * minf((dist - drag_slack) * drag_strength, drag_max_speed)
	linear_velocity = Vector3(v.x, linear_velocity.y, v.z)


func _wear_initial() -> void:
	var v := _find_villager(worn_by_npc)
	if v != null:
		wear(v)
	else:
		push_warning("Item %s: no villager '%s' to wear it" % [item_id, worn_by_npc])


func _find_villager(npc: StringName) -> Node3D:
	for v in get_tree().get_nodes_in_group(&"villager"):
		if StringName(str(v.get(&"npc_id"))) == npc:
			return v
	return null


static func _body_of(node: Node) -> Node:
	var n := node
	while n != null and not (n is PhysicsBody3D):
		n = n.get_parent()
	return n


## Gives the item a box collider and mesh if the scene supplied none.
func _ensure_placeholder() -> void:
	var has_shape := false
	var has_visual := false
	for c in get_children():
		if c is CollisionShape3D:
			has_shape = true
		elif c is VisualInstance3D or c is Node3D:
			has_visual = true
	if not has_shape:
		var cs := CollisionShape3D.new()
		var box := BoxShape3D.new()
		box.size = Vector3(0.6, 0.4, 0.6) if weight == Weight.HEAVY else Vector3(0.25, 0.2, 0.25)
		cs.shape = box
		add_child(cs)
		if not has_visual:
			var mi := MeshInstance3D.new()
			var mesh := BoxMesh.new()
			mesh.size = box.size
			var mat := StandardMaterial3D.new()
			mat.albedo_color = Color("#E3B341")
			mesh.material = mat
			mi.mesh = mesh
			add_child(mi)
