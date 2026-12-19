extends Node3D
## Level 1 "Frozen Pond" gameplay. pond_level.tscn holds the static world, the goose and its
## camera; this script places everything else at the world's markers: villagers with their
## routines, carriable items, interactables, zones, the market gate and small readability
## touches (reaction bubbles, the fisher's rod, dressing the snowman).
##
## Ids (shared with the task defs in src/tasks/defs/pond):
##   zones: pond_ice, nest, fishing_hole, snowman, hut (keeper's protected zone)
##   items: fish, flask, carrot, flat_cap, earmuffs, keys (+ mug, log: loose clutter)
##   targets: hut_sign (open/closed), radio, service_bell, market_gate (needs keys)
##   npcs: fisher, skater, hut_keeper

const LEVEL_ID := &"pond"
const FINAL_TASK := &"pond_08_final_gate"
const PROPS := "res://assets/props/"
const VILLAGERS := "res://assets/villagers/"
const HUD_SCENE := "res://src/ui/hud.tscn"

const ICE_Y := -0.25
const POND_C := Vector2(0.0, -2.0)
const POND_R := Vector2(13.0, 10.0)
## Scale of the cap and earmuffs when dressing the snowman (its head is bigger than a person's).
const SNOWMAN_SCALE := 1.5
## Seconds before an item lost down the fishing hole turns up at home again.
const RESTORE_DELAY := 12.0
## Items the goose drops within this distance of the fishing hole fall in.
const HOLE_FUNNEL_RADIUS := 0.75

## Sun shadow range (m) from the camera. The follow camera sits ~2.5 m behind the goose.
const SHADOW_DISTANCE := 32.0
## Skater speeds (m/s) matched to her skate/run/walk animations.
const SKATER_LAP := 3.1
const SKATER_ICE_RUN := 3.1
const SKATER_ICE_WALK := 1.2
const SKATER_SNOW_RUN := 1.4
const SKATER_SNOW_WALK := 0.8

const RADIO_STATIONS: PackedStringArray = ["folk", "brass_band", "shipping_forecast"]

@onready var world: Node3D = $PondWorld
@onready var goose: Goose = $Goose
@onready var goose_camera: GooseCamera = $GooseCamera

var items: Dictionary = {}          # item_id -> Item (first of that id)
var villagers: Dictionary = {}      # npc_id -> Villager
var interactables: Dictionary = {}  # target_id -> Interactable
var zones: Dictionary = {}          # zone_id -> Zone

var _spots: Node3D
var _props: Node3D
var _items_root: Node3D
var _rod: Node3D
var _gate_leaf: Node3D
var _padlock: Node3D
var _gate_open := false
var _pinned: Array[Item] = []
var _respond_targets: Dictionary = {}  # npc_id -> target being answered
var _bubbles: Dictionary = {}          # npc_id -> Label3D


func _ready() -> void:
	if "--dev-fresh" in OS.get_cmdline_user_args():
		TaskManager.save_path = "user://dev_save.json"
		TaskManager.reset_progress()
	_spots = _group("Spots")
	_props = _group("Props")
	_items_root = _group("Items")
	_group("Interactables")
	_group("Zones")
	_group("Villagers")
	_place_goose()
	_trim_shadow_casters()
	_build_spots()
	_build_fisher_camp()
	_build_hut()
	_build_gate()
	_build_clutter()
	_build_villagers()
	_build_hud()
	Events.fact.connect(_on_fact)
	Events.task_revealed.connect(_on_task_revealed)
	Events.level_completed.connect(_on_level_completed)
	_refresh_gate_lock()
	if TaskManager.is_level_complete(LEVEL_ID):
		_open_gate(true)
	_dev_options()
	# Zones go in once every body has settled at its start position: a body teleported on
	# its first frame can otherwise be reported inside a zone it never entered.
	await get_tree().physics_frame
	await get_tree().physics_frame
	_build_zones()


