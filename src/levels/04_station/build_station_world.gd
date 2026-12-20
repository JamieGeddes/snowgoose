extends SceneTree
## Generates res://src/levels/04_station/station_world.tscn (Level 4 static world) from the
## Blender assets: the walled yard, the track with its platform and ramps, the station building,
## the train standing at the platform, signal, lever frame, water crane, level crossing, tunnel
## mouth, platform furniture, pines and drifts, lights, markers and a baked navmesh.
## Run: godot --headless --path . -s res://src/levels/04_station/build_station_world.gd
## Re-run after changing layout or assets. Everything is deterministic.
##
## Layout (1 unit = 1 m, -Z north): the yard is x in [-28, 28], z in [-18, 18], walled all
## round. The track runs east-west at z = 14 from the tunnel mouth in the west wall to the
## buffer stop by the east wall; the platform (top 0.5 m) is on its north side, x -10..18, with
## a ramp at each end. The station building stands on raised ground behind the platform, its
## canopy reaching over it. The hill arch is in the north wall at x = 22; the road to the
## Town Square crosses the track at x = -22 and leaves through the south wall.
## Station props have no colliders of their own; they get shapes here.

const OUT := "res://src/levels/04_station/station_world.tscn"
const DIR := "res://src/levels/04_station/"
const PROPS := "res://assets/props/"
const ENV := "res://assets/environment/"

const HALF_X := 28.0
const NORTH_Z := -14.0
const SOUTH_Z := 18.0
## Middle and half-depth of the walled rectangle.
const MID_Z := (NORTH_Z + SOUTH_Z) * 0.5
const HALF_Z := (SOUTH_Z - NORTH_Z) * 0.5
const WALL_T := 0.5
const WALL_H := 4.0
const ARCH_OPEN := 2.4
const POCKET_DEPTH := 4.0
const HILL_GATE := Vector3(22.0, 0.0, NORTH_Z)
const SQUARE_GATE := Vector3(-22.0, 0.0, SOUTH_Z)

const TRACK_Z := 14.0
const TRACK_X0 := -32.0
const TRACK_X1 := 28.0
const PLAT_TOP := 0.5
## platform_edge sits 2.6 m north of the track centreline; tiles run every 4 m along X.
const PLAT_Z := TRACK_Z - 2.6
const PLAT_X0 := -10.0
const PLAT_X1 := 18.0
const PLAT_BACK := PLAT_Z - 1.5
const PLAT_FRONT := PLAT_Z + 1.5

## The building's origin is on the raised ground behind the platform, so its canopy posts
## (building z +4.05) stand on the paving.
const BUILDING := Vector3(0.0, PLAT_TOP, 7.95)
const ENGINE_X := -5.0
const CARRIAGE_X := ENGINE_X + 5.75
const VAN_X := CARRIAGE_X + 5.25

const CRANE := Vector3(-6.0, PLAT_TOP, 10.5)
const LECTERN := Vector3(-9.0, PLAT_TOP, 10.75)
const OPEN_CASE := Vector3(0.9, PLAT_TOP, 10.55)
## The open case's lid stands at this angle about its hinge (0 is shut).
const CASE_LID_OPEN := -105.0
const BENCH := Vector3(3.0, PLAT_TOP, 10.5)
## Squashed so the seat matches the villagers' sitting pose (as the market's wicker chair).
const BENCH_Y_SCALE := 0.68
const SUITCASE := Vector3(4.35, PLAT_TOP, 10.6)
const BOARD := Vector3(8.0, PLAT_TOP, 10.35)
const CLOCK := Vector3(10.2, PLAT_TOP, 10.45)
const TROLLEY := Vector3(12.3, PLAT_TOP, 10.6)
const PORTER_CRATE := Vector3(13.9, PLAT_TOP, 10.35)
const CRATE_Y_SCALE := 0.62
const NAME_BOARD := Vector3(15.6, PLAT_TOP, 10.15)

const SIGNAL := Vector3(-16.5, 0.0, 12.25)
const LEVER_FRAME := Vector3(-15.0, 0.0, 9.6)
const COAL := Vector3(-8.5, 0.0, 7.3)
const CROSSING_X := -22.0
const GATES_N_Z := 12.3
const GATES_S_Z := 15.7
const BUFFER := Vector3(25.2, 0.0, TRACK_Z)
const TUNNEL := Vector3(-HALF_X, 0.0, TRACK_Z)
const TOBOGGAN := Vector3(25.3, 0.0, -10.6)

var noise := FastNoiseLite.new()
var rng := RandomNumberGenerator.new()
var world: Node3D
var markers: Node3D
var structures: Node3D
var nature: Node3D
var gates: Node3D
var train: Node3D
var placed: Array[Vector2] = []
var _lamp_tops: Dictionary = {}


func _initialize() -> void:
	noise.seed = 41
	noise.frequency = 0.05
	rng.seed = 2028
	world = Node3D.new()
	world.name = "StationWorld"
	get_root().add_child.call_deferred(world)
	_add(world, load("res://src/art/winter_environment.tscn").instantiate(), "WinterEnvironment")
	structures = _node(world, "Structures")
	nature = _node(world, "Nature")
	gates = _node(world, "Gates")
	train = _node(world, "Train")
	markers = _node(world, "Markers")


var _started := false


func _process(_delta: float) -> bool:
	if _started or not world.is_inside_tree():
		return false
	_started = true
	_build_terrain()
	_build_walls()
	_build_tunnel()
	_build_track()
	_build_platform()
	_build_building()
	_build_train()
	_build_signal()
	_build_crane()
	_build_furniture()
	_build_crossing()
	_build_yard()
	_build_lamps()
	_build_nature()
	_build_lights_and_probe()
	_build_markers()
	_bake_navigation()
	get_root().remove_child(world)
	world.set_script(load(DIR + "station_world.gd"))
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


