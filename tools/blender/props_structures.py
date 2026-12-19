"""Level 1 structures and static furniture: assets/props/*.glb.

Run: /Applications/Blender.app/Contents/MacOS/Blender -b -P tools/blender/props_structures.py [-- name ...]
Each model has its own "-convcolonly" colliders (convex StaticBody3D on import, layer 1).
Fronts face Blender -Y (Godot +Z). Origins at the base; exceptions are noted per builder.
"""

import math
import os
import random
import sys

sys.path.insert(0, os.path.dirname(__file__))
import props_lib as L  # noqa: E402

PLANK_COLOURS = ("wood", "wood_light", "wood")


def _planks(prefix, x0, x1, y, z0, z1, axis="x", width=0.2, thick=0.09, gap=0.012, skip=None):
	"""A wall of vertical planks along X (or Y) between x0 and x1 at depth y."""
	out = []
	n = max(1, round((x1 - x0) / width))
	w = (x1 - x0) / n
	for i in range(n):
		c = x0 + w * (i + 0.5)
		if skip and skip[0] < c < skip[1]:
			continue
		m = L.mat(PLANK_COLOURS[i % 3])
		h = (z1 - z0) - random.uniform(0.0, 0.04)
		size = (w - gap, thick, h) if axis == "x" else (thick, w - gap, h)
		loc = (c, y, z0) if axis == "x" else (y, c, z0)
		out.append(L.box("%s%d" % (prefix, i), size, loc, m, bevel=0.02, segments=2))
	return out


