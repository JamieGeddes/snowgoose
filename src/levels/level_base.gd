class_name LevelBase
extends Node3D
## Shared plumbing for every level scene. A level is a scene whose root runs a script that
## extends LevelBase and holds three children: the static world (a Node3D whose script has
## `marker(name) -> Transform3D` reading `Markers/<name>`), `Goose` (goose.tscn) and
## `GooseCamera` (goose_camera.tscn). The subclass places everything else.
##
## Subclass contract (see src/levels/01_pond/pond_level.gd for a full example):
##   Required overrides
##     _level_id() -> StringName          e.g. &"market"; matches TaskDef.level_id and Game's order
##     _final_task_id() -> StringName     the level's is_final TaskDef id
##     _build_level() -> void             spots, props, items, interactables, villagers, gate, exits
##   Optional overrides
##     _world_path() -> NodePath          world node, default ^"World" (the pond uses ^"PondWorld")
##     _build_zones() -> void             zones; runs two physics frames after _ready so bodies
##                                        teleported to their start are never reported inside one
##     _entry_transform(entry) -> Transform3D  where the goose appears. Default: marker
##                                        "GooseSpawn" for &"start", else the marker named
##                                        entry.to_pascal_case() (&"from_pond" -> "FromPond"),
##                                        falling back to "GooseSpawn"
##     _level_physics(delta) -> void      per-physics-frame level logic (runs before the safety net)
##     _on_fact(fact_name, data) -> void  level reactions to Events.fact
##     _on_item_consumed(item) -> void    default: item.restore() after RESTORE_DELAY seconds
##     _villager_fixes(target_id, it)     a villager reached an interactable they went to answer
##                                        (responds_to), e.g. turn a sign back
##     _animate_gate(instant) -> void     default: drop the lock visual and swing the leaf
##     _celebrate_position() -> Vector3   confetti spot; default marker "GateSpot", else the leaf
##     _dev_dump_extra() -> String        extra line for --dev-log
##   Helpers (call from _build_level / _build_zones)
##     spot(n) -> Node3D                  a spot made by _spot
##     marker(n) -> Transform3D, mpos(n) -> Vector3, has_marker(n) -> bool   world markers
##     yaw_towards(from, to) -> float     (static) yaw that points -Z from `from` at `to`
##     _spot(n, pos, yaw := 0.0) -> Marker3D         gameplay marker under Spots/
##     _decor(glb, pos, yaw := 0.0, solid := false, n := "") -> Node3D
##                                        prop from assets/props/<glb>.glb; solid adds a box collider
##     _item(id, glb, pos, opts := {}) -> Item
##                                        opts: name, owner, worn_by, mass, carry_offset, yaw, pinned
##                                        (pinned: frozen and re-hung at home, e.g. keys on a hook)
##     _setup_interactable(it, id, prompt, pos) -> void   names it, adds a 0.25 m sphere, registers
##     _zone(id, shape, pos, consumes := false) -> Zone
##     _step(action, target, duration := 2.0, animation := &"idle", speed := 0.0) -> RoutineStep
##                                        target is a path from the level root, e.g. "Spots/Bench"
##     _villager(id, glb, pos, yaw, routine, cfg) -> Villager
##                                        glb from assets/villagers/; cfg: walk, run, carry, extra
##                                        (extra: any Villager property, e.g. responds_to)
##     setup_gate(leaf, lock_visual, target_id := &"", open_yaw := deg_to_rad(105.0)) -> void
##                                        the gate opened by the final task; target_id is an
##                                        interactable enabled only while the final task is visible
##                                        and not done
##     open_gate(instant) / is_gate_open()
##     add_exit(to_level, pos, size, yaw := 0.0, gated := true, entry := &"") -> Area3D
##                                        walking the goose in asks Game to travel (via
##                                        Events.travel_requested); gated exits only work once the
##                                        gate is open; entry defaults to &"from_<this level>"
##     _wobble(node, amount), _thud(villager)   small reactions
##   Members tests and other code read: world, goose, goose_camera, items, villagers,
##   interactables, zones (dictionaries keyed by id).
##
## Handled here: progress reset for --dev-fresh, goose placement at the arrival entry with a fade
## in, shadow trimming (world children with meta "far" stop casting), HUD, villager reaction
## bubbles, putting answered interactables right, worn items startling their wearer, the
## out-of-world safety net, pinned items, the gate lock, opening and celebration on
## Events.level_completed (and instantly on load once the level is complete), and --dev-* options.