## Dev user args (after `--`): --dev-goose=x,z[,yaw_deg]  --dev-cam=x,y,z --dev-look=x,y,z [--dev-fov=50]
## --dev-log (print facts, task events and villager states)  --dev-fresh (throwaway progress)
## --dev-timing (vsync off; print mean frame time every 240 frames)
## --dev-render-size=3840x2160 (render the gameplay camera offscreen at this size, for timing
## 4K on a smaller display; the HUD is not included)
## --dev-complete (fire level_completed after 1 s: gate, confetti, end card)
## --dev-shot=/abs/out.png [--dev-shot-frames=150] (with --dev-render-size: save the offscreen frame)
## --dev-scale=0.85 (3D render scale with FSR, not saved)
## --dev-disable=shadows,outline,probe,snow,fog,glow (switch features off to price them).
func _dev_options() -> void:
	var opts := {}
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--dev-"):
			var kv := arg.trim_prefix("--dev-").split("=", true, 1)
			opts[kv[0]] = kv[1] if kv.size() > 1 else ""
	if opts.is_empty():
		return
	if opts.has("goose"):
		var p := (opts["goose"] as String).split_floats(",")
		var ray := PhysicsRayQueryParameters3D.create(Vector3(p[0], 10, p[1]), Vector3(p[0], -10, p[1]), 1)
		goose.global_position = Vector3(p[0], 0.3, p[1])
		await get_tree().physics_frame
		var hit := get_world_3d().direct_space_state.intersect_ray(ray)
		if not hit.is_empty():
			goose.global_position = hit.position + Vector3(0, 0.05, 0)
		if p.size() > 2:
			goose.rotation.y = deg_to_rad(p[2])
		goose_camera.snap_behind()
	if opts.has("cam"):
		var cam := Camera3D.new()
		cam.fov = float(opts.get("fov", "50"))
		add_child(cam)
		var c := (opts["cam"] as String).split_floats(",")
		var l := (opts.get("look", "0,0,0") as String).split_floats(",")
		cam.global_position = Vector3(c[0], c[1], c[2])
		cam.look_at(Vector3(l[0], l[1], l[2]))
		cam.current = true
	if opts.has("scale"):
		get_viewport().scaling_3d_scale = float(opts["scale"])
		get_viewport().scaling_3d_mode = Viewport.SCALING_3D_MODE_FSR
	if opts.has("render-size"):
		var wh := (opts["render-size"] as String).split("x")
		_dev_offscreen(Vector2i(int(wh[0]), int(wh[1])))
		if opts.has("shot"):
			_dev_offscreen_shot(opts["shot"], int(opts.get("shot-frames", "150")))
	if opts.has("complete"):
		get_tree().create_timer(1.0).timeout.connect(func() -> void: Events.level_completed.emit(LEVEL_ID))
	if opts.has("disable"):
		_dev_disable((opts["disable"] as String).split(","))
	if opts.has("timing"):
		DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
		Engine.max_fps = 0
		_dev_timing()
	if opts.has("log"):
		Events.fact.connect(func(n: StringName, d: Dictionary) -> void:
			if n != &"honk_heard":
				print("[%.1f] fact %s %s" % [Time.get_ticks_msec() / 1000.0, n, d]))
		Events.task_completed.connect(func(id: StringName) -> void: print("TASK ", id))
		Events.level_completed.connect(func(id: StringName) -> void: print("LEVEL COMPLETE ", id))
		var t := Timer.new()
		t.wait_time = float(opts.get("log-every", "5"))
		t.autostart = true
		t.timeout.connect(_dev_dump)
		add_child(t)


func _group(n: String) -> Node3D:
	var g := Node3D.new()
	g.name = n
	add_child(g)
	return g


func marker(n: StringName) -> Transform3D:
	return world.call(&"marker", n)


func mpos(n: StringName) -> Vector3:
	return marker(n).origin


# --- performance --------------------------------------------------------------------------

