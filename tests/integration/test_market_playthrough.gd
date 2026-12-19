extends GutTest
## Loads the real Winter Market level headless and plays it with the real goose, driven only by
## input actions (GooseDriver), completing all seven tasks, the final task and the level.
## Villagers run their real routines and reactions throughout, so the order below is one a
## player could follow: distract, sneak, honk and run where a player would. Like a player,
## the steps that race a villager retry if the villager wins (each attempt is logged).
## Set the environment variable PLAYTHROUGH_VERBOSE=1 to print the driver's moves and the facts.

const LEVEL := "res://src/levels/02_market/market_level.tscn"
const SAVE := "user://test_market_playthrough_save.json"

var level: Node3D
var d: GooseDriver
var _old_save_path: String
var _completed_levels: Array[StringName] = []


func before_all() -> void:
	_old_save_path = TaskManager.save_path
	TaskManager.save_path = SAVE
	TaskManager.reset_progress()
	# Arriving from a finished Frozen Pond: the market is unlocked, nothing done here yet.
	TaskManager.unlock_level(&"market")
	Events.level_completed.connect(_on_level_completed)


func after_all() -> void:
	Events.level_completed.disconnect(_on_level_completed)
	TaskManager.reset_progress()
	TaskManager.save_path = _old_save_path
	TaskManager.load_progress()
	Input.action_release(&"run")
	Input.action_release(&"sneak")


func _on_level_completed(id: StringName) -> void:
	_completed_levels.append(id)


func _done(task: StringName) -> Callable:
	return func() -> bool: return TaskManager.is_task_complete(task)


func _m(n: StringName) -> Vector3:
	return level.call(&"mpos", n)


func _spot(n: String) -> Vector3:
	return (level.call(&"spot", n) as Node3D).global_position


func _villager(id: StringName) -> Villager:
	return level.villagers[id]


func _holding(id: StringName) -> Callable:
	return func() -> bool: return d.goose.held_item != null and (d.goose.held_item as Item).item_id == id


## The loose item with this id nearest to `near` (spilt buns, the second turnip...).
func _nearest(id: StringName, near: Vector3) -> Item:
	var best: Item = null
	for n in get_tree().get_nodes_in_group(&"item"):
		var it := n as Item
		if it == null or it.item_id != id or it.is_consumed or it.is_held() or it.is_worn():
			continue
		if best == null or it.global_position.distance_to(near) < best.global_position.distance_to(near):
			best = it
	return best


## In her routine at step `step`, arrived (not still walking there).
func _at_step(id: StringName, steps: Array) -> Callable:
	return func() -> bool:
		var v := _villager(id)
		return v.state_name() == &"routine" and v.runner.index in steps and not v.runner.needs_travel()


func _report(id: StringName) -> void:
	var v := _villager(id)
	print("playthrough: %s is %s at step %d (travelling %s) at %v holding %s" % [id, v.state_name(),
		v.runner.index, v.runner.needs_travel(), v.global_position, v.held_item.item_id if v.held_item else &"-"])


func _basket() -> Item:
	return level.items[&"shopping_basket"]


## The shopper has set her basket down at a stall and is browsing.
func _shopper_browsing(steps: Array) -> Callable:
	return func() -> bool:
		return _at_step(&"shopper", steps).call() and not _basket().is_held() and _basket().freeze


