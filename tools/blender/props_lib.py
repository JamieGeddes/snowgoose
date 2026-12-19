"""Shared helpers for the prop and environment generator scripts.

Every builder works in metres, Blender Z-up, with the model's base on z = 0 at the
origin. glTF export converts to Godot's Y-up: Blender -Y becomes Godot +Z, so the
"front" of every prop is built facing Blender -Y and faces Godot +Z after import.
Shapes are bevelled and smooth shaded; materials are flat principled colours named
after their role. A material name containing "felt" gets the felt toon variant in Godot.
A material name containing "noline" is drawn without the ink outline (lettering).
Colliders: objects named "<x>-convcolonly" become convex StaticBody3D shapes on import.
"""

import math
import os
import random
import zlib

import bmesh
import bpy
from mathutils import Matrix, Vector, noise

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", ".."))

PALETTE = {
	"snow": "#F4F7FB",
	"snow_shadow": "#C9D6EA",
	"ice": "#A9D8E8",
	"pine": "#2F6B4A",
	"pine_dark": "#25573D",
	"green": "#4C9A3F",
	"teal": "#2B6F8A",
	"orange": "#F2A52B",
	"ink": "#26222B",
	"wood": "#B9774A",
	"wood_dark": "#8A5536",
	"wood_light": "#D39A68",
	"bark": "#6B4A35",
	"brick": "#C4553F",
	"mustard": "#E3B341",
	"plum": "#7A4B7A",
	"lamp": "#FFD98A",
	"metal": "#5E6470",
	"metal_light": "#9AA3AE",
	"stone": "#8E96A3",
	"stone_light": "#AEB6C2",
	"cream": "#F3E6CC",
	"water": "#1E3F55",
	"reed": "#B79A5B",
	"reed_dark": "#7A5A3A",
	"fish": "#7FA3B5",
	"fish_belly": "#DDE7EA",
	"red": "#C4553F",
	"white": "#FBFAF5",
	"black": "#26222B",
	"carrot": "#EE7A2A",
	"leaf": "#5FA046",
	"brass": "#D4A84A",
	"glass": "#CFE8EE",
	"marshmallow": "#FBF1F2",
	"cocoa": "#6B3E2E",
	"rope": "#C9A978",
}


def srgb_to_linear(c):
	return c / 12.92 if c <= 0.04045 else ((c + 0.055) / 1.055) ** 2.4


def hex_rgba(h):
	h = h.lstrip("#")
	return tuple(srgb_to_linear(int(h[i:i + 2], 16) / 255.0) for i in (0, 2, 4)) + (1.0,)


_mats = {}


def mat(name, colour=None, emission=None, emission_strength=1.0):
	"""Principled material with a flat base colour. `colour` is a hex or palette key."""
	if name in _mats and _mats[name].name in bpy.data.materials:
		return _mats[name]
	colour = colour or name
	h = PALETTE.get(colour, colour)
	m = bpy.data.materials.new(name)
	m.use_nodes = True
	bsdf = m.node_tree.nodes.get("Principled BSDF")
	bsdf.inputs["Base Color"].default_value = hex_rgba(h)
	bsdf.inputs["Roughness"].default_value = 0.9
	if emission:
		bsdf.inputs["Emission Color"].default_value = hex_rgba(PALETTE.get(emission, emission))
		bsdf.inputs["Emission Strength"].default_value = emission_strength
	m.diffuse_color = hex_rgba(h)
	_mats[name] = m
	return m


def reset():
	bpy.ops.wm.read_factory_settings(use_empty=True)
	_mats.clear()


def _obj_from_bm(name, bm, material=None):
	me = bpy.data.meshes.new(name)
	bm.to_mesh(me)
	bm.free()
	ob = bpy.data.objects.new(name, me)
	bpy.context.scene.collection.objects.link(ob)
	if material is not None:
		me.materials.append(material)
	return ob


def _bevel(ob, width, segments=3, angle=None):
	if width <= 0:
		return
	m = ob.modifiers.new("Bevel", "BEVEL")
	m.width = width
	m.segments = segments
	m.profile = 0.5
	m.use_clamp_overlap = True
	if angle is None:
		m.limit_method = "NONE"
	else:
		m.limit_method = "ANGLE"
		m.angle_limit = math.radians(angle)


