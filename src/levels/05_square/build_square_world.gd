extends SceneTree
## Generates res://src/levels/05_square/square_world.tscn (Level 5 static world) from the Blender
## assets: cobbled ground, stone walls with the station arch, the townhouse row, bandstand, fir
## tree, dais, tables, tombola stall, statue and other furniture with colliders, drifts, pines
## beyond the walls, lamp lights (off), markers and a baked navmesh.
## Run: godot --headless --path . -s res://src/levels/05_square/build_square_world.gd
## Re-run after changing layout or assets. Everything is deterministic.
##
## Layout (1 unit = 1 m, -Z north): walls on the north (z = -20), east and west (x = +-24); the
## townhouse fronts close the south side (facades on z = 20). The station arch is in the north
## wall at x = 14 with a walkable pocket beyond it. Bandstand in the middle, the fir tree at the
## west end, the dais on the south side facing north with the ribbon across its front, the punch
## table south-west, cake and produce tables south-east, the tombola stall on the east wall and
## the founder's statue north-west. Square props have no colliders of their own, so they get
## shapes here. Things the level moves or swaps (tree lights, lever, drum, ribbon, tuba, items)
## are not built: each has a marker instead.

const OUT := "res://src/levels/05_square/square_world.tscn"
const DIR := "res://src/levels/05_square/"
const PROPS := "res://assets/props/"
const ENV := "res://assets/environment/"
const NAV_GROUP := &"square_nav_source"
## Physics layer 7: colliders only the navmesh bake reads (nothing collides with them).
const NAV_ONLY_LAYER := 1 << 6
## Lamp OmniLights (under LampLights) are in this group; they start hidden.
const LAMP_GROUP := &"square_lamp"
const LAMP_ENERGY := 1.1

const HALF_X := 24.0
const HALF_Z := 20.0
const WALL_T := 0.5
const WALL_H := 4.0  # collider height: nobody hops these
const STATION_GATE := Vector3(14.0, 0.0, -20.0)
## Clear opening of wall_arch.
const ARCH_OPEN := 2.4
## Walkable pocket beyond the arch (how far past the wall line).
const POCKET_DEPTH := 4.0

const BANDSTAND := Vector3(0.0, 0.0, -3.0)
const DECK_Y := 0.6
## Bandstand furniture, all on the deck.
const MUSIC_STAND := Vector3(0.0, DECK_Y, -2.45)
const TUBA_STAND := Vector3(1.55, DECK_Y, -2.35)
const TUBA_STAND_YAW := -25.0
const BAND_CHAIR := Vector3(-1.45, DECK_Y, -4.1)
const TREE := Vector3(-19.0, 0.0, -2.0)
const SWITCH := Vector3(-16.65, 0.0, -1.1)
const SWITCH_YAW := 90.0
const DAIS := Vector3(0.0, 0.0, 16.0)
const DAIS_YAW := 180.0
const DAIS_Y := 0.3
const LECTERN := Vector3(-0.65, DAIS_Y, 15.8)
const SCISSORS_STAND := Vector3(1.0, DAIS_Y, 15.45)
const RIBBON := Vector3(0.0, 0.0, 12.9)
const PUNCH_TABLE := Vector3(-9.0, 0.0, 9.0)
const CAKE_TABLE := Vector3(9.5, 0.0, 9.0)
const PRODUCE_TABLE := Vector3(13.0, 0.0, 9.0)
const TABLE_Y := 0.75
const TOMBOLA := Vector3(20.3, 0.0, -1.0)
const TOMBOLA_YAW := -90.0
const STATUE := Vector3(-11.0, 0.0, -12.0)
const BANNER := Vector3(14.0, 0.0, -15.0)
const STALL_KNIT := Vector3(-3.0, 0.0, -17.6)
const STALL_BAKERY := Vector3(21.7, 0.0, -11.0)
const BRAZIER := Vector3(6.2, 0.0, -14.2)
const SNOWMAN := Vector3(-17.6, 0.0, -14.6)
const HANDCART := Vector3(18.4, 0.0, 15.2)

var noise := FastNoiseLite.new()
var rng := RandomNumberGenerator.new()
var world: Node3D
var markers: Node3D
var structures: Node3D
var backdrop: Node3D
var nature: Node3D
var placed: Array[Vector2] = []
var _lamp_tops: Dictionary = {}


func _initialize() -> void:
	noise.seed = 15
	noise.frequency = 0.05
	rng.seed = 2055
	world = Node3D.new()
	world.name = "SquareWorld"
	get_root().add_child.call_deferred(world)
	_add(world, load("res://src/art/winter_environment.tscn").instantiate(), "WinterEnvironment")
	structures = _node(world, "Structures")
	backdrop = _node(world, "Backdrop")
	nature = _node(world, "Nature")
	markers = _node(world, "Markers")


var _started := false


func _process(_delta: float) -> bool:
	if _started or not world.is_inside_tree():
		return false
	_started = true
	_build_terrain()
	_build_walls()
	_build_houses()
	_build_bandstand()
	_build_tree()
	_build_dais()
	_build_tables()
	_build_tombola()
	_build_statue_and_banner()
	_build_furniture()
	_build_clutter()
	_build_lamps_and_bunting()
	_build_nature()
	_build_lights_and_probe()
	_build_markers()
	_bake_navigation()
	get_root().remove_child(world)
	world.set_script(load(DIR + "square_world.gd"))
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


## A static body at `pos`/`yaw` holding a model; add shapes with _box/_cyl.
func _body(parent: Node, n: String, pos: Vector3, yaw_deg := 0.0) -> StaticBody3D:
	var body := StaticBody3D.new()
	body.position = pos
	body.rotation_degrees.y = yaw_deg
	body.collision_layer = 1
	body.collision_mask = 0
	_add(parent, body, n)
	return body


func _model(body: Node3D, glb: String, n := "Model", local := Vector3.ZERO, scale := Vector3.ONE, yaw_deg := 0.0) -> Node3D:
	var inst: Node3D = (load(PROPS + glb + ".glb") as PackedScene).instantiate()
	inst.position = local
	inst.scale = scale
	inst.rotation_degrees.y = yaw_deg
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


func _cyl(body: Node3D, radius: float, h: float, centre: Vector3, n := "Shape") -> CollisionShape3D:
	var cs := CollisionShape3D.new()
	var c := CylinderShape3D.new()
	c.radius = radius
	c.height = h
	cs.shape = c
	cs.position = centre
	_add(body, cs, n)
	return cs


func _convex(body: Node3D, pts: PackedVector3Array, n: String) -> CollisionShape3D:
	var cs := CollisionShape3D.new()
	var c := ConvexPolygonShape3D.new()
	c.points = pts
	cs.shape = c
	_add(body, cs, n)
	return cs