def hut():
	"""Hot chocolate hut. 3.4 x 2.6 m; serving window and counter on the front (-Y),
	open doorway on the right side (+X, y -0.45..1.05). Interior floor is walkable."""
	random.seed(4)
	W, D, H = 3.4, 2.6, 2.4
	hx, hy = W / 2, D / 2
	red = L.mat("roof", "brick")
	cream = L.mat("cream")
	dark = L.mat("wood_dark")
	parts = []
	parts.append(L.box("floor", (W - 0.1, D - 0.1, 0.05), (0, 0, 0), dark, bevel=0.01))
	parts += _planks("back", -hx, hx, hy - 0.045, 0, H)
	parts += _planks("left", -hy, hy, -hx + 0.045, 0, H, axis="y")
	parts += _planks("right", -hy, hy, hx - 0.045, 0, H, axis="y", skip=(-0.45, 1.05))
	parts.append(L.box("lintel", (0.09, 1.7, 0.4), (hx - 0.045, 0.3, 2.0), dark, bevel=0.02))
	parts += _planks("front_low", -hx, hx, -hy + 0.045, 0, 1.0)
	parts += _planks("front_high", -hx, hx, -hy + 0.045, 2.05, H)
	for sx in (-1, 1):
		for sy in (-1, 1):
			parts.append(L.box("post%d%d" % (sx, sy), (0.16, 0.16, H + 0.05), (sx * (hx - 0.02), sy * (hy - 0.02), 0), dark,
				bevel=0.03))
	# Counter shelf, sticking out front and back.
	parts.append(L.box("counter", (W - 0.1, 0.62, 0.07), (0, -hy + 0.05, 1.0), L.mat("wood_light"), bevel=0.025))
	# Striped awning over the window.
	n = 9
	for i in range(n):
		m = red if i % 2 == 0 else cream
		x = -hx - 0.1 + (W + 0.2) * (i + 0.5) / n
		parts.append(L.box("awn%d" % i, ((W + 0.2) / n + 0.002, 0.8, 0.05), (x, -hy - 0.36, 2.2), m, bevel=0.015,
			rot=(-18, 0, 0)))
		# Scalloped flap along the front edge.
		fr = (W + 0.2) / n * 0.5
		flap = L.cyl("flap%d" % i, fr, 0.035, (x, -hy - 0.715, 2.1), m, verts=20, bevel=0.01, rot=(90, 0, 0))
		for v in flap.data.vertices:
			v.co.y = min(v.co.y, 0.0)
			v.co.y *= 0.55
		flap.data.update()
		parts.append(flap)
	# Gable roof, ridge along X.
	pitch = 28
	half = hy + 0.35
	slab = half / math.cos(math.radians(pitch))
	rise = math.tan(math.radians(pitch)) * half
	for sy in (-1, 1):
		yc = sy * half / 2
		zc = H + rise / 2 - 0.02
		parts.append(L.box("roof%d" % sy, (W + 0.5, slab, 0.12), (0, yc, zc - 0.06), red, bevel=0.04,
			rot=(sy * pitch, 0, 0)))
		snow = L.box("roofsnow%d" % sy, (W + 0.42, slab - 0.08, 0.14), (0, yc, zc + 0.04), L.mat("snow"), bevel=0.06,
			segments=3, rot=(sy * pitch, 0, 0))
		parts.append(snow)
	# Gable ends (triangles) front and back.
	for sy in (-1, 1):
		parts.append(L.prism("gable%d" % sy, [(-hx, H - 0.02), (hx, H - 0.02), (0, H + rise - 0.02)], 0.08, sy * (hy - 0.05),
			L.mat("wood")))
	# Shop board on the front gable.
	parts.append(L.box("board", (1.6, 0.06, 0.4), (0, -hy - 0.12, H + 0.06), L.mat("plum"), bevel=0.03))
	parts.append(L.text("board_txt", "COCOA", 0.24, (0, -hy - 0.155, H + 0.26), L.mat("letters_noline", "cream"),
		depth=0.008))
	# Chimney pipe.
	parts.append(L.cyl("pipe", 0.09, 1.1, (1.0, 0.55, H + 0.2), L.mat("metal"), verts=16, bevel=0.01))
	parts.append(L.cyl("pipecap", 0.16, 0.08, (1.0, 0.55, H + 1.3), L.mat("metal"), r2=0.05, verts=16, bevel=0.01))
	# Interior: back shelf with jars, a little stove, key hook on the left wall.
	parts.append(L.box("shelf", (2.2, 0.3, 0.05), (-0.2, hy - 0.25, 1.35), L.mat("wood_light"), bevel=0.015))
	for i, c in enumerate(("mustard", "red", "teal", "plum", "cream")):
		parts.append(L.cyl("jar%d" % i, 0.07, 0.18, (-1.1 + i * 0.4, hy - 0.25, 1.4), L.mat(c), verts=14, bevel=0.02))
	parts.append(L.box("stove", (0.6, 0.5, 0.75), (1.0, hy - 0.35, 0.05), L.mat("metal"), bevel=0.04))
	parts.append(L.cyl("pot", 0.16, 0.2, (1.0, hy - 0.35, 0.8), L.mat("red"), verts=18, bevel=0.03))
	parts.append(L.box("hookboard", (0.04, 0.3, 0.12), (-hx + 0.11, -0.4, 1.5), L.mat("wood_dark"), bevel=0.01))
	parts.append(L.torus("hook", 0.03, 0.007, (-hx + 0.15, -0.4, 1.55), L.mat("brass"), rot=(90, 0, 90), arc=200,
		major_segs=12, minor_segs=6))
	L.join("hut", parts)
	# Colliders: walls, counter block, roof.
	L.collider_box("hut_back", (W, 0.14, H), (0, hy - 0.07, 0))
	L.collider_box("hut_left", (0.14, D, H), (-hx + 0.07, 0, 0))
	L.collider_box("hut_right_a", (0.14, hy - 0.45, H), (hx - 0.07, (-hy - 0.45) / 2, 0))
	L.collider_box("hut_right_b", (0.14, hy - 1.05, H), (hx - 0.07, (1.05 + hy) / 2, 0))
	L.collider_box("hut_front", (W + 0.1, 0.45, 1.07), (0, -hy + 0.1, 0))
	L.collider_box("hut_front_high", (W, 0.14, H - 2.0), (0, -hy + 0.07, 2.0))
	L.collider_box("hut_roof", (W + 0.4, D + 0.6, rise + 0.2), (0, 0, H))
	L.collider_box("hut_stove", (0.62, 0.52, 0.8), (1.0, hy - 0.35, 0))