func test_full_playthrough() -> void:
	level = (load(LEVEL) as PackedScene).instantiate()
	add_child_autofree(level)
	await wait_physics_frames(10)
	d = GooseDriver.new(level.goose)
	d.verbose = OS.get_environment("PLAYTHROUGH_VERBOSE") != ""
	if d.verbose:
		Events.fact.connect(func(n: StringName, data: Dictionary) -> void:
			if n in [&"item_picked_up", &"item_dropped", &"interacted", &"npc_state", &"item_in_zone",
					&"item_left_zone", &"pyramid_toppled", &"goose_weighed"]:
				print("    fact %s %s" % [n, data]))
	assert_eq(TaskManager.tasks_for_level(&"market").filter(func(t: Dictionary) -> bool: return t.done).size(), 0,
		"fresh progress")

	# 2 + 3. Rub out the chalkboard: the greengrocer comes over to rewrite it, which is the
	# moment to pull a cabbage from her pyramid at the other end of the stall.
	assert_true(await _attempts("chalkboard and cabbage", 3, _chalk_then_cabbage), "2 + 3: board rubbed out, pyramid toppled")
	assert_true(TaskManager.is_task_complete(&"market_02_chalkboard"), "2: chalkboard rubbed out")
	assert_true(TaskManager.is_task_complete(&"market_03_cabbages"), "3: pyramid toppled")

	# 1. Hop on the scales: she shoos geese off them, but standing still a moment is enough.
	assert_true(await _attempts("scales", 3, _weigh), "1: weighed on the scales")

	# 5. The knitter gets up to tidy her stall: take her wool for a walk to the fountain.
	assert_true(await _attempts("wool", 3, _wool_to_fountain), "5: wool at the fountain")

	# 6. Honk at the baker while she carries a tray; a spilt bun is the first of the picnic.
	assert_true(await _attempts("tray", 4, _tray_drop), "6: baker drops the tray")
	assert_true(TaskManager.tracker.is_visible(&"market_08_final_sledge"), "final task revealed after five tasks")
	assert_true(await _attempts("bun", 3, _bun_to_picnic), "bun on the picnic bench")

	# 7 (part). A gingerbread man from the counter while the baker restocks at her cart.
	assert_true(await _attempts("gingerbread", 4, _gingerbread_to_picnic), "gingerbread man on the picnic bench")

	# 4. A turnip into the shopper's basket while she browses at the greengrocer's.
	assert_true(await _attempts("turnip", 4, _turnip_to_basket), "4: turnip in the basket")

	# 7. The chestnuts from her basket complete the picnic.
	assert_true(await _attempts("chestnuts", 4, _chestnuts_to_picnic), "chestnuts on the picnic bench")
	assert_true(await d.wait_until(_done(&"market_07_picnic"), 3.0), "7: picnic laid")

	# Final: lift the latch, then drag the sledge out through the gate while the shopper is
	# at the far side of the square.
	assert_true(await _attempts("latch", 3, _lift_latch), "8: latch lifted")
	assert_true(await _attempts("sledge", 4, _sledge_through_gate), "8: sledge through the gate")
	assert_true(TaskManager.is_task_complete(&"market_08_final_sledge"), "8: final task complete")
	assert_true(await d.wait_until(func() -> bool: return &"market" in _completed_levels, 2.0), "level completed")
	assert_true(TaskManager.is_level_complete(&"market"))
	await d.wait_seconds(3.0)
	var leaf := level.world.get_node("Gates/HillGateLeaf") as Node3D
	assert_lt(leaf.rotation.y, deg_to_rad(-140.0), "gate swung fully open, into the market")
	d.release_all()


## Runs `step` (a coroutine returning bool) up to `tries` times, as a player would retry.
func _attempts(what: String, tries: int, step: Callable) -> bool:
	for i in tries:
		if await step.call():
			if i > 0:
				print("playthrough: %s succeeded on attempt %d" % [what, i + 1])
			return true
		print("playthrough: %s attempt %d failed, trying again" % [what, i + 1])
		d.release_all()
		await d.wait_seconds(2.0)
	return false


func _chalk_then_cabbage() -> bool:
	var grocer := _villager(&"greengrocer")
	var board: Interactable = level.interactables[&"chalkboard"]
	if not TaskManager.is_task_complete(&"market_02_chalkboard"):
		await d.go_to(board.global_position + Vector3(-1.2, 0, 0.3), {run = true, timeout = 60.0})
		if not await d.grab(board, _done(&"market_02_chalkboard")):
			return false
	# She walks over to the board; nip round to the pyramid while she is busy there.
	await d.wait_until(func() -> bool: return grocer.state_name() == &"responding", 3.0)
	var pyr := _m(&"Pyramid")
	await d.go_to(pyr + Vector3(-1.6, 0, -0.4), {run = true, timeout = 20.0})
	var cabbage := _nearest(&"cabbage", d.goose.global_position)
	if not await d.grab(cabbage, _done(&"market_03_cabbages"), {run = true}):
		return false
	# Drop it by the stand and run: she only chases a goose that is carrying one off.
	await d.wait_seconds(0.8)
	await d.drop()
	await d.go_to(pyr + Vector3(-5.0, 0, 3.0), {run = true, timeout = 10.0})
	return true