## A ramp rising along local -Z: full height `h` at z = z_top, ground level at z = z_foot
## (z_foot > z_top), spanning x in [-half_w, half_w]. It carries on level for 0.2 m past z_top
## (into whatever it climbs onto) so there is no lip at the join.
func _ramp(body: Node3D, half_w: float, h: float, z_top: float, z_foot: float, n := "Ramp") -> void:
	var pts := PackedVector3Array()
	for sx in [-1.0, 1.0]:
		pts.append(Vector3(sx * half_w, 0.0, z_top - 0.2))
		pts.append(Vector3(sx * half_w, h, z_top - 0.2))
		pts.append(Vector3(sx * half_w, h, z_top))
		pts.append(Vector3(sx * half_w, 0.0, z_foot))
	_convex(body, pts, n)


func _marker(n: String, pos: Vector3, yaw_deg := 0.0) -> Marker3D:
	var m := Marker3D.new()
	m.position = pos
	m.rotation_degrees.y = yaw_deg
	m.gizmo_extents = 0.4
	_add(markers, m, n)
	return m


func _marker_xf(n: String, xf: Transform3D) -> void:
	var m := Marker3D.new()
	m.transform = xf
	m.gizmo_extents = 0.3
	_add(markers, m, n)


## A villager standing spot: the marker's -Z (villager forward) looks at `target`.
func _stand(n: String, pos: Vector3, target: Vector3) -> void:
	var d := target - pos
	_marker(n, pos, rad_to_deg(atan2(-d.x, -d.z)))


## World point from a prop-local point (prop at `pos` turned by `yaw_deg`).
func _local(pos: Vector3, yaw_deg: float, p: Vector3) -> Vector3:
	return pos + Basis(Vector3.UP, deg_to_rad(yaw_deg)) * p


func _xf(pos: Vector3, yaw_deg: float) -> Transform3D:
	return Transform3D(Basis(Vector3.UP, deg_to_rad(yaw_deg)), pos)


## Yaw (degrees) that turns a model's front (+Z) towards `target`.
func _face(from: Vector3, target: Vector3) -> float:
	var d := target - from
	return rad_to_deg(atan2(d.x, d.z))


# --- ground ----------------------------------------------------------------------------

## Signed distance outside the walled rectangle (negative inside).
func _outside(p: Vector2) -> float:
	var q := Vector2(absf(p.x) - HALF_X, absf(p.y) - HALF_Z)
	return Vector2(maxf(q.x, 0.0), maxf(q.y, 0.0)).length() + minf(maxf(q.x, q.y), 0.0)


## 0..1: on the trodden road leading out of the station arch.
func _road(p: Vector2) -> float:
	var north := 1.0 - smoothstep(1.4, 2.6, absf(p.x - STATION_GATE.x))
	north *= smoothstep(HALF_Z - 0.5, HALF_Z + 0.5, -p.y)
	var w := 1.0 + noise.get_noise_2d(p.x * 3.0, p.y * 3.0) * 0.25
	return clampf(north * w, 0.0, 1.0)


func height(x: float, z: float) -> float:
	var p := Vector2(x, z)
	var d := _outside(p)
	if d < 0.6:
		return 0.0
	# The pocket beyond the arch is dead flat.
	if absf(x - STATION_GATE.x) < ARCH_OPEN * 0.5 + 1.0 and z < 0.0 and d < POCKET_DEPTH + 1.0:
		return 0.0
	# Behind the townhouses the ground stays level under their back walls.
	if z > 0.0 and absf(x) < HALF_X + 0.5:
		d = maxf(0.0, d - 3.0)
	var h := smoothstep(0.6, 8.0, d) * 0.9 + smoothstep(8.0, 45.0, d) * 6.0
	h += noise.get_noise_2d(x * 0.5 + 100.0, z * 0.5) * smoothstep(3.0, 25.0, d) * 2.0
	h *= 1.0 - _road(p) * (1.0 - smoothstep(POCKET_DEPTH, POCKET_DEPTH + 8.0, d))
	return h


## Vertex colour: g = 1 - path, b = 1 - cobbles.
func _ground_colour(x: float, z: float) -> Color:
	var p := Vector2(x, z)
	var inner := -_outside(p)
	var cob := smoothstep(1.1, 2.9, inner)
	# Unswept patches of snow lying on the cobbles here and there.
	cob *= 1.0 - smoothstep(0.38, 0.52, noise.get_noise_2d(x * 1.7 + 50.0, z * 1.7 - 20.0)) * 0.7
	# A swept path in from the arch.
	var path := (1.0 - smoothstep(1.0, 1.8, absf(x - STATION_GATE.x))) * (1.0 - smoothstep(-16.0, -12.0, z))
	path = maxf(path, _road(p))
	return Color(1.0, 1.0 - path * 0.9, 1.0 - cob, 1.0)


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
	body.add_to_group(NAV_GROUP)
	var inner := _grid_mesh(-36.0, 36.0, -32.0, 30.0, 0.5, Rect2(), 0.0, true)
	ResourceSaver.save(inner, DIR + "terrain_inner.res")
	var mi := MeshInstance3D.new()
	mi.mesh = load(DIR + "terrain_inner.res")
	mi.material_override = load(DIR + "cobbles_material.tres")
	_add(body, mi, "Ground")
	var shape := CollisionShape3D.new()
	shape.shape = mi.mesh.create_trimesh_shape()
	_add(body, shape, "GroundShape")
	var outer := _grid_mesh(-100.0, 100.0, -100.0, 100.0, 2.5, Rect2(-35.0, -31.0, 70.0, 60.0), 0.03, false)
	ResourceSaver.save(outer, DIR + "terrain_outer.res")
	var mo := MeshInstance3D.new()
	mo.mesh = load(DIR + "terrain_outer.res")
	mo.material_override = snow_src
	_add(world, mo, "FarGround")


# --- walls -----------------------------------------------------------------------------

