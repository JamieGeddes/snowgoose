"""Level 2 (Winter Market) props: assets/props/*.glb.

Run: /Applications/Blender.app/Contents/MacOS/Blender -b -P tools/blender/props_market.py [-- name ...]
Fronts face Blender -Y (Godot +Z); origins are on the ground unless a builder says otherwise.
No colliders: the level scenes provide their own shapes. Carried items have their origin at a
natural grip point (usually the centre or the base centre).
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

TAU = math.tau


# ---------------------------------------------------------------- helpers

def rod(name, a, b, r, material, sides=8, r2=None):
	"""Capped tube between two points; r2 tapers the far end."""
	return L.tube_path(name, [a, b], r, material, sides=sides, radii=[r, r2] if r2 is not None else None)


def smooth_path(points, per=6):
	"""Catmull-Rom subdivision of a polyline for smooth tubes."""
	p = [Vector(q) for q in points]
	ext = [p[0] * 2 - p[1]] + p + [p[-1] * 2 - p[-2]]
	out = []
	for i in range(1, len(ext) - 2):
		a, b, c, d = ext[i - 1], ext[i], ext[i + 1], ext[i + 2]
		for k in range(per):
			t = k / per
			out.append(0.5 * ((2 * b) + (-a + c) * t + (2 * a - 5 * b + 4 * c - d) * t * t + (-a + 3 * b - 3 * c + d) * t ** 3))
	out.append(p[-1])
	return [tuple(v) for v in out]


def lathe(name, profile, material, segs=28, closed=False, bevel=0.0):
	"""Surface of revolution about Z. `profile` is [(radius, z), ...]; go up the outside so normals
	face outwards. A radius of 0 makes a pole (a flat cap)."""
	bm = bmesh.new()
	rings = []
	for r, z in profile:
		if r < 1e-6:
			rings.append([bm.verts.new((0, 0, z))])
		else:
			rings.append([bm.verts.new((r * math.cos(TAU * k / segs), r * math.sin(TAU * k / segs), z))
				for k in range(segs)])
	n = len(rings)
	pairs = [(i, i + 1) for i in range(n - 1)] + ([(n - 1, 0)] if closed else [])
	for i, j in pairs:
		a, b = rings[i], rings[j]
		for k in range(segs):
			k2 = (k + 1) % segs
			quad = [a[k if len(a) > 1 else 0], a[k2 if len(a) > 1 else 0],
				b[k2 if len(b) > 1 else 0], b[k if len(b) > 1 else 0]]
			uniq = []
			for v in quad:
				if v not in uniq:
					uniq.append(v)
			if len(uniq) >= 3:
				bm.faces.new(uniq)
	ob = L._obj_from_bm(name, bm, material)
	if bevel:
		L._bevel(ob, bevel, 2, angle=35)
	return ob


def annulus(name, r_in, r_out, h, loc, material, segs=48, bevel=0.02):
	"""Flat ring standing on `loc` (a basin wall, a plate with a hole)."""
	ob = lathe(name, [(r_in, 0), (r_out, 0), (r_out, h), (r_in, h)], material, segs=segs, closed=True, bevel=bevel)
	ob.location = loc
	return ob


def xform(objs, m):
	"""Bake each object and apply matrix `m` to its vertices."""
	for o in objs:
		L.apply_all(o)
		o.data.transform(m)
		o.data.update()
	return objs


def rot_about(pivot, axis, deg):
	p = Vector(pivot)
	return Matrix.Translation(p) @ Matrix.Rotation(math.radians(deg), 4, axis) @ Matrix.Translation(-p)


def lift_to_ground(objs):
	for o in objs:
		L.apply_all(o)
	lo = min(v.co.z for o in objs for v in o.data.vertices)
	xform(objs, Matrix.Translation((0, 0, -lo)))


def cut_sphere(name, r, loc, material, scale=(1, 1, 1), z_cut=0.0, keep_above=True, segs=24, rings=14):
	"""Sphere with everything on one side of z = z_cut (local, before scale) removed."""
	bm = bmesh.new()
	bmesh.ops.create_uvsphere(bm, u_segments=segs, v_segments=rings, radius=r)
	geom = bm.verts[:] + bm.edges[:] + bm.faces[:]
	bmesh.ops.bisect_plane(bm, geom=geom, plane_co=(0, 0, z_cut), plane_no=(0, 0, 1),
		clear_outer=not keep_above, clear_inner=keep_above)
	for v in bm.verts:
		v.co = Vector((v.co.x * scale[0], v.co.y * scale[1], v.co.z * scale[2]))
	ob = L._obj_from_bm(name, bm, material)
	ob.location = loc
	return ob


def ell(name, loc, radii, material, rot=(0, 0, 0), segs=16, rings=10):
	"""Ellipsoid with the given semi-axes."""
	return L.sphere(name, 1.0, loc, material, scale=radii, segs=segs, rings=rings, rot=rot)


def mat_noline(name, colour):
	return L.mat(name + "_noline", colour)


# ---------------------------------------------------------------- stalls

AWNING_SLOPE = math.degrees(math.atan2(0.33, 1.65))


def _awning_z(y):
	"""Underside height of the awning at depth y."""
	return 2.24 + (y + 0.95) * 0.2


def stall(colour):
	"""Market stall, 2.6 m wide (x) by 1.4 m deep (y), customer side at -Y. Counter top 0.85 m,
	open at the back, awning front edge about 2.2 m. Origin at the centre of the footprint."""
	wood = L.mat("wood")
	dark = L.mat("wood_dark")
	light = L.mat("wood_light")
	awn = L.mat("awning_" + colour, colour)
	stripe = L.mat("awning_stripe", "white")
	snow = L.mat("snow")
	parts = []
	px, py = 1.25, 0.65
	for sx in (-1, 1):
		parts.append(L.box("fpost%d" % sx, (0.1, 0.1, 2.26), (sx * px, -py, 0), dark, bevel=0.025))
		parts.append(L.box("bpost%d" % sx, (0.1, 0.1, 2.5), (sx * px, py, 0), dark, bevel=0.025))
		parts.append(L.box("sleeper%d" % sx, (0.12, 1.5, 0.07), (sx * px, 0, 0), dark, bevel=0.02))
		parts.append(L.box("siderail%d" % sx, (0.07, 1.3, 0.07), (sx * px, 0, 1.2), wood, bevel=0.02))
		parts.append(rod("rafter%d" % sx, (sx * px, -py, 2.2), (sx * px, py, 2.47), 0.04, dark))
		parts.append(rod("sbrace%d" % sx, (sx * px, py, 1.9), (sx * px, py - 0.45, 2.2), 0.03, dark))
	parts.append(L.box("frail", (2.6, 0.1, 0.1), (0, -py, 2.12), dark, bevel=0.025))
	parts.append(L.box("brail", (2.6, 0.1, 0.1), (0, py, 2.36), dark, bevel=0.025))
	# Counter: front boards, top, side panels, low shelf. Open at the back.
	for i in range(3):
		parts.append(L.box("front%d" % i, (2.46, 0.05, 0.255), (0, -0.62, 0.03 + i * 0.27),
			(wood, light, wood)[i], bevel=0.02))
	parts.append(L.box("top", (2.7, 0.62, 0.06), (0, -0.44, 0.79), light, bevel=0.025))
	parts.append(L.box("toplip", (2.7, 0.05, 0.05), (0, -0.755, 0.84), wood, bevel=0.015))
	for sx in (-1, 1):
		parts.append(L.box("cside%d" % sx, (0.05, 0.5, 0.78), (sx * 1.2, -0.4, 0.03), wood, bevel=0.02))
	parts.append(L.box("shelf", (2.35, 0.4, 0.04), (0, -0.4, 0.25), dark, bevel=0.015))
	# Awning: stripes along the slope plus a scalloped flap at the front edge.
	n, width = 14, 2.8
	w = width / n
	length = math.hypot(0.33, 1.65)
	for i in range(n):
		m = awn if i % 2 == 0 else stripe
		x = -width / 2 + w * (i + 0.5)
		parts.append(L.box("awn%d" % i, (w + 0.002, length, 0.05), (x, -0.125, 2.405 - 0.02), m, bevel=0.012,
			rot=(AWNING_SLOPE, 0, 0)))
		flap = L.cyl("flap%d" % i, w / 2, 0.04, (x, -0.945, 2.255), m, verts=20, bevel=0.01, rot=(90, 0, 0))
		for v in flap.data.vertices:
			v.co.y = min(v.co.y, 0.0)
			v.co.y *= 0.62
		flap.data.update()
		parts.append(flap)
	# Snow cap on the upper part of the awning, with a drift or two spilling forwards.
	parts.append(L.box("snowcap", (2.5, 0.8, 0.08), (0, 0.2, _awning_z(0.2) + 0.045), snow, bevel=0.035,
		rot=(AWNING_SLOPE, 0, 0)))
	for i, (x, y, s) in enumerate(((-0.9, -0.38, 0.18), (0.25, -0.3, 0.14), (0.95, -0.35, 0.17))):
		parts.append(ell("drift%d" % i, (x, y, _awning_z(y) + 0.06), (s * 1.3, s * 0.9, 0.05), snow,
			rot=(AWNING_SLOPE, 0, 0)))
	L.join("stall_" + colour, parts)


def stall_bakery():
	stall("brick")


def stall_greengrocer():
	stall("pine")


def stall_knitwear():
	stall("plum")


# ---------------------------------------------------------------- furniture and structures

def handcart():
	"""Two-wheeled handcart, long axis along Y, handles toward -Y. Bed at 0.7 m. Origin on the
	ground between the wheels."""
	wood = L.mat("wood")
	dark = L.mat("wood_dark")
	light = L.mat("wood_light")
	metal = L.mat("metal")
	parts = [L.box("bed", (0.8, 1.3, 0.06), (0, 0.05, 0.67), light, bevel=0.02)]
	for sx in (-1, 1):
		parts.append(L.box("side%d" % sx, (0.045, 1.3, 0.17), (sx * 0.4, 0.05, 0.73), wood, bevel=0.02))
		parts.append(L.box("beam%d" % sx, (0.07, 1.3, 0.07), (sx * 0.3, 0.05, 0.6), dark, bevel=0.02))
		parts.append(rod("handle%d" % sx, (sx * 0.3, -0.5, 0.64), (sx * 0.3, -1.55, 0.98), 0.028, dark))
		parts.append(L.sphere("grip%d" % sx, 0.036, (sx * 0.3, -1.55, 0.98), wood, segs=12, rings=8))
		parts.append(rod("leg%d" % sx, (sx * 0.3, 0.62, 0.62), (sx * 0.3, 0.9, 0.02), 0.03, dark))
		parts.append(L.box("foot%d" % sx, (0.1, 0.16, 0.03), (sx * 0.3, 0.9, 0), metal, bevel=0.01))
		# Wheel in the YZ plane.
		cx, cy, cz = sx * 0.52, 0.15, 0.345
		parts.append(L.torus("rim%d" % sx, 0.31, 0.035, (cx, cy, cz), dark, rot=(0, 90, 0), major_segs=32, minor_segs=10))
		parts.append(L.torus("tyre%d" % sx, 0.343, 0.008, (cx, cy, cz), metal, rot=(0, 90, 0), major_segs=32,
			minor_segs=6))
		parts.append(L.cyl("hub%d" % sx, 0.06, 0.1, (cx - 0.05, cy, cz), wood, verts=14, bevel=0.015, rot=(0, 90, 0)))
		for k in range(8):
			a = TAU * k / 8
			parts.append(rod("spoke%d_%d" % (sx, k), (cx, cy, cz),
				(cx, cy + 0.3 * math.cos(a), cz + 0.3 * math.sin(a)), 0.016, wood, sides=6))
	parts.append(rod("axle", (-0.58, 0.15, 0.345), (0.58, 0.15, 0.345), 0.028, metal))
	parts.append(rod("handlebar", (-0.3, -1.55, 0.98), (0.3, -1.55, 0.98), 0.026, dark))
	parts.append(rod("legbar", (-0.3, 0.8, 0.3), (0.3, 0.8, 0.3), 0.022, dark))
	parts.append(L.box("tailboard", (0.8, 0.045, 0.17), (0, 0.7, 0.73), wood, bevel=0.02))
	parts.append(L.box("headboard", (0.8, 0.045, 0.17), (0, -0.6, 0.73), wood, bevel=0.02))
	L.join("handcart", parts)


def platform_scales():
	"""Platform scales, 0.7 x 0.7 m, platform top 0.108 m (a goose can step on). Dial centre at
	1.1 m on a column at the back (+Y); the dial faces -Y. Origin at the platform centre on the ground."""
	iron = L.mat("metal")
	plate = L.mat("metal_light")
	brass = L.mat("brass")
	face = L.mat("dial", "cream")
	ink = L.mat("ink")
	parts = [
		L.box("base", (0.7, 0.7, 0.06), (0, 0, 0), iron, bevel=0.02),
		L.box("plate", (0.62, 0.62, 0.04), (0, -0.01, 0.06), plate, bevel=0.015),
	]
	for i in range(5):
		parts.append(L.box("rib%d" % i, (0.5, 0.03, 0.008), (0, -0.2 + i * 0.1, 0.1), iron, bevel=0.003, segments=2))
	parts.append(L.box("column", (0.13, 0.11, 0.95), (0, 0.3, 0.05), iron, bevel=0.03))
	parts.append(L.box("colfoot", (0.24, 0.16, 0.08), (0, 0.3, 0.0), iron, bevel=0.02))
	parts.append(L.cyl("housing", 0.2, 0.11, (0, 0.35, 1.1), iron, verts=32, bevel=0.02, rot=(90, 0, 0)))
	parts.append(L.cyl("face", 0.165, 0.012, (0, 0.243, 1.1), face, verts=32, bevel=0.003, rot=(90, 0, 0)))
	parts.append(L.torus("bezel", 0.175, 0.014, (0, 0.24, 1.1), brass, rot=(90, 0, 0), major_segs=32, minor_segs=8))
	for k in range(12):
		a = TAU * k / 12
		x, z = math.sin(a) * 0.135, math.cos(a) * 0.135
		parts.append(L.box("tick%d" % k, (0.014, 0.008, 0.03 if k % 3 else 0.045), (x, 0.236, 1.1 + z), ink,
			bevel=0.003, segments=1, rot=(0, -math.degrees(a), 0)))
	parts.append(L.box("needle", (0.016, 0.01, 0.13), (0, 0.228, 1.1), L.mat("needle", "red"), bevel=0.004,
		rot=(0, -35, 0)))
	parts.append(L.sphere("pivot", 0.018, (0, 0.224, 1.1), brass, segs=10, rings=6))
	L.join("platform_scales", parts)


def chalkboard(blank=False):
	"""A-frame pavement board, 0.9 m tall, front panel facing -Y. The writing is raised chalk
	geometry; the blank variant is wiped with a smudge. Origin at the centre of the feet."""
	wood = L.mat("wood")
	dark = L.mat("wood_dark")
	slate = L.mat("slate", "ink")
	chalk = mat_noline("chalk", "white")
	smudge = mat_noline("smudge", "#6A7078")
	W, H = 0.62, 0.96
	front = [
		L.box("slate", (W - 0.1, 0.025, H - 0.22), (0, 0, 0.14), slate, bevel=0.008, segments=2),
		L.box("fl", (0.06, 0.05, H), (-W / 2 + 0.03, 0, 0), wood, bevel=0.015),
		L.box("fr", (0.06, 0.05, H), (W / 2 - 0.03, 0, 0), wood, bevel=0.015),
		L.box("ft", (W, 0.05, 0.08), (0, 0, H - 0.08), wood, bevel=0.015),
		L.box("fb", (W, 0.05, 0.12), (0, 0, 0.0), wood, bevel=0.015),
		L.box("tray", (W - 0.06, 0.07, 0.025), (0, -0.04, 0.115), dark, bevel=0.008),
	]
	zt = 0.14 + (H - 0.22)
	if not blank:
		front.append(L.text("t0", "PRICES", 0.07, (0, -0.018, zt - 0.09), chalk, depth=0.004))
		for i, line in enumerate(("TURNIP 3", "CABBAGE 5", "APPLES 2")):
			zz = zt - 0.22 - i * 0.14
			front.append(L.text("t%d" % (i + 1), line, 0.062, (0, -0.018, zz), chalk, depth=0.004))
			pts = [(-0.2 + 0.4 * k / 12, -0.018, zz - 0.05 + 0.008 * math.sin(k * 1.3)) for k in range(13)]
			front.append(L.tube_path("under%d" % i, pts, 0.004, chalk, sides=5))
	else:
		for i, (x, z, sx, sz, rz) in enumerate(((-0.1, zt - 0.2, 0.17, 0.05, 10), (0.08, zt - 0.38, 0.19, 0.045, -8),
				(-0.03, zt - 0.56, 0.15, 0.04, 20), (0.0, zt - 0.3, 0.24, 0.06, 0))):
			front.append(ell("smudge%d" % i, (x, -0.0135, z), (sx, 0.002, sz), smudge, rot=(0, rz, 0), segs=14, rings=6))
	back = [
		L.box("bpanel", (W - 0.06, 0.03, H - 0.1), (0, 0, 0.05), wood, bevel=0.01),
		L.box("bl", (0.06, 0.05, H), (-W / 2 + 0.03, 0, 0), dark, bevel=0.015),
		L.box("br", (0.06, 0.05, H), (W / 2 - 0.03, 0, 0), dark, bevel=0.015),
		L.box("bt", (W, 0.05, 0.08), (0, 0, H - 0.08), dark, bevel=0.015),
	]
	pivot = (0, 0, H)
	xform(front, rot_about(pivot, "X", -13))
	xform(back, rot_about(pivot, "X", 13))
	hinge = L.cyl("hinge", 0.025, W + 0.04, (-W / 2 - 0.02, 0, H - 0.02), L.mat("metal"), verts=10, bevel=0.005,
		rot=(0, 90, 0))
	parts = front + back + [hinge]
	lift_to_ground(parts)
	L.join("chalkboard_blank" if blank else "chalkboard", parts)


def chalkboard_blank():
	chalkboard(True)


def wicker_chair():
	"""Round wicker chair with a fan back at +Y and a mustard cushion; seat top 0.42 m.
	Origin at the centre of the seat on the ground."""
	reed = L.mat("reed")
	reed_d = L.mat("reed_dark")
	cush = L.mat("cushion", "mustard")
	parts = []
	for sx in (-1, 1):
		for sy in (-1, 1):
			parts.append(rod("leg%d%d" % (sx, sy), (sx * 0.22, sy * 0.22, 0), (sx * 0.19, sy * 0.19, 0.34), 0.03, reed_d,
				r2=0.026))
	parts.append(L.cyl("seat", 0.3, 0.06, (0, 0, 0.3), reed, verts=32, bevel=0.02))
	parts.append(L.torus("apron", 0.29, 0.03, (0, 0, 0.31), reed_d, major_segs=32, minor_segs=8))
	parts.append(L.torus("lowring", 0.24, 0.016, (0, 0, 0.14), reed_d, major_segs=28, minor_segs=6))
	parts.append(L.cyl("cushion", 0.26, 0.06, (0, -0.01, 0.36), cush, r2=0.255, verts=32, bevel=0.025))
	for sx in (-1, 1):
		parts.append(rod("stile%d" % sx, (sx * 0.2, 0.27, 0.34), (sx * 0.2, 0.28, 0.72), 0.03, reed_d))
	cy = 0.28
	parts.append(L.cyl("fan", 0.33, 0.04, (0, cy + 0.02, 0.92), reed, verts=36, bevel=0.012, rot=(90, 0, 0)))
	parts.append(L.torus("fanrim", 0.335, 0.03, (0, cy, 0.92), reed_d, rot=(90, 0, 0), major_segs=36, minor_segs=8))
	for i, r in enumerate((0.1, 0.19, 0.27)):
		parts.append(L.torus("weave%d" % i, r, 0.012, (0, cy - 0.022, 0.92), reed_d, rot=(90, 0, 0), major_segs=32,
			minor_segs=6))
	for i in range(6):
		a = TAU * i / 6 + 0.26
		parts.append(rod("spk%d" % i, (0, cy - 0.022, 0.92), (0.3 * math.cos(a), cy - 0.022, 0.92 + 0.3 * math.sin(a)),
			0.01, reed_d, sides=5))
	L.join("wicker_chair", parts)


def brazier():
	"""Iron fire basket on four legs, 0.8 m to the rim plate, glowing coals and chestnuts on the plate.
	Origin at the centre on the ground."""
	iron = L.mat("metal")
	iron_l = L.mat("metal_light")
	coal = L.mat("coals", "lamp", emission="lamp", emission_strength=1.5)
	coal_d = L.mat("coals_dark", "orange", emission="orange", emission_strength=0.8)
	nut = L.mat("chestnut", "cocoa")
	nut_t = L.mat("chestnut_tip", "wood_light")
	parts = []
	for sx in (-1, 1):
		for sy in (-1, 1):
			parts.append(rod("leg%d%d" % (sx, sy), (sx * 0.3, sy * 0.3, 0), (sx * 0.2, sy * 0.2, 0.56), 0.03, iron,
				sides=8, r2=0.026))
	parts.append(L.torus("footring", 0.255, 0.014, (0, 0, 0.2), iron, major_segs=28, minor_segs=6))
	parts.append(L.cyl("bowl_floor", 0.2, 0.04, (0, 0, 0.5), iron, verts=24, bevel=0.012))
	parts.append(L.torus("rim", 0.34, 0.025, (0, 0, 0.77), iron, major_segs=32, minor_segs=8))
	parts.append(L.torus("lowrim", 0.2, 0.02, (0, 0, 0.52), iron, major_segs=24, minor_segs=8))
	for i in range(10):
		a = TAU * i / 10
		parts.append(rod("bar%d" % i, (0.2 * math.cos(a), 0.2 * math.sin(a), 0.52),
			(0.34 * math.cos(a), 0.34 * math.sin(a), 0.77), 0.02, iron, sides=6))
	parts.append(annulus("plate", 0.3, 0.56, 0.025, (0, 0, 0.745), iron_l, segs=40, bevel=0.01))
	for i in range(4):
		a = TAU * i / 4 + 0.4
		parts.append(rod("bracket%d" % i, (0.2 * math.cos(a), 0.2 * math.sin(a), 0.56),
			(0.5 * math.cos(a), 0.5 * math.sin(a), 0.745), 0.014, iron, sides=6))
	# Glowing coals.
	char = L.mat("coals_char", "ink")
	parts.append(L.cyl("glow", 0.3, 0.12, (0, 0, 0.6), coal, verts=20, bevel=0.0))
	rng = random.Random(8)
	for i in range(14):
		a = rng.uniform(0, TAU)
		rr = rng.uniform(0.0, 0.24)
		r = rng.uniform(0.05, 0.085)
		m = (coal, coal_d, char)[i % 3]
		parts.append(ell("coal%d" % i, (rr * math.cos(a), rr * math.sin(a), 0.77 + rng.uniform(-0.01, 0.025)),
			(r, r * rng.uniform(0.7, 1.0), r * 0.7), m, rot=(rng.uniform(-20, 20), rng.uniform(-20, 20), rng.uniform(0, 90)),
			segs=10, rings=6))
	# Chestnuts on the rim plate.
	for i, a in enumerate((0.3, 0.9, 1.7, 3.0, 4.2, 5.4)):
		rr = 0.44
		x, y = rr * math.cos(a), rr * math.sin(a)
		parts.append(ell("nut%d" % i, (x, y, 0.785), (0.032, 0.028, 0.024), nut, rot=(0, 0, math.degrees(a) * 2),
			segs=12, rings=8))
		parts.append(ell("tip%d" % i, (x, y, 0.793), (0.02, 0.018, 0.012), nut_t, rot=(0, 0, math.degrees(a) * 2),
			segs=10, rings=6))
	L.join("brazier", parts)


def _heron(z0):
	"""Stone heron on one leg with a long S-curved neck and dagger beak, standing on z0, facing a
	three-quarter view (turned 50 degrees from -Y toward +X) so it reads as a bird from the front."""
	stone = L.mat("statue", "stone_light")
	snow = L.mat("snow")
	parts = [
		rod("legA", (0, 0.02, z0), (0, 0.02, z0 + 0.56), 0.02, stone, r2=0.024),
		L.box("foot", (0.1, 0.18, 0.025), (0, -0.05, z0), stone, bevel=0.01),
		rod("legB1", (0.06, 0.04, z0 + 0.56), (0.06, -0.1, z0 + 0.4), 0.014, stone),
		rod("legB2", (0.06, -0.1, z0 + 0.4), (0.06, -0.12, z0 + 0.26), 0.012, stone),
		ell("body", (0, 0.05, z0 + 0.66), (0.105, 0.3, 0.12), stone, rot=(-16, 0, 0), segs=20, rings=12),
		L.cyl("tail", 0.05, 0.22, (0, 0.3, z0 + 0.58), stone, r2=0.01, verts=12, bevel=0.0, rot=(-80, 0, 0)),
		ell("wingL", (-0.085, 0.08, z0 + 0.69), (0.022, 0.24, 0.1), stone, rot=(-12, 0, 0), segs=14, rings=8),
		ell("wingR", (0.085, 0.08, z0 + 0.69), (0.022, 0.24, 0.1), stone, rot=(-12, 0, 0), segs=14, rings=8),
		L.tube_path("neck", smooth_path([(0, -0.22, z0 + 0.74), (0, -0.3, z0 + 0.86), (0, -0.18, z0 + 0.96),
			(0, -0.2, z0 + 1.06), (0, -0.24, z0 + 1.14)], 5), 0.03, stone, sides=10,
			radii=[0.062 - 0.034 * min(1.0, i / 12) for i in range(21)]),
		ell("head", (0, -0.25, z0 + 1.16), (0.032, 0.07, 0.034), stone, segs=14, rings=8),
		L.cyl("beak", 0.02, 0.3, (0, -0.3, z0 + 1.155), stone, r2=0.003, verts=10, bevel=0.0, rot=(90, 0, 0)),
		ell("crest", (0, -0.2, z0 + 1.17), (0.008, 0.08, 0.016), stone, rot=(20, 0, 0), segs=8, rings=6),
		ell("backsnow", (0, 0.1, z0 + 0.78), (0.09, 0.22, 0.03), snow, rot=(-16, 0, 0), segs=16, rings=8),
	]
	xform(parts, Matrix.Translation((0, 0, z0)) @ Matrix.Rotation(math.radians(50), 4, "Z") @ Matrix.Scale(0.9, 4) @ Matrix.Translation((0, 0, -z0)))
	return parts


def fountain():
	"""Round stone basin 3.2 m across with a frozen surface, tiered pedestal and a heron statue.
	Total height about 2.4 m. Origin at the centre on the ground."""
	stone = L.mat("stone")
	stone_l = L.mat("stone_light")
	ice = L.mat("ice")
	snow = L.mat("snow")
	parts = [
		annulus("wall", 1.3, 1.6, 0.6, (0, 0, 0), stone_l, segs=56, bevel=0.04),
		L.cyl("floor", 1.35, 0.42, (0, 0, 0), stone, verts=56, bevel=0.02),
		L.cyl("ice", 1.32, 0.06, (0, 0, 0.42), ice, verts=56, bevel=0.015),
		annulus("rimsnow", 1.27, 1.57, 0.07, (0, 0, 0.58), snow, segs=56, bevel=0.03),
		L.cyl("pedbase", 0.5, 0.15, (0, 0, 0.46), stone_l, verts=32, bevel=0.03),
		L.cyl("pedestal", 0.3, 0.7, (0, 0, 0.55), stone, r2=0.22, verts=24, bevel=0.015),
		L.cyl("capital", 0.4, 0.12, (0, 0, 1.18), stone_l, verts=32, bevel=0.03),
		L.cyl("capsnow", 0.36, 0.05, (0, 0, 1.28), snow, verts=32, bevel=0.02),
		L.cyl("frozenjet", 0.34, 0.45, (0, 0, 0.46), ice, r2=0.1, verts=24, bevel=0.0),
	]
	# Tier bowl with a frozen surface and icicles.
	parts.append(lathe("tier", [(0.3, 0.84), (0.55, 0.88), (0.72, 1.02), (0.75, 1.08), (0.68, 1.08), (0.64, 1.03),
		(0.3, 0.94)], stone_l, segs=40, closed=True))
	parts.append(L.cyl("tierice", 0.64, 0.03, (0, 0, 1.03), ice, verts=32, bevel=0.008))
	parts.append(annulus("tiersnow", 0.58, 0.72, 0.05, (0, 0, 1.07), snow, segs=32, bevel=0.02))
	for i in range(12):
		a = TAU * i / 12
		ln = 0.12 + 0.06 * ((i * 7) % 3)
		parts.append(L.cyl("icicle%d" % i, 0.03, ln, (0.72 * math.cos(a), 0.72 * math.sin(a), 1.0), ice, r2=0.004,
			verts=8, bevel=0.0, rot=(180, 0, 0)))
	for i in range(9):
		a = TAU * i / 9 + 0.2
		parts.append(L.cyl("rimicicle%d" % i, 0.045, 0.18 + 0.06 * (i % 3), (1.5 * math.cos(a), 1.5 * math.sin(a), 0.6),
			ice, r2=0.006, verts=8, bevel=0.0, rot=(180, 0, 0)))
	parts += _heron(1.31)
	L.join("fountain", parts)


def bell_post():
	"""Timber post 2.3 m with a bracket arm toward +X, a brass bell and a pull rope ending 0.5 m
	above the ground at x = 0.6. Origin at the centre of the post foot."""
	wood = L.mat("wood")
	dark = L.mat("wood_dark")
	stone = L.mat("stone")
	snow = L.mat("snow")
	brass = L.mat("bell", "mustard")
	iron = L.mat("metal")
	rope = L.mat("rope")
	bx = 0.6
	bell = lathe("bell", [(0.0, 1.85), (0.1, 1.75), (0.13, 1.65), (0.17, 1.58), (0.2, 1.56),
		(0.2, 1.58), (0.17, 1.62), (0.13, 1.72), (0.1, 1.82), (0.07, 1.89), (0.04, 1.92), (0, 1.92)], brass, segs=28)
	bell.location = (bx, 0, 0)
	parts = [
		L.cyl("footing", 0.24, 0.12, (0, 0, 0), stone, r2=0.2, verts=16, bevel=0.03),
		L.box("post", (0.17, 0.17, 2.3), (0, 0, 0.08), wood, bevel=0.035),
		L.box("cap", (0.27, 0.27, 0.07), (0, 0, 2.28), dark, bevel=0.03),
		L.box("capsnow", (0.24, 0.24, 0.06), (0, 0, 2.34), snow, bevel=0.025),
		L.box("arm", (0.78, 0.11, 0.11), (0.42, 0, 2.0), wood, bevel=0.03),
		rod("strut", (0.07, 0, 1.55), (0.5, 0, 2.02), 0.04, dark),
		L.box("armsnow", (0.5, 0.1, 0.05), (0.45, 0, 2.11), snow, bevel=0.022),
		L.cyl("hanger", 0.014, 0.1, (bx, 0, 1.92), iron, verts=8, bevel=0.0),
		L.cyl("yoke", 0.03, 0.04, (bx, 0, 1.9), iron, verts=12, bevel=0.005),
		bell,
		L.sphere("clapper", 0.035, (bx, 0, 1.55), iron, segs=12, rings=8),
		L.sphere("knot", 0.03, (bx, 0, 0.54), rope, segs=10, rings=6),
		L.cyl("tassel", 0.03, 0.06, (bx, 0, 0.47), rope, r2=0.012, verts=8, bevel=0.0),
		L.tube_path("rope", [(bx, 0, 1.55), (bx + 0.005, 0, 1.0), (bx - 0.005, 0, 0.55)], 0.013, rope, sides=8),
	]
	L.join("bell_post", parts)


def latch_bar():
	"""Gate bar 1.6 m long along +X; origin at the pivot end, centre of the bar's section.
	It pivots upward (about -Y/+Y axis) at the origin."""
	wood = L.mat("wood")
	dark = L.mat("wood_dark")
	iron = L.mat("metal")
	parts = [
		L.box("bar", (1.6, 0.09, 0.1), (0.8, 0, -0.05), wood, bevel=0.03),
		L.box("endcap", (0.06, 0.1, 0.12), (1.55, 0, -0.06), dark, bevel=0.02),
		L.cyl("pivotpin", 0.025, 0.18, (0.06, 0.09, 0), iron, verts=12, bevel=0.006, rot=(90, 0, 0)),
		L.box("strap", (0.4, 0.11, 0.04), (0.2, 0, 0.0), iron, bevel=0.012),
		L.box("strap2", (0.4, 0.11, 0.04), (0.2, 0, -0.04), iron, bevel=0.012),
		L.box("grip", (0.16, 0.06, 0.06), (1.38, 0, 0.0), dark, bevel=0.02),
	]
	L.join("latch_bar", parts)


def latch_brackets():
	"""Two iron brackets for the latch bar, in the bar's frame: a pivot clevis at the origin
	(pin along Y) and a catch cradle at x = 1.6 for the bar's free end. Plates sit behind at +Y."""
	iron = L.mat("metal")
	parts = []
	# Pivot clevis around the bar end.
	parts.append(L.box("p_back", (0.16, 0.03, 0.22), (0.0, 0.07, -0.11), iron, bevel=0.01))
	parts.append(L.box("p_top", (0.16, 0.1, 0.025), (0.0, 0.02, 0.055), iron, bevel=0.008))
	parts.append(L.box("p_bot", (0.16, 0.1, 0.025), (0.0, 0.02, -0.105), iron, bevel=0.008))
	parts.append(L.cyl("p_pin", 0.022, 0.2, (0.0, 0.1, 0.0), iron, verts=12, bevel=0.005, rot=(90, 0, 0)))
	# Catch cradle (open at the top so the bar can lift out).
	x = 1.58
	parts.append(L.box("c_back", (0.14, 0.03, 0.26), (x, 0.07, -0.13), iron, bevel=0.01))
	parts.append(L.box("c_floor", (0.14, 0.14, 0.03), (x, 0.0, -0.09), iron, bevel=0.01))
	parts.append(L.box("c_front", (0.14, 0.03, 0.12), (x, -0.06, -0.09), iron, bevel=0.01))
	parts.append(L.box("c_stud", (0.05, 0.03, 0.03), (x, 0.0, 0.14), iron, bevel=0.008))
	L.join("latch_brackets", parts)