## Box from its min and max corners (body-local).
func _span(body: Node3D, a: Vector3, b: Vector3, n := "Shape") -> CollisionShape3D:
	return _box(body, (b - a).abs(), (a + b) * 0.5, n)


## A seat a villager sits in (SIT snaps them onto it): solid to the goose only, on the npc
## layer as the pond's hole lid is, so it neither pushes the sitter off nor holes the navmesh.
func _goose_only(parent: Node3D, a: Vector3, b: Vector3) -> void:
	var body := _body(parent, "Seat", Vector3.ZERO)
	body.collision_layer = 1 << 2
	_span(body, a, b)


## The bench and crate models bring colliders of their own; a seat must not have them (the
## world script frees them at run time; here they just stay out of the navmesh bake).
func _no_bodies(model: Node3D) -> void:
	for b in model.find_children("*", "CollisionObject3D", true, false):
		(b as CollisionObject3D).collision_layer = 0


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


# --- ground ----------------------------------------------------------------------------

## Signed distance outside the walled rectangle (negative inside).
func _outside(p: Vector2) -> float:
	var q := Vector2(absf(p.x) - HALF_X, absf(p.y - MID_Z) - HALF_Z)
	return Vector2(maxf(q.x, 0.0), maxf(q.y, 0.0)).length() + minf(maxf(q.x, q.y), 0.0)


## 0..1: on the trodden road beyond an arch.
func _road(p: Vector2) -> float:
	var south := (1.0 - smoothstep(1.4, 2.6, absf(p.x - SQUARE_GATE.x))) * smoothstep(SOUTH_Z - 0.5, SOUTH_Z + 0.5, p.y)
	var north := (1.0 - smoothstep(1.4, 2.6, absf(p.x - HILL_GATE.x))) * smoothstep(-NORTH_Z - 0.5, -NORTH_Z + 0.5, -p.y)
	return clampf(maxf(south, north), 0.0, 1.0)


## 0..1: on a trodden path inside the yard.
func path_amount(x: float, z: float) -> float:
	var p := Vector2(x, z)
	var best := _road(p)
	var lines: Array = [
		# From the hill arch down to the forecourt behind the building.
		[Vector2(22, -15), Vector2(21.5, -9), Vector2(15, -3), Vector2(6, 1.5), Vector2(0, 3.5)],
		# Forecourt west, to the coal bunker and the crossing road.
		[Vector2(0, 3.5), Vector2(-9, 4.0), Vector2(-17, 5), Vector2(-21.5, 8.5), Vector2(-22, 12)],
		# Across the crossing and out through the south arch.
		[Vector2(-22, 12), Vector2(-22, 19)],
		# Up to the ramps at each end of the platform.
		[Vector2(15, -3), Vector2(20.5, 4), Vector2(22.5, 11.4)],
		[Vector2(-9, 4.0), Vector2(-13.5, 7.5), Vector2(-14.5, 11.4)],
	]
	for line: Array in lines:
		for i in line.size() - 1:
			var c := Geometry2D.get_closest_point_to_segment(p, line[i], line[i + 1])
			var w := 0.9 + noise.get_noise_2d(x * 2.0, z * 2.0) * 0.25
			best = maxf(best, 1.0 - smoothstep(w * 0.6, w * 1.5, p.distance_to(c)))
	return clampf(best, 0.0, 1.0)


func height(x: float, z: float) -> float:
	var p := Vector2(x, z)
	var d := _outside(p)
	if d < 0.6:
		# The raised ground the building stands on, banked off behind it.
		# Square-sided under the building's ends, so it never makes a snow ramp up to the back
		# of the platform (the goose could not climb it; the navmesh thought it could).
		if z > 10.2 or absf(x - BUILDING.x) > 4.75:
			return 0.0
		return PLAT_TOP * (1.0 - smoothstep(0.0, 1.0, maxf(5.5 - z, 0.0)))
	# The tunnel's lining tube runs back into the hill: the ground inside it stays at track level.
	if x > TUNNEL.x - 3.6 and absf(z - TUNNEL.z) < 2.75:
		return 0.0
	# The pockets beyond the arches are dead flat.
	for g: Vector3 in [HILL_GATE, SQUARE_GATE]:
		if absf(x - g.x) < ARCH_OPEN * 0.5 + 1.0 and d < POCKET_DEPTH + 1.0:
			return 0.0
	var h := smoothstep(0.6, 8.0, d) * 0.9 + smoothstep(8.0, 45.0, d) * 6.0
	h += noise.get_noise_2d(x * 0.5 + 100.0, z * 0.5) * smoothstep(3.0, 25.0, d) * 2.0
	# The line runs into a cutting under a snowy hill beyond the west wall; it buries the
	# tunnel's lining.
	h += smoothstep(-28.2, -31.0, x) * 4.4 + smoothstep(-31.0, -60.0, x) * 3.0
	# The sledging hill rises beyond the north wall.
	h += smoothstep(0.0, 40.0, NORTH_Z - z) * smoothstep(-20.0, 30.0, x) * 9.0
	# Keep the roads out of each arch level for a few metres.
	h *= 1.0 - _road(p) * (1.0 - smoothstep(POCKET_DEPTH, POCKET_DEPTH + 8.0, d))
	return h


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
			st.set_color(Color(1.0, 1.0 - path_amount(x, z) * 0.9, 1.0, 1.0) if detail else Color(1, 1, 1, 1))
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
	var snow: Material = load("res://src/art/snow_material.tres")
	var body := StaticBody3D.new()
	_add(world, body, "Terrain")
	body.add_to_group("station_nav_source")
	var inner := _grid_mesh(-36.0, 36.0, -26.0, 26.0, 0.5, Rect2(), 0.0, true)
	ResourceSaver.save(inner, DIR + "terrain_inner.res")
	var mi := MeshInstance3D.new()
	mi.mesh = load(DIR + "terrain_inner.res")
	mi.material_override = snow
	_add(body, mi, "Ground")
	var shape := CollisionShape3D.new()
	shape.shape = mi.mesh.create_trimesh_shape()
	_add(body, shape, "GroundShape")
	var outer := _grid_mesh(-110.0, 110.0, -110.0, 100.0, 2.5, Rect2(-35.0, -25.0, 70.0, 50.0), 0.03, false)
	ResourceSaver.save(outer, DIR + "terrain_outer.res")
	var mo := MeshInstance3D.new()
	mo.mesh = load(DIR + "terrain_outer.res")
	mo.material_override = snow
	_add(world, mo, "FarGround")


