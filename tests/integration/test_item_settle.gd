extends GutTest
## Items must count as settled (and zones must report them) once they visibly stop moving.
##
## Regression: a light, flat item (the fisher's flat cap) resting on a trimesh floor (the pond
## terrain) can sit perfectly still while the physics engine keeps reporting a constant
## non-zero velocity for it. Settling used to trust that reported velocity, so the cap
## never settled and item_in_zone never fired.

const CAP_SIZE := Vector3(0.384, 0.136, 0.472)
const CAP_OFFSET := Vector3(0.0, -0.017, -0.032)

var root: Node3D


func before_each() -> void:
	root = Node3D.new()
	add_child_autofree(root)


## Flat trimesh grid with 0.5 m cells, like the level terrain.
func _trimesh_floor() -> void:
	var faces := PackedVector3Array()
	var step := 0.5
	for ix in range(-6, 6):
		for iz in range(-6, 6):
			var a := Vector3(ix * step, 0.0, iz * step)
			var b := a + Vector3(step, 0.0, 0.0)
			var c := a + Vector3(0.0, 0.0, step)
			var d := a + Vector3(step, 0.0, step)
			faces.append_array([a, b, c, b, d, c])
	var shape := ConcavePolygonShape3D.new()
	shape.set_faces(faces)
	var body := StaticBody3D.new()
	var cs := CollisionShape3D.new()
	cs.shape = shape
	body.add_child(cs)
	root.add_child(body)


func _box_floor() -> void:
	var body := StaticBody3D.new()
	var cs := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(20, 1, 20)
	cs.shape = box
	cs.position = Vector3(0, -0.5, 0)
	body.add_child(cs)
	root.add_child(body)


## A cap-shaped item: light, wide and flat, collider offset from the origin.
func _cap(pos: Vector3, yaw := 0.0) -> Item:
	var item := Item.new()
	item.item_id = &"flat_cap"
	item.mass = 0.2
	var cs := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = CAP_SIZE
	cs.shape = box
	cs.position = CAP_OFFSET
	item.add_child(cs)
	item.position = pos
	item.rotation.y = yaw
	root.add_child(item)
	return item


func _frames_until_settled(item: Item, limit: int) -> int:
	for i in limit:
		await wait_physics_frames(1)
		if item.is_settled():
			return i
	return -1


func test_cap_on_trimesh_settles_promptly() -> void:
	_trimesh_floor()
	await wait_physics_frames(2)
	# Several spots and headings: the stuck state depends on where the box lands on the grid.
	for p in [Vector3(0.0, 0.3, 0.0), Vector3(0.1, 0.3, 0.1), Vector3(0.2, 0.3, 0.0), Vector3(0.3, 0.3, 0.1)]:
		for yaw in [0.0, 0.5, 1.0]:
			var cap := _cap(p, yaw)
			# ~0.25 s to fall 0.3 m, then SETTLE_TIME: well under a second in all.
			var f := await _frames_until_settled(cap, 60)
			assert_true(f >= 0, "cap dropped at %v yaw %.1f should settle within 1 s (still %.2f, reported speed %.3f)"
				% [p, yaw, cap._still_time, cap.linear_velocity.length()])
			# And it stays settled while it sits there.
			await wait_physics_frames(30)
			assert_true(cap.is_settled(), "cap at %v yaw %.1f should stay settled" % [p, yaw])
			cap.free()


func test_zone_reports_cap_dropped_on_trimesh() -> void:
	_trimesh_floor()
	var zone := Zone.new()
	zone.zone_id = &"snowman"
	var cs := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(2.6, 2.8, 2.6)
	cs.shape = box
	zone.add_child(cs)
	zone.position = Vector3(0.0, 1.3, 0.0)
	root.add_child(zone)
	var settled: Array[Item] = []
	zone.item_settled.connect(func(i: Item) -> void: settled.append(i))
	await wait_physics_frames(2)
	_cap(Vector3(0.0, 0.3, 0.0))
	for i in 60:
		await wait_physics_frames(1)
		if not settled.is_empty():
			break
	assert_eq(settled.size(), 1, "zone should report the cap within 1 s of the drop")


func test_moving_item_is_not_settled() -> void:
	_box_floor()
	await wait_physics_frames(2)
	var cap := _cap(Vector3(0.0, 0.1, 0.0))
	cap.physics_material_override = PhysicsMaterial.new()
	cap.physics_material_override.friction = 0.0
	await wait_physics_frames(20)
	cap.linear_velocity = Vector3(1.0, 0.0, 0.0)
	for i in 20:
		await wait_physics_frames(1)
		assert_false(cap.is_settled(), "a sliding item (speed %.2f) must not count as settled" % cap.linear_velocity.length())
	# Brought to a stop: it settles.
	cap.linear_velocity = Vector3.ZERO
	var f := await _frames_until_settled(cap, 60)
	assert_true(f >= 0, "stopped item should settle")
