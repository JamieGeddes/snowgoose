extends SceneTree
## Generates res://src/levels/03_hill/hill_world.tscn (Level 3 static world) from the Blender
## assets: the slope with its run and terraces, the south wall and gate arches, the hire shed,
## bonfire, snow fort, snow bear and summit furniture with colliders, pines and drifts, lights,
## markers and a baked navmesh.
## Run: godot --headless --path . -s res://src/levels/03_hill/build_hill_world.gd
## Re-run after changing layout or assets. Everything is deterministic.
##
## The ground's shape and the main coordinates live in HillTerrain (hill_terrain.gd), which the
## level also uses at run time. Hill props have no colliders of their own; they get shapes here.

const Terrain := preload("res://src/levels/03_hill/hill_terrain.gd")

const OUT := "res://src/levels/03_hill/hill_world.tscn"
const DIR := "res://src/levels/03_hill/"
const PROPS := "res://assets/props/"
const ENV := "res://assets/environment/"

const HALF_X := Terrain.HALF_X
const NORTH_Z := Terrain.NORTH_Z
const SOUTH_Z := Terrain.SOUTH_Z
const WALL_T := 0.5
const WALL_H := 4.0
const ARCH_OPEN := Terrain.ARCH_OPEN
const POCKET_DEPTH := Terrain.POCKET_DEPTH
const MARKET_GATE := Terrain.MARKET_GATE
const STATION_GATE := Terrain.STATION_GATE
const RUN_X := Terrain.RUN_X

const SHED := Vector3(-5.0, 0.0, 13.0)
const SHED_YAW := 0.0
## Shed-local: the doorway spans x 0.4..1.3 in the front wall (z = 1.15); hinge on the hatch side.
const DOOR_HINGE := Vector3(0.4, 0.0, 1.15)
const DOOR_OPEN_YAW := -100.0
const RACK := Vector3(-9.4, 0.0, 12.3)
const TOBOGGAN := Vector3(-9.4, 0.0, 14.0)
const BONFIRE := Vector3(6.0, 0.0, 15.0)
const LOST_BOX := Vector3(-2.3, 0.0, 15.0)
const LOST_BOX_YAW := -15.0
const BUCKET := Vector3(-7.6, 0.0, 14.7)
const CAIRN := Vector2(5.0, -24.0)
const BANNER_Z := -19.4

var T := Terrain.new()
var rng := RandomNumberGenerator.new()
var world: Node3D
var markers: Node3D
var structures: Node3D
var nature: Node3D
var gates: Node3D
var placed: Array[Vector2] = []
var _lamp_tops: Dictionary = {}


func _initialize() -> void:
	rng.seed = 2027
	world = Node3D.new()
	world.name = "HillWorld"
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
	_build_boundary()
	_build_base()
	_build_run()
	_build_fort()
	_build_sculpture()
	_build_summit()
	_build_clutter()
	_build_lamps()
	_build_gates()
	_build_nature()
	_build_lights_and_probe()
	_build_markers()
	_bake_navigation()
	get_root().remove_child(world)
	world.set_script(load(DIR + "hill_world.gd"))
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
	return child


func _inst(parent: Node, path: String, n: String, pos: Vector3, yaw_deg := 0.0, scale := 1.0) -> Node3D:
	var s: PackedScene = load(path)
	var inst: Node3D = s.instantiate()
	inst.position = pos
	inst.rotation_degrees.y = yaw_deg
	if scale != 1.0:
		inst.scale = Vector3.ONE * scale
	_add(parent, inst, n)
	return inst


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


func _box(body: Node3D, size: Vector3, centre: Vector3, n := "Shape", yaw_deg := 0.0) -> CollisionShape3D:
	var cs := CollisionShape3D.new()
	var b := BoxShape3D.new()
	b.size = size
	cs.shape = b
	cs.position = centre
	cs.rotation_degrees.y = yaw_deg
	_add(body, cs, n)
	return cs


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
	placed.append(Vector2(pos.x, pos.z))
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


func _g(x: float, z: float, lift := 0.0) -> Vector3:
	return T.ground(x, z, lift)


