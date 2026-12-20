"""Level 5 (Town Square Fête) props: assets/props/*.glb.

Run: /Applications/Blender.app/Contents/MacOS/Blender -b -P tools/blender/props_square.py [-- name ... --preview <dir>]
Fronts face Blender -Y (Godot +Z); origins are on the ground unless a builder says otherwise.
No colliders: the level scenes provide their own shapes.
`--preview <dir>` also renders <name>.png (front three-quarter) and <name>_back.png for a visual check.
`--combos` (with --preview) renders a few props together, with scale figures, without exporting.
"""

import math
import os
import random
import sys

import bmesh
import bpy
from mathutils import Matrix, Vector

sys.path.insert(0, os.path.dirname(__file__))
import props_lib as L  # noqa: E402
import props_market as M  # noqa: E402
import props_hill as H  # noqa: E402

TAU = math.tau
rod = M.rod
ell = M.ell
lathe = M.lathe
xform = M.xform
rot_about = M.rot_about
mat_noline = M.mat_noline

SLATE = "#4D5260"
CHAR = "#3A2C28"
PUNCH = "#B8323F"
SPONGE = "#E8C27A"
BULB_OFF = "#7E838C"
WIRE = "#3A3540"


# ---------------------------------------------------------------- helpers

def fix_normals(ob):
	bm = bmesh.new()
	bm.from_mesh(ob.data)
	bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
	bm.to_mesh(ob.data)
	bm.free()
	ob.data.update()
	return ob


def octo(name, r_corner, z0, z1, material, r2=None, bevel=0.02):
	"""Octagonal prism (or frustum) with flats facing +-X and +-Y. `r_corner` is the corner radius."""
	r2 = r_corner if r2 is None else r2
	ob = lathe(name, [(0, z0), (r_corner, z0), (r2, z1), (0, z1)], material, segs=8, bevel=0)
	fix_normals(ob)
	ob.rotation_euler = (0, 0, math.radians(22.5))
	L._bevel(ob, bevel, 2, angle=30)
	return ob


def oct_lathe(name, profile, material, bevel=0.0):
	"""Octagonal surface of revolution (corners at 22.5 + 45k degrees)."""
	ob = lathe(name, profile, material, segs=8)
	fix_normals(ob)
	ob.rotation_euler = (0, 0, math.radians(22.5))
	if bevel:
		L._bevel(ob, bevel, 2, angle=30)
	return ob


def solid_lathe(name, profile, material, segs=28, bevel=0.0):
	ob = lathe(name, profile, material, segs=segs, bevel=bevel)
	return fix_normals(ob)


def xy_prism(name, pts_xy, thickness, z, material, bevel=0.01):
	"""Flat polygon in the XY plane (points as (x, y)), `thickness` along Z, bottom at z."""
	ob = L.prism(name, [(x, y) for x, y in pts_xy], thickness, 0.0, material, bevel=bevel)
	# prism builds in XZ extruded along Y; turn it to lie in XY with the extrusion along Z.
	xform([ob], Matrix.Translation((0, 0, z + thickness / 2)) @ Matrix.Rotation(math.radians(-90), 4, "X"))
	return ob


def centre_of_mass(objs):
	"""Volume centroid of closed meshes (overlaps counted twice, good enough for a pivot)."""
	tot = 0.0
	acc = Vector()
	for o in objs:
		me = o.data
		me.calc_loop_triangles()
		mw = o.matrix_world
		for t in me.loop_triangles:
			a, b, c = (mw @ me.vertices[i].co for i in t.vertices)
			v = a.dot(b.cross(c)) / 6.0
			tot += v
			acc += v * (a + b + c) / 4.0
	return acc / tot if abs(tot) > 1e-9 else Vector()


def recentre(ob, to=None):
	"""Move the mesh so `to` (default: bounding-box centre) sits on the origin."""
	L.apply_all(ob)
	if to is None:
		lo = Vector([min(v.co[i] for v in ob.data.vertices) for i in range(3)])
		hi = Vector([max(v.co[i] for v in ob.data.vertices) for i in range(3)])
		to = (lo + hi) / 2
	ob.data.transform(Matrix.Translation(-to))
	ob.data.update()
	return ob


def ribbon_strip(name, pts, widths_dir, width, thick, material):
	"""Flat ribbon along `pts`; `widths_dir` is a vector (or per-point list) giving the ribbon's width axis."""
	bm = bmesh.new()
	P = [Vector(p) for p in pts]
	rings = []
	for i, p in enumerate(P):
		t = (P[min(i + 1, len(P) - 1)] - P[max(i - 1, 0)]).normalized()
		w = Vector(widths_dir[i] if isinstance(widths_dir, list) else widths_dir)
		w = (w - t * w.dot(t)).normalized()
		n = t.cross(w).normalized()
		hw, ht = w * (width / 2), n * (thick / 2)
		rings.append([bm.verts.new(p + hw + ht), bm.verts.new(p - hw + ht), bm.verts.new(p - hw - ht),
			bm.verts.new(p + hw - ht)])
	for a, b in zip(rings, rings[1:]):
		for k in range(4):
			bm.faces.new((a[k], a[(k + 1) % 4], b[(k + 1) % 4], b[k]))
	bm.faces.new(rings[0])
	bm.faces.new(list(reversed(rings[-1])))
	bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
	return L._obj_from_bm(name, bm, material)


def star_pts(r_out, r_in, n=5, rot=90.0):
	pts = []
	for i in range(n * 2):
		a = math.radians(rot) + math.pi * i / n
		r = r_out if i % 2 == 0 else r_in
		pts.append((r * math.cos(a), r * math.sin(a)))
	return pts


def wave_disc(name, r, h, z, material, waves, amount, verts=48):
	"""Thin pleated disc: a cylinder whose rim is pushed in and out radially."""
	ob = L.cyl(name, r, h, (0, 0, z), material, verts=verts, bevel=min(0.004, h * 0.4))
	for v in ob.data.vertices:
		a = math.atan2(v.co.y, v.co.x)
		k = 1.0 + amount * math.cos(a * waves)
		v.co.x *= k
		v.co.y *= k
	ob.data.update()
	return ob


# ---------------------------------------------------------------- bandstand

BS_AP = 3.0                                   # apothem of the deck (flat to centre)
BS_RC = BS_AP / math.cos(math.radians(22.5))  # corner radius
BS_FLOOR = 0.6
BS_EAVE = 3.3
BS_POST_R = BS_RC - 0.2


def _side_frame(k, r_apothem):
	"""Matrix placing local XZ geometry (x along the side, -Y outward) on octagon side k (normal at k*45 deg)."""
	a = math.radians(45 * k)
	return Matrix.Rotation(a + math.pi / 2, 4, "Z") @ Matrix.Translation((0, -r_apothem, 0))


def bandstand():
	"""Octagonal bandstand, 6.0 across the flats (deck apothem 3.0, corners 3.25), deck top at 0.6.
	Steps on the front (-Y) flat: three risers of 0.15, 1.7 wide (x -0.85..0.85), from y -3.0 out to
	y -3.96. Eight posts on the corners (radius 3.05), railings 0.9 high on the other seven sides.
	Eaves and valance bottom at about 3.0 (2.4 headroom over the deck); roof to about 5.6 with finial.
	Origin at the centre on the ground."""
	brick = L.mat("brick")
	stone = L.mat("stone_light")
	stone_d = L.mat("stone")
	deck = L.mat("deck", "wood")
	teal = L.mat("iron", "teal")
	cream = L.mat("trim", "cream")
	roof = L.mat("roof", "plum")
	snow = L.mat("snow")
	gold = L.mat("finial", "mustard")
	dark = L.mat("vent", "#4A3A40")
	parts = [
		octo("foot", BS_RC + 0.06, 0.0, 0.14, stone, bevel=0.03),
		octo("plinth", BS_RC - 0.04, 0.1, 0.5, brick, bevel=0.02),
		octo("deck", BS_RC + 0.06, 0.5, BS_FLOOR, deck, bevel=0.025),
	]
	# Arched vents on each plinth face except the front.
	for k in range(8):
		if k == 6:
			continue
		m = _side_frame(k, BS_AP - 0.04)
		pts = [(-0.45, 0.17), (0.45, 0.17), (0.45, 0.32)] + [(0.45 * math.cos(math.radians(a)), 0.32 + 0.1 * math.sin(math.radians(a)))
			for a in range(15, 166, 15)] + [(-0.45, 0.32)]
		v = L.prism("vent%d" % k, pts, 0.04, 0.0, dark, bevel=0.008)
		xform([v], m)
		parts.append(v)
		trim = L.prism("venttrim%d" % k, [(-0.5, 0.15), (0.5, 0.15), (0.5, 0.17), (-0.5, 0.17)], 0.06, 0.0, stone, bevel=0.006)
		xform([trim], m)
		parts.append(trim)
	# Posts with bases and capitals.
	corners = []
	for k in range(8):
		a = math.radians(22.5 + 45 * k)
		x, y = BS_POST_R * math.cos(a), BS_POST_R * math.sin(a)
		corners.append((x, y))
		parts.append(L.cyl("post%d" % k, 0.065, BS_EAVE - BS_FLOOR, (x, y, BS_FLOOR), teal, verts=12, bevel=0.015))
		parts.append(L.box("pbase%d" % k, (0.2, 0.2, 0.16), (x, y, BS_FLOOR), teal, bevel=0.03, rot=(0, 0, 22.5 + 45 * k)))
		parts.append(L.cyl("pcol%d" % k, 0.09, 0.06, (x, y, 1.62), cream, verts=12, bevel=0.015))
		parts.append(L.cyl("pcap%d" % k, 0.08, 0.16, (x, y, BS_EAVE - 0.3), cream, r2=0.14, verts=12, bevel=0.02))
	# Railings on every side but the front (side 6, facing -Y).
	for k in range(8):
		if k == 6:
			continue
		a0 = corners[(k - 1) % 8] if False else None
		# side k lies between corners k-1 and k (corner k at 22.5 + 45k).
		p0, p1 = Vector(corners[(k - 1) % 8] + (0,)), Vector(corners[k] + (0,))
		d = (p1 - p0)
		ln = d.length
		u = d.normalized()
		q0, q1 = p0 + u * 0.08, p1 - u * 0.08
		for zr, rr, nm in ((BS_FLOOR + 0.9, 0.035, "top"), (BS_FLOOR + 0.12, 0.025, "bot")):
			parts.append(rod("rail%s%d" % (nm, k), (q0.x, q0.y, zr), (q1.x, q1.y, zr), rr, teal, sides=8))
		parts.append(rod("railmid%d" % k, (q0.x, q0.y, BS_FLOOR + 0.78), (q1.x, q1.y, BS_FLOOR + 0.78), 0.018, cream, sides=6))
		n = int(ln / 0.16)
		for i in range(1, n):
			p = p0 + d * (i / n)
			parts.append(rod("bal%d_%d" % (k, i), (p.x, p.y, BS_FLOOR + 0.12), (p.x, p.y, BS_FLOOR + 0.9), 0.014, cream, sides=6))
			if i % 2 == 0:
				parts.append(L.sphere("balk%d_%d" % (k, i), 0.026, (p.x, p.y, BS_FLOOR + 0.45), cream, segs=8, rings=6))
	# Front steps with brick cheek walls and newel posts.
	for i in range(3):
		top = BS_FLOOR - 0.15 * (i + 1)
		y0 = -BS_AP - 0.32 * (i + 1)
		parts.append(L.box("step%d" % i, (1.7, -BS_AP + 0.1 - y0, top), (0, (y0 + (-BS_AP + 0.1)) / 2, 0), stone, bevel=0.025))
	for sx in (-1, 1):
		x = sx * 0.95
		parts.append(H.yz_prism("cheek%d" % sx, [(-BS_AP + 0.05, 0.0), (-BS_AP + 0.05, BS_FLOOR + 0.05), (-BS_AP - 0.2, BS_FLOOR + 0.05),
			(-BS_AP - 1.0, 0.25), (-BS_AP - 1.0, 0.0)], 0.2, x, brick, bevel=0.02))
		parts.append(H.yz_prism("cheekcap%d" % sx, [(-BS_AP + 0.05, BS_FLOOR + 0.04), (-BS_AP + 0.05, BS_FLOOR + 0.1),
			(-BS_AP - 0.2, BS_FLOOR + 0.1), (-BS_AP - 1.02, 0.3), (-BS_AP - 1.02, 0.24), (-BS_AP - 0.2, BS_FLOOR + 0.04)], 0.26, x,
			stone, bevel=0.015))
		parts.append(L.box("newel%d" % sx, (0.18, 0.18, 0.95), (x, -BS_AP - 1.0, 0), teal, bevel=0.03))
		parts.append(L.sphere("newelball%d" % sx, 0.1, (x, -BS_AP - 1.0, 1.02), gold, segs=14, rings=8))
		parts.append(ell("newelsnow%d" % sx, (x, -BS_AP - 1.0, 1.1), (0.08, 0.08, 0.04), snow, segs=10, rings=6))
	# Ceiling, frieze, valance.
	parts.append(octo("ceiling", BS_RC + 0.1, BS_EAVE - 0.06, BS_EAVE + 0.02, cream, bevel=0.02))
	parts.append(octo("frieze", BS_RC + 0.12, BS_EAVE - 0.24, BS_EAVE - 0.04, teal, bevel=0.02))
	parts.append(octo("frieze_l", BS_RC + 0.15, BS_EAVE - 0.08, BS_EAVE - 0.02, cream, bevel=0.012))
	ap_v = (BS_RC + 0.12) * math.cos(math.radians(22.5)) + 0.01
	side = 2 * ap_v * math.tan(math.radians(22.5))
	for k in range(8):
		m = _side_frame(k, ap_v)
		n = 8
		w = side / n
		pts = [(-side / 2, BS_EAVE - 0.24)]
		for i in range(n):
			x0 = -side / 2 + i * w
			for j in range(1, 8):
				t = j / 8
				pts.append((x0 + w * t, BS_EAVE - 0.24 - 0.13 * math.sin(math.pi * t)))
			pts.append((x0 + w, BS_EAVE - 0.24))
		pts.append((side / 2, BS_EAVE - 0.18))
		pts.append((-side / 2, BS_EAVE - 0.18))
		v = L.prism("valance%d" % k, pts, 0.03, 0.0, cream, bevel=0.006)
		xform([v], m)
		parts.append(v)
	# Bell-curved octagonal roof with snow, then a finial.
	R = BS_RC + 0.45
	z0 = BS_EAVE + 0.02
	prof = [(0, z0), (R, z0), (R, z0 + 0.1), (R * 0.78, z0 + 0.38), (R * 0.55, z0 + 0.8), (R * 0.33, z0 + 1.32),
		(R * 0.12, z0 + 1.85), (0.08, z0 + 2.0), (0, z0 + 2.0)]
	parts.append(oct_lathe("roof", prof, roof, bevel=0.03))
	sprof = [(0, z0 + 0.3)] + [(r * 1.0 + 0.06, z + 0.1) for r, z in prof[3:-1]] + [(0, z0 + 2.08)]
	sprof.insert(1, (R * 0.9 + 0.06, z0 + 0.24))
	parts.append(oct_lathe("roofsnow", sprof, snow, bevel=0.05))
	ztop = z0 + 2.0
	parts.append(L.cyl("cupola", 0.2, 0.22, (0, 0, ztop - 0.05), teal, r2=0.16, verts=8, bevel=0.02))
	parts.append(L.sphere("ball", 0.16, (0, 0, ztop + 0.3), gold, segs=16, rings=10))
	parts.append(L.cyl("spike", 0.04, 0.32, (0, 0, ztop + 0.42), gold, r2=0.0, verts=10, bevel=0.0))
	parts.append(ell("ballsnow", (0, 0, ztop + 0.43), (0.1, 0.1, 0.04), snow, segs=12, rings=6))
	L.join("bandstand", parts)