func _build_walls() -> void:
	var walls := _node(structures, "Walls")
	walls.add_to_group(NAV_GROUP)
	# North wall: 12 sections centred at x = -22..22; the arch replaces one.
	for k in 12:
		var x := -22.0 + k * 4.0
		var is_arch := absf(x - STATION_GATE.x) < 0.1
		_wall_piece(walls, Vector3(x, 0, -HALF_Z), 180.0, is_arch, "%sN%02d" % ["Arch" if is_arch else "Wall", k])
	# East and west walls: 10 sections centred at z = -18..18, meeting the end houses.
	for side in [-1, 1]:
		var x: float = side * HALF_X
		for k in 10:
			var z := -18.0 + k * 4.0
			_wall_piece(walls, Vector3(x, 0, z), 90.0 * side, false, "Wall%s%02d" % ["E" if side > 0 else "W", k])
	for sx in [-1, 1]:
		var body := _body(walls, "WallCorner%sN" % ["E" if sx > 0 else "W"], Vector3(sx * HALF_X, 0, -HALF_Z))
		_box(body, Vector3(0.64, WALL_H, 0.64), Vector3(0, WALL_H * 0.5, 0))
	# Walkable pocket beyond the arch, closed off by invisible walls.
	var g := STATION_GATE
	var body := _body(structures, "PocketNorth", g)
	var mid := -(WALL_T * 0.5 + POCKET_DEPTH * 0.5)
	for sx in [-1, 1]:
		_box(body, Vector3(0.6, WALL_H, POCKET_DEPTH), Vector3(sx * (ARCH_OPEN * 0.5 + 0.3), WALL_H * 0.5, mid), "Side%d" % (sx + 1))
	_box(body, Vector3(ARCH_OPEN + 1.2, WALL_H, 0.6), Vector3(0, WALL_H * 0.5, -(WALL_T * 0.5 + POCKET_DEPTH + 0.3)), "End")
	for sx in [-1, 1]:
		_inst(structures, ENV + "snowbank_b.glb", "PocketDrift%d" % (sx + 1),
			Vector3(g.x + sx * (ARCH_OPEN * 0.5 + 1.0), -0.1, g.z - 2.6), 90.0 + sx * 8.0, 0.75)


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


# --- townhouses ------------------------------------------------------------------------

## The south side: six house fronts facing north, a b c a b c from the west. They are backdrop
## ("far": no sun shadows, which would otherwise darken the whole dais end of the square).
func _build_houses() -> void:
	var kinds := ["townhouse_a", "townhouse_b", "townhouse_c", "townhouse_a", "townhouse_b", "townhouse_c"]
	var widths := {"townhouse_a": 8.3, "townhouse_b": 8.07, "townhouse_c": 7.5}
	var total := 0.0
	for k: String in kinds:
		total += widths[k]
	var x := -total * 0.5
	for i in kinds.size():
		var k: String = kinds[i]
		var w: float = widths[k]
		var cx := x + w * 0.5
		var body := _body(backdrop, "House%d" % i, Vector3(cx, 0, HALF_Z), 180.0)
		_model(body, k)
		# Facade and body; a low strip in front keeps everyone off the doorsteps and sills.
		_box(body, Vector3(w, 9.0, 2.9), Vector3(0, 4.5, -1.35), "Walls")
		_box(body, Vector3(w, 0.6, 0.45), Vector3(0, 0.3, 0.27), "Steps")
		body.set_meta("far", true)
		body.add_to_group(NAV_GROUP)
		x += w


# --- bandstand ---------------------------------------------------------------------------

func _build_bandstand() -> void:
	var c := BANDSTAND
	var body := _body(structures, "Bandstand", c)
	_model(body, "bandstand")
	# Deck: octagon prism (apothem 3.0, flush with the top of the steps), flats facing the axes.
	var pts := PackedVector3Array()
	var rc := 3.0 / cos(deg_to_rad(22.5))
	for k in 8:
		var a := deg_to_rad(22.5 + 45.0 * k)
		for y in [0.0, DECK_Y]:
			pts.append(Vector3(rc * cos(a), y, rc * sin(a)))
	_convex(body, pts, "Deck")
	# Steps on the +Z flat (three risers of 0.15 from z 3.0 to 3.96) as a ramp.
	_ramp(body, 0.85, DECK_Y, 3.0, 4.0)
	for sx in [-1, 1]:
		_box(body, Vector3(0.16, DECK_Y + 0.05, 0.4), Vector3(sx * 0.95, (DECK_Y + 0.05) * 0.5, 3.15), "Cheek%d" % (sx + 1))
		_cyl(body, 0.11, 1.1, Vector3(sx * 0.95, 0.55, 4.0), "Newel%d" % (sx + 1))
	placed.append(Vector2(c.x, c.z))
	# Railings and posts in their own body: they do not hide a goose from view.
	var rails := _body(structures, "BandstandRails", c)
	var rp := rc - 0.2 - 0.05
	for k in 8:
		var a := deg_to_rad(22.5 + 45.0 * k)
		_cyl(rails, 0.08, 2.7, Vector3(rp * cos(a), DECK_Y + 1.35, rp * sin(a)), "Post%d" % k)
	var flat_r := rp * cos(deg_to_rad(22.5))
	var side := 2.0 * rp * sin(deg_to_rad(22.5))
	for k in 8:
		var a := 45.0 * k
		if k == 2:  # the step side, facing +Z
			continue
		var r := deg_to_rad(a)
		_box(rails, Vector3(side, 1.0, 0.1), Vector3(flat_r * cos(r), DECK_Y + 0.5, flat_r * sin(r)), "Rail%d" % k, 90.0 - a)
	# Furniture on the deck.
	var ms := _body(structures, "MusicStand", MUSIC_STAND, 180.0)
	_model(ms, "music_stand")
	_cyl(ms, 0.12, 1.25, Vector3(0, 0.625, 0))
	var ts := _body(structures, "TubaStand", TUBA_STAND, TUBA_STAND_YAW)
	_model(ts, "tuba_stand")
	_box(ts, Vector3(0.5, 0.12, 0.42), Vector3(0, 0.06, 0), "Seat")
	_box(ts, Vector3(0.12, 0.58, 0.1), Vector3(0, 0.29, -0.15), "Post")
	var chair := _body(structures, "BandChair", BAND_CHAIR, _face(BAND_CHAIR, BANDSTAND + Vector3(0.5, 0, 3.0)))
	_model(chair, "wicker_chair", "Model", Vector3.ZERO, Vector3(1.0, 0.68, 1.0))
	_box(chair, Vector3(0.66, 0.3, 0.6), Vector3(0, 0.15, 0), "Seat")
	_box(chair, Vector3(0.66, 0.6, 0.16), Vector3(0, 0.6, -0.26), "Back")


# --- the fir tree --------------------------------------------------------------------------

func _build_tree() -> void:
	var t := _body(structures, "FeteTree", TREE)
	_model(t, "fete_tree")
	_model(t, "tree_star", "Star")
	_cyl(t, 1.02, 0.8, Vector3(0, 0.4, 0), "Tub")
	_cyl(t, 0.3, 8.0, Vector3(0, 4.8, 0), "Trunk")
	# The lowest branches: too low for a villager to walk under, a den for a goose.
	_cyl(t, 2.25, 7.6, Vector3(0, 1.15 + 3.8, 0), "Skirt")
	placed.append(Vector2(TREE.x, TREE.z))
	var sw := _body(structures, "SwitchBox", SWITCH, SWITCH_YAW)
	_model(sw, "switch_box")
	_box(sw, Vector3(0.36, 0.9, 0.24), Vector3(0, 0.45, -0.02))


# --- dais, lectern, scissors stand, ribbon posts ------------------------------------------