# --- walls -----------------------------------------------------------------------------

func _build_walls() -> void:
	var walls := _node(structures, "Walls")
	# North and south walls: 14 sections centred at x = -26..26; an arch replaces one of each.
	for side in [-1, 1]:
		var z: float = SOUTH_Z if side > 0 else NORTH_Z
		var gate := SQUARE_GATE if side > 0 else HILL_GATE
		for k in 14:
			var x := -26.0 + k * 4.0
			var is_arch := absf(x - gate.x) < 0.1
			_wall_piece(walls, Vector3(x, 0, z), 0.0 if side > 0 else 180.0, is_arch,
				"%s%s%02d" % ["Arch" if is_arch else "Wall", "S" if side > 0 else "N", k])
	# East and west walls: 8 sections centred at z = -12..16; the tunnel mouth replaces the
	# two western ones beside the track.
	for side in [-1, 1]:
		var x: float = side * HALF_X
		for k in 8:
			var z := NORTH_Z + 2.0 + k * 4.0
			if side < 0 and absf(z - TRACK_Z) < 2.5:
				continue
			_wall_piece(walls, Vector3(x, 0, z), 90.0 * side, false, "Wall%s%02d" % ["E" if side > 0 else "W", k])
	for sx in [-1, 1]:
		for sz in [-1, 1]:
			var body := _body(walls, "WallCorner%s%s" % ["E" if sx > 0 else "W", "S" if sz > 0 else "N"],
				Vector3(sx * HALF_X, 0, SOUTH_Z if sz > 0 else NORTH_Z))
			_box(body, Vector3(0.64, WALL_H, 0.64), Vector3(0, WALL_H * 0.5, 0))
	# Walkable pockets beyond the arches, closed off by invisible walls.
	for g: Vector3 in [HILL_GATE, SQUARE_GATE]:
		var out := signf(g.z)
		var body := _body(structures, "Pocket%s" % ("South" if out > 0 else "North"), Vector3(g.x, 0, g.z))
		var mid := out * (WALL_T * 0.5 + POCKET_DEPTH * 0.5)
		for sx in [-1, 1]:
			_box(body, Vector3(0.6, WALL_H, POCKET_DEPTH), Vector3(sx * (ARCH_OPEN * 0.5 + 0.3), WALL_H * 0.5, mid),
				"Side%d" % (sx + 1))
		_box(body, Vector3(ARCH_OPEN + 1.2, WALL_H, 0.6), Vector3(0, WALL_H * 0.5, out * (WALL_T * 0.5 + POCKET_DEPTH + 0.3)), "End")
		for sx in [-1, 1]:
			_inst(structures, ENV + "snowbank_b.glb", "PocketDrift%s%d" % ["S" if out > 0 else "N", sx + 1],
				Vector3(g.x + sx * (ARCH_OPEN * 0.5 + 1.0), -0.1, g.z + out * 2.6), 90.0 + sx * 8.0, 0.75)
	# South of the track the strip along the wall is banked snow: only the crossing road leads
	# through it to the arch.
	var strip := _body(structures, "SouthStrip", Vector3.ZERO)
	var road_w := 1.9 + 0.12
	_span(strip, Vector3(-HALF_X, 0, TRACK_Z + 1.35), Vector3(CROSSING_X - road_w, WALL_H, SOUTH_Z), "West")
	_span(strip, Vector3(CROSSING_X + road_w, 0, TRACK_Z + 1.35), Vector3(HALF_X, WALL_H, SOUTH_Z), "East")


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


func _build_tunnel() -> void:
	# Faces east into the yard; its own +Z is world +X.
	var t := _body(structures, "TunnelMouth", TUNNEL, 90.0)
	_model(t, "tunnel_mouth")
	for sx in [-1, 1]:
		_span(t, Vector3(sx * 2.25, 0, -0.4), Vector3(sx * 4.1, WALL_H, 0.75), "Pier%d" % (sx + 1))
		_span(t, Vector3(sx * 2.25, 0, -3.1), Vector3(sx * 2.6, WALL_H, -0.4), "Lining%d" % (sx + 1))
	_span(t, Vector3(-2.25, 2.9, -0.4), Vector3(2.25, WALL_H, 0.75), "Crown")
	_span(t, Vector3(-2.6, 0, -3.4), Vector3(2.6, WALL_H, -3.1), "Back")
	placed.append(Vector2(TUNNEL.x, TUNNEL.z))


# --- track and platform ---------------------------------------------------------------

