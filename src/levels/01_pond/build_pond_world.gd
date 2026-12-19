extends SceneTree
## Generates res://src/levels/01_pond/pond_world.tscn (Level 1 static world) from the
## Blender assets: terrain, ice, props, colliders, boundary, markers and a baked navmesh.
## Run: godot --headless --path . -s res://src/levels/01_pond/build_pond_world.gd
## Re-run after changing layout or assets. Everything is deterministic.

const OUT := "res://src/levels/01_pond/pond_world.tscn"
const DIR := "res://src/levels/01_pond/"
const PROPS := "res://assets/props/"
const ENV := "res://assets/environment/"

## Pond ellipse (ice extends to POND_ICE_E, shoreline where the bank meets ice level).
const POND_C := Vector2(0.0, -2.0)
const POND_R := Vector2(13.0, 10.0)
const POND_ICE_E := 1.12
const ICE_Y := -0.25
const HOLE := Vector2(5.5, -6.0)
const HOLE_R := 0.44
const LAP_C := Vector2(-3.5, 0.0)
const LAP_R := Vector2(6.5, 5.0)
## Playable radius; invisible wall just outside.
const PLAY_R := 28.5
const WALL_R := 30.0

const HUT_POS := Vector3(19.5, 0.0, 0.0)
const HUT_YAW := -90.0
const GATE_POS := Vector3(0.0, 0.0, -29.5)

## Trodden paths (world XZ polylines).
var paths: Array = [
	[Vector2(0, -28.5), Vector2(1.5, -23), Vector2(6, -17.5), Vector2(12.5, -11), Vector2(16.5, -5), Vector2(17.2, -1)],
	[Vector2(17.2, -1), Vector2(17.0, 3.5), Vector2(15.5, 9), Vector2(9, 13.5), Vector2(0, 14.5), Vector2(-7, 13.8),
		Vector2(-12.5, 9), Vector2(-15.5, 2), Vector2(-16.0, -6)],
	[Vector2(17.0, 3.5), Vector2(19.6, 2.6)],
]
## Flat pads under structures: [centre, radius].
var pads: Array = [
	[Vector2(19.5, 0), 4.5], [Vector2(19.5, -4.5), 2.0], [Vector2(0, -29.5), 4.0], [Vector2(13.5, 9.5), 1.8],
	[Vector2(-12, 11), 1.6], [Vector2(-5, 13.5), 1.6], [Vector2(-15.5, -6), 1.8],
]

var noise := FastNoiseLite.new()
var rng := RandomNumberGenerator.new()
var world: Node3D
var markers: Node3D
var structures: Node3D
var nature: Node3D
var placed: Array[Vector2] = []  # footprints to keep scatter away from


func _initialize() -> void:
	noise.seed = 7
	noise.frequency = 0.06
	rng.seed = 2024
	world = Node3D.new()
	world.name = "PondWorld"
	get_root().add_child.call_deferred(world)
	_add(world, load("res://src/art/winter_environment.tscn").instantiate(), "WinterEnvironment")
	structures = _node(world, "Structures")
	nature = _node(world, "Nature")
	markers = _node(world, "Markers")


var _started := false


func _process(_delta: float) -> bool:
	if _started or not world.is_inside_tree():
		return false
	_started = true
	_build_terrain()
	_build_ice()
	_build_structures()
	_build_nature()
	_build_boundary()
	_build_lights_and_probe()
	_build_markers()
	_bake_navigation()
	get_root().remove_child(world)
	world.set_script(load(DIR + "pond_world.gd"))
	_save()
	world.free()
	return true


# --- helpers -------------------------------------------------------------------------

func _node(parent: Node, n: String) -> Node3D:
	var x := Node3D.new()
	x.name = n
	_add(parent, x, n)
	return x


func _add(parent: Node, child: Node, n: String) -> Node:
	child.name = n
	parent.add_child(child)
	child.owner = world if child != world else null
	return child