func _build_dais() -> void:
	var d := _body(structures, "Dais", DAIS, DAIS_YAW)
	_model(d, "dais")
	_box(d, Vector3(4.0, DAIS_Y, 3.0), Vector3(0, DAIS_Y * 0.5, 0), "Platform")
	# The full-width step on the front as a ramp (scissors get dragged down it).
	_ramp(d, 2.0, DAIS_Y, 1.5, 2.1)
	placed.append(Vector2(DAIS.x, DAIS.z))
	# The deck is one 0.25 m navmesh cell above the cobbles, so the bake joined its back and sides
	# to the ground, and villagers walked into its edge for ever. A kerb along those three sides,
	# on a layer only the bake reads, leaves the ramp as the way up.
	var kerb := _body(structures, "NavKerbDais", DAIS, DAIS_YAW)
	kerb.collision_layer = NAV_ONLY_LAYER
	for sx in [-1, 1]:
		_box(kerb, Vector3(0.1, 1.0, 3.7), Vector3(sx * 2.05, 0.5, 0.3), "Side%d" % (sx + 1))
	_box(kerb, Vector3(4.2, 1.0, 0.1), Vector3(0, 0.5, -1.55), "Back")
	var lec := _body(structures, "Lectern", LECTERN, DAIS_YAW)
	_model(lec, "fete_lectern")
	# A round column and no desk collider: the mayor stands right behind it, and the box's
	# corners and the desk's overhang snagged him whenever a path brushed past. The notes on
	# the desk (top at y 1.1, tilted 20 degrees towards the speaker) are pinned by the level.
	_cyl(lec, 0.21, 1.0, Vector3(0, 0.5, 0.02), "Column")
	var ss := _body(structures, "ScissorsStand", SCISSORS_STAND, DAIS_YAW)
	_model(ss, "scissors_stand")
	_box(ss, Vector3(1.0, 0.5, 0.4), Vector3(0, 0.25, 0))
	for sx in [-1, 1]:
		var p := _local(RIBBON, DAIS_YAW, Vector3(sx * 2.0, 0, 0))
		var post := _body(structures, "RibbonPost%s" % ("East" if p.x > 0 else "West"), p, DAIS_YAW)
		_model(post, "ribbon_post")
		_cyl(post, 0.12, 1.1, Vector3(0, 0.55, 0))


# --- tables --------------------------------------------------------------------------------

func _table(n: String, pos: Vector3, yaw := 0.0) -> StaticBody3D:
	var t := _body(structures, n, pos, yaw)
	_model(t, "trestle_table")
	_box(t, Vector3(2.48, TABLE_Y, 0.88), Vector3(0, TABLE_Y * 0.5, 0))
	placed.append(Vector2(pos.x, pos.z))
	return t


func _build_tables() -> void:
	# Refreshments: the punch bowl and cups. The bowl's collider stops at the punch surface
	# (y 1.0) so whatever drops in comes to rest in the punch zone.
	var pt := _table("PunchTable", PUNCH_TABLE)
	_model(pt, "punch_bowl", "PunchBowl", Vector3(0, TABLE_Y, 0))
	_cyl(pt, 0.24, 0.25, Vector3(0, TABLE_Y + 0.125, 0), "Bowl")
	var cups := [Vector3(-0.55, 0, -0.15), Vector3(-0.7, 0, 0.12), Vector3(-0.42, 0, 0.2), Vector3(0.5, 0, 0.22),
		Vector3(0.7, 0, -0.1), Vector3(0.95, 0, 0.15), Vector3(-0.95, 0, -0.05)]
	for i in cups.size():
		_model(pt, "cup", "Cup%d" % i, cups[i] + Vector3(0, TABLE_Y, 0), Vector3.ONE, rng.randf_range(0, 360))
	# Cake competition: grand, plain and burnt in a row (the rosette marker is by the grand one).
	var ct := _table("CakeTable", CAKE_TABLE)
	_model(ct, "cake_grand", "CakeGrand", Vector3(-0.8, TABLE_Y, 0))
	_cyl(ct, 0.22, 0.5, Vector3(-0.8, TABLE_Y + 0.25, 0), "Grand")
	_model(ct, "cake_plain", "CakePlain", Vector3(0.05, TABLE_Y, 0), Vector3.ONE, 20.0)
	_cyl(ct, 0.18, 0.14, Vector3(0.05, TABLE_Y + 0.07, 0), "Plain")
	_model(ct, "cake_burnt", "CakeBurnt", Vector3(0.8, TABLE_Y, 0), Vector3.ONE, -15.0)
	_cyl(ct, 0.18, 0.08, Vector3(0.8, TABLE_Y + 0.04, 0), "Burnt")
	# Produce: the marrow (a marker) heads the table, with some lesser vegetables.
	var pr := _table("ProduceTable", PRODUCE_TABLE)
	_model(pr, "cabbage", "Cabbage0", Vector3(-0.95, TABLE_Y, 0.05))
	_model(pr, "cabbage", "Cabbage1", Vector3(-0.62, TABLE_Y, -0.18), Vector3.ONE * 0.9, 70.0)
	_model(pr, "turnip", "Turnip0", Vector3(0.62, TABLE_Y, -0.12), Vector3.ONE, 30.0)
	_model(pr, "turnip", "Turnip1", Vector3(0.82, TABLE_Y, 0.12), Vector3.ONE, 200.0)
	_model(pr, "carrot", "Carrot0", Vector3(1.0, TABLE_Y, -0.18), Vector3.ONE, 80.0)
	_model(pr, "carrot", "Carrot1", Vector3(0.55, TABLE_Y, 0.22), Vector3.ONE, 110.0)


# --- tombola -------------------------------------------------------------------------------

func _build_tombola() -> void:
	var s := _body(structures, "TombolaStall", TOMBOLA, TOMBOLA_YAW)
	_model(s, "tombola_stall")
	# Counter across the front (z 0.5..0.9, top 0.85), posts, back wall and prize shelves.
	_box(s, Vector3(2.6, 0.85, 0.42), Vector3(0, 0.425, 0.7), "Counter")
	for sx in [-1, 1]:
		_box(s, Vector3(0.12, 2.3, 0.12), Vector3(sx * 1.35, 1.15, 0.85), "FrontPost%d" % (sx + 1))
		_box(s, Vector3(0.12, 2.6, 0.12), Vector3(sx * 1.35, 1.3, -0.85), "BackPost%d" % (sx + 1))
	_box(s, Vector3(2.7, 2.0, 0.08), Vector3(0, 1.0, -0.87), "BackWall")
	_box(s, Vector3(2.5, 0.42, 0.26), Vector3(0, 0.21, -0.77), "LowShelf")
	for top in [0.95, 1.4]:
		_box(s, Vector3(2.5, 0.04, 0.26), Vector3(0, top - 0.02, -0.77), "Shelf%d" % int(top * 100))
	placed.append(Vector2(TOMBOLA.x, TOMBOLA.z))
	var fpos := _local(TOMBOLA, TOMBOLA_YAW, Vector3(0, 0, 1.6))
	var f := _body(structures, "TombolaFrame", fpos, TOMBOLA_YAW)
	_model(f, "tombola_crank_frame")
	for sx in [-1, 1]:
		_box(f, Vector3(0.1, 0.75, 0.6), Vector3(sx * 0.38, 0.375, 0), "End%d" % (sx + 1))
	# The drum itself is the level's (it spins); this keeps a goose out from under it.
	_box(f, Vector3(0.66, 0.4, 0.5), Vector3(0, 0.2, 0), "Under")


