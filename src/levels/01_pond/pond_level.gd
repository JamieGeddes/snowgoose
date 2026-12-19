extends LevelBase
## Level 1 "Frozen Pond" gameplay. pond_level.tscn holds the static world, the goose and its
## camera; this script places everything else at the world's markers: villagers with their
## routines, carriable items, interactables, zones, the market gate and small readability
## touches (the fisher's rod, dressing the snowman, ripples at the fishing hole). Shared level
## plumbing lives in LevelBase (src/levels/level_base.gd).
##
## Ids (shared with the task defs in src/tasks/defs/pond):
##   zones: pond_ice, nest, fishing_hole, snowman, hut (keeper's protected zone)
##   items: fish, flask, carrot, flat_cap, earmuffs, keys (+ mug, log: loose clutter)
##   targets: hut_sign (open/closed), radio, service_bell, market_gate (needs keys)
##   npcs: fisher, skater, hut_keeper
## Entries: &"start" (the nest), &"from_market" (just inside the north gate).
## Exit: beyond the north gate to &"market", once the gate is open.

const LEVEL_ID := &"pond"
const FINAL_TASK := &"pond_08_final_gate"

const ICE_Y := -0.25
const POND_C := Vector2(0.0, -2.0)
const POND_R := Vector2(13.0, 10.0)
## Scale of the cap and earmuffs when dressing the snowman (its head is bigger than a person's).
const SNOWMAN_SCALE := 1.5
## Items the goose drops within this distance of the fishing hole fall in.
const HOLE_FUNNEL_RADIUS := 0.75

## Skater speeds (m/s) matched to her skate/run/walk animations.
const SKATER_LAP := 3.1
const SKATER_ICE_RUN := 3.1
const SKATER_ICE_WALK := 1.2
const SKATER_SNOW_RUN := 1.4
const SKATER_SNOW_WALK := 0.8

const RADIO_STATIONS: PackedStringArray = ["folk", "brass_band", "shipping_forecast"]

var _rod: Node3D


func _level_id() -> StringName:
	return LEVEL_ID


func _final_task_id() -> StringName:
	return FINAL_TASK


func _world_path() -> NodePath:
	return ^"PondWorld"


func _build_level() -> void:
	_build_spots()
	_build_fisher_camp()
	_build_hut()
	_build_gate()
	_build_clutter()
	_build_villagers()


## The nest faces the pond so the first view is the whole level; arriving from the market the
## goose stands just inside the gate, facing the pond.
func _entry_transform(entry_id: StringName) -> Transform3D:
	if entry_id == &"from_market":
		return marker(&"GateSpot")
	var spawn := mpos(&"GooseSpawn")
	return Transform3D(Basis(Vector3.UP, yaw_towards(spawn, Vector3(POND_C.x, 0, POND_C.y))), spawn)


# --- spots (gameplay markers that the art world does not provide) ---------------------------

func _build_spots() -> void:
	var hole := mpos(&"FishingHole")
	var stool := mpos(&"FisherStool")
	_spot("FisherSit", stool, yaw_towards(stool, hole))
	# Bucket and the day's catch sit behind the fisher's right shoulder, out of his sight.
	_spot("FishBucket", stool + Vector3(2.0, 0, 0.9))
	_spot("FisherBucketSide", stool + Vector3(1.4, 0, 1.25))
	_spot("FisherFlaskSide", mpos(&"FisherFlask") + Vector3(0.35, 0, 0.45))
	_spot("Radio", hole + Vector3(5.1, 0, 3.25))
	_spot("HoleEdge", hole + Vector3(0.9, 0, 0.2))
	var counter := mpos(&"HutCounter")
	_spot("KeeperCounter", counter, yaw_towards(counter, counter + Vector3(-1, 0, 0)))
	_spot("KeeperStove", mpos(&"HutInside") + Vector3(0.6, 0, 0.4))
	_spot("KeeperBench", mpos(&"MugSpot2") + Vector3(-0.2, 0, -0.75))
	_spot("KeeperWoodpile", mpos(&"Woodpile") + Vector3(-0.5, 0, 0.2))
	_spot("KeeperDoorOut", mpos(&"HutDoor") + Vector3(0, 0, 1.0))
	_spot("KeeperDoorIn", mpos(&"HutDoor") + Vector3(-0.1, 0, -0.9))
	# Round the front of the hut to the woodpile (the back is cluttered with crates).
	_spot("KeeperSouthWest", Vector3(16.0, 0, 3.0))
	_spot("KeeperNorthWest", Vector3(16.0, 0, -3.6))
	_spot("SkaterRest", mpos(&"SkaterLap1") + Vector3(0.6, 0, 0))
	# Bell on an upturned crate at the counter's north end, for customers (and geese).
	_spot("BellCrate", Vector3(17.15, 0.0, -1.75))
	_spot("Sign", Vector3(17.66, 0.5, -0.55))



