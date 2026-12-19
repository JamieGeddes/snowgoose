"""Builds the player goose (mesh, armature, animations) and exports assets/goose/goose.glb.

Run: /Applications/Blender.app/Contents/MacOS/Blender -b -P tools/blender/goose.py

Based on the owner's drawing: long thin neck, round head, big black oval eyes, orange beak,
plump teardrop body, small wings, thin orange legs with webbed feet, green felt bobble hat
with a teal band, and a green felt scarf with two hanging tails.

Blender axes: Z up, the goose faces +Y (becomes -Z, Godot forward, after glTF export).
All pose values below are given in armature space: pitch about X (+ = nose up / lean back),
roll about Y (forward axis), yaw about Z (+ = turn to the goose's left).
"""

import math
import os

import bmesh
import bpy
from mathutils import Euler, Matrix, Quaternion, Vector
from mathutils.bvhtree import BVHTree

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
OUT = os.path.join(ROOT, "assets", "goose", "goose.glb")
FPS = 30
TAU = math.tau


# --------------------------------------------------------------------------- helpers

def srgb(hex_str: str) -> tuple:
	h = hex_str.lstrip("#")
	out = []
	for i in (0, 2, 4):
		c = int(h[i:i + 2], 16) / 255.0
		out.append(c / 12.92 if c <= 0.04045 else ((c + 0.055) / 1.055) ** 2.4)
	return (out[0], out[1], out[2], 1.0)


MATERIALS = [
	("goose_white", "#FBFAF5"),
	("beak_orange", "#F2A52B"),
	("ink", "#26222B"),
	("felt_green", "#4C9A3F"),
	("felt_teal", "#2B6F8A"),
	("eye_shine", "#FFFFFF"),
]
MAT = {name: i for i, (name, _c) in enumerate(MATERIALS)}


def clamp01(x: float) -> float:
	return max(0.0, min(1.0, x))


def smoothstep(a: float, b: float, x: float) -> float:
	t = clamp01((x - a) / (b - a))
	return t * t * (3.0 - 2.0 * t)


def spow(x: float, e: float) -> float:
	return math.copysign(abs(x) ** e, x)


def rot_x(a: float) -> Matrix:
	return Matrix.Rotation(a, 3, "X")


def rot_y(a: float) -> Matrix:
	return Matrix.Rotation(a, 3, "Y")


def rot_z(a: float) -> Matrix:
	return Matrix.Rotation(a, 3, "Z")


def bezier(p0: Vector, c: Vector, p1: Vector, s: float) -> Vector:
	return p0 * (1 - s) ** 2 + c * (2 * (1 - s) * s) + p1 * s * s


# --------------------------------------------------------------------------- proportions
# Metres. Overall height to the top of the pom-pom is about 0.9 m.

BODY_C = Vector((0.0, 0.0, 0.245))
BODY_R = Vector((0.118, 0.145, 0.158))
BODY_TILT = math.radians(-26.0)      # top of the teardrop leans forward
TAIL_DIR = Vector((0.0, -1.0, -0.12)).normalized()

NECK_P0 = Vector((0.0, 0.050, 0.325))
NECK_C = Vector((0.0, 0.040, 0.470))
NECK_P1 = Vector((0.0, 0.075, 0.590))

HEAD_C = Vector((0.0, 0.080, 0.655))
HEAD_R = Vector((0.080, 0.082, 0.096))

HAT_TILT = math.radians(11.0)
HAT_C = HEAD_C + Vector((0.0, -0.004, 0.054))

BEAK_DOWN = math.radians(36.0)
LEG_X = 0.046
HIP_Z = 0.150


def body_point(p: Vector) -> Vector:
	x, y, z = p
	t = (z + 1.0) * 0.5
	taper = 1.0 - 0.44 * t ** 1.7
	# plump, slightly flattened belly
	if z < 0.0:
		z *= 0.92
	q = Vector((x * taper * BODY_R.x, y * taper * BODY_R.y, z * BODY_R.z))
	# little pointed tail at the back
	d = p.normalized()
	k = max(0.0, d.dot(TAIL_DIR))
	q += TAIL_DIR * (0.075 * k ** 7)
	q = rot_x(BODY_TILT) @ q
	return BODY_C + q


def head_point(p: Vector) -> Vector:
	x, y, z = p
	if z < 0.0:
		k = 1.0 - 0.24 * z * z
		x *= k
		y *= k
	# fuller cheeks at the front-bottom where the beak sits
	y += 0.06 * max(0.0, y) * max(0.0, 1.0 - abs(z + 0.1) * 2.0)
	return HEAD_C + Vector((x * HEAD_R.x, y * HEAD_R.y, z * HEAD_R.z))


def head_surface(direction: Vector) -> tuple:
	"""Surface point and approximate normal of the head in a given direction from its centre."""
	d = direction.normalized()
	u = Vector((d.x / HEAD_R.x, d.y / HEAD_R.y, d.z / HEAD_R.z)).normalized()
	pt = head_point(u)
	n = Vector((u.x / HEAD_R.x, u.y / HEAD_R.y, u.z / HEAD_R.z)).normalized()
	return pt, n


def frame_from_normal(n: Vector, up: Vector = Vector((0, 0, 1))) -> Matrix:
	"""3x3 matrix whose Z is n, Y is up projected onto the plane."""
	z = n.normalized()
	y = (up - z * up.dot(z)).normalized()
	x = y.cross(z)
	m = Matrix((x, y, z)).transposed()
	return m


# --------------------------------------------------------------------------- bones

def neck_point(s: float) -> Vector:
	return bezier(NECK_P0, NECK_C, NECK_P1, s)


