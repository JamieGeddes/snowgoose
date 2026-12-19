extends GutTest
## Scripted scenarios in the NPC sandbox with the stand-in goose.
## Run with --fixed-fps 60 so simulated seconds pass faster than real time.

const SANDBOX := preload("res://src/npc/npc_sandbox.tscn")

var world: Node3D
var goose: CharacterBody3D
var fisher: Villager
var skater: Villager
var facts: Array = []
var _tm_autosave := true


func before_each() -> void:
	var tm := get_tree().root.get_node_or_null(^"TaskManager")
	if tm:
		_tm_autosave = tm.autosave
		tm.autosave = false
	facts.clear()
	Events.fact.connect(_record)
	world = SANDBOX.instantiate()
	add_child_autofree(world)
	goose = world.get_node(^"Goose")
	goose.use_input = false
	fisher = world.get_node(^"Fisher")
	skater = world.get_node(^"Skater")
	await wait_physics_frames(3)


func after_each() -> void:
	Events.fact.disconnect(_record)
	var tm := get_tree().root.get_node_or_null(^"TaskManager")
	if tm:
		tm.autosave = _tm_autosave


func _record(n: StringName, d: Dictionary) -> void:
	facts.append([n, d])


func _states_of(npc: StringName) -> Array:
	var out := []
	for f: Array in facts:
		if f[0] == &"npc_state" and f[1].npc == npc:
			out.append(f[1].state)
	return out


func _has_fact(n: StringName, pattern: Dictionary) -> bool:
	for f: Array in facts:
		if f[0] == n and TaskDef.data_matches(pattern, f[1]):
			return true
	return false


func _place(node: Node3D, pos: Vector3) -> void:
	node.global_position = pos
	if node is RigidBody3D:
		(node as RigidBody3D).linear_velocity = Vector3.ZERO


func test_villager_starts_routine_and_wears_cap() -> void:
	var cap: Item = world.find_child("FlatCap", true, false)
	assert_true(cap.is_worn(), "cap worn by fisher")
	assert_true(cap.is_at_home())
	assert_eq(fisher.state_name(), &"routine")
	assert_true(fisher.model == null and fisher.has_node(^"Placeholder"), "placeholder without Model")


func test_goose_steals_fish_fisher_chases_and_returns_it() -> void:
	var fish: Item = world.get_node(^"Fish")
	var home := fish.home_position()
	# Fisher sits at the stool facing -Z. Put the fish and goose in front of him.
	_place(fish, Vector3(0.0, 0.2, -9.0))
	_place(goose, Vector3(0.0, 0.1, -8.4))
	await wait_physics_frames(20)
	goose.grab(fish)
	assert_eq(goose.held_item, fish)
	assert_true(_has_fact(&"item_picked_up", {item = "fish", by = "goose"}))
	var chased: bool = await wait_until(func() -> bool: return fisher.state_name() == &"chasing", 3.0)
	assert_true(chased, "fisher chases")
	# Waddle away slower than the fisher runs.
	goose.scripted_move = Vector3(0.0, 0.0, -1.0)
	var caught: bool = await wait_until(func() -> bool: return fisher.held_item == fish, 8.0)
	assert_true(caught, "fisher snatches the fish back")
	assert_null(goose.held_item, "goose lost the fish")
	goose.scripted_move = Vector3.ZERO
	var returned: bool = await wait_until(func() -> bool: return fish.is_at_home() and fisher.held_item == null, 12.0)
	assert_true(returned, "fish back home")
	assert_lt(fish.global_position.distance_to(home), 1.5)
	await wait_until(func() -> bool: return fisher.state_name() == &"routine", 3.0)
	var states := _states_of(&"fisher")
	assert_has(states, &"chasing")
	assert_has(states, &"returning")
	assert_eq(fisher.state_name(), &"routine")
	assert_true(_has_fact(&"item_picked_up", {item = "fish", by = "fisher"}))