def barrel():
	"""Hooped barrel 0.9 m tall, 0.72 m at the belly. Origin at the centre of the base."""
	wood = L.mat("wood")
	dark = L.mat("wood_dark")
	iron = L.mat("metal")
	prof = [(0, 0), (0.29, 0), (0.31, 0.03), (0.34, 0.2), (0.36, 0.45), (0.34, 0.7), (0.31, 0.87), (0.29, 0.9),
		(0.27, 0.9), (0.27, 0.87), (0, 0.87)]
	parts = [lathe("staves", prof, wood, segs=24), L.cyl("lid", 0.27, 0.02, (0, 0, 0.86), dark, verts=24, bevel=0.006)]
	for z, r in ((0.12, 0.333), (0.32, 0.357), (0.58, 0.357), (0.78, 0.328)):
		parts.append(L.torus("hoop%d" % int(z * 100), r, 0.016, (0, 0, z), iron, major_segs=28, minor_segs=6))
	for i in range(12):
		a = TAU * i / 12
		g = L.box("groove%d" % i, (0.012, 0.012, 0.72), (0.345 * math.cos(a), 0.345 * math.sin(a), 0.09), dark,
			bevel=0.003, segments=1, rot=(0, 0, math.degrees(a)))
		parts.append(g)
	L.join("barrel", parts)