func _inst(parent: Node, path: String, n: String, pos: Vector3, yaw_deg: float = 0.0, scale: float = 1.0) -> Node3D:
	var s: PackedScene = load(path)
	var inst: Node3D = s.instantiate()
	inst.position = pos
	inst.rotation_degrees.y = yaw_deg
	if scale != 1.0:
		inst.scale = Vector3.ONE * scale
	_add(parent, inst, n)
	return inst


func _marker(n: String, pos: Vector3, yaw_deg: float = 0.0) -> void:
	var m := Marker3D.new()
	m.position = pos
	m.rotation_degrees.y = yaw_deg
	m.gizmo_extents = 0.4
	_add(markers, m, n)


## Yaw (degrees) that turns a model's front (+Z) to face `target` from `from`.
func _face(from: Vector3, target: Vector3) -> float:
	var d := target - from
	return rad_to_deg(atan2(d.x, d.z))


func _pond_e(p: Vector2) -> float:
	return ((p - POND_C) / POND_R).length()


func _path_amount(p: Vector2) -> float:
	var best := 1e9
	for line in paths:
		for i in line.size() - 1:
			var a: Vector2 = line[i]
			var b: Vector2 = line[i + 1]
			var t := clampf((p - a).dot(b - a) / (b - a).length_squared(), 0.0, 1.0)
			best = minf(best, p.distance_to(a.lerp(b, t)))
	# Wobble the edge so paths look trodden, not ruled.
	var w := 1.0 + noise.get_noise_2d(p.x * 3.0, p.y * 3.0) * 0.25
	return 1.0 - smoothstep(0.55 * w, 1.25 * w, best)


func height(x: float, z: float) -> float:
	var p := Vector2(x, z)
	var r := p.length()
	var h := noise.get_noise_2d(x, z) * 0.14
	h += smoothstep(26.0, 34.0, r) * 1.1 + smoothstep(34.0, 75.0, r) * 7.0
	h += noise.get_noise_2d(x * 0.5 + 100.0, z * 0.5) * smoothstep(30.0, 50.0, r) * 2.5
	for pad in pads:
		var c: Vector2 = pad[0]
		var rad: float = pad[1]
		h = lerpf(0.0, h, smoothstep(rad, rad + 2.0, p.distance_to(c)))
	var e := _pond_e(p)
	if e < 1.2:
		h = lerpf(-0.55, h, smoothstep(1.0, 1.2, e))
	h -= _path_amount(p) * 0.025
	return h


func _smoothstep(a: float, b: float, x: float) -> float:
	return smoothstep(a, b, x)


# --- terrain -------------------------------------------------------------------------

func _grid_mesh(half: float, step: float, skip_inside: float, drop: float, with_paths: bool) -> ArrayMesh:
	var n := int(round(half * 2.0 / step)) + 1
	var verts := PackedVector3Array()
	var cols := PackedColorArray()
	verts.resize(n * n)
	cols.resize(n * n)
	for j in n:
		for i in n:
			var x := -half + i * step
			var z := -half + j * step
			verts[j * n + i] = Vector3(x, height(x, z) - drop, z)
			var path := _path_amount(Vector2(x, z)) * 0.95 if with_paths else 0.0
			cols[j * n + i] = Color(1.0, 1.0 - path, 1.0, 1.0)
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for v in verts.size():
		st.set_color(cols[v])
		st.set_uv(Vector2(verts[v].x, verts[v].z))
		st.add_vertex(verts[v])
	for j in n - 1:
		for i in n - 1:
			var x := -half + (i + 0.5) * step
			var z := -half + (j + 0.5) * step
			if skip_inside > 0.0 and absf(x) < skip_inside and absf(z) < skip_inside:
				continue
			var a := j * n + i
			var b := a + 1
			var c := a + n
			var d := c + 1
			# Clockwise when seen from above (Godot front faces).
			st.add_index(a)
			st.add_index(b)
			st.add_index(c)
			st.add_index(b)
			st.add_index(d)
			st.add_index(c)
	st.generate_normals()
	return st.commit()