func _build_track() -> void:
	var track := _node(structures, "Track")
	var k := 0
	var x := TRACK_X0 + 2.0
	while x < TRACK_X1:
		_inst(track, PROPS + "track_section.glb", "Track%02d" % k, Vector3(x, 0, TRACK_Z))
		k += 1
		x += 4.0
	var stop := _body(structures, "BufferStop", BUFFER)
	_model(stop, "buffer_stop")
	_span(stop, Vector3(-0.65, 0.0, -0.95), Vector3(1.4, 1.08, 0.95))


func _build_platform() -> void:
	var plat := _body(structures, "Platform", Vector3(0, 0, PLAT_Z))
	var k := 0
	var x := PLAT_X0 + 2.0
	while x < PLAT_X1:
		_model(plat, "platform_edge", "Edge%02d" % k, Vector3(x, 0, 0))
		k += 1
		x += 4.0
	_span(plat, Vector3(PLAT_X0, 0, -1.5), Vector3(PLAT_X1, PLAT_TOP, 1.5), "Deck")
	# Ramps: centre 1.5 m beyond each end, rising towards the platform. The east one is the
	# west one mirrored (scale.x = -1 keeps the coping on the track side).
	for side in [-1, 1]:
		var cx: float = (PLAT_X0 - 1.5) if side < 0 else (PLAT_X1 + 1.5)
		var ramp := _body(structures, "Ramp%s" % ("West" if side < 0 else "East"), Vector3(cx, 0, PLAT_Z))
		_model(ramp, "platform_ramp", "Model", Vector3.ZERO, Vector3(-1 if side > 0 else 1, 1, 1))
		var low: float = 1.5 * side  # the ground end: x -1.5 for the west ramp, +1.5 for the east
		var high := -low
		var pts := PackedVector3Array()
		for z in [-1.5, 1.5]:
			pts.append(Vector3(low, 0.0, z))
			pts.append(Vector3(high, 0.0, z))
			pts.append(Vector3(high, PLAT_TOP, z))
		var cs := CollisionShape3D.new()
		var shape := ConvexPolygonShape3D.new()
		shape.points = pts
		cs.shape = shape
		_add(ramp, cs, "Shape")
		# Kerbs along both sides: the goose cannot step up a ramp's side, so neither may the
		# navmesh (its climb would let paths cut on where the side is still low).
		for sz in [-1, 1]:
			_span(ramp, Vector3(-1.5, 0, sz * 1.5 - 0.05), Vector3(1.5, 0.65, sz * 1.5 + 0.05), "Kerb%d" % (sz + 1))


func _build_building() -> void:
	var b := _body(structures, "StationBuilding", BUILDING)
	_model(b, "station_building")
	var h := WALL_H
	# Solid apart from the clerk's booth (x -4.35..-1.85, z 0.25..1.85), its open doorway and
	# the ticket hatch above the counter.
	_span(b, Vector3(-4.5, 0, -2.0), Vector3(4.5, h, 0.25), "Back")
	_span(b, Vector3(-1.85, 0, 0.25), Vector3(4.5, h, 2.0), "East")
	_span(b, Vector3(-4.5, 0, 0.25), Vector3(-4.35, h, 2.0), "BoothWest")
	_span(b, Vector3(-4.5, 0, 1.85), Vector3(-4.05, h, 2.0), "FrontWest")
	_span(b, Vector3(-4.05, 0, 1.6), Vector3(-3.05, 0.75, 2.35), "Counter")
	_span(b, Vector3(-4.05, 1.75, 1.85), Vector3(-3.05, h, 2.0), "OverHatch")
	# The doorway's jambs are a little slimmer than they look, so the 0.8 m opening survives
	# the navmesh's agent radius; the lintel stays above the agent height.
	_span(b, Vector3(-3.05, 0, 1.85), Vector3(-2.85, h, 2.0), "FrontMid")
	_span(b, Vector3(-2.85, 2.3, 1.85), Vector3(-1.85, h, 2.0), "Lintel")
	for px in [-4.2, -1.4, 1.75, 4.2]:
		_cyl(b, 0.09, 2.9, Vector3(px, 1.45, 4.05), "Post%d" % int(px * 10))
	placed.append(Vector2(BUILDING.x, BUILDING.z))


# --- the train --------------------------------------------------------------------------

func _build_train() -> void:
	train.position = Vector3(0, 0, TRACK_Z)
	var engine := _body(train, "Engine", Vector3(ENGINE_X, 0, 0))
	_model(engine, "tank_engine")
	# Down to the ground: a collider floating at wheel height gets walked on underneath by
	# the navmesh bake (its underside is within climbing height of the track bed).
	_span(engine, Vector3(-2.75, 0.0, -1.02), Vector3(2.75, 2.8, 1.02))
	var carriage := _body(train, "Carriage", Vector3(CARRIAGE_X, 0, 0))
	_model(carriage, "carriage")
	_span(carriage, Vector3(-3.0, 0.0, -1.0), Vector3(3.0, 3.0, 1.0))
	# Van: floor level with the platform, doorway on the platform side (x -0.9..0.9).
	var van := _body(train, "Van", Vector3(VAN_X, 0, 0))
	_model(van, "luggage_van")
	_span(van, Vector3(-2.0, 0.0, -0.95), Vector3(2.0, 0.5, 0.95), "Floor")
	_span(van, Vector3(-0.9, 0.0, -1.2), Vector3(0.9, 0.5, -0.95), "DoorStep")
	# Walls and roof run up to the roof's top, not the ceiling (2.44): the bake rounds heights
	# up to whole voxels, and 1.94 m of headroom came out too low for a villager.
	_span(van, Vector3(-2.0, 0.5, -0.97), Vector3(-0.9, 2.9, -0.87), "WallDoorW")
	_span(van, Vector3(0.9, 0.5, -0.97), Vector3(2.0, 2.9, -0.87), "WallDoorE")
	# No collider for the lintel (2.2 m): kept clear up to the roof, or the navmesh's height
	# voxels shut the doorway.
	_span(van, Vector3(-2.0, 0.5, 0.87), Vector3(2.0, 2.9, 0.97), "WallFar")
	for sx in [-1, 1]:
		_span(van, Vector3(sx * 1.92, 0.5, -0.95), Vector3(sx * 2.02, 2.9, 0.95), "End%d" % (sx + 1))
	_span(van, Vector3(-2.0, 2.9, -1.0), Vector3(2.0, 2.98, 1.0), "Roof")