def sack():
	"""Slumped grain sack 0.72 m tall and 0.55 m across, neck tied with cord. Origin at the centre of the base."""
	cloth = L.mat("sack", "rope")
	cord = L.mat("cord", "bark")
	prof = [(0, 0), (0.19, 0), (0.25, 0.04), (0.28, 0.16), (0.26, 0.3), (0.2, 0.44), (0.12, 0.54), (0.08, 0.6),
		(0.1, 0.64), (0.15, 0.7), (0.13, 0.74), (0.08, 0.71), (0.0, 0.71)]
	body = lathe("body", prof, cloth, segs=24)
	L.apply_all(body)
	L.displace(body, 0.018, 4.0, seed=3)
	for v in body.data.vertices:
		if v.co.z > 0.5:
			v.co.x += (v.co.z - 0.5) * 0.18
	body.data.update()
	parts = [body, L.torus("tie", 0.085, 0.014, (0.06 * 0.18 * 1.0 + 0.0, 0, 0.605), cord, major_segs=16, minor_segs=6)]
	L.join("sack", parts)


# --- stone walls

def _courses(prefix, x0, x1, z0, z1, ncourses, rng, y_out=0.2, skip=None, thick=0.1):
	"""Staggered blocks on both faces of a wall between x0 and x1. Returns objects."""
	mats = (L.mat("stone_light"), L.mat("stone_b", "#9CA4B0"), L.mat("stone_light"))
	h = (z1 - z0) / ncourses
	out = []
	for c in range(ncourses):
		x = x0
		first = 0.35 + 0.3 * (c % 2)
		while x < x1 - 1e-3:
			ln = first if x == x0 else rng.uniform(0.5, 0.85)
			if x1 - (x + ln) < 0.3:
				ln = x1 - x
			xe = min(x + ln, x1)
			cx = (x + xe) / 2
			z = z0 + c * h
			if not (skip and skip(cx, z, xe - x, h)):
				for side in (-1, 1):
					out.append(L.box("%s%d_%d_%d" % (prefix, c, int(x * 10), side), (xe - x - 0.03, thick, h - 0.03),
						(cx, side * y_out, z + 0.015), rng.choice(mats), bevel=0.022, segments=2))
			x = xe
	return out