func _weigh() -> bool:
	var scales := _m(&"Scales")
	await d.go_to(scales + Vector3(-1.2, 0, 0), {run = true, timeout = 40.0})
	await d.go_to(scales + Vector3(-0.05, 0, 0), {tolerance = 0.12, timeout = 6.0})
	return await d.wait_until(_done(&"market_01_scales"), 3.0)


func _wool_to_fountain() -> bool:
	var wool: Item = level.items[&"wool_ball"]
	var basket := _m(&"KnitBasket")
	# Wait out of the way, south-east of her stall, for her to go and tidy the hats.
	await d.go_to(basket + Vector3(4.0, 0, 4.5), {run = true, timeout = 60.0})
	if not await d.wait_until(_at_step(&"knitter", [1, 2]), 120.0):
		return false
	if not await d.grab(wool, _holding(&"wool_ball"), {run = true}):
		return false
	await d.go_to(_m(&"Fountain") + Vector3(0.6, 0, -2.2), {run = true, tolerance = 0.3, timeout = 20.0})
	if not _holding(&"wool_ball").call():
		return false
	await d.drop()
	return await d.wait_until(_done(&"market_05_wool_fountain"), 4.0)


func _tray_drop() -> bool:
	var baker := _villager(&"baker")
	var tray: Item = level.items[&"baking_tray"]
	var behind := _spot("BakerBehind")
	# Lurk south of the bakery, out of her way, until she picks up a tray.
	await d.go_to(behind + Vector3(-0.4, 0, -3.4), {run = true, timeout = 60.0})
	# Her carrying legs behind the stall, handcart to counter and back.
	var carrying := func() -> bool:
		return baker.held_item == tray and baker.runner.index in [1, 5]
	if not await d.wait_until(func() -> bool: return carrying.call() and baker.state_name() == &"routine", 90.0):
		return false
	var near := func() -> bool:
		return d.flat_distance(baker.global_position, d.goose.global_position) < 2.0
	await d.go_to(baker.global_position, {run = true, timeout = 4.0, until = near})
	if not carrying.call() or d.flat_distance(baker.global_position, d.goose.global_position) > 2.4:
		return false
	await d.tap(&"honk")
	return await d.wait_until(_done(&"market_06_tray"), 1.0)


func _bench_drop_point() -> Vector3:
	var bench := _m(&"Bench")
	return bench + (_m(&"Fountain") - bench).normalized() * 0.75


func _deliver_to_picnic(id: StringName) -> bool:
	if not _holding(id).call():
		return false
	await d.go_to(_bench_drop_point(), {run = true, tolerance = 0.2, timeout = 60.0})
	if not _holding(id).call():
		return false
	await d.face(_m(&"Bench"))
	await d.drop()
	var zone: Zone = level.zones[&"picnic"]
	return await d.wait_until(func() -> bool: return zone.has_item(id), 4.0)


func _bun_to_picnic() -> bool:
	var bun := _nearest(&"bun", d.goose.global_position)
	if bun == null:
		return false
	await d.go_to(bun.global_position, {run = true, tolerance = 0.6, timeout = 10.0})
	if not await d.grab(bun, _holding(&"bun"), {run = true}):
		return false
	return await _deliver_to_picnic(&"bun")


func _gingerbread_to_picnic() -> bool:
	var bake := _m(&"BakeryStall")
	# Wait in front of the stall, off to one side, for her to go back to the handcart.
	# Well out of her sight, by the fountain: a villager who keeps the goose in view stops to
	# stare at it and never gets on with her round.
	await d.go_to(Vector3(-2.5, 0, 6.5), {run = true, timeout = 60.0})
	if not await d.wait_until(_at_step(&"baker", [6, 7, 0]), 120.0):
		_report(&"baker")
		return false
	var gb := _nearest(&"gingerbread_man", bake + Vector3(0.5, 0, -0.8))
	if gb == null:
		return false
	if not await d.grab(gb, _holding(&"gingerbread_man"), {run = true}):
		return false
	return await _deliver_to_picnic(&"gingerbread_man")


