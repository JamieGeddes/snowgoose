"""Level 3 (Sledging Hill) props: assets/props/*.glb.

Run: /Applications/Blender.app/Contents/MacOS/Blender -b -P tools/blender/props_hill.py [-- name ... --preview <dir>]
Fronts face Blender -Y (Godot +Z); origins are on the ground unless a builder says otherwise.
No colliders: the level scenes provide their own shapes.
`--preview <dir>` also renders <name>.png (front three-quarter) and <name>_back.png for a visual check.
"""

import math
import os
import random
import sys
import zlib

import bmesh
import bpy
from mathutils import Matrix, Vector

sys.path.insert(0, os.path.dirname(__file__))
import props_lib as L  # noqa: E402
import props_items as I  # noqa: E402
import props_market as M  # noqa: E402

TAU = math.tau
rod = M.rod
ell = M.ell
lathe = M.lathe
xform = M.xform
rot_about = M.rot_about
mat_noline = M.mat_noline

DARK_TEAL = "#235C74"
PLANKS = ("wood", "wood_light", "wood")


# ---------------------------------------------------------------- helpers

def planks(prefix, a0, a1, fixed, z0, z1, axis="x", thick=0.1, width=0.2, colours=PLANKS):
	"""Vertical planks between a0 and a1 along `axis`, centred on `fixed` on the other axis, with a
	dark backing board inside the wall thickness so the joints are not see-through."""
	out = []
	n = max(1, round((a1 - a0) / width))
	w = (a1 - a0) / n
	for i in range(n):
		c = a0 + w * (i + 0.5)
		size = (w - 0.012, thick, z1 - z0) if axis == "x" else (thick, w - 0.012, z1 - z0)
		loc = (c, fixed, z0) if axis == "x" else (fixed, c, z0)
		out.append(L.box("%s%d" % (prefix, i), size, loc, L.mat(colours[i % len(colours)]), bevel=0.02, segments=2))
	mid = (a0 + a1) / 2
	size = (a1 - a0 - 0.01, thick * 0.5, z1 - z0 - 0.01) if axis == "x" else (thick * 0.5, a1 - a0 - 0.01, z1 - z0 - 0.01)
	loc = (mid, fixed, z0 + 0.005) if axis == "x" else (fixed, mid, z0 + 0.005)
	out.append(L.box(prefix + "_back", size, loc, L.mat("wood_dark"), bevel=0.0))
	return out


def strip(name, path_xz, y0, y1, thick, material, bevel=0.005):
	"""A board of `thick` following a polyline in the XZ plane, spanning y0..y1."""
	pts = [Vector((x, 0, z)) for x, z in path_xz]
	bm = bmesh.new()
	rings = []
	for i, p in enumerate(pts):
		t = (pts[min(i + 1, len(pts) - 1)] - pts[max(i - 1, 0)]).normalized()
		n = Vector((-t.z, 0, t.x)) * (thick / 2)
		top, bot = p + n, p - n
		rings.append([bm.verts.new((top.x, y0, top.z)), bm.verts.new((top.x, y1, top.z)),
			bm.verts.new((bot.x, y1, bot.z)), bm.verts.new((bot.x, y0, bot.z))])
	for a, b in zip(rings, rings[1:]):
		for k in range(4):
			bm.faces.new((a[k], a[(k + 1) % 4], b[(k + 1) % 4], b[k]))
	bm.faces.new(rings[0])
	bm.faces.new(list(reversed(rings[-1])))
	bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
	ob = L._obj_from_bm(name, bm, material)
	L._bevel(ob, bevel, 2, angle=40)
	return ob


def clamp_ground(objs, z=0.0):
	"""Bake the objects and flatten anything below z onto it."""
	for o in objs:
		L.apply_all(o)
		for v in o.data.vertices:
			if v.co.z < z:
				v.co.z = z
		o.data.update()
	return objs


def yz_prism(name, pts_yz, thickness, x, material, bevel=0.02):
	"""Flat polygon in the YZ plane (points as (y, z)), `thickness` along X around `x`."""
	ob = L.prism(name, pts_yz, thickness, 0.0, material, bevel=bevel)
	xform([ob], Matrix.Translation((x, 0, 0)) @ Matrix.Rotation(math.radians(90), 4, "Z"))
	return ob


# ---------------------------------------------------------------- hire shed and door

SHED_W, SHED_D, SHED_H, SHED_T = 3.0, 2.4, 2.2, 0.1
DOOR_X0, DOOR_X1, DOOR_H = 0.4, 1.3, 1.9
HATCH_X0, HATCH_X1, HATCH_Z0, HATCH_Z1 = -1.2, 0.0, 0.9, 1.7
COUNTER_TOP = 0.86