# --- statue and banner ---------------------------------------------------------------------

func _statue_yaw() -> float:
	return _face(STATUE, Vector3(0, 0, 2.0))


func _build_statue_and_banner() -> void:
	var st := _body(structures, "Statue", STATUE, _statue_yaw())
	_model(st, "founder_statue")
	_box(st, Vector3(1.5, 0.65, 1.5), Vector3(0, 0.325, 0), "Plinth")
	_box(st, Vector3(0.66, 1.6, 0.5), Vector3(0, 0.65 + 0.8, 0), "Figure")
	placed.append(Vector2(STATUE.x, STATUE.z))
	var b := _body(structures, "Banner", BANNER, 0.0)
	_model(b, "fete_banner")
	for sx in [-1, 1]:
		_cyl(b, 0.09, 3.9, Vector3(sx * 2.1, 1.95, 0), "Pole%d" % (sx + 1))
	placed.append(Vector2(BANNER.x - 2.1, BANNER.z))
	placed.append(Vector2(BANNER.x + 2.1, BANNER.z))


# --- benches ---------------------------------------------------------------------------------

func _build_furniture() -> void:
	var benches := {
		"BenchBandWest": [Vector3(-7.4, 0, -2.6), BANDSTAND],
		"BenchBandEast": [Vector3(7.4, 0, -2.6), BANDSTAND],
		"BenchBandNorth": [Vector3(-3.2, 0, -11.6), BANDSTAND],
		"BenchStatue": [Vector3(-7.9, 0, -8.6), STATUE],
		"BenchTree": [Vector3(-14.6, 0, 5.2), TREE],
		"BenchHousesWest": [Vector3(-15.0, 0, 18.4), Vector3(-15.0, 0, 0)],
		"BenchHousesEast": [Vector3(16.0, 0, 18.4), Vector3(16.0, 0, 0)],
	}
	var f := _node(structures, "Benches")
	for k: String in benches:
		var p: Vector3 = benches[k][0]
		_inst(f, PROPS + "bench.glb", k, p, _face(p, benches[k][1]))
		placed.append(Vector2(p.x, p.z))
	# Other fête stalls (the market's, borrowed for the day): customers on their local +Z.
	_stall("stall_knitwear", "StallKnit", STALL_KNIT, 0.0)
	_stall("stall_bakery", "StallBakery", STALL_BAKERY, -90.0)
	var br := _body(structures, "Brazier", BRAZIER)
	_model(br, "brazier")
	_cyl(br, 0.5, 0.85, Vector3(0, 0.425, 0))
	placed.append(Vector2(BRAZIER.x, BRAZIER.z))
	var bb := BRAZIER + Vector3(-1.6, 0, 0.9)
	_inst(f, PROPS + "bench.glb", "BenchBrazier", bb, _face(bb, BRAZIER))
	placed.append(Vector2(bb.x, bb.z))
	_solid(structures, "snowman", "Snowman", SNOWMAN, 150.0, 0.2)
	placed.append(Vector2(SNOWMAN.x, SNOWMAN.z))
	_solid(structures, "handcart", "Handcart", HANDCART, -70.0, 0.1)
	placed.append(Vector2(HANDCART.x, HANDCART.z))


## A market stall: counter, four posts. Customer side faces the stall's local +Z.
func _stall(glb: String, n: String, pos: Vector3, yaw: float) -> void:
	var body := _body(structures, n, pos, yaw)
	_model(body, glb)
	_box(body, Vector3(2.6, 0.85, 0.62), Vector3(0, 0.425, 0.44), "Counter")
	for sx in [-1, 1]:
		for sz in [-1, 1]:
			_box(body, Vector3(0.12, 2.3, 0.12), Vector3(sx * 1.25, 1.15, sz * 0.65), "Post%d%d" % [sx + 1, sz + 1])
	placed.append(Vector2(pos.x, pos.z))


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


# --- clutter (cover for a sneaking goose) ----------------------------------------------------

func _build_clutter() -> void:
	var c := _node(structures, "Clutter")
	c.add_to_group(NAV_GROUP)
	var barrels := [Vector3(9.9, 0, -18.7), Vector3(10.7, 0, -19.1), Vector3(22.7, 0, -4.4), Vector3(22.9, 0, -3.6),
		Vector3(22.8, 0, 2.4), Vector3(16.3, 0, 11.4), Vector3(-12.3, 0, 11.2), Vector3(-13.1, 0, 10.7),
		Vector3(-22.8, 0, -7.4), Vector3(6.3, 0, 18.7), Vector3(-5.8, 0, 18.8), Vector3(19.4, 0, -18.6)]
	for i in barrels.size():
		var b := _body(c, "Barrel%d" % i, barrels[i], rng.randf_range(0, 360))
		_model(b, "barrel")
		_cyl(b, 0.36, 0.9, Vector3(0, 0.45, 0))
		placed.append(Vector2(barrels[i].x, barrels[i].z))
	# Crates come with their own colliders.
	var crates := [[Vector3(17.0, 0, 11.9), 10.0], [Vector3(22.7, 0, 1.5), -12.0], [Vector3(-22.7, 0, -8.4), 20.0],
		[Vector3(5.4, 0, 18.9), 5.0], [Vector3(-12.6, 0, 11.9), -25.0], [Vector3(20.2, 0, -19.0), 15.0]]
	for i in crates.size():
		var p: Vector3 = crates[i][0]
		_inst(c, PROPS + "crate.glb", "Crate%d" % i, p, crates[i][1])
		placed.append(Vector2(p.x, p.z))
	_inst(c, PROPS + "crate.glb", "CrateTop0", Vector3(17.0, 0.48, 11.9), 35.0, 0.9)
	_inst(c, PROPS + "crate.glb", "CrateTop1", Vector3(5.4, 0.48, 18.9), -20.0, 0.9)
	# Stores for the stalls, stacked in the open: cover between the bandstand and the stalls.
	var sacks := [Vector3(11.6, 0, -5.4), Vector3(12.3, 0, -5.0), Vector3(-10.6, 0, -4.6), Vector3(-11.2, 0, -5.2),
		Vector3(-4.2, 0, -16.9), Vector3(20.6, 0, -13.2)]
	for i in sacks.size():
		_solid(c, "sack", "Sack%d" % i, sacks[i], rng.randf_range(0, 360), 0.1)
		placed.append(Vector2(sacks[i].x, sacks[i].z))
	var more := [[Vector3(12.0, 0, -6.2), 12.0], [Vector3(-11.0, 0, -3.8), -8.0]]
	for i in more.size():
		var p: Vector3 = more[i][0]
		_inst(c, PROPS + "crate.glb", "CrateStore%d" % i, p, more[i][1])
		placed.append(Vector2(p.x, p.z))
	_inst(c, PROPS + "crate.glb", "CrateStoreTop0", Vector3(12.0, 0.48, -6.2), 40.0, 0.9)
	for i in 2:
		var p := Vector3(12.9, 0, -6.3) if i == 0 else Vector3(-11.9, 0, -3.9)
		var b := _body(c, "BarrelStore%d" % i, p, rng.randf_range(0, 360))
		_model(b, "barrel")
		_cyl(b, 0.36, 0.9, Vector3(0, 0.45, 0))
		placed.append(Vector2(p.x, p.z))