def bench():
	wood = L.mat("wood")
	iron = L.mat("iron", "#3B3744")
	parts = []
	for i in range(4):
		parts.append(L.box("seat%d" % i, (1.6, 0.1, 0.045), (0, -0.2 + i * 0.12, 0.43), wood, bevel=0.015))
	for i in range(3):
		parts.append(L.box("back%d" % i, (1.6, 0.045, 0.1), (0, 0.26 + i * 0.02, 0.58 + i * 0.13), wood, bevel=0.015,
			rot=(-10, 0, 0)))
	for x in (-0.65, 0.65):
		parts.append(L.box("legf%d" % (x * 10), (0.06, 0.06, 0.43), (x, -0.2, 0), iron, bevel=0.015))
		parts.append(L.box("legb%d" % (x * 10), (0.06, 0.06, 0.95), (x, 0.27, 0), iron, bevel=0.015, rot=(-10, 0, 0)))
		parts.append(L.box("arm%d" % (x * 10), (0.07, 0.55, 0.05), (x * 1.18, 0.0, 0.62), iron, bevel=0.02))
		parts.append(L.box("armpost%d" % (x * 10), (0.05, 0.05, 0.2), (x * 1.18, -0.22, 0.43), iron, bevel=0.015))
		parts.append(L.box("rail%d" % (x * 10), (0.05, 0.5, 0.05), (x, 0.03, 0.38), iron, bevel=0.015))
	# A little drift of snow on the backrest.
	parts.append(L.box("snowtop", (1.5, 0.08, 0.05), (0, 0.36, 0.95), L.mat("snow"), bevel=0.024, rot=(-10, 0, 0)))
	L.join("bench", parts)
	L.collider_box("bench", (1.75, 0.6, 0.5), (0, 0.03, 0))
	L.collider_box("bench_back", (1.7, 0.15, 0.5), (0, 0.3, 0.5))


def snowman():
	"""Half-built snowman: three balls, twig arms, coal buttons; no face, hat or scarf."""
	snow = L.mat("snow")
	twig = L.mat("bark")
	coal = L.mat("coal", "ink")
	b1 = L.sphere("base", 0.52, (0, 0, 0.44), snow, scale=(1, 1, 0.88), segs=32, rings=18)
	b2 = L.sphere("mid", 0.37, (0.02, 0.01, 1.08), snow, scale=(1, 1, 0.92), segs=28, rings=16)
	b3 = L.sphere("head", 0.26, (0.0, 0.0, 1.55), snow, segs=28, rings=16)
	for b, s in ((b1, 1), (b2, 2), (b3, 3)):
		L.displace(b, 0.02, 2.5, seed=s)
	parts = [b1, b2, b3]
	for side in (-1, 1):
		pts = [(side * 0.3, 0, 1.15), (side * 0.6, -0.02, 1.32), (side * 0.78, 0.0, 1.5)]
		parts.append(L.tube_path("arm%d" % side, pts, 0.022, twig, sides=6, radii=[0.028, 0.02, 0.012]))
		parts.append(L.tube_path("finger%d" % side, [(side * 0.62, -0.02, 1.34), (side * 0.75, -0.02, 1.32)], 0.012, twig,
			sides=5))
	for i, z in enumerate((0.95, 1.1, 1.25)):
		y = -math.sqrt(max(0.37 ** 2 - (z - 1.08) ** 2, 0.01)) * 0.98
		parts.append(L.sphere("button%d" % i, 0.035, (0.02, y + 0.01, z), coal, segs=10, rings=6))
	L.join("snowman", parts)
	L.collider_cyl("snowman", 0.5, 1.8)