def place(ob, loc=(0, 0, 0), rot=(0, 0, 0), scale=None):
	ob.location = loc
	ob.rotation_euler = [math.radians(a) for a in rot]
	if scale is not None:
		ob.scale = scale
	return ob


def box(name, size, loc=(0, 0, 0), material=None, bevel=0.02, segments=3, rot=(0, 0, 0)):
	"""Rounded box; `loc` is the centre of the BOTTOM face."""
	bm = bmesh.new()
	bmesh.ops.create_cube(bm, size=1.0)
	sx, sy, sz = size
	for v in bm.verts:
		v.co = Vector((v.co.x * sx, v.co.y * sy, (v.co.z + 0.5) * sz))
	ob = _obj_from_bm(name, bm, material)
	_bevel(ob, min(bevel, min(size) * 0.49), segments)
	return place(ob, loc, rot)


def cyl(name, r, h, loc=(0, 0, 0), material=None, r2=None, verts=20, bevel=0.01, segments=2, rot=(0, 0, 0),
		cap_ends=True):
	"""Cylinder or cone (r2 = top radius) standing on `loc`."""
	bm = bmesh.new()
	r2 = r if r2 is None else r2
	bmesh.ops.create_cone(bm, cap_ends=cap_ends, cap_tris=False, segments=verts, radius1=r, radius2=r2, depth=h)
	for v in bm.verts:
		v.co.z += h * 0.5
	ob = _obj_from_bm(name, bm, material)
	_bevel(ob, min(bevel, h * 0.45, max(min(r, r2), 0.001) * 0.9) if bevel else 0, segments, angle=35)
	return place(ob, loc, rot)


def sphere(name, r, loc=(0, 0, 0), material=None, scale=(1, 1, 1), segs=24, rings=14, rot=(0, 0, 0)):
	"""UV sphere centred on `loc`."""
	bm = bmesh.new()
	bmesh.ops.create_uvsphere(bm, u_segments=segs, v_segments=rings, radius=r)
	for v in bm.verts:
		v.co = Vector((v.co.x * scale[0], v.co.y * scale[1], v.co.z * scale[2]))
	ob = _obj_from_bm(name, bm, material)
	return place(ob, loc, rot)


def torus(name, major, minor, loc=(0, 0, 0), material=None, rot=(0, 0, 0), major_segs=32, minor_segs=12,
		arc=360.0):
	"""Torus (or partial arc) in the XY plane, centred on `loc`."""
	bm = bmesh.new()
	full = arc >= 359.9
	rings = major_segs if full else max(3, int(major_segs * arc / 360.0))
	grid = []
	for i in range(rings + (0 if full else 1)):
		a = math.radians(arc) * i / rings
		row = []
		for j in range(minor_segs):
			b = 2 * math.pi * j / minor_segs
			rr = major + minor * math.cos(b)
			row.append(bm.verts.new((rr * math.cos(a), rr * math.sin(a), minor * math.sin(b))))
		grid.append(row)
	n = len(grid)
	for i in range(n if full else n - 1):
		r0, r1 = grid[i], grid[(i + 1) % n]
		for j in range(minor_segs):
			bm.faces.new((r0[j], r1[j], r1[(j + 1) % minor_segs], r0[(j + 1) % minor_segs]))
	if not full:
		for row in (grid[0], grid[-1]):
			c = bm.verts.new(sum((v.co for v in row), Vector()) / len(row))
			for j in range(minor_segs):
				try:
					bm.faces.new((row[j], row[(j + 1) % minor_segs], c))
				except ValueError:
					pass
	bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
	ob = _obj_from_bm(name, bm, material)
	return place(ob, loc, rot)