# --- lamps and bunting ------------------------------------------------------------------------

func _build_lamps_and_bunting() -> void:
	var lamps := {"BandNW": Vector3(-6.6, 0, -9.6), "BandNE": Vector3(6.6, 0, -9.6), "BandSW": Vector3(-6.6, 0, 3.6),
		"BandSE": Vector3(6.6, 0, 3.6), "DaisWest": Vector3(-3.3, 0, 13.4), "DaisEast": Vector3(3.3, 0, 13.4),
		"Arch": Vector3(11.4, 0, -17.4), "Statue": Vector3(-8.2, 0, -15.2), "Tree": Vector3(-15.0, 0, -7.0),
		"Punch": Vector3(-12.4, 0, 6.8), "Cakes": Vector3(16.4, 0, 7.2), "Tombola": Vector3(17.4, 0, 3.6)}
	for k: String in lamps:
		var p: Vector3 = lamps[k]
		_inst(structures, PROPS + "lamp_post.glb", "LampPost" + k, p, 0.0)
		_lamp_tops[k] = p + Vector3(0, 3.05, 0)
		placed.append(Vector2(p.x, p.z))
	var bunt := _node(structures, "Bunting")
	# Strings from the bandstand eaves out to the four lamps round it.
	var rc := 3.05 / cos(deg_to_rad(22.5)) - 0.2
	var i := 0
	for k: String in ["BandNW", "BandNE", "BandSW", "BandSE"]:
		var top: Vector3 = _lamp_tops[k]
		var best := Vector3.ZERO
		for j in 8:
			var a := deg_to_rad(22.5 + 45.0 * j)
			var corner := BANDSTAND + Vector3(rc * cos(a), 3.2, rc * sin(a))
			if best == Vector3.ZERO or corner.distance_to(top) < best.distance_to(top):
				best = corner
		_bunting(bunt, best, top, "Bunting%d" % i)
		i += 1
	var spans := [["DaisWest", "DaisEast"], ["Cakes", "Tombola"], ["Statue", "BandNW"], ["Tree", "Punch"]]
	for s in spans:
		_bunting(bunt, _lamp_tops[s[0]], _lamp_tops[s[1]], "Bunting%d" % i)
		i += 1
	# Over the way in from the arch.
	_bunting(bunt, _lamp_tops["Arch"], BANNER + Vector3(-2.1, 3.6, 0), "Bunting%d" % i)
	i += 1
	# The avenue from the bandstand to the dais, and down from the house fronts to the dais lamps.
	for s in [["BandSW", "DaisWest"], ["BandSE", "DaisEast"]]:
		_bunting(bunt, _lamp_tops[s[0]], _lamp_tops[s[1]], "Bunting%d" % i)
		i += 1
	for sx in [-1.0, 1.0]:
		var top: Vector3 = _lamp_tops["DaisEast" if sx > 0 else "DaisWest"]
		_bunting(bunt, Vector3(sx * 6.5, 5.6, HALF_Z - 0.15), top, "Bunting%d" % i)
		i += 1
		_bunting(bunt, Vector3(sx * 6.5, 5.6, HALF_Z - 0.15), Vector3(sx * 14.5, 5.6, HALF_Z - 0.15), "Bunting%d" % i)
		i += 1


## A string of flags hung between two points (the 4 m model stretched to fit).
func _bunting(parent: Node3D, a: Vector3, b: Vector3, n: String) -> void:
	var inst: Node3D = (load(PROPS + "bunting.glb") as PackedScene).instantiate()
	var x := (b - a) / 4.0
	var z := x.cross(Vector3.UP).normalized()
	var y := z.cross(x).normalized()
	inst.transform = Transform3D(Basis(x, y, z), (a + b) * 0.5)
	_add(parent, inst, n)


# --- nature -----------------------------------------------------------------------------------

func _build_nature() -> void:
	nature.add_to_group(NAV_GROUP)
	var count := 0
	# Pines beyond the walls, thinning into the far hills. Behind the townhouses only the
	# taller far bands show over the roofs.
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
			# Clear of the townhouses (and their back yards).
			if p.y > HALF_Z - 1.0 and p.y < HALF_Z + 7.0 and absf(p.x) < HALF_X + 1.5:
				continue
			# Keep the way out of the station arch open.
			if p.y < -HALF_Z and absf(p.x - STATION_GATE.x) < 3.5 + (-p.y - HALF_Z) * 0.3:
				continue
			var far := off > 5.0
			var kind := "pine_far" if off > 8.0 else ("pine_large" if off > 4.0 and rng.randf() < 0.5 else
				("pine_medium" if rng.randf() < 0.65 else "pine_small"))
			var sc := rng.randf_range(0.85, 1.2)
			var tr := _inst(nature, ENV + kind + ".glb", "Pine%03d" % count, Vector3(p.x, height(p.x, p.y) - 0.1, p.y),
				rng.randf_range(0, 360), sc)
			if far:
				tr.set_meta("far", true)
			count += 1
	# Drifts against the walls and in the corners.
	var drifts := [[Vector2(-22.4, -18.2), 45.0], [Vector2(22.4, -18.2), -45.0], [Vector2(-22.5, 17.6), 135.0],
		[Vector2(22.5, 17.6), -135.0], [Vector2(-15.0, -18.9), 0.0], [Vector2(-3.0, -18.9), 5.0],
		[Vector2(5.5, -18.9), -4.0], [Vector2(-22.9, 9.5), 90.0], [Vector2(-22.9, -13.5), 92.0],
		[Vector2(22.9, 9.0), -90.0], [Vector2(22.9, -11.0), -88.0]]
	var banks := ["snowbank_a", "snowbank_b", "snowbank_c"]
	for i in drifts.size():
		var p: Vector2 = drifts[i][0]
		_inst(nature, ENV + banks[i % 3] + ".glb", "Drift%02d" % i, Vector3(p.x, -0.12, p.y), drifts[i][1],
			rng.randf_range(0.55, 0.7))
	# A few pines inside the walls: corners and cover.
	var inner := [[Vector2(-21.4, -15.6), "pine_small"], [Vector2(21.3, -14.2), "pine_small"],
		[Vector2(-21.5, 13.6), "pine_medium"], [Vector2(21.4, 14.4), "pine_medium"]]
	for i in inner.size():
		var p: Vector2 = inner[i][0]
		_inst(nature, ENV + inner[i][1] + ".glb", "PineInner%d" % i, Vector3(p.x, -0.05, p.y), rng.randf_range(0, 360), 0.9)