# --- signal, lever frame, water crane -------------------------------------------------------

func _build_signal() -> void:
	# The signal faces the driver of a westbound train (its +Z towards the east).
	var sig := _body(structures, "Signal", SIGNAL, 90.0)
	_model(sig, "signal_post")
	_box(sig, Vector3(0.24, 4.5, 0.24), Vector3(0, 2.25, 0))
	var arm := _node(sig, "Arm")
	arm.position = Vector3(0, 3.9, 0.13)
	_model(arm, "signal_arm")
	# The signalman stands on the frame's +Z side; turned round, that is the yard side.
	var frame := _body(structures, "LeverFrame", LEVER_FRAME, 180.0)
	_model(frame, "lever_frame")
	_span(frame, Vector3(-0.38, 0, -0.5), Vector3(0.38, 0.3, 0.5))
	var lever := _node(frame, "Lever")
	lever.position = Vector3(0, 0.15, 0)
	lever.rotation_degrees.x = -25.0
	_model(lever, "signal_lever")
	placed.append(Vector2(SIGNAL.x, SIGNAL.z))
	placed.append(Vector2(LEVER_FRAME.x, LEVER_FRAME.z))


func _build_crane() -> void:
	# Arm out over the edge of the platform towards the engine.
	var crane := _body(structures, "WaterCrane", CRANE)
	_model(crane, "water_crane")
	_cyl(crane, 0.24, 3.4, Vector3(0, 1.7, 0))
	var chain := _node(crane, "Chain")
	chain.position = Vector3(0.2, 2.92, 1.0)
	_model(chain, "crane_chain")


# --- platform furniture ------------------------------------------------------------------

func _build_furniture() -> void:
	var lectern := _body(structures, "Lectern", LECTERN)
	_model(lectern, "lectern")
	_span(lectern, Vector3(-0.2, 0, -0.2), Vector3(0.2, 1.1, 0.16))

	# The empty case: a tray and a separate lid on its hinge, so the level can shut it once packed.
	var case_open := _body(structures, "OpenSuitcase", OPEN_CASE)
	_model(case_open, "suitcase_tray")
	_span(case_open, Vector3(-0.4, 0, -0.27), Vector3(0.4, 0.06, 0.27), "Tray")
	var lid := _body(case_open, "Lid", Vector3(0, 0.16, -0.265))
	lid.rotation_degrees.x = CASE_LID_OPEN
	_model(lid, "suitcase_lid")
	_span(lid, Vector3(-0.4, -0.01, 0.0), Vector3(0.4, 0.1, 0.53))

	var bench := _body(structures, "Bench", BENCH)
	_no_bodies(_model(bench, "bench", "Model", Vector3.ZERO, Vector3(1, BENCH_Y_SCALE, 1)))
	_span(bench, Vector3(-0.8, 0.25, -0.46), Vector3(0.8, 1.0 * BENCH_Y_SCALE, -0.3), "Back")
	_goose_only(bench, Vector3(-0.8, 0, -0.3), Vector3(0.8, 0.45 * BENCH_Y_SCALE, 0.28))

	var board := _body(structures, "DeparturesBoard", BOARD)
	_model(board, "departures_board", "OnTime")
	var cancelled := _model(board, "departures_board_cancelled", "Cancelled")
	cancelled.visible = false
	_span(board, Vector3(-0.85, 0, -0.25), Vector3(0.85, 1.53, 0.2))

	var clock := _body(structures, "PlatformClock", CLOCK)
	_model(clock, "platform_clock")
	_cyl(clock, 0.12, 2.68, Vector3(0, 1.34, 0))

	var crate := _node(structures, "PorterCrate")
	crate.position = PORTER_CRATE
	crate.rotation_degrees.y = 8.0
	_no_bodies(_model(crate, "crate", "Model", Vector3.ZERO, Vector3(1, CRATE_Y_SCALE, 1)))
	_goose_only(crate, Vector3(-0.27, 0, -0.27), Vector3(0.27, 0.48 * CRATE_Y_SCALE, 0.27))

	var name_board := _body(structures, "NameBoard", NAME_BOARD)
	_model(name_board, "station_name_board")
	for sx in [-1, 1]:
		_box(name_board, Vector3(0.14, 2.4, 0.14), Vector3(sx * 1.3, 1.2, 0), "Post%d" % (sx + 1))

	# The porter's trolley moves about with him: it is kept out of the navmesh with the gates,
	# and solid to the goose only (villagers' paths never know where it is).
	var trolley := _node(gates, "Trolley")
	trolley.position = TROLLEY
	_model(trolley, "luggage_trolley")
	_model(trolley, "suitcase_blue", "Case", Vector3(-0.15, 0.3, 0.0), Vector3.ONE)
	_goose_only(trolley, Vector3(-0.76, 0, -0.42), Vector3(0.69, 0.8, 0.42))

	var coal := _body(structures, "CoalBunker", COAL, 180.0)
	_model(coal, "coal_bunker")
	_span(coal, Vector3(-1.14, 0, -0.84), Vector3(1.14, 0.9, 0.4))
	_span(coal, Vector3(-1.0, 0, 0.4), Vector3(1.0, 0.35, 0.95), "Heap")