def hire_shed():
	"""Sledge-hire shed. Walls 3.0 (x) by 2.4 (y), 2.2 high, 0.1 thick, hollow, no floor. Front (-Y) has
	an open doorway x 0.4..1.3 to z 1.9 and a serving hatch x -1.2..0.0, z 0.9..1.7 with a counter shelf
	(top 0.86). Ridge runs along X. Origin at the centre of the footprint."""
	W, D, H, T = SHED_W, SHED_D, SHED_H, SHED_T
	hx, hy = W / 2, D / 2
	dark = L.mat("wood_dark")
	teal = L.mat("trim", "teal")
	snow = L.mat("snow")
	fy = -hy + T / 2
	parts = []
	parts += planks("back", -hx, hx, hy - T / 2, 0, H)
	parts += planks("left", -hy, hy, -hx + T / 2, 0, H, axis="y")
	parts += planks("right", -hy, hy, hx - T / 2, 0, H, axis="y")
	parts += planks("f_a", -hx, HATCH_X0, fy, 0, H)
	parts += planks("f_low", HATCH_X0, HATCH_X1, fy, 0, HATCH_Z0)
	parts += planks("f_high", HATCH_X0, HATCH_X1, fy, HATCH_Z1, H)
	parts += planks("f_b", HATCH_X1, DOOR_X0, fy, 0, H)
	parts += planks("f_door", DOOR_X0, DOOR_X1, fy, DOOR_H, H)
	parts += planks("f_c", DOOR_X1, hx, fy, 0, H)
	for sx in (-1, 1):
		for sy in (-1, 1):
			parts.append(L.box("post%d%d" % (sx, sy), (0.12, 0.12, H), (sx * (hx - 0.06), sy * (hy - 0.06), 0), dark,
				bevel=0.025))
	# Teal trim: wall plates, door and hatch frames (outside the clear openings).
	ft = T + 0.03
	for sy in (-1, 1):
		parts.append(L.box("plate%d" % sy, (W, T + 0.02, 0.09), (0, sy * (hy - T / 2), H - 0.03), teal, bevel=0.02))
	parts.append(L.box("dj0", (0.06, ft, DOOR_H + 0.06), (DOOR_X0 - 0.03, fy, 0), teal, bevel=0.015))
	parts.append(L.box("dj1", (0.06, ft, DOOR_H + 0.06), (DOOR_X1 + 0.03, fy, 0), teal, bevel=0.015))
	parts.append(L.box("dhead", (DOOR_X1 - DOOR_X0 + 0.12, ft, 0.06), ((DOOR_X0 + DOOR_X1) / 2, fy, DOOR_H), teal,
		bevel=0.015))
	hc = (HATCH_X0 + HATCH_X1) / 2
	parts.append(L.box("hj0", (0.06, ft, HATCH_Z1 - HATCH_Z0 + 0.06), (HATCH_X0 - 0.03, fy, HATCH_Z0), teal, bevel=0.015))
	parts.append(L.box("hj1", (0.06, ft, HATCH_Z1 - HATCH_Z0 + 0.06), (HATCH_X1 + 0.03, fy, HATCH_Z0), teal, bevel=0.015))
	parts.append(L.box("hhead", (HATCH_X1 - HATCH_X0 + 0.12, ft, 0.06), (hc, fy, HATCH_Z1), teal, bevel=0.015))
	# Counter shelf: 0.3 out from the outer face, 0.2 in from the inner face.
	y_out, y_in = -hy - 0.3, -hy + T + 0.2
	parts.append(L.box("counter", (HATCH_X1 - HATCH_X0 + 0.1, y_in - y_out, 0.06), (hc, (y_in + y_out) / 2, COUNTER_TOP - 0.06),
		L.mat("wood_light"), bevel=0.02))
	for x in (HATCH_X0 + 0.12, HATCH_X1 - 0.12):
		parts.append(rod("bracket%d" % int(x * 100), (x, -hy - 0.24, COUNTER_TOP - 0.05), (x, -hy - 0.01, 0.52), 0.025, dark))
	# Hanging sign above the hatch.
	sy_ = -hy - 0.12
	parts.append(L.box("sign", (0.72, 0.04, 0.24), (hc, sy_, 1.8), L.mat("sign_board", "plum"), bevel=0.015))
	parts.append(L.text("sign_txt", "HIRE", 0.15, (hc, sy_ - 0.026, 1.92), mat_noline("letters", "cream"), depth=0.006))
	for sx in (-1, 1):
		parts.append(rod("signrope%d" % sx, (hc + sx * 0.28, sy_, 2.03), (hc + sx * 0.28, sy_, 2.2), 0.008, L.mat("rope"),
			sides=6))
	# Gable roof, ridge along X, with snow.
	pitch = 28
	tan = math.tan(math.radians(pitch))
	half = hy + 0.25
	slab = half / math.cos(math.radians(pitch))
	rise = tan * half
	roof = L.mat("roof", "wood_dark")
	for sy in (-1, 1):
		yc = sy * half / 2
		zc = H + rise / 2 - 0.02
		parts.append(L.box("roof%d" % sy, (W + 0.4, slab, 0.12), (0, yc, zc - 0.06), roof, bevel=0.04, rot=(-sy * pitch, 0, 0)))
		parts.append(L.box("roofsnow%d" % sy, (W + 0.32, slab - 0.06, 0.2), (0, yc, zc + 0.03), snow, bevel=0.08,
			segments=3, rot=(-sy * pitch, 0, 0)))
		for sx in (-1, 1):
			parts.append(L.box("barge%d%d" % (sx, sy), (0.05, slab + 0.02, 0.15), (sx * (hx + 0.2), yc, zc - 0.09), teal,
				bevel=0.02, rot=(-sy * pitch, 0, 0)))
	parts.append(L.cyl("ridgesnow", 0.15, W + 0.3, (-(W + 0.3) / 2, 0, H + rise + 0.06), snow, verts=14, bevel=0.06,
		rot=(0, 90, 0)))
	for i, (x, s) in enumerate(((-1.0, 0.3), (0.3, 0.38), (1.2, 0.26))):
		parts.append(ell("drift%d" % i, (x, -hy - 0.12, H + 0.26), (s, 0.16, 0.07), snow, rot=(pitch, 0, 0), segs=14, rings=8))
	for sx in (-1, 1):
		parts.append(yz_prism("gable%d" % sx, [(-hy, H - 0.02), (hy, H - 0.02), (0, H + tan * hy + 0.04)], 0.08,
			sx * (hx - 0.05), L.mat("wood")))
	# Peg rail on the inside of the back wall.
	parts.append(L.box("pegrail", (1.6, 0.03, 0.1), (-0.4, hy - T - 0.015, 1.5), dark, bevel=0.012))
	for i in range(4):
		x = -1.0 + i * 0.4
		parts.append(rod("peg%d" % i, (x, hy - T - 0.02, 1.55), (x, hy - T - 0.12, 1.58), 0.014, L.mat("wood_light"), sides=6))
	L.join("hire_shed", parts)