func _build_lights_and_probe() -> void:
	# Lamp lights: hidden until the level switches them on (group square_lamp; each has meta
	# "lit_energy"). The fête runs in daylight like every other level.
	var lights := _node(world, "LampLights")
	for k: String in _lamp_tops:
		var o := OmniLight3D.new()
		o.position = _lamp_tops[k] + Vector3(0, 0.05, 0)
		o.light_color = Color("#FFD98A")
		o.light_energy = LAMP_ENERGY
		o.omni_range = 5.0
		o.shadow_enabled = false
		o.visible = false
		o.set_meta("lit_energy", LAMP_ENERGY)
		_add(lights, o, "Lamp" + k)
		o.add_to_group(LAMP_GROUP, true)
	var coals := OmniLight3D.new()
	coals.position = BRAZIER + Vector3(0, 1.0, 0)
	coals.light_color = Color("#FFB45E")
	coals.light_energy = 0.8
	coals.omni_range = 3.0
	coals.shadow_enabled = false
	_add(world, coals, "GlowBrazier")
	var probe := ReflectionProbe.new()
	probe.position = Vector3(0, 3.0, 0)
	probe.size = Vector3(58, 12, 46)
	probe.origin_offset = Vector3(0, -2.6, 0)
	probe.box_projection = false
	probe.update_mode = ReflectionProbe.UPDATE_ONCE
	probe.intensity = 0.7
	probe.max_distance = 60.0
	probe.ambient_mode = ReflectionProbe.AMBIENT_DISABLED
	_add(world, probe, "SquareReflections")


# --- markers ----------------------------------------------------------------------------------