EYE_DIRS = {"L": Vector((-0.44, 0.86, 0.06)), "R": Vector((0.44, 0.86, 0.06))}


def build_bone_defs() -> list:
	defs = []
	defs.append(("root", (0, 0, 0), (0, 0.12, 0), None))
	defs.append(("body", (0, -0.01, HIP_Z + 0.02), (0, 0.03, 0.31), "root"))
	defs.append(("tail", tuple(BODY_C + rot_x(BODY_TILT) @ Vector((0, -0.10, -0.01))),
		tuple(BODY_C + rot_x(BODY_TILT) @ Vector((0, -0.20, -0.02))), "body"))
	parent = "body"
	n = 5
	for i in range(n):
		a = neck_point(i / n)
		b = neck_point((i + 1) / n)
		name = "neck_%d" % (i + 1)
		defs.append((name, tuple(a), tuple(b), parent))
		parent = name
	defs.append(("head", tuple(NECK_P1), tuple(NECK_P1 + Vector((0, 0, 0.12))), parent))
	beak_base, _n = head_surface(Vector((0, 1, -0.10)))
	axis = Vector((0, math.cos(BEAK_DOWN), -math.sin(BEAK_DOWN)))
	up_b = Vector((0, math.sin(BEAK_DOWN), math.cos(BEAK_DOWN)))
	hinge = beak_base - axis * 0.012 - up_b * 0.006
	defs.append(("jaw", tuple(hinge), tuple(hinge + axis * 0.06), "head"))
	for side, d in EYE_DIRS.items():
		pt, nrm = head_surface(d)
		defs.append(("eye_" + side, tuple(pt - nrm * 0.004), tuple(pt + nrm * 0.02), "head"))
	pom = HAT_C + rot_x(HAT_TILT) @ Vector((0, -0.018, 0.085))
	defs.append(("hat_pom", tuple(pom), tuple(pom + rot_x(HAT_TILT) @ Vector((0, 0, 0.05))), "head"))
	for side, sx in (("L", -1.0), ("R", 1.0)):
		sh, tip = wing_ends(sx)
		defs.append(("wing_" + side, tuple(sh), tuple(tip), "body"))
		hip = Vector((sx * LEG_X, -0.008, HIP_Z))
		ankle = Vector((sx * LEG_X, 0.0, 0.016))
		defs.append(("leg_" + side, tuple(hip), tuple(ankle), "root"))
		defs.append(("foot_" + side, tuple(ankle), tuple(ankle + Vector((sx * 0.01, 0.05, -0.008))), "leg_" + side))
	for side, tail in SCARF_TAILS.items():
		top = Vector((tail["x"], 0.0, tail["ztop"]))
		bot = Vector((tail["x"] + tail["slant"] * (tail["ztop"] - tail["zbot"]), 0.0, tail["zbot"]))
		defs.append(("scarf_" + side, (top.x, 0.12, top.z), (bot.x, 0.12, bot.z), "body"))
	return defs


def wing_frame(sx: float) -> Matrix:
	# tip points back and down; the outer face turns slightly outwards.
	return rot_z(sx * 0.06) @ rot_x(math.radians(62.0)) @ rot_y(sx * 0.10)


WING_LEN = 0.100


def wing_centre(sx: float) -> Vector:
	return Vector((sx * 0.106, 0.000, 0.240))


def wing_ends(sx: float) -> tuple:
	m = wing_frame(sx)
	c = wing_centre(sx)
	return c + m @ Vector((0, WING_LEN * 0.8, 0)), c + m @ Vector((0, -WING_LEN, 0))


SCARF_TAILS = {
	# goose's left tail hangs long and straight, right one shorter and kicked out
	"L": {"x": -0.017, "ztop": 0.345, "zbot": 0.170, "width": 0.040, "slant": 0.03},
	"R": {"x": 0.024, "ztop": 0.340, "zbot": 0.205, "width": 0.037, "slant": 0.16},
}


# --------------------------------------------------------------------------- mesh builder