## Shadow casting was two thirds of the 4K frame's draw calls. Background pines beyond the
## playable ring (meta "far") cast shadows only onto distant snow nobody looks at, so they stop
## casting, and the sun's shadow range is trimmed to what the follow camera can see.
func _trim_shadow_casters() -> void:
	for t in world.get_node("Nature").get_children():
		if t.get_meta("far", false):
			for mi in t.find_children("*", "GeometryInstance3D", true, false):
				(mi as GeometryInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	for l in world.find_children("*", "DirectionalLight3D", true, false):
		var sun := l as DirectionalLight3D
		sun.directional_shadow_max_distance = minf(sun.directional_shadow_max_distance, SHADOW_DISTANCE)


# --- goose --------------------------------------------------------------------------------

func _place_goose() -> void:
	var spawn := mpos(&"GooseSpawn")
	goose.global_position = spawn
	# Face the pond so the first view is the whole level.
	var d := Vector3(POND_C.x, 0, POND_C.y) - spawn
	goose.rotation.y = atan2(-d.x, -d.z)
	goose_camera.target = goose
	goose_camera.snap_behind()


# --- spots (gameplay markers that the art world does not provide) ---------------------------

## Yaw that points a node's -Z (villager/goose forward) from `from` at `to`.
static func yaw_towards(from: Vector3, to: Vector3) -> float:
	var d := to - from
	return atan2(-d.x, -d.z)


func _spot(n: String, pos: Vector3, yaw := 0.0) -> Marker3D:
	var m := Marker3D.new()
	m.name = n
	_spots.add_child(m)
	m.global_position = pos
	m.rotation.y = yaw
	return m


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


func spot(n: String) -> Node3D:
	return _spots.get_node(n) as Node3D


# --- props and items ------------------------------------------------------------------------

func _decor(glb: String, pos: Vector3, yaw := 0.0, solid := false, n := "") -> Node3D:
	var model: Node3D = (load(PROPS + glb + ".glb") as PackedScene).instantiate()
	model.name = n if n != "" else glb.capitalize().replace(" ", "")
	if solid:
		var body := StaticBody3D.new()
		body.name = model.name
		model.name = "Model"
		body.collision_layer = 1
		body.collision_mask = 0
		body.add_child(model)
		var aabb := _model_aabb(model)
		var cs := CollisionShape3D.new()
		var box := BoxShape3D.new()
		box.size = aabb.size.max(Vector3.ONE * 0.05)
		cs.shape = box
		cs.position = aabb.get_center()
		body.add_child(cs)
		_props.add_child(body)
		body.global_position = pos
		body.rotation.y = yaw
		Toon.apply(model)
		return body
	_props.add_child(model)
	model.global_position = pos
	model.rotation.y = yaw
	Toon.apply(model)
	return model


## Creates an Item with a prop model, a box collider fitted to it and the toon look.
func _item(id: StringName, glb: String, pos: Vector3, opts := {}) -> Item:
	var item := Item.new()
	item.item_id = id
	item.name = String(opts.get("name", String(id).capitalize().replace(" ", "")))
	item.owner_npc = opts.get("owner", &"")
	item.worn_by_npc = opts.get("worn_by", &"")
	item.mass = opts.get("mass", 0.4)
	if opts.has("carry_offset"):
		item.carry_offset = opts["carry_offset"]
	var model: Node3D = (load(PROPS + glb + ".glb") as PackedScene).instantiate()
	model.name = "Model"
	item.add_child(model)
	var aabb := _model_aabb(model)
	var cs := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = aabb.size.max(Vector3.ONE * 0.1)
	cs.shape = box
	cs.position = aabb.get_center()
	item.add_child(cs)
	Toon.apply(model)
	item.position = pos
	item.rotation.y = opts.get("yaw", 0.0)
	_items_root.add_child(item)
	if opts.get("pinned", false):
		item.freeze = true
		_pinned.append(item)
	if not items.has(id):
		items[id] = item
	item.consumed.connect(_on_item_consumed.bind(item))
	if item.worn_by_npc != &"":
		item.released.connect(func(by: StringName) -> void: item.set_meta(&"released_by", by))
		item.picked_up.connect(_on_worn_picked_up.bind(item))
	return item


## A goose yanking something off a villager's head makes them jump: a readable "!!" and a
## moment's head start for the goose.
func _on_worn_picked_up(by: StringName, item: Item) -> void:
	var was_on: StringName = item.get_meta(&"released_by", &"")
	item.set_meta(&"released_by", &"")
	if by != &"goose" or was_on != item.worn_by_npc:
		return
	var v := villagers.get(was_on) as Villager
	if v != null and not v.state_name() in [&"fallen", &"getting_up", &"startled"]:
		v.brain.on_honk(0.0, 0.0)


static func _model_aabb(root: Node3D) -> AABB:
	var acc: Array = [null]
	_aabb_walk(root, Transform3D.IDENTITY, acc, true)
	return acc[0] if acc[0] != null else AABB(Vector3(-0.1, 0, -0.1), Vector3(0.2, 0.2, 0.2))


static func _aabb_walk(n: Node, xf: Transform3D, acc: Array, is_root: bool) -> void:
	var t := xf
	if n is Node3D and not is_root:
		t = xf * (n as Node3D).transform
	if n is MeshInstance3D and (n as MeshInstance3D).mesh != null:
		var a: AABB = t * (n as MeshInstance3D).mesh.get_aabb()
		acc[0] = a if acc[0] == null else (acc[0] as AABB).merge(a)
	for c in n.get_children():
		_aabb_walk(c, t, acc, false)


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


func _setup_interactable(it: Interactable, id: StringName, prompt: String, pos: Vector3) -> void:
	it.name = String(id).to_pascal_case()
	it.target_id = id
	it.prompt = prompt
	var cs := CollisionShape3D.new()
	var sphere := SphereShape3D.new()
	sphere.radius = 0.25
	cs.shape = sphere
	it.add_child(cs)
	$Interactables.add_child(it)
	it.global_position = pos
	interactables[id] = it


func _build_gate() -> void:
	_gate_leaf = world.get_node("Structures/GateLeaf") as Node3D
	var lock_pos := mpos(&"GateLock")
	_padlock = _decor("padlock", lock_pos + Vector3(0, -0.12, 0.04), 0.0, false, "Padlock")
	var gate := Interactable.new()
	gate.required_item_id = &"keys"
	_setup_interactable(gate, &"market_gate", "Unlock", lock_pos + Vector3(0, -0.1, 0.1))
	gate.used.connect(_on_gate_used)


func _build_clutter() -> void:
	# Logs by the woodpile: handy for tripping a skater.
	var logs := mpos(&"LogSpot")
	_item(&"log", "log", logs + Vector3(0, 0.05, 0), {name = "Log1", yaw = 0.4, mass = 1.0})
	_item(&"log", "log", logs + Vector3(0.5, 0.05, 0.3), {name = "Log2", yaw = 1.9, mass = 1.0})


func _wobble(n: Node3D, amount: float) -> void:
	var tw := create_tween()
	var base := n.rotation.z
	tw.tween_property(n, "rotation:z", base + amount, 0.07)
	tw.tween_property(n, "rotation:z", base - amount, 0.1)
	tw.tween_property(n, "rotation:z", base, 0.08)


# --- zones --------------------------------------------------------------------------------

func _zone(id: StringName, shape: Shape3D, pos: Vector3, consumes := false) -> Zone:
	var z := Zone.new()
	z.name = String(id).to_pascal_case() + "Zone"
	z.zone_id = id
	z.consumes_items = consumes
	var cs := CollisionShape3D.new()
	cs.shape = shape
	z.add_child(cs)
	$Zones.add_child(z)
	z.global_position = pos
	zones[id] = z
	return z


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

func _step(action: RoutineStep.Action, target: String, duration := 2.0, animation := &"idle", speed := 0.0) -> RoutineStep:
	var s := RoutineStep.new()
	s.action = action
	if target != "":
		s.target = NodePath("../../" + target)
	s.duration = duration
	s.animation = animation
	s.speed = speed
	return s


func _villager(id: StringName, glb: String, pos: Vector3, yaw: float, routine: Array[RoutineStep], cfg: Dictionary) -> Villager:
	var v := Villager.new()
	v.name = String(id).to_pascal_case()
	v.npc_id = id
	v.routine = routine
	v.walk_speed = cfg.walk
	v.run_speed = cfg.run
	v.carry_speed = cfg.get("carry", 0.8)
	for k: String in cfg.get("extra", {}):
		var value: Variant = cfg.extra[k]
		if value is Array:
			(v.get(k) as Array).assign(value)  # keep the export's typed array
		else:
			v.set(k, value)
	# Slimmer than the Villager default (0.3 m) so it fits the navmesh, baked for 0.25 m
	# agents: wider bodies snag on door frames and crate corners.
	var cs := CollisionShape3D.new()
	cs.name = "CollisionShape3D"
	var cap := CapsuleShape3D.new()
	cap.radius = 0.22
	cap.height = 1.7
	cs.shape = cap
	cs.position.y = 0.85
	v.add_child(cs)
	var model: Node3D = (load(VILLAGERS + glb + ".glb") as PackedScene).instantiate()
	model.name = "Model"
	v.add_child(model)
	Toon.apply(model)
	v.position = pos  # Villagers group sits at the origin
	v.rotation.y = yaw
	$Villagers.add_child(v)
	villagers[id] = v
	v.state_changed.connect(_on_villager_state.bind(v))
	_add_bubble(v)
	return v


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


func _physics_process(_delta: float) -> void:
	_update_rod()
	_update_skater_footing()
	for node in _items_root.get_children():
		# Safety net: anything that slips through the ground goes home.
		var it := node as Item
		if it != null and not it.is_consumed and it.global_position.y < -4.0:
			it.return_home()
	for item in _pinned:
		# Hung items (the keys) go back on their hook rather than dropping off it.
		if not item.freeze and not item.is_held() and not item.is_worn() and not item.is_consumed \
				and item.global_position.distance_to(item.home_transform.origin) < 0.05:
			item.freeze = true
			item.global_transform = item.home_transform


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

const BUBBLES := {
	&"noticing": ["?", Color("#E3B341")],
	&"searching": ["?", Color("#E3B341")],
	&"chasing": ["!", Color("#C4553F")],
	&"shooing": ["!", Color("#C4553F")],
	&"startled": ["!!", Color("#C4553F")],
	&"fallen": ["*", Color("#7A4B7A")],
	&"retrieving": ["!", Color("#E3B341")],
}


func _add_bubble(v: Villager) -> void:
	var l := Label3D.new()
	l.name = "ReactionBubble"
	l.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	l.no_depth_test = true
	l.fixed_size = false
	l.pixel_size = 0.006
	l.font_size = 96
	l.outline_size = 24
	l.outline_modulate = Color("#26222B")
	l.position = Vector3(0, 2.15, 0)
	l.visible = false
	v.add_child(l)
	_bubbles[v.npc_id] = l


func _on_villager_state(state: StringName, v: Villager) -> void:
	var l := _bubbles.get(v.npc_id) as Label3D
	if l != null:
		if BUBBLES.has(state):
			l.text = BUBBLES[state][0]
			l.modulate = BUBBLES[state][1]
			l.visible = true
			l.scale = Vector3.ONE * 0.4
			var tw := l.create_tween()
			tw.tween_property(l, "scale", Vector3.ONE, 0.18).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
		else:
			l.visible = false
	# Remember what a villager went to answer, and put it right when they get there.
	if state == &"responding":
		_respond_targets[v.npc_id] = v.brain.respond_target
	elif _respond_targets.has(v.npc_id):
		var target: StringName = _respond_targets[v.npc_id]
		_respond_targets.erase(v.npc_id)
		var it := interactables.get(target) as Interactable
		if it != null and v.global_position.distance_to(it.global_position) < 2.0:
			_villager_fixes(target, it)


func _villager_fixes(target: StringName, it: Interactable) -> void:
	match target:
		&"hut_sign":
			(it as ToggleInteractable).set_state(&"open")
		&"radio":
			(it as ToggleInteractable).set_state(RADIO_STATIONS[0])


# --- tasks and the gate -------------------------------------------------------------------

func _on_fact(fact_name: StringName, data: Dictionary) -> void:
	if fact_name == &"npc_state" and StringName(str(data.get("state", ""))) == &"fallen":
		_thud(villagers.get(StringName(str(data.get("npc", "")))) as Villager)
	elif fact_name == &"item_dropped" and StringName(str(data.get("by", ""))) == &"goose":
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


func _thud(v: Villager) -> void:
	if v == null:
		return
	var p := CPUParticles3D.new()
	p.one_shot = true
	p.emitting = true
	p.amount = 24
	p.lifetime = 0.6
	p.explosiveness = 1.0
	p.direction = Vector3.UP
	p.spread = 70.0
	p.initial_velocity_min = 1.0
	p.initial_velocity_max = 2.2
	var m := SphereMesh.new()
	m.radius = 0.03
	m.height = 0.06
	m.material = Toon.make_material(Color("#F4F7FB"), false, false)
	p.mesh = m
	add_child(p)
	p.global_position = v.global_position + Vector3(0, 0.15, 0)
	get_tree().create_timer(1.5).timeout.connect(p.queue_free)


func _on_item_consumed(item: Item) -> void:
	_ripple(item.global_position)
	if item.item_id == &"flask":
		return  # that one is meant to stay down there
	await get_tree().create_timer(RESTORE_DELAY).timeout
	if is_instance_valid(item):
		item.restore()


func _on_task_revealed(task_id: StringName) -> void:
	if task_id == FINAL_TASK:
		_refresh_gate_lock()


func _refresh_gate_lock() -> void:
	var gate := interactables.get(&"market_gate") as Interactable
	if gate == null:
		return
	gate.enabled = not _gate_open and TaskManager.tracker.is_visible(FINAL_TASK) \
			and not TaskManager.is_task_complete(FINAL_TASK)


func _on_gate_used(by: StringName) -> void:
	if by != &"goose":
		return
	var keys := items.get(&"keys") as Item
	if keys != null and keys.is_held():
		goose.grab_or_drop()  # let go of the keys: they stay in the lock
		keys.consume()
	_open_gate(false)


func _on_level_completed(level_id: StringName) -> void:
	if level_id != LEVEL_ID:
		return
	_open_gate(false)
	_celebrate()


func _open_gate(instant: bool) -> void:
	if _gate_open:
		return
	_gate_open = true
	_refresh_gate_lock()
	# The open leaf rests against the pillar; its collider would only snag the goose.
	for cs in _gate_leaf.find_children("*", "CollisionShape3D", true, false):
		(cs as CollisionShape3D).set_deferred(&"disabled", true)
	var open_yaw := deg_to_rad(105.0)
	if instant:
		_gate_leaf.rotation.y = open_yaw
		_padlock.visible = false
		return
	var tw := create_tween()
	tw.tween_property(_padlock, "position:y", _padlock.position.y - 0.66, 0.4).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	tw.tween_property(_gate_leaf, "rotation:y", open_yaw, 2.2).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT).set_delay(0.3)