def tube_path(name, points, radius, material=None, sides=10, radii=None, cap=True):
	"""A smooth tube following `points` (list of xyz). `radii` optionally per point."""
	bm = bmesh.new()
	pts = [Vector(p) for p in points]
	rings = []
	for i, p in enumerate(pts):
		t = (pts[min(i + 1, len(pts) - 1)] - pts[max(i - 1, 0)]).normalized()
		up = Vector((0, 0, 1)) if abs(t.z) < 0.9 else Vector((1, 0, 0))
		a = t.cross(up).normalized()
		b = t.cross(a).normalized()
		r = radii[i] if radii else radius
		rings.append([bm.verts.new(p + (a * math.cos(2 * math.pi * k / sides) + b * math.sin(2 * math.pi * k / sides)) * r)
			for k in range(sides)])
	for i in range(len(rings) - 1):
		for k in range(sides):
			bm.faces.new((rings[i][k], rings[i][(k + 1) % sides], rings[i + 1][(k + 1) % sides], rings[i + 1][k]))
	if cap:
		for ring, end in ((rings[0], pts[0]), (rings[-1], pts[-1])):
			c = bm.verts.new(end)
			for k in range(sides):
				bm.faces.new((ring[k], ring[(k + 1) % sides], c))
	bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
	return _obj_from_bm(name, bm, material)


def blob(name, balls, material=None, resolution=0.08, threshold=0.6):
	"""Metaball blob converted to a mesh. balls = [(xyz, radius, (sx, sy, sz)?), ...]."""
	mb = bpy.data.metaballs.new(name + "_mb")
	mb.resolution = resolution
	mb.render_resolution = resolution
	mb.threshold = threshold
	for b in balls:
		e = mb.elements.new()
		e.co = b[0]
		e.radius = b[1]
		if len(b) > 2:
			e.type = "ELLIPSOID"
			e.size_x, e.size_y, e.size_z = b[2]
	tmp = bpy.data.objects.new(name + "_tmp", mb)
	bpy.context.scene.collection.objects.link(tmp)
	dg = bpy.context.evaluated_depsgraph_get()
	me = bpy.data.meshes.new_from_object(tmp.evaluated_get(dg))
	bpy.data.objects.remove(tmp)
	bpy.data.metaballs.remove(mb)
	me.name = name
	ob = bpy.data.objects.new(name, me)
	bpy.context.scene.collection.objects.link(ob)
	if material is not None:
		me.materials.append(material)
	return ob


def displace(ob, amount, scale=1.0, seed=0, flatten_below=None):
	"""Low-frequency noise displacement along normals (rocks, snow lumps)."""
	me = ob.data
	off = Vector((seed * 13.1, seed * 7.7, seed * 3.3))
	for v in me.vertices:
		d = noise.noise(v.co * scale + off) * amount
		v.co += v.normal * d
		if flatten_below is not None and v.co.z < flatten_below:
			v.co.z = flatten_below
	me.update()


def smooth(ob, subdiv=0):
	if subdiv:
		m = ob.modifiers.new("Subsurf", "SUBSURF")
		m.levels = subdiv
		m.render_levels = subdiv
	ob.data.shade_smooth()
	return ob


def apply_all(ob):
	"""Bake modifiers and transforms into the mesh."""
	dg = bpy.context.evaluated_depsgraph_get()
	me = bpy.data.meshes.new_from_object(ob.evaluated_get(dg))
	old = ob.data
	ob.modifiers.clear()
	ob.data = me
	if old.users == 0:
		bpy.data.meshes.remove(old)
	me.transform(ob.matrix_basis)
	ob.matrix_basis = Matrix.Identity(4)
	me.shade_smooth()
	return ob


def join(name, objs):
	"""Apply and join `objs` into one smooth-shaded mesh object named `name`."""
	objs = [apply_all(o) for o in objs]
	bm = bmesh.new()
	out = bpy.data.meshes.new(name)
	mats = []
	for o in objs:
		for m in o.data.materials:
			if m not in mats:
				mats.append(m)
	for m in mats:
		out.materials.append(m)
	for o in objs:
		tmp = o.data.copy()
		remap = [mats.index(m) for m in o.data.materials] or [0]
		for p in tmp.polygons:
			p.material_index = remap[min(p.material_index, len(remap) - 1)]
		bm.from_mesh(tmp)
		bpy.data.meshes.remove(tmp)
		me = o.data
		bpy.data.objects.remove(o)
		if me.users == 0:
			bpy.data.meshes.remove(me)
	bm.to_mesh(out)
	bm.free()
	out.shade_smooth()
	ob = bpy.data.objects.new(name, out)
	bpy.context.scene.collection.objects.link(ob)
	return ob