class Builder:
	def __init__(self, bone_names: list):
		self.bm = bmesh.new()
		self.dl = self.bm.verts.layers.deform.verify()
		self.index = {n: i for i, n in enumerate(bone_names)}

	def _weigh(self, v, w: dict) -> None:
		total = sum(w.values())
		for b, x in w.items():
			if x > 1e-4:
				v[self.dl][self.index[b]] = x / total

	def _finish(self, verts: list, mat: str) -> None:
		faces = {f for v in verts for f in v.link_faces}
		for f in faces:
			f.material_index = MAT[mat]
			f.smooth = True

	def sphere(self, fn, mat: str, weights, seg: int = 48, rings: int = 32) -> list:
		ret = bmesh.ops.create_uvsphere(self.bm, u_segments=seg, v_segments=rings, radius=1.0)
		verts = ret["verts"]
		for v in verts:
			p = v.co.copy()
			v.co = fn(p)
			self._weigh(v, weights(v.co, p) if callable(weights) else weights)
		self._finish(verts, mat)
		return verts

	def grid_solid(self, rings: list, mat: str, close: bool = True) -> list:
		"""rings: list of (list[Vector], weights dict). Builds a tube and caps both ends."""
		bm = self.bm
		vrings = []
		allv = []
		for cos, w in rings:
			r = []
			for co in cos:
				v = bm.verts.new(co)
				self._weigh(v, w)
				r.append(v)
			vrings.append(r)
			allv.extend(r)
		seg = len(vrings[0])
		for i in range(len(vrings) - 1):
			a, b = vrings[i], vrings[i + 1]
			for j in range(seg):
				k = (j + 1) % seg
				bm.faces.new((a[j], a[k], b[k], b[j]))
		if close:
			for ring, w in ((vrings[0], rings[0][1]), (vrings[-1], rings[-1][1])):
				c = sum((v.co for v in ring), Vector()) / seg
				cv = bm.verts.new(c)
				self._weigh(cv, w)
				allv.append(cv)
				for j in range(seg):
					bm.faces.new((ring[j], ring[(j + 1) % seg], cv))
		self._finish(allv, mat)
		return allv

	def torus(self, centre: Vector, basis: Matrix, major: float, minor_rad: float, minor_up: float,
			mat: str, weights: dict, seg_u: int = 64, seg_v: int = 20, wobble=None) -> list:
		bm = self.bm
		grid = []
		allv = []
		for i in range(seg_u):
			a = TAU * i / seg_u
			row = []
			for j in range(seg_v):
				b = TAU * j / seg_v
				rr = major + minor_rad * math.cos(b)
				local = Vector((rr * math.cos(a), rr * math.sin(a), minor_up * math.sin(b)))
				if wobble:
					local = wobble(local, a, b)
				v = bm.verts.new(centre + basis @ local)
				self._weigh(v, weights)
				row.append(v)
				allv.append(v)
			grid.append(row)
		for i in range(seg_u):
			i2 = (i + 1) % seg_u
			for j in range(seg_v):
				j2 = (j + 1) % seg_v
				bm.faces.new((grid[i][j], grid[i2][j], grid[i2][j2], grid[i][j2]))
		self._finish(allv, mat)
		return allv


def body_bvh() -> BVHTree:
	bm = bmesh.new()
	ret = bmesh.ops.create_uvsphere(bm, u_segments=48, v_segments=32, radius=1.0)
	for v in ret["verts"]:
		v.co = body_point(v.co.copy())
	bm.normal_update()
	tree = BVHTree.FromBMesh(bm)
	bm.free()
	return tree