func _celebrate() -> void:
	var p := CPUParticles3D.new()
	p.one_shot = true
	p.amount = 90
	p.lifetime = 2.4
	p.explosiveness = 0.85
	p.direction = Vector3.UP
	p.spread = 40.0
	p.gravity = Vector3(0, -4.0, 0)
	p.initial_velocity_min = 4.0
	p.initial_velocity_max = 6.5
	p.angular_velocity_min = -360.0
	p.angular_velocity_max = 360.0
	var m := QuadMesh.new()
	m.size = Vector2(0.08, 0.05)
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.vertex_color_use_as_albedo = true
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	m.material = mat
	p.mesh = m
	var g := Gradient.new()
	g.offsets = PackedFloat32Array([0.0, 0.25, 0.5, 0.75, 1.0])
	g.colors = PackedColorArray([Color("#4C9A3F"), Color("#E3B341"), Color("#C4553F"), Color("#2B6F8A"), Color("#7A4B7A")])
	p.color_initial_ramp = g
	add_child(p)
	p.global_position = mpos(&"GateSpot") + Vector3(0, 0.5, 0)
	p.emitting = true
	get_tree().create_timer(4.0).timeout.connect(p.queue_free)


func _build_hud() -> void:
	if ResourceLoader.exists(HUD_SCENE):
		add_child((load(HUD_SCENE) as PackedScene).instantiate())