# ---------------------------------------------------------------- band kit

def music_stand():
	"""Folding music stand: tripod feet, stem, desk 0.5 wide tilted back with sheet music. The music faces
	-Y (the player stands on the -Y side). Desk centre about 1.1 high, top edge 1.25. Origin at the foot."""
	iron = L.mat("stand_iron", "ink")
	paper = L.mat("paper", "cream")
	inkm = mat_noline("music_ink", "ink")
	parts = []
	for i in range(3):
		a = math.radians(90 + 120 * i)
		parts.append(rod("leg%d" % i, (0, 0, 0.3), (0.28 * math.cos(a), 0.28 * math.sin(a), 0.01), 0.012, iron, sides=6))
		parts.append(L.sphere("foot%d" % i, 0.018, (0.28 * math.cos(a), 0.28 * math.sin(a), 0.015), iron, segs=8, rings=6))
	parts.append(rod("stem", (0, 0, 0.28), (0, 0, 1.0), 0.016, iron, sides=8))
	parts.append(L.cyl("collar", 0.024, 0.05, (0, 0, 0.5), iron, verts=10, bevel=0.006))
	tilt = 25
	desk_c = Vector((0, 0.0, 1.1))
	desk = [
		L.box("desk", (0.52, 0.012, 0.34), (0, 0, -0.17), iron, bevel=0.004),
		L.box("lip", (0.52, 0.05, 0.015), (0, -0.025, -0.17), iron, bevel=0.004),
	]
	for i, x in enumerate((-0.12, 0.12)):
		pg = L.box("page%d" % i, (0.23, 0.004, 0.3), (x, -0.009, -0.155), paper, bevel=0.001, rot=(0, (i * 2 - 1) * 1.5, 0))
		desk.append(pg)
		for j in range(5):
			desk.append(L.box("staff%d_%d" % (i, j), (0.19, 0.003, 0.006), (x, -0.012, -0.11 + j * 0.045), inkm, bevel=0.0))
	xform(desk, Matrix.Translation(desk_c) @ Matrix.Rotation(math.radians(-tilt), 4, "X"))
	parts += desk
	parts.append(rod("yoke", (0, 0, 0.98), (0, 0.02, 1.06), 0.014, iron, sides=6))
	L.join("music_stand", parts)


TUBA_BELL_TOP = 1.0
TUBA_BELL_R = 0.175


def tuba():
	"""Upright tuba about 1.0 tall, bell straight up: mouth 0.35 across (outer rim radius 0.19, opening
	radius 0.17), rim top at z 1.0, bell axis at x = +0.06, y = 0, open and deep to about z 0.62.
	Valves on the -Y side, mouthpiece sticking out to -X at about z 0.78. Origin on the ground under
	the bottom bow (the lowest point of the tuba is z = 0)."""
	brass = L.mat("brass")
	brass_d = L.mat("brass_dark", "#B88A2E")
	silver = L.mat("valve", "metal_light")
	pearl = L.mat("pearl", "cream")
	throat = L.mat("throat", "#5A4120")
	bx = 0.06
	parts = []
	# Bell: flared horn, outside up, rim, then inside down to a dark throat.
	outer = []
	for i in range(13):
		t = i / 12
		z = 0.42 + t * (TUBA_BELL_TOP - 0.42)
		r = 0.055 + 0.12 * t ** 3 + 0.01 * t
		outer.append((r, z))
	outer[-1] = (TUBA_BELL_R + 0.012, TUBA_BELL_TOP - 0.012)
	inner = []
	for i in range(12, -1, -1):
		t = i / 12
		z = 0.42 + t * (TUBA_BELL_TOP - 0.42)
		if z < 0.6:
			break
		r = 0.045 + 0.12 * t ** 3 + 0.008 * t
		inner.append((min(r, TUBA_BELL_R - 0.005), z - 0.006))
	prof = [(0.0, 0.42)] + outer + [(TUBA_BELL_R + 0.012, TUBA_BELL_TOP)] + [(TUBA_BELL_R - 0.004, TUBA_BELL_TOP)] + inner + [(0.0, inner[-1][1])]
	bell = solid_lathe("bell", prof, brass, segs=32)
	bell.location = (bx, 0, 0)
	parts.append(bell)
	parts.append(L.cyl("throat", inner[-1][0] + 0.002, 0.004, (bx, 0, inner[-1][1] + 0.002), throat, verts=24, bevel=0.0))
	parts.append(L.torus("rim", TUBA_BELL_R + 0.008, 0.012, (bx, 0, TUBA_BELL_TOP - 0.006), brass_d, major_segs=40, minor_segs=8))
	parts.append(L.torus("band", 0.072, 0.008, (bx, 0, 0.58), brass_d, major_segs=20, minor_segs=6))
	# Bottom bow: from the bell branch down round to the return branch at x = -0.12.
	bow = [(bx, 0, 0.44), (bx, 0, 0.2)]
	for a in range(0, 181, 20):
		t = math.radians(a)
		bow.append(((bx - 0.09) + 0.09 * math.cos(t), 0, 0.15 - 0.09 * math.sin(t) * 1.0))
	bow += [(bx - 0.18, 0, 0.2), (bx - 0.18, 0, 0.42)]
	pts = M.smooth_path(bow, 3)
	parts.append(L.tube_path("bow", pts, 0.055, brass, sides=16, radii=[0.055 - 0.012 * i / (len(pts) - 1) for i in range(len(pts))]))
	parts.append(L.torus("bowguard", 0.09, 0.012, (bx - 0.09, 0, 0.15), brass_d, rot=(90, 0, 0), major_segs=24, minor_segs=6,
		arc=180) if False else L.sphere("guard", 0.03, (bx - 0.09, 0, 0.045), brass_d, segs=10, rings=6))
	# Big oval wrap behind (+Y) in the XZ plane.
	wrap = L.torus("wrap", 0.17, 0.026, (bx - 0.06, 0.07, 0.6), brass, rot=(90, 0, 0), major_segs=36, minor_segs=10)
	xform([wrap], Matrix.Translation((bx - 0.06, 0.07, 0.6)) @ Matrix.Scale(1.0, 4) @ Matrix.Translation((-(bx - 0.06), -0.07, -0.6)))
	for v in wrap.data.vertices:
		v.co.z = 0.6 + (v.co.z - 0.6) * 1.35
	wrap.data.update()
	parts.append(wrap)
	# Valve block on the front of the return branch.
	vx = bx - 0.18
	for i in range(4):
		x = vx - 0.035 + i * 0.045
		y = -0.07
		parts.append(L.cyl("valve%d" % i, 0.02, 0.16, (x, y, 0.44), silver, verts=12, bevel=0.004))
		parts.append(L.cyl("vcap%d" % i, 0.024, 0.02, (x, y, 0.6), brass_d, verts=12, bevel=0.004))
		parts.append(L.cyl("vstem%d" % i, 0.006, 0.05, (x, y, 0.62), silver, verts=6, bevel=0.0))
		parts.append(L.cyl("vkey%d" % i, 0.016, 0.012, (x, y, 0.67), pearl, verts=12, bevel=0.004))
	parts.append(rod("vbar_lo", (vx - 0.06, -0.07, 0.47), (vx + 0.12, -0.07, 0.47), 0.02, brass, sides=10))
	parts.append(rod("vbar_hi", (vx - 0.06, -0.07, 0.57), (vx + 0.12, -0.07, 0.57), 0.02, brass, sides=10))
	parts.append(rod("vlink", (vx, 0, 0.42), (vx, -0.07, 0.47), 0.03, brass, sides=10))
	# Slides poking out the back and the lead pipe to the mouthpiece.
	for i, z in enumerate((0.5, 0.56)):
		parts.append(L.tube_path("slide%d" % i, M.smooth_path([(vx + 0.02 + i * 0.04, -0.07, z), (vx + 0.02 + i * 0.04, 0.05, z),
			(vx + 0.02 + i * 0.04, 0.12, z + 0.04)], 3), 0.012, brass_d, sides=8))
	lead = M.smooth_path([(vx - 0.06, -0.07, 0.57), (vx - 0.12, -0.06, 0.65), (vx - 0.16, -0.04, 0.74), (vx - 0.22, -0.03, 0.78)], 4)
	parts.append(L.tube_path("lead", lead, 0.012, brass, sides=8))
	parts.append(L.cyl("mouth", 0.012, 0.06, (vx - 0.22, -0.03, 0.78), silver, r2=0.022, verts=12, bevel=0.003, rot=(0, -90, 0)))
	H.clamp_ground(parts)
	L.join("tuba", parts)


TUBA_STAND_SEAT = 0.12


def tuba_stand():
	"""Low tuba stand: a felt-lined dish on three feet with its top at 0.12, and a post at the back (+Y)
	with a padded hook at 0.55. Stand the tuba with its origin at (0, 0.12, 0) in Godot terms (Blender
	z 0.12) on this origin; the bell rim is then at about 1.12. Origin at the centre on the ground."""
	iron = L.mat("stand_iron", "ink")
	felt = L.mat("pad_felt", "plum")
	parts = []
	parts.append(solid_lathe("dish", [(0, 0.06), (0.1, 0.06), (0.17, 0.09), (0.18, 0.11), (0.17, 0.12), (0.12, 0.105),
		(0.0, 0.1)], iron, segs=24))
	parts.append(L.cyl("felt", 0.11, 0.012, (0, 0, 0.1), felt, verts=20, bevel=0.004))
	for i in range(3):
		a = math.radians(-90 + 120 * i)
		parts.append(rod("leg%d" % i, (0.1 * math.cos(a), 0.1 * math.sin(a), 0.08), (0.3 * math.cos(a), 0.3 * math.sin(a), 0.015),
			0.016, iron, sides=8))
		parts.append(L.sphere("foot%d" % i, 0.024, (0.3 * math.cos(a), 0.3 * math.sin(a), 0.02), felt, scale=(1, 1, 0.7), segs=10,
			rings=6))
	py = 0.13
	parts.append(rod("post", (0, 0.06, 0.07), (0, py, 0.25), 0.015, iron, sides=8))
	parts.append(rod("post2", (0, py, 0.25), (0, py, 0.56), 0.015, iron, sides=8))
	hook = L.torus("hook", 0.07, 0.016, (0, py, 0.56), felt, rot=(0, 0, 0), major_segs=20, minor_segs=8, arc=180)
	xform([hook], Matrix.Translation((0, py - 0.07 * 0 , 0.56)) @ Matrix.Rotation(math.radians(180), 4, "Z") @
		Matrix.Translation((0, -py, -0.56)))
	parts.append(hook)
	L.join("tuba_stand", parts)


# ---------------------------------------------------------------- great fir and lights

TREE_H = 9.0
TREE_TIERS = 6
TREE_Z0 = 1.6
TREE_BASE_R = 2.5
TUB_H = 0.8
TUB_R = 1.0
_rng = random.Random(505)
TREE_SPEC = []
for _i in range(TREE_TIERS):
	_t = _i / TREE_TIERS
	_span = TREE_H - TREE_Z0
	_zb = TREE_Z0 + _span * _t * 0.82
	_r = TREE_BASE_R * (1.0 - _t * 0.72) * _rng.uniform(0.96, 1.04)
	_h = _span * (0.42 - _t * 0.08) if _i < TREE_TIERS - 1 else TREE_H - _zb
	TREE_SPEC.append(dict(zb=_zb, r=_r, h=_h, waves=7 + _i % 2, rot=_rng.uniform(0, TAU), srot=_rng.uniform(0, TAU)))
TIER_WAVE = 0.12


def _tier_radius(spec, phi, s):
	"""Needle surface radius of a tier at world angle phi and height fraction s (0 bottom, 1 apex)."""
	r = spec["r"]
	return (1 - s) * r * (1 + TIER_WAVE * math.sin((phi - spec["rot"]) * spec["waves"])) + s * r * 0.04


def fete_tree():
	"""Great fir, 9.0 to the tip, six snow-dusted tiers (lowest skirt at 1.6, 2.5 radius) on a trunk
	standing in a wooden tub 2.0 across and 0.8 tall. Origin at the centre of the tub on the ground.
	fete_tree_lights_* and tree_star share this origin."""
	pine_m = L.mat("pine")
	dark = L.mat("pine_dark")
	snow = L.mat("snow")
	bark = L.mat("bark")
	wood = L.mat("tub", "brick")
	wood_b = L.mat("tub_b", "#B04A37")
	hoop = L.mat("hoop", "mustard")
	parts = [L.cyl("trunk", 0.3, TREE_Z0 + 1.2, (0, 0, 0.3), bark, r2=0.22, verts=14, bevel=0.03)]
	for i, sp in enumerate(TREE_SPEC):
		cone = L.cyl("tier%d" % i, sp["r"], sp["h"], (0, 0, sp["zb"]), pine_m if i % 2 == 0 else dark, r2=sp["r"] * 0.04,
			verts=48, bevel=min(0.08, sp["r"] * 0.1), segments=2)
		L.ring_wave(cone, TIER_WAVE, sp["waves"], below_z=0.001)
		cone.rotation_euler = (0, 0, sp["rot"])
		parts.append(cone)
		f = 0.3
		rb = (sp["r"] * (1 - f) + sp["r"] * 0.04 * f) * 1.07 + 0.015
		cap = L.cyl("snow%d" % i, rb + 0.03, sp["h"] * (1 - f) + 0.09, (0, 0, sp["zb"] + sp["h"] * f), snow,
			r2=sp["r"] * 0.05 + 0.03, verts=48, bevel=min(0.05, sp["r"] * 0.06), segments=2)
		L.ring_wave(cap, 0.1, sp["waves"] + 3, below_z=0.001, outward_only=True)
		cap.rotation_euler = (0, 0, sp["srot"])
		parts.append(cap)
	# Tub: tapered staves, two hoops, a lip and a snowy top.
	n = 18
	for i in range(n):
		a = TAU * (i + 0.5) / n
		w = 2 * math.pi * TUB_R / n
		b = L.box("stave%d" % i, (w * 0.96, 0.08, TUB_H), (0, 0, 0), wood if i % 2 else wood_b, bevel=0.025, segments=2)
		xform([b], Matrix.Rotation(a + math.pi / 2, 4, "Z") @ Matrix.Translation((0, -(TUB_R - 0.04), 0))
			@ Matrix.Rotation(math.radians(-4), 4, "X"))
		for v in b.data.vertices:
			pass
		parts.append(b)
	parts.append(L.cyl("tubcore", TUB_R - 0.06, TUB_H - 0.05, (0, 0, 0), L.mat("tub_in", "wood_dark"), r2=TUB_R - 0.02, verts=n,
		bevel=0.0))
	for z, rr in ((0.14, TUB_R + 0.012), (TUB_H - 0.2, TUB_R + 0.04)):
		parts.append(L.torus("hoop%d" % int(z * 100), rr, 0.025, (0, 0, z), hoop, major_segs=36, minor_segs=6))
	parts.append(L.torus("lip", TUB_R + 0.03, 0.045, (0, 0, TUB_H), wood_b, major_segs=36, minor_segs=8))
	parts.append(M.cut_sphere("tubsnow", TUB_R, (0, 0, TUB_H - 0.06), snow, scale=(1, 1, 0.22), z_cut=0.0, keep_above=True,
		segs=28, rings=10))
	L.join("fete_tree", parts)