func _build_terrain() -> void:
	var snow: Material = load("res://src/art/snow_material.tres")
	var body := StaticBody3D.new()
	_add(world, body, "Terrain")
	body.add_to_group("pond_nav_source")
	var inner := _grid_mesh(36.0, 0.5, 0.0, 0.0, true)
	ResourceSaver.save(inner, DIR + "terrain_inner.res")
	var mi := MeshInstance3D.new()
	mi.mesh = load(DIR + "terrain_inner.res")
	mi.material_override = snow
	_add(body, mi, "Ground")
	var shape := CollisionShape3D.new()
	shape.shape = mi.mesh.create_trimesh_shape()
	_add(body, shape, "GroundShape")
	var outer := _grid_mesh(90.0, 2.0, 35.0, 0.03, false)
	ResourceSaver.save(outer, DIR + "terrain_outer.res")
	var mo := MeshInstance3D.new()
	mo.mesh = load(DIR + "terrain_outer.res")
	mo.material_override = snow
	_add(world, mo, "FarGround")


func _build_ice() -> void:
	# Polar mesh around the fishing hole so the hole edge is a clean circle.
	var seg := 144
	var rings := 44
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	st.set_normal(Vector3.UP)
	for a in seg:
		var ang := TAU * a / seg
		var d := Vector2(cos(ang), sin(ang))
		var q0 := (HOLE - POND_C) / POND_R
		var qd := d / POND_R
		var A := qd.dot(qd)
		var B := 2.0 * q0.dot(qd)
		var C := q0.dot(q0) - POND_ICE_E * POND_ICE_E
		var tmax := (-B + sqrt(B * B - 4.0 * A * C)) / (2.0 * A)
		for r in rings + 1:
			var t := HOLE_R + (tmax - HOLE_R) * pow(float(r) / rings, 1.7)
			var p := HOLE + d * t
			st.set_uv(p)
			st.add_vertex(Vector3(p.x, ICE_Y, p.y))
	for a in seg:
		var a2 := (a + 1) % seg
		for r in rings:
			var i0 := a * (rings + 1) + r
			var i1 := a2 * (rings + 1) + r
			st.add_index(i0)
			st.add_index(i0 + 1)
			st.add_index(i1)
			st.add_index(i1)
			st.add_index(i0 + 1)
			st.add_index(i1 + 1)
	var mesh := st.commit()
	# Make sure the faces point up (front = clockwise from above).
	var arr := mesh.surface_get_arrays(0)
	var v: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
	var idx: PackedInt32Array = arr[Mesh.ARRAY_INDEX]
	var n := (v[idx[1]] - v[idx[0]]).cross(v[idx[2]] - v[idx[0]])
	if n.y > 0.0:
		for i in range(0, idx.size(), 3):
			var tmp := idx[i + 1]
			idx[i + 1] = idx[i + 2]
			idx[i + 2] = tmp
		arr[Mesh.ARRAY_INDEX] = idx
		mesh = ArrayMesh.new()
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	ResourceSaver.save(mesh, DIR + "ice_mesh.res")
	var body := StaticBody3D.new()
	_add(world, body, "Ice")
	body.add_to_group("pond_nav_source")
	var mi := MeshInstance3D.new()
	mi.mesh = load(DIR + "ice_mesh.res")
	var mat: ShaderMaterial = load("res://src/art/ice_material.tres").duplicate()
	mat.set_shader_parameter("pond_centre", Vector3(POND_C.x, 0, POND_C.y))
	mat.set_shader_parameter("pond_radii", POND_R * POND_ICE_E)
	mat.set_shader_parameter("lap_centre", Vector3(LAP_C.x, 0, LAP_C.y))
	mat.set_shader_parameter("lap_radii", LAP_R)
	ResourceSaver.save(mat, DIR + "pond_ice_material.tres")
	mi.material_override = load(DIR + "pond_ice_material.tres")
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_add(body, mi, "IceMesh")
	var shape := CollisionShape3D.new()
	shape.shape = mi.mesh.create_trimesh_shape()
	_add(body, shape, "IceShape")