def build_mesh(bone_names: list) -> bpy.types.Mesh:
	b = Builder(bone_names)

	# ---- body (with tail tip weighted to the tail bone, top blended into the neck)
	def body_w(co: Vector, p: Vector) -> dict:
		k = max(0.0, p.normalized().dot(TAIL_DIR))
		t = smoothstep(0.72, 0.97, k)
		return {"body": 1.0 - t, "tail": t}

	b.sphere(body_point, "goose_white", body_w, seg=64, rings=48)

	# ---- neck tube, blended across the five neck bones and into the head
	rings = []
	steps = 44
	seg = 28
	for i in range(steps + 1):
		s = i / steps
		c = neck_point(s)
		tng = (neck_point(min(1.0, s + 1e-3)) - neck_point(max(0.0, s - 1e-3))).normalized()
		side = Vector((1, 0, 0))
		nrm = tng.cross(side).normalized()
		r = 0.0205 + 0.020 * (1.0 - s) ** 4 + 0.010 * s ** 6
		cos = [c + (side * math.cos(TAU * j / seg) + nrm * math.sin(TAU * j / seg)) * r for j in range(seg)]
		f = s * 5.0 - 0.5
		w = {}
		if f <= 0.0:
			w = {"neck_1": 1.0 - 0.0, "body": max(0.0, -f) * 0.6}
		elif f >= 4.0:
			h = smoothstep(4.0, 4.5, f)
			w = {"neck_5": 1.0 - h, "head": h}
		else:
			lo = int(math.floor(f))
			fr = f - lo
			w = {"neck_%d" % (lo + 1): 1.0 - fr, "neck_%d" % (lo + 2): fr}
		rings.append((cos, w))
	b.grid_solid(rings, "goose_white")

	# ---- head
	b.sphere(head_point, "goose_white", {"head": 1.0}, seg=56, rings=40)

	# ---- eyes: big glossy black ovals, half sunk into the head, each with a catchlight
	for side, d in EYE_DIRS.items():
		pt, nrm = head_surface(d)
		m = frame_from_normal(nrm)
		centre = pt - nrm * 0.0015

		def eye_fn(p, m=m, centre=centre):
			return centre + m @ Vector((p.x * 0.0165, p.y * 0.0285, p.z * 0.0065))

		b.sphere(eye_fn, "ink", {"eye_" + side: 1.0}, seg=32, rings=20)
		shine = centre + m @ Vector((0.0045 * (1 if side == "R" else -1) * -1, 0.010, 0.0058))

		def shine_fn(p, shine=shine, m=m):
			return shine + m @ Vector((p.x * 0.0048, p.y * 0.0058, p.z * 0.0022))

		b.sphere(shine_fn, "eye_shine", {"eye_" + side: 1.0}, seg=16, rings=10)

	# ---- beak: upper bill and lower jaw, rounded triangle pointing forward and down
	beak_base, _n = head_surface(Vector((0, 1, -0.10)))
	axis = Vector((0, math.cos(BEAK_DOWN), -math.sin(BEAK_DOWN)))
	up_b = Vector((0, math.sin(BEAK_DOWN), math.cos(BEAK_DOWN)))
	right = Vector((1, 0, 0))

	def upper_fn(p):
		v = clamp01((p.y + 1.0) * 0.5)
		width = 0.038 * (1.0 - 0.70 * v ** 1.2)
		th = (0.022 * (1.0 - 0.55 * v)) if p.z > 0 else 0.005
		base = beak_base - axis * 0.018
		# slight downward hook at the tip
		hook = -0.006 * v ** 3
		return base + axis * (v * 0.084) + right * (p.x * width) + up_b * (p.z * th + hook)

	b.sphere(upper_fn, "beak_orange", {"head": 1.0}, seg=40, rings=28)

	def lower_fn(p):
		v = clamp01((p.y + 1.0) * 0.5)
		width = 0.031 * (1.0 - 0.70 * v ** 1.2)
		th = 0.003 if p.z > 0 else 0.011 * (1.0 - 0.5 * v)
		base = beak_base - axis * 0.016 - up_b * 0.005
		return base + axis * (v * 0.068) + right * (p.x * width) + up_b * (p.z * th)

	b.sphere(lower_fn, "beak_orange", {"jaw": 1.0}, seg=32, rings=20)

	# ---- hat: felt crown, rolled teal band, fuzzy pom-pom
	hat_m = rot_x(HAT_TILT)

	def crown_fn(p):
		x, y, z = p
		if z < 0.0:
			z *= 0.25
		# floppy felt: the top slumps a little backwards and is slightly lumpy
		y -= 0.22 * max(0.0, z) ** 2.2
		lump = 1.0 + 0.025 * math.sin(5.0 * math.atan2(y, x) + 1.3) * max(0.0, z)
		q = Vector((x * 0.077 * lump, y * 0.081 * lump, z * 0.094))
		return HAT_C + hat_m @ q

	b.sphere(crown_fn, "felt_green", {"head": 1.0}, seg=48, rings=32)

	def band_wobble(local, a, _b):
		return local * (1.0 + 0.012 * math.sin(3.0 * a + 0.4))

	b.torus(HAT_C + hat_m @ Vector((0, 0, -0.004)), hat_m @ Matrix.Diagonal((1.0, 1.05, 1.0)),
		0.0735, 0.0175, 0.027, "felt_teal", {"head": 1.0}, seg_u=72, seg_v=24, wobble=band_wobble)

	pom_c = HAT_C + hat_m @ Vector((0, -0.018, 0.113))

	def pom_fn(p):
		th = math.atan2(p.y, p.x)
		ph = math.acos(max(-1.0, min(1.0, p.z)))
		fuzz = 1.0 + 0.035 * math.sin(11 * th) * math.sin(9 * ph) + 0.025 * math.sin(17 * th + 3 * ph)
		return pom_c + p * 0.030 * fuzz

	b.sphere(pom_fn, "felt_green", {"hat_pom": 1.0}, seg=40, rings=28)

	# ---- scarf: chunky wrap at the base of the neck plus two hanging tails lying on the chest
	wrap_c = Vector((0.0, 0.058, 0.352))
	wrap_m = rot_x(math.radians(-20.0))

	def wrap_wobble(local, a, _b):
		return local * (1.0 + 0.02 * math.sin(4.0 * a))

	b.torus(wrap_c, wrap_m, 0.038, 0.020, 0.030, "felt_green", {"body": 0.55, "neck_1": 0.45},
		seg_u=64, seg_v=20, wobble=wrap_wobble)

	tree = body_bvh()
	for side, tail in SCARF_TAILS.items():
		length = tail["ztop"] - tail["zbot"]
		x0 = tail["x"]
		slant = tail["slant"]
		width = tail["width"]

		def tail_w(co, p, length=length, ztop=tail["ztop"], side=side):
			f = clamp01((ztop - co.z) / length)
			sw = smoothstep(0.05, 0.6, f)
			return {"body": 1.0 - sw, "scarf_" + side: sw}

		def tail_fn(p, x0=x0, slant=slant, width=width, ztop=tail["ztop"], length=length):
			qx = spow(p.x, 0.30)
			qy = spow(p.y, 0.45)
			qz = spow(p.z, 0.30)
			z = ztop - (1.0 - qz) * 0.5 * length
			drop = ztop - z
			x = x0 + slant * drop + qx * width * 0.5
			hit = tree.ray_cast(Vector((x, 0.5, z)), Vector((0, -1, 0)))
			ys = hit[0].y if hit[0] is not None else 0.1
			# hangs slightly away from the chest towards the bottom
			y = ys + 0.003 + 0.010 * (drop / length) ** 2 + (qy + 1.0) * 0.5 * 0.0055
			return Vector((x, y, z))

		b.sphere(tail_fn, "felt_green", tail_w, seg=24, rings=40)

	# ---- wings: flattened teardrops hugging the sides
	for side, sx in (("L", -1.0), ("R", 1.0)):
		m = wing_frame(sx)
		c = wing_centre(sx)

		def wing_fn(p, m=m, c=c, sx=sx):
			v = clamp01((p.y + 1.0) * 0.5)  # 1 at shoulder, 0 at tip
			s = 0.22 + 0.78 * v ** 0.55
			cup = -sx * 0.010 * (1.0 - p.z * p.z) * s  # curve to hug the body
			q = Vector((p.x * 0.018 * s + cup, p.y * WING_LEN, p.z * 0.058 * s))
			return c + m @ q

		b.sphere(wing_fn, "goose_white", {"wing_" + side: 1.0}, seg=40, rings=28)

	# ---- legs and webbed feet
	for side, sx in (("L", -1.0), ("R", 1.0)):
		hip = Vector((sx * LEG_X, -0.008, HIP_Z))
		ankle = Vector((sx * LEG_X, 0.0, 0.016))
		mid = (hip + ankle) * 0.5
		half = (hip - ankle).length * 0.5
		r = 0.0105

		def leg_fn(p, mid=mid, half=half, r=r):
			return mid + Vector((p.x * r, p.y * r, p.z * r + math.copysign(half, p.z)))

		b.sphere(leg_fn, "beak_orange", {"leg_" + side: 1.0}, seg=20, rings=16)

		foot_m = rot_z(-sx * 0.20)

		def foot_fn(p, ankle=ankle, foot_m=foot_m):
			x, y, z = p
			v = clamp01((y + 1.0) * 0.5)  # 0 heel, 1 toes
			width = 0.008 + 0.036 * v ** 0.8
			scallop = 0.006 * math.cos(3.0 * math.pi * x) * v ** 3
			fy = -0.014 + v * 0.068 + scallop
			fz = z * 0.0065 * (1.0 - 0.4 * v) + 0.006
			return ankle + foot_m @ Vector((x * width, fy, fz - 0.016))

		b.sphere(foot_fn, "beak_orange", {"foot_" + side: 1.0}, seg=40, rings=24)

	bmesh.ops.recalc_face_normals(b.bm, faces=b.bm.faces[:])
	me = bpy.data.meshes.new("GooseMesh")
	b.bm.to_mesh(me)
	b.bm.free()
	return me