# --- ground ----------------------------------------------------------------------------

func _grid_mesh(x0: float, x1: float, z0: float, z1: float, step: float, skip: Rect2, drop: float, detail: bool) -> ArrayMesh:
	var nx := int(round((x1 - x0) / step)) + 1
	var nz := int(round((z1 - z0) / step)) + 1
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for j in nz:
		for i in nx:
			var x := x0 + i * step
			var z := z0 + j * step
			# Vertex colour: g = 1 - path (see snow.gdshader).
			st.set_color(Color(1.0, 1.0 - T.path_amount(x, z) * 0.9, 1.0, 1.0) if detail else Color(1, 1, 1, 1))
			st.set_uv(Vector2(x, z))
			st.add_vertex(Vector3(x, T.height(x, z) - drop, z))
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
	var snow: Material = load("res://src/art/snow_material.tres")
	var body := StaticBody3D.new()
	_add(world, body, "Terrain")
	body.add_to_group("hill_nav_source")
	var inner := _grid_mesh(-36.0, 36.0, -42.0, 34.0, 0.5, Rect2(), 0.0, true)
	ResourceSaver.save(inner, DIR + "terrain_inner.res")
	var mi := MeshInstance3D.new()
	mi.mesh = load(DIR + "terrain_inner.res")
	mi.material_override = snow
	_add(body, mi, "Ground")
	var shape := CollisionShape3D.new()
	shape.shape = mi.mesh.create_trimesh_shape()
	_add(body, shape, "GroundShape")
	var outer := _grid_mesh(-110.0, 110.0, -115.0, 105.0, 2.5, Rect2(-35.0, -41.0, 70.0, 74.0), 0.03, false)
	ResourceSaver.save(outer, DIR + "terrain_outer.res")
	var mo := MeshInstance3D.new()
	mo.mesh = load(DIR + "terrain_outer.res")
	mo.material_override = snow
	_add(world, mo, "FarGround")


# --- the south wall and the edges -------------------------------------------------------

func _build_walls() -> void:
	var walls := _node(structures, "Walls")
	walls.add_to_group("hill_nav_source")
	# Twelve sections centred at x = -22..22; arches replace two of them.
	for k in 12:
		var x := -22.0 + k * 4.0
		var is_arch := absf(x - MARKET_GATE.x) < 0.1 or absf(x - STATION_GATE.x) < 0.1
		var body := _body(walls, "%sS%02d" % ["Arch" if is_arch else "Wall", k], Vector3(x, 0, SOUTH_Z))
		_model(body, "wall_arch" if is_arch else "stone_wall")
		if is_arch:
			var jamb := (4.0 - ARCH_OPEN) * 0.5
			for sx in [-1, 1]:
				_box(body, Vector3(jamb, WALL_H, WALL_T), Vector3(sx * (ARCH_OPEN * 0.5 + jamb * 0.5), WALL_H * 0.5, 0),
					"Jamb%d" % (sx + 1))
			_box(body, Vector3(ARCH_OPEN, 1.0, WALL_T), Vector3(0, 3.2, 0), "Lintel")
		else:
			_box(body, Vector3(4.0, WALL_H, WALL_T), Vector3(0, WALL_H * 0.5, 0))
	# Walkable pockets beyond the arches, closed off by invisible walls.
	for g: Vector3 in [MARKET_GATE, STATION_GATE]:
		var body := _body(structures, "Pocket%s" % ("Market" if g.x > 0 else "Station"), g)
		var mid := WALL_T * 0.5 + POCKET_DEPTH * 0.5
		for sx in [-1, 1]:
			_box(body, Vector3(0.6, WALL_H, POCKET_DEPTH), Vector3(sx * (ARCH_OPEN * 0.5 + 0.3), WALL_H * 0.5, mid),
				"Side%d" % (sx + 1))
		_box(body, Vector3(ARCH_OPEN + 1.2, WALL_H, 0.6), Vector3(0, WALL_H * 0.5, WALL_T * 0.5 + POCKET_DEPTH + 0.3), "End")
		for sx in [-1, 1]:
			_inst(structures, ENV + "snowbank_b.glb", "PocketDrift%s%d" % ["M" if g.x > 0 else "S", sx + 1],
				Vector3(g.x + sx * (ARCH_OPEN * 0.5 + 1.0), -0.1, g.z + 2.6), 90.0 + sx * 8.0, 0.75)