# --- structures ----------------------------------------------------------------------

func _hut_xf() -> Transform3D:
	return Transform3D(Basis(Vector3.UP, deg_to_rad(HUT_YAW)), HUT_POS)


## Hut-local point given in Blender coordinates (x right, y back, z up).
func _hut_point(bx: float, by: float, bz: float) -> Vector3:
	return _hut_xf() * Vector3(bx, bz, -by)


func _on_ground(x: float, z: float, lift: float = 0.0) -> Vector3:
	return Vector3(x, height(x, z) + lift, z)


func _build_structures() -> void:
	structures.add_to_group("pond_nav_source")
	_inst(structures, PROPS + "hut.glb", "Hut", HUT_POS, HUT_YAW)
	placed.append(Vector2(HUT_POS.x, HUT_POS.z))
	_inst(structures, PROPS + "woodpile.glb", "Woodpile", Vector3(19.6, 0, -4.6), HUT_YAW)
	var crate_a := _hut_point(-1.2, 1.75, 0.0)
	_inst(structures, PROPS + "crate.glb", "CrateA", crate_a, HUT_YAW + 8.0)
	_inst(structures, PROPS + "crate.glb", "CrateB", crate_a + Vector3(0, 0.48, 0), HUT_YAW - 12.0, 0.9)
	_inst(structures, PROPS + "crate.glb", "VegCrate", _hut_point(2.25, 1.1, 0.0), HUT_YAW + 4.0)
	_inst(structures, PROPS + "sledge.glb", "Sledge", Vector3(22.6, 0, 1.6), 70.0)
	_inst(structures, PROPS + "broom.glb", "Broom", _hut_point(-1.85, -0.6, 0.0) + Vector3(0, 0, 0), 0.0)
	# Bench facing the pond.
	var bench_pos := Vector3(13.5, 0, 9.5)
	_inst(structures, PROPS + "bench.glb", "Bench", bench_pos, _face(bench_pos, Vector3(POND_C.x, 0, POND_C.y)))
	# Snowman, looking at the pond.
	var sm := Vector3(-12, 0, 11)
	_inst(structures, PROPS + "snowman.glb", "Snowman", sm, _face(sm, Vector3(POND_C.x, 0, POND_C.y)))
	# Jetty on the west bank along +X, at z = -6.
	_inst(structures, PROPS + "jetty.glb", "Jetty", Vector3(-14.4, ICE_Y, -6.0))
	var ramp := StaticBody3D.new()
	_add(structures, ramp, "JettyRamp")
	var rs := CollisionShape3D.new()
	var rb := BoxShape3D.new()
	rb.size = Vector3(1.4, 0.1, 1.6)
	rs.shape = rb
	rs.position = Vector3(-15.0, 0.0, -6.0)
	rs.rotation_degrees.z = 6.0
	_add(ramp, rs, "RampShape")
	# Nest on the south bank, reeds around it.
	_inst(structures, PROPS + "nest.glb", "Nest", _on_ground(-5, 13.5, -0.03), 20.0)
	_inst(structures, ENV + "fishing_hole.glb", "FishingHole", Vector3(HOLE.x, ICE_Y, HOLE.y))
	# Gate, fence either side.
	_inst(structures, PROPS + "gate_posts.glb", "GatePosts", GATE_POS)
	_inst(structures, PROPS + "gate_leaf.glb", "GateLeaf", GATE_POS + Vector3(-1.5, 0, 0))
	for side in [-1, 1]:
		for k in 5:
			var x: float = side * (3.6 + k * 3.05)
			var z := GATE_POS.z + 0.15 * k * k * 0.25
			var p := _on_ground(x, z, -0.02)
			_inst(structures, PROPS + "fence.glb", "Fence%s%d" % ["W" if side < 0 else "E", k], p,
				-side * (k * 2.6))
	# Lamp posts along the paths.
	var lamps := [Vector2(2.6, -22.5), Vector2(11.0, -13.5), Vector2(17.6, -8.0), Vector2(15.6, 12.2),
		Vector2(2.2, 16.0), Vector2(-14.6, 9.5)]
	for i in lamps.size():
		var l: Vector2 = lamps[i]
		_inst(structures, PROPS + "lamp_post.glb", "LampPost%d" % (i + 1), _on_ground(l.x, l.y, -0.02))
		placed.append(l)
	for p in [Vector2(13.5, 9.5), Vector2(-12, 11), Vector2(-5, 13.5), Vector2(-12, -6), Vector2(0, -29.5),
			Vector2(19.6, -4.6), Vector2(22.6, 1.6)]:
		placed.append(p)


