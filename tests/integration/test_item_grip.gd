extends GutTest
## Villagers hold props by their `Grip` node; the goose and Grip-less items attach at the origin.

var root: Node3D


func before_each() -> void:
	root = Node3D.new()
	add_child_autofree(root)


## Fake rod: Grip nested inside a model node, offset and rotated.
func _item_with_grip() -> Item:
	var item := Item.new()
	item.item_id = &"rod"
	var model := Node3D.new()
	model.name = "Model"
	model.position = Vector3(0, 0.1, 0)
	item.add_child(model)
	var grip := Node3D.new()
	grip.name = "Grip"
	grip.position = Vector3(0, 0.3, 0.2)
	grip.rotation = Vector3(deg_to_rad(30), 0, 0)
	model.add_child(grip)
	root.add_child(item)
	return item


func _villager() -> Villager:
	var v := Villager.new()
	v.npc_id = &"tester"
	root.add_child(v)
	v.global_position = Vector3(2, 0, 1)
	return v


func test_villager_hand_holds_item_at_grip() -> void:
	var item := _item_with_grip()
	var v := _villager()
	await wait_physics_frames(2)
	item.pick_up(v.get_hand_attach())
	await wait_physics_frames(3)
	var grip := item.find_child("Grip", true, false) as Node3D
	var hand := v.get_hand_attach()
	assert_lt(grip.global_position.distance_to(hand.global_position), 0.001, "grip on hand")
	assert_true(grip.global_basis.is_equal_approx(hand.global_basis), "grip aligned with hand")


func test_goose_beak_hold_ignores_grip() -> void:
	var item := _item_with_grip()
	var goose := Node3D.new()
	goose.add_to_group(&"goose")
	root.add_child(goose)
	var beak := Node3D.new()
	goose.add_child(beak)
	beak.position = Vector3(0, 0.7, -0.35)
	await wait_physics_frames(2)
	item.pick_up(beak)
	await wait_physics_frames(2)
	assert_lt(item.global_position.distance_to(beak.global_position), 0.001, "item origin at beak")


func test_item_without_grip_attaches_at_origin() -> void:
	var item := Item.new()
	item.item_id = &"fish"
	root.add_child(item)
	var v := _villager()
	await wait_physics_frames(2)
	item.pick_up(v.get_hand_attach())
	await wait_physics_frames(2)
	assert_lt(item.global_position.distance_to(v.get_hand_attach().global_position), 0.001)