def _tree_lights(lit):
	wire = mat_noline("light_wire", WIRE)
	if lit:
		cols = [L.mat("bulb_%s_noline" % c, c, emission=c, emission_strength=2.5) for c in ("lamp", "mustard", "brick", "ice", "green")]
	else:
		cols = [L.mat("bulb_off_noline", BULB_OFF)]
	parts = []
	k = 0
	for ti, sp in enumerate(TREE_SPEC):
		s_top, s_bot = 0.24, 0.1
		if ti == TREE_TIERS - 1:
			s_top, s_bot = 0.34, 0.2
		r_mid = sp["r"] * (1 - (s_top + s_bot) / 2)
		nsw = max(5, round(TAU * r_mid / 1.15))
		per = 12
		pts = []
		bulbs = []
		for i in range(nsw * per + 1):
			u = (i % per) / per
			phi = TAU * i / (nsw * per)
			s = s_top - (s_top - s_bot) * math.sin(math.pi * u)
			r = _tier_radius(sp, phi, s) + 0.05
			z = sp["zb"] + sp["h"] * s - 0.03 * (1 - s)
			pts.append((r * math.cos(phi), r * math.sin(phi), z))
			if i % 3 == 1 and i < nsw * per:
				bulbs.append((r + 0.03, phi, z - 0.06))
		parts.append(L.tube_path("wire%d" % ti, pts, 0.016, wire, sides=6))
		for r, phi, z in bulbs:
			parts.append(ell("bulb%d" % k, (r * math.cos(phi), r * math.sin(phi), z), (0.06, 0.06, 0.08), cols[k % len(cols)],
				segs=8, rings=6))
			k += 1
	return parts


def fete_tree_lights_off():
	"""Strings of bulbs swagged round each tier of fete_tree, unlit (dull grey). Same origin as the tree."""
	L.join("fete_tree_lights_off", _tree_lights(False))


def fete_tree_lights_on():
	"""As fete_tree_lights_off but lit: emissive lamp-glow, mustard, brick, ice and green bulbs."""
	L.join("fete_tree_lights_on", _tree_lights(True))


def tree_star():
	"""Five-pointed star for the top of fete_tree, same origin as the tree: centre at z 9.45, 1.0 across,
	facing -Y, on a short stem down into the tip."""
	gold = L.mat("star", "mustard", emission="lamp", emission_strength=0.4)
	rim = L.mat("star_rim", "brass")
	zc = TREE_H + 0.45
	s = L.prism("star", star_pts(0.5, 0.21), 0.12, 0.0, gold, bevel=0.03)
	s2 = L.prism("star_in", star_pts(0.3, 0.13), 0.16, 0.0, rim, bevel=0.02)
	xform([s, s2], Matrix.Translation((0, 0, zc)))
	parts = [s, s2, rod("stem", (0, 0, TREE_H - 0.3), (0, 0, zc - 0.1), 0.04, rim, sides=8)]
	L.join("tree_star", parts)


# ---------------------------------------------------------------- switch box and lever

SWITCH_PIVOT = (0.0, -0.13, 0.7)


def switch_box():
	"""Weatherproof switch box on a post: box 0.34 wide x 0.2 deep, z 0.55..0.85, front at y -0.1, with a
	lever boss on the front. The lever (switch_lever) pivots at (0, -0.13, 0.7) Blender, i.e. Godot
	(0, 0.7, 0.13). OFF is marked at the top, ON (green) at the bottom. A cable runs down the back of the
	post towards the tree. Origin at the foot of the post."""
	box_m = L.mat("switch_box", "teal")
	dark = L.mat("switch_dark", "#235C74")
	iron = L.mat("iron", "ink")
	parts = [
		L.box("post", (0.1, 0.1, 0.6), (0, 0.02, 0), L.mat("wood_dark"), bevel=0.02),
		L.box("foot", (0.18, 0.18, 0.06), (0, 0.02, 0), L.mat("wood_dark"), bevel=0.02),
		L.box("box", (0.34, 0.2, 0.3), (0, 0, 0.55), box_m, bevel=0.025),
		L.box("lid", (0.38, 0.24, 0.04), (0, 0.0, 0.85), dark, bevel=0.015),
		L.box("plate", (0.22, 0.012, 0.24), (0, -0.104, 0.58), L.mat("switch_plate", "cream"), bevel=0.005),
		L.cyl("boss", 0.035, 0.025, (0, -0.1, 0.7), iron, verts=14, bevel=0.006, rot=(90, 0, 0)),
		ell("lidsnow", (0, 0, 0.9), (0.17, 0.1, 0.03), L.mat("snow"), segs=14, rings=6),
	]
	parts[-2].location = (0, -0.1, 0.7)
	parts.append(L.text("off", "OFF", 0.045, (0, -0.112, 0.8), mat_noline("lbl_ink", "ink"), depth=0.002))
	parts.append(L.text("on", "ON", 0.045, (0, -0.112, 0.6), mat_noline("lbl_green", "green"), depth=0.002))
	parts.append(L.tube_path("cable", M.smooth_path([(0.08, 0.1, 0.6), (0.06, 0.09, 0.3), (0.05, 0.1, 0.03), (0.0, 0.3, 0.02),
		(-0.1, 0.6, 0.02)], 4), 0.015, iron, sides=6))
	L.join("switch_box", parts)


def switch_lever():
	"""The switch box's lever: a 0.2 arm with a brick-red knob, built pointing straight up (OFF).
	Origin at the pivot, the hinge axis is X. Godot: rotate about local X by +150 degrees to swing
	it forward and down to ON."""
	iron = L.mat("iron", "ink")
	parts = [
		L.cyl("hub", 0.028, 0.03, (-0.015, 0, 0), iron, verts=12, bevel=0.006, rot=(0, 90, 0)),
		rod("arm", (0, 0, 0), (0, 0, 0.17), 0.012, L.mat("lever", "metal_light"), sides=8),
		L.sphere("knob", 0.032, (0, 0, 0.19), L.mat("knob", "brick"), scale=(1, 1, 1.2), segs=14, rings=8),
	]
	parts[0].location = (-0.015, 0, 0)
	L.join("switch_lever", parts)


# ---------------------------------------------------------------- mayor's dais

DAIS_W, DAIS_D, DAIS_H = 4.0, 3.0, 0.3


def dais():
	"""Mayor's platform 4.0 (x) x 3.0 (y), deck top at 0.3, with a full-width step (top 0.15, 0.4 deep)
	along the front (-Y), so the front edge of the step is at y -1.9. Teal skirting with mustard swags,
	plum carpet down the middle. Origin at the centre of the platform (not the step) on the ground."""
	deck = L.mat("deck", "wood")
	deck_l = L.mat("deck_l", "wood_light")
	skirt = L.mat("skirt_felt", "teal")
	swag = L.mat("swag_felt", "mustard")
	carpet = L.mat("carpet_felt", "plum")
	hx, hy = DAIS_W / 2, DAIS_D / 2
	parts = [L.box("body", (DAIS_W - 0.06, DAIS_D - 0.06, DAIS_H - 0.05), (0, 0, 0), skirt, bevel=0.02)]
	n = 10
	w = DAIS_D / n
	for i in range(n):
		y = -hy + w * (i + 0.5)
		parts.append(L.box("board%d" % i, (DAIS_W, w - 0.01, 0.05), (0, y, DAIS_H - 0.05), deck if i % 2 else deck_l, bevel=0.012,
			segments=2))
	parts.append(L.box("step", (DAIS_W, 0.42, 0.15), (0, -hy - 0.19, 0), L.mat("step", "wood_dark"), bevel=0.02))
	parts.append(L.box("carpet", (1.1, DAIS_D - 0.2, 0.012), (0, 0.05, DAIS_H), carpet, bevel=0.004))
	parts.append(L.box("carpet_s", (1.1, 0.36, 0.012), (0, -hy - 0.18, 0.15), carpet, bevel=0.004))
	# Swags on front and sides (the back is left plain).
	def swags(prefix, a0, a1, fixed, axis, sign):
		count = max(2, round((a1 - a0) / 0.8))
		seg = (a1 - a0) / count
		for i in range(count):
			pts = []
			for j in range(9):
				t = j / 8
				a = a0 + seg * (i + t)
				z = DAIS_H - 0.07 - 0.12 * math.sin(math.pi * t)
				pts.append((a, fixed, z) if axis == "x" else (fixed, a, z))
			parts.append(L.tube_path("%s%d" % (prefix, i), pts, 0.025, swag, sides=8))
			a = a0 + seg * i
			p = (a, fixed + sign * 0.01, DAIS_H - 0.07) if axis == "x" else (fixed + sign * 0.01, a, DAIS_H - 0.07)
			parts.append(L.sphere("%sk%d" % (prefix, i), 0.04, p, swag, segs=10, rings=6))
	swags("sf", -hx + 0.05, hx - 0.05, -hy + 0.02, "x", -1)
	swags("sl", -hy + 0.05, hy - 0.05, -hx + 0.02, "y", -1)
	swags("sr", -hy + 0.05, hy - 0.05, hx - 0.02, "y", 1)
	L.join("dais", parts)


def _lect_z(y):
	"""Underside of the lectern's sloping desk at depth y."""
	return 1.1 - (y - 0.02) * math.tan(math.radians(20)) - 0.045


def lectern():
	"""Wooden lectern 1.15 tall. The speaker stands on the +Y side; the reading desk slopes down towards
	them at 20 degrees, 0.56 wide x 0.42 deep, its centre at (0, 0.02, 1.1) with a ledge at the low (+Y)
	edge. The front (-Y) panel carries a mustard town crest. Origin at the centre of the base."""
	wood = L.mat("wood")
	dark = L.mat("wood_dark")
	light = L.mat("wood_light")
	parts = [
		L.box("base", (0.6, 0.5, 0.08), (0, 0, 0), dark, bevel=0.025),
		H.yz_prism("body", [(-0.17, 0.08), (0.17, 0.08), (0.17, _lect_z(0.17)), (-0.17, _lect_z(-0.17))], 0.46, 0.0, wood, bevel=0.03),
		L.box("panel", (0.34, 0.02, 0.6), (0, -0.175, 0.24), light, bevel=0.012),
	]
	crest = L.prism("crest", [(-0.08, 0.12), (0.08, 0.12), (0.08, 0.0), (0.0, -0.1), (-0.08, 0.0)], 0.02, 0.0,
		L.mat("crest", "mustard"), bevel=0.006)
	xform([crest], Matrix.Translation((0, -0.19, 0.6)))
	parts.append(crest)
	parts.append(L.text("crest_txt", "5", 0.1, (0, -0.202, 0.61), mat_noline("crest_ink", "plum"), depth=0.003))
	tilt = 20
	top = [
		L.box("desk", (0.56, 0.42, 0.04), (0, 0, -0.04), light, bevel=0.012),
		L.box("ledge", (0.56, 0.03, 0.05), (0, 0.2, -0.005), dark, bevel=0.008),
	]
	xform(top, Matrix.Translation((0, 0.02, 1.1)) @ Matrix.Rotation(math.radians(-tilt), 4, "X"))
	parts += top
	parts.append(H.yz_prism("cheek_l", [(-0.17, 0.98), (0.17, 0.98), (0.17, 1.03), (-0.17, 1.15)], 0.03, -0.215, dark, bevel=0.008))
	parts.append(H.yz_prism("cheek_r", [(-0.17, 0.98), (0.17, 0.98), (0.17, 1.03), (-0.17, 1.15)], 0.03, 0.215, dark, bevel=0.008))
	L.join("fete_lectern", parts)


def speech_notes():
	"""Sheaf of six cream pages, 0.3 x 0.21, slightly fanned, held by a brick-red clip, typed lines on
	the top page. Lying flat; origin at the centre of its bounding box (about 0.03 thick)."""
	paper = L.mat("paper", "cream")
	paper_b = L.mat("paper_b", "white")
	inkm = mat_noline("type_ink", "ink")
	parts = []
	for i in range(6):
		a = (i - 2.5) * 2.2
		parts.append(L.box("page%d" % i, (0.21, 0.3, 0.003), (0.004 * (i - 2.5), 0.003 * (i % 3), i * 0.0035), paper if i % 2 else paper_b,
			bevel=0.001, segments=1, rot=(0, 0, a)))
	top_z = 6 * 0.0035
	for j in range(11):
		w = 0.15 if j % 4 != 3 else 0.09
		parts.append(L.box("line%d" % j, (w, 0.006, 0.0015), (-0.015 + (w - 0.15) / 2, 0.1 - j * 0.02, top_z - 0.0005), inkm,
			bevel=0.0, rot=(0, 0, 2.2 * 2.5)))
	parts.append(L.box("clip", (0.05, 0.04, 0.012), (0, 0.13, top_z - 0.002), L.mat("clip", "brick"), bevel=0.004))
	parts.append(L.box("clip_b", (0.05, 0.03, 0.006), (0, 0.135, -0.004), L.mat("clip", "brick"), bevel=0.002))
	ob = L.join("speech_notes", parts)
	recentre(ob)