def shed_door():
	"""Plank door leaf, 0.9 x 1.9 x 0.06. Origin at the bottom of the hinge edge: the leaf runs x 0..0.9,
	z 0..1.9, centred on y = 0, front towards -Y. The handle is near the free edge on the front."""
	teal = L.mat("door", "teal")
	teal_b = L.mat("door_b", "#34809C")
	dark = L.mat("door_ledge", DARK_TEAL)
	brass = L.mat("brass")
	parts = []
	n = 5
	w = 0.9 / n
	for i in range(n):
		parts.append(L.box("plank%d" % i, (w - 0.008, 0.04, 1.9), (w * (i + 0.5), 0, 0), teal if i % 2 == 0 else teal_b,
			bevel=0.012, segments=2))
	parts.append(L.box("core", (0.88, 0.02, 1.88), (0.45, 0, 0.01), dark, bevel=0.0))
	for side in (-1, 1):
		for z in (0.28, 1.48):
			parts.append(L.box("ledge%d_%d" % (side, int(z * 100)), (0.84, 0.014, 0.14), (0.45, side * 0.023, z), dark,
				bevel=0.006, segments=2))
	parts.append(rod("brace", (0.08, -0.023, 0.44), (0.82, -0.023, 1.46), 0.007, dark, sides=6))
	parts.append(L.cyl("rose", 0.035, 0.012, (0.8, -0.02, 1.0), brass, verts=16, bevel=0.004, rot=(90, 0, 0)))
	parts.append(L.cyl("stem", 0.012, 0.035, (0.8, -0.03, 1.0), brass, verts=10, bevel=0.003, rot=(90, 0, 0)))
	parts.append(L.sphere("knob", 0.026, (0.8, -0.072, 1.0), brass, segs=14, rings=8))
	L.join("shed_door", parts)


# ---------------------------------------------------------------- sledges

def toboggan():
	"""Long wooden toboggan, 2.0 m along X with the curled prow at +X (same as the sledge), 0.5 wide,
	deck top at 0.12, prow curl to about 0.3. Origin at the centre on the ground."""
	wood = L.mat("wood")
	light = L.mat("wood_light")
	dark = L.mat("wood_dark")
	rope = L.mat("rope")
	R, x_arc, zc = 0.09, 0.9, 0.11
	path = [(-1.0, zc), (0.0, zc), (0.8, zc)]
	for a in range(-90, 121, 15):
		path.append((x_arc + R * math.cos(math.radians(a)), zc + R + R * math.sin(math.radians(a))))
	tip_x, tip_z = path[-1]
	parts = []
	for i in range(5):
		y0 = -0.25 + i * 0.1 + 0.004
		parts.append(strip("slat%d" % i, path, y0, y0 + 0.092, 0.02, light if i % 2 else wood, bevel=0.006))
	for s in (-1, 1):
		parts.append(L.box("skid%d" % s, (1.78, 0.04, 0.1), (-0.1, s * 0.18, 0.0), dark, bevel=0.015))
		parts.append(rod("stay%d" % s, (tip_x, s * 0.22, tip_z), (0.72, s * 0.22, 0.14), 0.008, rope, sides=6))
	for i, x in enumerate((-0.92, 0.12, 0.72)):
		parts.append(L.box("batten%d" % i, (0.05, 0.5, 0.025), (x, 0, 0.118), dark, bevel=0.01))
	parts.append(rod("tipbar", (tip_x, -0.25, tip_z), (tip_x, 0.25, tip_z), 0.018, dark))
	parts.append(L.box("pad", (0.78, 0.42, 0.05), (-0.42, 0, 0.12), L.mat("seat_pad", "mustard"), bevel=0.022))
	for i, x in enumerate((-0.62, -0.22)):
		parts.append(L.box("padstrap%d" % i, (0.03, 0.43, 0.052), (x, 0, 0.12), L.mat("seat_strap", "brick"), bevel=0.01))
	loop = M.smooth_path([(tip_x, -0.16, tip_z), (0.62, -0.13, 0.16), (0.36, -0.07, 0.14), (0.3, 0.0, 0.14),
		(0.36, 0.07, 0.14), (0.62, 0.13, 0.16), (tip_x, 0.16, tip_z)], 4)
	parts.append(L.tube_path("rope", loop, 0.01, rope, sides=6))
	L.join("toboggan", parts)


def sledge_rack():
	"""Timber rail rack, 2.2 wide x 0.5 deep x 1.0 high: two A-frame ends, a ridge rail and a front rail,
	snow on top, a pair of skis leaning on the front. Origin at the centre on the ground."""
	wood = L.mat("wood")
	dark = L.mat("wood_dark")
	snow = L.mat("snow")
	parts = []
	top = 0.95
	for sx in (-1, 1):
		x = sx * 1.0
		for sy in (-1, 1):
			parts.append(rod("leg%d%d" % (sx, sy), (x, sy * 0.21, 0.0), (x, 0, top + 0.01), 0.035, wood, sides=10))
		k = 1 - 0.4 / top
		parts.append(rod("tie%d" % sx, (x, -0.21 * k - 0.03, 0.4), (x, 0.21 * k + 0.03, 0.4), 0.025, dark))
	parts.append(rod("ridge", (-1.1, 0, top), (1.1, 0, top), 0.04, dark, sides=10))
	k = 1 - 0.55 / top
	parts.append(rod("rail", (-1.1, -0.21 * k - 0.03, 0.55), (1.1, -0.21 * k - 0.03, 0.55), 0.03, dark, sides=10))
	for i, (x, s) in enumerate(((-0.55, 0.38), (0.5, 0.45))):
		parts.append(ell("snow%d" % i, (x, 0, top + 0.035), (s, 0.05, 0.03), snow, segs=14, rings=8))
	for sx in (-1, 1):
		parts.append(ell("endsnow%d" % sx, (sx * 1.03, 0, top + 0.04), (0.07, 0.055, 0.03), snow, segs=10, rings=6))
	# Skis: built flat along X with the tip curling up, then stood on end leaning on the ridge rail.
	lean = math.degrees(math.atan2(0.21, 0.98))
	for i, (x, col) in enumerate(((0.28, "teal"), (0.42, "teal"))):
		path = [(0.0, 0.0), (0.4, 0.0), (0.84, 0.0)]
		for a in range(-90, 1, 15):
			path.append((0.84 + 0.14 * math.cos(math.radians(a)), 0.14 + 0.14 * math.sin(math.radians(a)) * 1.0))
		path = [(px, pz * 0.45) for px, pz in path]
		ski = strip("ski%d" % i, path, -0.04, 0.04, 0.012, L.mat("ski", col), bevel=0.004)
		band = strip("skiband%d" % i, [(0.4, 0.0), (0.5, 0.0)], -0.041, 0.041, 0.016, L.mat("ski_band", "mustard"),
			bevel=0.003)
		m = (Matrix.Translation((x, -0.245, 0.0)) @ Matrix.Rotation(math.radians(-lean), 4, "X")
			@ Matrix.Rotation(math.radians(90), 4, "Z") @ Matrix.Rotation(math.radians(-90), 4, "Y"))
		xform([ski, band], m)
		parts += [ski, band]
	M.lift_to_ground(parts)
	L.join("sledge_rack", parts)