# --- props and items ------------------------------------------------------------------------

func _build_fisher_camp() -> void:
	var hole := mpos(&"FishingHole")
	var stool_xf := marker(&"FisherStool")
	# The stool is decoration only: the seated fisher's own collider rests on the ice.
	_decor("stool", stool_xf.origin, spot("FisherSit").rotation.y, false, "Stool")
	var bucket := spot("FishBucket").global_position
	_decor("bucket_fish", bucket, 0.4, true, "FishBucket")
	# A goose-only lid over the hole: the goose walks over it, dropped items fall through.
	var lid := StaticBody3D.new()
	lid.name = "HoleGooseLid"
	lid.collision_layer = 1 << 2  # npc layer: only the goose collides with it
	lid.collision_mask = 0
	var lcs := CollisionShape3D.new()
	var cyl := CylinderShape3D.new()
	cyl.radius = 0.5
	cyl.height = 0.1
	lcs.shape = cyl
	lid.add_child(lcs)
	_props.add_child(lid)
	lid.global_position = hole + Vector3(0, -0.05, 0)

	_item(&"fish", "fish", bucket + Vector3(-0.2, 0.05, 0.45),
		{owner = &"fisher", yaw = 0.6, carry_offset = Vector3(0, -0.05, 0)})
	_item(&"flask", "flask", mpos(&"FisherFlask") + Vector3(0, 0.02, 0),
		{owner = &"fisher", carry_offset = Vector3(0, -0.13, 0)})
	_item(&"flat_cap", "flat_cap", Vector3.ZERO, {owner = &"fisher", worn_by = &"fisher", mass = 0.2})

	var radio := ToggleInteractable.new()
	_setup_interactable(radio, &"radio", "Retune", spot("Radio").global_position + Vector3(0, 0.25, 0))
	radio.states = RADIO_STATIONS
	var radio_model := _decor("radio", spot("Radio").global_position, yaw_towards(spot("Radio").global_position,
		stool_xf.origin) + PI, true, "RadioBody")
	radio.state_changed.connect(func(_s: StringName) -> void: _wobble(radio_model, 0.08))

	# The rod lives in the fisher's hand while he sits, otherwise it lies on the ice.
	_rod = (load(PROPS + "fishing_rod.glb") as PackedScene).instantiate()
	_rod.name = "FishingRod"
	Toon.apply(_rod)
	_props.add_child(_rod)
	_lay_rod_down()


func _lay_rod_down() -> void:
	if _rod.get_parent() != _props:
		_rod.reparent(_props, false)
	var xf := marker(&"FisherRod")
	_rod.global_transform = Transform3D(Basis(Vector3.UP, xf.basis.get_euler().y), xf.origin + Vector3(0, 0.03, 0))