# --- nature --------------------------------------------------------------------------

func _clear(p: Vector2, r: float) -> bool:
	for q in placed:
		if p.distance_to(q) < r:
			return false
	if _pond_e(p) < 1.35:
		return false
	if _path_amount(p) > 0.05:
		return false
	return true


func _build_nature() -> void:
	nature.add_to_group("pond_nav_source")
	var count := 0
	# Tree ring: dense band beyond the playable edge, thinning into the far hills.
	var ring_specs := [[29.5, 0.85, 3.4], [33.0, 1.0, 3.6], [37.0, 0.9, 4.2], [42.0, 0.75, 5.0], [48.0, 0.6, 6.0],
		[56.0, 0.5, 7.5]]
	for spec in ring_specs:
		var radius: float = spec[0]
		var density: float = spec[1]
		var spacing: float = spec[2]
		var n := int(TAU * radius / spacing)
		for i in n:
			var a := TAU * (i + rng.randf_range(-0.3, 0.3)) / n
			var r := radius + rng.randf_range(-1.2, 1.2)
			var p := Vector2(cos(a), sin(a)) * r
			# Keep the view of the gate and the road to the market open.
			if p.y < -20.0 and absf(p.x) < 5.0 + (absf(p.y) - 20.0) * 0.25:
				continue
			if rng.randf() > density:
				continue
			var kind := "pine_large" if r > 31.0 and rng.randf() < 0.6 else ("pine_medium" if rng.randf() < 0.65 else "pine_small")
			var s := rng.randf_range(0.85, 1.2)
			if r > 36.0:
				kind = "pine_far"
				s *= rng.randf_range(0.8, 1.15)
			var t := _inst(nature, ENV + kind + ".glb", "Pine%03d" % count, _on_ground(p.x, p.y, -0.1),
				rng.randf_range(0, 360), s)
			if r > 36.0:
				t.set_meta("far", true)
			count += 1
	# Groves inside the play area: landmarks and cover.
	var groves := [[Vector2(-21, -12), 4], [Vector2(24, -12), 3], [Vector2(-20, 17), 3], [Vector2(18, 19), 3],
		[Vector2(-8, -20), 2], [Vector2(25, 9), 2]]
	for g in groves:
		var c: Vector2 = g[0]
		for k in int(g[1]):
			var p := c + Vector2(rng.randf_range(-3.0, 3.0), rng.randf_range(-3.0, 3.0))
			if not _clear(p, 3.0):
				continue
			var kind: String = ["pine_medium", "pine_small", "pine_large"][k % 3]
			_inst(nature, ENV + kind + ".glb", "Pine%03d" % count, _on_ground(p.x, p.y, -0.05), rng.randf_range(0, 360),
				rng.randf_range(0.9, 1.1))
			placed.append(p)
			count += 1
	# Snowbanks along the boundary, tangent to the ring, plus a few drifts inside.
	var banks := ["snowbank_a", "snowbank_b", "snowbank_c"]
	var nb := 22
	for i in nb:
		var a := TAU * (i + 0.5) / nb + rng.randf_range(-0.05, 0.05)
		var p := Vector2(cos(a), sin(a)) * (PLAY_R + rng.randf_range(-0.3, 0.8))
		if p.y < -24.0 and absf(p.x) < 18.0:
			continue  # the fence does the job by the gate
		var yaw := rad_to_deg(-a) + 90.0
		_inst(nature, ENV + banks[i % 3] + ".glb", "Snowbank%02d" % i, _on_ground(p.x, p.y, -0.15), yaw,
			rng.randf_range(0.9, 1.15))
	for d in [[Vector2(-22, 4), 20.0], [Vector2(8, -24), -30.0], [Vector2(24, -4), 80.0], [Vector2(-9, 21), 10.0]]:
		var p: Vector2 = d[0]
		_inst(nature, ENV + "snowbank_b.glb", "Drift%d" % int(p.x), _on_ground(p.x, p.y, -0.2), d[1], 0.8)
		placed.append(p)
	# Rocks by the shore and in the groves.
	var rocks := [[Vector2(-13.6, 6.5), "rock_b"], [Vector2(-12.4, 7.6), "rock_c"], [Vector2(9.5, -12.5), "rock_a"],
		[Vector2(14.8, -3.5), "rock_c"], [Vector2(-3.5, -14.2), "rock_b"], [Vector2(-2.2, -14.6), "rock_c"],
		[Vector2(-19, -10), "rock_a"], [Vector2(22, 12), "rock_b"], [Vector2(6, 12.8), "rock_c"]]
	for i in rocks.size():
		var p: Vector2 = rocks[i][0]
		_inst(nature, ENV + rocks[i][1] + ".glb", "Rock%d" % i, _on_ground(p.x, p.y, -0.05), rng.randf_range(0, 360))
		placed.append(p)
	# Reeds along the south shore around the nest, and by the jetty.
	var reeds := [Vector2(-7.0, 12.4), Vector2(-3.4, 12.6), Vector2(-8.6, 10.8), Vector2(-1.5, 11.3),
		Vector2(-6.0, 11.0), Vector2(-14.2, -3.8), Vector2(-14.8, -8.2), Vector2(2.0, 10.6), Vector2(10.8, 7.0),
		Vector2(13.6, -8.5)]
	for i in reeds.size():
		var p: Vector2 = reeds[i]
		_inst(nature, ENV + "reeds.glb", "Reeds%d" % i, _on_ground(p.x, p.y, -0.05), rng.randf_range(0, 360),
			rng.randf_range(0.85, 1.2))
	# Shrubs to soften edges.
	var shrubs := [Vector2(22.5, -7.5), Vector2(16.5, -9.5), Vector2(-17.5, 13.5), Vector2(-18.5, -3),
		Vector2(5.5, -20.5), Vector2(-6, -23), Vector2(9, 18.5), Vector2(23.5, 5.5)]
	for i in shrubs.size():
		var p: Vector2 = shrubs[i]
		_inst(nature, ENV + "shrub.glb", "Shrub%d" % i, _on_ground(p.x, p.y, -0.05), rng.randf_range(0, 360),
			rng.randf_range(0.8, 1.2))