def make_material(name: str, hex_col: str) -> bpy.types.Material:
	mat = bpy.data.materials.new(name)
	bsdf = mat.node_tree.nodes.get("Principled BSDF")
	col = srgb(hex_col)
	bsdf.inputs["Base Color"].default_value = col
	bsdf.inputs["Roughness"].default_value = 0.55 if name in ("ink", "eye_shine") else 0.95
	bsdf.inputs["Metallic"].default_value = 0.0
	mat.diffuse_color = col
	return mat


# --------------------------------------------------------------------------- animation

def keys(t: float, pts: list) -> float:
	"""Smoothstep interpolation through (time, value) pairs."""
	if t <= pts[0][0]:
		return pts[0][1]
	for (t0, v0), (t1, v1) in zip(pts, pts[1:]):
		if t <= t1:
			u = smoothstep(t0, t1, t)
			return v0 + (v1 - v0) * u
	return pts[-1][1]


class Pose(dict):
	def set(self, bone: str, pitch=0.0, roll=0.0, yaw=0.0, loc=(0.0, 0.0, 0.0), scale=(1.0, 1.0, 1.0)):
		# wings yaw out first, then roll up, so "roll" always lifts the wing tip
		order = "ZYX" if bone.startswith("wing_") else "XYZ"
		e = self.setdefault(bone, {"pitch": 0.0, "roll": 0.0, "yaw": 0.0, "loc": Vector(), "scale": Vector((1, 1, 1)), "order": order})
		e["pitch"] += pitch
		e["roll"] += roll
		e["yaw"] += yaw
		e["loc"] = e["loc"] + Vector(loc)
		e["scale"] = Vector((e["scale"].x * scale[0], e["scale"].y * scale[1], e["scale"].z * scale[2]))
		return self


NECKS = ["neck_1", "neck_2", "neck_3", "neck_4", "neck_5"]


def neck_curve(pose: Pose, pitches: list, yaws=None, rolls=None) -> float:
	for i, n in enumerate(NECKS):
		pose.set(n, pitch=pitches[i], yaw=(yaws[i] if yaws else 0.0), roll=(rolls[i] if rolls else 0.0))
	return sum(pitches)


def blink(pose: Pose, t: float, at: float, dur: float = 0.06) -> None:
	d = abs(t - at) / (dur * 0.5)
	s = 1.0 if d >= 1.0 else 0.12 + 0.88 * d * d
	for side in ("L", "R"):
		pose.set("eye_" + side, scale=(1.0, 1.0, s))


def legs_cycle(pose: Pose, ph: float, swing: float, lift: float, toe: float, splay: float = 0.0) -> None:
	for side, off in (("L", 0.0), ("R", math.pi)):
		a = ph + off
		sw = swing * math.sin(a)
		up = max(0.0, math.cos(a))
		pose.set("leg_" + side, pitch=sw, roll=(-1 if side == "L" else 1) * splay, loc=(0, 0, lift * up))
		# keep the foot flat on the ground in stance, toes droop while lifted
		pose.set("foot_" + side, pitch=-sw - toe * up)


def anim_idle(t: float) -> Pose:
	p = Pose()
	ph = TAU * t
	breath = math.sin(ph * 2)
	p.set("body", pitch=0.02 * breath, loc=(0, 0, 0.002 * breath), scale=(1 + 0.014 * breath, 1 + 0.01 * breath, 1))
	# glance left, pause, glance right, with a curious head tilt
	look = keys(t, [(0, 0), (0.12, 0.38), (0.40, 0.38), (0.52, -0.30), (0.78, -0.30), (0.92, 0.0), (1.0, 0.0)])
	tilt = keys(t, [(0, 0), (0.14, 0.22), (0.38, 0.22), (0.54, -0.16), (0.76, -0.16), (0.92, 0.0), (1.0, 0.0)])
	sway = 0.04 * math.sin(ph)
	neck_curve(p, [0.02 * breath, 0.015, sway, -sway * 0.5, 0.0], yaws=[0, 0.02 * look, 0.05 * look, 0.08 * look, 0.1 * look])
	p.set("head", pitch=-0.03 * breath, yaw=look * 0.75, roll=tilt)
	blink(p, t, 0.30)
	blink(p, t, 0.86)
	wag = math.sin(ph * 8) * keys(t, [(0, 0), (0.6, 0), (0.66, 1), (0.8, 1), (0.86, 0), (1, 0)])
	p.set("tail", yaw=0.35 * wag, pitch=0.05 * breath)
	for side, sx in (("L", -1), ("R", 1)):
		p.set("wing_" + side, roll=-sx * 0.025 * (1 + breath))
		p.set("scarf_" + side, pitch=0.03 * math.sin(ph * 2 + 0.8))
	p.set("hat_pom", pitch=0.05 * math.sin(ph * 2 + 1.2), roll=0.08 * tilt)
	return p