func _build_hut() -> void:
	# Keys hang on the hook inside, low enough for a stretching goose (reach 1.38 m).
	var hook := mpos(&"KeysHook")
	var hook_yaw := marker(&"KeysHook").basis.get_euler().y
	var keys_pos := Vector3(hook.x, 1.24, hook.z) + Vector3(0.06, 0, 0)
	var keys := _item(&"keys", "key_ring", keys_pos, {owner = &"hut_keeper", pinned = true, mass = 0.15})
	# Hang the ring vertically against the wall.
	keys.rotation = Vector3(0, hook_yaw, PI * 0.5)
	keys.home_transform = keys.global_transform
	var peg := MeshInstance3D.new()
	var pm := CylinderMesh.new()
	pm.top_radius = 0.012
	pm.bottom_radius = 0.012
	pm.height = 0.1
	peg.mesh = pm
	peg.material_override = Toon.make_material(Color("#E3B341"))
	_props.add_child(peg)
	peg.global_position = keys_pos + Vector3(0.0, 0.1, 0)
	peg.rotation = Vector3(0, 0, PI * 0.5)

	# Carrots are stock, not the keeper's own: nobody chases a goose for one.
	_item(&"carrot", "carrot", mpos(&"CarrotSpot") + Vector3(0, 0.05, 0), {yaw = 0.3})
	_item(&"marshmallow_jar", "marshmallow_jar", mpos(&"MarshmallowJar") + Vector3(0, 0.02, 0), {name = "MarshmallowJar"})
	_item(&"mug", "mug", mpos(&"MugSpot1") + Vector3(0, 0.02, 0), {name = "MugCounter"})
	_item(&"mug", "mug", mpos(&"MugSpot2") + Vector3(0, 0.02, 0), {name = "MugBench1", yaw = 1.0})
	_item(&"mug", "mug", mpos(&"MugSpot2") + Vector3(0.35, 0.02, 0.1), {name = "MugBench2", yaw = 2.3})

	# Service bell on an upturned crate in front of the counter.
	var crate_pos := spot("BellCrate").global_position
	_decor("crate", crate_pos, 0.2, true, "BellCrate")
	var bell_pos := crate_pos + Vector3(0, 0.49, 0)
	_decor("service_bell", bell_pos, 0.0, false, "ServiceBell")
	var bell := Interactable.new()
	_setup_interactable(bell, &"service_bell", "Ring", bell_pos + Vector3(0, 0.05, 0))
	bell.cooldown = 1.0

	# OPEN/CLOSED sign hanging on the counter front, turned by a peck.
	var sign_pos := spot("Sign").global_position
	var sign_model := _decor("hut_sign", sign_pos, deg_to_rad(-90.0), false, "HutSignBoard")
	var sign := ToggleInteractable.new()
	_setup_interactable(sign, &"hut_sign", "Flip sign", sign_pos + Vector3(-0.05, 0.23, 0))
	sign.states = ["open", "closed"]
	sign.state_changed.connect(func(s: StringName) -> void:
		var yaw := deg_to_rad(-90.0) + (PI if s == &"closed" else 0.0)
		create_tween().tween_property(sign_model, "rotation:y", yaw, 0.35).set_trans(Tween.TRANS_BACK))



func _build_gate() -> void:
	var lock_pos := mpos(&"GateLock")
	var padlock := _decor("padlock", lock_pos + Vector3(0, -0.12, 0.04), 0.0, false, "Padlock")
	var gate := Interactable.new()
	gate.required_item_id = &"keys"
	_setup_interactable(gate, &"market_gate", "Unlock", lock_pos + Vector3(0, -0.1, 0.1))
	gate.used.connect(_on_gate_used)
	setup_gate(world.get_node("Structures/GateLeaf") as Node3D, padlock, &"market_gate")
	# Stepping into the open gateway goes on to the market. The trigger fills the gate mouth
	# (the boundary wall stands just beyond it), clear of the from_market arrival at GateSpot.
	add_exit(&"market", mpos(&"GateSpot") + Vector3(0, 1.0, -1.15), Vector3(2.6, 2.0, 0.9))


func _build_clutter() -> void:
	# Logs by the woodpile: handy for tripping a skater.
	var logs := mpos(&"LogSpot")
	_item(&"log", "log", logs + Vector3(0, 0.05, 0), {name = "Log1", yaw = 0.4, mass = 1.0})
	_item(&"log", "log", logs + Vector3(0.5, 0.05, 0.3), {name = "Log2", yaw = 1.9, mass = 1.0})