def scissors():
	"""Giant ceremonial scissors 1.1 long, lying flat along X: gold blades (tips at +X), brick-red handle
	loops at -X side by side in Y, a mustard bow on the pivot. About 0.34 wide, 0.06 thick. Origin at the
	centre of the bounding box."""
	gold = L.mat("blade", "brass")
	gold_d = L.mat("blade_edge", "#B88A2E")
	red = L.mat("handle", "brick")
	bow = L.mat("bow", "mustard")
	parts = []
	for side, z in ((1, 0.011), (-1, -0.011)):
		ang = side * 1.5
		pts = [(-0.06, 0.03), (0.0, 0.045), (0.25, 0.04), (0.5, 0.022), (0.62, 0.006), (0.65, 0.0), (0.5, -0.012), (0.25, -0.022),
			(0.0, -0.03), (-0.06, -0.025)]
		pts = [(x, side * y * 1.4) for x, y in pts]
		b = xy_prism("blade%d" % side, pts, 0.02, z - 0.01, gold, bevel=0.006)
		xform([b], Matrix.Rotation(math.radians(ang), 4, "Z"))
		parts.append(b)
		edge = rod("ridge%d" % side, (0.03, side * 0.012, z + side * 0.01), (0.52, side * 0.006, z + side * 0.01), 0.005, gold_d, sides=6)
		xform([edge], Matrix.Rotation(math.radians(ang), 4, "Z"))
		parts.append(edge)
		# Shank and loop handle on the opposite side.
		sy = -side * 0.085
		shank = M.smooth_path([(-0.04, -side * 0.005, z), (-0.14, sy * 0.5, z), (-0.23, sy * 0.9, z)], 4)
		parts.append(L.tube_path("shank%d" % side, shank, 0.024, red, sides=10))
		loop = L.torus("loop%d" % side, 0.085, 0.024, (0, 0, 0), red, major_segs=28, minor_segs=10)
		xform([loop], Matrix.Translation((-0.33, sy, z)) @ Matrix.Scale(1.0, 4) @ Matrix.Diagonal((1.3, 0.85, 1.0, 1.0)))
		parts.append(loop)
	parts.append(L.cyl("pivot", 0.03, 0.06, (0, 0, -0.03), L.mat("pivot", "mustard"), verts=16, bevel=0.008))
	for s in (-1, 1):
		parts.append(ell("bowloop%d" % s, (-0.03, s * 0.06, 0.035), (0.04, 0.06, 0.015), bow, rot=(0, 0, s * 20), segs=12, rings=6))
		parts.append(ribbon_strip("bowtail%d" % s, [(-0.04, 0.0, 0.035), (-0.1, s * 0.03, 0.03), (-0.16, s * 0.05, 0.028)],
			(0, 0, 1), 0.012, 0.025, bow) if False else
			L.box("bowtail%d" % s, (0.14, 0.03, 0.008), (-0.1, s * 0.03, 0.026), bow, bevel=0.003, rot=(0, 0, s * 20)))
	parts.append(L.sphere("bowknot", 0.025, (-0.03, 0, 0.038), bow, scale=(1, 1, 0.6), segs=10, rings=6))
	ob = L.join("scissors", parts)
	recentre(ob)


def scissors_stand():
	"""Display stand for the scissors: a small turned-leg table 1.0 x 0.4 with a plum velvet cushion,
	mustard piping and corner tassels. Cushion top at 0.5. Origin at the centre on the ground."""
	wood = L.mat("wood")
	dark = L.mat("wood_dark")
	velvet = L.mat("cushion_felt", "plum")
	gold = L.mat("tassel", "mustard")
	parts = [L.box("top", (1.0, 0.42, 0.05), (0, 0, 0.33), wood, bevel=0.015),
		L.box("apron", (0.9, 0.34, 0.08), (0, 0, 0.26), dark, bevel=0.012)]
	for sx in (-1, 1):
		for sy in (-1, 1):
			x, y = sx * 0.43, sy * 0.15
			parts.append(solid_lathe("leg%d%d" % (sx, sy), [(0, 0), (0.03, 0), (0.035, 0.03), (0.022, 0.08), (0.028, 0.16),
				(0.022, 0.24), (0.03, 0.3), (0.03, 0.33), (0, 0.33)], dark, segs=12))
			parts[-1].location = (x, y, 0)
	cush = L.box("cushion", (1.0, 0.4, 0.14), (0, 0, 0.36), velvet, bevel=0.06, segments=4)
	parts.append(cush)
	for sx in (-1, 1):
		parts.append(rod("pipe_x%d" % sx, (-0.47, sx * 0.2, 0.43), (0.47, sx * 0.2, 0.43), 0.011, gold, sides=6))
		parts.append(rod("pipe_y%d" % sx, (sx * 0.5, -0.17, 0.43), (sx * 0.5, 0.17, 0.43), 0.011, gold, sides=6))
		for sy in (-1, 1):
			x, y = sx * 0.49, sy * 0.19
			parts.append(L.sphere("tknot%d%d" % (sx, sy), 0.018, (x, y, 0.42), gold, segs=8, rings=6))
			parts.append(L.cyl("tassel%d%d" % (sx, sy), 0.012, 0.09, (x + sx * 0.01, y + sy * 0.01, 0.33), gold, r2=0.006, verts=8,
				bevel=0.003, rot=(0, 0, 0)))
			parts[-1].scale = (1, 1, 1)
	# Gentle dip where the scissors lie.
	L.join("scissors_stand", parts)


# ---------------------------------------------------------------- ribbon

RIBBON_Z = 1.0
RIBBON_W = 0.1


def ribbon_post():
	"""Brass-topped ribbon post 1.1 tall on a weighted round base; the ribbon ring is at z 1.0. Origin at
	the centre of the base on the ground."""
	ink = L.mat("post_ink", "ink")
	brass = L.mat("brass")
	parts = [
		solid_lathe("base", [(0, 0), (0.17, 0), (0.18, 0.02), (0.15, 0.05), (0.06, 0.08), (0.04, 0.1), (0, 0.1)], ink, segs=24),
		L.cyl("pole", 0.025, 0.95, (0, 0, 0.08), ink, verts=12, bevel=0.005),
		L.cyl("collar", 0.04, 0.05, (0, 0, RIBBON_Z - 0.03), brass, verts=14, bevel=0.01),
		L.torus("ring", 0.045, 0.01, (0, 0, RIBBON_Z), brass, major_segs=16, minor_segs=6),
		L.sphere("knob", 0.055, (0, 0, 1.06), brass, segs=16, rings=10),
		ell("knobsnow", (0, 0, 1.105), (0.035, 0.035, 0.015), L.mat("snow"), segs=10, rings=6),
	]
	L.join("ribbon_post", parts)


def _bow(parts, c, mat_r):
	"""Ribbon bow centred on c (two loops in the XZ plane and two tails), facing -Y."""
	cx, cy, cz = c
	for s in (-1, 1):
		pts = []
		for i in range(17):
			a = TAU * i / 16
			pts.append((cx + s * (0.12 + 0.1 * math.cos(a + math.pi)), cy - 0.01, cz + 0.06 * math.sin(a) + 0.02))
		parts.append(ribbon_strip("bowloop%d" % s, pts, (0, 1, 0), 0.07, 0.008, mat_r))
		tail = [(cx + s * 0.02, cy - 0.015, cz), (cx + s * 0.06, cy - 0.02, cz - 0.1), (cx + s * 0.08, cy - 0.02, cz - 0.22)]
		parts.append(ribbon_strip("bowtail%d" % s, M.smooth_path(tail, 3), (0, 1, 0), 0.07, 0.008, mat_r))
	parts.append(L.sphere("knot", 0.04, (cx, cy - 0.02, cz + 0.005), mat_r, scale=(0.9, 0.5, 1.0), segs=12, rings=8))


def ribbon():
	"""The ceremonial ribbon, whole: a 0.1 wide brick-red band at z 1.0 tied to posts at x = -2 and +2
	(ends wrap round the post rings), sagging 0.05 in the middle, with a big bow at x = 0. Origin on
	the ground midway between the posts."""
	red = L.mat("ribbon", "brick")
	pts = []
	for i in range(33):
		x = -1.96 + 3.92 * i / 32
		pts.append((x, 0, RIBBON_Z - 0.05 * (1 - (x / 1.96) ** 2)))
	parts = [ribbon_strip("band", pts, (0, 0, 1), RIBBON_W, 0.008, red)]
	for s in (-1, 1):
		parts.append(L.torus("tie%d" % s, 0.035, 0.012, (s * 2.0, 0, RIBBON_Z), red, rot=(0, 0, 0), major_segs=14, minor_segs=6))
	_bow(parts, (0, 0, RIBBON_Z - 0.05), red)
	L.join("ribbon", parts)


def _cut_half(side):
	"""Half of the cut ribbon hanging from the post at x = side * 2 and trailing on the ground."""
	red = L.mat("ribbon", "brick")
	x0 = side * 2.0
	pts = [(x0 - side * 0.04, -0.03, RIBBON_Z), (x0 - side * 0.09, -0.05, RIBBON_Z - 0.12), (x0 - side * 0.1, -0.06, RIBBON_Z - 0.4),
		(x0 - side * 0.08, -0.07, 0.4), (x0 - side * 0.1, -0.1, 0.08), (x0 - side * 0.2, -0.16, 0.006), (x0 - side * 0.45, -0.2, 0.006),
		(x0 - side * 0.7, -0.14, 0.006), (x0 - side * 0.9, -0.17, 0.006)]
	path = M.smooth_path(pts, 4)
	# Width runs along X when hanging (faces the viewer) and turns to lie flat on the ground.
	dirs = []
	for p in path:
		dirs.append((1, 0, 0) if p[2] > 0.1 else (0, 1, 0))
	parts = [ribbon_strip("half", path, dirs, RIBBON_W, 0.008, red)]
	for i, p in enumerate(path):
		if p[2] < 0.03:
			v = parts[0]
	parts.append(L.torus("tie", 0.035, 0.012, (x0, 0, RIBBON_Z), red, major_segs=14, minor_segs=6))
	# The cut end: a little V notch is too fine to see, so finish with a flat stub.
	if side > 0:
		bow = []
		_bow(bow, (0, 0, 0), red)
		xform(bow, Matrix.Translation((x0 - side * 1.0, -0.25, 0.012)) @ Matrix.Rotation(math.radians(-90), 4, "X")
			@ Matrix.Rotation(math.radians(12), 4, "Y"))
		parts += bow
	H.clamp_ground(parts, 0.002)
	return parts


def ribbon_cut_left():
	"""Left half of the cut ribbon hanging limp from the post at x = -2 and trailing on the ground
	towards the middle (to about x -1.1, slightly in front, y up to -0.2). Same origin as ribbon."""
	L.join("ribbon_cut_left", _cut_half(-1))


def ribbon_cut_right():
	"""Right half, hanging from the post at x = +2, with the fallen bow lying flat near x +1.0, y -0.25.
	Same origin as ribbon."""
	L.join("ribbon_cut_right", _cut_half(1))


# ---------------------------------------------------------------- tables and cakes

TABLE_TOP = 0.75


def trestle_table():
	"""Trestle table 2.4 x 0.8 with a cream cloth (brick hem) whose top is at 0.75 and which drops 0.35
	on every side; trestle legs show below. Origin at the centre on the ground."""
	wood = L.mat("wood")
	dark = L.mat("wood_dark")
	cloth = L.mat("cloth_felt", "cream")
	hem = L.mat("hem_felt", "brick")
	W, D = 2.4, 0.8
	parts = [L.box("board", (W - 0.02, D - 0.02, 0.04), (0, 0, TABLE_TOP - 0.052), wood, bevel=0.012)]
	for sx in (-1, 1):
		x = sx * 0.95
		for sy in (-1, 1):
			parts.append(rod("leg%d%d" % (sx, sy), (x, sy * 0.33, 0.0), (x, sy * 0.12, TABLE_TOP - 0.05), 0.03, dark, sides=8))
		parts.append(L.box("bar%d" % sx, (0.06, 0.7, 0.06), (x, 0, TABLE_TOP - 0.11), dark, bevel=0.015))
		parts.append(rod("brace%d" % sx, (x, -0.26, 0.2), (x, 0.26, 0.2), 0.02, dark, sides=6))
	parts.append(rod("stretch", (-0.95, 0, 0.2), (0.95, 0, 0.2), 0.022, dark, sides=6))
	drop = 0.35
	parts.append(L.box("cloth_top", (W + 0.04, D + 0.04, 0.012), (0, 0, TABLE_TOP - 0.012), cloth, bevel=0.005))
	def pleats(name, a0, a1, fixed, axis, sign):
		"""Gently folded drop of cloth along one side; folds grow towards the hem."""
		n = max(4, int((a1 - a0) / 0.04))
		for nm, zc, wd, th, m, out in (("drape", TABLE_TOP - drop / 2 - 0.006, drop, 0.012, cloth, 0.0),
				("hem", TABLE_TOP - drop + 0.03, 0.05, 0.016, hem, 0.004)):
			pts = []
			for i in range(n + 1):
				a = a0 + (a1 - a0) * i / n
				o = fixed + sign * (0.018 + out + 0.014 * (0.5 + 0.5 * math.sin(a * TAU / 0.3)))
				pts.append((a, o, zc) if axis == "x" else (o, a, zc))
			parts.append(ribbon_strip("%s_%s" % (nm, name), pts, (0, 0, 1), wd, th, m))
	for sy in (-1, 1):
		pleats("y%d" % sy, -W / 2 - 0.03, W / 2 + 0.03, sy * D / 2, "x", sy)
	for sx in (-1, 1):
		pleats("x%d" % sx, -D / 2 - 0.03, D / 2 + 0.03, sx * W / 2, "y", sx)
	L.join("trestle_table", parts)


def _plate(parts, r, foot=0.0):
	china = L.mat("china", "white")
	rim = L.mat("china_rim", "teal")
	if foot:
		parts.append(solid_lathe("pedestal", [(0, 0), (r * 0.5, 0), (r * 0.5, 0.012), (r * 0.18, foot * 0.5), (r * 0.16, foot), (0, foot)],
			china, segs=28))
	parts.append(solid_lathe("plate", [(0, foot), (r * 0.6, foot), (r, foot + 0.018), (r, foot + 0.026), (r * 0.62, foot + 0.014),
		(0, foot + 0.014)], china, segs=32))
	parts.append(L.torus("plate_rim", r - 0.005, 0.004, (0, 0, foot + 0.024), rim, major_segs=32, minor_segs=4))
	return foot + 0.014


def cake_grand():
	"""Three-tier iced cake on a footed stand: tiers of radius 0.21, 0.15 and 0.095, plum piping, teal
	ribbons, holly and berries on top. About 0.46 across and 0.62 tall. Origin at the centre of the base."""
	icing = L.mat("icing", "white")
	pipe = L.mat("piping", "plum")
	band = L.mat("cake_ribbon", "teal")
	berry = L.mat("berry", "brick")
	leaf = L.mat("holly", "pine")
	parts = []
	z = _plate(parts, 0.23, foot=0.08)
	for i, (r, h) in enumerate(((0.21, 0.15), (0.15, 0.13), (0.095, 0.11))):
		parts.append(L.cyl("tier%d" % i, r, h, (0, 0, z), icing, verts=32, bevel=0.02, segments=3))
		parts.append(L.cyl("band%d" % i, r + 0.003, 0.025, (0, 0, z + h * 0.25), band, verts=32, bevel=0.004))
		parts.append(L.torus("pipe%d" % i, r - 0.003, 0.012, (0, 0, z + 0.006), pipe, major_segs=32, minor_segs=6))
		n = int(TAU * r / 0.05)
		for k in range(n):
			a = TAU * k / n
			parts.append(L.sphere("drop%d_%d" % (i, k), 0.011, ((r - 0.004) * math.cos(a), (r - 0.004) * math.sin(a), z + h - 0.012), pipe,
				segs=8, rings=5))
		z += h
	for k in range(3):
		a = TAU * k / 3
		parts.append(ell("leaf%d" % k, (0.04 * math.cos(a), 0.04 * math.sin(a), z + 0.012), (0.05, 0.02, 0.008), leaf,
			rot=(0, 0, math.degrees(a)), segs=10, rings=6))
	for k in range(3):
		a = TAU * k / 3 + 0.9
		parts.append(L.sphere("berry%d" % k, 0.018, (0.018 * math.cos(a), 0.018 * math.sin(a), z + 0.025), berry, segs=10, rings=6))
	L.join("cake_grand", parts)