def stone_wall():
	"""Wall section 4 m long (x), 0.5 m thick (y), 1.6 m high including the snow cap; the ends are flush
	so sections tile. Origin at the centre of the base."""
	rng = random.Random(11)
	parts = [L.box("core", (4.0, 0.44, 1.44), (0, 0, 0), L.mat("stone"), bevel=0.02)]
	parts += _courses("blk", -2.0, 2.0, 0.0, 1.42, 4, rng)
	parts.append(L.box("coping", (4.0, 0.58, 0.1), (0, 0, 1.42), L.mat("stone_light"), bevel=0.035))
	parts.append(L.box("snow", (3.97, 0.5, 0.1), (0, 0, 1.5), L.mat("snow"), bevel=0.045))
	for i, (x, s) in enumerate(((-1.3, 0.3), (0.2, 0.4), (1.4, 0.3))):
		parts.append(ell("lump%d" % i, (x, 0, 1.6), (s, 0.19, 0.04), L.mat("snow"), segs=14, rings=8))
	L.join("stone_wall", parts)


def wall_arch():
	"""Stone gateway 4 m wide (x) with a 2.4 m wide clear opening, straight jambs to 2.6 m and a shallow
	segmental arch above (crown at 3.0 m). 0.5 m thick; top with snow at 3.65 m. Origin at the centre of the
	base; joins stone_wall sections at x = +-2."""
	rng = random.Random(21)
	stone = L.mat("stone")
	stone_l = L.mat("stone_light")
	stone_b = L.mat("stone_b", "#9CA4B0")
	rise, half = 0.4, 1.2
	R = (half ** 2 + rise ** 2) / (2 * rise)
	cz = 2.6 + rise - R
	phi0 = math.degrees(math.asin(half / R))
	pts = [(-2.0, 0), (-half, 0), (-half, 2.6)]
	for i in range(1, 16):
		phi = math.radians(90 + phi0 - 2 * phi0 * i / 16)
		pts.append((R * math.cos(phi), cz + R * math.sin(phi)))
	pts += [(half, 2.6), (half, 0), (2.0, 0), (2.0, 3.45), (-2.0, 3.45)]
	core = L.prism("core", pts, 0.44, 0.0, stone, bevel=0.015)
	parts = [core]
	for side in (-1, 1):
		x0, x1 = (half, 2.0) if side > 0 else (-2.0, -half)
		parts += _courses("pier%d" % side, x0, x1, 0.0, 2.6, 8, rng)
	# Voussoirs around the arch.
	n = 7
	for i in range(n):
		phi = 90 + phi0 - 2 * phi0 * (i + 0.5) / n
		rad = math.radians(phi)
		r_in = R
		radial = 0.38 if i != n // 2 else 0.46
		width = (R + radial / 2) * math.radians(2 * phi0 / n) - 0.02
		loc = (r_in * math.cos(rad), 0, cz + r_in * math.sin(rad))
		m = stone_l if i % 2 == 0 else stone_b
		b = L.box("vou%d" % i, (width + (0.06 if i == n // 2 else 0), 0.52, radial), loc, m, bevel=0.02, segments=2,
			rot=(0, 90 - phi, 0))
		parts.append(b)
	parts.append(L.box("coping", (4.0, 0.58, 0.1), (0, 0, 3.45), stone_l, bevel=0.035))
	parts.append(L.box("snow", (3.97, 0.5, 0.1), (0, 0, 3.53), L.mat("snow"), bevel=0.045))
	for i, (x, s) in enumerate(((-1.4, 0.35), (0.0, 0.5), (1.3, 0.3))):
		parts.append(ell("lump%d" % i, (x, 0, 3.63), (s, 0.19, 0.04), L.mat("snow"), segs=14, rings=8))
	# Plain stone plinth courses on the spandrels are left to the core; add a string course.
	for side in (-1, 1):
		parts.append(L.box("string%d" % side, (0.8, 0.54, 0.07), (side * 1.6, 0, 2.6), stone_l, bevel=0.02))
	L.join("wall_arch", parts)


def bunting():
	"""4 m string of triangular flags, sagging 0.35 m. End points at x = -2 and +2, z = 0 (origin at the
	end-point height, centred along the string)."""
	rope = L.mat("rope")
	cols = [L.mat("flag_" + c, c) for c in ("mustard", "brick", "teal", "plum")]
	sag = 0.35

	def zat(x):
		return -sag * (1 - (x / 2.0) ** 2)

	pts = [(-2 + 4 * i / 24, 0, zat(-2 + 4 * i / 24)) for i in range(25)]
	parts = [L.tube_path("string", pts, 0.012, rope, sides=6)]
	n = 14
	for i in range(n):
		xc = -2 + 4 * (i + 0.5) / n
		w = 0.15
		xa, xb = xc - w, xc + w
		za, zb = zat(xa), zat(xb)
		apex = ((xa + xb) / 2 + 0.0, (za + zb) / 2 - 0.36)
		parts.append(L.prism("flag%d" % i, [(xa, za), (xb, zb), apex], 0.012, 0.0, cols[i % 4], bevel=0.004))
	for x in (-2.0, 2.0):
		parts.append(L.sphere("end%d" % int(x), 0.022, (x, 0, 0), L.mat("metal"), segs=8, rings=6))
	L.join("bunting", parts)


def cabbage_pyramid_base():
	"""Shallow display tray 0.7 m square on short legs; the floor surface is at 0.5 m with a 4 cm lip.
	Origin at the centre on the ground."""
	wood = L.mat("wood")
	dark = L.mat("wood_dark")
	light = L.mat("wood_light")
	parts = []
	for sx in (-1, 1):
		for sy in (-1, 1):
			parts.append(L.box("leg%d%d" % (sx, sy), (0.07, 0.07, 0.46), (sx * 0.3, sy * 0.3, 0), dark, bevel=0.02))
	parts.append(L.box("floor", (0.7, 0.7, 0.06), (0, 0, 0.44), light, bevel=0.015))
	for sx in (-1, 1):
		parts.append(L.box("lipx%d" % sx, (0.045, 0.7, 0.05), (sx * 0.3275, 0, 0.5), wood, bevel=0.015))
		parts.append(L.box("lipy%d" % sx, (0.61, 0.045, 0.05), (0, sx * 0.3275, 0.5), wood, bevel=0.015))
	parts.append(L.box("brace1", (0.6, 0.05, 0.05), (0, 0, 0.12), dark, bevel=0.015))
	parts.append(L.box("brace2", (0.05, 0.6, 0.05), (0, 0, 0.17), dark, bevel=0.015))
	L.join("cabbage_pyramid_base", parts)


# ---------------------------------------------------------------- carried items

def bun():
	"""Iced bun with a cherry, 0.17 m across, 0.11 m tall. Origin at the centre of the base."""
	dough = L.mat("dough", "wood_light")
	icing = L.mat("icing", "white")
	cherry = L.mat("cherry", "red")
	prof = [(0, 0), (0.07, 0), (0.082, 0.014), (0.086, 0.035), (0.077, 0.06), (0.05, 0.08), (0, 0.088)]
	parts = [lathe("bun", prof, dough, segs=24),
		ell("icing", (0, 0, 0.066), (0.066, 0.066, 0.034), icing, segs=20, rings=10)]
	for i in range(6):
		a = TAU * i / 6
		parts.append(ell("drip%d" % i, (0.062 * math.cos(a), 0.062 * math.sin(a), 0.056), (0.018, 0.018, 0.022),
			icing, segs=10, rings=6))
	parts.append(L.sphere("cherry", 0.02, (0, 0, 0.1), cherry, segs=14, rings=8))
	parts.append(rod("stalk", (0, 0, 0.115), (0.012, 0, 0.14), 0.004, L.mat("cherry_stalk", "bark"), sides=5))
	L.join("bun", parts)


def gingerbread_man():
	"""Iced gingerbread man, 0.2 m tall, upright facing -Y. Origin at the centre of the torso."""
	ginger = L.mat("gingerbread", "wood_dark")
	icing = L.mat("icing", "white")
	red = L.mat("icing_red", "red")
	th = 0.018
	parts = [
		ell("head", (0, 0, 0.075), (0.04, th, 0.04), ginger, segs=16, rings=10),
		ell("torso", (0, 0, 0.0), (0.045, th, 0.06), ginger, segs=16, rings=10),
		ell("armL", (-0.065, 0, 0.03), (0.055, th, 0.022), ginger, rot=(0, 20, 0), segs=14, rings=8),
		ell("armR", (0.065, 0, 0.03), (0.055, th, 0.022), ginger, rot=(0, -20, 0), segs=14, rings=8),
		ell("legL", (-0.03, 0, -0.095), (0.026, th, 0.058), ginger, rot=(0, -12, 0), segs=14, rings=8),
		ell("legR", (0.03, 0, -0.095), (0.026, th, 0.058), ginger, rot=(0, 12, 0), segs=14, rings=8),
	]
	f = -th - 0.002
	for x in (-0.014, 0.014):
		parts.append(L.sphere("eye%d" % int(x * 1000), 0.006, (x, f, 0.085), icing, segs=8, rings=6))
	for i, z in enumerate((0.03, 0.0, -0.03)):
		parts.append(L.sphere("button%d" % i, 0.008, (0, f, z), red, segs=8, rings=6))
	for i in range(5):
		a = math.radians(200 + i * 35)
		parts.append(L.sphere("smile%d" % i, 0.0045, (0.018 * math.cos(a), f, 0.068 + 0.012 * math.sin(a)), red,
			segs=6, rings=4))
	for sx in (-1, 1):
		parts.append(ell("cuff%d" % sx, (sx * 0.108, f + 0.001, 0.046), (0.011, 0.004, 0.012), icing, segs=8, rings=6))
		parts.append(ell("sock%d" % sx, (sx * 0.034, f + 0.001, -0.14), (0.02, 0.004, 0.012), icing, segs=8, rings=6))
	L.join("gingerbread_man", parts)


def baking_tray():
	"""Metal baking tray 0.6 x 0.4 m with a raised lip (4 cm) and end handles. Origin at the centre of the base."""
	metal = L.mat("metal_light")
	dark = L.mat("tray_floor", "#7A828E")
	parts = [L.box("floor", (0.6, 0.4, 0.014), (0, 0, 0), dark, bevel=0.005, segments=2)]
	parts.append(L.box("lipL", (0.02, 0.4, 0.04), (-0.29, 0, 0), metal, bevel=0.007, segments=2))
	parts.append(L.box("lipR", (0.02, 0.4, 0.04), (0.29, 0, 0), metal, bevel=0.007, segments=2))
	parts.append(L.box("lipF", (0.6, 0.02, 0.04), (0, -0.19, 0), metal, bevel=0.007, segments=2))
	parts.append(L.box("lipB", (0.6, 0.02, 0.04), (0, 0.19, 0), metal, bevel=0.007, segments=2))
	for sx in (-1, 1):
		parts.append(L.box("tab%d" % sx, (0.05, 0.12, 0.012), (sx * 0.315, 0, 0.0), metal, bevel=0.005, segments=2))
	L.join("baking_tray", parts)


def turnip():
	"""Turnip, 0.17 m across, with a leafy top. Origin at the centre of the bulb."""
	white = L.mat("turnip_white", "white")
	purple = L.mat("turnip_top", "plum")
	leaf = L.mat("leaf")
	root = L.mat("turnip_root", "cream")
	parts = [
		L.sphere("bulb", 0.082, (0, 0, 0), white, scale=(1, 1, 0.92), segs=24, rings=14),
		cut_sphere("top", 0.086, (0, 0, 0), purple, scale=(1, 1, 0.94), z_cut=-0.02, keep_above=True, segs=24, rings=12),
		L.cyl("root", 0.022, 0.07, (0, 0, -0.07), root, r2=0.004, verts=10, bevel=0.0, rot=(180, 0, 0)),
	]
	for i in range(4):
		a = TAU * i / 4 + 0.4
		parts.append(L.tube_path("stalk%d" % i, [(0.012 * math.cos(a), 0.012 * math.sin(a), 0.075),
			(0.04 * math.cos(a), 0.04 * math.sin(a), 0.13), (0.075 * math.cos(a), 0.075 * math.sin(a), 0.16)],
			0.009, leaf, sides=6, radii=[0.011, 0.009, 0.005]))
		parts.append(ell("leaf%d" % i, (0.085 * math.cos(a), 0.085 * math.sin(a), 0.16), (0.04, 0.02, 0.008), leaf,
			rot=(0, 0, math.degrees(a)), segs=10, rings=6))
	L.join("turnip", parts)


def cabbage():
	"""Cabbage about 0.27 m across. Origin at the centre."""
	core = L.mat("cabbage_core", "#8FBF6E")
	a_mat = L.mat("leaf")
	b_mat = L.mat("green")
	parts = [L.sphere("heart", 0.115, (0, 0, 0), core, scale=(1, 1, 0.95), segs=22, rings=14)]
	for i in range(8):
		a = TAU * i / 8
		parts.append(ell("leaf%d" % i, (0.095 * math.cos(a), 0.095 * math.sin(a), -0.005), (0.04, 0.1, 0.125),
			a_mat if i % 2 else b_mat, rot=(0, 0, math.degrees(a)), segs=14, rings=8))
	for i in range(4):
		a = TAU * i / 4 + 0.4
		parts.append(ell("cap%d" % i, (0.06 * math.cos(a), 0.06 * math.sin(a), 0.082), (0.09, 0.07, 0.03),
			a_mat if i % 2 == 0 else b_mat, rot=(0, 0, math.degrees(a)), segs=12, rings=8))
	L.join("cabbage", parts)


def apple():
	"""Red apple 0.11 m across with a stalk and leaf. Origin at the centre."""
	red = L.mat("apple", "red")
	prof = [(0, -0.05), (0.03, -0.054), (0.05, -0.04), (0.058, -0.005), (0.054, 0.028), (0.036, 0.046), (0.014, 0.044),
		(0.0, 0.034)]
	parts = [lathe("apple", prof, red, segs=22),
		rod("stalk", (0, 0, 0.03), (0.008, 0, 0.075), 0.006, L.mat("stalk", "bark"), sides=6),
		ell("leaf", (0.028, 0, 0.068), (0.026, 0.012, 0.005), L.mat("leaf"), rot=(0, -15, 20), segs=10, rings=6)]
	L.join("apple", parts)


def wool_ball():
	"""Ball of plum wool, 0.2 m across, with a loose end trailing along the floor. Origin at the ball centre."""
	wool = L.mat("wool", "plum")
	wool_l = L.mat("wool_light", "#95629A")
	parts = [L.sphere("ball", 0.1, (0, 0, 0), wool, segs=24, rings=14)]
	for i, rot in enumerate(((0, 0, 0), (60, 20, 0), (-50, 70, 30), (80, -40, 70), (20, 100, 10))):
		parts.append(L.torus("wind%d" % i, 0.1, 0.0075, (0, 0, 0), wool_l, rot=rot, major_segs=32, minor_segs=6))
	parts.append(L.tube_path("tail", [(0.09, -0.04, -0.045), (0.14, -0.1, -0.085), (0.22, -0.12, -0.092),
		(0.3, -0.06, -0.092), (0.34, 0.02, -0.092)], 0.0075, wool_l, sides=6))
	L.join("wool_ball", parts)


def bobble_hat():
	"""Teal knitted hat with a ribbed turn-up cuff and a mustard bobble, 0.3 m tall including the bobble.
	Origin at the centre of the rim, standing upright."""
	teal = L.mat("hat_teal", "teal")
	cuff = L.mat("hat_cuff", "#235C74")
	band = L.mat("hat_band", "cream")
	bob = L.mat("bobble", "mustard")
	dome = []
	for i in range(0, 13):
		t = math.radians(90.0 * i / 12)
		dome.append((0.112 * math.cos(t), 0.09 + 0.15 * math.sin(t)))
	outer = [(0.125, 0.0), (0.127, 0.02), (0.125, 0.09)] + dome[1:]
	hat = lathe("hat", outer + [(0.0, outer[-1][1])], teal, segs=28)
	# Inner lining so the hat reads as hollow from below.
	inner = lathe("lining", [(0.112, 0.0), (0.108, 0.1), (0.09, 0.2), (0.05, 0.24), (0.0, 0.25)], teal, segs=28)
	parts = [hat, inner]
	parts.append(lathe("cuff", [(0.118, 0.0), (0.134, 0.0), (0.137, 0.02), (0.137, 0.085), (0.134, 0.1), (0.118, 0.1)],
		cuff, segs=28, closed=True))
	parts.append(L.torus("stripe", 0.139, 0.012, (0, 0, 0.05), band, major_segs=28, minor_segs=6))
	for i in range(14):
		a = TAU * i / 14
		parts.append(L.box("rib%d" % i, (0.012, 0.012, 0.085), (0.1395 * math.cos(a), 0.1395 * math.sin(a), 0.008), cuff,
			bevel=0.004, segments=1, rot=(0, 0, math.degrees(a))))
	parts.append(L.sphere("bobble", 0.05, (0, 0, 0.3), bob, segs=18, rings=12))
	L.join("bobble_hat", parts)


def mitten():
	"""Brick-red knitted mitten lying flat, 0.22 m long, fingers toward -Y. Origin at the centre of the palm."""
	red = L.mat("mitten", "brick")
	cuff = L.mat("mitten_cuff", "cream")
	dark = L.mat("mitten_band", "#A3412F")
	parts = [
		ell("palm", (0, -0.01, 0.026), (0.062, 0.08, 0.026), red, segs=20, rings=12),
		ell("tip", (0, -0.075, 0.026), (0.052, 0.06, 0.026), red, segs=18, rings=10),
		ell("thumb", (0.07, -0.03, 0.026), (0.026, 0.05, 0.022), red, rot=(0, 0, -35), segs=14, rings=8),
		L.cyl("cuff", 0.06, 0.1, (0, 0.11, 0.026), dark, verts=20, bevel=0.012, rot=(90, 0, 0)),
		L.torus("cuffband", 0.06, 0.012, (0, 0.093, 0.026), cuff, rot=(90, 0, 0), major_segs=20, minor_segs=6),
	]
	parts[3].location = (0, 0.065, 0.026)
	for i, (x, y) in enumerate(((0, -0.06), (-0.025, -0.02), (0.025, -0.02), (0, 0.02))):
		parts.append(ell("dot%d" % i, (x, y, 0.05), (0.01, 0.01, 0.005), cuff, segs=8, rings=6))
	parts.append(L.torus("cuffband2", 0.06, 0.008, (0, 0.14, 0.026), cuff, rot=(90, 0, 0), major_segs=20, minor_segs=6))
	L.join("mitten", parts)


def _wicker_ring(prefix, prof_rs, zs, reed_d):
	return [L.torus("%s%d" % (prefix, i), r + 0.004, 0.01, (0, 0, z), reed_d, major_segs=28, minor_segs=6)
		for i, (r, z) in enumerate(zip(prof_rs, zs))]


def knitting_basket():
	"""Round wicker basket (0.38 m across, 0.2 m deep) with wool balls and two needles. Origin at the centre of the base."""
	reed = L.mat("reed")
	reed_d = L.mat("reed_dark")
	prof = [(0, 0), (0.15, 0), (0.165, 0.02), (0.18, 0.1), (0.19, 0.19), (0.17, 0.2), (0.165, 0.19), (0.155, 0.1),
		(0.14, 0.04), (0, 0.04)]
	parts = [lathe("basket", prof, reed, segs=28)]
	parts += _wicker_ring("weave", (0.168, 0.176, 0.186), (0.05, 0.11, 0.17), reed_d)
	parts.append(L.torus("rim", 0.19, 0.012, (0, 0, 0.195), reed_d, major_segs=28, minor_segs=6))
	hp = [(-0.19 * math.cos(math.pi * i / 16), 0, 0.19 + 0.2 * math.sin(math.pi * i / 16)) for i in range(17)]
	parts.append(L.tube_path("handle", hp, 0.014, reed_d, sides=8))
	parts.append(L.sphere("wool1", 0.08, (-0.04, 0.0, 0.2), L.mat("wool", "plum"), segs=16, rings=10))
	parts.append(L.sphere("wool2", 0.065, (0.07, 0.05, 0.19), L.mat("wool_m", "mustard"), segs=14, rings=8))
	parts.append(L.sphere("wool3", 0.06, (0.05, -0.08, 0.18), L.mat("wool_t", "teal"), segs=14, rings=8))
	nd = L.mat("needle_wood", "wood_light")
	for sx, tilt in ((-1, 14), (1, -10)):
		parts.append(rod("needle%d" % sx, (sx * 0.03, 0.04, 0.12), (sx * 0.03 + math.sin(math.radians(tilt)) * 0.3, 0.07, 0.42),
			0.007, nd, sides=6))
		parts.append(L.sphere("nbulb%d" % sx, 0.014, (sx * 0.03 + math.sin(math.radians(tilt)) * 0.3, 0.07, 0.42), nd,
			segs=8, rings=6))
	L.join("knitting_basket", parts)


def shopping_basket():
	"""Wicker basket, open top about 0.45 x 0.32 m, 0.25 m deep, arched handle across the short axis
	at x = 0 (two 0.22 m wide openings either side). Origin at the centre of the base."""
	reed = L.mat("reed")
	reed_d = L.mat("reed_dark")
	reed_l = L.mat("reed_light", "wood_light")
	parts = [L.box("floor", (0.4, 0.27, 0.025), (0, 0, 0), reed_d, bevel=0.01, segments=2)]
	lean = math.degrees(math.atan2(0.025, 0.25))
	# Walls lean outwards; long walls at +-Y, short walls at +-X.
	for s in (-1, 1):
		parts.append(L.box("wallY%d" % s, (0.42, 0.022, 0.25), (0, s * 0.135, 0.0), reed, bevel=0.008, segments=2,
			rot=(s * lean, 0, 0)))
		parts.append(L.box("wallX%d" % s, (0.022, 0.29, 0.25), (s * 0.2, 0, 0.0), reed, bevel=0.008, segments=2,
			rot=(0, -s * lean, 0)))
	# Weave: raised horizontal bands and stakes on the outside of the long walls.
	for s in (-1, 1):
		for i in range(5):
			zc = 0.03 + i * 0.045
			off = 0.135 + (zc / 0.25) * 0.025 + 0.015
			parts.append(L.box("bandY%d_%d" % (s, i), (0.4, 0.014, 0.024), (0, s * off, zc),
				reed_d if i % 2 else reed_l, bevel=0.006, segments=2))
		for j in range(8):
			x = -0.19 + j * 0.054
			parts.append(L.box("stakeY%d_%d" % (s, j), (0.016, 0.02, 0.21), (x, s * (0.135 + 0.0125 + 0.012), 0.035),
				reed_l if j % 2 else reed_d, bevel=0.005, segments=1, rot=(s * lean, 0, 0)))
	# Rim, as four rounded bars.
	zr = 0.25
	for s in (-1, 1):
		parts.append(L.box("rimY%d" % s, (0.5, 0.032, 0.03), (0, s * 0.162, zr - 0.012), reed_d, bevel=0.01, segments=2))
		parts.append(L.box("rimX%d" % s, (0.032, 0.35, 0.03), (s * 0.225, 0, zr - 0.012), reed_d, bevel=0.01, segments=2))
	# Handle: an arch in the YZ plane over x = 0.
	pts = []
	for i in range(0, 17):
		t = math.pi * i / 16
		pts.append((0, -0.165 * math.cos(t), 0.24 + 0.22 * math.sin(t)))
	parts.append(L.tube_path("handle", pts, 0.017, reed_d, sides=8))
	parts.append(L.tube_path("handle2", [(0, p[1] * 0.97, p[2] - 0.03) for p in pts[2:-2]], 0.01, reed_l, sides=6))
	L.join("shopping_basket", parts)


def chestnut_bag():
	"""Paper bag of roast chestnuts, 0.2 m tall with a crimped top. Origin at the centre of the base."""
	paper = L.mat("paper", "rope")
	paper_i = L.mat("paper_inner", "cream")
	nut = L.mat("chestnut", "cocoa")
	tip = L.mat("chestnut_tip", "wood_light")
	outer = [(0, 0), (0.05, 0), (0.058, 0.02), (0.075, 0.1), (0.092, 0.2)]
	inner = [(0.088, 0.2), (0.07, 0.1), (0.054, 0.03), (0, 0.03)]
	bag = lathe("bag", outer + inner, paper, segs=24)
	L.apply_all(bag)
	for v in bag.data.vertices:
		if v.co.z > 0.15:
			a = math.atan2(v.co.y, v.co.x)
			v.co.z += 0.014 * math.sin(a * 4) + 0.01 * math.sin(a * 7)
	bag.data.update()
	parts = [bag]
	rng = random.Random(5)
	for i in range(9):
		a = rng.uniform(0, TAU)
		r = rng.uniform(0.0, 0.055)
		x, y = r * math.cos(a), r * math.sin(a)
		z = 0.2 + 0.015 * (1 - r / 0.06) + rng.uniform(-0.01, 0.01)
		rz = rng.uniform(0, 180)
		parts.append(ell("nut%d" % i, (x, y, z), (0.028, 0.024, 0.021), nut, rot=(rng.uniform(-20, 20), 0, rz),
			segs=12, rings=8))
		parts.append(ell("ntip%d" % i, (x, y, z + 0.011), (0.017, 0.015, 0.009), tip, rot=(0, 0, rz), segs=10, rings=6))
	parts.append(ell("fold", (0, -0.06, 0.07), (0.04, 0.012, 0.05), paper_i, rot=(15, 0, 0), segs=10, rings=6))
	L.join("chestnut_bag", parts)


# ---------------------------------------------------------------- driver

BUILDERS = {
	"stall_bakery": stall_bakery,
	"stall_greengrocer": stall_greengrocer,
	"stall_knitwear": stall_knitwear,
	"handcart": handcart,
	"platform_scales": platform_scales,
	"chalkboard": chalkboard,
	"chalkboard_blank": chalkboard_blank,
	"wicker_chair": wicker_chair,
	"brazier": brazier,
	"fountain": fountain,
	"bell_post": bell_post,
	"latch_bar": latch_bar,
	"latch_brackets": latch_brackets,
	"barrel": barrel,
	"sack": sack,
	"stone_wall": stone_wall,
	"wall_arch": wall_arch,
	"bunting": bunting,
	"cabbage_pyramid_base": cabbage_pyramid_base,
	"bun": bun,
	"gingerbread_man": gingerbread_man,
	"baking_tray": baking_tray,
	"turnip": turnip,
	"cabbage": cabbage,
	"apple": apple,
	"wool_ball": wool_ball,
	"bobble_hat": bobble_hat,
	"mitten": mitten,
	"knitting_basket": knitting_basket,
	"shopping_basket": shopping_basket,
	"chestnut_bag": chestnut_bag,
}


def build_one(name, fn):
	rel = "assets/props/%s.glb" % name
	L.reset()
	random.seed(zlib.crc32(rel.encode()))
	try:
		fn()
		objs = [o for o in bpy.context.scene.objects if o.type == "MESH"]
		lo = Vector((1e9,) * 3)
		hi = Vector((-1e9,) * 3)
		for o in objs:
			for v in o.data.vertices:
				p = o.matrix_world @ v.co
				lo = Vector(map(min, lo, p))
				hi = Vector(map(max, hi, p))
		# Godot axes: x = width, y = height (Blender z), z = depth (Blender -y).
		print("DIMS %s: x %.2f..%.2f  y(up) %.2f..%.2f  z(depth) %.2f..%.2f  size %.2f x %.2f x %.2f" % (
			name, lo.x, hi.x, lo.z, hi.z, -hi.y, -lo.y, hi.x - lo.x, hi.z - lo.z, hi.y - lo.y))
		L.export(rel)
	except Exception as exc:
		import traceback
		traceback.print_exc()
		print("FAILED", rel, exc)


if __name__ == "__main__":
	only = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
	for name, fn in BUILDERS.items():
		if not only or name in only:
			build_one(name, fn)