func test_fisher_notices_snatched_cap_and_takes_it_back_from_snowman() -> void:
	var cap: Item = world.find_child("FlatCap", true, false)
	_place(goose, Vector3(0.3, 0.1, -5.3))
	goose.is_sneaking = true
	await wait_physics_frames(5)
	goose.grab(cap)
	assert_false(cap.is_worn())
	assert_eq(goose.held_item, cap)
	# He felt it go: searches or chases straight away.
	var reacted: bool = await wait_until(func() -> bool: return fisher.state_name() in [&"searching", &"chasing"], 2.0)
	assert_true(reacted, "fisher reacts to losing his cap: %s" % fisher.state_name())
	# Drop the cap where he can see it: he fetches it and wears it again.
	goose.drop_item()
	var worn: bool = await wait_until(func() -> bool: return cap.is_worn(), 15.0)
	assert_true(worn, "cap back on the fisher's head")
	assert_true(cap.is_at_home())


func test_close_honk_makes_fast_skater_fall_and_lose_earmuffs() -> void:
	var muffs: Item = world.find_child("Earmuffs", true, false)
	assert_true(muffs.is_worn())
	_place(goose, Vector3(-9.0, 0.1, 5.2))
	var fast_and_close := func() -> bool:
		var v := Vector2(skater.velocity.x, skater.velocity.z).length()
		return v > 3.0 and skater.global_position.distance_to(goose.global_position) < 2.5
	var ready: bool = await wait_until(fast_and_close, 12.0)
	assert_true(ready, "skater laps past the goose at speed")
	goose.honk()
	await wait_physics_frames(2)
	assert_eq(skater.state_name(), &"fallen")
	assert_true(_has_fact(&"npc_state", {npc = "skater", state = "fallen"}))
	assert_true(_has_fact(&"honk_heard", {npc = "skater"}))
	assert_false(muffs.is_worn(), "earmuffs knocked off")
	var up: bool = await wait_until(func() -> bool: return skater.state_name() == &"getting_up", 4.0)
	assert_true(up)


func test_flask_dropped_down_fishing_hole_is_consumed() -> void:
	var flask: Item = world.get_node(^"Flask")
	var hole: Zone = world.get_node(^"FishingHole")
	goose.is_sneaking = true
	_place(flask, hole.global_position + Vector3(0.0, 0.3, 1.0))
	_place(goose, hole.global_position + Vector3(0.0, 0.0, 1.6))
	await wait_physics_frames(10)
	goose.grab(flask)
	_place(goose, Vector3(hole.global_position.x, 0.1, hole.global_position.z + 0.35))
	await wait_physics_frames(2)
	goose.drop_item()
	var gone: bool = await wait_until(func() -> bool: return flask.is_consumed, 4.0)
	assert_true(gone, "flask consumed by the hole")
	assert_true(_has_fact(&"item_in_zone", {item = "flask", zone = "fishing_hole"}))


func test_toggle_and_bell_interactables() -> void:
	var radio: ToggleInteractable = world.get_node(^"Radio")
	assert_true(radio.interact(&"goose"))
	assert_true(_has_fact(&"interacted", {target = "radio", by = "goose", state = "news"}))
	assert_false(radio.interact(&"goose"), "cooldown")
	var bell: Interactable = world.get_node(^"Bell")
	bell.interact(&"goose")
	await wait_physics_frames(2)
	assert_eq(fisher.state_name(), &"responding")
	var arrived: bool = await wait_until(func() -> bool: return fisher.global_position.distance_to(bell.global_position) < 2.0, 12.0)
	assert_true(arrived, "fisher walks to the bell")


func test_goose_entering_zone_and_heavy_drag() -> void:
	var bucket: Item = world.get_node(^"Bucket")
	_place(goose, Vector3(0.0, 0.1, 9.0))
	_place(bucket, Vector3(0.0, 0.4, 8.0))
	await wait_physics_frames(10)
	goose.grab(bucket)
	assert_true(bucket.is_held())
	assert_false(bucket.freeze, "heavy items stay physical")
	goose.scripted_move = Vector3(0.0, 0.0, 1.0)
	var in_nest: bool = await wait_until(func() -> bool: return _has_fact(&"goose_in_zone", {zone = "nest"}), 4.0)
	assert_true(in_nest)
	await wait_seconds(1.0)
	goose.scripted_move = Vector3.ZERO
	assert_gt(bucket.global_position.z, 9.0, "bucket dragged along")
	goose.drop_item()
	var settled: bool = await wait_until(func() -> bool: return _has_fact(&"item_in_zone", {item = "bucket", zone = "nest"}), 4.0)
	assert_true(settled)