# --- zones --------------------------------------------------------------------------------

func _build_zones() -> void:
	# Pond ice: an elliptical prism slightly inside the shoreline.
	var pts := PackedVector3Array()
	for i in 32:
		var a := TAU * i / 32.0
		var p := Vector2(cos(a) * POND_R.x, sin(a) * POND_R.y) * 1.05
		pts.append(Vector3(p.x, -0.3, p.y))
		pts.append(Vector3(p.x, 0.35, p.y))
	var ice := ConvexPolygonShape3D.new()
	ice.points = pts
	_zone(&"pond_ice", ice, Vector3(POND_C.x, ICE_Y, POND_C.y))

	var nest := BoxShape3D.new()
	nest.size = Vector3(1.5, 1.4, 1.5)
	_zone(&"nest", nest, mpos(&"Nest") + Vector3(0, 0.5, 0))

	# Only below the ice surface: items resting beside the hole do not count.
	var hole := CylinderShape3D.new()
	hole.radius = 0.42
	hole.height = 0.75
	var hz := _zone(&"fishing_hole", hole, mpos(&"FishingHole") + Vector3(0, -0.43, 0), true)
	hz.item_settled.connect(func(item: Item) -> void: _ripple(item.global_position))

	var snowman := BoxShape3D.new()
	snowman.size = Vector3(2.6, 2.8, 2.6)
	var sz := _zone(&"snowman", snowman, mpos(&"SnowmanSpot") + Vector3(0, 1.3, 0))
	sz.item_settled.connect(_dress_snowman)

	var hut := BoxShape3D.new()
	hut.size = Vector3(2.7, 2.2, 3.9)
	_zone(&"hut", hut, mpos(&"HutInside") + Vector3(0.25, 1.0, 0.35))


func _ripple(pos: Vector3) -> void:
	var p := CPUParticles3D.new()
	p.one_shot = true
	p.emitting = true
	p.amount = 18
	p.lifetime = 0.7
	p.explosiveness = 0.9
	p.direction = Vector3.UP
	p.spread = 35.0
	p.initial_velocity_min = 1.2
	p.initial_velocity_max = 2.0
	var m := SphereMesh.new()
	m.radius = 0.025
	m.height = 0.05
	m.material = Toon.make_material(Color("#A9D8E8"), false, false)
	p.mesh = m
	add_child(p)
	p.global_position = Vector3(pos.x, ICE_Y, pos.z)
	get_tree().create_timer(1.5).timeout.connect(p.queue_free)


## Snaps a carrot, cap or earmuffs left by the snowman onto its face or head.
func _dress_snowman(item: Item) -> void:
	var where: StringName
	match item.item_id:
		&"carrot": where = &"SnowmanNose"
		&"flat_cap": where = &"SnowmanHead"
		&"earmuffs": where = &"SnowmanEars"
		_: return
	var xf := marker(where)
	item.freeze_mode = RigidBody3D.FREEZE_MODE_STATIC
	item.freeze = true
	var model := item.get_node("Model") as Node3D
	var target := xf
	if item.item_id == &"carrot":
		# Carrot points out of the face: its length runs along +X.
		target = Transform3D(xf.basis * Basis(Vector3.UP, PI * 0.5), xf.origin)
		model.scale = Vector3.ONE
	else:
		model.scale = Vector3.ONE * SNOWMAN_SCALE
		target = Transform3D(xf.basis * Basis(Vector3.UP, PI), xf.origin)
	var tw := create_tween()
	tw.tween_property(item, "global_transform", target, 0.25).set_trans(Tween.TRANS_QUAD)
	item.picked_up.connect(func(_by: StringName) -> void: model.scale = Vector3.ONE, CONNECT_ONE_SHOT)



# --- villagers ----------------------------------------------------------------------------