# ---------------------------------------------------------------- snow fort

def snow_fort_wall():
	"""Packed-snow block wall, 2.0 wide (x) x 0.5 thick x 0.95 tall: three courses to 0.7 and three
	merlons to 0.95. Ends flush at x = +-1 so sections butt together. Origin at the centre of the base."""
	rng = random.Random(31)
	snow = L.mat("snow")
	snow_b = L.mat("snow_b", "#E7EEF7")
	shadow = L.mat("snow_shadow")
	parts = [L.box("core", (2.0, 0.44, 0.68), (0, 0, 0), shadow, bevel=0.0)]
	h = 0.7 / 3
	for c in range(3):
		edges = [-1.0, -0.5, 0.0, 0.5, 1.0] if c % 2 == 0 else [-1.0, -0.75, -0.25, 0.25, 0.75, 1.0]
		for i in range(len(edges) - 1):
			x0, x1 = edges[i], edges[i + 1]
			parts.append(L.box("blk%d_%d" % (c, i), (x1 - x0 - 0.018, 0.5, h - 0.018), ((x0 + x1) / 2, 0, c * h + 0.009),
				snow if rng.random() < 0.65 else snow_b, bevel=0.04, segments=3))
	for i in range(3):
		x = (i - 1) * (2.0 / 3)
		parts.append(L.box("merlon_core%d" % i, (0.3, 0.44, 0.2), (x, 0, 0.68), shadow, bevel=0.0))
		parts.append(L.box("merlon%d" % i, (0.38, 0.5, 0.26), (x, 0, 0.69), snow if i != 1 else snow_b, bevel=0.05,
			segments=3))
	L.join("snow_fort_wall", parts)


def fort_flag():
	"""Small flag on a stick 0.7 tall rising from the origin; brick pennant 0.3 x 0.2 flying towards +X
	with a mustard disc on both faces."""
	parts = [
		rod("stick", (0, 0, 0), (0, 0, 0.7), 0.012, L.mat("wood"), sides=8),
		L.sphere("knob", 0.02, (0, 0, 0.7), L.mat("wood_dark"), segs=10, rings=6),
		L.prism("pennant", [(0.008, 0.68), (0.008, 0.48), (0.31, 0.58)], 0.012, 0.0, L.mat("pennant", "brick"), bevel=0.004),
	]
	for s in (-1, 1):
		parts.append(L.cyl("disc%d" % s, 0.05, 0.006, (0.095, s * 0.004 + 0.003, 0.58), L.mat("emblem", "mustard"), verts=18,
			bevel=0.002, rot=(90, 0, 0)))
	L.join("fort_flag", parts)


def snowball_pile():
	"""Pyramid of ten snowballs (radius 0.09), about 0.54 across. Origin at the centre on the ground."""
	snow = L.mat("snow")
	snow_b = L.mat("snow_b", "#E7EEF7")
	r = 0.09
	d = 2 * r
	hgt = d * math.sqrt(2.0 / 3.0)
	tri = d * math.sqrt(3) / 2
	parts = []
	k = 0
	for layer, n in enumerate((3, 2, 1)):
		z = r * 0.97 + layer * hgt
		y_base = -(n - 1) * tri / 3.0
		for row in range(n):
			for col in range(n - row):
				x = (col - (n - row - 1) / 2) * d
				y = y_base + row * tri
				parts.append(L.sphere("ball%d" % k, r, (x, -y, z), snow if k % 3 else snow_b, scale=(1, 1, 0.97), segs=16,
					rings=10))
				k += 1
	clamp_ground(parts)
	L.join("snowball_pile", parts)


# ---------------------------------------------------------------- snow bear

NECK_Y = 1.25


