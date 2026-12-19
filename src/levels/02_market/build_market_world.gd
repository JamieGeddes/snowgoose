extends SceneTree
## Generates res://src/levels/02_market/market_world.tscn (Level 2 static world) from the
## Blender assets: ground with cobbles, stone walls and gate arches, stalls, fountain and other
## furniture with colliders, drifts, pines beyond the walls, lights, markers and a baked navmesh.
## Run: godot --headless --path . -s res://src/levels/02_market/build_market_world.gd
## Re-run after changing layout or assets. Everything is deterministic.
##
## Layout (1 unit = 1 m, -Z north): walls enclose x in [-22, 22], z in [-18, 18]. The pond gate
## arch is in the south wall at x = 0, the hill gate arch in the north wall at x = 16. Fountain
## in the middle; bakery west, greengrocer east, knitwear north, brazier and bench south-east,
## market bell south-west. Market props have no colliders of their own, so they get shapes here.

const OUT := "res://src/levels/02_market/market_world.tscn"
const DIR := "res://src/levels/02_market/"
const PROPS := "res://assets/props/"
const ENV := "res://assets/environment/"

const HALF_X := 22.0
const HALF_Z := 18.0
const WALL_T := 0.5
const WALL_H := 4.0  # collider height: nobody hops these
const POND_GATE := Vector3(0.0, 0.0, 18.0)
const HILL_GATE := Vector3(16.0, 0.0, -18.0)
## Clear opening of wall_arch.
const ARCH_OPEN := 2.4
## Walkable pockets beyond each arch (how far past the wall line).
const POCKET_DEPTH := 4.0

const BAKERY := Vector3(-13.0, 0.0, -4.0)
const BAKERY_YAW := 90.0
const GROCER := Vector3(13.0, 0.0, -3.0)
const GROCER_YAW := -90.0
const KNIT := Vector3(-4.0, 0.0, -13.0)
const KNIT_YAW := 0.0
const FOUNTAIN := Vector3(0.0, 0.0, 0.0)
const HANDCART := Vector3(-17.3, 0.0, -4.0)
const SCALES := Vector3(10.4, 0.0, -5.6)
const PYRAMID := Vector3(10.3, 0.0, -0.1)
const CHALKBOARD := Vector3(9.3, 0.0, -8.2)
const CHAIR := Vector3(-1.4, 0.0, -12.4)
const CHAIR_YAW := -12.0
## Chair squashed so its seat matches the villagers' sitting pose (0.42 m modelled).
const CHAIR_Y_SCALE := 0.68
const KNIT_BASKET := Vector3(-0.55, 0.0, -12.1)
const BRAZIER := Vector3(8.4, 0.0, 11.6)
const BENCH := Vector3(10.6, 0.0, 10.8)
const BELL_POST := Vector3(-8.0, 0.0, 8.0)
const SLEDGE := Vector3(16.4, 0.0, 13.6)

var noise := FastNoiseLite.new()
var rng := RandomNumberGenerator.new()
var world: Node3D
var markers: Node3D
var structures: Node3D
var nature: Node3D
var gates: Node3D
var placed: Array[Vector2] = []
var _lamp_tops: Dictionary = {}


func _initialize() -> void:
	noise.seed = 11
	noise.frequency = 0.05
	rng.seed = 2026
	world = Node3D.new()
	world.name = "MarketWorld"
	get_root().add_child.call_deferred(world)
	_add(world, load("res://src/art/winter_environment.tscn").instantiate(), "WinterEnvironment")
	structures = _node(world, "Structures")
	nature = _node(world, "Nature")
	gates = _node(world, "Gates")
	markers = _node(world, "Markers")


var _started := false


func _process(_delta: float) -> bool:
	if _started or not world.is_inside_tree():
		return false
	_started = true
	_build_terrain()
	_build_walls()
	_build_stalls()
	_build_furniture()
	_build_clutter()
	_build_lamps_and_bunting()
	_build_hill_gate()
	_build_nature()
	_build_lights_and_probe()
	_build_markers()
	_bake_navigation()
	get_root().remove_child(world)
	world.set_script(load(DIR + "market_world.gd"))
	_save()
	world.free()
	return true


# --- helpers -------------------------------------------------------------------------

func _node(parent: Node, n: String) -> Node3D:
	var x := Node3D.new()
	_add(parent, x, n)
	return x


func _add(parent: Node, child: Node, n: String) -> Node:
	child.name = n
	parent.add_child(child)
	child.owner = world if child != world else null
	for c in child.get_children():
		_own(c)
	return child


## Instanced scenes keep their own children unowned (they come from the .glb); nodes we add
## ourselves under them need owning so they are saved.
func _own(_n: Node) -> void:
	pass


func _inst(parent: Node, path: String, n: String, pos: Vector3, yaw_deg := 0.0, scale := 1.0) -> Node3D:
	var s: PackedScene = load(path)
	var inst: Node3D = s.instantiate()
	inst.position = pos
	inst.rotation_degrees.y = yaw_deg
	if scale != 1.0:
		inst.scale = Vector3.ONE * scale
	_add(parent, inst, n)
	return inst