## Invisible walls along the east, west and north edges (pines and drifts mark them).
func _build_boundary() -> void:
	var body := _body(world, "Boundary", Vector3.ZERO)
	var mid_z := (NORTH_Z + SOUTH_Z) * 0.5
	var len_z := SOUTH_Z - NORTH_Z + 2.0
	_box(body, Vector3(1.0, 24.0, len_z), Vector3(-HALF_X - 0.5, 8.0, mid_z), "West")
	_box(body, Vector3(1.0, 24.0, len_z), Vector3(HALF_X + 0.5, 8.0, mid_z), "East")
	_box(body, Vector3(HALF_X * 2.0 + 2.0, 24.0, 1.0), Vector3(0, 8.0, NORTH_Z - 0.5), "North")


# --- the base: hire shed, bonfire, lost property ----------------------------------------

func _build_base() -> void:
	# Shed: walls as boxes, leaving the doorway (x 0.4..1.3) and the hatch above its sill open.
	var shed := _body(structures, "HireShed", SHED, SHED_YAW)
	_model(shed, "hire_shed")
	_box(shed, Vector3(3.0, 2.2, 0.1), Vector3(0, 1.1, -1.15), "Back")
	for sx in [-1, 1]:
		_box(shed, Vector3(0.1, 2.2, 2.4), Vector3(sx * 1.45, 1.1, 0), "Side%d" % (sx + 1))
	_box(shed, Vector3(0.3, 2.2, 0.1), Vector3(-1.35, 1.1, 1.15), "FrontLeft")
	# The jambs are 0.1 m slimmer than they look, so the 0.9 m doorway survives the navmesh's
	# agent radius (the right-hand one is just the side wall).
	_box(shed, Vector3(0.3, 2.2, 0.1), Vector3(0.15, 1.1, 1.15), "FrontMid")
	_box(shed, Vector3(1.2, 0.86, 0.6), Vector3(-0.6, 0.43, 1.2), "HatchSill")
	# Kept above the real lintel (1.9 m): any lower and the navmesh's height voxels shut the door.
	_box(shed, Vector3(3.0, 0.12, 0.1), Vector3(0, 2.14, 1.15), "Lintel")
	placed.append(Vector2(SHED.x, SHED.z))

	var rack := _body(structures, "SledgeRack", RACK, 0.0)
	_model(rack, "sledge_rack")
	_box(rack, Vector3(2.2, 1.0, 0.5), Vector3(0, 0.5, 0))
	placed.append(Vector2(RACK.x, RACK.z))

	var fire := _body(structures, "Bonfire", BONFIRE)
	_model(fire, "bonfire")
	_model(fire, "bonfire_flames", "Flames")
	_cyl(fire, 0.55, 0.5, Vector3(0, 0.25, 0))
	placed.append(Vector2(BONFIRE.x, BONFIRE.z))
	var seat_angles := [200.0, 320.0, 80.0]
	for i in 3:
		var a := deg_to_rad(seat_angles[i])
		var p := BONFIRE + Vector3(cos(a), 0, sin(a)) * 1.9
		var seat := _body(structures, "LogSeat%d" % (i + 1), p, _face(p, BONFIRE))
		_model(seat, "log_seat")
		_box(seat, Vector3(1.2, 0.4, 0.4), Vector3(0, 0.2, 0))
		placed.append(Vector2(p.x, p.z))

	var lost := _body(structures, "LostPropertyBox", LOST_BOX, LOST_BOX_YAW)
	_model(lost, "lost_property_box")
	_box(lost, Vector3(0.7, 0.45, 0.5), Vector3(0, 0.225, 0))
	_box(lost, Vector3(0.7, 0.95, 0.06), Vector3(0, 0.475, -0.25), "Sign")
	placed.append(Vector2(LOST_BOX.x, LOST_BOX.z))

	var pile := _solid(structures, "woodpile", "Woodpile", Vector3(8.6, 0, 12.6), -20.0, 0.1)
	pile.name = "Woodpile"
	var bench := Vector3(9.4, 0, 20.7)
	_inst(structures, PROPS + "bench.glb", "Bench", bench, 180.0)
	placed.append(Vector2(bench.x, bench.z))