const PROPS := "res://assets/props/"
const VILLAGERS := "res://assets/villagers/"
const HUD_SCENE := "res://src/ui/hud.tscn"
## Sun shadow range (m) from the camera. The follow camera sits ~2.5 m behind the goose.
const SHADOW_DISTANCE := 32.0
## Seconds before an item lost out of the level turns up at home again (default consume handling).
const RESTORE_DELAY := 12.0
## Items below this height have fallen out of the world and go home.
const LOST_Y := -4.0
## Seconds of the sky-coloured fade when a level appears.
const FADE_IN_TIME := 0.6
const FADE_COLOUR := Color("#BFE3F5")

const BUBBLES := {
	&"noticing": ["?", Color("#E3B341")],
	&"searching": ["?", Color("#E3B341")],
	&"chasing": ["!", Color("#C4553F")],
	&"shooing": ["!", Color("#C4553F")],
	&"startled": ["!!", Color("#C4553F")],
	&"fallen": ["*", Color("#7A4B7A")],
	&"retrieving": ["!", Color("#E3B341")],
}

var world: Node3D
var goose: Goose
var goose_camera: GooseCamera

var items: Dictionary = {}          # item_id -> Item (first of that id)
var villagers: Dictionary = {}      # npc_id -> Villager
var interactables: Dictionary = {}  # target_id -> Interactable
var zones: Dictionary = {}          # zone_id -> Zone
var exits: Array[Area3D] = []
## The entry the goose was placed at (&"start", &"from_market", ...).
var entry: StringName = &"start"

var _spots: Node3D
var _props: Node3D
var _items_root: Node3D
var _pinned: Array[Item] = []
var _respond_targets: Dictionary = {}  # npc_id -> target being answered
var _bubbles: Dictionary = {}          # npc_id -> Label3D

var _gate_leaf: Node3D
var _gate_lock: Node3D
var _gate_target: StringName = &""
var _gate_open_yaw := deg_to_rad(105.0)
var _gate_open := false


# --- virtuals -------------------------------------------------------------------------------

func _level_id() -> StringName:
	push_error("LevelBase: %s does not override _level_id()" % name)
	return &""


func _final_task_id() -> StringName:
	return &""


func _world_path() -> NodePath:
	return ^"World"


func _build_level() -> void:
	pass


func _build_zones() -> void:
	pass


func _entry_transform(entry_id: StringName) -> Transform3D:
	var n := "GooseSpawn" if entry_id == &"start" else String(entry_id).to_pascal_case()
	if has_marker(n):
		return marker(n)
	if has_marker(&"GooseSpawn"):
		return marker(&"GooseSpawn")
	return goose.global_transform


func _level_physics(_delta: float) -> void:
	pass


func _on_fact(_fact_name: StringName, _data: Dictionary) -> void:
	pass


func _on_item_consumed(item: Item) -> void:
	await get_tree().create_timer(RESTORE_DELAY).timeout
	if is_instance_valid(item):
		item.restore()


func _villager_fixes(_target: StringName, _it: Interactable) -> void:
	pass


func _animate_gate(instant: bool) -> void:
	if _gate_leaf == null:
		return
	if instant:
		_gate_leaf.rotation.y = _gate_open_yaw
		if _gate_lock != null:
			_gate_lock.visible = false
		return
	var tw := create_tween()
	if _gate_lock != null:
		tw.tween_property(_gate_lock, "position:y", _gate_lock.position.y - 0.66, 0.4) \
				.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	tw.tween_property(_gate_leaf, "rotation:y", _gate_open_yaw, 2.2) \
			.set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT).set_delay(0.3)


func _celebrate_position() -> Vector3:
	if has_marker(&"GateSpot"):
		return mpos(&"GateSpot")
	return _gate_leaf.global_position if _gate_leaf != null else goose.global_position


func _dev_dump_extra() -> String:
	return ""


# --- setup ----------------------------------------------------------------------------------

func _ready() -> void:
	if "--dev-fresh" in OS.get_cmdline_user_args():
		TaskManager.save_path = "user://dev_save.json"
		TaskManager.reset_progress()
		TaskManager.unlock_level(_level_id())  # so "Play" resumes the level being tried
	world = get_node(_world_path()) as Node3D
	goose = $Goose as Goose
	goose_camera = $GooseCamera as GooseCamera
	_spots = _group("Spots")
	_props = _group("Props")
	_items_root = _group("Items")
	_group("Interactables")
	_group("Zones")
	_group("Villagers")
	_place_goose(_arrival_entry())
	_trim_shadow_casters()
	_build_level()
	_build_hud()
	Events.fact.connect(_on_any_fact)
	Events.task_revealed.connect(_on_task_revealed)
	Events.level_completed.connect(_on_level_completed)
	_refresh_gate_lock()
	if TaskManager.is_level_complete(_level_id()):
		open_gate(true)
	_fade_in()
	_dev_options()
	# Zones go in once every body has settled at its start position: a body teleported on
	# its first frame can otherwise be reported inside a zone it never entered.
	await get_tree().physics_frame
	await get_tree().physics_frame
	_build_zones()