## A static body at `pos`/`yaw` holding a model; add shapes with _box/_cyl.
func _body(parent: Node, n: String, pos: Vector3, yaw_deg := 0.0) -> StaticBody3D:
	var body := StaticBody3D.new()
	body.position = pos
	body.rotation_degrees.y = yaw_deg
	body.collision_layer = 1
	body.collision_mask = 0
	_add(parent, body, n)
	return body


func _model(body: Node3D, glb: String, n := "Model", local := Vector3.ZERO, scale := Vector3.ONE) -> Node3D:
	var inst: Node3D = (load(PROPS + glb + ".glb") as PackedScene).instantiate()
	inst.position = local
	inst.scale = scale
	_add(body, inst, n)
	return inst


func _box(body: Node3D, size: Vector3, centre: Vector3, n := "Shape", yaw_deg := 0.0) -> void:
	var cs := CollisionShape3D.new()
	var b := BoxShape3D.new()
	b.size = size
	cs.shape = b
	cs.position = centre
	cs.rotation_degrees.y = yaw_deg
	_add(body, cs, n)


func _cyl(body: Node3D, radius: float, h: float, centre: Vector3, n := "Shape") -> void:
	var cs := CollisionShape3D.new()
	var c := CylinderShape3D.new()
	c.radius = radius
	c.height = h
	cs.shape = c
	cs.position = centre
	_add(body, cs, n)


## Prop with a box collider fitted to its model (optionally shrunk a little).
func _solid(parent: Node, glb: String, n: String, pos: Vector3, yaw_deg := 0.0, shrink := 0.0) -> StaticBody3D:
	var body := _body(parent, n, pos, yaw_deg)
	var m := _model(body, glb)
	var a := _aabb(m)
	_box(body, (a.size - Vector3(shrink, 0, shrink)).max(Vector3.ONE * 0.05), a.get_center())
	return body


func _aabb(root: Node3D) -> AABB:
	var acc: Array = [null]
	_aabb_walk(root, Transform3D(Basis.from_scale(root.scale), Vector3.ZERO), acc)
	return acc[0] if acc[0] != null else AABB(Vector3(-0.1, 0, -0.1), Vector3(0.2, 0.2, 0.2))


func _aabb_walk(n: Node, xf: Transform3D, acc: Array) -> void:
	for c in n.get_children():
		var t := xf * (c as Node3D).transform if c is Node3D else xf
		if c is MeshInstance3D and (c as MeshInstance3D).mesh != null:
			var a: AABB = t * (c as MeshInstance3D).mesh.get_aabb()
			acc[0] = a if acc[0] == null else (acc[0] as AABB).merge(a)
		_aabb_walk(c, t, acc)


func _marker(n: String, pos: Vector3, yaw_deg := 0.0) -> void:
	var m := Marker3D.new()
	m.position = pos
	m.rotation_degrees.y = yaw_deg
	m.gizmo_extents = 0.4
	_add(markers, m, n)


## World point from a prop-local point (prop at `pos` turned by `yaw_deg`).
func _local(pos: Vector3, yaw_deg: float, p: Vector3) -> Vector3:
	return pos + Basis(Vector3.UP, deg_to_rad(yaw_deg)) * p


## Yaw (degrees) that turns a model's front (+Z) towards `target`.
func _face(from: Vector3, target: Vector3) -> float:
	var d := target - from
	return rad_to_deg(atan2(d.x, d.z))


# --- ground ----------------------------------------------------------------------------

## Signed distance outside the walled rectangle (negative inside).
func _outside(p: Vector2) -> float:
	var q := Vector2(absf(p.x) - HALF_X, absf(p.y) - HALF_Z)
	return Vector2(maxf(q.x, 0.0), maxf(q.y, 0.0)).length() + minf(maxf(q.x, q.y), 0.0)


## 0..1: on the trodden road leading out of a gate.
func _road(p: Vector2) -> float:
	var south := 1.0 - smoothstep(1.4, 2.6, absf(p.x - POND_GATE.x))
	south *= smoothstep(HALF_Z - 0.5, HALF_Z + 0.5, p.y)
	var north := 1.0 - smoothstep(1.4, 2.6, absf(p.x - HILL_GATE.x))
	north *= smoothstep(HALF_Z - 0.5, HALF_Z + 0.5, -p.y)
	var w := 1.0 + noise.get_noise_2d(p.x * 3.0, p.y * 3.0) * 0.25
	return clampf(maxf(south, north) * w, 0.0, 1.0)