# --- level crossing ------------------------------------------------------------------------

func _build_crossing() -> void:
	# Posts either side of the road on both sides of the track; the leaves (in Gates) stand
	# shut across the road while the train is in.
	for side in [-1, 1]:
		var z := GATES_N_Z if side < 0 else GATES_S_Z
		var yaw := 0.0 if side < 0 else 180.0
		var posts := _body(structures, "CrossingPosts%s" % ("North" if side < 0 else "South"), Vector3(CROSSING_X, 0, z), yaw)
		_model(posts, "crossing_gate_posts")
		for sx in [-1, 1]:
			_box(posts, Vector3(0.24, 1.74, 0.24), Vector3(sx * 1.9, 0.87, 0), "Post%d" % (sx + 1))
	var leaves := _node(gates, "CrossingGates")
	for side in [-1, 1]:
		var z := GATES_N_Z if side < 0 else GATES_S_Z
		var yaw := 0.0 if side < 0 else 180.0
		var leaf := _node(leaves, "Leaf%s" % ("North" if side < 0 else "South"))
		leaf.position = _local(Vector3(CROSSING_X, 0, z), yaw, Vector3(-1.78, 0, 0))
		leaf.rotation_degrees.y = yaw
		_model(leaf, "crossing_gate_leaf")
		var body := _body(leaf, "Body", Vector3.ZERO)
		_span(body, Vector3(0.0, 0.0, -0.08), Vector3(3.6, 1.3, 0.08))


# --- the yard -------------------------------------------------------------------------------

func _build_yard() -> void:
	var c := _node(structures, "Clutter")
	var barrels := [Vector2(-10.6, 6.2), Vector2(-11.3, 5.6), Vector2(-14.2, -6.8), Vector2(-24.6, 8.4), Vector2(24.8, 6.0),
		Vector2(8.6, 5.0)]
	for i in barrels.size():
		var b := _body(c, "Barrel%d" % i, Vector3(barrels[i].x, 0, barrels[i].y), rng.randf_range(0, 360))
		_model(b, "barrel")
		_cyl(b, 0.36, 0.9, Vector3(0, 0.45, 0))
		placed.append(barrels[i])
	var crates := [[Vector2(7.4, 5.2), 12.0], [Vector2(7.7, 4.5), -20.0], [Vector2(-24.0, 7.4), 30.0],
		[Vector2(24.2, 6.9), -8.0], [Vector2(-6.4, 6.0), 14.0], [Vector2(-13.4, -7.6), 4.0], [Vector2(-12.8, -7.0), 40.0]]
	for i in crates.size():
		var p: Vector2 = crates[i][0]
		var b := _body(c, "Crate%d" % i, Vector3(p.x, 0, p.y), crates[i][1])
		_model(b, "crate")
		_box(b, Vector3(0.54, 0.46, 0.54), Vector3(0, 0.25, 0))
		placed.append(p)
	# Goods waiting in the north-west corner of the yard: a handcart of sacks.
	var cart := _solid(c, "handcart", "Handcart", Vector3(-11.0, 0, -6.2), 25.0, 0.1)
	cart.name = "Handcart"
	for i in 3:
		_inst(c, PROPS + "sack.glb", "Sack%d" % i, Vector3(-12.2 + i * 0.55, 0, -5.2 - i * 0.2), rng.randf_range(0, 360))
	# A bench on the forecourt, looking out over the yard; logs stacked against the building.
	var fb := _body(c, "ForecourtBench", Vector3(-4.0, 0, 3.4), 180.0)
	_model(fb, "bench")
	_span(fb, Vector3(-0.8, 0, -0.46), Vector3(0.8, 0.45, 0.28))
	placed.append(Vector2(-4.0, 3.4))
	var pile := _solid(c, "woodpile", "Woodpile", Vector3(2.6, 0, 4.7), 0.0, 0.1)
	pile.name = "Woodpile"
	_inst(c, PROPS + "snowman.glb", "Snowman", Vector3(9.0, 0, -3.0), 200.0)
	placed.append(Vector2(9.0, -3.0))
	# Luggage scales on the platform by the booth.
	_solid(structures, "platform_scales", "PlatformScales", Vector3(-1.0, PLAT_TOP, 10.35), 0.0)
	# The hill's toboggan, which came through the gate at speed, nose-down in a drift.
	_inst(nature, ENV + "snowbank_a.glb", "DriftToboggan", Vector3(TOBOGGAN.x + 0.6, -0.12, TOBOGGAN.z + 0.2), 75.0, 0.6)
	var tob := _inst(structures, PROPS + "toboggan.glb", "Toboggan", TOBOGGAN + Vector3(0, 0.32, 0), 0.0)
	tob.rotation = Vector3(0.0, deg_to_rad(-58.0), deg_to_rad(-26.0))
	placed.append(Vector2(TOBOGGAN.x, TOBOGGAN.z))
	# The tunnel's lining tube sticks out of the hill: banked snow on top hides it.
	_inst(nature, ENV + "snowbank_a.glb", "DriftTunnel", Vector3(TUNNEL.x - 1.85, 4.45, TUNNEL.z), 90.0, 1.3)