def woodpile():
	"""Stacked logs, 1.4 m wide, logs running front to back. Front faces -Y."""
	random.seed(7)
	bark = L.mat("bark")
	end = L.mat("logend", "wood_light")
	ring = L.mat("logring", "wood")
	parts = []
	r = 0.095
	rows = (7, 6, 5, 4)
	for j, n in enumerate(rows):
		for i in range(n):
			x = (i - (n - 1) / 2) * r * 2.02 + random.uniform(-0.01, 0.01)
			z = r + j * r * 1.75
			ln = 0.62 + random.uniform(-0.04, 0.04)
			dy = random.uniform(-0.04, 0.04)
			rr = r * random.uniform(0.92, 1.04)
			parts.append(L.cyl("log%d_%d" % (j, i), rr, ln, (x, ln / 2 + dy, z), bark, verts=12, bevel=0.015,
				rot=(90, 0, 0)))
			parts.append(L.cyl("end%d_%d" % (j, i), rr * 0.8, 0.01, (x, -ln / 2 + dy, z), end, verts=12, bevel=0.003,
				rot=(90, 0, 0)))
			parts.append(L.torus("ring%d_%d" % (j, i), rr * 0.4, 0.008, (x, -ln / 2 + dy - 0.012, z), ring, rot=(90, 0, 0),
				major_segs=12, minor_segs=4))
	for x in (-0.78, 0.78):
		parts.append(L.box("stake%d" % (x * 10), (0.07, 0.07, 0.85), (x, 0, 0), L.mat("wood_dark"), bevel=0.02))
	top = L.blob("snowcap", [((x, 0, 0.72), 0.22, (1.6, 1.1, 0.4)) for x in (-0.3, 0.0, 0.3)], L.mat("snow"),
		resolution=0.05)
	parts.append(top)
	L.join("woodpile", parts)
	L.collider_box("woodpile", (1.6, 0.7, 0.85))


def jetty():
	"""Jetty deck running along +X from the origin (shore end), 6 m long, 1.5 m wide.
	Origin is the post feet (set it at ice level); the deck top is 0.33 m above it."""
	random.seed(3)
	parts = []
	length, width, top = 6.0, 1.5, 0.33
	n = 22
	for i in range(n):
		x = (i + 0.5) * length / n
		m = L.mat(PLANK_COLOURS[i % 3])
		parts.append(L.box("plank%d" % i, (length / n - 0.025, width + random.uniform(-0.05, 0.05), 0.06),
			(x, random.uniform(-0.02, 0.02), top - 0.06), m, bevel=0.015, segments=2, rot=(0, 0, random.uniform(-1.5, 1.5))))
	for y in (-0.55, 0.55):
		parts.append(L.box("stringer%d" % (y * 10), (length, 0.1, 0.12), (length / 2, y, top - 0.18), L.mat("wood_dark"),
			bevel=0.02))
	for x in (0.3, 2.9, 5.7):
		for y in (-0.72, 0.72):
			parts.append(L.cyl("post%d%d" % (x * 10, y * 10), 0.09, top + 0.3, (x, y, 0), L.mat("wood_dark"), verts=12,
				bevel=0.03))
			parts.append(L.sphere("postsnow%d%d" % (x * 10, y * 10), 0.1, (x, y, top + 0.3), L.mat("snow"),
				scale=(1, 1, 0.5), segs=14, rings=8))
	# Rope between the end posts.
	parts.append(L.tube_path("rope", [(5.7, -0.72, top + 0.22), (5.7, 0, top + 0.08), (5.7, 0.72, top + 0.22)], 0.018,
		L.mat("rope"), sides=6))
	# Snow drifted along the edges.
	for y in (-0.62, 0.62):
		parts.append(L.blob("drift%d" % (y * 10), [((x, y, top), 0.25, (2.0, 0.5, 0.25)) for x in (0.6, 1.6, 3.4, 4.6)],
			L.mat("snow"), resolution=0.06))
	L.join("jetty", parts)
	L.collider_box("jetty_deck", (length + 0.1, width + 0.1, 0.14), (length / 2, 0, top - 0.12))