func height(x: float, z: float) -> float:
	var p := Vector2(x, z)
	var d := _outside(p)
	if d < 0.6:
		return 0.0
	# The pockets beyond the arches are dead flat, so a sledge left there comes to rest.
	for g: Vector3 in [POND_GATE, HILL_GATE]:
		if absf(x - g.x) < ARCH_OPEN * 0.5 + 1.0 and d < POCKET_DEPTH + 1.0:
			return 0.0
	var h := smoothstep(0.6, 8.0, d) * 0.9 + smoothstep(8.0, 45.0, d) * 6.0
	h += noise.get_noise_2d(x * 0.5 + 100.0, z * 0.5) * smoothstep(3.0, 25.0, d) * 2.0
	# The sledging hill rises beyond the north-east.
	h += smoothstep(0.0, 40.0, -z - HALF_Z) * smoothstep(-10.0, 30.0, x) * 9.0
	# Keep the roads out of each gate level for a few metres.
	h *= 1.0 - _road(p) * (1.0 - smoothstep(POCKET_DEPTH, POCKET_DEPTH + 8.0, d))
	return h


## Vertex colour: g = 1 - path, b = 1 - cobbles.
func _ground_colour(x: float, z: float) -> Color:
	var p := Vector2(x, z)
	var inner := -_outside(p)
	var cob := smoothstep(1.1, 2.9, inner)
	# Unswept patches of snow lying on the cobbles here and there.
	cob *= 1.0 - smoothstep(0.36, 0.5, noise.get_noise_2d(x * 1.7 + 50.0, z * 1.7 - 20.0)) * 0.7
	return Color(1.0, 1.0 - _road(p) * 0.9, 1.0 - cob, 1.0)


func _grid_mesh(x0: float, x1: float, z0: float, z1: float, step: float, skip: Rect2, drop: float, detail: bool) -> ArrayMesh:
	var nx := int(round((x1 - x0) / step)) + 1
	var nz := int(round((z1 - z0) / step)) + 1
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for j in nz:
		for i in nx:
			var x := x0 + i * step
			var z := z0 + j * step
			st.set_color(_ground_colour(x, z) if detail else Color(1, 1, 1, 1))
			st.set_uv(Vector2(x, z))
			st.add_vertex(Vector3(x, height(x, z) - drop, z))
	for j in nz - 1:
		for i in nx - 1:
			var c := Vector2(x0 + (i + 0.5) * step, z0 + (j + 0.5) * step)
			if skip.has_area() and skip.has_point(c):
				continue
			var a := j * nx + i
			var b := a + 1
			var cc := a + nx
			var dd := cc + 1
			st.add_index(a)
			st.add_index(b)
			st.add_index(cc)
			st.add_index(b)
			st.add_index(dd)
			st.add_index(cc)
	st.generate_normals()
	return st.commit()


func _build_terrain() -> void:
	var cobbles := ShaderMaterial.new()
	cobbles.shader = load("res://src/shaders/cobbles.gdshader")
	var snow_src: ShaderMaterial = load("res://src/art/snow_material.tres")
	for prop in ["shadow_tint", "shadow_fill", "rim_amount", "path_color"]:
		cobbles.set_shader_parameter(prop, snow_src.get_shader_parameter(prop))
	ResourceSaver.save(cobbles, DIR + "cobbles_material.tres")
	var body := StaticBody3D.new()
	_add(world, body, "Terrain")
	body.add_to_group("market_nav_source")
	var inner := _grid_mesh(-34.0, 34.0, -28.0, 28.0, 0.5, Rect2(), 0.0, true)
	ResourceSaver.save(inner, DIR + "terrain_inner.res")
	var mi := MeshInstance3D.new()
	mi.mesh = load(DIR + "terrain_inner.res")
	mi.material_override = load(DIR + "cobbles_material.tres")
	_add(body, mi, "Ground")
	var shape := CollisionShape3D.new()
	shape.shape = mi.mesh.create_trimesh_shape()
	_add(body, shape, "GroundShape")
	var outer := _grid_mesh(-100.0, 100.0, -100.0, 100.0, 2.5, Rect2(-33.0, -27.0, 66.0, 54.0), 0.03, false)
	ResourceSaver.save(outer, DIR + "terrain_outer.res")
	var mo := MeshInstance3D.new()
	mo.mesh = load(DIR + "terrain_outer.res")
	mo.material_override = snow_src
	_add(world, mo, "FarGround")


# --- walls -----------------------------------------------------------------------------