def snow_bear_body():
	"""Seated snow bear without its head, facing -Y: about 1.1 wide, hind paws sticking forwards. The neck
	is a flat pad of radius 0.3 centred on x = y = 0 with its top exactly at z = 1.25."""
	snow = L.mat("snow")
	shadow = L.mat("snow_shadow")
	pebble = L.mat("pebble", "stone")
	bc, br = (0.0, 0.0, 0.5), (0.48, 0.44, 0.56)
	parts = [
		ell("belly", bc, br, snow, segs=28, rings=16),
		ell("chest", (0, 0, 0.97), (0.41, 0.37, 0.3), snow, segs=24, rings=12),
		L.cyl("neck", 0.3, 0.09, (0, 0, NECK_Y - 0.09), snow, verts=28, bevel=0.03, segments=3),
		L.sphere("tail", 0.11, (0, 0.4, 0.2), snow, segs=14, rings=8),
	]
	for sx in (-1, 1):
		parts.append(ell("thigh%d" % sx, (sx * 0.36, -0.2, 0.2), (0.19, 0.3, 0.2), snow, segs=18, rings=10))
		parts.append(ell("paw%d" % sx, (sx * 0.38, -0.53, 0.18), (0.13, 0.1, 0.17), snow, segs=16, rings=10))
		parts.append(ell("pad%d" % sx, (sx * 0.38, -0.625, 0.15), (0.06, 0.012, 0.065), shadow, segs=12, rings=6))
		for t in (-1, 0, 1):
			parts.append(ell("toe%d%d" % (sx, t), (sx * 0.38 + t * 0.055, -0.615, 0.27 - abs(t) * 0.02), (0.022, 0.01, 0.022),
				shadow, segs=8, rings=6))
		sh, hand = (sx * 0.37, -0.06, 0.95), (sx * 0.25, -0.38, 0.6)
		parts.append(L.tube_path("arm%d" % sx, M.smooth_path([sh, (sx * 0.43, -0.27, 0.78), hand], 4), 0.11, snow, sides=12))
		parts.append(L.sphere("shoulder%d" % sx, 0.13, sh, snow, segs=14, rings=8))
		parts.append(L.sphere("hand%d" % sx, 0.12, hand, snow, segs=14, rings=8))

	def on_belly(theta, phi):
		t, p = math.radians(theta), math.radians(phi)
		return (bc[0] + br[0] * math.cos(p) * math.sin(t), bc[1] - br[1] * math.cos(p) * math.cos(t),
			bc[2] + br[2] * math.sin(p))

	for i, phi in enumerate((32, 12, -8)):
		x, y, z = on_belly(0, phi)
		parts.append(ell("button%d" % i, (x, y, z), (0.04, 0.025, 0.036), pebble, rot=(-phi, 0, 0), segs=10, rings=6))
	# Trowel marks: shallow snow-shadow strokes on the flanks and chest.
	for i, (theta, phi, rz) in enumerate(((52, 18, 20), (60, -2, 12), (-55, 10, -18), (-48, -12, -10), (128, 14, 12),
			(-130, 4, -14), (180, 20, 0))):
		x, y, z = on_belly(theta, phi)
		parts.append(ell("mark%d" % i, (x, y, z), (0.085, 0.012, 0.014), shadow, rot=(0, rz, theta), segs=10, rings=4))
	clamp_ground(parts)
	for o in parts:
		for v in o.data.vertices:
			v.co.z = min(v.co.z, NECK_Y)
	L.join("snow_bear_body", parts)


def snow_bear_head():
	"""The snow bear's head: about 0.32 radius, round ears, short snout towards -Y, coal eyes and nose.
	Origin at the centre bottom (z = 0 rests on the neck pad)."""
	snow = L.mat("snow")
	shadow = L.mat("snow_shadow")
	coal = L.mat("coal", "ink")
	hc, hr = (0, 0, 0.29), (0.33, 0.32, 0.31)
	parts = [
		ell("head", hc, hr, snow, segs=28, rings=16),
		ell("snout", (0, -0.27, 0.22), (0.15, 0.13, 0.115), snow, segs=18, rings=10),
		ell("nose", (0, -0.39, 0.26), (0.05, 0.035, 0.038), coal, segs=12, rings=8),
	]
	for sx in (-1, 1):
		parts.append(ell("ear%d" % sx, (sx * 0.23, 0.02, 0.51), (0.1, 0.07, 0.1), snow, segs=14, rings=8))
		parts.append(ell("ear_in%d" % sx, (sx * 0.23, -0.035, 0.51), (0.06, 0.03, 0.06), shadow, segs=10, rings=6))
		ex, ez = sx * 0.115, 0.385
		ey = -hr[1] * math.sqrt(max(0.0, 1 - (ex / hr[0]) ** 2 - ((ez - hc[2]) / hr[2]) ** 2))
		parts.append(L.sphere("eye%d" % sx, 0.032, (ex, ey + 0.008, ez), coal, segs=10, rings=6))
	clamp_ground(parts)
	L.join("snow_bear_head", parts)


# ---------------------------------------------------------------- bonfire

def bonfire():
	"""Ring of stones (outer radius 0.55) with a tipi of charred logs about 0.6 tall, ash and embers.
	No flames (see bonfire_flames). Origin at the centre on the ground."""
	rng = random.Random(17)
	stones = (L.mat("stone"), L.mat("stone_light"), L.mat("stone_b", "#9CA4B0"))
	char = L.mat("charred", "#3A3036")
	bark = L.mat("bark")
	end = L.mat("logend", "wood_light")
	ember = L.mat("ember", "orange", emission="orange", emission_strength=1.2)
	ember_l = L.mat("ember_light", "lamp", emission="lamp", emission_strength=1.5)
	parts = [L.cyl("ash", 0.4, 0.03, (0, 0, 0), L.mat("ash", "#B4B7BE"), verts=24, bevel=0.012),
		ell("ashheap", (0, 0, 0.02), (0.24, 0.24, 0.05), L.mat("ash_dark", "#7C7F88"), segs=16, rings=6)]
	n = 10
	for i in range(n):
		a = TAU * i / n + rng.uniform(-0.05, 0.05)
		rt = rng.uniform(0.115, 0.14)
		parts.append(ell("stone%d" % i, (0.44 * math.cos(a), 0.44 * math.sin(a), 0.075), (0.105, rt, rng.uniform(0.085, 0.11)),
			stones[i % 3], rot=(0, 0, math.degrees(a)), segs=14, rings=8))
	for i in range(6):
		a = TAU * i / 6 + 0.3
		ca, sa = math.cos(a), math.sin(a)
		base = (0.3 * ca, 0.3 * sa, 0.03)
		tip = (-0.05 * ca + 0.03 * sa, -0.05 * sa - 0.03 * ca, 0.6 - 0.03 * (i % 2))
		parts.append(rod("log%d" % i, base, tip, 0.05, char if i % 2 else bark, sides=10, r2=0.042))
		parts.append(L.sphere("logend%d" % i, 0.036, tip, end if i % 3 == 0 else char, scale=(1, 1, 0.5), segs=8, rings=6))
	for i in range(9):
		a = rng.uniform(0, TAU)
		rr = rng.uniform(0.05, 0.3)
		r = rng.uniform(0.03, 0.05)
		parts.append(ell("ember%d" % i, (rr * math.cos(a), rr * math.sin(a), 0.05), (r, r * 0.8, r * 0.6),
			(ember, ember_l, char)[i % 3], rot=(0, 0, rng.uniform(0, 180)), segs=8, rings=6))
	clamp_ground(parts)
	L.join("bonfire", parts)