func _build_boundary() -> void:
	var body := StaticBody3D.new()
	_add(world, body, "Boundary")
	var n := 36
	for i in n:
		var a := TAU * (i + 0.5) / n
		var cs := CollisionShape3D.new()
		var box := BoxShape3D.new()
		box.size = Vector3(TAU * WALL_R / n + 0.6, 6.0, 1.0)
		cs.shape = box
		cs.position = Vector3(cos(a) * WALL_R, 2.5, sin(a) * WALL_R)
		cs.rotation.y = -a + PI / 2.0
		_add(body, cs, "Wall%02d" % i)


func _build_lights_and_probe() -> void:
	var lamps := structures.get_children().filter(func(c: Node) -> bool: return c.name.begins_with("LampPost"))
	for l in lamps:
		var o := OmniLight3D.new()
		o.position = (l as Node3D).position + Vector3(0, 3.1, 0)
		o.light_color = Color("#FFD98A")
		o.light_energy = 0.35
		o.omni_range = 2.2
		o.shadow_enabled = false
		_add(world, o, "Glow" + String(l.name).trim_prefix("LampPost"))
	var probe := ReflectionProbe.new()
	probe.position = Vector3(POND_C.x, 3.0, POND_C.y)
	probe.size = Vector3(34, 10, 28)
	probe.origin_offset = Vector3(0, -2.6, 0)
	probe.box_projection = false
	probe.update_mode = ReflectionProbe.UPDATE_ONCE
	probe.intensity = 0.7
	probe.max_distance = 60.0
	probe.ambient_mode = ReflectionProbe.AMBIENT_DISABLED
	_add(world, probe, "PondReflections")