func _build_walls() -> void:
	var walls := _node(structures, "Walls")
	walls.add_to_group("market_nav_source")
	# North and south walls: 11 sections centred at x = -20..20; arches replace two of them.
	for side in [-1, 1]:
		var z: float = side * HALF_Z
		for k in 11:
			var x := -20.0 + k * 4.0
			var gate := POND_GATE if side > 0 else HILL_GATE
			var is_arch := absf(x - gate.x) < 0.1
			_wall_piece(walls, Vector3(x, 0, z), 0.0 if side > 0 else 180.0, is_arch,
				"%s%s%02d" % ["Arch" if is_arch else "Wall", "S" if side > 0 else "N", k])
	# East and west walls: 9 sections centred at z = -16..16.
	for side in [-1, 1]:
		var x: float = side * HALF_X
		for k in 9:
			var z := -16.0 + k * 4.0
			_wall_piece(walls, Vector3(x, 0, z), 90.0 * side, false, "Wall%s%02d" % ["E" if side > 0 else "W", k])
	# Corner colliders close the small gaps where the walls meet (the sections overlap enough
	# to look joined).
	for sx in [-1, 1]:
		for sz in [-1, 1]:
			var body := _body(walls, "WallCorner%s%s" % ["E" if sx > 0 else "W", "S" if sz > 0 else "N"],
				Vector3(sx * HALF_X, 0, sz * HALF_Z))
			_box(body, Vector3(0.64, WALL_H, 0.64), Vector3(0, WALL_H * 0.5, 0))
	# Walkable pockets beyond the arches, closed off by invisible walls.
	for g: Vector3 in [POND_GATE, HILL_GATE]:
		var out := signf(g.z)
		var body := _body(structures, "Pocket%s" % ("South" if out > 0 else "North"), Vector3(g.x, 0, g.z))
		var mid := out * (WALL_T * 0.5 + POCKET_DEPTH * 0.5)
		for sx in [-1, 1]:
			_box(body, Vector3(0.6, WALL_H, POCKET_DEPTH), Vector3(sx * (ARCH_OPEN * 0.5 + 0.3), WALL_H * 0.5, mid),
				"Side%d" % (sx + 1))
		_box(body, Vector3(ARCH_OPEN + 1.2, WALL_H, 0.6), Vector3(0, WALL_H * 0.5, out * (WALL_T * 0.5 + POCKET_DEPTH + 0.3)), "End")
		# Banked snow either side shows where the way out runs.
		for sx in [-1, 1]:
			_inst(structures, ENV + "snowbank_b.glb", "PocketDrift%s%d" % ["S" if out > 0 else "N", sx + 1],
				Vector3(g.x + sx * (ARCH_OPEN * 0.5 + 1.0), -0.1, g.z + out * 2.6), 90.0 + sx * 8.0, 0.75)


func _wall_piece(parent: Node3D, pos: Vector3, yaw: float, arch: bool, n: String) -> void:
	var body := _body(parent, n, pos, yaw)
	_model(body, "wall_arch" if arch else "stone_wall")
	if arch:
		var jamb := (4.0 - ARCH_OPEN) * 0.5
		for sx in [-1, 1]:
			_box(body, Vector3(jamb, WALL_H, WALL_T), Vector3(sx * (ARCH_OPEN * 0.5 + jamb * 0.5), WALL_H * 0.5, 0),
				"Jamb%d" % (sx + 1))
		_box(body, Vector3(ARCH_OPEN, 1.0, WALL_T), Vector3(0, 3.2, 0), "Lintel")
	else:
		_box(body, Vector3(4.0, WALL_H, WALL_T), Vector3(0, WALL_H * 0.5, 0))


# --- stalls and furniture -------------------------------------------------------------

## A market stall: counter, four posts. Customer side faces the stall's local +Z.
func _stall(glb: String, n: String, pos: Vector3, yaw: float) -> void:
	var body := _body(structures, n, pos, yaw)
	_model(body, glb)
	_box(body, Vector3(2.6, 0.85, 0.62), Vector3(0, 0.425, 0.44), "Counter")
	for sx in [-1, 1]:
		for sz in [-1, 1]:
			_box(body, Vector3(0.12, 2.3, 0.12), Vector3(sx * 1.25, 1.15, sz * 0.65), "Post%d%d" % [sx + 1, sz + 1])
	placed.append(Vector2(pos.x, pos.z))


func _build_stalls() -> void:
	_stall("stall_bakery", "StallBakery", BAKERY, BAKERY_YAW)
	_stall("stall_greengrocer", "StallGrocer", GROCER, GROCER_YAW)
	_stall("stall_knitwear", "StallKnit", KNIT, KNIT_YAW)