func _arrival_entry() -> StringName:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--dev-entry="):
			return StringName(arg.trim_prefix("--dev-entry="))
	return Game.arrival_entry


func _group(n: String) -> Node3D:
	var g := Node3D.new()
	g.name = n
	add_child(g)
	return g


func marker(n: StringName) -> Transform3D:
	return world.call(&"marker", n)


func mpos(n: StringName) -> Vector3:
	return marker(n).origin


func has_marker(n: StringName) -> bool:
	return world.get_node_or_null(NodePath("Markers/" + n)) != null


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


func spot(n: String) -> Node3D:
	return _spots.get_node(n) as Node3D


func _place_goose(entry_id: StringName) -> void:
	entry = entry_id
	var xf := _entry_transform(entry_id)
	goose.global_position = xf.origin
	goose.rotation.y = xf.basis.get_euler().y
	goose_camera.target = goose
	goose_camera.snap_behind()


func _fade_in() -> void:
	var layer := CanvasLayer.new()
	layer.name = "FadeIn"
	layer.layer = 60
	var rect := ColorRect.new()
	rect.color = FADE_COLOUR
	rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	layer.add_child(rect)
	add_child(layer)
	var tw := layer.create_tween()
	tw.tween_property(rect, "color:a", 0.0, FADE_IN_TIME).set_delay(0.1).set_ease(Tween.EASE_IN)
	tw.tween_callback(layer.queue_free)