def collider_box(name, size, loc=(0, 0, 0), rot=(0, 0, 0)):
	"""Invisible convex collider (box). `loc` is the centre of the bottom face."""
	ob = box(name + "-convcolonly", size, loc, None, bevel=0, rot=rot)
	return apply_all(ob)


def collider_cyl(name, r, h, loc=(0, 0, 0), verts=10):
	ob = cyl(name + "-convcolonly", r, h, loc, None, verts=verts, bevel=0)
	return apply_all(ob)


def export(rel_path, objs=None):
	"""Export the scene (or `objs`) as .glb to ROOT/rel_path."""
	path = os.path.join(ROOT, rel_path)
	os.makedirs(os.path.dirname(path), exist_ok=True)
	bpy.ops.object.select_all(action="DESELECT")
	for o in objs or bpy.context.scene.objects:
		o.select_set(True)
	bpy.ops.export_scene.gltf(
		filepath=path,
		export_format="GLB",
		use_selection=True,
		export_apply=True,
		export_yup=True,
		export_materials="EXPORT",
		export_normals=True,
		export_texcoords=True,
		export_vertex_color="NONE",
		export_animations=False,
		export_cameras=False,
		export_lights=False,
	)
	print("exported", rel_path)


def build(rel_path, builder, *args, **kwargs):
	"""Reset, run `builder` (returns list of objects), export. Errors are reported, not fatal."""
	reset()
	random.seed(zlib.crc32(rel_path.encode()))
	try:
		builder(*args, **kwargs)
		export(rel_path)
	except Exception as exc:  # keep going so one broken prop does not stop the batch
		import traceback
		traceback.print_exc()
		print("FAILED", rel_path, exc)


def text(name, body, size, loc=(0, 0, 0), material=None, depth=0.006, rot=(90, 0, 0)):
	"""Raised lettering as a mesh, centred on `loc`, facing -Y by default."""
	cu = bpy.data.curves.new(name + "_txt", "FONT")
	cu.body = body
	cu.align_x = "CENTER"
	cu.align_y = "CENTER"
	cu.size = size
	cu.extrude = depth
	cu.bevel_depth = depth * 0.4
	cu.bevel_resolution = 1
	cu.resolution_u = 4
	tmp = bpy.data.objects.new(name + "_tmp", cu)
	bpy.context.scene.collection.objects.link(tmp)
	dg = bpy.context.evaluated_depsgraph_get()
	me = bpy.data.meshes.new_from_object(tmp.evaluated_get(dg))
	bpy.data.objects.remove(tmp)
	me.name = name
	ob = bpy.data.objects.new(name, me)
	bpy.context.scene.collection.objects.link(ob)
	if material is not None:
		me.materials.append(material)
	return place(ob, loc, rot)


def ring_wave(ob, amount, waves, below_z=None, outward_only=False):
	"""Scallop the rim of a cone/cylinder: vertices below `below_z` move radially by a sine wave."""
	for v in ob.data.vertices:
		if below_z is None or v.co.z <= below_z:
			a = math.atan2(v.co.y, v.co.x)
			wave = math.sin(a * waves)
			k = 1.0 + amount * ((0.5 + 0.5 * wave) if outward_only else wave)
			v.co.x *= k
			v.co.y *= k
			v.co.z -= amount * 0.6 * (0.5 + 0.5 * math.sin(a * waves + 1.0))
	ob.data.update()


def prism(name, pts_xz, thickness, y=0.0, material=None, bevel=0.02):
	"""Flat polygon in the XZ plane (points as (x, z)), extruded `thickness` along Y around `y`."""
	bm = bmesh.new()
	front = [bm.verts.new((x, y - thickness / 2, z)) for x, z in pts_xz]
	back = [bm.verts.new((x, y + thickness / 2, z)) for x, z in pts_xz]
	n = len(pts_xz)
	bm.faces.new(front)
	bm.faces.new(list(reversed(back)))
	for i in range(n):
		j = (i + 1) % n
		bm.faces.new((front[i], back[i], back[j], front[j]))
	bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
	ob = _obj_from_bm(name, bm, material)
	_bevel(ob, bevel, 2)
	return ob