func _build_furniture() -> void:
	var f := _body(structures, "Fountain", FOUNTAIN)
	_model(f, "fountain")
	_cyl(f, 1.58, 0.62, Vector3(0, 0.31, 0), "Basin")
	_cyl(f, 0.42, 2.4, Vector3(0, 1.2, 0), "Column")
	placed.append(Vector2(FOUNTAIN.x, FOUNTAIN.z))

	var cart := _solid(structures, "handcart", "Handcart", HANDCART, 0.0, 0.1)
	placed.append(Vector2(cart.position.x, cart.position.z))

	# Scales: a low bevelled platform the goose can walk onto, and the dial column at the back.
	var sc := _body(structures, "Scales", SCALES, GROCER_YAW)
	_model(sc, "platform_scales")
	var ramp := ConvexPolygonShape3D.new()
	var pts := PackedVector3Array()
	for y in [0.0, 0.1]:
		var r := 0.4 if y == 0.0 else 0.22
		for c in [Vector2(-1, -1), Vector2(1, -1), Vector2(1, 1), Vector2(-1, 1)]:
			pts.append(Vector3(c.x * r, y, c.y * r))
	ramp.points = pts
	var rs := CollisionShape3D.new()
	rs.shape = ramp
	_add(sc, rs, "Platform")
	_box(sc, Vector3(0.16, 1.3, 0.12), Vector3(0, 0.65, -0.31), "Column")

	var pyr := _body(structures, "PyramidBase", PYRAMID, GROCER_YAW)
	_model(pyr, "cabbage_pyramid_base")
	_box(pyr, Vector3(0.7, 0.5, 0.7), Vector3(0, 0.25, 0))

	# Chalkboard: both faces are built; the level shows the blank one once rubbed out.
	var cb := _body(structures, "Chalkboard", CHALKBOARD, GROCER_YAW)
	_model(cb, "chalkboard", "Prices")
	var blank := _model(cb, "chalkboard_blank", "Blank")
	blank.visible = false
	_box(cb, Vector3(0.62, 0.92, 0.46), Vector3(0, 0.46, 0))

	var chair := _body(structures, "WickerChair", CHAIR, CHAIR_YAW)
	_model(chair, "wicker_chair", "Model", Vector3.ZERO, Vector3(1.0, CHAIR_Y_SCALE, 1.0))
	_box(chair, Vector3(0.66, 0.3, 0.16), Vector3(0, 0.45, -0.26), "Back")
	var kb := _body(structures, "KnittingBasket", KNIT_BASKET, 20.0)
	_model(kb, "knitting_basket")
	_box(kb, Vector3(0.36, 0.2, 0.36), Vector3(0, 0.1, 0))

	var br := _body(structures, "Brazier", BRAZIER)
	_model(br, "brazier")
	_cyl(br, 0.5, 0.85, Vector3(0, 0.425, 0))
	var bench_yaw := _face(BENCH, FOUNTAIN)
	_inst(structures, PROPS + "bench.glb", "Bench", BENCH, bench_yaw)
	placed.append(Vector2(BENCH.x, BENCH.z))

	var bell := _body(structures, "BellPost", BELL_POST, 0.0)
	_model(bell, "bell_post")
	_box(bell, Vector3(0.24, 2.4, 0.24), Vector3(0, 1.2, 0))
	placed.append(Vector2(BELL_POST.x, BELL_POST.z))


# --- clutter (cover for a sneaking goose) ---------------------------------------------

func _build_clutter() -> void:
	var c := _node(structures, "Clutter")
	c.add_to_group("market_nav_source")
	var barrels := [Vector3(-17.6, 0, -7.2), Vector3(-18.4, 0, -6.5), Vector3(16.6, 0, 0.4), Vector3(-8.4, 0, -15.6),
		Vector3(-7.6, 0, -16.3), Vector3(5.6, 0, 16.2), Vector3(6.4, 0, 16.6), Vector3(-6.4, 0, -1.8),
		Vector3(19.0, 0, -13.4), Vector3(-19.6, 0, 14.0), Vector3(5.2, 0, -4.6)]
	for i in barrels.size():
		var b := _body(c, "Barrel%d" % i, barrels[i], rng.randf_range(0, 360))
		_model(b, "barrel")
		_cyl(b, 0.36, 0.9, Vector3(0, 0.45, 0))
		placed.append(Vector2(barrels[i].x, barrels[i].z))
	var sacks := [Vector3(-18.3, 0, -5.6), Vector3(17.4, 0, -1.2), Vector3(18.0, 0, -0.5), Vector3(-5.8, 0, -1.1),
		Vector3(6.6, 0, 3.4), Vector3(-1.4, 0, -15.2), Vector3(19.4, 0, 4.6), Vector3(-9.6, 0, 15.6), Vector3(4.6, 0, -5.3)]
	for i in sacks.size():
		_solid(c, "sack", "Sack%d" % i, sacks[i], rng.randf_range(0, 360), 0.1)
		placed.append(Vector2(sacks[i].x, sacks[i].z))
	# Crates come with their own colliders.
	var crates := [[Vector3(16.3, 0, -5.6), 10.0], [Vector3(17.0, 0, -6.2), -14.0], [Vector3(-16.6, 0, -0.8), 4.0],
		[Vector3(7.2, 0, 2.8), 30.0], [Vector3(-8.4, 0, 16.0), 0.0], [Vector3(-9.0, 0, 15.5), 50.0],
		[Vector3(-11.0, 0, -13.6), 12.0], [Vector3(18.2, 0, 8.0), -8.0], [Vector3(-14.5, 0, 7.5), 20.0]]
	for i in crates.size():
		var p: Vector3 = crates[i][0]
		_inst(c, PROPS + "crate.glb", "Crate%d" % i, p, crates[i][1])
		placed.append(Vector2(p.x, p.z))
	# A second crate stacked here and there.
	_inst(c, PROPS + "crate.glb", "CrateTop0", Vector3(16.3, 0.48, -5.6), 30.0, 0.9)
	_inst(c, PROPS + "crate.glb", "CrateTop1", Vector3(-8.4, 0.48, 16.0), -20.0, 0.9)
	# A bench by the fountain: somewhere to sit, and somewhere for a goose to hide behind.
	var fb := Vector3(-3.4, 0, 3.6)
	_inst(c, PROPS + "bench.glb", "BenchFountain", fb, _face(fb, FOUNTAIN))
	placed.append(Vector2(fb.x, fb.z))
	# The greengrocer's broom against the back of the stall.
	var broom := _inst(c, PROPS + "broom.glb", "Broom", _local(GROCER, GROCER_YAW, Vector3(1.1, 0.7, -0.8)), GROCER_YAW)
	broom.rotation_degrees.z = 12.0