func _build_lamps() -> void:
	var lamps := {"PlatformWest": Vector3(-7.4, PLAT_TOP, 10.15), "PlatformEast": Vector3(17.6, PLAT_TOP, 10.15),
		"Forecourt": Vector3(5.0, 0, 2.2), "Crossing": Vector3(-19.4, 0, 10.6), "HillRoad": Vector3(19.6, 0, -11.0),
		"Yard": Vector3(-14.0, 0, 2.8)}
	for k: String in lamps:
		var p: Vector3 = lamps[k]
		_inst(structures, PROPS + "lamp_post.glb", "LampPost" + k, p, 0.0)
		_lamp_tops[k] = p + Vector3(0, 3.05, 0)
		placed.append(Vector2(p.x, p.z))


# --- nature ---------------------------------------------------------------------------

func _build_nature() -> void:
	var count := 0
	var bands := [[2.2, 0.75, 3.0], [5.0, 0.8, 3.4], [9.0, 0.85, 4.2], [14.0, 0.7, 5.0], [21.0, 0.6, 6.0], [30.0, 0.5, 7.5]]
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
			p += Vector2(rng.randf_range(-1.0, 1.0), MID_Z + rng.randf_range(-1.0, 1.0))
			if rng.randf() > density or _road(p) > 0.0:
				continue
			# Keep the roads beyond the arches and the line west of the tunnel clear.
			if p.y > SOUTH_Z and absf(p.x - SQUARE_GATE.x) < 3.4 + (p.y - SOUTH_Z) * 0.3:
				continue
			if p.y < NORTH_Z and absf(p.x - HILL_GATE.x) < 3.4 + (NORTH_Z - p.y) * 0.3:
				continue
			# Nothing grows out of the tunnel.
			if p.x > TUNNEL.x - 6.0 and p.x < TUNNEL.x and absf(p.y - TUNNEL.z) < 4.5:
				continue
			var far := off > 5.0
			var kind := "pine_far" if off > 8.0 else ("pine_large" if off > 4.0 and rng.randf() < 0.5 else
				("pine_medium" if rng.randf() < 0.65 else "pine_small"))
			var tr := _inst(nature, ENV + kind + ".glb", "Pine%03d" % count, Vector3(p.x, height(p.x, p.y) - 0.15, p.y),
				rng.randf_range(0, 360), rng.randf_range(0.85, 1.2))
			if far:
				tr.set_meta("far", true)
			count += 1
	# Pines inside the walls: landmarks and cover in the yard.
	var inner := [[Vector2(-25.0, -11.0), "pine_medium"], [Vector2(-21.0, -12.0), "pine_small"],
		[Vector2(-6.5, -12.0), "pine_medium"], [Vector2(3.5, -11.6), "pine_large"], [Vector2(12.5, -12.2), "pine_small"],
		[Vector2(-25.2, 0.0), "pine_medium"], [Vector2(25.4, -2.0), "pine_medium"], [Vector2(-18.5, -3.5), "pine_small"],
		[Vector2(14.0, -4.0), "pine_small"], [Vector2(25.0, 3.5), "pine_small"], [Vector2(-2.5, -5.5), "pine_medium"]]
	for i in inner.size():
		var p: Vector2 = inner[i][0]
		_inst(nature, ENV + String(inner[i][1]) + ".glb", "PineInner%02d" % i, Vector3(p.x, -0.1, p.y), rng.randf_range(0, 360), 0.95)
		placed.append(p)
	var rocks := [Vector2(-9.0, -9.5), Vector2(17.0, -7.5), Vector2(-21.0, -7.0), Vector2(5.5, -6.5)]
	var kinds := ["rock_a", "rock_b", "rock_c"]
	for i in rocks.size():
		var p: Vector2 = rocks[i]
		_inst(nature, ENV + kinds[i % 3] + ".glb", "Rock%02d" % i, Vector3(p.x, -0.12, p.y), rng.randf_range(0, 360),
			rng.randf_range(0.9, 1.2))
	var shrubs := [Vector2(-1.5, -9.5), Vector2(15.5, -11.5), Vector2(-15.0, -11.0), Vector2(21.0, -1.0), Vector2(-23.5, 2.5)]
	for i in shrubs.size():
		var p: Vector2 = shrubs[i]
		_inst(nature, ENV + "shrub.glb", "Shrub%d" % i, Vector3(p.x, -0.05, p.y), rng.randf_range(0, 360), rng.randf_range(0.8, 1.2))
	# Drifts against the inside of the walls, clear of the arches, the tunnel and the track.
	var drifts := [[Vector2(-26.6, -7.0), 90.0], [Vector2(-26.6, 4.0), 95.0], [Vector2(26.6, -8.0), -90.0],
		[Vector2(26.6, 1.0), -85.0], [Vector2(-15.0, -12.7), 0.0], [Vector2(-1.0, -12.7), 5.0], [Vector2(9.0, -12.7), -4.0],
		[Vector2(-26.4, -12.2), 45.0], [Vector2(26.6, 8.5), -95.0],
		# The banked strip south of the track.
		[Vector2(-12.0, 16.9), 180.0], [Vector2(-3.0, 17.0), 176.0], [Vector2(6.0, 16.9), 184.0], [Vector2(15.0, 17.0), 178.0],
		[Vector2(23.5, 16.9), 182.0], [Vector2(-26.0, 16.9), 180.0], [Vector2(-17.0, 16.9), 186.0]]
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
	var probe := ReflectionProbe.new()
	probe.position = Vector3(0, 3.0, 0)
	probe.size = Vector3(62, 12, 42)
	probe.origin_offset = Vector3(0, -2.6, 0)
	probe.box_projection = false
	probe.update_mode = ReflectionProbe.UPDATE_ONCE
	probe.intensity = 0.7
	probe.max_distance = 70.0
	probe.ambient_mode = ReflectionProbe.AMBIENT_DISABLED
	_add(world, probe, "StationReflections")