def anim_walk(t: float) -> Pose:
	p = Pose()
	ph = TAU * t
	legs_cycle(p, ph, 0.50, 0.028, 0.35)
	roll = 0.13 * math.sin(ph)
	bob = 0.010 * math.cos(2 * ph)
	p.set("body", pitch=-0.06 + 0.03 * math.cos(2 * ph), roll=roll, yaw=0.07 * math.sin(ph), loc=(0, 0, 0.004 + bob))
	# the classic forward-back head bob, plus counter-roll so the head stays steady
	push = math.sin(2 * ph - 0.6)
	total = neck_curve(p, [-0.05 - 0.05 * push, -0.03, -0.02 * push, 0.03 * push, 0.04 * push],
		rolls=[-roll * 0.3, -roll * 0.2, -roll * 0.15, -roll * 0.1, 0])
	p.set("head", pitch=-(total - 0.06) * 0.85, roll=-roll * 0.2, yaw=-0.05 * math.sin(ph))
	p.set("jaw", pitch=-0.02)
	p.set("tail", yaw=0.28 * math.sin(ph + 0.7), pitch=0.05 * math.cos(2 * ph))
	for side, sx in (("L", -1), ("R", 1)):
		p.set("wing_" + side, roll=-sx * (0.06 + 0.05 * math.sin(2 * ph + 0.4)), pitch=0.04 * math.sin(2 * ph))
		p.set("scarf_" + side, pitch=0.16 * math.sin(2 * ph - 1.3), roll=0.12 * math.sin(ph - 1.0))
	p.set("hat_pom", pitch=0.22 * math.sin(2 * ph - 1.4), roll=0.25 * math.sin(ph - 1.2))
	blink(p, t, 0.55, 0.12)
	return p


def anim_run(t: float) -> Pose:
	p = Pose()
	ph = TAU * t
	legs_cycle(p, ph, 0.80, 0.055, 0.55)
	roll = 0.09 * math.sin(ph)
	p.set("body", pitch=-0.30 + 0.04 * math.cos(2 * ph), roll=roll, yaw=0.05 * math.sin(ph),
		loc=(0, 0, 0.012 + 0.018 * math.cos(2 * ph)))
	total = neck_curve(p, [-0.35, -0.22 + 0.04 * math.sin(2 * ph), -0.12, 0.05, 0.12])
	p.set("head", pitch=-(total - 0.30) * 0.95 + 0.06 * math.sin(2 * ph), roll=-roll * 0.5)
	p.set("jaw", pitch=-0.25 - 0.08 * math.sin(2 * ph))
	p.set("tail", yaw=0.2 * math.sin(ph + 0.5), pitch=0.2)
	flap = math.sin(2 * ph + 0.5)
	for side, sx in (("L", -1), ("R", 1)):
		p.set("wing_" + side, roll=-sx * (0.45 + 0.35 * flap), yaw=sx * (0.75 + 0.15 * flap))
		p.set("scarf_" + side, pitch=0.55 + 0.15 * math.sin(2 * ph - 1.0), roll=0.15 * math.sin(ph))
	p.set("hat_pom", pitch=-0.45 + 0.2 * math.sin(2 * ph - 1.2), roll=0.2 * math.sin(ph - 1.0))
	return p


def sneak_base(p: Pose, ph: float, bob: float = 0.0) -> None:
	p.set("body", pitch=-0.24, loc=(0, -0.006, -0.028 + bob))
	sway = 0.05 * math.sin(ph)
	total = neck_curve(p, [-0.62, -0.42, -0.10, 0.22, 0.30], yaws=[0, sway * 0.4, sway * 0.6, sway, sway])
	p.set("head", pitch=-(total - 0.24) - 0.06, yaw=-sway * 2.0)
	p.set("tail", pitch=0.30)
	for side, sx in (("L", -1), ("R", 1)):
		p.set("wing_" + side, roll=sx * 0.03, pitch=0.12)
		p.set("scarf_" + side, pitch=0.20)
	p.set("hat_pom", pitch=-0.25)


def anim_sneak_idle(t: float) -> Pose:
	p = Pose()
	ph = TAU * t
	sneak_base(p, ph, 0.003 * math.sin(2 * ph))
	p.set("tail", yaw=0.12 * math.sin(4 * ph))
	# shifty eyes: quick look left and right
	look = keys(t, [(0, 0), (0.15, 0.25), (0.40, 0.25), (0.5, -0.25), (0.75, -0.25), (0.88, 0), (1, 0)])
	p.set("head", yaw=look)
	blink(p, t, 0.62)
	p.set("hat_pom", pitch=0.05 * math.sin(2 * ph))
	return p


def anim_sneak_walk(t: float) -> Pose:
	p = Pose()
	ph = TAU * t
	legs_cycle(p, ph, 0.42, 0.040, 0.70)  # high, tiptoe steps
	sneak_base(p, ph * 0.5, 0.004 * math.cos(2 * ph))
	p.set("body", roll=0.05 * math.sin(ph))
	p.set("tail", yaw=0.15 * math.sin(ph + 0.6))
	for side, sx in (("L", -1), ("R", 1)):
		p.set("scarf_" + side, pitch=0.06 * math.sin(2 * ph - 1.0))
	p.set("hat_pom", pitch=0.10 * math.sin(2 * ph - 1.0), roll=0.08 * math.sin(ph - 1))
	return p