# --- lamps and bunting ----------------------------------------------------------------

func _build_lamps_and_bunting() -> void:
	var lamps := {"West": Vector3(-9.2, 0, -0.6), "East": Vector3(8.4, 0, -4.4), "North": Vector3(-7.4, 0, -9.4),
		"SouthWest": Vector3(-4.4, 0, 14.6), "SouthEast": Vector3(4.4, 0, 14.6), "Brazier": Vector3(5.8, 0, 9.6),
		"FarWest": Vector3(-18.8, 0, 8.5), "FarEast": Vector3(19.0, 0, -10.5)}
	for k: String in lamps:
		var p: Vector3 = lamps[k]
		_inst(structures, PROPS + "lamp_post.glb", "LampPost" + k, p, 0.0)
		_lamp_tops[k] = p + Vector3(0, 3.05, 0)
		placed.append(Vector2(p.x, p.z))
	var bunt := _node(structures, "Bunting")
	var post := func(stall: Vector3, yaw: float, sx: float) -> Vector3:
		return _local(stall, yaw, Vector3(sx * 1.25, 2.18, 0.65))
	var spans := [
		[post.call(BAKERY, BAKERY_YAW, -1.0), _lamp_tops["West"]],
		[post.call(GROCER, GROCER_YAW, -1.0), _lamp_tops["East"]],
		[post.call(KNIT, KNIT_YAW, -1.0), _lamp_tops["North"]],
		[_lamp_tops["SouthWest"], POND_GATE + Vector3(0, 3.35, -0.3)],
		[POND_GATE + Vector3(0, 3.35, -0.3), _lamp_tops["SouthEast"]],
		[_lamp_tops["SouthEast"], _lamp_tops["Brazier"]],
	]
	for i in spans.size():
		_bunting(bunt, spans[i][0], spans[i][1], "Bunting%d" % i)


## A string of flags hung between two points (the 4 m model stretched to fit).
func _bunting(parent: Node3D, a: Vector3, b: Vector3, n: String) -> void:
	var inst: Node3D = (load(PROPS + "bunting.glb") as PackedScene).instantiate()
	var x := (b - a) / 4.0
	var z := x.cross(Vector3.UP).normalized()
	var y := z.cross(x).normalized()
	inst.transform = Transform3D(Basis(x, y, z), (a + b) * 0.5)
	_add(parent, inst, n)


# --- the hill gate --------------------------------------------------------------------

## A timber leaf hung in the north-east arch, held by a latch bar. Kept out of the navmesh
## source so the gateway and the pocket beyond stay on the navmesh.
func _build_hill_gate() -> void:
	var hinge := HILL_GATE + Vector3(-ARCH_OPEN * 0.5, 0, 0.12)
	var leaf := _node(gates, "HillGateLeaf")
	leaf.position = hinge
	var s := ARCH_OPEN / 3.0
	var model: Node3D = (load(PROPS + "gate_leaf.glb") as PackedScene).instantiate()
	model.scale = Vector3(s, s, s)
	model.position = Vector3(0, 0.12, 0)
	_add(leaf, model, "Model")
	var latch := _node(leaf, "Latch")
	latch.position = Vector3(ARCH_OPEN - 1.6 - 0.05, 0.86, 0.12)
	var brackets: Node3D = (load(PROPS + "latch_brackets.glb") as PackedScene).instantiate()
	_add(latch, brackets, "Brackets")
	var bar: Node3D = (load(PROPS + "latch_bar.glb") as PackedScene).instantiate()
	_add(latch, bar, "Bar")


# --- nature ---------------------------------------------------------------------------

func _clear(p: Vector2, r: float) -> bool:
	for q in placed:
		if p.distance_to(q) < r:
			return false
	return _road(p) < 0.05