# --- the run -----------------------------------------------------------------------------

func _build_run() -> void:
	var banner := _body(structures, "RunBanner", _g(RUN_X, BANNER_Z))
	_model(banner, "run_banner")
	for sx in [-1, 1]:
		_box(banner, Vector3(0.16, 2.6, 0.16), Vector3(sx * 1.27, 1.3, 0), "Post%d" % (sx + 1))
	var flags := _node(structures, "SlalomFlags")
	var i := 0
	for z in [-14.0, -8.0, -2.0, 4.0, 9.5]:
		for sx in [-1, 1]:
			var x: float = RUN_X + sx * 2.3
			_inst(flags, PROPS + "slalom_flag.glb", "Flag%02d" % i, _g(x, z, -0.05), 90.0 * sx)
			i += 1


# --- the snow fort -----------------------------------------------------------------------

func _build_fort() -> void:
	var fort := _node(structures, "Fort")
	var c := Terrain.FORT
	var y := T.height(c.x, c.y)
	# A U of wall sections open to the east: west, north and south sides.
	var sections := [
		[Vector2(-2.2, -1.0), 90.0], [Vector2(-2.2, 1.0), 90.0],
		[Vector2(-1.0, -2.1), 0.0], [Vector2(1.0, -2.1), 0.0],
		[Vector2(-1.0, 2.1), 0.0], [Vector2(1.0, 2.1), 0.0],
	]
	for i in sections.size():
		var o: Vector2 = sections[i][0]
		var body := _body(fort, "FortWall%d" % i, Vector3(c.x + o.x, y - 0.03, c.y + o.y), sections[i][1])
		_model(body, "snow_fort_wall")
		_box(body, Vector3(2.0, 0.95, 0.5), Vector3(0, 0.475, 0))
	var pile := _body(fort, "SnowballPile", Vector3(c.x + 1.0, y, c.y - 1.35), 30.0)
	_model(pile, "snowball_pile")
	_cyl(pile, 0.26, 0.3, Vector3(0, 0.15, 0))
	_inst(fort, PROPS + "crate.glb", "CrateFort", Vector3(c.x - 1.45, y, c.y + 1.35), 8.0)
	placed.append(c)


# --- the snow bear ---------------------------------------------------------------------

func _bear_yaw() -> float:
	return _face(Vector3(Terrain.SCULPT.x, 0, Terrain.SCULPT.y), Vector3(4.0, 0, 16.0))


func _build_sculpture() -> void:
	var c := Terrain.SCULPT
	var y := T.height(c.x, c.y)
	var bear := _body(structures, "SnowBear", Vector3(c.x, y - 0.02, c.y), _bear_yaw())
	_model(bear, "snow_bear_body")
	_cyl(bear, 0.5, 1.2, Vector3(0, 0.6, 0))
	_inst(structures, PROPS + "crate.glb", "CrateSculptor", Vector3(c.x + 1.9, y, c.y + 1.0), -12.0)
	_inst(nature, ENV + "snowbank_c.glb", "DriftSculptor", Vector3(c.x + 1.2, y - 0.12, c.y - 2.5), 20.0, 0.5)
	placed.append(c)


# --- the summit ------------------------------------------------------------------------

func _build_summit() -> void:
	var cairn := _body(structures, "Cairn", _g(CAIRN.x, CAIRN.y))
	_model(cairn, "cairn")
	_cyl(cairn, 0.48, 0.9, Vector3(0, 0.45, 0))
	placed.append(CAIRN)
	var seat := Vector3(8.2, 0, -23.0)
	var s := _body(structures, "LogSeatSummit", _g(seat.x, seat.z), _face(seat, Vector3(6, 0, 10)))
	_model(s, "log_seat")
	_box(s, Vector3(1.2, 0.4, 0.4), Vector3(0, 0.2, 0))
	placed.append(Vector2(seat.x, seat.z))