def _flame(name, r, h, loc, material, lean=(0.0, 0.0)):
	prof = [(0, 0), (0.55 * r, 0.06 * h), (0.92 * r, 0.2 * h), (r, 0.32 * h), (0.85 * r, 0.5 * h), (0.5 * r, 0.72 * h),
		(0.2 * r, 0.9 * h), (0, h)]
	ob = lathe(name, prof, material, segs=14)
	for v in ob.data.vertices:
		k = (v.co.z / h) ** 2
		v.co.x += lean[0] * k
		v.co.y += lean[1] * k
	ob.data.update()
	ob.location = loc
	return ob


def bonfire_flames():
	"""Flames for the bonfire, same origin, rising to about 1.0. Emissive, drawn without outlines."""
	orange = L.mat("flame_orange_noline", "orange", emission="orange", emission_strength=2.0)
	mustard = L.mat("flame_mustard_noline", "mustard", emission="mustard", emission_strength=2.5)
	glow = L.mat("flame_glow_noline", "lamp", emission="lamp", emission_strength=3.0)
	parts = [
		_flame("main", 0.2, 0.92, (0, 0.03, 0.08), orange, lean=(0.05, 0.0)),
		_flame("left", 0.13, 0.62, (-0.17, -0.02, 0.08), orange, lean=(-0.07, 0.0)),
		_flame("right", 0.12, 0.52, (0.18, -0.03, 0.08), orange, lean=(0.08, -0.02)),
		_flame("rear", 0.12, 0.56, (0.03, 0.19, 0.08), orange, lean=(0.0, 0.07)),
		_flame("mid", 0.13, 0.6, (0.0, -0.11, 0.1), mustard, lean=(0.03, -0.03)),
		_flame("midl", 0.08, 0.36, (-0.13, -0.14, 0.1), mustard, lean=(-0.04, -0.03)),
		_flame("midr", 0.07, 0.3, (0.15, 0.13, 0.1), mustard, lean=(0.04, 0.03)),
		_flame("core", 0.075, 0.34, (0.01, -0.19, 0.1), glow, lean=(0.0, -0.02)),
	]
	L.join("bonfire_flames", parts)


# ---------------------------------------------------------------- hilltop furniture

def log_seat():
	"""Sawn log lying along X as a seat: 1.2 long, 0.4 diameter, flattened underneath with two chocks so it
	cannot roll, snow on top. Origin at the centre on the ground."""
	bark = L.mat("bark")
	end = L.mat("logend", "wood_light")
	ring = L.mat("logring", "wood")
	snow = L.mat("snow")
	r, zc = 0.2, 0.19
	parts = [L.cyl("bark", r, 1.18, (-0.59, 0, zc), bark, verts=18, bevel=0.03, segments=3, rot=(0, 90, 0))]
	for sx in (-1, 1):
		parts.append(L.cyl("end%d" % sx, 0.165, 0.012, (sx * 0.594 - 0.006, 0, zc), end, verts=18, bevel=0.004, rot=(0, 90, 0)))
		parts.append(L.torus("ring%d" % sx, 0.1, 0.006, (sx * 0.6, 0, zc), ring, rot=(0, 90, 0), major_segs=18, minor_segs=4))
		parts.append(L.sphere("pith%d" % sx, 0.022, (sx * 0.598, 0, zc), ring, scale=(0.2, 1, 1), segs=8, rings=6))
		for sy in (-1, 1):
			parts.append(yz_prism("chock%d%d" % (sx, sy), [(sy * 0.1, 0.0), (sy * 0.24, 0.0), (sy * 0.2, 0.085)], 0.12,
				sx * 0.38, L.mat("wood_dark"), bevel=0.012))
	parts.append(L.cyl("stub", 0.04, 0.1, (0.3, 0.14, 0.27), bark, r2=0.032, verts=10, bevel=0.008, rot=(-60, 0, 0)))
	for i, (x, sx_, sy_) in enumerate(((-0.2, 0.36, 0.11), (0.3, 0.24, 0.1), (-0.02, 0.5, 0.08))):
		parts.append(ell("snow%d" % i, (x, 0, zc + r - 0.012), (sx_, sy_, 0.035), snow, segs=16, rings=8))
	clamp_ground(parts)
	L.join("log_seat", parts)


def lost_property_box():
	"""Open-topped crate, outer 0.7 (x) x 0.5 (y) x 0.45, walls and base 0.04 thick, hollow. A signboard on
	two posts at the back (+Y) rises to 0.95 and reads LOST on its front. Origin at the centre of the base."""
	wood = L.mat("wood")
	light = L.mat("wood_light")
	dark = L.mat("wood_dark")
	parts = [L.box("base", (0.7, 0.5, 0.04), (0, 0, 0), dark, bevel=0.01)]
	h = 0.45 / 3
	for i in range(3):
		m = (wood, light, wood)[i]
		m2 = (light, wood, light)[i]
		for s in (-1, 1):
			parts.append(L.box("fb%d_%d" % (s, i), (0.7, 0.04, h), (0, s * 0.23, i * h), m, bevel=0.012, segments=2))
			parts.append(L.box("side%d_%d" % (s, i), (0.04, 0.44, h), (s * 0.33, 0, i * h), m2, bevel=0.012, segments=2))
	for sx in (-1, 1):
		for sy in (-1, 1):
			parts.append(L.box("cleat%d%d" % (sx, sy), (0.035, 0.035, 0.4), (sx * 0.293, sy * 0.193, 0.04), dark, bevel=0.008))
		parts.append(L.box("post%d" % sx, (0.045, 0.04, 0.93), (sx * 0.26, 0.27, 0), dark, bevel=0.012))
	parts.append(L.box("board", (0.64, 0.03, 0.24), (0, 0.245, 0.71), L.mat("sign_board", "teal"), bevel=0.012))
	parts.append(L.text("lost_txt", "LOST", 0.15, (0, 0.224, 0.83), mat_noline("letters", "cream"), depth=0.005))
	parts.append(ell("boardsnow", (0, 0.25, 0.95), (0.28, 0.03, 0.02), L.mat("snow"), segs=12, rings=6))
	L.join("lost_property_box", parts)