def cake_plain():
	"""Plain two-layer sponge, radius 0.15, with a cream and jam filling and a sugar-dusted top, on a
	plate 0.36 across. About 0.14 tall. Origin at the centre of the base."""
	sponge = L.mat("sponge", SPONGE)
	cream = L.mat("filling", "cream")
	jam = L.mat("jam", "brick")
	sugar = L.mat("sugar", "white")
	parts = []
	z = _plate(parts, 0.18)
	parts.append(L.cyl("lower", 0.15, 0.05, (0, 0, z), sponge, verts=32, bevel=0.012))
	parts.append(L.cyl("jam", 0.146, 0.008, (0, 0, z + 0.05), jam, verts=32, bevel=0.003))
	parts.append(L.cyl("cream", 0.147, 0.012, (0, 0, z + 0.058), cream, verts=32, bevel=0.005))
	parts.append(L.cyl("upper", 0.15, 0.05, (0, 0, z + 0.07), sponge, verts=32, bevel=0.015))
	parts.append(L.cyl("sugar", 0.13, 0.004, (0, 0, z + 0.12), sugar, verts=32, bevel=0.002))
	L.join("cake_plain", parts)


def cake_burnt():
	"""The burnt cake: sunken in the middle, charred black-brown with cracks and a lopsided rim, on the
	same kind of plate as cake_plain. About 0.3 across and 0.09 tall. Origin at the centre of the base."""
	char = L.mat("charred", CHAR)
	char_d = L.mat("charred_dark", "#241A18")
	crust = L.mat("crust", "#6B4A35")
	parts = []
	z = _plate(parts, 0.18)
	body = solid_lathe("body", [(0, z), (0.14, z), (0.15, z + 0.03), (0.145, z + 0.065), (0.13, z + 0.085), (0.11, z + 0.08),
		(0.07, z + 0.04), (0.03, z + 0.018), (0.0, z + 0.015)], char, segs=36)
	for v in body.data.vertices:
		a = math.atan2(v.co.y, v.co.x)
		if v.co.z > z + 0.02:
			v.co.z -= 0.022 * (0.5 + 0.5 * math.sin(a + 0.6)) * (v.co.z - z) / 0.08
	body.data.update()
	L.displace(body, 0.008, scale=30.0, seed=3)
	for v in body.data.vertices:
		v.co.z = max(v.co.z, z)
	parts.append(body)
	parts.append(solid_lathe("crust", [(0.1, z + 0.002), (0.153, z + 0.002), (0.155, z + 0.022), (0.1, z + 0.022)], crust, segs=36))
	for i, (a, l) in enumerate(((0.3, 0.07), (2.2, 0.06), (4.0, 0.08))):
		parts.append(L.box("crack%d" % i, (l, 0.008, 0.01), (0.1 * math.cos(a), 0.1 * math.sin(a), z + 0.055), char_d, bevel=0.003,
			rot=(0, 0, math.degrees(a) + 90)))
	for i in range(5):
		a = TAU * i / 5 + 0.4
		parts.append(ell("lump%d" % i, (0.12 * math.cos(a), 0.12 * math.sin(a), z + 0.075 - 0.01 * (i % 2)), (0.025, 0.02, 0.012),
			char_d, rot=(0, 0, math.degrees(a)), segs=8, rings=5))
	L.join("cake_burnt", parts)


def rosette():
	"""First-prize rosette lying flat: pleated teal ring 0.22 across, mustard inner pleat, cream centre
	reading 1st, two teal tails to -Y. About 0.22 x 0.27 x 0.025. Origin at the centre of the bounding box."""
	teal = L.mat("rosette", "teal")
	gold = L.mat("rosette_in", "mustard")
	centre = L.mat("rosette_c", "cream")
	parts = []
	for s in (-1, 1):
		tail = xy_prism("tail%d" % s, [(-0.022, 0.0), (0.022, 0.0), (0.024, -0.15), (0.0, -0.13), (-0.024, -0.15)], 0.004, 0.0, teal,
			bevel=0.0015)
		xform([tail], Matrix.Rotation(math.radians(s * 14), 4, "Z"))
		parts.append(tail)
	parts.append(wave_disc("pleat", 0.105, 0.008, 0.004, teal, 18, 0.06))
	parts.append(wave_disc("pleat_in", 0.072, 0.008, 0.011, gold, 14, 0.07))
	parts.append(L.cyl("centre", 0.045, 0.008, (0, 0, 0.017), centre, verts=28, bevel=0.003))
	parts.append(L.text("first", "1st", 0.035, (0, 0, 0.0255), mat_noline("rosette_ink", "ink"), depth=0.0015, rot=(0, 0, 0)))
	ob = L.join("rosette", parts)
	recentre(ob)


def marrow():
	"""Prize marrow 0.5 long along X (stalk end at -X), up to 0.11 radius, striped pine and green.
	Origin at its centre of mass."""
	dark = L.mat("marrow", "pine")
	light = L.mat("marrow_stripe", "#7DB55F")
	stalk = L.mat("stalk", "#8A7A45")
	prof = [(0, 0)]
	for i in range(1, 16):
		t = i / 16
		r = 0.105 * math.sin(math.pi * t) ** 0.7 * (0.82 + 0.18 * t)
		prof.append((r, t * 0.5))
	prof.append((0, 0.5))
	body = solid_lathe("body", prof, dark, segs=24)
	body.data.materials.append(light)
	for p in body.data.polygons:
		c = p.center
		a = math.atan2(c.y, c.x)
		k = int(((a + math.pi) / TAU) * 24)
		p.material_index = 1 if k % 3 == 0 else 0
	parts = [body, L.cyl("stalk", 0.018, 0.05, (0, 0, -0.04), stalk, r2=0.024, verts=10, bevel=0.005),
		L.cyl("stalkend", 0.03, 0.012, (0, 0, -0.048), stalk, verts=10, bevel=0.004)]
	xform(parts, Matrix.Translation((-0.25, 0, 0.105)) @ Matrix.Rotation(math.radians(90), 4, "Y") @
		Matrix.Translation((0, 0, 0)))
	ob = L.join("marrow", parts)
	recentre(ob, centre_of_mass([ob]))


# ---------------------------------------------------------------- tombola

def tombola_stall():
	"""Open-fronted tombola stall, 2.8 wide (x) x 1.8 deep (y), customer side at -Y. Counter across the
	front (top 0.85, y -0.9..-0.5), back wall with two prize shelves (tops at 0.95 and 1.4, y 0.65..0.9),
	open sides for the keeper to walk in. Mustard-and-white striped awning, front edge at about 2.25,
	with a plum TOMBOLA board. Origin at the centre of the footprint."""
	wood = L.mat("wood")
	dark = L.mat("wood_dark")
	light = L.mat("wood_light")
	awn = L.mat("awning_mustard", "mustard")
	stripe = L.mat("awning_stripe", "white")
	snow = L.mat("snow")
	parts = []
	px, fy, by = 1.35, -0.85, 0.85
	for sx in (-1, 1):
		parts.append(L.box("fpost%d" % sx, (0.1, 0.1, 2.3), (sx * px, fy, 0), dark, bevel=0.025))
		parts.append(L.box("bpost%d" % sx, (0.1, 0.1, 2.6), (sx * px, by, 0), dark, bevel=0.025))
		parts.append(rod("rafter%d" % sx, (sx * px, fy, 2.25), (sx * px, by, 2.55), 0.04, dark))
	parts.append(L.box("frail", (2.8, 0.1, 0.1), (0, fy, 2.16), dark, bevel=0.025))
	parts.append(L.box("brail", (2.8, 0.1, 0.1), (0, by, 2.45), dark, bevel=0.025))
	# Counter.
	for i in range(3):
		parts.append(L.box("front%d" % i, (2.5, 0.05, 0.255), (0, -0.88, 0.03 + i * 0.265), (wood, light, wood)[i], bevel=0.02))
	parts.append(L.box("ctop", (2.6, 0.44, 0.06), (0, -0.7, 0.79), light, bevel=0.025))
	for sx in (-1, 1):
		parts.append(L.box("cside%d" % sx, (0.05, 0.36, 0.78), (sx * 1.22, -0.7, 0.03), wood, bevel=0.02))
	# Back wall and shelves.
	parts += H.planks("back", -1.3, 1.3, by + 0.02, 0.0, 2.0, thick=0.06, width=0.26)
	for z in (0.95, 1.4):
		parts.append(L.box("shelf%d" % int(z * 100), (2.5, 0.25, 0.04), (0, 0.775, z - 0.04), light, bevel=0.012))
		for sx in (-1, 0, 1):
			parts.append(rod("bracket%d_%d" % (sx, int(z * 100)), (sx * 1.1, 0.68, z - 0.04), (sx * 1.1, 0.84, z - 0.2), 0.02, dark, sides=6))
	parts.append(L.box("lowshelf", (2.5, 0.3, 0.04), (0, 0.72, 0.4), dark, bevel=0.012))
	# Awning.
	n, width = 14, 3.0
	w = width / n
	z_f, z_b = 2.3, 2.62
	length = math.hypot(z_b - z_f, by - fy + 0.3)
	slope = math.degrees(math.atan2(z_b - z_f, by - fy + 0.3))
	yc = (fy - 0.3 + by) / 2
	for i in range(n):
		m = awn if i % 2 == 0 else stripe
		x = -width / 2 + w * (i + 0.5)
		parts.append(L.box("awn%d" % i, (w + 0.002, length, 0.05), (x, yc, (z_f + z_b) / 2 - 0.02), m, bevel=0.012, rot=(slope, 0, 0)))
		flap = L.cyl("flap%d" % i, w / 2, 0.04, (x, fy - 0.3 + 0.0, z_f - 0.02), m, verts=20, bevel=0.01, rot=(90, 0, 0))
		for v in flap.data.vertices:
			v.co.y = min(v.co.y, 0.0)
			v.co.y *= 0.62
		flap.data.update()
		parts.append(flap)
	parts.append(L.box("snowcap", (2.7, 1.2, 0.08), (0, yc + 0.25, (z_f + z_b) / 2 + 0.07), snow, bevel=0.035, rot=(slope, 0, 0)))
	# Sign board hung from the front rail.
	parts.append(L.box("sign", (1.3, 0.04, 0.28), (0, fy - 0.08, 1.82), L.mat("sign_board", "plum"), bevel=0.015))
	parts.append(L.text("sign_txt", "TOMBOLA", 0.17, (0, fy - 0.102, 1.96), mat_noline("letters", "cream"), depth=0.006))
	for sx in (-1, 1):
		parts.append(rod("signrope%d" % sx, (sx * 0.55, fy - 0.08, 2.1), (sx * 0.55, fy - 0.06, 2.18), 0.008, L.mat("rope"), sides=6))
	L.join("tombola_stall", parts)


DRUM_AXIS_Z = 0.7
DRUM_R = 0.3
DRUM_HALF = 0.3


def tombola_drum():
	"""Octagonal tombola drum 0.6 long along X, 0.6 across the corners, mustard faces with plum ends, a
	brass-hinged hatch on one face, axle stubs to x = +-0.44 and the crank on the +X end (arm 0.2,
	handle out to x 0.58), which turns with it. Origin on the axis at the drum's centre: place it at
	(0, 0.7, 0) on tombola_crank_frame's origin. Spin about local X."""
	gold = L.mat("drum", "mustard")
	plum = L.mat("drum_end", "plum")
	brass = L.mat("brass")
	iron = L.mat("iron", "ink")
	red = L.mat("crank_handle", "brick")
	parts = []
	body = lathe("drum", [(0, -DRUM_HALF), (DRUM_R, -DRUM_HALF), (DRUM_R, DRUM_HALF), (0, DRUM_HALF)], gold, segs=8)
	fix_normals(body)
	body.data.materials.append(plum)
	for p in body.data.polygons:
		if abs(p.normal.z) > 0.9:
			p.material_index = 1
	L._bevel(body, 0.025, 2, angle=30)
	parts.append(body)
	for s in (-1, 1):
		parts.append(L.torus("endring%d" % s, DRUM_R * 0.92, 0.014, (0, 0, s * DRUM_HALF), brass, major_segs=8, minor_segs=6))
		parts.append(L.cyl("hub%d" % s, 0.07, 0.03, (0, 0, s * DRUM_HALF - (0.0 if s > 0 else 0.03)), brass, verts=14, bevel=0.008))
	parts[-1 - 2 * 0].rotation_euler = (0, 0, 0)
	# Hatch on the face pointing +X before the drum is turned onto its side.
	a = 0.0
	hx = DRUM_R * math.cos(math.radians(22.5))
	parts.append(L.box("hatch", (0.02, 0.18, 0.3), (hx, 0, -0.15), L.mat("hatch", "wood_light"), bevel=0.008))
	parts.append(L.cyl("hinge", 0.012, 0.3, (hx + 0.01, -0.09, -0.15), brass, verts=8, bevel=0.003))
	parts.append(L.sphere("hatchknob", 0.02, (hx + 0.02, 0.06, 0.0), brass, segs=10, rings=6))
	xform(parts, Matrix.Rotation(math.radians(-90), 4, "Y"))
	parts.append(rod("axle", (-0.44, 0, 0), (0.44, 0, 0), 0.025, iron, sides=10))
	parts.append(rod("crankarm", (0.44, 0, 0), (0.46, 0, 0.2), 0.02, iron, sides=8))
	parts.append(L.cyl("crankboss", 0.035, 0.04, (0.42, 0, 0), iron, verts=12, bevel=0.008, rot=(0, 90, 0)))
	parts.append(L.cyl("handle", 0.025, 0.12, (0.46, 0, 0.2), red, verts=12, bevel=0.01, rot=(0, 90, 0)))
	parts.append(L.sphere("handleend", 0.03, (0.58, 0, 0.2), red, segs=12, rings=8))
	L.join("tombola_drum", parts)


def tombola_crank_frame():
	"""Low wooden cradle the drum spins in, standing on the ground in front of the stall: two A-frame
	ends at x = +-0.38 with brass bearings at z 0.7, joined by base rails, 0.9 wide x 0.6 deep. The
	crank handle on the drum then sweeps z 0.5..0.9 at x 0.46..0.58, in reach of the goose.
	Origin at the centre on the ground, under the axle."""
	wood = L.mat("wood")
	dark = L.mat("wood_dark")
	brass = L.mat("brass")
	parts = []
	for sx in (-1, 1):
		x = sx * 0.38
		for sy in (-1, 1):
			parts.append(rod("leg%d%d" % (sx, sy), (x, sy * 0.28, 0.0), (x, sy * 0.03, DRUM_AXIS_Z + 0.02), 0.03, wood, sides=8))
		parts.append(L.box("tie%d" % sx, (0.05, 0.4, 0.06), (x, 0, 0.28), dark, bevel=0.015))
		parts.append(L.box("cap%d" % sx, (0.07, 0.14, 0.08), (x, 0, DRUM_AXIS_Z - 0.04), dark, bevel=0.02))
		parts.append(L.cyl("bearing%d" % sx, 0.04, 0.09, (x - 0.045, 0, DRUM_AXIS_Z), brass, verts=14, bevel=0.01, rot=(0, 90, 0)))
	for sy in (-1, 1):
		parts.append(L.box("rail%d" % sy, (0.9, 0.06, 0.06), (0, sy * 0.25, 0.0), dark, bevel=0.015))
	L.join("tombola_crank_frame", parts)