# --- clutter (cover for a sneaking goose) ---------------------------------------------

func _build_clutter() -> void:
	var c := _node(structures, "Clutter")
	var barrels := [Vector2(-2.9, 12.3), Vector2(-2.2, 12.9), Vector2(18.6, 13.0), Vector2(1.4, 20.6), Vector2(-20.4, 17.5)]
	for i in barrels.size():
		var b := _body(c, "Barrel%d" % i, _g(barrels[i].x, barrels[i].y), rng.randf_range(0, 360))
		_model(b, "barrel")
		_cyl(b, 0.36, 0.9, Vector3(0, 0.45, 0))
		placed.append(barrels[i])
	var crates := [[Vector2(19.4, 13.6), 10.0], [Vector2(2.2, 20.3), -14.0], [Vector2(-19.6, 18.2), 24.0],
		[Vector2(11.2, 12.4), 30.0]]
	for i in crates.size():
		var p: Vector2 = crates[i][0]
		_inst(c, PROPS + "crate.glb", "Crate%d" % i, _g(p.x, p.y), crates[i][1])
		placed.append(p)
	# Spare sledges propped about: dressing, and something to duck behind.
	var sledges := [[Vector2(-11.6, 12.5), 80.0], [Vector2(17.0, 19.6), 15.0]]
	for i in sledges.size():
		var p: Vector2 = sledges[i][0]
		_solid(c, "sledge", "SpareSledge%d" % i, _g(p.x, p.y, 0.02), sledges[i][1], 0.1)


func _build_lamps() -> void:
	var lamps := {"Shed": Vector2(-1.2, 17.4), "Fire": Vector2(9.6, 17.2), "Market": Vector2(11.6, 20.4),
		"Station": Vector2(-11.4, 20.4), "Summit": Vector2(1.6, -21.4), "Fort": Vector2(1.6, -1.6)}
	for k: String in lamps:
		var p: Vector2 = lamps[k]
		var at := _g(p.x, p.y, -0.05)
		_inst(structures, PROPS + "lamp_post.glb", "LampPost" + k, at, 0.0)
		_lamp_tops[k] = at + Vector3(0, 3.1, 0)
		placed.append(p)
	var bunt := _node(structures, "Bunting")
	var shed_corner := _local(SHED, SHED_YAW, Vector3(1.5, 2.25, 1.3))
	var spans := [[shed_corner, _lamp_tops["Shed"]], [_lamp_tops["Fire"], _lamp_tops["Market"]]]
	for i in spans.size():
		var a: Vector3 = spans[i][0]
		var b: Vector3 = spans[i][1]
		var inst: Node3D = (load(PROPS + "bunting.glb") as PackedScene).instantiate()
		var x := (b - a) / 4.0
		var z := x.cross(Vector3.UP).normalized()
		var y := z.cross(x).normalized()
		inst.transform = Transform3D(Basis(x, y, z), (a + b) * 0.5)
		_add(bunt, inst, "Bunting%d" % i)


# --- gates and the shed door (kept out of the navmesh source) ---------------------------

func _build_gates() -> void:
	# Station gate: a timber leaf in the south-west arch, banked up with drifted snow.
	var leaf := _node(gates, "StationGateLeaf")
	leaf.position = STATION_GATE + Vector3(-ARCH_OPEN * 0.5, 0, -0.12)
	var s := ARCH_OPEN / 3.0
	var model: Node3D = (load(PROPS + "gate_leaf.glb") as PackedScene).instantiate()
	model.scale = Vector3(s, s, s)
	model.position = Vector3(0, 0.12, 0)
	_add(leaf, model, "Model")
	_inst(gates, ENV + "snowbank_a.glb", "StationDrift", STATION_GATE + Vector3(0.1, -0.1, -0.75), 4.0, 0.42)

	# Shed door: starts open, swung out beside the hatch. Its collider is enabled only while
	# the door is shut (the level does that).
	var door := _node(gates, "ShedDoor")
	door.position = _local(SHED, SHED_YAW, DOOR_HINGE)
	door.rotation_degrees.y = SHED_YAW + DOOR_OPEN_YAW
	_add(door, (load(PROPS + "shed_door.glb") as PackedScene).instantiate(), "Model")
	var body := _body(door, "Body", Vector3.ZERO)
	var cs := _box(body, Vector3(0.9, 1.9, 0.1), Vector3(0.45, 0.95, 0))
	cs.disabled = true