func _build_markers() -> void:
	var g := STATION_GATE
	# Arrival and the way back to the station.
	_marker("GooseSpawn", g + Vector3(0, 0.1, 2.6), 180.0)
	_marker("FromStation", g + Vector3(0, 0.1, 2.6), 180.0)
	_marker("StationGate", g)
	_marker("StationBeyond", g + Vector3(0, 0, -(WALL_T * 0.5 + POCKET_DEPTH * 0.5)))
	_marker("GateSpot", RIBBON + Vector3(0, 0, -0.6))

	# Bandstand (deck top y 0.6).
	var deck := BANDSTAND + Vector3(0, DECK_Y, 0)
	_marker("Bandstand", deck)
	_marker("BandstandSteps", BANDSTAND + Vector3(0, 0, 4.6), 0.0)
	_marker("MusicStand", MUSIC_STAND, 180.0)
	_marker("TubaStand", TUBA_STAND, TUBA_STAND_YAW)
	_marker_xf("Tuba", _xf(TUBA_STAND, TUBA_STAND_YAW) * Transform3D(Basis(), Vector3(0, 0.12, 0)))
	_marker_xf("TubaBell", _xf(TUBA_STAND, TUBA_STAND_YAW) * Transform3D(Basis(), Vector3(0.06, 1.12, 0)))
	_marker("BandChair", BAND_CHAIR + Vector3(0, 0.29, 0), _face(BAND_CHAIR, BANDSTAND + Vector3(0.5, 0, 3.0)))
	var play := deck + Vector3(0, 0, -0.35)
	_stand("TubaPlay", play, play + Vector3(0, 0, 5))
	_stand("TubaAtMusic", MUSIC_STAND + Vector3(0, 0, -0.6), MUSIC_STAND)
	var at_stand := _local(TUBA_STAND, TUBA_STAND_YAW, Vector3(-0.15, 0, 0.75))
	_stand("TubaAtStand", at_stand, TUBA_STAND)

	# Tree and switch.
	_marker("Tree", TREE)
	_marker("TreeLights", TREE)
	_marker("TreeGlow", TREE + Vector3(0, 4.5, 0))
	_marker("SwitchBox", SWITCH, SWITCH_YAW)
	_marker_xf("SwitchLever", _xf(SWITCH, SWITCH_YAW) * Transform3D(Basis(), Vector3(0, 0.7, 0.13)))
	_marker("TreeSwitch", _local(SWITCH, SWITCH_YAW, Vector3(0, 0.7, 0.3)), SWITCH_YAW)
	_stand("MayorSwitch", _local(SWITCH, SWITCH_YAW, Vector3(0, 0, 0.75)), SWITCH)
	var admire := TREE + Vector3(5.6, 0, 2.4)
	_stand("MayorTree", admire, TREE + Vector3(0, 0, 0.5))

	# Dais (deck top y 0.3), lectern, scissors, ribbon.
	_marker("Dais", DAIS + Vector3(0, DAIS_Y, 0), DAIS_YAW)
	_marker("Lectern", LECTERN, DAIS_YAW)
	_marker_xf("SpeechNotes", _xf(LECTERN, DAIS_YAW) * Transform3D(Basis(Vector3.RIGHT, deg_to_rad(-20.0)), Vector3(0, 1.12, -0.02)))
	_stand("MayorLectern", _local(LECTERN, DAIS_YAW, Vector3(0, 0, -0.65)), LECTERN + Vector3(0, 0, -5))
	_marker("ScissorsStand", SCISSORS_STAND, DAIS_YAW)
	_marker("Scissors", SCISSORS_STAND + Vector3(0, 0.543, 0), DAIS_YAW)
	_marker("Ribbon", RIBBON, DAIS_YAW)
	_marker("RibbonPostWest", RIBBON + Vector3(-2.0, 0, 0))
	_marker("RibbonPostEast", RIBBON + Vector3(2.0, 0, 0))
	_stand("MayorRibbon", RIBBON + Vector3(-0.9, 0, -1.1), RIBBON + Vector3(0, 0, 0))

	# Punch (table top y 0.75; punch surface y 1.0, rim y 1.05).
	_marker("PunchTable", PUNCH_TABLE)
	_marker("PunchBowl", PUNCH_TABLE + Vector3(0, TABLE_Y, 0))
	_stand("MayorPunch", PUNCH_TABLE + Vector3(-0.35, 0, -1.05), PUNCH_TABLE + Vector3(-0.35, 0, 0))
	_stand("TubaAtPunch", PUNCH_TABLE + Vector3(1.85, 0, 0.1), PUNCH_TABLE + Vector3(0.5, 0, 0))

	# Cakes and produce (table tops y 0.75).
	_marker("CakeTable", CAKE_TABLE)
	_marker("ProduceTable", PRODUCE_TABLE)
	_marker("CakeTables", (CAKE_TABLE + PRODUCE_TABLE) * 0.5 + Vector3(0, TABLE_Y, 0))
	var grand := CAKE_TABLE + Vector3(-0.8, TABLE_Y, 0)
	var plain := CAKE_TABLE + Vector3(0.05, TABLE_Y, 0)
	var burnt := CAKE_TABLE + Vector3(0.8, TABLE_Y, 0)
	_marker("CakeGrand", grand)
	_marker("CakePlain", plain)
	_marker("CakeBurnt", burnt)
	_marker("BurntCake", burnt)
	_marker("Rosette", grand + Vector3(0.36, 0.014, 0.22), 15.0)
	_marker("Marrow", PRODUCE_TABLE + Vector3(-0.05, TABLE_Y + 0.096, 0.0), 8.0)
	for k: String in ["Grand", "Plain", "Burnt"]:
		var at: Vector3 = {"Grand": grand, "Plain": plain, "Burnt": burnt}[k]
		_stand("JudgeAt" + k, Vector3(at.x, 0, CAKE_TABLE.z - 1.0), Vector3(at.x, 0, CAKE_TABLE.z))
	_stand("JudgeProduce", PRODUCE_TABLE + Vector3(0, 0, -1.0), PRODUCE_TABLE)
	_stand("JudgeNotes", CAKE_TABLE + Vector3(1.7, 0, -2.6), CAKE_TABLE + Vector3(1.0, 0, 0))

	# Tombola (counter top y 0.85; prize shelf top y 0.95, upper shelf 1.4).
	_marker("TombolaStall", TOMBOLA, TOMBOLA_YAW)
	_marker("Tombola", _local(TOMBOLA, TOMBOLA_YAW, Vector3(0, 0, 0.6)), TOMBOLA_YAW)
	var frame := _local(TOMBOLA, TOMBOLA_YAW, Vector3(0, 0, 1.6))
	_marker("TombolaFrame", frame, TOMBOLA_YAW)
	_marker("TombolaDrum", frame + Vector3(0, 0.7, 0), TOMBOLA_YAW)
	_marker("TombolaCrank", _local(frame + Vector3(0, 0.7, 0), TOMBOLA_YAW, Vector3(0.6, 0, 0)), TOMBOLA_YAW)
	_marker("PrizeShelf", _local(TOMBOLA, TOMBOLA_YAW, Vector3(0, 0.95, -0.76)), TOMBOLA_YAW)
	_marker("TeddyBear", _local(TOMBOLA, TOMBOLA_YAW, Vector3(-0.55, 0.95 + 0.16, -0.75)), TOMBOLA_YAW)
	_marker("FeatherBoa", _local(TOMBOLA, TOMBOLA_YAW, Vector3(0.5, 0.95 + 0.061, -0.75)), TOMBOLA_YAW)
	var crank_side := _local(frame, TOMBOLA_YAW, Vector3(1.05, 0, 0))
	_stand("KeeperDrum", crank_side, frame)
	var behind := _local(TOMBOLA, TOMBOLA_YAW, Vector3(0, 0, -0.15))
	_stand("KeeperShelf", behind, _local(TOMBOLA, TOMBOLA_YAW, Vector3(0, 0, -1.0)))
	var call := _local(TOMBOLA, TOMBOLA_YAW, Vector3(-1.4, 0, 1.55))
	_stand("KeeperCall", call, BANDSTAND)

	# Statue (plinth top y 0.65).
	var sy := _statue_yaw()
	_marker("Statue", STATUE, sy)
	_marker("StatuePlinth", STATUE + Vector3(0, 0.65, 0), sy)
	_marker_xf("StatueHead", _xf(STATUE, sy) * Transform3D(Basis(), Vector3(0, 2.34, 0.03)))
	_marker_xf("StatueHand", _xf(STATUE, sy) * Transform3D(Basis(), Vector3(0.78, 1.96, 0.42)))

	_marker("Banner", BANNER)

	# Fireworks go up from behind the townhouse roofs.
	for i in 4:
		_marker("Fireworks%d" % i, Vector3(-15.0 + i * 10.0, 12.5, HALF_Z + 4.0))

	# The finale: everyone gathers north of the ribbon, facing the dais.
	var look := DAIS + Vector3(0, 1.0, 0)
	var finale := {"FinaleMayor": Vector3(-0.8, 0, 10.6), "FinaleTuba": Vector3(-2.6, 0, 10.0),
		"FinaleJudge": Vector3(1.4, 0, 10.4), "FinaleKeeper": Vector3(3.2, 0, 10.1)}
	for k: String in finale:
		_stand(k, finale[k], look)


# --- navigation -------------------------------------------------------------------------------

func _bake_navigation() -> void:
	var region := NavigationRegion3D.new()
	_add(world, region, "NavigationRegion3D")
	var nm := NavigationMesh.new()
	nm.geometry_parsed_geometry_type = NavigationMesh.PARSED_GEOMETRY_STATIC_COLLIDERS
	nm.geometry_collision_mask = 1 | NAV_ONLY_LAYER
	nm.geometry_source_geometry_mode = NavigationMesh.SOURCE_GEOMETRY_GROUPS_WITH_CHILDREN
	nm.geometry_source_group_name = NAV_GROUP
	nm.cell_size = 0.25
	nm.cell_height = 0.25
	nm.agent_height = 1.7
	nm.agent_radius = 0.25
	nm.agent_max_climb = 0.3
	nm.agent_max_slope = 35.0
	nm.region_min_size = 4.0
	nm.filter_baking_aabb = AABB(Vector3(-HALF_X - 1.0, -2.0, -HALF_Z - POCKET_DEPTH - 1.5),
		Vector3(HALF_X * 2 + 2.0, 8.0, HALF_Z * 2 + POCKET_DEPTH + 2.5))
	region.navigation_mesh = nm
	structures.add_to_group(NAV_GROUP)
	var src := NavigationMeshSourceGeometryData3D.new()
	NavigationServer3D.parse_source_geometry_data(nm, src, world)
	NavigationServer3D.bake_from_source_geometry_data(nm, src)
	_keep_connected(nm, Vector3(0, 0, 8.0))
	ResourceSaver.save(nm, DIR + "square_navmesh.res")
	region.navigation_mesh = load(DIR + "square_navmesh.res")
	print("navmesh polygons: ", nm.get_polygon_count(), " vertices: ", nm.vertices.size())


## Removes navmesh islands (wall tops, table tops, the stall counter) not connected to `seed`.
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
		# The bandstand deck (polygons sit about 0.5 above the 0.6 deck) is the highest place anyone
		# walks; the stall counter (0.85) is higher.
		if seen.has(i) and centres[i].y < 1.3:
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