def teddy_bear():
	"""Sitting teddy bear about 0.4 tall, facing -Y, honey fur with cream muzzle and paw pads, ink eyes
	and nose, a brick bow tie. Origin at its centre of mass (the base is about 0.13 below it)."""
	fur = L.mat("teddy_felt", "wood_light")
	pad = L.mat("teddy_pad_felt", "cream")
	inkm = L.mat("teddy_eye", "ink")
	bow = L.mat("teddy_bow", "brick")
	parts = [
		ell("body", (0, 0, 0.13), (0.1, 0.085, 0.12), fur, segs=20, rings=12),
		ell("belly", (0, -0.045, 0.12), (0.07, 0.05, 0.08), pad, segs=16, rings=10),
		L.sphere("head", 0.085, (0, -0.005, 0.3), fur, segs=20, rings=12),
		ell("muzzle", (0, -0.075, 0.285), (0.042, 0.03, 0.032), pad, segs=14, rings=8),
		ell("nose", (0, -0.104, 0.298), (0.014, 0.008, 0.01), inkm, segs=10, rings=6),
	]
	for s in (-1, 1):
		parts.append(L.sphere("ear%d" % s, 0.032, (s * 0.06, 0.0, 0.37), fur, scale=(1, 0.6, 1), segs=12, rings=8))
		parts.append(L.sphere("earin%d" % s, 0.02, (s * 0.06, -0.012, 0.368), pad, scale=(1, 0.4, 1), segs=10, rings=6))
		parts.append(L.sphere("eye%d" % s, 0.011, (s * 0.032, -0.074, 0.322), inkm, segs=8, rings=6))
		parts.append(L.tube_path("arm%d" % s, M.smooth_path([(s * 0.085, -0.01, 0.2), (s * 0.12, -0.05, 0.13), (s * 0.1, -0.085, 0.08)], 3),
			0.032, fur, sides=10))
		parts.append(L.sphere("hand%d" % s, 0.034, (s * 0.1, -0.085, 0.08), fur, segs=12, rings=8))
		parts.append(L.tube_path("leg%d" % s, [(s * 0.06, -0.02, 0.05), (s * 0.075, -0.12, 0.045)], 0.042, fur, sides=12))
		parts.append(ell("foot%d" % s, (s * 0.078, -0.14, 0.05), (0.04, 0.03, 0.048), fur, segs=12, rings=8))
		parts.append(ell("sole%d" % s, (s * 0.078, -0.168, 0.05), (0.028, 0.006, 0.034), pad, segs=10, rings=6))
		parts.append(ell("bowwing%d" % s, (s * 0.03, -0.072, 0.225), (0.03, 0.012, 0.02), bow, rot=(0, s * 10, 0), segs=10, rings=6))
	parts.append(L.sphere("bowknot", 0.013, (0, -0.08, 0.225), bow, segs=8, rings=6))
	H.clamp_ground(parts)
	ob = L.join("teddy_bear", parts)
	recentre(ob, centre_of_mass([ob]))


def feather_boa():
	"""Feather boa coiled in a loose heap, about 0.4 across and 0.12 high, plum with lighter plum tips.
	Origin at its centre of mass."""
	rng = random.Random(77)
	plum = L.mat("boa_felt", "plum")
	tip = L.mat("boa_tip_felt", "#9A6A9A")
	pts = []
	turns = 2.3
	n = 70
	for i in range(n):
		t = i / (n - 1)
		a = TAU * turns * t
		r = 0.15 - 0.07 * t + 0.012 * math.sin(a * 3)
		pts.append((r * math.cos(a), r * math.sin(a), 0.035 + 0.05 * t + 0.01 * math.sin(a * 2)))
	pts.append((pts[-1][0] - 0.05, pts[-1][1] + 0.04, 0.03))
	pts.insert(0, (pts[0][0] + 0.06, pts[0][1] - 0.08, 0.035))
	parts = [L.tube_path("core", pts, 0.032, plum, sides=10)]
	for i, p in enumerate(pts):
		if i % 1 == 0:
			for j in range(3):
				d = Vector((rng.uniform(-1, 1), rng.uniform(-1, 1), rng.uniform(-0.3, 1))).normalized()
				e = d.to_track_quat("X", "Z").to_euler()
				parts.append(ell("tuft%d_%d" % (i, j), tuple(Vector(p) + d * 0.028), (0.034, 0.019, 0.017),
					tip if (i + j) % 3 == 0 else plum, rot=tuple(math.degrees(a) for a in e), segs=8, rings=5))
	H.clamp_ground(parts)
	ob = L.join("feather_boa", parts)
	recentre(ob, centre_of_mass([ob]))


# ---------------------------------------------------------------- refreshments

PUNCH_RIM_Z = 0.3
PUNCH_R = 0.25


def punch_bowl():
	"""Large glass punch bowl 0.5 across on a short foot: rim at z 0.3 (outer radius 0.25, opening
	radius 0.235), red punch at z 0.25 with orange slices, a ladle hooked over the +X rim.
	Origin at the centre of the base."""
	glass = L.mat("glass")
	rim = L.mat("glass_rim", "ice")
	punch = mat_noline("punch", PUNCH)
	orange = L.mat("orange_slice", "orange")
	silver = L.mat("ladle", "metal_light")
	R = PUNCH_R
	prof = [(0, 0), (0.13, 0), (0.13, 0.02), (0.06, 0.04), (0.05, 0.07), (0.1, 0.085), (0.17, 0.12), (0.22, 0.17), (0.245, 0.23),
		(R, PUNCH_RIM_Z - 0.01), (R, PUNCH_RIM_Z), (R - 0.015, PUNCH_RIM_Z), (R - 0.018, 0.25), (0, 0.25)]
	parts = [solid_lathe("bowl", prof, glass, segs=16)]
	parts.append(L.torus("rim", R - 0.007, 0.01, (0, 0, PUNCH_RIM_Z), rim, major_segs=32, minor_segs=6))
	parts.append(L.cyl("punch", R - 0.02, 0.006, (0, 0, 0.248), punch, verts=32, bevel=0.0))
	for i, (x, y, a) in enumerate(((0.08, -0.05, 20), (-0.1, 0.06, 70), (-0.02, 0.12, 140), (0.05, 0.1, 10))):
		parts.append(L.cyl("slice%d" % i, 0.035, 0.008, (x, y, 0.252), orange, verts=16, bevel=0.003, rot=(0, 0, a)))
		parts.append(L.cyl("slice_c%d" % i, 0.028, 0.009, (x, y, 0.252), L.mat("orange_flesh", "mustard"), verts=16, bevel=0.002))
	parts.append(L.tube_path("ladle_h", M.smooth_path([(0.14, 0, 0.24), (0.2, 0, 0.32), (R + 0.01, 0, 0.33), (R + 0.05, 0, 0.29),
		(R + 0.06, 0, 0.22)], 4), 0.01, silver, sides=8))
	parts.append(M.cut_sphere("ladle_cup", 0.05, (0.12, 0, 0.245), silver, z_cut=0.0, keep_above=False, segs=16, rings=8))
	L.join("punch_bowl", parts)


def cup():
	"""Glass punch cup 0.09 tall, 0.08 across, with a handle at +X and punch inside. Origin at the
	centre of the base."""
	glass = L.mat("glass")
	punch = mat_noline("punch", PUNCH)
	prof = [(0, 0), (0.032, 0), (0.034, 0.008), (0.04, 0.085), (0.04, 0.09), (0.035, 0.09), (0.033, 0.07), (0, 0.07)]
	parts = [solid_lathe("cup", prof, glass, segs=16), L.cyl("punch", 0.034, 0.003, (0, 0, 0.069), punch, verts=16, bevel=0.0)]
	parts.append(L.tube_path("handle", M.smooth_path([(0.036, 0, 0.075), (0.058, 0, 0.072), (0.066, 0, 0.05), (0.058, 0, 0.028),
		(0.035, 0, 0.024)], 4), 0.006, glass, sides=8))
	L.join("cup", parts)


# ---------------------------------------------------------------- founder statue

STATUE_PLINTH_TOP = 0.65
STATUE_HEAD_TOP = STATUE_PLINTH_TOP + 1.75


def founder_statue():
	"""Stone statue of the town's stout founder on a low plinth: plinth 1.5 square at the foot, top
	1.4 square at z 0.65 with room to leave things around the figure (feet take the middle 0.7 x 0.55).
	Figure faces -Y, bare-headed, crown at z 2.4 (head centre (0, -0.03, 2.22), radius about 0.175),
	left hand on hip, right arm (+X) held out forward-and-sideways at shoulder height, forearm nearly
	level, open hand at about (0.78, -0.42, 1.96) so a boa can be draped over it. Brass plaque on the
	front. Origin at the centre on the ground."""
	stone = L.mat("statue", "stone_light")
	stone_d = L.mat("statue_dark", "stone")
	plinth = L.mat("plinth", "#9CA4B0")
	plinth_d = L.mat("plinth_dark", "stone")
	brass = L.mat("plaque", "brass")
	snow = L.mat("snow")
	pt = STATUE_PLINTH_TOP
	parts = [
		L.box("foot", (1.5, 1.5, 0.15), (0, 0, 0), plinth_d, bevel=0.03),
		L.box("die", (1.26, 1.26, pt - 0.22), (0, 0, 0.15), plinth, bevel=0.025),
		L.box("cap", (1.4, 1.4, 0.08), (0, 0, pt - 0.08), plinth_d, bevel=0.025),
		L.box("plaque", (0.6, 0.02, 0.18), (0, -0.635, 0.26), brass, bevel=0.006),
	]
	parts.append(L.text("plaque_txt", "OUR FOUNDER", 0.06, (0, -0.647, 0.35), mat_noline("plaque_ink", "ink"), depth=0.003))
	z = pt
	# Boots and legs.
	for s in (-1, 1):
		parts.append(ell("boot%d" % s, (s * 0.13, -0.06, z + 0.06), (0.08, 0.15, 0.07), stone_d, segs=14, rings=8))
		parts.append(L.cyl("leg%d" % s, 0.085, 0.55, (s * 0.12, 0, z + 0.06), stone, r2=0.1, verts=14, bevel=0.02))
	parts.append(L.box("base_slab", (0.7, 0.55, 0.05), (0, -0.02, z), stone_d, bevel=0.015))
	# Frock coat (skirt flares from the waist), stout belly, waistcoat.
	coat = solid_lathe("coat", [(0.0, z + 0.48), (0.29, z + 0.48), (0.31, z + 0.6), (0.33, z + 0.8), (0.34, z + 1.0), (0.32, z + 1.15),
		(0.27, z + 1.25), (0.15, z + 1.32), (0.0, z + 1.33)], stone, segs=28)
	for v in coat.data.vertices:
		v.co.y *= 0.82
	coat.data.update()
	parts.append(coat)
	parts.append(ell("belly", (0, -0.07, z + 0.88), (0.3, 0.26, 0.3), stone, segs=24, rings=14))
	for i in range(4):
		zz = z + 0.72 + i * 0.1
		yy = -0.07 - 0.26 * math.sqrt(max(0.0, 1 - ((zz - (z + 0.88)) / 0.3) ** 2)) - 0.006
		parts.append(L.sphere("button%d" % i, 0.022, (0, yy, zz), stone_d, segs=10, rings=6))
	chain = []
	for i in range(9):
		t = i / 8
		x = -0.2 + 0.2 * t
		zz = z + 0.86 - 0.07 * math.sin(math.pi * t)
		yy = -0.07 - 0.26 * math.sqrt(max(0.0, 1 - (x / 0.3) ** 2 - ((zz - (z + 0.88)) / 0.3) ** 2)) - 0.004
		chain.append((x, yy, zz))
	parts.append(L.tube_path("chain", chain, 0.008, stone_d, sides=6))
	for s in (-1, 1):
		parts.append(ell("lapel%d" % s, (s * 0.13, -0.19, z + 1.14), (0.06, 0.03, 0.13), stone, rot=(0, s * -18, 0), segs=12, rings=8))
		parts.append(ell("tail%d" % s, (s * 0.15, 0.17, z + 0.62), (0.13, 0.07, 0.2), stone, segs=12, rings=8))
	# Head, low on short neck.
	head_c = (0, -0.03, STATUE_HEAD_TOP - 0.18)
	parts.append(L.cyl("neck", 0.11, 0.16, (0, -0.02, z + 1.28), stone, verts=14, bevel=0.02))
	parts.append(ell("cravat", (0, -0.12, z + 1.36), (0.12, 0.07, 0.07), stone_d, segs=12, rings=8))
	parts.append(ell("head", head_c, (0.175, 0.17, 0.18), stone, segs=24, rings=14))
	parts.append(ell("jowls", (0, -0.06, head_c[2] - 0.09), (0.15, 0.13, 0.08), stone, segs=18, rings=10))
	parts.append(ell("nose", (0, -0.195, head_c[2] - 0.01), (0.035, 0.04, 0.045), stone, segs=12, rings=8))
	for s in (-1, 1):
		parts.append(ell("whisker%d" % s, (s * 0.15, -0.06, head_c[2] - 0.06), (0.035, 0.065, 0.075), stone_d, segs=12, rings=8))
		parts.append(ell("ear%d" % s, (s * 0.175, 0.0, head_c[2]), (0.025, 0.04, 0.055), stone, segs=10, rings=6))
		parts.append(ell("brow%d" % s, (s * 0.065, -0.16, head_c[2] + 0.05), (0.05, 0.022, 0.017), stone_d, rot=(0, -s * 10, 0), segs=10,
			rings=6))
		parts.append(ell("eye%d" % s, (s * 0.06, -0.165, head_c[2] + 0.015), (0.02, 0.01, 0.012), stone_d, segs=8, rings=6))
		parts.append(ell("hair%d" % s, (s * 0.13, 0.05, head_c[2] + 0.01), (0.055, 0.09, 0.07), stone_d, segs=12, rings=8))
	parts.append(ell("hair_back", (0, 0.11, head_c[2]), (0.14, 0.07, 0.08), stone_d, segs=14, rings=8))
	parts.append(ell("mouth", (0, -0.17, head_c[2] - 0.075), (0.04, 0.012, 0.008), stone_d, segs=8, rings=6))
	# Arms. Left (-X) hand on the hip, elbow out; right arm held out.
	shL = (-0.31, -0.02, z + 1.2)
	parts.append(L.sphere("shoulderL", 0.1, shL, stone, segs=14, rings=8))
	parts.append(L.tube_path("armL", M.smooth_path([shL, (-0.47, 0.0, z + 1.0), (-0.32, -0.1, z + 0.83)], 4), 0.085, stone, sides=12))
	parts.append(L.sphere("elbowL", 0.085, (-0.47, 0.0, z + 1.0), stone, segs=12, rings=8))
	parts.append(ell("handL", (-0.3, -0.11, z + 0.82), (0.06, 0.07, 0.05), stone, segs=12, rings=8))
	shR = (0.31, -0.02, z + 1.2)
	elR = (0.55, -0.22, z + 1.27)
	hdR = (0.78, -0.42, z + 1.31)
	parts.append(L.sphere("shoulderR", 0.1, shR, stone, segs=14, rings=8))
	parts.append(L.tube_path("armR", M.smooth_path([shR, (0.43, -0.1, z + 1.25), elR, hdR], 4), 0.085, stone, sides=12,
		radii=None))
	parts.append(L.cyl("cuffR", 0.072, 0.06, (0, 0, 0), stone_d, verts=12, bevel=0.01))
	cuff = parts[-1]
	d = (Vector(hdR) - Vector(elR)).normalized()
	cuff.rotation_euler = d.to_track_quat("Z", "Y").to_euler()
	cuff.location = Vector(hdR) - d * 0.09
	parts.append(ell("handR", tuple(Vector(hdR) + d * 0.05), (0.075, 0.06, 0.03), stone, rot=(0, 0, math.degrees(math.atan2(d.y, d.x))),
		segs=12, rings=8))
	for i in range(3):
		parts.append(ell("finger%d" % i, tuple(Vector(hdR) + d * 0.11 + Vector((-d.y, d.x, 0)) * (0.025 * (i - 1))), (0.03, 0.012, 0.012),
			stone, rot=(0, 0, math.degrees(math.atan2(d.y, d.x))), segs=8, rings=5))
	# Snow on shoulders, the out-held arm and the plinth corners.
	for s in (-1, 1):
		parts.append(ell("shsnow%d" % s, (s * 0.27, -0.02, z + 1.29), (0.09, 0.08, 0.025), snow, segs=10, rings=6))
	for sx in (-1, 1):
		for sy in (-1, 1):
			parts.append(ell("psnow%d%d" % (sx, sy), (sx * 0.58, sy * 0.58, pt), (0.13, 0.13, 0.035), snow, segs=12, rings=6))
	L.join("founder_statue", parts)


