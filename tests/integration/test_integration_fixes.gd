extends GutTest
## Regression tests for fixes made while integrating Level 1:
## - the goose keeps an item it snatches off a villager's head (Goose.grab_or_drop),
## - villagers only miss a non-worn item when they can see its empty spot (Villager),
## - Item.restore() brings a consumed item back home.

const GOOSE := preload("res://src/goose/goose.tscn")

var root: Node3D


func before_each() -> void:
	root = Node3D.new()
	add_child_autofree(root)
	var ground := StaticBody3D.new()
	var cs := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(40, 1, 40)
	cs.shape = box
	cs.position.y = -0.5
	ground.add_child(cs)
	root.add_child(ground)


func _item(id: StringName, pos: Vector3) -> Item:
	var item := Item.new()
	item.item_id = id
	item.position = pos
	return item


func test_goose_keeps_an_item_snatched_off_a_head() -> void:
	var v := Villager.new()
	v.npc_id = &"tester"
	v.position = Vector3(0, 0, -0.75)
	var head := Marker3D.new()
	head.name = "Head"
	head.position = Vector3(0, 1.25, 0)  # a seated villager's head is in beak reach
	v.add_child(head)
	root.add_child(v)
	var cap := _item(&"cap", Vector3.ZERO)
	cap.worn_by_npc = &"tester"
	root.add_child(cap)
	var goose: Goose = GOOSE.instantiate()
	root.add_child(goose)
	goose.input_enabled = false
	await wait_physics_frames(5)
	assert_true(cap.is_worn(), "cap starts on the villager's head")
	assert_eq(goose.get(&"_target"), cap, "cap is the goose's target")
	goose.grab_or_drop()
	await wait_seconds(1.0)
	assert_true(cap.is_held(), "cap is in the beak")
	assert_eq(goose.held_item, cap, "goose still knows it holds the cap")


func test_missing_item_needs_its_spot_in_view() -> void:
	var v := Villager.new()
	v.npc_id = &"owner"
	root.add_child(v)  # faces -Z
	var behind := _item(&"pot", Vector3(0, 0.1, 4.0))
	behind.owner_npc = &"owner"
	root.add_child(behind)
	var ahead := _item(&"jar", Vector3(0, 0.1, -4.0))
	ahead.owner_npc = &"owner"
	root.add_child(ahead)
	await wait_physics_frames(5)
	behind.consume()
	var s: VillagerSenses = v.call(&"_sense")
	assert_eq(s.missing_owned, &"", "an item gone from behind the villager is not missed yet")
	ahead.consume()
	s = v.call(&"_sense")
	assert_eq(s.missing_owned, &"jar", "an item gone from in front is missed")


func test_restore_brings_a_consumed_item_home() -> void:
	var item := _item(&"flask", Vector3(2, 0.2, 1))
	root.add_child(item)
	await wait_physics_frames(2)
	var home := item.home_position()
	item.global_position = Vector3(5, 0.2, 5)
	item.consume()
	assert_true(item.is_consumed and not item.visible)
	item.restore()
	assert_false(item.is_consumed)
	assert_true(item.visible)
	assert_almost_eq(item.global_position, home, Vector3.ONE * 0.01)
	assert_eq(item.collision_layer, Item.LAYER_ITEM)