def gate_posts():
	"""Brick gate pillars 3 m apart with a MARKET arch. The leaf (gate_leaf.glb) hinges
	on the left pillar at x = -1.5. Origin at the centre of the gateway."""
	brick = L.mat("brick")
	stone = L.mat("stone_light")
	parts = []
	for x in (-1.78, 1.78):
		parts.append(L.box("pillar%d" % x, (0.52, 0.52, 1.9), (x, 0, 0), brick, bevel=0.04))
		for k in range(5):
			parts.append(L.box("course%d_%d" % (x, k), (0.54, 0.54, 0.03), (x, 0, 0.3 + k * 0.33), L.mat("mortar", "#E7D9C9"),
				bevel=0.012))
		parts.append(L.box("cap%d" % x, (0.66, 0.66, 0.12), (x, 0, 1.9), stone, bevel=0.04))
		parts.append(L.sphere("ball%d" % x, 0.16, (x, 0, 2.15), stone, segs=18, rings=10))
		parts.append(L.blob("capsnow%d" % x, [((x, 0, 2.04), 0.3, (1.1, 1.1, 0.35)), ((x, 0, 2.28), 0.13, (1, 1, 0.6))],
			L.mat("snow"), resolution=0.04))
	# Iron arch with a sign.
	iron = L.mat("iron", "#3B3744")
	pts = [(-1.78, 0, 2.0)] + [(math.cos(math.radians(a)) * -1.78, 0, 2.0 + math.sin(math.radians(a)) * 0.9)
		for a in range(15, 166, 15)] + [(1.78, 0, 2.0)]
	parts.append(L.tube_path("arch", pts, 0.035, iron, sides=8))
	parts.append(L.box("archsign", (1.7, 0.06, 0.38), (0, -0.02, 2.55), L.mat("teal"), bevel=0.04))
	parts.append(L.text("archtxt", "MARKET", 0.24, (0, -0.06, 2.74), L.mat("letters_noline", "cream"), depth=0.008))
	parts.append(L.text("archtxt_b", "MARKET", 0.24, (0, 0.02, 2.74), L.mat("letters_noline", "cream"), depth=0.008,
		rot=(90, 0, 180)))
	L.join("gate_posts", parts)
	for x in (-1.78, 1.78):
		L.collider_box("gate_pillar%d" % x, (0.66, 0.66, 2.1), (x, 0, 0))


def gate_leaf():
	"""Single gate leaf, 3.0 m wide x 1.45 m. Origin at the hinge foot; opens about +Z."""
	wood = L.mat("gatewood", "green")
	dark = L.mat("wood_dark")
	iron = L.mat("iron", "#3B3744")
	parts = []
	W = 3.0
	for z in (0.25, 1.25):
		parts.append(L.box("rail%d" % (z * 10), (W, 0.07, 0.12), (W / 2, 0, z), wood, bevel=0.025))
	n = 11
	for i in range(n):
		x = 0.12 + i * (W - 0.24) / (n - 1)
		h = 1.35 + 0.08 * math.sin(math.pi * i / (n - 1))
		parts.append(L.box("picket%d" % i, (0.11, 0.05, h), (x, -0.05, 0.08), wood, bevel=0.02))
		parts.append(L.sphere("tip%d" % i, 0.06, (x, -0.05, h + 0.08), wood, scale=(1, 0.45, 1), segs=10, rings=6))
	brace = L.box("brace", (math.hypot(W - 0.3, 0.95), 0.06, 0.1), (W / 2, 0.05, 0.3), dark, bevel=0.02)
	brace.rotation_euler = (0, -math.atan2(0.95, W - 0.3), 0)
	parts.append(brace)
	for z in (0.3, 1.2):
		parts.append(L.cyl("hinge%d" % (z * 10), 0.04, 0.14, (0.0, 0, z), iron, verts=10, bevel=0.01))
	parts.append(L.box("hasp", (0.12, 0.09, 0.08), (W - 0.06, 0, 0.78), iron, bevel=0.015))
	L.join("gate_leaf", parts)
	L.collider_box("gate_leaf", (W, 0.2, 1.5), (W / 2, -0.02, 0))


def fence():
	"""3 m rustic fence segment centred on the origin, along X."""
	random.seed(11)
	parts = []
	for x in (-1.5, 1.5):
		parts.append(L.box("post%d" % x, (0.13, 0.13, 1.15), (x, 0, 0), L.mat("wood_dark"), bevel=0.03))
		parts.append(L.sphere("postsnow%d" % x, 0.09, (x, 0, 1.15), L.mat("snow"), scale=(1, 1, 0.55), segs=12, rings=8))
	for z in (0.4, 0.88):
		rail = L.box("rail%d" % (z * 10), (3.05, 0.07, 0.11), (0, -0.08, z), L.mat("wood"), bevel=0.025)
		rail.rotation_euler = (0, math.radians(random.uniform(-1.5, 1.5)), 0)
		parts.append(rail)
	parts.append(L.blob("railsnow", [((x, -0.08, 1.0), 0.14, (2.6, 0.55, 0.45)) for x in (-1.0, -0.2, 0.7)],
		L.mat("snow"), resolution=0.04))
	L.join("fence", parts)
	L.collider_box("fence", (3.1, 0.25, 1.2), (0, -0.04, 0))