# --- markers --------------------------------------------------------------------------

func _build_markers() -> void:
	_marker("GooseSpawn", HILL_GATE + Vector3(0, 0.1, 2.4), 180.0)
	_marker("FromHill", HILL_GATE + Vector3(0, 0.1, 2.4), 180.0)
	_marker("FromSquare", SQUARE_GATE + Vector3(0, 0.1, -1.4), 0.0)
	_marker("HillGate", HILL_GATE)
	_marker("SquareGate", SQUARE_GATE)
	_marker("HillBeyond", HILL_GATE + Vector3(0, 0, -(WALL_T * 0.5 + POCKET_DEPTH * 0.5)))
	_marker("SquareBeyond", SQUARE_GATE + Vector3(0, 0, WALL_T * 0.5 + POCKET_DEPTH * 0.5))
	_marker("GateSpot", Vector3(CROSSING_X, 0, GATES_N_Z - 1.6))
	_marker("Crossing", Vector3(CROSSING_X, 0, TRACK_Z))
	_marker("Track", Vector3(0, 0, TRACK_Z))
	_marker("Platform", Vector3(0, PLAT_TOP, PLAT_Z))
	_marker("PlatformWest", Vector3(PLAT_X0 + 0.8, PLAT_TOP, PLAT_Z))
	_marker("PlatformEast", Vector3(PLAT_X1 - 0.8, PLAT_TOP, PLAT_Z))
	_marker("Building", BUILDING)
	_marker("Engine", Vector3(ENGINE_X, 0, TRACK_Z))
	_marker("Carriage", Vector3(CARRIAGE_X, 0, TRACK_Z))
	_marker("Van", Vector3(VAN_X, 0, TRACK_Z))
	_marker("VanDoor", Vector3(VAN_X, PLAT_TOP, PLAT_FRONT))
	_marker("Crane", CRANE)
	_marker("CraneChain", _local(CRANE, 0.0, Vector3(0.2, 2.92, 1.0)))
	_marker("CraneSpout", _local(CRANE, 0.0, Vector3(0.0, 2.25, 1.6)))
	_marker("Lectern", LECTERN)
	_marker("WhistleLedge", _local(LECTERN, 0.0, Vector3(0.0, 0.6, 0.22)))
	_marker("OpenSuitcase", OPEN_CASE)
	_marker("Bench", BENCH)
	_marker("BenchSeat", BENCH + Vector3(0, 0.45 * BENCH_Y_SCALE, 0))
	_marker("Suitcase", SUITCASE)
	_marker("Board", BOARD)
	_marker("Clock", CLOCK)
	_marker("Trolley", TROLLEY)
	_marker("PorterCrate", PORTER_CRATE, 8.0)
	_marker("NameBoard", NAME_BOARD)
	_marker("Signal", SIGNAL, 90.0)
	_marker("LeverFrame", LEVER_FRAME, 180.0)
	_marker("CoalBunker", COAL, 180.0)
	_marker("Hatch", _local(BUILDING, 0.0, Vector3(-3.55, 0.0, 2.0)))
	_marker("Counter", _local(BUILDING, 0.0, Vector3(-3.55, 0.75, 2.1)))
	_marker("Stool", _local(BUILDING, 0.0, Vector3(-3.55, 0.0, 1.0)))
	_marker("BoothDoor", _local(BUILDING, 0.0, Vector3(-2.35, 0.0, 2.0)))
	_marker("Tunnel", TUNNEL)
	_marker("Toboggan", TOBOGGAN)


# --- navigation -----------------------------------------------------------------------

func _bake_navigation() -> void:
	var region := NavigationRegion3D.new()
	_add(world, region, "NavigationRegion3D")
	var nm := NavigationMesh.new()
	nm.geometry_parsed_geometry_type = NavigationMesh.PARSED_GEOMETRY_STATIC_COLLIDERS
	nm.geometry_collision_mask = 1
	nm.geometry_source_geometry_mode = NavigationMesh.SOURCE_GEOMETRY_GROUPS_WITH_CHILDREN
	nm.geometry_source_group_name = &"station_nav_source"
	nm.cell_size = 0.25
	nm.cell_height = 0.25
	nm.agent_height = 1.7
	nm.agent_radius = 0.25
	nm.agent_max_climb = 0.3
	nm.agent_max_slope = 35.0
	nm.region_min_size = 4.0
	nm.filter_baking_aabb = AABB(Vector3(-HALF_X - 1.0, -2.0, NORTH_Z - POCKET_DEPTH - 1.5),
		Vector3(HALF_X * 2 + 2.0, 8.0, HALF_Z * 2 + POCKET_DEPTH * 2 + 3.0))
	region.navigation_mesh = nm
	structures.add_to_group("station_nav_source")
	nature.add_to_group("station_nav_source")
	train.add_to_group("station_nav_source")
	var src := NavigationMeshSourceGeometryData3D.new()
	NavigationServer3D.parse_source_geometry_data(nm, src, world)
	NavigationServer3D.bake_from_source_geometry_data(nm, src)
	_keep_connected(nm, Vector3(0, 0, 0))
	ResourceSaver.save(nm, DIR + "station_navmesh.res")
	region.navigation_mesh = load(DIR + "station_navmesh.res")
	print("navmesh polygons: ", nm.get_polygon_count(), " vertices: ", nm.vertices.size())


## Removes navmesh islands (wall tops, roofs, the train's top) not connected to `seed`.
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
