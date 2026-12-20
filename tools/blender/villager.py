"""Parametric villager builder.

Run headless:
    /Applications/Blender.app/Contents/MacOS/Blender -b -P tools/blender/villager.py [-- fisher skater]

Every villager shares one bone hierarchy (names below) and one animation set
(`villager_anims.py`); only proportions, colours and accessories change. To add
a person for a later level, add an entry to CHARACTERS built from `spec(...)`.

Coordinates (Blender): Z up, character faces +Y (glTF export turns this into
Godot -Z forward), right hand side is +X, 1 unit = 1 metre, feet on Z=0.

Attachment bones:
  head_top  crown of the skull; rest axes match Godot node axes (Y up, -Z forward).
  grip_r / grip_l  centre of the mitten, for held items. Its axes match Godot node axes when the
                   forearm is level and pointing forward (carry_walk, sit); in the bind pose the
                   arm hangs, so there it is pitched 90 degrees (+Y forward, +Z up).
  hand_r / hand_l  wrist; local +Y runs down the hand, +Z points forward at rest.
"""

import math
import os
import sys

import bmesh
import bpy
from mathutils import Matrix, Vector

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import importlib  # noqa: E402

import villager_anims as anims  # noqa: E402

importlib.reload(anims)

ROOT = os.path.abspath(os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", ".."))
OUT_DIR = os.path.join(ROOT, "assets", "villagers")

# --- palette ---------------------------------------------------------------------------------
SNOW = "#F4F7FB"
SNOW_SHADOW = "#C9D6EA"
ICE = "#A9D8E8"
PINE = "#2F6B4A"
GOOSE_WHITE = "#FBFAF5"
TEAL = "#2B6F8A"
INK = "#26222B"
WOOD = "#B9774A"
BRICK = "#C4553F"
MUSTARD = "#E3B341"
PLUM = "#7A4B7A"
LAMP = "#FFD98A"

# Skin and hair tones (not in the scene palette; chosen to sit well beside it).
SKIN_LIGHT = "#F2C6A2"
SKIN_MEDIUM = "#D29A72"
SKIN_DEEP = "#8A5A3C"
SKIN_WARM = "#B57A52"

TORSO_PROFILES = {
	# (u along hem->neck, width factor, depth factor, forward offset factor)
	"barrel": [(0.0, 0.90, 0.88, 0.00), (0.18, 0.99, 0.98, 0.03), (0.42, 1.00, 1.00, 0.05),
			   (0.66, 0.96, 0.93, 0.03), (0.82, 0.86, 0.80, 0.00), (0.92, 0.66, 0.62, -0.02),
			   (1.0, 0.30, 0.30, -0.02)],
	"lanky": [(0.0, 0.84, 0.84, 0.00), (0.25, 0.84, 0.86, 0.00), (0.55, 0.92, 0.94, 0.02),
			  (0.78, 1.00, 0.90, 0.00), (0.90, 0.88, 0.76, 0.00), (0.97, 0.58, 0.55, 0.00),
			  (1.0, 0.36, 0.40, 0.00)],
	"pear": [(0.0, 1.08, 1.00, 0.00), (0.22, 1.00, 0.98, 0.02), (0.46, 0.90, 0.93, 0.04),
			 (0.66, 0.92, 0.98, 0.06), (0.82, 0.84, 0.80, 0.02), (0.93, 0.58, 0.56, 0.00),
			 (1.0, 0.30, 0.32, 0.00)],
}


def spec(**kw) -> dict:
	"""Character parameters with defaults. See CHARACTERS for examples."""
	s = dict(
		name="villager",
		height=1.65,       # crown of the skull, metres
		build=0.5,         # 0 thin .. 1 stout
		leg_ratio=0.48,    # share of the body span (ankle to neck) taken by the legs
		arm_ratio=0.80,    # arm length (shoulder to wrist) as a share of torso length
		head_scale=1.0,
		ankle_h=0.09,
		hem_drop=0.10,     # how far the coat hangs below the hip joints
		profile="barrel",
		skin=SKIN_MEDIUM,
		blush="#E58C7C",
		nose=(1.0, 1.0, 1.0),  # size multipliers x, y(out), z
		nose_colour=None,
		hair=INK,
		hair_style="short",    # short | bob | horseshoe | messy | bun
		hat=None,              # None | baker_cap | flat_cap | beret | bobble | peaked_cap (colour is hat_colour)
		hat_colour=SNOW,
		hat_trim=None,         # band and bobble colour; defaults to a darker hat_colour
		beard=False,
		brow_size=1.0,
		mouth="smile",         # smile | grin | none
		coat=PLUM,
		coat_felt=False,
		sleeves=None,          # sleeve colour when it differs from the coat (body-warmers)
		stripes=None,          # (colour, [(u0, u1), ...]) bands on the torso and sleeves
		cuffs=None,
		trousers=INK,
		boots=WOOD,
		boot_style="boot",     # boot | welly | skate
		mittens=BRICK,
		collar="roll",         # roll | funnel | scarf
		collar_colour=None,
		apron=None,            # colour
		apron_pocket=None,
		hood=False,
		toggles=None,          # colour of coat toggles
		pockets=False,
	)
	s.update(kw)
	return s


CHARACTERS = {
	"fisher": spec(
		name="fisher", height=1.60, build=1.0, leg_ratio=0.45, arm_ratio=0.80, head_scale=1.04,
		hem_drop=0.12, profile="barrel",
		skin=SKIN_LIGHT, nose=(1.35, 1.25, 1.2), nose_colour="#E7957F",
		hair="#E6E4DF", hair_style="horseshoe", beard=True, brow_size=1.5, mouth="none",
		coat=MUSTARD, trousers=TEAL, boots=PINE, boot_style="welly", mittens=BRICK,
		collar="funnel", hood=True, toggles=WOOD, pockets=True,
	),
	"skater": spec(
		name="skater", height=1.78, build=0.05, leg_ratio=0.56, arm_ratio=0.92, head_scale=1.0,
		ankle_h=0.16, hem_drop=0.05, profile="lanky",
		skin=SKIN_DEEP, blush="#B9675A", nose=(0.8, 0.85, 0.85),
		hair="#2E211D", hair_style="messy", brow_size=1.0, mouth="grin",
		coat=BRICK, coat_felt=True, stripes=(SNOW, [(0.52, 0.60), (0.68, 0.76)]),
		trousers=INK, boots=GOOSE_WHITE, boot_style="skate", mittens=TEAL,
		collar="roll",
	),
	"hut_keeper": spec(
		name="hut_keeper", height=1.60, build=0.62, leg_ratio=0.46, arm_ratio=0.82, head_scale=1.0,
		hem_drop=0.24, profile="pear",
		skin=SKIN_MEDIUM, nose=(0.95, 0.9, 0.9),
		hair="#7A3B2A", hair_style="bob", brow_size=1.1, mouth="grin",
		coat=PLUM, trousers=INK, boots=WOOD, mittens=MUSTARD,
		collar="scarf", collar_colour=TEAL, apron=LAMP, apron_pocket=BRICK,
	),

	"baker": spec(
		name="baker", height=1.88, build=0.85, leg_ratio=0.46, arm_ratio=0.80, head_scale=1.02,
		hem_drop=0.14, profile="barrel",
		skin=SKIN_MEDIUM, blush="#E0705F", nose=(1.0, 1.0, 1.0),
		hair="#8A5A3C", hair_style="short", brow_size=1.1, mouth="grin",
		hat="baker_cap", hat_colour=SNOW,
		coat=SNOW, trousers=PINE, boots=WOOD, mittens=SNOW_SHADOW,
		collar="roll", collar_colour=SNOW, apron=BRICK, apron_pocket="#A8432F",
	),
	"greengrocer": spec(
		name="greengrocer", height=1.50, build=1.0, leg_ratio=0.42, arm_ratio=0.78, head_scale=1.06,
		hem_drop=0.05, profile="barrel",
		skin=SKIN_LIGHT, blush="#E0705F", nose=(1.2, 1.1, 1.1), nose_colour="#E7957F",
		hair="#5A3A2A", hair_style="horseshoe", brow_size=1.9, mouth="smile",
		coat=PINE, trousers="#3A3340", boots=INK, boot_style="welly", mittens=MUSTARD,
		collar="roll", collar_colour="#245439",
		apron=MUSTARD, apron_pocket=WOOD, pockets=False,
	),
	"knitter": spec(
		name="knitter", height=1.50, build=0.05, leg_ratio=0.45, arm_ratio=0.84, head_scale=1.05,
		hem_drop=0.18, profile="pear",
		skin=SKIN_LIGHT, blush="#EBA79A", nose=(0.9, 0.9, 0.95),
		hair="#A3A8B3", hair_style="bun", brow_size=0.8, mouth="smile",
		coat=TEAL, coat_felt=True, trousers=PLUM, boots="#4A4450", mittens=PLUM,
		collar="scarf", collar_colour=PLUM,
	),
	"shopper": spec(
		name="shopper", height=1.70, build=0.25, leg_ratio=0.50, arm_ratio=0.86, head_scale=1.0,
		hem_drop=0.07, profile="lanky",
		skin=SKIN_WARM, blush="#A8604F", nose=(1.0, 0.95, 0.95),
		hair="#3A2A22", hair_style="messy", brow_size=1.0, mouth="smile",
		coat=ICE, stripes=(TEAL, [(0.40, 0.47), (0.56, 0.63), (0.72, 0.79)]),
		trousers=PLUM, boots=TEAL, mittens=GOOSE_WHITE,
		collar="funnel", hood=True, toggles=WOOD,
	),

	# Level 3, Sledging Hill. The sledger wears a separate bobble-hat item on head_top, so her
	# hair is the close "short" cap.
	"hire_keeper": spec(
		name="hire_keeper", height=1.66, build=0.8, leg_ratio=0.47, arm_ratio=0.82, head_scale=1.02,
		hem_drop=0.03, profile="barrel",
		skin=SKIN_WARM, blush="#A8604F", nose=(1.2, 1.1, 1.1),
		hair="#4A4450", hair_style="short", brow_size=1.5, mouth="smile",
		hat="flat_cap", hat_colour=MUSTARD, hat_trim="#B88A2E",
		coat=TEAL, sleeves=MUSTARD, cuffs="#B88A2E", trousers="#4A4450", boots=WOOD, mittens=WOOD,
		collar="funnel", toggles=MUSTARD, pockets=True,
	),
	"sledger": spec(
		name="sledger", height=1.60, build=0.12, leg_ratio=0.53, arm_ratio=0.88, head_scale=1.03,
		hem_drop=0.02, profile="lanky",
		skin=SKIN_MEDIUM, blush="#E0705F", nose=(0.85, 0.9, 0.9),
		hair="#E0B45C", hair_style="short", brow_size=0.9, mouth="grin",
		coat=BRICK, cuffs=SNOW, trousers=PINE, boots=SNOW, mittens=MUSTARD,
		collar="roll", collar_colour=SNOW,
	),
	"sculptor": spec(
		name="sculptor", height=1.84, build=0.0, leg_ratio=0.52, arm_ratio=0.94, head_scale=0.96,
		hem_drop=0.24, profile="lanky",
		skin=SKIN_DEEP, blush="#B9675A", nose=(0.9, 1.1, 1.0),
		hair="#2E211D", hair_style="short", brow_size=1.0, mouth="smile",
		hat="beret", hat_colour=MUSTARD, hat_trim="#B88A2E",
		coat=PLUM, trousers=INK, boots="#4A4450", mittens=ICE,
		collar="scarf", collar_colour=MUSTARD,
	),
	"fort_builder": spec(
		name="fort_builder", height=1.44, build=1.0, leg_ratio=0.41, arm_ratio=0.78, head_scale=1.08,
		hem_drop=0.14, profile="pear",
		skin=SKIN_LIGHT, blush="#E58C7C", nose=(1.05, 1.0, 1.0), nose_colour="#E7957F",
		hair="#7A3B2A", hair_style="short", brow_size=1.2, mouth="grin",
		hat="bobble", hat_colour=BRICK, hat_trim=SNOW,
		coat=PINE, cuffs=BRICK, trousers=SNOW_SHADOW, boots=BRICK, mittens=BRICK,
		collar="funnel", hood=True, toggles=BRICK, pockets=True,
	),

	# Level 4, Railway Station.
	"station_master": spec(
		name="station_master", height=1.80, build=0.95, leg_ratio=0.46, arm_ratio=0.80, head_scale=0.98,
		hem_drop=0.20, profile="barrel",
		skin=SKIN_LIGHT, blush="#D9806F", nose=(1.25, 1.15, 1.15), nose_colour="#E7957F",
		hair="#E6E4DF", hair_style="short", beard=True, brow_size=1.5, mouth="none",
		hat="peaked_cap", hat_colour=INK, hat_trim=MUSTARD,
		coat=INK, cuffs=MUSTARD, trousers=TEAL, boots=INK, mittens=GOOSE_WHITE,
		collar="funnel", toggles=MUSTARD, pockets=True,
	),
	"porter": spec(
		name="porter", height=1.62, build=1.0, leg_ratio=0.43, arm_ratio=0.82, head_scale=1.06,
		hem_drop=0.04, profile="pear",
		skin=SKIN_MEDIUM, blush="#B96A55", nose=(1.1, 1.0, 1.05),
		hair="#4A3426", hair_style="short", brow_size=1.7, mouth="grin",
		hat="flat_cap", hat_colour="#8A5A3C", hat_trim=BRICK,
		coat=WOOD, sleeves=SNOW_SHADOW, cuffs=BRICK, trousers="#4A4450", boots=INK, mittens=INK,
		collar="scarf", collar_colour=BRICK, toggles=INK, pockets=True,
	),
	"ticket_clerk": spec(
		name="ticket_clerk", height=1.52, build=0.0, leg_ratio=0.46, arm_ratio=0.84, head_scale=1.04,
		hem_drop=0.10, profile="lanky",
		skin=SKIN_DEEP, blush="#B9675A", nose=(0.8, 0.85, 0.85),
		hair="#2E211D", hair_style="bob", brow_size=0.8, mouth="smile",
		coat=PLUM, cuffs=MUSTARD, trousers=INK, boots=MUSTARD, mittens=MUSTARD,
		collar="roll", collar_colour=MUSTARD, toggles=MUSTARD,
	),
	"passenger": spec(
		name="passenger", height=1.68, build=0.45, leg_ratio=0.44, arm_ratio=0.80, head_scale=1.0,
		hem_drop=0.30, profile="pear",
		skin=SKIN_WARM, blush="#A8604F", nose=(0.95, 0.95, 0.95),
		hair="#7A3B2A", hair_style="bun", brow_size=1.0, mouth="smile",
		hat="beret", hat_colour=TEAL, hat_trim="#1F5268",
		coat=MUSTARD, cuffs=TEAL, trousers=PINE, boots=WOOD, mittens=TEAL,
		collar="scarf", collar_colour=TEAL, hood=False, toggles=WOOD, pockets=True,
	),

	# Level 5, Town Square Fete. The mayor's top hat is a separate item placed on head_top by the
	# game, so he is bare-headed with a horseshoe of hair for it to sit on.
	"mayor": spec(
		name="mayor", height=1.72, build=1.0, leg_ratio=0.43, arm_ratio=0.78, head_scale=1.08,
		hem_drop=0.16, profile="barrel",
		skin=SKIN_LIGHT, blush="#E0705F", nose=(1.3, 1.2, 1.2), nose_colour="#E7957F",
		hair="#B9B6B0", hair_style="horseshoe", brow_size=1.7, mouth="smile",
		coat=PLUM, cuffs=MUSTARD, trousers=INK, boots=INK, mittens=GOOSE_WHITE,
		collar="funnel", collar_colour=MUSTARD, toggles=MUSTARD,
	),
	"tuba_player": spec(
		name="tuba_player", height=1.86, build=0.3, leg_ratio=0.52, arm_ratio=0.90, head_scale=0.98,
		hem_drop=0.06, profile="lanky",
		skin=SKIN_DEEP, blush="#B9675A", nose=(0.95, 1.0, 1.0),
		hair="#2E211D", hair_style="short", brow_size=1.2, mouth="grin",
		coat=BRICK, coat_felt=True, cuffs=MUSTARD,
		stripes=(MUSTARD, [(0.50, 0.55), (0.60, 0.65), (0.70, 0.75)]),
		trousers=INK, boots=INK, mittens=MUSTARD,
		collar="funnel", collar_colour=MUSTARD, toggles=MUSTARD,
	),
	"cake_judge": spec(
		name="cake_judge", height=1.74, build=0.0, leg_ratio=0.50, arm_ratio=0.90, head_scale=0.97,
		hem_drop=0.14, profile="lanky",
		skin=SKIN_LIGHT, blush="#EBA79A", nose=(0.8, 1.15, 1.0),
		hair="#4A3A33", hair_style="bun", brow_size=0.7, mouth="none",
		coat=PINE, cuffs=SNOW, trousers="#3A3340", boots=INK, mittens=SNOW,
		collar="funnel", collar_colour=SNOW, toggles=SNOW,
	),
	"tombola_keeper": spec(
		name="tombola_keeper", height=1.46, build=0.7, leg_ratio=0.42, arm_ratio=0.80, head_scale=1.07,
		hem_drop=0.12, profile="pear",
		skin=SKIN_WARM, blush="#A8604F", nose=(1.1, 0.95, 1.0),
		hair="#C0622F", hair_style="messy", brow_size=1.1, mouth="grin",
		coat=MUSTARD, trousers=TEAL, boots=BRICK, mittens=PLUM,
		collar="scarf", collar_colour=BRICK, apron=SNOW, apron_pocket=PLUM,
	),
}


# --- helpers ---------------------------------------------------------------------------------
def clamp(x, a=0.0, b=1.0):
	return max(a, min(b, x))


def smoothstep(a, b, x):
	if a == b:
		return 1.0 if x >= b else 0.0
	t = clamp((x - a) / (b - a))
	return t * t * (3 - 2 * t)


def lerp(a, b, t):
	return a + (b - a) * t


def catmull(points, u, idx):
	"""Catmull-Rom through points[i][0] (u) -> points[i][idx]."""
	n = len(points)
	i = 0
	while i < n - 2 and u > points[i + 1][0]:
		i += 1
	p0 = points[max(i - 1, 0)][idx]
	p1 = points[i][idx]
	p2 = points[i + 1][idx]
	p3 = points[min(i + 2, n - 1)][idx]
	u0, u1 = points[i][0], points[i + 1][0]
	t = clamp((u - u0) / (u1 - u0))
	t2, t3 = t * t, t * t * t
	return 0.5 * ((2 * p1) + (-p0 + p2) * t + (2 * p0 - 5 * p1 + 4 * p2 - p3) * t2 + (-p0 + 3 * p1 - 3 * p2 + p3) * t3)


def hex_lin(h):
	h = h.lstrip("#")
	out = []
	for i in (0, 2, 4):
		c = int(h[i:i + 2], 16) / 255.0
		out.append(c / 12.92 if c <= 0.04045 else ((c + 0.055) / 1.055) ** 2.4)
	return (*out, 1.0)


def basis_from_normal(n, up=Vector((0, 0, 1))):
	"""Matrix whose Z column is n (for flattened blobs sitting on a surface)."""
	z = n.normalized()
	x = up.cross(z)
	if x.length < 1e-4:
		x = Vector((1, 0, 0))
	x.normalize()
	y = z.cross(x)
	m = Matrix.Identity(3)
	m.col[0], m.col[1], m.col[2] = x, y, z
	return m


# --- mesh builder ----------------------------------------------------------------------------
class MeshBuilder:
	"""Accumulates every part of a character into one bmesh with skin weights and materials."""

	def __init__(self):
		self.bm = bmesh.new()
		self.deform = self.bm.verts.layers.deform.verify()
		self.groups: list[str] = []
		self.mats: list[tuple[str, str]] = []

	def gi(self, bone):
		if bone not in self.groups:
			self.groups.append(bone)
		return self.groups.index(bone)

	def mi(self, name, colour):
		for i, (n, _) in enumerate(self.mats):
			if n == name:
				return i
		self.mats.append((name, colour))
		return len(self.mats) - 1

	def _finish(self, verts, faces, mat, weights):
		"""mat: (name, colour) or callable(face_param)->(name, colour); weights: bone or fn(co)."""
		for v in verts:
			ws = [(weights, 1.0)] if isinstance(weights, str) else weights(v.co)
			tot = sum(w for _, w in ws) or 1.0
			for b, w in ws:
				if w > 1e-4:
					v[self.deform][self.gi(b)] = w / tot
		for f in faces:
			f.smooth = True
			if callable(mat):
				m = mat(f)
			else:
				m = mat
			f.material_index = self.mi(*m)
		bmesh.ops.recalc_face_normals(self.bm, faces=faces)

	def rings(self, rings, mat, weights, start_pole=None, end_pole=None, closed=False, ring_param=None):
		"""Connect rings of equal length; optional pole points close the ends."""
		bm = self.bm
		vrings = [[bm.verts.new(p) for p in r] for r in rings]
		faces = []
		n = len(rings[0])
		params = {}
		count = len(vrings) - (0 if closed else 1)
		for i in range(count):
			a, b = vrings[i], vrings[(i + 1) % len(vrings)]
			for j in range(n):
				f = bm.faces.new((a[j], a[(j + 1) % n], b[(j + 1) % n], b[j]))
				faces.append(f)
				params[f] = (i + 0.5) / max(count, 1)
		allv = [v for r in vrings for v in r]
		if start_pole is not None:
			pv = bm.verts.new(start_pole)
			allv.append(pv)
			r = vrings[0]
			for j in range(n):
				f = bm.faces.new((pv, r[(j + 1) % n], r[j]))
				faces.append(f)
				params[f] = 0.0
		if end_pole is not None:
			pv = bm.verts.new(end_pole)
			allv.append(pv)
			r = vrings[-1]
			for j in range(n):
				f = bm.faces.new((r[j], r[(j + 1) % n], pv))
				faces.append(f)
				params[f] = 1.0
		if callable(mat) and ring_param:
			matf = lambda f: mat(params.get(f, 0.0))  # noqa: E731
		else:
			matf = mat
		self._finish(allv, faces, matf, weights)
		return allv

	def sweep(self, pts, radii, mat, weights, seg=16, cap=True, closed=False, squash=(1.0, 1.0),
			  up=None, cap_rings=6, ring_param=False):
		"""Tube along a polyline with rounded caps (capsules, limbs, rims, smiles)."""
		pts = [Vector(p) for p in pts]
		radii = list(radii) if hasattr(radii, "__len__") else [radii] * len(pts)
		n = len(pts)
		tans = []
		for i in range(n):
			if closed:
				t = pts[(i + 1) % n] - pts[i - 1]
			else:
				t = pts[min(i + 1, n - 1)] - pts[max(i - 1, 0)]
			tans.append(t.normalized())
		ref = Vector(up) if up is not None else (Vector((0, 0, 1)) if abs(tans[0].z) < 0.9 else Vector((0, 1, 0)))
		frames = []
		x = ref.cross(tans[0]).normalized()
		for i in range(n):
			t = tans[i]
			x = (x - t * x.dot(t)).normalized()  # parallel transport
			y = t.cross(x)
			frames.append((x, y))

		def ring(c, r, i):
			x, y = frames[i]
			return [c + (x * math.cos(a) * squash[0] + y * math.sin(a) * squash[1]) * r
					for a in (2 * math.pi * k / seg for k in range(seg))]

		rings = []
		sp = ep = None
		if cap and not closed:
			for k in range(cap_rings, 0, -1):
				th = math.pi / 2 * k / (cap_rings + 1)
				rings.append(ring(pts[0] - tans[0] * radii[0] * math.sin(th), radii[0] * math.cos(th), 0))
			sp = pts[0] - tans[0] * radii[0]
		for i in range(n):
			rings.append(ring(pts[i], radii[i], i))
		if cap and not closed:
			for k in range(1, cap_rings + 1):
				th = math.pi / 2 * k / (cap_rings + 1)
				rings.append(ring(pts[-1] + tans[-1] * radii[-1] * math.sin(th), radii[-1] * math.cos(th), n - 1))
			ep = pts[-1] + tans[-1] * radii[-1]
		return self.rings(rings, mat, weights, start_pole=sp, end_pole=ep, closed=closed, ring_param=ring_param)

	def blob(self, centre, radii, mat, weights, rot=None, seg=24, rings=14, shape=None):
		"""Ellipsoid. `shape(unit_dir) -> scale` lets callers sculpt it (hair, beards)."""
		rot = rot or Matrix.Identity(3)
		c = Vector(centre)
		rr = []
		for i in range(1, rings):
			phi = math.pi * i / rings
			ring = []
			for j in range(seg):
				th = 2 * math.pi * j / seg
				d = Vector((math.sin(phi) * math.cos(th), math.sin(phi) * math.sin(th), math.cos(phi)))
				s = shape(d) if shape else 1.0
				if isinstance(s, Vector):
					local = s
				else:
					local = Vector((d.x * radii[0], d.y * radii[1], d.z * radii[2])) * s
				ring.append(c + rot @ local)
			rr.append(ring)

		def pole(z):
			d = Vector((0, 0, z))
			s = shape(d) if shape else 1.0
			local = s if isinstance(s, Vector) else Vector((0, 0, z * radii[2])) * s
			return c + rot @ local

		return self.rings(rr, mat, weights, start_pole=pole(1.0), end_pole=pole(-1.0))

	def slab(self, loops, mat, weights):
		"""Thin closed shell from loops (each loop a closed outline), capped with n-gons."""
		bm = self.bm
		vl = [[bm.verts.new(p) for p in lp] for lp in loops]
		faces = []
		n = len(loops[0])
		for i in range(len(vl) - 1):
			a, b = vl[i], vl[i + 1]
			for j in range(n):
				faces.append(bm.faces.new((a[j], a[(j + 1) % n], b[(j + 1) % n], b[j])))
		faces.append(bm.faces.new(list(reversed(vl[0]))))
		faces.append(bm.faces.new(vl[-1]))
		self._finish([v for r in vl for v in r], faces, mat, weights)


# --- character -------------------------------------------------------------------------------
class Body:
	"""Derived proportions and joint positions for a spec."""

	def __init__(self, s):
		self.s = s
		b = s["build"]
		h = s["height"]
		self.head_r = 0.162 * s["head_scale"] * math.sqrt(h / 1.65)
		self.head_rad = Vector((self.head_r * 1.0, self.head_r * 0.95, self.head_r * 1.06))
		self.neck_len = 0.05
		self.ankle_h = s["ankle_h"]
		span = h - self.ankle_h - 2 * self.head_rad.z * 0.88 - self.neck_len
		self.leg_len = span * s["leg_ratio"]
		self.pelvis_off = 0.06
		self.torso_len = span - self.leg_len - self.pelvis_off
		self.thigh_len = self.leg_len * 0.52
		self.shin_len = self.leg_len - self.thigh_len
		self.hip_z = self.ankle_h + self.leg_len
		self.pelvis_z = self.hip_z + self.pelvis_off
		self.neck_z = self.pelvis_z + self.torso_len
		self.neck_top = self.neck_z + self.neck_len
		self.head_c = Vector((0, 0.015, self.neck_top + self.head_rad.z * 0.76))
		self.crown_z = self.head_c.z + self.head_rad.z

		self.W = 0.165 + 0.095 * b      # torso half width
		self.D = 0.135 + 0.075 * b     # torso half depth
		self.arm_r = 0.046 + 0.022 * b
		self.leg_r = 0.054 + 0.030 * b
		self.hem_z = self.hip_z - s["hem_drop"]
		self.profile = TORSO_PROFILES[s["profile"]]
		self.hip_x = min(self.W * 0.42, 0.06 + self.leg_r)
		self.arm_len = self.torso_len * s["arm_ratio"]
		self.upper_len = self.arm_len * 0.52
		self.fore_len = self.arm_len - self.upper_len
		u_s = 0.83
		self.sh_z = self.torso_z(u_s)
		self.sh_x = self.torso_at(u_s)[0] - self.arm_r * 0.85
		self.arm_out = self._arm_angle()

	def torso_z(self, u):
		return lerp(self.hem_z, self.neck_z, u)

	def torso_at(self, u):
		p = self.profile
		return (catmull(p, u, 1) * self.W, catmull(p, u, 2) * self.D, catmull(p, u, 3) * self.D)

	def torso_u(self, z):
		return (z - self.hem_z) / (self.neck_z - self.hem_z)

	def _arm_angle(self):
		"""Smallest A-pose angle at which the hanging sleeve clears the torso."""
		for deg in range(4, 50):
			a = math.radians(deg)
			ok = True
			for k in range(9, 21):
				s = self.arm_len * k / 20
				x = self.sh_x + s * math.sin(a)
				z = self.sh_z - s * math.cos(a)
				u = self.torso_u(z)
				half = self.torso_at(clamp(u))[0] if 0 <= u <= 1 else self.leg_r + self.hip_x
				if x - self.arm_r * 0.45 < half:
					ok = False
					break
			if ok:
				return a
		return math.radians(50)

	# joints ------------------------------------------------------------------------------
	def arm_dir(self, side):
		sx = 1 if side == "r" else -1
		return Vector((sx * math.sin(self.arm_out), 0, -math.cos(self.arm_out)))

	def shoulder(self, side):
		sx = 1 if side == "r" else -1
		return Vector((sx * self.sh_x, 0, self.sh_z))

	def elbow(self, side):
		return self.shoulder(side) + self.arm_dir(side) * self.upper_len

	def wrist(self, side):
		return self.elbow(side) + self.arm_dir(side) * self.fore_len

	def hand_len(self):
		return 0.11 * (0.8 + 0.3 * self.s["build"])

	def grip(self, side):
		return self.wrist(side) + self.arm_dir(side) * self.hand_len() * 0.55

	def hip(self, side):
		sx = 1 if side == "r" else -1
		return Vector((sx * self.hip_x, 0, self.hip_z))

	def knee(self, side):
		return self.hip(side) - Vector((0, 0, self.thigh_len))

	def ankle(self, side):
		return self.hip(side) - Vector((0, 0, self.leg_len))

	def anim_ctx(self):
		return anims.Ctx(
			hip_z=self.hip_z, hip_x=self.hip_x, thigh=self.thigh_len, shin=self.shin_len,
			ankle_h=self.ankle_h, leg_r=self.leg_r, hem_drop=self.s["hem_drop"],
			sole=0.0 if self.s["boot_style"] != "skate" else 0.0,
		)


def build_armature(body: Body):
	arm_data = bpy.data.armatures.new(body.s["name"] + "_rig")
	arm = bpy.data.objects.new(body.s["name"], arm_data)
	bpy.context.scene.collection.objects.link(arm)
	bpy.context.view_layer.objects.active = arm
	arm.select_set(True)
	bpy.ops.object.mode_set(mode="EDIT")
	eb = arm_data.edit_bones
	X = Vector((1, 0, 0))

	def bone(name, head, tail, parent=None, connect=False):
		b = eb.new(name)
		b.head, b.tail = Vector(head), Vector(tail)
		d = (b.tail - b.head).normalized()
		z = X.cross(d)
		if z.length < 1e-4:
			z = Vector((0, 0, 1))
		b.align_roll(z.normalized())
		if parent:
			b.parent = eb[parent]
			b.use_connect = connect
		return b

	up = Vector((0, 0, 1))
	bone("root", (0, 0, 0), (0, 0, 0.15))
	bone("hips", (0, 0, body.hip_z), (0, 0, body.pelvis_z), "root")
	spine_top = body.pelvis_z + body.torso_len * 0.45
	bone("spine", (0, 0, body.pelvis_z), (0, 0, spine_top), "hips", True)
	bone("chest", (0, 0, spine_top), (0, 0, body.neck_z), "spine", True)
	bone("neck", (0, 0, body.neck_z), (0, 0, body.neck_top), "chest", True)
	bone("head", (0, 0, body.neck_top), (0, 0, body.crown_z), "neck", True)
	crown = Vector((0, body.head_c.y, body.crown_z))
	bone("head_top", crown, crown + up * 0.1, "head")
	for side in ("r", "l"):
		bone(f"upper_arm_{side}", body.shoulder(side), body.elbow(side), "chest")
		bone(f"forearm_{side}", body.elbow(side), body.wrist(side), f"upper_arm_{side}", True)
		bone(f"hand_{side}", body.wrist(side), body.wrist(side) + body.arm_dir(side) * body.hand_len(),
			 f"forearm_{side}", True)
		g = body.grip(side)
		# points forward at rest, so it is upright (+Y up, -Z forward in Godot) once the forearm is level
		bone(f"grip_{side}", g, g + Vector((0, 0.08, 0)), f"hand_{side}")
		bone(f"thigh_{side}", body.hip(side), body.knee(side), "hips")
		bone(f"shin_{side}", body.knee(side), body.ankle(side), f"thigh_{side}", True)
		a = body.ankle(side)
		bone(f"foot_{side}", a, a + Vector((0, 0.13, -body.ankle_h * 0.5)), f"shin_{side}", True)
	bpy.ops.object.mode_set(mode="OBJECT")
	return arm


# --- body parts ------------------------------------------------------------------------------
def build_mesh(body: Body):
	s = body.s
	mb = MeshBuilder()
	felt = lambda n, c: (n if "felt" in n else n + "_felt", c)  # noqa: E731
	skin = ("skin", s["skin"])
	coat = felt("coat", s["coat"]) if s["coat_felt"] else ("coat", s["coat"])
	sleeve = coat
	if s["sleeves"]:
		sleeve = felt("sleeve", s["sleeves"]) if s["coat_felt"] else ("sleeve", s["sleeves"])
	trousers = ("trousers", s["trousers"])
	boots = ("boots", s["boots"])
	mitten = felt("mitten", s["mittens"])
	hair = ("hair", s["hair"])
	ink = ("eye_ink", INK)
	white = ("eye_shine_noline", GOOSE_WHITE)

	# torso weights -------------------------------------------------------------------------
	z_hs = body.pelvis_z
	z_sc = body.pelvis_z + body.torso_len * 0.45

	def torso_w(co):
		z = co.z
		w_h = 1 - smoothstep(z_hs - 0.05, z_hs + 0.07, z)
		w_c = smoothstep(z_sc - 0.07, z_sc + 0.07, z)
		w_n = smoothstep(body.neck_z - 0.03, body.neck_z + 0.03, z)
		w_c *= 1 - w_n
		w_s = max(0.0, 1 - w_h - w_c - w_n)
		out = [("hips", w_h), ("spine", w_s), ("chest", w_c), ("neck", w_n)]
		if z < body.hip_z:
			# coat skirt follows the thighs at the front so sitting and walking lift it
			depth = clamp((body.hip_z - z) / max(body.hip_z - body.hem_z, 0.05))
			front = smoothstep(-0.02, 0.10, co.y)
			f = depth * front * 0.85
			sx = smoothstep(-0.08, 0.08, co.x)
			out = [(b, w * (1 - f)) for b, w in out] + [("thigh_r", f * sx), ("thigh_l", f * (1 - sx))]
		return out

	# torso / coat ---------------------------------------------------------------------------
	seg = 32
	nr = 26
	rings = []
	us = []
	for i in range(nr + 1):
		u = (1 - math.cos(math.pi * i / nr)) / 2  # denser at hem and neck
		us.append(u)
		rx, ry, yo = body.torso_at(u)
		z = body.torso_z(u)
		rings.append([Vector((rx * math.cos(a), yo + ry * math.sin(a), z))
					  for a in (2 * math.pi * k / seg for k in range(seg))])
	# rounded hem: tuck the first ring under
	hem = rings[0]
	under = [Vector((p.x * 0.82, p.y * 0.82, p.z + 0.012)) for p in hem]
	under2 = [Vector((p.x * 0.5, p.y * 0.5, p.z + 0.03)) for p in hem]
	rings = [under2, under] + rings
	us = [0.0, 0.0] + us
	top = Vector((0, body.torso_at(1.0)[2], body.neck_z + 0.02))
	stripe = s["stripes"]

	def coat_mat(t):
		if stripe:
			u = us[min(int(t * (len(us) - 1)), len(us) - 1)]
			for a, b in stripe[1]:
				if a <= u <= b:
					return felt("stripe", stripe[0])
		return coat

	mb.rings(rings, coat_mat, torso_w, start_pole=Vector((0, 0, body.hem_z + 0.04)), end_pole=top,
			 ring_param=True)

	# neck ------------------------------------------------------------------------------------
	nk_r = 0.052 + 0.012 * s["build"]

	def neck_w(co):
		t = smoothstep(body.neck_top - 0.02, body.neck_top + 0.03, co.z)
		return [("neck", 1 - t), ("head", t)]

	mb.sweep([(0, 0.005, body.neck_z - 0.04), (0, 0.01, body.head_c.z - 0.02)], nk_r, skin, neck_w, seg=16)

	# collar ----------------------------------------------------------------------------------
	cz = body.neck_z + 0.012
	collar_col = s["collar_colour"] or s["coat"]

	def loop(cx, cy, rad_x, rad_y, z, n=20, tilt=0.0):
		return [(cx + rad_x * math.cos(a), cy + rad_y * math.sin(a), z + tilt * math.sin(a))
				for a in (2 * math.pi * k / n for k in range(n))]

	if s["collar"] == "funnel":
		mb.sweep(loop(0, 0.0, nk_r + 0.035, nk_r + 0.032, cz + 0.02), 0.048, coat, "chest", seg=12,
				 closed=True, squash=(0.8, 1.25))
	elif s["collar"] == "roll":
		mb.sweep(loop(0, 0.005, nk_r + 0.022, nk_r + 0.02, cz + 0.012), 0.034, felt("collar", collar_col),
				 "chest", seg=12, closed=True, squash=(1.0, 1.2))
	else:  # scarf
		scarf = felt("scarf", collar_col)
		mb.sweep(loop(0, 0.008, nk_r + 0.03, nk_r + 0.028, cz + 0.015, tilt=-0.01), 0.038, scarf, "chest",
				 seg=12, closed=True, squash=(1.0, 1.15))
		# hanging tail at the front right
		rx, ry, yo = body.torso_at(0.82)
		tx = 0.07
		top_y = yo + ry * 0.96
		pts = [(tx, top_y - 0.01, cz - 0.01), (tx + 0.01, top_y + 0.012, cz - 0.09), (tx + 0.015, top_y + 0.02, cz - 0.2)]
		mb.sweep(pts, [0.03, 0.03, 0.028], scarf, torso_w, seg=10, squash=(1.3, 0.45))

	# hood (bunched at the back of the neck)
	if s["hood"]:
		mb.blob((0, -body.D * 0.62, body.neck_z + 0.0), (body.W * 0.55, 0.09, 0.075), coat, "chest",
				rot=Matrix.Rotation(math.radians(-25), 3, "X"))

	# coat details ----------------------------------------------------------------------------
	def front_point(u, x_off=0.0, out=0.0):
		rx, ry, yo = body.torso_at(u)
		a = math.asin(clamp(x_off / rx, -1, 1))
		return Vector((x_off, yo + ry * math.cos(a) + out, body.torso_z(u)))

	if s["toggles"]:
		for u in (0.32, 0.5, 0.68):
			p = front_point(u, 0.0, 0.01)
			mb.sweep([p + Vector((-0.032, 0, 0)), p + Vector((0.032, 0, 0))], 0.014, ("toggle", s["toggles"]),
					 torso_w, seg=10, cap_rings=3)
	if s["pockets"]:
		for sx in (1, -1):
			u = 0.2
			rx, ry, yo = body.torso_at(u)
			ang = math.radians(48)
			n = Vector((math.sin(ang) * sx * ry / rx, math.cos(ang), 0)).normalized()
			p = Vector((sx * rx * math.sin(ang), yo + ry * math.cos(ang), body.torso_z(u) + 0.03))
			m = basis_from_normal(n)
			mb.blob(p, (0.075, 0.035, 0.014), ("coat_flap", shade(s["coat"], 0.9)), torso_w, rot=m, seg=16, rings=8)

	# apron -----------------------------------------------------------------------------------
	if s["apron"]:
		ap = ("apron", s["apron"])
		loops = []
		u0, u1 = 0.02, 0.74
		nloops = 18
		for i in range(nloops + 1):
			u = lerp(u0, u1, i / nloops)
			rx, ry, yo = body.torso_at(u)
			half = math.radians(lerp(62, 48, i / nloops))
			outer, inner = [], []
			m = 10
			for k in range(m + 1):
				a = math.pi / 2 - half + 2 * half * k / m
				outer.append(Vector(((rx + 0.016) * math.cos(a), yo + (ry + 0.016) * math.sin(a), body.torso_z(u))))
				inner.append(Vector(((rx + 0.004) * math.cos(a), yo + (ry + 0.004) * math.sin(a), body.torso_z(u))))
			loops.append(outer + list(reversed(inner)))
		mb.slab(loops, ap, torso_w)
		# bib up to the chest
		u_b0, u_b1 = 0.74, 0.86
		loops = []
		for i in range(6):
			u = lerp(u_b0, u_b1, i / 5)
			rx, ry, yo = body.torso_at(u)
			half = math.radians(30 - 4 * i / 5)
			outer, inner = [], []
			for k in range(9):
				a = math.pi / 2 - half + 2 * half * k / 8
				outer.append(Vector(((rx + 0.016) * math.cos(a), yo + (ry + 0.016) * math.sin(a), body.torso_z(u))))
				inner.append(Vector(((rx + 0.002) * math.cos(a), yo + (ry + 0.002) * math.sin(a), body.torso_z(u))))
			loops.append(outer + list(reversed(inner)))
		mb.slab(loops, ap, torso_w)
		# waist tie
		u = 0.74
		rx, ry, yo = body.torso_at(u)
		z = body.torso_z(u)
		tie = [((rx + 0.014) * math.cos(a), yo + (ry + 0.014) * math.sin(a), z)
			   for a in (2 * math.pi * k / 32 for k in range(32))]
		mb.sweep(tie, 0.011, ap, torso_w, seg=8, closed=True)
		back = Vector((0, yo - ry - 0.03, z))
		for sx in (1, -1):
			mb.blob(back + Vector((sx * 0.04, 0, 0.005)), (0.04, 0.018, 0.026), ap, torso_w,
					rot=Matrix.Rotation(math.radians(sx * 20), 3, "Y"), seg=14, rings=8)
		if s["apron_pocket"]:
			p = front_point(0.42, 0.0, 0.022)
			mb.blob(p, (0.085, 0.012, 0.05), ("apron_pocket", s["apron_pocket"]), torso_w, seg=16, rings=8)

	# arms ------------------------------------------------------------------------------------
	cuff_col = s["cuffs"] or shade(s["coat"], 0.88)
	for side in ("r", "l"):
		sh, el, wr = body.shoulder(side), body.elbow(side), body.wrist(side)
		d = body.arm_dir(side)
		ar = body.arm_r

		def sleeve_mat(t, _stripe=stripe):
			if _stripe:
				for a, b in ((0.28, 0.36),):
					if a <= t <= b:
						return felt("stripe", _stripe[0])
			return sleeve

		limb(mb, sh, el, wr - d * 0.01, (ar * 1.04, ar, ar * 0.9), sleeve_mat if stripe else sleeve,
			 f"upper_arm_{side}", f"forearm_{side}", ring_param=bool(stripe))
		# cuff
		mb.sweep([wr - d * 0.045, wr - d * 0.005], ar * 1.06, ("cuff", cuff_col) if not s["coat_felt"] else felt("cuff", cuff_col),
				 f"forearm_{side}", seg=16, cap_rings=3)
		# mitten
		sx = 1 if side == "r" else -1
		hl = body.hand_len()
		g = body.grip(side)
		rot = Matrix.Rotation(-sx * body.arm_out, 3, "Y")
		mr = max(ar, 0.058)
		mb.blob(g, (mr * 0.88, mr * 1.2, hl * 0.66), mitten, f"hand_{side}", rot=rot, seg=20, rings=12)
		mb.blob(g + rot @ Vector((0, mr * 1.0, hl * 0.14)), (mr * 0.42, mr * 0.44, hl * 0.34), mitten,
				f"hand_{side}", rot=rot @ Matrix.Rotation(math.radians(30), 3, "X"), seg=14, rings=8)
		mb.sweep([wr + d * 0.0, wr + d * 0.03], ar * 0.86, mitten, f"hand_{side}", seg=14, cap_rings=3)

	# legs ------------------------------------------------------------------------------------
	for side in ("r", "l"):
		hp, kn, an = body.hip(side), body.knee(side), body.ankle(side)
		lr = body.leg_r
		style = s["boot_style"]
		limb(mb, hp, kn, an + Vector((0, 0, 0.02)), (lr * 1.05, lr, lr * 0.9), trousers,
			 f"thigh_{side}", f"shin_{side}")
		if style == "welly":
			top = kn - Vector((0, 0, body.shin_len * 0.25))
			mb.sweep([top, an + Vector((0, 0.005, 0.0))], [lr * 1.14, lr * 1.04], boots, f"shin_{side}", seg=18)
			mb.sweep([top - Vector((0, 0, 0.02)), top + Vector((0, 0, 0.01))], lr * 1.2, ("boot_rim", shade(s["boots"], 0.85)),
					 f"shin_{side}", seg=18, cap_rings=3)
			build_foot(mb, body, side, boots, 0.0)
		elif style == "skate":
			top = an + Vector((0, 0, 0.11))
			mb.sweep([top, an], [lr * 1.12, lr * 1.08], boots, f"shin_{side}", seg=16)
			build_foot(mb, body, side, boots, 0.045)
			# laces: three dark ticks up the front
			for k in range(3):
				p = an + Vector((0, lr * 1.08 + 0.004, 0.025 + 0.03 * k))
				mb.sweep([p + Vector((-0.02, 0, 0)), p + Vector((0.02, 0, 0))], 0.006, ("lace", INK),
						 f"shin_{side}", seg=6, cap_rings=2)
			# blade
			ax = an.x
			blade = ("blade_metal", SNOW_SHADOW)
			mb.sweep([(ax, -0.07, 0.03), (ax, 0.0, 0.014), (ax, 0.13, 0.014), (ax, 0.17, 0.03), (ax, 0.17, 0.05)],
					 0.009, blade, f"foot_{side}", seg=8, squash=(0.5, 1.0), up=(1, 0, 0), cap_rings=3)
			for y in (-0.05, 0.12):
				mb.sweep([(ax, y, 0.03), (ax, y, 0.05)], 0.008, blade, f"foot_{side}", seg=8, cap_rings=2)
		else:
			top = an + Vector((0, 0, 0.07))
			mb.sweep([top, an], [lr * 1.1, lr * 1.04], boots, f"shin_{side}", seg=16)
			build_foot(mb, body, side, boots, 0.0)

	build_head(mb, body, skin, hair, ink, white)
	return mb


def limb(mb, a, b, c, radii, mat, bone1, bone2, n1=7, n2=7, ring_param=False):
	"""One continuous tube a->b->c, skinned to bone1 then bone2 with a soft blend at b."""
	pts, rs = [], []
	for i in range(n1):
		t = i / n1
		pts.append(a.lerp(b, t))
		rs.append(lerp(radii[0], radii[1], t))
	for i in range(n2 + 1):
		t = i / n2
		pts.append(b.lerp(c, t))
		rs.append(lerp(radii[1], radii[2], t))
	d = (c - a).normalized()
	blend = radii[1] * 0.9

	def w(co):
		t = smoothstep(-blend, blend, (co - b).dot(d))
		return [(bone1, 1 - t), (bone2, t)]

	return mb.sweep(pts, rs, mat, w, seg=18, ring_param=ring_param)


def shade(h, k):
	h = h.lstrip("#")
	c = [min(255, int(int(h[i:i + 2], 16) * k)) for i in (0, 2, 4)]
	return "#%02X%02X%02X" % tuple(c)


def build_foot(mb, body, side, mat, lift):
	an = body.ankle(side)
	lr = body.leg_r
	sole = lift
	h = max(0.055, body.ankle_h - lift) if lift else body.ankle_h
	c = Vector((an.x, 0.045, sole + h * 0.5))
	mb.blob(c, (lr * 1.12, 0.125 + 0.02 * body.s["build"], h * 0.6), mat, f"foot_{side}", seg=20, rings=12,
			shape=lambda d: 1.0 if d.z > -0.35 else 1.0 - 0.25 * (-d.z - 0.35))
	# sole
	mb.blob(c + Vector((0, 0, -h * 0.42)), (lr * 1.16, 0.13 + 0.02 * body.s["build"], h * 0.18),
			("sole", INK if mat[1] != INK else "#4A4450"), f"foot_{side}", seg=20, rings=6)


def build_head(mb, body, skin, hair, ink, white):
	s = body.s
	c = body.head_c
	R = body.head_rad
	H = "head"

	def on_head(d, out=0.0):
		d = Vector(d).normalized()
		p = Vector((d.x * R.x, d.y * R.y, d.z * R.z))
		n = Vector((d.x / R.x, d.y / R.y, d.z / R.z)).normalized()
		return c + p + n * out, n

	# skull, slightly fuller jaw for a friendly shape
	def skull(d):
		jaw = 1.0 + 0.06 * smoothstep(0.1, -0.6, d.z) * smoothstep(-0.95, -0.5, d.z)
		return Vector((d.x * R.x * jaw, d.y * R.y * (1 + 0.03 * max(0, d.y)), d.z * R.z))

	mb.blob(c, R, skin, H, seg=32, rings=20, shape=skull)

	# ears
	for sx in (1, -1):
		p, n = on_head((sx, -0.05, -0.05), -0.01)
		mb.blob(p, (0.022, 0.034, 0.045), skin, H, rot=Matrix.Rotation(sx * math.radians(-10), 3, "Z"), seg=16, rings=10)

	# eyes
	eye_y = 0.0
	for sx in (1, -1):
		p, n = on_head((sx * 0.34, 1.0, 0.10 + eye_y), 0.0)
		m = basis_from_normal(n)
		mb.blob(p, (0.019, 0.028, 0.012), ink, H, rot=m, seg=16, rings=10)
		q = p + m @ Vector((0.006 * sx, 0.009, 0.009))
		mb.blob(q, (0.0055, 0.0065, 0.004), white, H, rot=m, seg=10, rings=6)

	# brows
	bs = s["brow_size"]
	brow_col = hair if s["hair_style"] != "horseshoe" else ("brow", shade(s["hair"], 0.92))
	for sx in (1, -1):
		pts = []
		for k in range(5):
			t = k / 4
			dd = (sx * (0.20 + 0.26 * t), 1.0, 0.34 + 0.04 * math.sin(math.pi * t) - 0.03 * t)
			p, n = on_head(dd, 0.006)
			pts.append(p)
		mb.sweep(pts, 0.0085 * bs, brow_col, H, seg=8, cap_rings=3)

	# nose
	nx, ny, nz = s["nose"]
	p, n = on_head((0, 1.0, -0.14), 0.0)
	ncol = ("nose", s["nose_colour"]) if s["nose_colour"] else skin
	mb.blob(p + Vector((0, 0.012 * ny, 0)), (0.034 * nx, 0.03 * ny, 0.03 * nz), ncol, H, seg=18, rings=12)

	# cheeks
	for sx in (1, -1):
		p, n = on_head((sx * 0.55, 0.85, -0.18), -0.001)
		mb.blob(p, (0.03, 0.026, 0.006), ("blush_noline", s["blush"]), H, rot=basis_from_normal(n), seg=14, rings=8)

	# mouth
	if s["mouth"] != "none":
		wide = 0.24 if s["mouth"] == "smile" else 0.32
		pts = []
		for k in range(9):
			t = -1 + 2 * k / 8
			dd = (t * wide, 1.0, -0.45 + 0.10 * t * t)
			p, n = on_head(dd, 0.002)
			pts.append(p)
		mb.sweep(pts, 0.0075, ("mouth", "#5A2A2A"), H, seg=8, cap_rings=3)

	# hair ------------------------------------------------------------------------------------
	style = s["hair_style"]
	hc = c.copy()

	if style == "horseshoe":
		def shell(d):
			back = smoothstep(0.25, -0.2, d.y)            # behind the ears
			low = smoothstep(0.55, 0.25, d.z) * smoothstep(-0.75, -0.45, d.z)
			keep = back * low
			k = lerp(0.9, 1.07, keep)
			return Vector((d.x * R.x * k * 1.02, d.y * R.y * k, d.z * R.z * k))
		mb.blob(hc, R, hair, H, seg=32, rings=20, shape=shell)
		# side tufts over the ears
		for sx in (1, -1):
			p, n = on_head((sx, -0.25, 0.22), 0.01)
			mb.blob(p, (0.03, 0.05, 0.04), hair, H, seg=14, rings=8)
	elif style == "bob":
		cut = c.z - R.z * 0.55

		def bob(d):
			face = smoothstep(0.15, 0.55, d.y) * smoothstep(0.62, 0.42, d.z)
			k = lerp(1.12, 0.86, face)
			x, y, z = d.x * R.x * k * 1.05, d.y * R.y * k * 1.02, d.z * R.z * k * 1.04
			z = max(z + 0.012, cut - c.z)
			if d.z < -0.2:
				# flare out a little at the cut line
				fl = 1 + 0.08 * smoothstep(-0.2, -0.8, d.z)
				x, y = x * fl, y * fl if d.y < 0.3 else y
			return Vector((x, y, z))
		mb.blob(hc + Vector((0, -0.01, 0)), R, hair, H, seg=36, rings=24, shape=bob)
	elif style == "messy":
		def cap(d):
			wave = 0.07 * math.sin(d.x * 9.0)
			face = smoothstep(0.1, 0.5, d.y) * smoothstep(0.55 + wave, 0.35 + wave, d.z)
			k = lerp(1.1, 0.86, face)
			return Vector((d.x * R.x * k * 1.03, d.y * R.y * k, d.z * R.z * k * 1.05))
		mb.blob(hc + Vector((0, -0.006, 0.008)), R, hair, H, seg=32, rings=20, shape=cap)
		# fringe tufts
		for k, (dx, dz, ang) in enumerate(((-0.42, 0.55, 25), (-0.12, 0.6, 8), (0.18, 0.58, -12), (0.45, 0.5, -28))):
			p, n = on_head((dx, 0.8, dz), 0.012)
			m = basis_from_normal(n) @ Matrix.Rotation(math.radians(ang), 3, "Z")
			mb.blob(p, (0.03, 0.045, 0.016), hair, H, rot=m, seg=14, rings=8)
		# a crown tuft that sticks up
		p, n = on_head((0.05, -0.3, 0.95), 0.0)
		mb.blob(p + Vector((0, 0, 0.015)), (0.022, 0.03, 0.04), hair, H,
				rot=Matrix.Rotation(math.radians(-30), 3, "X"), seg=12, rings=8)
	else:
		def short(d):
			face = smoothstep(0.1, 0.5, d.y) * smoothstep(0.55, 0.35, d.z)
			k = lerp(1.07, 0.88, face)
			return Vector((d.x * R.x * k, d.y * R.y * k, d.z * R.z * k))
		mb.blob(hc, R, hair, H, seg=32, rings=20, shape=short)
		if style == "bun":
			p, n = on_head((0, -0.75, 0.62), 0.0)
			mb.blob(p + Vector((0, -0.03, 0.03)), (0.055, 0.055, 0.05), hair, H, seg=18, rings=10)

	if s["hat"] == "baker_cap":
		hat = ("hat", s["hat_colour"])
		band_z = c.z + R.z * 0.52
		mb.sweep([(0, c.y, band_z), (0, c.y, band_z + 0.07)], [R.x * 1.04, R.x * 1.06], ("hat_band", shade(s["hat_colour"], 0.93)),
				 H, seg=28, cap_rings=3, squash=(1.0, 0.95))
		mb.blob((0, c.y, band_z + 0.15), (R.x * 1.12, R.y * 1.08, 0.12), hat, H, seg=28, rings=14)

	if s["hat"] in ("flat_cap", "beret", "bobble", "peaked_cap"):
		hat = ("hat", s["hat_colour"])
		trim = ("hat_band", s["hat_trim"] or shade(s["hat_colour"], 0.85))

		def dome(rx, ry, rz, under=0.15):
			"""Rounded top with a shallow underside, so the hat stops at its rim."""
			return lambda d: Vector((d.x * rx, d.y * ry, d.z * rz * (1.0 if d.z > 0 else under)))

		def band(z, k, r):
			pts = [(k * R.x * math.cos(a), c.y - 0.004 + k * R.y * math.sin(a), z)
				   for a in (2 * math.pi * i / 28 for i in range(28))]
			mb.sweep(pts, r, trim, H, seg=10, closed=True, squash=(1.0, 1.25))

		if s["hat"] == "bobble":
			band_z = c.z + R.z * 0.60
			band(band_z, 0.99, 0.03)
			mb.blob((0, c.y - 0.004, band_z + 0.02), R, hat, H, seg=28, rings=16,
					shape=dome(R.x * 1.02, R.y * 1.04, R.z * 0.66))
			mb.blob((0, c.y - 0.004, band_z + 0.02 + R.z * 0.66 + 0.035), (0.058, 0.058, 0.055),
					("bobble_felt", trim[1]), H, seg=18, rings=12)
		elif s["hat"] == "beret":
			band(c.z + R.z * 0.60, 0.90, 0.016)
			tilt = Matrix.Rotation(math.radians(10), 3, "Y") @ Matrix.Rotation(math.radians(6), 3, "X")
			bc = Vector((0.018, c.y - 0.012, c.z + R.z * 0.86))
			mb.blob(bc, R, hat, H, rot=tilt, seg=28, rings=16,
					shape=dome(R.x * 1.26, R.y * 1.22, R.z * 0.32, under=0.75))
			mb.sweep([bc + tilt @ Vector((0, 0, R.z * 0.30)), bc + tilt @ Vector((0, 0, R.z * 0.30 + 0.022))],
					 0.011, trim, H, seg=8, cap_rings=3)
		elif s["hat"] == "peaked_cap":
			# tall ink crown over a narrow band, with a stiff ink peak below it (station master)
			band_z = c.z + R.z * 0.42
			mb.blob((0, c.y - 0.004, band_z), R, hat, H, seg=28, rings=16,
					shape=dome(R.x * 1.10, R.y * 1.12, R.z * 0.95))
			band(band_z + 0.004, 1.09, 0.021)
			tilt = Matrix.Rotation(math.radians(-12), 3, "X")
			mb.blob(Vector((0, c.y + R.y * 1.16, band_z - 0.015)), (R.x * 0.80, 0.105, 0.014), hat, H,
					rot=tilt, seg=18, rings=8)
			mb.blob(Vector((0, c.y + R.y * 1.12, band_z + 0.012)), (0.032, 0.012, 0.026), ("badge", MUSTARD), H,
					seg=12, rings=8)
		else:  # flat_cap
			tilt = Matrix.Rotation(math.radians(8), 3, "X")
			cc = Vector((0, c.y + 0.012, c.z + R.z * 0.60))
			mb.blob(cc, R, hat, H, rot=tilt, seg=28, rings=16,
					shape=dome(R.x * 1.10, R.y * 1.16, R.z * 0.54))
			# short peak over the brow
			mb.blob(cc + tilt @ Vector((0, R.y * 1.08, -0.012)), (R.x * 0.66, 0.075, 0.016), trim, H,
					rot=tilt @ Matrix.Rotation(math.radians(-8), 3, "X"), seg=18, rings=8)

	if s["beard"]:
		beard = hair

		def beard_shape(d):
			# big rounded beard wrapping the jaw, open behind the ears
			k = 1.0
			if d.y < -0.1:
				k = lerp(1.0, 0.7, smoothstep(-0.1, -0.5, d.y))
			return Vector((d.x * k, d.y * k, d.z * k))
		bc = c + Vector((0, R.y * 0.38, -R.z * 0.62))
		mb.blob(bc, (R.x * 0.92, R.y * 0.72, R.z * 0.62), beard, H, seg=28, rings=16,
				shape=lambda d: Vector((d.x * R.x * 0.92, d.y * R.y * 0.72, d.z * R.z * 0.62)) * (
					1.0 if d.y > -0.1 else lerp(1.0, 0.75, smoothstep(-0.1, -0.6, d.y))))
		# side whiskers joining the hair
		for sx in (1, -1):
			p, n = on_head((sx * 0.9, 0.15, -0.35), 0.0)
			mb.blob(p, (0.04, 0.055, 0.075), beard, H, seg=14, rings=10)
		# moustache
		for sx in (1, -1):
			p, n = on_head((sx * 0.17, 1.0, -0.32), 0.012)
			mb.blob(p, (0.05, 0.026, 0.024), beard, H, rot=Matrix.Rotation(math.radians(sx * -14), 3, "Y"),
					seg=16, rings=10)


# --- assembly --------------------------------------------------------------------------------
def make_material(name, colour):
	m = bpy.data.materials.new(name)
	m.use_nodes = True
	bsdf = m.node_tree.nodes.get("Principled BSDF")
	bsdf.inputs["Base Color"].default_value = hex_lin(colour)
	bsdf.inputs["Roughness"].default_value = 0.85
	if "Specular IOR Level" in bsdf.inputs:
		bsdf.inputs["Specular IOR Level"].default_value = 0.2
	m.diffuse_color = hex_lin(colour)
	return m


def build_character(s):
	bpy.ops.wm.read_factory_settings(use_empty=True)
	scene = bpy.context.scene
	scene.render.fps = 30
	body = Body(s)
	arm = build_armature(body)
	mb = build_mesh(body)
	me = bpy.data.meshes.new(s["name"] + "_mesh")
	mb.bm.to_mesh(me)
	mb.bm.free()
	obj = bpy.data.objects.new(s["name"] + "_body", me)
	scene.collection.objects.link(obj)
	for g in mb.groups:
		obj.vertex_groups.new(name=g)
	for name, colour in mb.mats:
		me.materials.append(make_material(f"{s['name']}_{name}", colour))
	obj.parent = arm
	mod = obj.modifiers.new("Armature", "ARMATURE")
	mod.object = arm
	anims.build_actions(arm, body.anim_ctx())
	return arm, obj, body


def export(arm, obj, name):
	os.makedirs(OUT_DIR, exist_ok=True)
	bpy.ops.object.select_all(action="DESELECT")
	arm.select_set(True)
	obj.select_set(True)
	bpy.context.view_layer.objects.active = arm
	path = os.path.join(OUT_DIR, name + ".glb")
	bpy.ops.export_scene.gltf(
		filepath=path,
		export_format="GLB",
		use_selection=True,
		export_apply=False,
		export_animations=True,
		export_animation_mode="ACTIONS",
		export_force_sampling=True,
		export_frame_step=1,
		export_optimize_animation_size=False,
		export_anim_single_armature=True,
		export_reset_pose_bones=True,
		export_def_bones=False,
		export_skins=True,
		export_yup=True,
	)
	print(f"[villager] exported {path}")


def main():
	argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
	names = argv or ["fisher", "skater", "hut_keeper"]
	for n in names:
		arm, obj, body = build_character(CHARACTERS[n])
		print(f"[villager] {n}: hip {body.hip_z:.3f} torso {body.torso_len:.3f} arm_out "
			  f"{math.degrees(body.arm_out):.1f} crown {body.crown_z:.3f} head_r {body.head_r:.3f} "
			  f"tris~{sum(len(p.vertices) - 2 for p in obj.data.polygons)}")
		export(arm, obj, n)


if __name__ == "__main__":
	main()