## Shadow casting was two thirds of the 4K frame's draw calls. Background trees beyond the
## playable ring (world children with meta "far") cast shadows only onto distant snow nobody
## looks at, so they stop casting, and the sun's shadow range is trimmed to what the follow
## camera can see.
func _trim_shadow_casters() -> void:
	for group in world.get_children():
		for t in group.get_children():
			if t.get_meta("far", false):
				for mi in t.find_children("*", "GeometryInstance3D", true, false):
					(mi as GeometryInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	for l in world.find_children("*", "DirectionalLight3D", true, false):
		var sun := l as DirectionalLight3D
		sun.directional_shadow_max_distance = minf(sun.directional_shadow_max_distance, SHADOW_DISTANCE)


func _build_hud() -> void:
	if ResourceLoader.exists(HUD_SCENE):
		add_child((load(HUD_SCENE) as PackedScene).instantiate())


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


func _wobble(n: Node3D, amount: float) -> void:
	var tw := create_tween()
	var base := n.rotation.z
	tw.tween_property(n, "rotation:z", base + amount, 0.07)
	tw.tween_property(n, "rotation:z", base - amount, 0.1)
	tw.tween_property(n, "rotation:z", base, 0.08)


# --- zones and exits ------------------------------------------------------------------------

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


## A box trigger that sends the goose to `to_level`. With `gated` it does nothing until the
## gate is open. Game ignores the request if that level has no scene yet, so an exit towards
## an unbuilt level is safe.
func add_exit(to_level: StringName, pos: Vector3, size: Vector3, yaw := 0.0, gated := true,
		entry_id: StringName = &"") -> Area3D:
	var area := Area3D.new()
	area.name = "ExitTo" + String(to_level).to_pascal_case()
	area.collision_layer = 1 << 4  # zone
	area.collision_mask = 1 << 1   # goose
	area.monitorable = false
	var cs := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = size
	cs.shape = box
	area.add_child(cs)
	$Zones.add_child(area)
	area.global_position = pos
	area.rotation.y = yaw
	var arrive_as := entry_id if entry_id != &"" else StringName("from_" + String(_level_id()))
	area.body_entered.connect(func(body: Node3D) -> void:
		if body.is_in_group(&"goose") and (not gated or _gate_open):
			Events.travel_requested.emit(to_level, arrive_as))
	exits.append(area)
	return area


# --- villagers ------------------------------------------------------------------------------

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


func _physics_process(delta: float) -> void:
	_level_physics(delta)
	for node in _items_root.get_children():
		# Safety net: anything that slips through the ground goes home.
		var it := node as Item
		if it != null and not it.is_consumed and it.global_position.y < LOST_Y:
			it.return_home()
	for item in _pinned:
		# Hung items (keys on a hook) go back on their hook rather than dropping off it.
		if not item.freeze and not item.is_held() and not item.is_worn() and not item.is_consumed \
				and item.global_position.distance_to(item.home_transform.origin) < 0.05:
			item.freeze = true
			item.global_transform = item.home_transform


# --- reactions ------------------------------------------------------------------------------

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


func _on_any_fact(fact_name: StringName, data: Dictionary) -> void:
	if fact_name == &"npc_state" and StringName(str(data.get("state", ""))) == &"fallen":
		_thud(villagers.get(StringName(str(data.get("npc", "")))) as Villager)
	_on_fact(fact_name, data)


## A puff of snow where a villager lands.
func _thud(v: Villager) -> void:
	if v == null:
		return
	var p := CPUParticles3D.new()
	p.one_shot = true
	p.emitting = false  # a one-shot entering the tree emitting fires at the origin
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
	p.emitting = true
	get_tree().create_timer(1.5).timeout.connect(p.queue_free)


# --- the gate -------------------------------------------------------------------------------

## Registers the gate the final task opens. `lock_visual` (optional) drops away when it opens;
## `target_id` (optional) names an interactable usable only while the final task is visible and
## not yet done.
func setup_gate(leaf: Node3D, lock_visual: Node3D, target_id: StringName = &"", open_yaw := deg_to_rad(105.0)) -> void:
	_gate_leaf = leaf
	_gate_lock = lock_visual
	_gate_target = target_id
	_gate_open_yaw = open_yaw


func is_gate_open() -> bool:
	return _gate_open


func _on_task_revealed(task_id: StringName) -> void:
	if task_id == _final_task_id():
		_refresh_gate_lock()


func _refresh_gate_lock() -> void:
	var gate := interactables.get(_gate_target) as Interactable
	if gate == null:
		return
	var final_id := _final_task_id()
	gate.enabled = not _gate_open and TaskManager.tracker.is_visible(final_id) \
			and not TaskManager.is_task_complete(final_id)


func _on_level_completed(level_id: StringName) -> void:
	if level_id != _level_id():
		return
	open_gate(false)
	_celebrate()


func open_gate(instant: bool) -> void:
	if _gate_open:
		return
	_gate_open = true
	_refresh_gate_lock()
	if _gate_leaf != null:
		# The open leaf rests against the pillar; its collider would only snag the goose.
		for cs in _gate_leaf.find_children("*", "CollisionShape3D", true, false):
			(cs as CollisionShape3D).set_deferred(&"disabled", true)
	_animate_gate(instant)


func _celebrate() -> void:
	var p := CPUParticles3D.new()
	p.one_shot = true
	p.emitting = false  # placed first: entering the tree emitting fires at the origin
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
	p.global_position = _celebrate_position() + Vector3(0, 0.5, 0)
	p.emitting = true
	get_tree().create_timer(4.0).timeout.connect(p.queue_free)


# --- dev options ----------------------------------------------------------------------------

## Dev user args (after `--`): --dev-goose=x,z[,yaw_deg]  --dev-cam=x,y,z --dev-look=x,y,z [--dev-fov=50]
## --dev-entry=from_market (arrive as if travelling in; read in _ready)
## --dev-log (print facts, task events and villager states)  --dev-fresh (throwaway progress)
## --dev-timing (vsync off; print mean frame time every 240 frames)
## --dev-render-size=3840x2160 (render the gameplay camera offscreen at this size, for timing
## 4K on a smaller display; the HUD is not included)
## --dev-complete (fire level_completed after 1 s: gate, confetti, end card)
## --dev-shot=/abs/out.png [--dev-shot-frames=150] (with --dev-render-size: save the offscreen frame)
## --dev-scale=0.85 (3D render scale with FSR, not saved)
## --dev-disable=shadows,outline,probe,snow,fog,glow (switch features off to price them).
## --dev-todo (open the HUD's to-do list, for screenshots).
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
		var id := _level_id()
		get_tree().create_timer(1.0).timeout.connect(func() -> void: Events.level_completed.emit(id))
	if opts.has("todo"):
		for hud in get_children():
			if hud.has_method(&"set_note_open"):
				hud.call_deferred(&"set_note_open", true)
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
		Events.travel_requested.connect(func(id: StringName, e: StringName) -> void: print("TRAVEL ", id, " ", e))
		var t := Timer.new()
		t.wait_time = float(opts.get("log-every", "5"))
		t.autostart = true
		t.timeout.connect(_dev_dump)
		add_child(t)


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
	print("  goose pos=%v %s" % [goose.global_position.snapped(Vector3.ONE * 0.01), _dev_dump_extra()])