func _turnip_to_basket() -> bool:
	var stall := _m(&"GrocerStall")
	await d.go_to(stall + Vector3(-3.5, 0, -2.5), {run = true, timeout = 60.0})
	if not await d.wait_until(_shopper_browsing([3]), 150.0):
		return false
	var turnip := _nearest(&"turnip", d.goose.global_position)
	if turnip == null:
		return false
	if not await d.grab(turnip, _holding(&"turnip"), {run = true}):
		return false
	var basket := _basket()
	await d.go_to(basket.global_position, {run = true, tolerance = 0.5, timeout = 4.0})
	if not _holding(&"turnip").call():
		return false
	await d.face(basket.global_position)
	await d.drop()
	return await d.wait_until(_done(&"market_04_turnip_basket"), 3.0)


func _chestnuts_to_picnic() -> bool:
	# She browses the knitwear facing the stall: wait off to her left, behind her line of
	# sight (a villager who keeps the goose in view stops to stare and never moves on), then
	# creep up behind her to the basket.
	var knit := _spot("BrowseKnit")
	await d.go_to(knit + Vector3(-5.0, 0, 4.0), {run = true, timeout = 60.0})
	if not await d.wait_until(_shopper_browsing([5]), 150.0):
		_report(&"shopper")
		return false
	var bag := _nearest(&"chestnut_bag", _basket().global_position)
	if bag == null:
		return false
	# Behind her as she actually stands (she turns to look at whatever caught her eye).
	var shopper := _villager(&"shopper")
	var back := shopper.global_basis.z
	back.y = 0.0
	back = back.normalized()
	await d.go_to(bag.global_position + back * 1.2, {sneak = true, timeout = 15.0})
	if not _shopper_browsing([5]).call() or shopper.sees_goose():
		return false
	if not await d.grab(bag, _holding(&"chestnut_bag"), {sneak = true, stand = 0.4}):
		return false
	# She misses it at once and looks round for it: creep back out of arm's reach before
	# breaking into a run for the bench, which she chases only briefly.
	var right := shopper.global_basis.x
	right.y = 0.0
	await d.go_to(bag.global_position + (back + right.normalized()).normalized() * 2.2, {sneak = true, timeout = 4.0})
	return await _deliver_to_picnic(&"chestnut_bag")


func _lift_latch() -> bool:
	var latch: Interactable = level.interactables[&"hill_latch"]
	await d.go_to(latch.global_position + Vector3(0, 0, 1.4), {run = true, timeout = 60.0})
	return await d.grab(latch, func() -> bool: return not latch.enabled and not level.get(&"_latched"))


func _sledge_through_gate() -> bool:
	var sledge: Item = level.items[&"sledge"]
	# It is the shopper's: wait well out of her sight, north-east by the crates, for her to
	# head off across the square to the knitwear stall, then run for it.
	await d.go_to(Vector3(18.5, 0, -8.5), {run = true, timeout = 60.0})
	var shopper := _villager(&"shopper")
	if not await d.wait_until(func() -> bool:
			return shopper.state_name() == &"routine" and shopper.runner.index == 5, 150.0):
		_report(&"shopper")
		return false
	await d.go_to(sledge.global_position + Vector3(-0.2, 0, -1.4), {run = true, timeout = 20.0})
	if not await d.grab(sledge, _holding(&"sledge"), {run = true}):
		return false
	var beyond := _m(&"HillBeyond")
	await d.go_to(_m(&"HillGate") + Vector3(0, 0, 2.0), {run = true, timeout = 40.0})
	await d.go_to(beyond + Vector3(0, 0, -0.9), {run = true, tolerance = 0.3, timeout = 10.0})
	if not _holding(&"sledge").call():
		return false
	await d.drop()
	# Squeeze past it and back through the arch.
	await d.go_to(_m(&"HillGate") + Vector3(0.6, 0, 3.0), {timeout = 10.0})
	# The heavy sledge can take a few seconds to come to rest on the snow.
	return await d.wait_until(_done(&"market_08_final_sledge"), 10.0)