# --- markers -------------------------------------------------------------------------

func _build_markers() -> void:
	var nest := Vector3(-5, height(-5, 13.5), 13.5)
	_marker("GooseSpawn", nest + Vector3(0, 0.1, 0), 180.0)
	_marker("Nest", nest)
	var hole := Vector3(HOLE.x, ICE_Y, HOLE.y)
	_marker("FishingHole", hole)
	var stool := hole + Vector3(1.1, 0, 0.75)
	var fisher_yaw := _face(stool, hole)
	_marker("FisherStool", stool, fisher_yaw)
	_marker("FisherSeat", stool + Vector3(0, 0.27, 0), fisher_yaw)
	_marker("FisherBucket", hole + Vector3(1.75, 0, 0.1), 0.0)
	_marker("FisherFlask", hole + Vector3(0.55, 0, 1.45), 0.0)
	_marker("FisherRadio", hole + Vector3(1.9, 0, 1.25), fisher_yaw)
	_marker("FisherRod", hole + Vector3(0.55, 0.02, 0.4), fisher_yaw + 90.0)
	for i in 6:
		var a := TAU * i / 6.0
		var p := Vector3(LAP_C.x + cos(a) * LAP_R.x, ICE_Y, LAP_C.y + sin(a) * LAP_R.y)
		# Face along the lap (anticlockwise seen from above).
		var tangent := Vector3(-sin(a) * LAP_R.x, 0, cos(a) * LAP_R.y)
		_marker("SkaterLap%d" % (i + 1), p, rad_to_deg(atan2(tangent.x, tangent.z)))
	_marker("PondCentre", Vector3(POND_C.x, ICE_Y, POND_C.y))
	_marker("PondEdgeSouth", Vector3(-3.0, ICE_Y, 8.6), 180.0)
	_marker("JettyEnd", Vector3(-8.8, ICE_Y + 0.33, -6.0), 90.0)
	# Hut (Blender-space offsets from the hut origin; front faces west).
	_marker("HutCounter", _hut_point(0.0, -0.75, 0.03), HUT_YAW)
	_marker("HutCustomer", _hut_point(0.0, -2.1, 0.0), HUT_YAW + 180.0)
	_marker("HutInside", _hut_point(-0.3, 0.2, 0.03), HUT_YAW)
	_marker("HutDoor", _hut_point(2.4, 0.3, 0.0), HUT_YAW - 90.0)
	_marker("HutSign", _hut_point(-1.35, -1.72, 1.42), HUT_YAW)
	_marker("HutBell", _hut_point(0.7, -1.3, 1.07), HUT_YAW)
	_marker("KeysHook", _hut_point(-1.55, -0.4, 1.47), HUT_YAW)
	_marker("CarrotSpot", _hut_point(2.25, 1.1, 0.5), HUT_YAW)
	_marker("MarshmallowJar", _hut_point(-1.0, -1.2, 1.07), HUT_YAW)
	_marker("MugSpot1", _hut_point(-0.6, -1.35, 1.07), HUT_YAW)
	_marker("MugSpot2", Vector3(13.2, 0.45, 9.6), 0.0)
	_marker("Woodpile", Vector3(18.3, 0, -4.6), HUT_YAW)
	_marker("LogSpot", Vector3(18.0, 0, -3.2), 0.0)
	var sm := Vector3(-12, 0, 11)
	var sm_yaw := _face(sm, Vector3(POND_C.x, 0, POND_C.y))
	var fwd := Vector3(sin(deg_to_rad(sm_yaw)), 0, cos(deg_to_rad(sm_yaw)))
	_marker("SnowmanSpot", sm, sm_yaw)
	_marker("SnowmanHead", sm + Vector3(0, 1.81, 0), sm_yaw)  # crown, matches villager head_top; scale worn items ~1.5
	_marker("SnowmanNose", sm + Vector3(0, 1.57, 0) + fwd * 0.25, sm_yaw)
	_marker("SnowmanEars", sm + Vector3(0, 1.81, 0), sm_yaw)
	_marker("BenchSeat", Vector3(13.5, 0.45, 9.5), _face(Vector3(13.5, 0, 9.5), Vector3(POND_C.x, 0, POND_C.y)))
	_marker("GateSpot", GATE_POS + Vector3(0, 0, 1.6), 180.0)
	_marker("GateLock", GATE_POS + Vector3(1.44, 0.78, 0.12), 0.0)
	_marker("GateHinge", GATE_POS + Vector3(-1.5, 0, 0), 0.0)
	_marker("MarketBeyond", GATE_POS + Vector3(0, 0, -4.0), 0.0)