def lamp_post():
	iron = L.mat("iron", "#3B3744")
	glass = L.mat("lamp_glass", "lamp", emission="lamp", emission_strength=2.0)
	parts = [
		L.cyl("foot", 0.2, 0.18, (0, 0, 0), iron, r2=0.13, verts=16, bevel=0.03),
		L.cyl("pole", 0.055, 2.75, (0, 0, 0.18), iron, verts=12, bevel=0.01),
		L.torus("collar", 0.07, 0.02, (0, 0, 0.6), iron, major_segs=14, minor_segs=6),
		L.cyl("cradle", 0.12, 0.06, (0, 0, 2.9), iron, r2=0.16, verts=16, bevel=0.015),
		L.cyl("glass", 0.13, 0.36, (0, 0, 2.96), glass, r2=0.16, verts=6, bevel=0.01),
		L.cyl("roof", 0.25, 0.16, (0, 0, 3.32), iron, r2=0.04, verts=6, bevel=0.02),
		L.sphere("finial", 0.045, (0, 0, 3.52), iron, segs=10, rings=6),
		L.blob("snow", [((0, 0, 3.4), 0.18, (1.1, 1.1, 0.45))], L.mat("snow"), resolution=0.03),
	]
	for i in range(6):
		a = math.radians(i * 60 + 30)
		parts.append(L.box("frame%d" % i, (0.025, 0.025, 0.38), (math.cos(a) * 0.15, math.sin(a) * 0.15, 2.95), iron,
			bevel=0.008, rot=(0, 0, 0)))
	L.join("lamp_post", parts)
	L.collider_cyl("lamp_post", 0.16, 3.0)


def nest():
	"""Reed nest for the goose, 1.1 m across. No collider: the goose sits in it."""
	random.seed(5)
	straw = L.mat("straw", "reed")
	dark = L.mat("twig", "reed_dark")
	down = L.mat("down", "cream")
	parts = []
	ring = L.torus("ring", 0.42, 0.15, (0, 0, 0.1), straw, major_segs=36, minor_segs=12)
	for v in ring.data.vertices:
		v.co.z *= 0.75
	L.displace(ring, 0.04, 6.0, seed=2)
	parts.append(ring)
	parts.append(L.cyl("bed", 0.4, 0.06, (0, 0, 0.0), down, verts=24, bevel=0.03))
	for i in range(26):
		a = random.uniform(0, math.tau)
		r = random.uniform(0.38, 0.52)
		ln = random.uniform(0.25, 0.4)
		t = a + math.pi / 2 + random.uniform(-0.6, 0.6)
		p0 = (math.cos(a) * r - math.cos(t) * ln / 2, math.sin(a) * r - math.sin(t) * ln / 2, random.uniform(0.12, 0.24))
		p1 = (math.cos(a) * r + math.cos(t) * ln / 2, math.sin(a) * r + math.sin(t) * ln / 2, random.uniform(0.12, 0.24))
		parts.append(L.tube_path("twig%d" % i, [p0, p1], 0.012, dark if i % 3 else straw, sides=5))
	for i in range(3):
		a = i * 2.1
		parts.append(L.sphere("feather%d" % i, 0.06, (math.cos(a) * 0.15, math.sin(a) * 0.15, 0.07), L.mat("white"),
			scale=(1, 0.35, 0.18), rot=(0, 0, math.degrees(a)), segs=10, rings=6))
	L.join("nest", parts)


BUILDERS = {
	"hut": hut,
	"bench": bench,
	"snowman": snowman,
	"woodpile": woodpile,
	"jetty": jetty,
	"gate_posts": gate_posts,
	"gate_leaf": gate_leaf,
	"fence": fence,
	"lamp_post": lamp_post,
	"nest": nest,
}

if __name__ == "__main__":
	only = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
	for name, fn in BUILDERS.items():
		if not only or name in only:
			L.build("assets/props/%s.glb" % name, fn)