def anim_honk(t: float) -> Pose:
	p = Pose()
	# wind-up (neck pulls back, chest puffs), then a full-body HONK thrust, then settle
	back = keys(t, [(0, 0), (0.22, 1), (0.36, -1), (0.72, -1), (1, 0)])
	open_ = keys(t, [(0, 0), (0.25, 0.05), (0.36, 1), (0.66, 1), (0.85, 0), (1, 0)])
	puff = keys(t, [(0, 0), (0.22, 1), (0.40, 0.6), (1, 0)])
	shake = math.sin(t * TAU * 6) * keys(t, [(0, 0), (0.36, 0), (0.42, 1), (0.66, 1), (0.8, 0), (1, 0)])
	p.set("body", pitch=0.12 * back, scale=(1 + 0.05 * puff, 1 + 0.04 * puff, 1 + 0.03 * puff))
	total = neck_curve(p, [0.10 * back, 0.12 * back, 0.08 * back - 0.03 * shake, 0.05 * back, 0.04 * back])
	p.set("head", pitch=-total * 0.4 + 0.32 * open_ + 0.04 * shake, roll=0.05 * shake)
	p.set("jaw", pitch=-1.0 * open_)
	for side in ("L", "R"):
		p.set("eye_" + side, scale=(1 + 0.12 * open_, 1, 1 + 0.15 * open_))
	for side, sx in (("L", -1), ("R", 1)):
		p.set("wing_" + side, roll=-sx * (0.35 * open_ + 0.1 * puff), yaw=sx * (0.7 * open_ + 0.15 * puff))
		p.set("scarf_" + side, pitch=0.25 * open_ + 0.1 * shake)
	p.set("tail", pitch=0.3 * open_, yaw=0.2 * shake)
	p.set("hat_pom", pitch=-0.35 * open_ + 0.25 * back, roll=0.2 * shake)
	return p


def anim_flap(t: float) -> Pose:
	p = Pose()
	env = keys(t, [(0, 0), (0.12, 1), (0.82, 1), (1, 0)])
	beat = math.sin(t * TAU * 3.0 - 0.6)
	lift = env * (0.5 + 0.5 * beat)
	p.set("body", pitch=0.18 * env, loc=(0, 0, 0.03 * env + 0.012 * beat * env))
	total = neck_curve(p, [0.08 * env, 0.06 * env, 0.0, -0.05 * env, -0.05 * env])
	p.set("head", pitch=-total * 0.6 + 0.12 * env)
	p.set("jaw", pitch=-0.3 * env)
	for side, sx in (("L", -1), ("R", 1)):
		# raise right up and out, then beat
		p.set("wing_" + side, roll=-sx * (1.25 * env + 0.6 * beat * env), yaw=sx * 1.15 * env)
		p.set("scarf_" + side, pitch=0.3 * env - 0.2 * beat * env)
		p.set("leg_" + side, pitch=0.12 * env * (1 if side == "L" else -1) * 0.5)
		p.set("foot_" + side, pitch=-0.3 * env)
	p.set("tail", pitch=0.35 * env, yaw=0.25 * math.sin(t * TAU * 5) * env)
	p.set("hat_pom", pitch=0.3 * beat * env)
	p.set("leg_L", loc=(0, 0, 0.0))
	return p


def anim_grab(t: float) -> Pose:
	p = Pose()
	dip = keys(t, [(0, 0), (0.42, 1), (0.58, 1), (1, 0)])
	open_ = keys(t, [(0, 0), (0.2, 0.0), (0.36, 1), (0.48, 1), (0.56, 0), (1, 0)])
	p.set("body", pitch=-0.42 * dip, loc=(0, 0.0, -0.025 * dip))
	total = neck_curve(p, [-0.44 * dip, -0.40 * dip, -0.30 * dip, -0.20 * dip, -0.10 * dip])
	p.set("head", pitch=0.35 * dip)
	p.set("jaw", pitch=-0.6 * open_)
	p.set("tail", pitch=0.4 * dip, yaw=0.15 * math.sin(t * TAU * 3) * dip)
	for side, sx in (("L", -1), ("R", 1)):
		p.set("wing_" + side, roll=-sx * 0.25 * dip, pitch=0.15 * dip)
		p.set("scarf_" + side, pitch=0.5 * dip)
	p.set("hat_pom", pitch=-0.4 * dip)
	return p


def anim_grab_high(t: float) -> Pose:
	"""Snatch something above head height: crouch, hop, stretch the neck right up, bite, land."""
	p = Pose()
	up = keys(t, [(0, 0), (0.16, -0.35), (0.40, 1), (0.60, 1), (0.84, 0), (1, 0)])
	hop = keys(t, [(0, 0), (0.18, 0), (0.40, 1), (0.58, 1), (0.80, 0), (1, 0)])
	crouch = keys(t, [(0, 0), (0.16, 1), (0.30, 0), (0.80, 0), (0.88, 0.6), (1, 0)])
	open_ = keys(t, [(0, 0), (0.28, 0), (0.38, 1), (0.48, 1), (0.54, 0), (1, 0)])
	p.set("root", loc=(0, 0, 0.24 * hop - 0.02 * crouch))
	p.set("body", pitch=0.06 * max(0.0, up) - 0.12 * crouch)
	# cartoon stretch: each neck joint slides up its parent, so the neck gets longer
	reach = max(0.0, up)
	for n in NECKS[1:]:
		p.set(n, pitch=-0.04 * reach, loc=(0, 0, 0.06 * reach))
	p.set("neck_1", pitch=-0.08 * reach - 0.25 * crouch)
	p.set("head", pitch=0.85 * reach + 0.2 * crouch, loc=(0, 0, 0.06 * reach))
	p.set("jaw", pitch=-0.8 * open_)
	beat = math.sin(t * TAU * 4.0)
	for side, sx in (("L", -1), ("R", 1)):
		p.set("wing_" + side, roll=-sx * (0.9 * hop + 0.35 * beat * hop), yaw=sx * 0.9 * hop)
		p.set("foot_" + side, pitch=-0.6 * hop)
		p.set("leg_" + side, pitch=(0.1 if side == "L" else -0.1) * hop)
		p.set("scarf_" + side, pitch=-0.2 * hop + 0.3 * crouch)
	p.set("tail", pitch=-0.2 * hop, yaw=0.25 * math.sin(t * TAU * 3) * hop)
	p.set("hat_pom", pitch=0.4 * crouch - 0.3 * hop)
	return p