def trowel():
	"""Hand trowel 0.28 long lying flat along X, blade tip at +X, handle at -X. Origin at the centre on
	the ground."""
	metal = L.mat("metal_light")
	blade = L.prism("blade", [(0.14, 0.0), (0.105, 0.024), (0.06, 0.036), (0.025, 0.034), (0.012, 0.018), (0.012, -0.018),
		(0.025, -0.034), (0.06, -0.036), (0.105, -0.024)], 0.005, 0.0, metal, bevel=0.002)
	xform([blade], Matrix.Translation((0, 0, 0.0035)) @ Matrix.Rotation(math.radians(90), 4, "X"))
	handle = lathe("handle", [(0, 0), (0.008, 0.0), (0.0125, 0.006), (0.012, 0.03), (0.0145, 0.06), (0.016, 0.085),
		(0.013, 0.102), (0.006, 0.11), (0, 0.11)], L.mat("wood"), segs=14)
	ferrule = L.cyl("ferrule", 0.0135, 0.02, (0, 0, -0.001), L.mat("brass"), verts=14, bevel=0.003)
	xform([handle, ferrule], Matrix.Translation((-0.03, 0, 0.017)) @ Matrix.Rotation(math.radians(-90), 4, "Y"))
	neck = L.tube_path("neck", M.smooth_path([(0.03, 0, 0.006), (0.005, 0, 0.007), (-0.012, 0, 0.015), (-0.032, 0, 0.017)], 4),
		0.0055, metal, sides=8)
	rib = ell("rib", (0.06, 0, 0.006), (0.05, 0.006, 0.003), metal, segs=10, rings=4)
	L.join("trowel", [blade, handle, ferrule, neck, rib])


def cairn():
	"""Summit cairn of stacked rounded stones, about 1.0 wide and 0.9 tall with a snow cap. Origin at the
	centre on the ground."""
	rng = random.Random(23)
	stones = (L.mat("stone"), L.mat("stone_light"), L.mat("stone_b", "#9CA4B0"))
	snow = L.mat("snow")
	parts = [ell("core", (0, 0, 0.3), (0.25, 0.25, 0.36), stones[0], segs=14, rings=8)]
	layers = ((6, 0.33, 0.12, (0.165, 0.2, 0.13)), (5, 0.24, 0.34, (0.16, 0.19, 0.12)), (3, 0.14, 0.54, (0.16, 0.2, 0.11)),
		(1, 0.0, 0.71, (0.18, 0.16, 0.1)))
	k = 0
	for li, (n, rad, z, radii) in enumerate(layers):
		for i in range(n):
			a = TAU * i / n + li * 0.55 + rng.uniform(-0.08, 0.08)
			rr = (radii[0] * rng.uniform(0.92, 1.0), radii[1] * rng.uniform(0.85, 1.05), radii[2] * rng.uniform(0.9, 1.1))
			ob = ell("stone%d" % k, (rad * math.cos(a), rad * math.sin(a), z + rng.uniform(-0.01, 0.01)), rr,
				stones[(k + li) % 3], rot=(rng.uniform(-8, 8), rng.uniform(-8, 8), math.degrees(a)), segs=14, rings=8)
			parts.append(ob)
			if li < 2 and i % 2 == 0:
				parts.append(ell("dust%d" % k, ((rad + 0.06) * math.cos(a), (rad + 0.06) * math.sin(a), z + rr[2] * 0.8),
					(0.09, 0.11, 0.035), snow, rot=(0, 0, math.degrees(a)), segs=14, rings=8))
			k += 1
	parts.append(M.cut_sphere("cap", 0.19, (0, 0, 0.76), snow, scale=(1.0, 0.9, 0.73), z_cut=-0.03, keep_above=True,
		segs=18, rings=10))
	clamp_ground(parts)
	L.join("cairn", parts)


def run_banner():
	"""Start arch of the sledge run: two posts 2.6 tall, 0.14 square, centred at x = -1.27 and +1.27 (inner
	faces 2.4 apart), with a brick banner from z 2.0 to 2.5 reading START on both faces. Origin on the
	ground midway between the posts."""
	wood = L.mat("wood")
	dark = L.mat("wood_dark")
	snow = L.mat("snow")
	cloth = L.mat("banner", "brick")
	hem = L.mat("banner_hem", "cream")
	letters = mat_noline("letters", "cream")
	rope = L.mat("rope")
	parts = []
	for sx in (-1, 1):
		x = sx * 1.27
		parts.append(L.box("post%d" % sx, (0.14, 0.14, 2.6), (x, 0, 0), wood, bevel=0.03))
		parts.append(L.box("foot%d" % sx, (0.2, 0.2, 0.16), (x, 0, 0), dark, bevel=0.03))
		parts.append(L.box("collar%d" % sx, (0.17, 0.17, 0.07), (x, 0, 2.47), dark, bevel=0.02))
		parts.append(ell("cap%d" % sx, (x, 0, 2.6), (0.1, 0.1, 0.075), snow, segs=14, rings=8))
		for z in (2.44, 2.06):
			parts.append(rod("tie%d_%d" % (sx, int(z * 100)), (sx * 1.14, 0, z), (sx * 1.21, 0, z + (0.03 if z > 2.2 else -0.03)),
				0.01, rope, sides=6))
			parts.append(L.torus("eye%d_%d" % (sx, int(z * 100)), 0.022, 0.006, (sx * 1.13, 0, z), L.mat("brass"),
				rot=(90, 0, 0), major_segs=12, minor_segs=5))
	parts.append(L.box("cloth", (2.32, 0.016, 0.5), (0, 0, 2.0), cloth, bevel=0.006, segments=2))
	for z in (2.025, 2.455):
		parts.append(L.box("hem%d" % int(z * 100), (2.26, 0.022, 0.02), (0, 0, z), hem, bevel=0.004, segments=1))
	parts.append(L.text("start_f", "START", 0.34, (0, -0.012, 2.25), letters, depth=0.005))
	parts.append(L.text("start_b", "START", 0.34, (0, 0.012, 2.25), letters, depth=0.005, rot=(90, 0, 180)))
	L.join("run_banner", parts)