# --- nature ---------------------------------------------------------------------------

func _clear(p: Vector2, r: float) -> bool:
	for q in placed:
		if p.distance_to(q) < r:
			return false
	return T.path_amount(p.x, p.y) < 0.05


func _build_nature() -> void:
	nature.add_to_group("hill_nav_source")
	var count := 0
	var cz := (NORTH_Z + SOUTH_Z) * 0.5
	var half_z := (SOUTH_Z - NORTH_Z) * 0.5
	# Pines beyond the edges, thinning into the fells.
	var bands := [[2.2, 0.8, 3.0], [5.0, 0.8, 3.4], [9.0, 0.85, 4.2], [14.0, 0.7, 5.0], [21.0, 0.6, 6.0], [30.0, 0.5, 7.5]]
	for band in bands:
		var off: float = band[0]
		var density: float = band[1]
		var spacing: float = band[2]
		var hx := HALF_X + off
		var hz := half_z + off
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
			p += Vector2(rng.randf_range(-1.0, 1.0), cz + rng.randf_range(-1.0, 1.0))
			if rng.randf() > density:
				continue
			# Keep the roads beyond the arches clear.
			if p.y > SOUTH_Z and (absf(p.x - MARKET_GATE.x) < 3.2 or absf(p.x - STATION_GATE.x) < 3.2):
				continue
			var far := off > 5.5
			var kind := "pine_far" if off > 8.0 else ("pine_large" if off > 4.0 and rng.randf() < 0.5 else
				("pine_medium" if rng.randf() < 0.65 else "pine_small"))
			var tr := _inst(nature, ENV + kind + ".glb", "Pine%03d" % count, _g(p.x, p.y, -0.15),
				rng.randf_range(0, 360), rng.randf_range(0.85, 1.2))
			if far:
				tr.set_meta("far", true)
			count += 1
	# Pines and rocks on the slope: landmarks, and cover on the way up.
	var inner := [[Vector2(4.0, 6.0), "pine_medium"], [Vector2(-8.2, 4.5), "pine_small"], [Vector2(8.5, -11.5), "pine_medium"],
		[Vector2(-8.8, -13.0), "pine_small"], [Vector2(18.5, 5.5), "pine_large"], [Vector2(19.5, -12.0), "pine_medium"],
		[Vector2(-20.5, -4.0), "pine_medium"], [Vector2(-20.0, 8.0), "pine_small"], [Vector2(16.5, -23.0), "pine_small"],
		[Vector2(-5.0, -25.5), "pine_medium"], [Vector2(21.0, -27.0), "pine_large"], [Vector2(-1.0, -14.0), "pine_small"],
		[Vector2(21.0, 16.5), "pine_small"], [Vector2(-21.5, -22.0), "pine_medium"]]
	for i in inner.size():
		var p: Vector2 = inner[i][0]
		_inst(nature, ENV + String(inner[i][1]) + ".glb", "PineInner%02d" % i, _g(p.x, p.y, -0.2), rng.randf_range(0, 360), 0.95)
		placed.append(p)
	var rocks := [Vector2(0.8, 8.6), Vector2(15.5, 2.0), Vector2(-9.6, -2.6), Vector2(7.2, -8.4), Vector2(-18.5, -16.0),
		Vector2(10.5, -17.6), Vector2(-20.6, 13.5), Vector2(-7.5, 8.8), Vector2(17.8, -6.0)]
	var kinds := ["rock_a", "rock_b", "rock_c"]
	for i in rocks.size():
		var p: Vector2 = rocks[i]
		_inst(nature, ENV + kinds[i % 3] + ".glb", "Rock%02d" % i, _g(p.x, p.y, -0.12), rng.randf_range(0, 360),
			rng.randf_range(0.9, 1.3))
		placed.append(p)
	var shrubs := [Vector2(2.0, 0.5), Vector2(-6.0, -17.0), Vector2(14.0, 9.0), Vector2(-18.0, 2.0), Vector2(11.0, -24.5)]
	for i in shrubs.size():
		var p: Vector2 = shrubs[i]
		_inst(nature, ENV + "shrub.glb", "Shrub%d" % i, _g(p.x, p.y, -0.05), rng.randf_range(0, 360), rng.randf_range(0.8, 1.2))
	# Drifts along the inside of the edges, clear of the run.
	var banks := ["snowbank_a", "snowbank_b", "snowbank_c"]
	var k := 0
	for z in [18.0, 9.0, 1.0, -8.0, -16.0, -25.0]:
		for sx in [-1, 1]:
			var x: float = sx * (HALF_X - 1.3)
			_inst(nature, ENV + banks[k % 3] + ".glb", "Drift%02d" % k, _g(x, z + rng.randf_range(-1.5, 1.5), -0.15),
				90.0 * sx + rng.randf_range(-8, 8), rng.randf_range(0.6, 0.8))
			k += 1
	for x in [-19.0, -9.0, 0.0, 10.0, 19.0]:
		_inst(nature, ENV + banks[k % 3] + ".glb", "Drift%02d" % k, _g(x, NORTH_Z + 1.3, -0.15), rng.randf_range(-8, 8),
			rng.randf_range(0.6, 0.8))
		k += 1
	for x in [-19.5, -6.0, 5.0, 19.5]:
		_inst(nature, ENV + banks[k % 3] + ".glb", "Drift%02d" % k, Vector3(x, -0.12, SOUTH_Z - 1.3), 180.0 + rng.randf_range(-6, 6),
			rng.randf_range(0.55, 0.7))
		k += 1