var _dev_sub: SubViewport
var _dev_sub_cam: Camera3D


func _dev_offscreen(size: Vector2i) -> void:
	var root_vp := get_viewport()
	_dev_sub = SubViewport.new()
	_dev_sub.size = size
	_dev_sub.world_3d = root_vp.world_3d
	_dev_sub.msaa_3d = root_vp.msaa_3d
	_dev_sub.screen_space_aa = root_vp.screen_space_aa
	_dev_sub.scaling_3d_mode = root_vp.scaling_3d_mode
	_dev_sub.scaling_3d_scale = root_vp.scaling_3d_scale
	_dev_sub.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	_dev_sub_cam = Camera3D.new()
	_dev_sub.add_child(_dev_sub_cam)
	add_child(_dev_sub)
	_dev_sub_cam.current = true
	root_vp.disable_3d = true
	get_tree().process_frame.connect(func() -> void:
		var cam := goose_camera.camera
		_dev_sub_cam.global_transform = cam.global_transform
		_dev_sub_cam.fov = cam.fov
		_dev_sub_cam.near = cam.near
		_dev_sub_cam.far = cam.far)


func _dev_disable(features: PackedStringArray) -> void:
	for f in features:
		match f:
			"shadows":
				for l in find_children("*", "DirectionalLight3D", true, false):
					(l as DirectionalLight3D).shadow_enabled = false
			"outline":
				Toon.outline_material().set_shader_parameter("width_px", 0.0)
			"probe":
				for n in find_children("*", "ReflectionProbe", true, false):
					(n as Node3D).visible = false
			"snow":
				for n in find_children("*", "GPUParticles3D", true, false):
					(n as Node3D).visible = false
			"fog", "glow":
				for we in find_children("*", "WorldEnvironment", true, false):
					var env := (we as WorldEnvironment).environment
					if f == "fog":
						env.fog_enabled = false
					else:
						env.glow_enabled = false
	print("dev disabled: ", features)