def slalom_flag():
	"""Thin slalom pole 1.2 tall with a small triangular brick flag at the top flying towards +X. Origin at
	the foot of the pole."""
	parts = [
		rod("pole", (0, 0, 0), (0, 0, 1.2), 0.013, L.mat("pole", "teal"), sides=8),
		L.sphere("knob", 0.022, (0, 0, 1.2), L.mat("pole_knob", "mustard"), segs=10, rings=6),
		L.prism("flag", [(0.01, 1.18), (0.01, 0.96), (0.27, 1.07)], 0.012, 0.0, L.mat("flag", "brick"), bevel=0.004),
	]
	for i, z in enumerate((0.25, 0.5)):
		parts.append(L.cyl("band%d" % i, 0.0145, 0.06, (0, 0, z), L.mat("pole_band", "cream"), verts=8, bevel=0.0))
	L.join("slalom_flag", parts)


def bucket_snow():
	"""The fishing bucket heaped with snow; same origin, size and Grip point as `bucket`."""
	I.bucket()
	snow = L.mat("snow")
	parts = [o for o in bpy.context.scene.objects if o.type == "MESH"]
	parts.append(M.cut_sphere("mound", 0.166, (0, 0, 0.292), snow, scale=(1, 1, 0.62), z_cut=-0.02, keep_above=True,
		segs=24, rings=12))
	parts.append(ell("lump0", (0.05, -0.04, 0.365), (0.08, 0.07, 0.035), snow, segs=16, rings=8))
	parts.append(ell("lump1", (-0.06, 0.05, 0.35), (0.07, 0.08, 0.035), snow, segs=16, rings=8))
	L.join("bucket_snow", parts)
	grip = bpy.data.objects.new("Grip", None)
	grip.location = I.GRIPS["bucket"]
	bpy.context.scene.collection.objects.link(grip)


# ---------------------------------------------------------------- driver

BUILDERS = {
	"hire_shed": hire_shed,
	"shed_door": shed_door,
	"toboggan": toboggan,
	"sledge_rack": sledge_rack,
	"snow_fort_wall": snow_fort_wall,
	"fort_flag": fort_flag,
	"snowball_pile": snowball_pile,
	"snow_bear_body": snow_bear_body,
	"snow_bear_head": snow_bear_head,
	"bonfire": bonfire,
	"bonfire_flames": bonfire_flames,
	"log_seat": log_seat,
	"lost_property_box": lost_property_box,
	"trowel": trowel,
	"cairn": cairn,
	"run_banner": run_banner,
	"slalom_flag": slalom_flag,
	"bucket_snow": bucket_snow,
}


def render_preview(name, lo, hi, out_dir):
	"""Workbench renders of the current scene from the front-right and the back-left."""
	scene = bpy.context.scene
	scene.render.engine = "BLENDER_WORKBENCH"
	scene.render.resolution_x = 900
	scene.render.resolution_y = 700
	scene.render.film_transparent = False
	scene.display.shading.light = "STUDIO"
	scene.display.shading.color_type = "MATERIAL"
	scene.display.shading.show_object_outline = True
	scene.display.shading.show_cavity = True
	scene.display.shading.show_backface_culling = True
	world = bpy.data.worlds.new("preview")
	world.color = (0.25, 0.42, 0.55)
	scene.world = world
	scene.view_settings.view_transform = "Standard"
	cam_data = bpy.data.cameras.new("preview_cam")
	cam_data.lens = 50
	cam = bpy.data.objects.new("preview_cam", cam_data)
	scene.collection.objects.link(cam)
	scene.camera = cam
	centre = (lo + hi) / 2
	radius = max((hi - lo).length / 2, 0.05)
	cam_data.clip_start = radius * 0.05
	cam_data.clip_end = radius * 20
	dist = radius / math.tan(cam_data.angle_y / 2) * 1.15
	for suffix, d in (("", Vector((0.55, -1.0, 0.5))), ("_back", Vector((-0.55, 1.0, 0.5)))):
		d = d.normalized()
		cam.location = centre + d * dist
		cam.rotation_euler = (-d).to_track_quat("-Z", "Y").to_euler()
		scene.render.filepath = os.path.join(out_dir, name + suffix + ".png")
		bpy.ops.render.render(write_still=True)


def build_one(name, fn, preview_dir=None):
	rel = "assets/props/%s.glb" % name
	L.reset()
	random.seed(zlib.crc32(rel.encode()))
	try:
		fn()
		objs = [o for o in bpy.context.scene.objects if o.type == "MESH"]
		lo = Vector((1e9,) * 3)
		hi = Vector((-1e9,) * 3)
		tris = 0
		for o in objs:
			tris += sum(len(p.vertices) - 2 for p in o.data.polygons)
			for v in o.data.vertices:
				p = o.matrix_world @ v.co
				lo = Vector(map(min, lo, p))
				hi = Vector(map(max, hi, p))
		# Godot axes: x = width, y = height (Blender z), z = depth (Blender -y).
		print("DIMS %s: x %.3f..%.3f  y(up) %.3f..%.3f  z(depth) %.3f..%.3f  size %.2f x %.2f x %.2f  tris %d" % (
			name, lo.x, hi.x, lo.z, hi.z, -hi.y, -lo.y, hi.x - lo.x, hi.z - lo.z, hi.y - lo.y, tris))
		L.export(rel)
		if preview_dir:
			render_preview(name, lo, hi, preview_dir)
	except Exception as exc:
		import traceback
		traceback.print_exc()
		print("FAILED", rel, exc)


if __name__ == "__main__":
	args = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
	preview = None
	if "--preview" in args:
		i = args.index("--preview")
		preview = args[i + 1]
		os.makedirs(preview, exist_ok=True)
		args = args[:i] + args[i + 2:]
	for name, fn in BUILDERS.items():
		if not args or name in args:
			build_one(name, fn, preview)