func _build_lights_and_probe() -> void:
	for key: String in _lamp_tops:
		var o := OmniLight3D.new()
		o.position = _lamp_tops[key]
		o.light_color = Color("#FFD98A")
		o.light_energy = 0.35
		o.omni_range = 2.2
		o.shadow_enabled = false
		_add(world, o, "Glow" + key)
	var fire := OmniLight3D.new()
	fire.position = BONFIRE + Vector3(0, 0.9, 0)
	fire.light_color = Color("#FFB45E")
	fire.light_energy = 1.0
	fire.omni_range = 4.0
	fire.shadow_enabled = false
	_add(world, fire, "GlowBonfire")
	var probe := ReflectionProbe.new()
	probe.position = Vector3(0, 5.0, -4.0)
	probe.size = Vector3(58, 18, 62)
	probe.origin_offset = Vector3(0, -3.0, 14.0)
	probe.box_projection = false
	probe.update_mode = ReflectionProbe.UPDATE_ONCE
	probe.intensity = 0.7
	probe.max_distance = 70.0
	probe.ambient_mode = ReflectionProbe.AMBIENT_DISABLED
	_add(world, probe, "HillReflections")


# --- markers --------------------------------------------------------------------------

func _build_markers() -> void:
	_marker("GooseSpawn", MARKET_GATE + Vector3(0, 0.1, -2.4), 0.0)
	_marker("FromMarket", MARKET_GATE + Vector3(0, 0.1, -2.4), 0.0)
	_marker("FromStation", STATION_GATE + Vector3(0, 0.1, -2.6), 0.0)
	_marker("MarketGate", MARKET_GATE)
	_marker("StationGate", STATION_GATE)
	_marker("MarketBeyond", MARKET_GATE + Vector3(0, 0, WALL_T * 0.5 + POCKET_DEPTH * 0.5))
	_marker("StationBeyond", STATION_GATE + Vector3(0, 0, WALL_T * 0.5 + POCKET_DEPTH * 0.5))
	_marker("GateSpot", STATION_GATE + Vector3(0, 0, -2.0))
	_marker("Shed", SHED, SHED_YAW)
	_marker("ShedDoor", _local(SHED, SHED_YAW, DOOR_HINGE), SHED_YAW)
	_marker("Rack", RACK)
	_marker("TobogganPark", TOBOGGAN, 0.0)
	_marker("Bucket", BUCKET)
	_marker("Bonfire", BONFIRE)
	_marker("LostBox", LOST_BOX, LOST_BOX_YAW)
	var fc := Terrain.FORT
	var fy := T.height(fc.x, fc.y)
	_marker("Fort", Vector3(fc.x, fy, fc.y))
	_marker("FortFlag", Vector3(fc.x - 1.3, fy, fc.y - 0.2))
	_marker("FortPile", Vector3(fc.x + 1.0, fy, fc.y - 1.35))
	_marker("FortCrate", Vector3(fc.x - 1.45, fy + 0.48, fc.y + 1.35))
	_marker("FortGap", Vector3(fc.x + 2.6, fy, fc.y))
	var sc := Terrain.SCULPT
	var sy := T.height(sc.x, sc.y)
	_marker("Sculpture", Vector3(sc.x, sy, sc.y), _bear_yaw())
	_marker("BearNeck", Vector3(sc.x, sy - 0.02 + 1.25, sc.y), _bear_yaw())
	_marker("SculptCrate", Vector3(sc.x + 1.9, sy + 0.48, sc.y + 1.0))
	_marker("SculptDrift", Vector3(sc.x + 1.2, sy, sc.y - 2.5))
	_marker("Cairn", _g(CAIRN.x, CAIRN.y))
	_marker("FlagPlant", _g(CAIRN.x + 0.85, CAIRN.y + 0.45))
	_marker("RunBanner", _g(RUN_X, BANNER_Z))
	_marker("RunTop", _g(RUN_X, Terrain.RUN_START_Z))
	_marker("RunBottom", _g(RUN_X, Terrain.RUN_REST_Z))
	_marker("SledgerTop", _g(RUN_X + 2.3, -20.6))
	_marker("SledgerMid", _g(RUN_X + 3.6, -2.0))
	_marker("SledgerBottom", _g(RUN_X + 2.6, Terrain.RUN_REST_Z - 1.0))
	_marker("TobogganStart", _g(RUN_X, -21.2))