# --- navigation ----------------------------------------------------------------------

func _bake_navigation() -> void:
	var region := NavigationRegion3D.new()
	_add(world, region, "NavigationRegion3D")
	var nm := NavigationMesh.new()
	nm.geometry_parsed_geometry_type = NavigationMesh.PARSED_GEOMETRY_STATIC_COLLIDERS
	nm.geometry_collision_mask = 1
	nm.geometry_source_geometry_mode = NavigationMesh.SOURCE_GEOMETRY_GROUPS_WITH_CHILDREN
	nm.geometry_source_group_name = &"pond_nav_source"
	nm.cell_size = 0.25
	nm.cell_height = 0.25
	nm.agent_height = 1.7
	nm.agent_radius = 0.25
	nm.agent_max_climb = 0.3
	nm.agent_max_slope = 35.0
	nm.region_min_size = 4.0
	nm.filter_baking_aabb = AABB(Vector3(-PLAY_R - 1.0, -2.0, -PLAY_R - 2.0), Vector3(PLAY_R * 2 + 2.0, 8.0, PLAY_R * 2 + 3.0))
	region.navigation_mesh = nm
	var src := NavigationMeshSourceGeometryData3D.new()
	NavigationServer3D.parse_source_geometry_data(nm, src, world)
	NavigationServer3D.bake_from_source_geometry_data(nm, src)
	_keep_connected(nm, Vector3(-5, 0, 12.0))
	ResourceSaver.save(nm, DIR + "pond_navmesh.res")
	region.navigation_mesh = load(DIR + "pond_navmesh.res")
	print("navmesh polygons: ", nm.get_polygon_count(), " vertices: ", nm.vertices.size())


## Removes navmesh islands (roof tops, snowbank tops) not connected to `seed`, and
## anything beyond the boundary wall.
func _keep_connected(nm: NavigationMesh, seed: Vector3) -> void:
	var verts := nm.vertices
	var polys: Array[PackedInt32Array] = []
	for i in nm.get_polygon_count():
		polys.append(nm.get_polygon(i))
	# Polygons are adjacent if they share an edge (two vertex positions).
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
			var e := [a, b] if str(a) < str(b) else [b, a]
			var ek := str(e)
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
		var d := c.distance_to(seed)
		if d < best:
			best = d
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
		var c := Vector3.ZERO
		for vi in polys[i]:
			c += verts[vi]
		c /= polys[i].size()
		if Vector2(c.x, c.z).length() > WALL_R - 0.5:
			continue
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
