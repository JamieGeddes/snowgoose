extends GutTest
## Attached items (carried, worn) must follow their holder when it moves.

var root: Node3D


func before_each() -> void:
	root = Node3D.new()
	add_child_autofree(root)


func _make_item(id: StringName, pos: Vector3) -> Item:
	var item := Item.new()
	item.item_id = id
	root.add_child(item)
	item.global_position = pos
	return item


func _move_over_frames(node: Node3D, step: Vector3, frames: int) -> void:
	for i in frames:
		node.global_position += step
		await wait_physics_frames(1)


func test_light_item_follows_moving_holder() -> void:
	var holder_body := Node3D.new()
	root.add_child(holder_body)
	var beak := Node3D.new()
	beak.position = Vector3(0, 0.7, -0.35)
	holder_body.add_child(beak)
	var item := _make_item(&"apple", Vector3(0, 0.2, -0.4))
	await wait_physics_frames(2)
	item.pick_up(beak)
	await wait_physics_frames(2)
	await _move_over_frames(holder_body, Vector3(0.05, 0, -0.05), 40)
	await wait_physics_frames(2)
	assert_lt(item.global_position.distance_to(beak.global_position), 0.05,
		"item %v should be at beak %v" % [item.global_position, beak.global_position])


## Mirrors the goose: the Beak itself is repositioned with global_transform each frame.
func test_light_item_follows_directly_moved_beak() -> void:
	var body := Node3D.new()
	root.add_child(body)
	var beak := Node3D.new()
	body.add_child(beak)
	beak.global_position = Vector3(0, 0.15, -0.6)
	var item := _make_item(&"apple", Vector3(0, 0.1, -0.55))
	await wait_physics_frames(2)
	item.pick_up(beak)
	for i in 40:
		beak.global_transform = Transform3D(Basis(), Vector3(0.01 * i, 0.15 + 0.012 * i, -0.6))
		await wait_process_frames(1)
	await wait_physics_frames(3)
	assert_lt(item.global_position.distance_to(beak.global_position), 0.05,
		"item %v should be at beak %v" % [item.global_position, beak.global_position])


func test_worn_item_follows_moving_villager() -> void:
	var v := Villager.new()
	v.npc_id = &"tester"
	root.add_child(v)
	var cap := _make_item(&"cap", Vector3(0, 2, 0))
	cap.worn_by_npc = &"tester"
	cap.wear(v)
	await wait_physics_frames(2)
	assert_true(cap.is_worn())
	for i in 40:
		v.global_position += Vector3(0.05, 0.01, 0.05)
		await wait_process_frames(1)
	await wait_physics_frames(2)
	var head := v.get_head_attach()
	assert_lt(cap.global_position.distance_to(head.global_position), 0.05,
		"cap %v should be at head %v" % [cap.global_position, head.global_position])