# name, frames, loops, pose function
ANIMS = [
	("idle", 96, True, anim_idle),
	("walk", 20, True, anim_walk),
	("run", 14, True, anim_run),
	("sneak_idle", 72, True, anim_sneak_idle),
	("sneak_walk", 32, True, anim_sneak_walk),
	("honk", 20, False, anim_honk),
	("flap", 28, False, anim_flap),
	("grab", 16, False, anim_grab),
	("grab_high", 24, False, anim_grab_high),
]


def apply_pose(arm: bpy.types.Object, pose: Pose, rest_q: dict) -> None:
	for pb in arm.pose.bones:
		e = pose.get(pb.name)
		rq = rest_q[pb.name]
		if e is None:
			pb.rotation_quaternion = Quaternion()
			pb.location = Vector()
			pb.scale = Vector((1, 1, 1))
			continue
		q = Euler((e["pitch"], e["roll"], e["yaw"]), e["order"]).to_quaternion()
		pb.rotation_quaternion = rq.inverted() @ q @ rq
		pb.location = rq.inverted() @ e["loc"]
		s = e["scale"]
		m = rq.to_matrix()
		local = []
		for i in range(3):
			a = m.col[i]
			wsum = abs(a.x) + abs(a.y) + abs(a.z)
			local.append((abs(a.x) * s.x + abs(a.y) * s.y + abs(a.z) * s.z) / wsum)
		pb.scale = Vector(local)


def bake_actions(arm: bpy.types.Object) -> None:
	rest_q = {pb.name: pb.bone.matrix_local.to_quaternion() for pb in arm.pose.bones}
	for pb in arm.pose.bones:
		pb.rotation_mode = "QUATERNION"
	ad = arm.animation_data_create()
	for name, frames, _loop, fn in ANIMS:
		act = bpy.data.actions.new(name)
		act.use_fake_user = True
		ad.action = act
		for f in range(frames + 1):
			t = f / frames
			# loops end exactly on their first pose
			apply_pose(arm, fn(t % 1.0 if _loop else t), rest_q)
			for pb in arm.pose.bones:
				pb.keyframe_insert("rotation_quaternion", frame=f, group=pb.name)
				pb.keyframe_insert("location", frame=f, group=pb.name)
				pb.keyframe_insert("scale", frame=f, group=pb.name)
		act.use_frame_range = True
		act.frame_start = 0
		act.frame_end = frames
		track = ad.nla_tracks.new()
		track.name = name
		track.strips.new(name, 0, act)
		track.mute = True
	ad.action = None
	for pb in arm.pose.bones:
		pb.rotation_quaternion = Quaternion()
		pb.location = Vector()
		pb.scale = Vector((1, 1, 1))


# --------------------------------------------------------------------------- scene

def build() -> bpy.types.Object:
	bpy.ops.wm.read_factory_settings(use_empty=True)
	scene = bpy.context.scene
	scene.render.fps = FPS

	defs = build_bone_defs()
	names = [d[0] for d in defs]

	arm_data = bpy.data.armatures.new("GooseRig")
	arm = bpy.data.objects.new("GooseRig", arm_data)
	scene.collection.objects.link(arm)
	bpy.context.view_layer.objects.active = arm
	bpy.ops.object.mode_set(mode="EDIT")
	for name, head, tail, parent in defs:
		eb = arm_data.edit_bones.new(name)
		eb.head = head
		eb.tail = tail
		eb.roll = 0.0
		if parent:
			eb.parent = arm_data.edit_bones[parent]
	bpy.ops.object.mode_set(mode="OBJECT")
	arm_data.bones["root"].use_deform = False

	me = build_mesh(names)
	for name, col in MATERIALS:
		me.materials.append(make_material(name, col))
	obj = bpy.data.objects.new("Goose", me)
	scene.collection.objects.link(obj)
	for n in names:
		obj.vertex_groups.new(name=n)
	obj.parent = arm
	mod = obj.modifiers.new("Armature", "ARMATURE")
	mod.object = arm

	bake_actions(arm)
	scene.frame_start = 0
	scene.frame_end = 96
	return arm


def export() -> None:
	os.makedirs(os.path.dirname(OUT), exist_ok=True)
	bpy.ops.export_scene.gltf(
		filepath=OUT,
		export_format="GLB",
		export_yup=True,
		export_apply=False,
		export_animations=True,
		export_animation_mode="ACTIONS",
		export_force_sampling=True,
		export_frame_step=1,
		export_def_bones=False,
		export_skins=True,
		export_morph=False,
		export_materials="EXPORT",
	)
	print("Exported", OUT)


if __name__ == "__main__":
	build()
	export()