func _build_nature() -> void:
	nature.add_to_group("market_nav_source")
	var count := 0
	# Pines beyond the walls, thinning into the far hills.
	var bands := [[2.5, 0.7, 3.2], [5.5, 0.75, 3.6], [9.0, 0.85, 4.2], [14.0, 0.7, 5.0], [21.0, 0.6, 6.0], [30.0, 0.5, 7.5]]
	for band in bands:
		var off: float = band[0]
		var density: float = band[1]
		var spacing: float = band[2]
		var hx := HALF_X + off
		var hz := HALF_Z + off
		var perim := 4.0 * (hx + hz)
		var n := int(perim / spacing)
		for i in n:
			var t := (i + rng.randf_range(-0.3, 0.3)) / n * perim
			var p: Vector2
			if t < 2.0 * hx:
				p = Vector2(-hx + t, -hz)
			elif t < 2.0 * hx + 2.0 * hz:
				p = Vector2(hx, -hz + (t - 2.0 * hx))
			elif t < 4.0 * hx + 2.0 * hz:
				p = Vector2(hx - (t - 2.0 * hx - 2.0 * hz), hz)
			else:
				p = Vector2(-hx, hz - (t - 4.0 * hx - 2.0 * hz))
			p += Vector2(rng.randf_range(-1.0, 1.0), rng.randf_range(-1.0, 1.0))
			if rng.randf() > density or _road(p) > 0.0:
				continue
			# Keep the view up the sledging hill open beyond the north-east gate.
			if p.y < -HALF_Z and absf(p.x - HILL_GATE.x) < 4.0 + (-p.y - HALF_Z) * 0.4:
				continue
			# Only the nearest band casts shadows into the market and keeps its outline.
			var far := off > 5.0
			var kind := "pine_far" if off > 8.0 else ("pine_large" if off > 4.0 and rng.randf() < 0.5 else
				("pine_medium" if rng.randf() < 0.65 else "pine_small"))
			var sc := rng.randf_range(0.85, 1.2)
			var tr := _inst(nature, ENV + kind + ".glb", "Pine%03d" % count, Vector3(p.x, height(p.x, p.y) - 0.1, p.y),
				rng.randf_range(0, 360), sc)
			if far:
				tr.set_meta("far", true)
			count += 1
	# Drifts against the inside of the walls, clear of the gates and the stalls.
	var drifts := [[Vector2(-20.6, -10.0), 90.0], [Vector2(-20.6, 2.0), 95.0], [Vector2(-20.8, 11.0), 85.0],
		[Vector2(20.6, -3.0), -90.0], [Vector2(20.7, 8.0), -85.0], [Vector2(-15.0, -16.7), 0.0],
		[Vector2(4.0, -16.7), 5.0], [Vector2(-14.0, 16.7), 180.0], [Vector2(12.0, 16.7), 175.0],
		[Vector2(20.4, 15.6), -135.0], [Vector2(-20.4, -15.6), 45.0], [Vector2(20.3, -16.0), -45.0]]
	# A few pines inside the walls: landmarks and cover.
	var inner := [[Vector2(-19.0, 6.0), "pine_small"], [Vector2(19.2, 11.4), "pine_medium"], [Vector2(-17.4, -14.6), "pine_small"],
		[Vector2(8.0, -15.8), "pine_small"]]
	for i in inner.size():
		var p: Vector2 = inner[i][0]
		_inst(nature, ENV + inner[i][1] + ".glb", "PineInner%d" % i, Vector3(p.x, -0.05, p.y), rng.randf_range(0, 360), 0.9)
	var banks := ["snowbank_a", "snowbank_b", "snowbank_c"]
	for i in drifts.size():
		var p: Vector2 = drifts[i][0]
		_inst(nature, ENV + banks[i % 3] + ".glb", "Drift%02d" % i, Vector3(p.x, -0.12, p.y), drifts[i][1],
			rng.randf_range(0.55, 0.7))


func _build_lights_and_probe() -> void:
	for k: String in _lamp_tops:
		var o := OmniLight3D.new()
		o.position = _lamp_tops[k] + Vector3(0, 0.05, 0)
		o.light_color = Color("#FFD98A")
		o.light_energy = 0.35
		o.omni_range = 2.2
		o.shadow_enabled = false
		_add(world, o, "Glow" + k)
	var coals := OmniLight3D.new()
	coals.position = BRAZIER + Vector3(0, 1.0, 0)
	coals.light_color = Color("#FFB45E")
	coals.light_energy = 0.8
	coals.omni_range = 3.0
	coals.shadow_enabled = false
	_add(world, coals, "GlowBrazier")
	var probe := ReflectionProbe.new()
	probe.position = Vector3(0, 3.0, 0)
	probe.size = Vector3(54, 10, 42)
	probe.origin_offset = Vector3(0, -2.6, 0)
	probe.box_projection = false
	probe.update_mode = ReflectionProbe.UPDATE_ONCE
	probe.intensity = 0.7
	probe.max_distance = 60.0
	probe.ambient_mode = ReflectionProbe.AMBIENT_DISABLED
	_add(world, probe, "MarketReflections")


# --- markers --------------------------------------------------------------------------