func _build_villagers() -> void:
	var A := RoutineStep.Action
	var W := "PondWorld/Markers/"
	var S := "Spots/"
	# Fisher: mostly sits facing the hole; now and then checks the bucket, drinks from the
	# flask and fiddles with the radio. Each trip is a short window for a sneaky goose.
	var fisher: Array[RoutineStep] = [
		_step(A.SIT, S + "FisherSit", 22.0),
		_step(A.ANIMATE, S + "FisherBucketSide", 3.0, &"reach"),
		_step(A.SIT, S + "FisherSit", 18.0),
		_step(A.ANIMATE, S + "FisherFlaskSide", 3.5, &"reach"),
		_step(A.SIT, S + "FisherSit", 20.0),
		_step(A.USE, "Interactables/Radio"),
		_step(A.ANIMATE, S + "Radio", 2.5, &"look_around"),
		_step(A.SIT, S + "FisherSit", 16.0),
		_step(A.ANIMATE, S + "HoleEdge", 4.0, &"look_around"),
	]
	var fv := _villager(&"fisher", "fisher", spot("FisherSit").global_position, spot("FisherSit").rotation.y, fisher,
		{walk = 0.9, run = 2.3, extra = {responds_to = [&"radio"]}})
	# Old eyes and old legs: he sees less far and gives up a chase sooner than the others.
	fv.perception.sight_range = 10.0
	fv.brain.chase_max_time = 8.0
	fv.brain.chase_rest_time = 12.0

	# Skater: laps the pond fast; a pause to catch her breath each lap.
	var skater: Array[RoutineStep] = []
	for i in range(1, 7):
		skater.append(_step(A.GO_TO, W + "SkaterLap%d" % i, 0.0, &"idle", SKATER_LAP))
	skater.append(_step(A.GO_TO, W + "SkaterLap1", 0.0, &"idle", SKATER_LAP))
	for i in range(2, 7):
		skater.append(_step(A.GO_TO, W + "SkaterLap%d" % i, 0.0, &"idle", SKATER_LAP))
	skater.append(_step(A.ANIMATE, S + "SkaterRest", 5.0, &"look_around"))
	var lap1 := marker(&"SkaterLap1")
	_villager(&"skater", "skater", lap1.origin, lap1.basis.get_euler().y + PI, skater,
		{walk = 1.2, run = 3.1, extra = {move_animation = &"skate", can_fall = true, fall_speed = 2.4,
			startle_radius = 3.2}})
	# Sprawled a little longer than the default: time for a goose to nab the earmuffs.
	(villagers[&"skater"] as Villager).brain.fall_time = 3.2
	_item(&"earmuffs", "earmuffs", Vector3.ZERO, {owner = &"skater", worn_by = &"skater", mass = 0.2})

	# Hut keeper: serves at the counter, tidies mugs from the bench, restocks wood, minds the
	# stove; answers the bell and turns the sign back to OPEN. Keys hang behind them.
	var keeper: Array[RoutineStep] = [
		_step(A.ANIMATE, S + "KeeperCounter", 12.0, &"idle"),
		_step(A.ANIMATE, S + "KeeperCounter", 2.5, &"reach"),
		_step(A.GO_TO, S + "KeeperDoorOut"),
		_step(A.ANIMATE, S + "KeeperBench", 4.0, &"reach"),
		_step(A.GO_TO, S + "KeeperDoorOut"),
		_step(A.GO_TO, S + "KeeperDoorIn"),
		_step(A.ANIMATE, S + "KeeperCounter", 10.0, &"idle"),
		_step(A.ANIMATE, S + "KeeperStove", 4.0, &"reach"),
		_step(A.ANIMATE, S + "KeeperCounter", 10.0, &"idle"),
		_step(A.GO_TO, S + "KeeperDoorOut"),
		_step(A.GO_TO, S + "KeeperSouthWest"),
		_step(A.GO_TO, S + "KeeperNorthWest"),
		_step(A.ANIMATE, S + "KeeperWoodpile", 5.0, &"reach"),
		_step(A.ANIMATE, S + "KeeperWoodpile", 2.0, &"look_around"),
		_step(A.GO_TO, S + "KeeperNorthWest"),
		_step(A.GO_TO, S + "KeeperSouthWest"),
		_step(A.GO_TO, S + "KeeperDoorOut"),
		_step(A.GO_TO, S + "KeeperDoorIn"),
	]
	var kc := spot("KeeperCounter")
	_villager(&"hut_keeper", "hut_keeper", kc.global_position, kc.rotation.y, keeper,
		{walk = 0.9, run = 2.4, extra = {protected_zones = [&"hut"], responds_to = [&"service_bell", &"hut_sign"]}})