# ---------------------------------------------------------------- top hat

def top_hat():
	"""Mayor's top hat: ink felt crown 0.24 tall, slightly flared, teal band, curled brim 0.42 x 0.38.
	Opening 0.27 x 0.25 (inner radius about 0.13). Origin at the centre of the brim/rim, standing upright,
	the same convention as bobble_hat (the brim's underside is at z 0)."""
	felt = L.mat("tophat_felt", "ink")
	band = L.mat("tophat_band_felt", "teal")
	lining = L.mat("tophat_lining_felt", "plum")
	ri, h = 0.13, 0.25
	outer = [(ri + 0.012, 0.012), (ri + 0.01, 0.06), (ri + 0.018, h - 0.04), (ri + 0.025, h - 0.008), (ri + 0.02, h), (0.0, h)]
	crown = solid_lathe("crown", [(ri, 0.012)] + outer, felt, segs=32)
	crown_in = lathe("lining", [(ri, 0.012), (ri - 0.003, h - 0.03), (0, h - 0.03)], lining, segs=32)
	# Lining faces inwards: flip it so it is visible from below.
	bm = bmesh.new()
	bm.from_mesh(crown_in.data)
	bmesh.ops.reverse_faces(bm, faces=bm.faces)
	bm.to_mesh(crown_in.data)
	bm.free()
	brim = solid_lathe("brim", [(ri, 0.0), (0.2, 0.0), (0.215, 0.012), (0.21, 0.024), (0.195, 0.018), (ri, 0.014)], felt, segs=40)
	parts = [crown, crown_in, brim, L.cyl("band", ri + 0.016, 0.045, (0, 0, 0.02), band, verts=32, bevel=0.004)]
	for o in parts:
		L.apply_all(o)
		for v in o.data.vertices:
			v.co.y *= 0.93
			if o.name.startswith("brim") and Vector((v.co.x, v.co.y)).length > 0.16:
				v.co.z += 0.02 * (v.co.x / 0.2) ** 2
		o.data.update()
	L.join("top_hat", parts)


# ---------------------------------------------------------------- townhouses

def _window(parts, x, z, w, h, m, shutters=True, box_flowers=False):
	"""Sash window on the facade plane y = 0 (outward is -Y): glass, frame, glazing bars, sill, shutters."""
	parts.append(L.box("glass%d_%d" % (x * 10, z * 10), (w, 0.04, h), (x, -0.01, z), m["glass"], bevel=0.0))
	ft = 0.07
	for i, (sx, sz, lx, lz) in enumerate(((w + 2 * ft, ft, x, z + h), (w + 2 * ft, ft, x, z - ft), (ft, h, x - w / 2 - ft / 2, z),
			(ft, h, x + w / 2 + ft / 2, z))):
		parts.append(L.box("frame%d_%d_%d" % (x * 10, z * 10, i), (sx, 0.08, sz), (lx, -0.03, lz), m["trim"], bevel=0.015, segments=1))
	parts.append(L.box("bar_h%d_%d" % (x * 10, z * 10), (w, 0.05, 0.04), (x, -0.03, z + h / 2 - 0.02), m["trim"], bevel=0.008, segments=1))
	parts.append(L.box("bar_v%d_%d" % (x * 10, z * 10), (0.04, 0.05, h), (x, -0.03, z), m["trim"], bevel=0.008, segments=1))
	parts.append(L.box("sill%d_%d" % (x * 10, z * 10), (w + 0.3, 0.16, 0.07), (x, -0.08, z - ft - 0.06), m["trim"], bevel=0.02,
		segments=1))
	parts.append(L.box("sillsnow%d_%d" % (x * 10, z * 10), (w + 0.22, 0.12, 0.05), (x, -0.09, z - ft + 0.005), m["snow"], bevel=0.02,
		segments=2))
	if shutters:
		sw = w / 2 + 0.04
		for s in (-1, 1):
			cx = x + s * (w / 2 + ft + sw / 2 + 0.02)
			parts.append(L.box("shutter%d_%d_%d" % (x * 10, z * 10, s), (sw, 0.05, h + 0.1), (cx, -0.025, z - 0.05), m["shutter"], bevel=0.015,
				segments=1))
			for k in range(2):
				parts.append(L.box("slat%d_%d_%d_%d" % (x * 10, z * 10, s, k), (sw - 0.1, 0.02, h * 0.36), (cx, -0.055, z + 0.02 + k * h * 0.47),
					m["shutter_d"], bevel=0.006, segments=1))
	if box_flowers:
		parts.append(L.box("planter%d_%d" % (x * 10, z * 10), (w + 0.1, 0.2, 0.18), (x, -0.2, z - ft - 0.24), m["planter"], bevel=0.02,
			segments=1))
		parts.append(L.box("plsnow%d_%d" % (x * 10, z * 10), (w + 0.06, 0.18, 0.06), (x, -0.2, z - ft - 0.07), m["snow"], bevel=0.025,
			segments=2))


def _door(parts, x, m, w=1.1, h=2.3):
	parts.append(L.box("door", (w, 0.06, h), (x, -0.02, 0.3), m["door"], bevel=0.02, segments=1))
	for k in range(2):
		for s in (-1, 1):
			parts.append(L.box("dpanel%d%d" % (k, s), (w / 2 - 0.16, 0.02, h * 0.36), (x + s * w / 4, -0.055, 0.42 + k * h * 0.46),
				m["door_d"], bevel=0.008, segments=1))
	parts.append(L.sphere("knob", 0.045, (x + w / 2 - 0.15, -0.09, 1.3), m["brass"], segs=10, rings=6))
	parts.append(L.box("letterbox", (0.26, 0.03, 0.06), (x, -0.06, 1.1), m["brass"], bevel=0.008, segments=1))
	# Surround, fanlight and steps.
	parts.append(L.box("dframe_l", (0.12, 0.12, h + 0.12), (x - w / 2 - 0.06, -0.05, 0.3), m["trim"], bevel=0.02, segments=1))
	parts.append(L.box("dframe_r", (0.12, 0.12, h + 0.12), (x + w / 2 + 0.06, -0.05, 0.3), m["trim"], bevel=0.02, segments=1))
	parts.append(L.box("fan", (w, 0.04, 0.4), (x, -0.01, 0.3 + h), m["glass"], bevel=0.0))
	parts.append(L.box("fanbar", (w, 0.06, 0.05), (x, -0.02, 0.3 + h + 0.18), m["trim"], bevel=0.01, segments=1))
	parts.append(L.box("dhead", (w + 0.5, 0.2, 0.14), (x, -0.08, 0.3 + h + 0.4), m["trim"], bevel=0.03, segments=1))
	parts.append(L.box("dheadsnow", (w + 0.42, 0.18, 0.06), (x, -0.08, 0.3 + h + 0.53), m["snow"], bevel=0.025, segments=2))
	parts.append(L.box("step1", (w + 0.6, 0.5, 0.15), (x, -0.25, 0.0), m["stone"], bevel=0.03, segments=1))
	parts.append(L.box("step2", (w + 0.4, 0.3, 0.15), (x, -0.15, 0.15), m["stone"], bevel=0.03, segments=1))


def townhouse(name, W, wall_h, storeys, walls, trim, shutter, shutter_d, door, roof_type, planters=False, cols=3):
	"""Flat-backed townhouse front. Facade plane y = 0, the block runs back to y = 2.8; details stick
	out to about y -0.5 (door steps). Origin at the centre of the facade on the ground."""
	m = {
		"wall": L.mat("wall_" + name, walls),
		"trim": L.mat("trim_" + trim.lstrip("#"), trim),
		"shutter": L.mat("shutter_" + shutter.lstrip("#"), shutter),
		"shutter_d": L.mat("shutter_d_" + shutter_d.lstrip("#"), shutter_d),
		"door": L.mat("door_" + door.lstrip("#"), door),
		"door_d": L.mat("door_d", "#3A3540"),
		"glass": L.mat("window_glass", "#5D7F96"),
		"brass": L.mat("brass"),
		"snow": L.mat("snow"),
		"stone": L.mat("stone_light"),
		"slate": L.mat("slate", SLATE),
		"planter": L.mat("planter", "wood_dark"),
		"brick": L.mat("chimney", "brick"),
	}
	D = 2.8
	parts = [L.box("block", (W, D, wall_h), (0, D / 2, 0), m["wall"], bevel=0.03, segments=1)]
	parts.append(L.box("plinth", (W + 0.08, 0.12, 0.55), (0, 0.0, 0), m["stone"], bevel=0.02, segments=1))
	for sx in (-1, 1):
		parts.append(L.box("quoin%d" % sx, (0.3, 0.1, wall_h - 0.55), (sx * (W / 2 - 0.15), -0.01, 0.55), m["trim"], bevel=0.02, segments=1))
	floor_h = (wall_h - 0.5) / storeys
	for f in range(1, storeys):
		parts.append(L.box("course%d" % f, (W + 0.06, 0.12, 0.12), (0, -0.02, 0.25 + f * floor_h), m["trim"], bevel=0.02, segments=1))
		parts.append(L.box("coursesnow%d" % f, (W, 0.08, 0.04), (0, -0.04, 0.37 + f * floor_h), m["snow"], bevel=0.015, segments=1))
	parts.append(L.box("cornice", (W + 0.3, 0.3, 0.25), (0, -0.05, wall_h - 0.25), m["trim"], bevel=0.04, segments=1))
	xs = [(-W / 2 + W * (i + 0.5) / cols) for i in range(cols)]
	ww, wh = 0.95, 1.5
	door_col = 0 if roof_type != "gable" else 1
	for f in range(storeys):
		z = 0.25 + f * floor_h + (floor_h - wh) / 2 + 0.1
		for i, x in enumerate(xs):
			if f == 0 and i == door_col:
				_door(parts, x, m)
				continue
			if f == 0:
				_window(parts, x, z - 0.15, ww * 1.4, wh + 0.2, m, shutters=False, box_flowers=planters)
			else:
				_window(parts, x, z, ww, wh, m, shutters=True, box_flowers=planters and f == 1)
	top = wall_h
	if roof_type == "gable":
		# Front gable: the ridge runs back along Y. Gable wall triangle, two roof slabs, round window.
		rise = 2.8
		parts.append(L.prism("gable", [(-W / 2, top - 0.02), (W / 2, top - 0.02), (0, top + rise)], 0.2, 0.1, m["wall"], bevel=0.02))
		pitch = math.degrees(math.atan2(rise, W / 2))
		slab = math.hypot(rise, W / 2) + 0.35
		for s in (-1, 1):
			xc = s * (W / 4 + 0.08)
			zc = top + rise / 2 + 0.04
			parts.append(L.box("slab%d" % s, (slab, D + 0.3, 0.16), (xc, D / 2 - 0.1, zc - 0.08), m["slate"], bevel=0.04, segments=1,
				rot=(0, s * pitch, 0)))
			parts.append(L.box("slabsnow%d" % s, (slab - 0.12, D + 0.2, 0.18), (xc - s * 0.02, D / 2 - 0.1, zc + 0.06), m["snow"], bevel=0.07,
				segments=2, rot=(0, s * pitch, 0)))
			parts.append(L.box("barge%d" % s, (slab, 0.1, 0.22), (xc, -0.2, zc - 0.1), m["trim"], bevel=0.03, segments=1,
				rot=(0, s * pitch, 0)))
		parts.append(L.cyl("oculus_f", 0.5, 0.1, (0, -0.05, top + 1.1), m["trim"], verts=24, bevel=0.02, rot=(90, 0, 0)))
		parts.append(L.cyl("oculus", 0.38, 0.1, (0, -0.1, top + 1.1), m["glass"], verts=24, bevel=0.0, rot=(90, 0, 0)))
		parts.append(L.box("obar", (0.76, 0.05, 0.04), (0, -0.13, top + 1.08), m["trim"], bevel=0.008, segments=1))
		parts.append(L.box("chimney", (0.6, 0.6, 1.2), (W / 2 - 0.9, D - 0.5, top + 1.6), m["brick"], bevel=0.03, segments=1))
		parts.append(L.box("chimcap", (0.72, 0.72, 0.1), (W / 2 - 0.9, D - 0.5, top + 2.8), m["stone"], bevel=0.02, segments=1))
		parts.append(L.box("chimsnow", (0.62, 0.62, 0.1), (W / 2 - 0.9, D - 0.5, top + 2.9), m["snow"], bevel=0.04, segments=2))
	else:
		# Lean-to front slope up to a ridge at the back plane, dormers and end chimneys.
		rise = 2.0 if roof_type == "dormer" else 1.7
		run = D - 0.2
		pitch = math.degrees(math.atan2(rise, run))
		slab = math.hypot(rise, run) + 0.4
		yc, zc = -0.1 + run / 2, top + rise / 2
		parts.append(L.box("roof", (W + 0.2, slab, 0.16), (0, yc - 0.1, zc - 0.08), m["slate"], bevel=0.04, segments=1, rot=(pitch, 0, 0)))
		parts.append(L.box("roofsnow", (W + 0.1, slab - 0.15, 0.2), (0, yc - 0.06, zc + 0.06), m["snow"], bevel=0.08, segments=2,
			rot=(pitch, 0, 0)))
		for sx in (-1, 1):
			parts.append(H.yz_prism("end%d" % sx, [(0.0, top - 0.02), (D, top - 0.02), (D, top + rise)], 0.2, sx * (W / 2 - 0.1), m["wall"],
				bevel=0.02))
			cx = sx * (W / 2 - 0.4)
			parts.append(L.box("chim%d" % sx, (0.6, 0.7, rise + 1.0), (cx, D - 0.4, top), m["brick"], bevel=0.03, segments=1))
			parts.append(L.box("chimcap%d" % sx, (0.72, 0.82, 0.1), (cx, D - 0.4, top + rise + 1.0), m["stone"], bevel=0.02, segments=1))
			parts.append(L.box("chimsnow%d" % sx, (0.62, 0.72, 0.1), (cx, D - 0.4, top + rise + 1.1), m["snow"], bevel=0.04, segments=2))
			for k in range(2):
				parts.append(L.cyl("pot%d%d" % (sx, k), 0.09, 0.3, (cx + (k - 0.5) * 0.25, D - 0.4, top + rise + 1.1), m["brick"],
					r2=0.07, verts=10, bevel=0.01))
		if roof_type == "dormer":
			for i, x in enumerate((-W / 4, W / 4)):
				yd = 0.75
				zb = top + rise * (yd + 0.1) / run - 0.2
				parts.append(L.box("dormer%d" % i, (1.3, 1.1, 1.5), (x, yd + 0.55, zb), m["wall"], bevel=0.03, segments=1))
				_dw = []
				_window(_dw, 0, 0, 0.7, 0.9, m, shutters=False)
				xform(_dw, Matrix.Translation((x, yd, zb + 0.35)))
				parts += _dw
				for s in (-1, 1):
					parts.append(L.box("droof%d%d" % (i, s), (0.95, 1.3, 0.1), (x + s * 0.36, yd + 0.55, zb + 1.72), m["slate"], bevel=0.03,
						segments=1, rot=(0, s * 38, 0)))
					parts.append(L.box("droofsnow%d%d" % (i, s), (0.9, 1.25, 0.12), (x + s * 0.34, yd + 0.55, zb + 1.8), m["snow"],
						bevel=0.05, segments=2, rot=(0, s * 38, 0)))
				parts.append(H.yz_prism("dgable%d" % i, [(-0.6, 0), (0.6, 0), (0, 0.45)], 1.3, 0, m["wall"], bevel=0.02))
				g = parts[-1]
				xform([g], Matrix.Translation((x, yd + 0.6, zb + 1.5)) @ Matrix.Rotation(math.radians(90), 4, "Z"))
		else:
			# Parapet with balusters along the eaves.
			parts.append(L.box("parapet_rail", (W + 0.3, 0.22, 0.12), (0, -0.05, top + 0.6), m["trim"], bevel=0.03, segments=1))
			parts.append(L.box("parapet_snow", (W + 0.2, 0.2, 0.06), (0, -0.05, top + 0.72), m["snow"], bevel=0.025, segments=2))
			n = int(W / 0.3)
			for i in range(n):
				x = -W / 2 + W * (i + 0.5) / n
				parts.append(L.cyl("pbal%d" % i, 0.06, 0.6, (x, -0.05, top), m["trim"], r2=0.045, verts=8, bevel=0.01))
	L.join(name, parts)