func _build_markers() -> void:
	_marker("GooseSpawn", POND_GATE + Vector3(0, 0.1, -2.4), 0.0)
	_marker("FromPond", POND_GATE + Vector3(0, 0.1, -2.4), 0.0)
	_marker("FromHill", HILL_GATE + Vector3(0, 0.1, 2.4), 180.0)
	_marker("PondGate", POND_GATE)
	_marker("HillGate", HILL_GATE)
	_marker("HillBeyond", HILL_GATE + Vector3(0, 0, -(WALL_T * 0.5 + POCKET_DEPTH * 0.5)))
	_marker("GateSpot", HILL_GATE + Vector3(0, 0, 2.2), 180.0)
	_marker("Fountain", FOUNTAIN)
	_marker("BakeryStall", BAKERY, BAKERY_YAW)
	_marker("GrocerStall", GROCER, GROCER_YAW)
	_marker("KnitStall", KNIT, KNIT_YAW)
	_marker("Handcart", HANDCART, 0.0)
	_marker("Scales", SCALES, GROCER_YAW)
	_marker("Pyramid", PYRAMID, GROCER_YAW)
	_marker("Chalkboard", CHALKBOARD, GROCER_YAW)
	_marker("KnitChair", CHAIR, CHAIR_YAW)
	_marker("KnitBasket", KNIT_BASKET + Vector3(0, 0.2, 0))
	_marker("Brazier", BRAZIER)
	var bench_yaw := _face(BENCH, FOUNTAIN)
	_marker("Bench", BENCH, bench_yaw)
	_marker("BenchSeat", BENCH + Vector3(0, 0.45, 0), bench_yaw)
	_marker("BellPost", BELL_POST, 0.0)
	_marker("BellRope", BELL_POST + Vector3(0.6, 0.55, 0.0))
	_marker("SledgePark", SLEDGE, 160.0)


# --- navigation -----------------------------------------------------------------------

func _bake_navigation() -> void:
	var region := NavigationRegion3D.new()
	_add(world, region, "NavigationRegion3D")
	var nm := NavigationMesh.new()
	nm.geometry_parsed_geometry_type = NavigationMesh.PARSED_GEOMETRY_STATIC_COLLIDERS
	nm.geometry_collision_mask = 1
	nm.geometry_source_geometry_mode = NavigationMesh.SOURCE_GEOMETRY_GROUPS_WITH_CHILDREN
	nm.geometry_source_group_name = &"market_nav_source"
	nm.cell_size = 0.25
	nm.cell_height = 0.25
	nm.agent_height = 1.7
	nm.agent_radius = 0.25
	nm.agent_max_climb = 0.3
	nm.agent_max_slope = 35.0
	nm.region_min_size = 4.0
	nm.filter_baking_aabb = AABB(Vector3(-HALF_X - 1.0, -2.0, -HALF_Z - POCKET_DEPTH - 1.5),
		Vector3(HALF_X * 2 + 2.0, 8.0, HALF_Z * 2 + POCKET_DEPTH * 2 + 3.0))
	region.navigation_mesh = nm
	structures.add_to_group("market_nav_source")
	var src := NavigationMeshSourceGeometryData3D.new()
	NavigationServer3D.parse_source_geometry_data(nm, src, world)
	NavigationServer3D.bake_from_source_geometry_data(nm, src)
	_keep_connected(nm, Vector3(0, 0, 4.0))
	ResourceSaver.save(nm, DIR + "market_navmesh.res")
	region.navigation_mesh = load(DIR + "market_navmesh.res")
	print("navmesh polygons: ", nm.get_polygon_count(), " vertices: ", nm.vertices.size())


## Removes navmesh islands (wall tops, stall counters) not connected to `seed`.
func _keep_connected(nm: NavigationMesh, seed: Vector3) -> void:
	var verts := nm.vertices
	var polys: Array[PackedInt32Array] = []
	for i in nm.get_polygon_count():
		polys.append(nm.get_polygon(i))
	var edge_owner := {}
	var adj: Array = []
	adj.resize(polys.size())
	for i in polys.size():
		adj[i] = []
	var key := func(v: Vector3) -> Vector3i: return Vector3i((v * 100.0).round())
	for i in polys.size():
		var p := polys[i]
		for k in p.size():
			var a: Vector3i = key.call(verts[p[k]])
			var b: Vector3i = key.call(verts[p[(k + 1) % p.size()]])
			var ek := str([a, b] if str(a) < str(b) else [b, a])
			if edge_owner.has(ek):
				var j: int = edge_owner[ek]
				adj[i].append(j)
				adj[j].append(i)
			else:
				edge_owner[ek] = i
	var centres: Array[Vector3] = []
	var start := -1
	var best := 1e9
	for i in polys.size():
		var c := Vector3.ZERO
		for vi in polys[i]:
			c += verts[vi]
		c /= polys[i].size()
		centres.append(c)
		if c.distance_to(seed) < best:
			best = c.distance_to(seed)
			start = i
	var seen := {start: true}
	var stack := [start]
	while not stack.is_empty():
		var i: int = stack.pop_back()
		for j in adj[i]:
			if not seen.has(j):
				seen[j] = true
				stack.append(j)
	var kept := 0
	nm.clear_polygons()
	for i in polys.size():
		if seen.has(i) and centres[i].y < 0.6:
			nm.add_polygon(polys[i])
			kept += 1
	print("navmesh: kept %d of %d polygons" % [kept, polys.size()])


func _save() -> void:
	var packed := PackedScene.new()
	var err := packed.pack(world)
	if err != OK:
		push_error("pack failed %d" % err)
		return
	err = ResourceSaver.save(packed, OUT)
	print("saved ", OUT, " err=", err)