func _level_physics(_delta: float) -> void:
	_update_rod()
	_update_skater_footing()


## In skates the skater is quick on the ice and totters on snow, so a goose that makes it
## to the bank with her earmuffs can get away.
func _update_skater_footing() -> void:
	var sk := villagers.get(&"skater") as Villager
	var ice := zones.get(&"pond_ice") as Zone
	if sk == null or ice == null:
		return
	var on_ice := sk in ice.npcs_inside()
	sk.run_speed = SKATER_ICE_RUN if on_ice else SKATER_SNOW_RUN
	sk.walk_speed = SKATER_ICE_WALK if on_ice else SKATER_SNOW_WALK


func _update_rod() -> void:
	var fisher := villagers.get(&"fisher") as Villager
	if fisher == null or _rod == null:
		return
	var sitting := fisher.state_name() == &"routine" and fisher.held_item == null \
			and fisher.anim != null and String(fisher.anim.current_animation).ends_with("sit") \
			and fisher.global_position.distance_to(spot("FisherSit").global_position) < 0.3
	var hand := fisher.get_hand_attach()
	if sitting and _rod.get_parent() != hand:
		_rod.reparent(hand, false)
		_rod.transform = Transform3D.IDENTITY
	elif not sitting and _rod.get_parent() == hand:
		_lay_rod_down()



# --- reactions ----------------------------------------------------------------------------

func _villager_fixes(target: StringName, it: Interactable) -> void:
	match target:
		&"hut_sign":
			(it as ToggleInteractable).set_state(&"open")
		&"radio":
			(it as ToggleInteractable).set_state(RADIO_STATIONS[0])



func _on_fact(fact_name: StringName, data: Dictionary) -> void:
	if fact_name == &"item_dropped" and StringName(str(data.get("by", ""))) == &"goose":
		_funnel_into_hole.call_deferred(StringName(str(data.get("item", ""))))


## Anything the goose lets go of right by the fishing hole goes down it: the beak is
## hard to line up over a 0.9 m hole from behind the goose.
func _funnel_into_hole(item_id: StringName) -> void:
	var hole := mpos(&"FishingHole")
	for item in _items_root.get_children():
		var it := item as Item
		if it == null or it.item_id != item_id or it.is_held() or it.is_worn() or it.is_consumed or it.freeze:
			continue
		var flat := Vector2(it.global_position.x - hole.x, it.global_position.z - hole.z)
		if flat.length() < HOLE_FUNNEL_RADIUS and it.global_position.y > hole.y - 0.1 \
				and it.linear_velocity.y > -3.0 and it.global_position.y < hole.y + 1.2:
			it.global_position = Vector3(hole.x, it.global_position.y, hole.z)
			it.linear_velocity = Vector3(0, minf(it.linear_velocity.y, 0.0), 0)



func _on_item_consumed(item: Item) -> void:
	_ripple(item.global_position)
	if item.item_id == &"flask":
		return  # that one is meant to stay down there
	super(item)


func _on_gate_used(by: StringName) -> void:
	if by != &"goose":
		return
	var keys := items.get(&"keys") as Item
	if keys != null and keys.is_held():
		goose.grab_or_drop()  # let go of the keys: they stay in the lock
		keys.consume()
	open_gate(false)


func _dev_dump_extra() -> String:
	return "rod parent=%s" % _rod.get_parent().name