# --- navigation -----------------------------------------------------------------------

func _bake_navigation() -> void:
	var region := NavigationRegion3D.new()
	_add(world, region, "NavigationRegion3D")
	var nm := NavigationMesh.new()
	nm.geometry_parsed_geometry_type = NavigationMesh.PARSED_GEOMETRY_STATIC_COLLIDERS
	nm.geometry_collision_mask = 1
	nm.geometry_source_geometry_mode = NavigationMesh.SOURCE_GEOMETRY_GROUPS_WITH_CHILDREN
	nm.geometry_source_group_name = &"hill_nav_source"
	nm.cell_size = 0.25
	nm.cell_height = 0.25
	nm.agent_height = 1.7
	nm.agent_radius = 0.25
	nm.agent_max_climb = 0.3
	nm.agent_max_slope = 35.0
	nm.region_min_size = 4.0
	nm.filter_baking_aabb = AABB(Vector3(-HALF_X - 0.2, -2.0, NORTH_Z - 0.2),
		Vector3(HALF_X * 2 + 0.4, 14.0, SOUTH_Z - NORTH_Z + POCKET_DEPTH + 1.2))
	region.navigation_mesh = nm
	structures.add_to_group("hill_nav_source")
	var src := NavigationMeshSourceGeometryData3D.new()
	NavigationServer3D.parse_source_geometry_data(nm, src, world)
	NavigationServer3D.bake_from_source_geometry_data(nm, src)
	_keep_connected(nm, Vector3(6.0, 0, 18.0))
	ResourceSaver.save(nm, DIR + "hill_navmesh.res")
	region.navigation_mesh = load(DIR + "hill_navmesh.res")
	print("navmesh polygons: ", nm.get_polygon_count(), " vertices: ", nm.vertices.size())


## Removes navmesh islands (wall tops, the shed roof, log seats) not connected to `seed`.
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
	var start := -1
	var best := 1e9
	for i in polys.size():
		var c := Vector3.ZERO
		for vi in polys[i]:
			c += verts[vi]
		c /= polys[i].size()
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
		if seen.has(i):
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