func _dev_offscreen_shot(path: String, frames: int) -> void:
	for i in frames:
		await get_tree().process_frame
	await RenderingServer.frame_post_draw
	_dev_sub.get_texture().get_image().save_png(path)
	print("saved ", path)
	get_tree().quit()


func _dev_timing() -> void:
	await get_tree().create_timer(3.0).timeout
	while is_inside_tree():
		var t0 := Time.get_ticks_usec()
		for i in 240:
			await get_tree().process_frame
		var ms := (Time.get_ticks_usec() - t0) / 1000.0 / 240.0
		var vp: Viewport = _dev_sub if _dev_sub else get_viewport()
		print("TIMING render=%s scale=%.2f mean_frame_ms=%.2f fps=%.0f draw_calls=%d prims=%d" % [
			vp.get_visible_rect().size, vp.scaling_3d_scale, ms, 1000.0 / ms,
			RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME),
			RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_PRIMITIVES_IN_FRAME)])


func _dev_dump() -> void:
	for id: StringName in villagers:
		var v := villagers[id] as Villager
		print("  %s pos=%v state=%s step=%d anim=%s held=%s" % [id, v.global_position.snapped(Vector3.ONE * 0.01),
			v.state_name(), v.runner.index, v.anim.current_animation if v.anim else "-",
			v.held_item.item_id if v.held_item else "-"])
	print("  goose pos=%v rod parent=%s" % [goose.global_position.snapped(Vector3.ONE * 0.01), _rod.get_parent().name])