def townhouse_a():
	"""Brick-red townhouse front, 8.0 wide, three storeys to 8.2, slate roof with two dormers rising to
	10.2, end chimneys to about 11.5 with pots. Cream trim, teal shutters and door (door on the left
	bay, x -2.67). Flat back at y = 2.8; origin at the centre of the facade on the ground."""
	townhouse("townhouse_a", 8.0, 8.2, 3, "brick", "cream", "teal", "#235C74", "teal", "dormer")


def townhouse_b():
	"""Mustard townhouse front, 7.4 wide, three storeys to 7.4 under a front gable rising to 10.2 with a
	round window. White trim, plum shutters and door (door in the middle bay). Flat back at y = 2.8;
	origin at the centre of the facade on the ground."""
	townhouse("townhouse_b", 7.4, 7.4, 3, "mustard", "white", "plum", "#5E3A5E", "plum", "gable", planters=True)


def townhouse_c():
	"""Plum townhouse front, 7.2 wide, three storeys to 8.4 with a balustraded parapet and a slate roof
	behind (ridge 10.1), chimneys to about 11.2. White trim, mustard shutters and door (left bay), window
	boxes. Flat back at y = 2.8; origin at the centre of the facade on the ground."""
	townhouse("townhouse_c", 7.2, 8.4, 3, "plum", "white", "mustard", "#B88A2E", "mustard", "parapet", planters=True)


# ---------------------------------------------------------------- banner

def fete_banner():
	"""FÊTE banner: two teal poles 3.8 tall at x = -2.1 and +2.1 on weighted feet, a brick cloth 4.0 x 0.8
	(z 2.6..3.4) reading FÊTE in mustard on both faces, a bunting fringe along its lower edge. Clear
	height under the fringe about 2.35. Origin on the ground midway between the poles."""
	pole = L.mat("pole", "teal")
	gold = L.mat("finial", "mustard")
	cloth = L.mat("banner", "brick")
	hem = L.mat("banner_hem", "cream")
	letters = mat_noline("letters", "mustard")
	rope = L.mat("rope")
	snow = L.mat("snow")
	cols = [L.mat("flag_" + c, c) for c in ("mustard", "teal", "plum", "cream")]
	parts = []
	px = 2.1
	for sx in (-1, 1):
		x = sx * px
		parts.append(L.cyl("pole%d" % sx, 0.06, 3.8, (x, 0, 0), pole, verts=12, bevel=0.01))
		parts.append(solid_lathe("foot%d" % sx, [(0, 0), (0.25, 0), (0.26, 0.04), (0.2, 0.1), (0.09, 0.14), (0, 0.14)], L.mat("foot", "ink"),
			segs=20))
		parts[-1].location = (x, 0, 0)
		parts.append(L.sphere("ball%d" % sx, 0.1, (x, 0, 3.86), gold, segs=14, rings=8))
		parts.append(ell("ballsnow%d" % sx, (x, 0, 3.94), (0.07, 0.07, 0.03), snow, segs=10, rings=6))
		for z in (2.62, 3.38):
			parts.append(rod("tie%d_%d" % (sx, int(z * 100)), (sx * 2.0, 0, z), (sx * 2.05, 0, z), 0.015, rope, sides=6))
	parts.append(L.box("cloth", (4.0, 0.02, 0.8), (0, 0, 2.6), cloth, bevel=0.008, segments=2))
	for z in (2.62, 3.36):
		parts.append(L.box("hem%d" % int(z * 100), (3.94, 0.028, 0.03), (0, 0, z), hem, bevel=0.005, segments=1))
	parts.append(L.text("txt_f", "FÊTE", 0.55, (0, -0.014, 2.98), letters, depth=0.006))
	parts.append(L.text("txt_b", "FÊTE", 0.55, (0, 0.014, 2.98), letters, depth=0.006, rot=(90, 0, 180)))
	n = 13
	for i in range(n):
		xc = -2.0 + 4.0 * (i + 0.5) / n
		parts.append(L.prism("flag%d" % i, [(xc - 0.13, 2.6), (xc + 0.13, 2.6), (xc, 2.36)], 0.012, 0.0, cols[i % 4], bevel=0.004))
	L.join("fete_banner", parts)


# ---------------------------------------------------------------- driver

BUILDERS = {
	"bandstand": bandstand,
	"music_stand": music_stand,
	"tuba": tuba,
	"tuba_stand": tuba_stand,
	"fete_tree": fete_tree,
	"fete_tree_lights_off": fete_tree_lights_off,
	"fete_tree_lights_on": fete_tree_lights_on,
	"tree_star": tree_star,
	"switch_box": switch_box,
	"switch_lever": switch_lever,
	"dais": dais,
	"fete_lectern": lectern,
	"speech_notes": speech_notes,
	"scissors": scissors,
	"scissors_stand": scissors_stand,
	"ribbon_post": ribbon_post,
	"ribbon": ribbon,
	"ribbon_cut_left": ribbon_cut_left,
	"ribbon_cut_right": ribbon_cut_right,
	"trestle_table": trestle_table,
	"cake_grand": cake_grand,
	"cake_plain": cake_plain,
	"cake_burnt": cake_burnt,
	"rosette": rosette,
	"marrow": marrow,
	"tombola_stall": tombola_stall,
	"tombola_drum": tombola_drum,
	"tombola_crank_frame": tombola_crank_frame,
	"teddy_bear": teddy_bear,
	"feather_boa": feather_boa,
	"punch_bowl": punch_bowl,
	"cup": cup,
	"founder_statue": founder_statue,
	"top_hat": top_hat,
	"townhouse_a": townhouse_a,
	"townhouse_b": townhouse_b,
	"townhouse_c": townhouse_c,
	"fete_banner": fete_banner,
}


# ---------------------------------------------------------------- preview combos (not exported)

def _figure(x, y, h, colour):
	"""Scale stand-in: a capsule of height h."""
	m = L.mat("fig_" + colour, colour)
	return [L.cyl("fig", 0.2, h - 0.2, (x, y, 0), m, verts=12, bevel=0.0), L.sphere("figh", 0.18, (x, y, h - 0.18), m, segs=12, rings=8)]


def _place_builder(fn, m):
	before = set(bpy.context.scene.objects)
	fn()
	new = [o for o in bpy.context.scene.objects if o not in before and o.type == "MESH"]
	xform(new, m)
	return new


def combo_bandstand():
	bandstand()
	_place_builder(music_stand, Matrix.Translation((0.8, 0.5, BS_FLOOR)))
	_place_builder(tuba_stand, Matrix.Translation((-0.8, 0.6, BS_FLOOR)))
	_place_builder(tuba, Matrix.Translation((-0.8, 0.6, BS_FLOOR + TUBA_STAND_SEAT)))
	xform(_figure(0.0, 1.0, 1.7, "brick"), Matrix.Translation((0, 0, BS_FLOOR)))
	_figure(1.5, -4.6, 0.9, "white")


def combo_tree():
	fete_tree()
	fete_tree_lights_on()
	tree_star()
	_place_builder(switch_box, Matrix.Translation((1.4, -2.8, 0)))
	_figure(-1.5, -3.0, 1.7, "brick")


def combo_dais():
	dais()
	_place_builder(lectern, Matrix.Translation((0, 0.6, DAIS_H)))
	_place_builder(scissors_stand, Matrix.Translation((1.2, 0.2, DAIS_H)))
	_place_builder(scissors, Matrix.Translation((1.2, 0.2, DAIS_H + 0.53)))
	_place_builder(speech_notes, Matrix.Translation((0, 0.62, DAIS_H + 1.12)) @ Matrix.Rotation(math.radians(-20), 4, "X"))
	for x in (-2, 2):
		_place_builder(ribbon_post, Matrix.Translation((x, -2.4, 0)))
	_place_builder(ribbon, Matrix.Translation((0, -2.4, 0)))
	_figure(-1.0, 0.7, 1.7, "plum")


def combo_ribbon_cut():
	for x in (-2, 2):
		_place_builder(ribbon_post, Matrix.Translation((x, 0, 0)))
	ribbon_cut_left()
	ribbon_cut_right()
	_figure(0.5, -0.6, 0.9, "white")


def combo_tombola():
	tombola_stall()
	_place_builder(tombola_crank_frame, Matrix.Translation((0, -1.6, 0)))
	_place_builder(tombola_drum, Matrix.Translation((0, -1.6, DRUM_AXIS_Z)))
	_place_builder(teddy_bear, Matrix.Translation((-0.6, 0.78, 1.53)))
	_place_builder(feather_boa, Matrix.Translation((0.6, 0.78, 1.08)))
	_figure(0.9, -2.0, 0.9, "white")


def combo_tables():
	trestle_table()
	_place_builder(cake_grand, Matrix.Translation((-0.8, 0, TABLE_TOP)))
	_place_builder(cake_plain, Matrix.Translation((0.0, 0, TABLE_TOP)))
	_place_builder(cake_burnt, Matrix.Translation((0.8, 0, TABLE_TOP)))
	_place_builder(rosette, Matrix.Translation((-0.45, -0.25, TABLE_TOP + 0.013)))
	_place_builder(punch_bowl, Matrix.Translation((0.0, 1.4, 0)))
	_place_builder(cup, Matrix.Translation((0.4, 1.4, 0)))
	_place_builder(marrow, Matrix.Translation((-1.2, 1.3, 0.11)))
	_figure(1.6, 0.0, 0.9, "white")


def combo_statue():
	founder_statue()
	_place_builder(top_hat, Matrix.Translation((0, -0.02, STATUE_HEAD_TOP - 0.06)))
	_place_builder(feather_boa, Matrix.Translation((0.62, -0.3, 2.0)))
	_place_builder(marrow, Matrix.Translation((-0.45, -0.45, STATUE_PLINTH_TOP + 0.1)))
	_figure(1.3, -0.5, 1.7, "brick")


def combo_houses():
	townhouse_a()
	_place_builder(townhouse_b, Matrix.Translation((7.8, 0, 0)))
	_place_builder(townhouse_c, Matrix.Translation((-7.7, 0, 0)))
	_place_builder(fete_banner, Matrix.Translation((0, -4, 0)))
	_figure(2.0, -4.0, 1.7, "teal")


COMBOS = {
	"combo_bandstand": combo_bandstand,
	"combo_tree": combo_tree,
	"combo_dais": combo_dais,
	"combo_ribbon_cut": combo_ribbon_cut,
	"combo_tombola": combo_tombola,
	"combo_tables": combo_tables,
	"combo_statue": combo_statue,
	"combo_houses": combo_houses,
}


def preview_combo(name, fn, out_dir):
	L.reset()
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
		H.render_preview(name, lo, hi, out_dir)
	except Exception as exc:
		import traceback
		traceback.print_exc()
		print("FAILED", name, exc)


if __name__ == "__main__":
	args = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
	preview = None
	if "--preview" in args:
		i = args.index("--preview")
		preview = args[i + 1]
		os.makedirs(preview, exist_ok=True)
		args = args[:i] + args[i + 2:]
	combos = "--combos" in args
	args = [a for a in args if a != "--combos"]
	if combos and preview:
		for name, fn in COMBOS.items():
			if not args or name in args:
				preview_combo(name, fn, preview)
	else:
		for name, fn in BUILDERS.items():
			if not args or name in args:
				H.build_one(name, fn, preview)
