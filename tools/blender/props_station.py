"""Level 4 (Railway Station) props: assets/props/*.glb.

Run: /Applications/Blender.app/Contents/MacOS/Blender -b -P tools/blender/props_station.py [-- name ... --preview <dir>]
Fronts face Blender -Y (Godot +Z); origins are on the ground unless a builder says otherwise.
No colliders: the level scenes provide their own shapes.
`--preview <dir>` also renders <name>.png (front three-quarter) and <name>_back.png for a visual check.

Railway conventions (Blender axes; Godot: x same, Godot y = Blender z, Godot z = -Blender y):
- Track runs along X. Rail centrelines at y = +-GAUGE_HALF, rail tops at RAIL_TOP above rail-bed ground.
- Rolling stock has its origin on the track centreline at rail-bed ground level, so it drops straight
  onto a track_section origin. Buffer centres are at BUFFER_Z, buffer heads at y = +-BUFFER_Y.
- No vehicle is wider than +-VEHICLE_HALF; put the platform edge face 1.1 m from the track centreline.
- The platform lies on the Blender +Y side of the track (Godot -Z, north).
"""

import math
import os
import random
import sys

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
yz_prism = H.yz_prism
clamp_ground = H.clamp_ground

GAUGE_HALF = 0.55
RAIL_TOP = 0.22
BUFFER_Z = 0.55
BUFFER_Y = 0.6
VEHICLE_HALF = 1.0
PLATFORM_H = 0.5
DARK_TEAL = H.DARK_TEAL
IRON = "#3B3744"


# ---------------------------------------------------------------- helpers

def bx(name, x0, x1, y0, y1, z0, z1, material, bevel=0.02, segments=3):
	"""Rounded box from extents."""
	return L.box(name, (x1 - x0, y1 - y0, z1 - z0), ((x0 + x1) / 2, (y0 + y1) / 2, z0), material, bevel=bevel,
		segments=segments)


def cx(name, r, x0, x1, y, z, material, r2=None, verts=20, bevel=0.01):
	"""Cylinder along X from x0 to x1 (r2 is the radius at x1)."""
	return L.cyl(name, r, x1 - x0, (x0, y, z), material, r2=r2, verts=verts, bevel=bevel, rot=(0, 90, 0))


def cy(name, r, ya, yb, x, z, material, verts=20, bevel=0.01):
	"""Cylinder along Y between ya and yb."""
	y0, y1 = min(ya, yb), max(ya, yb)
	return L.cyl(name, r, y1 - y0, (x, y1, z), material, verts=verts, bevel=bevel, rot=(90, 0, 0))


def flat_poly(name, pts_xy, z0, z1, material, bevel=0.01):
	"""Polygon in the XY plane extruded from z0 to z1."""
	ob = L.prism(name, [(x, -y) for x, y in pts_xy], z1 - z0, 0.0, material, bevel=bevel)
	xform([ob], Matrix.Translation((0, 0, (z0 + z1) / 2)) @ Matrix.Rotation(math.radians(90), 4, "X"))
	return ob


def arc_pts(half, z0, rise, n=12):
	"""(y, z) points of a shallow arc from -half to +half, z0 at the ends and z0 + rise at the crown."""
	return [(-half + 2 * half * i / n, z0 + rise * (1 - ((-half + 2 * half * i / n) / half) ** 2)) for i in range(n + 1)]


def arc_roof(name, x0, x1, half, z0, rise, thick, material, bevel=0.03):
	"""Curved carriage-style roof along X: arc top, arc underside `thick` below."""
	top = arc_pts(half, z0 + thick, rise)
	bot = arc_pts(half, z0, rise)
	return yz_prism(name, top + list(reversed(bot)), x1 - x0, (x0 + x1) / 2, material, bevel=bevel)


def arc_snow(name, x0, x1, half_roof, roof_top, rise, half_snow, thick, material, bevel=0.03, n=16):
	"""Snow cap lying on an arc_roof whose top surface is z = roof_top + rise * (1 - (y / half_roof)^2):
	thickest on the crown, thinning to nothing at +-half_snow."""
	bot, top = [], []
	for i in range(n + 1):
		y = -half_snow + 2 * half_snow * i / n
		z = roof_top + rise * (1 - (y / half_roof) ** 2) - 0.01
		bot.append((y, z))
		top.append((y, z + 0.006 + thick * math.sqrt(max(0.0, 1 - (y / half_snow) ** 2))))
	return yz_prism(name, top + list(reversed(bot)), x1 - x0, (x0 + x1) / 2, material, bevel=bevel)


def letters(prefix, x0, x1, z, h, y, material, rng, facing=-1, depth=0.012, gap=None, word_gap=None, max_words=9,
		count=None, widths=(0.45, 0.85)):
	"""Abstract lettering: rounded blocks of random widths, grouped into words, on the face plane y.
	`count` gives a single word of exactly that many letters."""
	gap = h * 0.25 if gap is None else gap
	word_gap = h * 0.8 if word_gap is None else word_gap
	out = []
	x = x0
	words = 0
	while x < x1 and words < max_words:
		for k in range(count or rng.randint(2, 5)):
			w = h * rng.uniform(*widths)
			if x + w > x1:
				break
			out.append(bx("%s%d" % (prefix, len(out)), x, x + w, min(y, y + facing * depth), max(y, y + facing * depth),
				z, z + h, material, bevel=min(0.008, h * 0.2), segments=2))
			x += w + gap
		x += word_gap
		words += 1
	return out


def wheel(prefix, x, side, r, tyre, disc, hub, spoke=None, t=0.1, nspokes=8):
	"""Railway wheel on the rail at y = side * GAUGE_HALF with its tread on RAIL_TOP, flange inside."""
	zc = RAIL_TOP + r
	yc = side * GAUGE_HALF
	yo, yi = yc + side * t / 2, yc - side * t / 2
	parts = [
		cy(prefix + "tyre", r, yi, yo, x, zc, tyre, verts=28, bevel=0.012),
		cy(prefix + "flange", r + 0.03, yi - side * 0.025, yi, x, zc, tyre, verts=28, bevel=0.008),
		cy(prefix + "disc", r * 0.8, yo, yo + side * 0.012, x, zc, disc, verts=28, bevel=0.005),
		cy(prefix + "hub", r * 0.24, yo, yo + side * 0.04, x, zc, hub, verts=16, bevel=0.01),
	]
	if spoke is not None:
		ys = yo + side * 0.016
		for k in range(nspokes):
			a = TAU * (k + 0.5) / nspokes
			parts.append(rod("%sspoke%d" % (prefix, k), (x + r * 0.22 * math.cos(a), ys, zc + r * 0.22 * math.sin(a)),
				(x + r * 0.78 * math.cos(a), ys, zc + r * 0.78 * math.sin(a)), r * 0.07, spoke, sides=6))
	return parts


def buffers(prefix, x_beam, direction, beam_mat, stock, head):
	"""A pair of sprung buffers from a beam face at x_beam, pointing along `direction` (+1/-1 in X)."""
	parts = []
	for s in (-1, 1):
		y = s * BUFFER_Y
		a, b = x_beam, x_beam + direction * 0.11
		parts.append(cx("%sstock%d" % (prefix, s), 0.07, min(a, b), max(a, b), y, BUFFER_Z, stock, verts=14, bevel=0.01))
		a2, b2 = b, b + direction * 0.04
		parts.append(cx("%shead%d" % (prefix, s), 0.13, min(a2, b2), max(a2, b2), y, BUFFER_Z, head, verts=24, bevel=0.012))
		parts.append(bx("%sflange%d" % (prefix, s), min(a, a + direction * 0.02), max(a, a + direction * 0.02), y - 0.1,
			y + 0.1, BUFFER_Z - 0.1, BUFFER_Z + 0.1, stock, bevel=0.01))
	# Coupling hook and a slack link of chain.
	parts.append(bx(prefix + "hook", min(x_beam, x_beam + direction * 0.1), max(x_beam, x_beam + direction * 0.1), -0.03, 0.03,
		BUFFER_Z - 0.04, BUFFER_Z + 0.04, stock, bevel=0.012))
	parts.append(L.torus(prefix + "link", 0.06, 0.014, (x_beam + direction * 0.13, 0, BUFFER_Z - 0.06), stock,
		rot=(90, 0, 0), major_segs=14, minor_segs=6))
	return parts


def lining(prefix, x0, x1, z0, z1, y, material, w=0.025, depth=0.008):
	"""Painted lining: a thin rectangular frame on the face plane y (outer side by the sign of y)."""
	s = 1 if y > 0 else -1
	ya, yb = y, y + s * depth
	y0, y1 = min(ya, yb), max(ya, yb)
	return [
		bx(prefix + "t", x0, x1, y0, y1, z1 - w, z1, material, bevel=0.004, segments=1),
		bx(prefix + "b", x0, x1, y0, y1, z0, z0 + w, material, bevel=0.004, segments=1),
		bx(prefix + "l", x0, x0 + w, y0, y1, z0, z1, material, bevel=0.004, segments=1),
		bx(prefix + "r", x1 - w, x1, y0, y1, z0, z1, material, bevel=0.004, segments=1),
	]


def snow_lumps(prefix, spots, material):
	"""Flattened snow ellipsoids: spots = [(x, y, z, sx, sy, sz), ...]."""
	return [ell("%s%d" % (prefix, i), (x, y, z), (sx, sy, sz), material, segs=14, rings=8)
		for i, (x, y, z, sx, sy, sz) in enumerate(spots)]


def window(prefix, x0, x1, z0, z1, y, glass, frame, bar, facing=-1, sill=None, bars=(1, 2)):
	"""Glazed window on a wall face at y: frame proud of the wall, panes, glazing bars, optional sill."""
	f = facing
	parts = [bx(prefix + "glass", x0, x1, min(y, y + f * 0.02), max(y, y + f * 0.02), z0, z1, glass, bevel=0.01)]
	parts += lining(prefix + "fr", x0 - 0.06, x1 + 0.06, z0 - 0.06, z1 + 0.06, y, frame, w=0.08, depth=0.05)
	nx, nz = bars
	for i in range(1, nx + 1):
		x = x0 + (x1 - x0) * i / (nx + 1)
		parts.append(bx("%svb%d" % (prefix, i), x - 0.02, x + 0.02, min(y, y + f * 0.035), max(y, y + f * 0.035), z0, z1, bar,
			bevel=0.006, segments=1))
	for i in range(1, nz + 1):
		z = z0 + (z1 - z0) * i / (nz + 1)
		parts.append(bx("%shb%d" % (prefix, i), x0, x1, min(y, y + f * 0.035), max(y, y + f * 0.035), z - 0.02, z + 0.02, bar,
			bevel=0.006, segments=1))
	if sill is not None:
		parts.append(bx(prefix + "sill", x0 - 0.12, x1 + 0.12, min(y, y + f * 0.12), max(y, y + f * 0.12), z0 - 0.12, z0 - 0.04,
			sill, bevel=0.015))
	return parts


# ---------------------------------------------------------------- station building

ST_W, ST_D, ST_EAVES, ST_T = 9.0, 4.0, 3.2, 0.15
BOOTH_X0, BOOTH_X1 = -4.35, -1.85          # booth interior x (inside the west end and partition)
BOOTH_Y0, BOOTH_Y1 = -1.85, -0.25          # booth interior y (inside the front wall to the back partition)
HATCH_X0, HATCH_X1, HATCH_Z0, HATCH_Z1 = -4.05, -3.05, 0.75, 1.75
BDOOR_X0, BDOOR_X1, BDOOR_H = -2.75, -1.95, 2.15
COUNTER_TOP = 0.75
ENTRANCE_X0, ENTRANCE_X1 = 0.3, 1.5
CANOPY_Y = -4.3


def station_building():
	"""Branch-line station building. Walls 9.0 (x -4.5..4.5) by 4.0 (y -2..2), eaves 3.2, slate roof with
	the ridge along X at 4.6 and snow on it, chimneys to about 5.3. Platform-side canopy over the front
	(-Y) out to y = -4.3 on four posts at y = -4.05, underside 2.85..3.05, valance down to about 2.45.
	Ticket hatch in the front wall: opening x -4.05..-3.05, z 0.75..1.75, counter top 0.75 from y -2.35
	(outside) to -1.6 (inside). The clerk's booth behind it is hollow: interior x -4.35..-1.85,
	y -1.85..-0.25, floor 0.02, ceiling 2.7, with an open doorway in the front wall x -2.75..-1.95 to 2.15.
	The main entrance (x 0.3..1.5) has closed doors; the rest of the building is solid.
	With the canopy it needs 6.3 m of depth (more than one 3 m platform_edge): stand it on raised 0.5 ground
	behind the platform so the canopy reaches over the platform, or widen the platform there.
	Origin at the centre of the footprint on the ground (the platform top)."""
	rng = random.Random(41)
	brick = L.mat("brick")
	brick_d = L.mat("brick_dark", "#A94634")
	quoin = L.mat("quoin", "cream")
	plinth = L.mat("plinth", "stone")
	stone_l = L.mat("stone_light")
	teal = L.mat("trim", "teal")
	dark_teal = L.mat("trim_dark", DARK_TEAL)
	slate = L.mat("slate", "#5E6B7A")
	snow = L.mat("snow")
	glow = L.mat("window_glow", "lamp", emission="lamp", emission_strength=0.6)
	cream = L.mat("cream")
	wood = L.mat("wood")
	wood_l = L.mat("wood_light")
	wood_d = L.mat("wood_dark")
	ink = L.mat("ink")
	brass = L.mat("brass")
	mustard = L.mat("mustard")
	white = L.mat("valance", "white")
	hx, hy, E, T = ST_W / 2, ST_D / 2, ST_EAVES, ST_T
	parts = []
	# Solid masses: everything east of the booth, and the block behind the booth.
	parts.append(bx("core_a", BOOTH_X1, hx, -hy, hy, 0, E, brick, bevel=0.0))
	parts.append(bx("core_b", -hx, BOOTH_X1 + 0.01, BOOTH_Y1, hy, 0, E, brick, bevel=0.0))
	# Booth walls: west end, front wall around the hatch and the doorway, ceiling.
	parts.append(bx("booth_w", -hx, BOOTH_X0, -hy, BOOTH_Y1 + 0.01, 0, E, brick, bevel=0.0))
	fy0, fy1 = -hy, -hy + T
	for name, x0, x1, z0, z1 in (("f_a", BOOTH_X0 - 0.01, HATCH_X0, 0, E), ("f_low", HATCH_X0, HATCH_X1, 0, HATCH_Z0),
			("f_high", HATCH_X0, HATCH_X1, HATCH_Z1, E), ("f_b", HATCH_X1, BDOOR_X0, 0, E),
			("f_door", BDOOR_X0, BDOOR_X1, BDOOR_H, E), ("f_c", BDOOR_X1, BOOTH_X1 + 0.01, 0, E)):
		parts.append(bx(name, x0, x1, fy0, fy1, z0, z1, brick, bevel=0.0))
	parts.append(bx("booth_ceiling", BOOTH_X0, BOOTH_X1, BOOTH_Y0, BOOTH_Y1, 2.7, E - 0.02, cream, bevel=0.0))
	# Booth interior: plastered walls, boards, shelf of pigeonholes, a stool, a lamp.
	parts.append(bx("booth_floor", BOOTH_X0, BOOTH_X1, BOOTH_Y0, BOOTH_Y1, 0, 0.02, wood, bevel=0.0))
	parts.append(bx("plaster_back", BOOTH_X0, BOOTH_X1, BOOTH_Y1 - 0.02, BOOTH_Y1, 0.02, 2.7, cream, bevel=0.0))
	parts.append(bx("plaster_w", BOOTH_X0, BOOTH_X0 + 0.02, BOOTH_Y0, BOOTH_Y1, 0.02, 2.7, cream, bevel=0.0))
	parts.append(bx("plaster_e", BOOTH_X1 - 0.02, BOOTH_X1, BOOTH_Y0, BOOTH_Y1, 0.02, 2.7, cream, bevel=0.0))
	parts.append(bx("dado_back", BOOTH_X0, BOOTH_X1, BOOTH_Y1 - 0.035, BOOTH_Y1 - 0.02, 0.02, 0.9, wood_l, bevel=0.005))
	parts.append(bx("shelf", -4.2, -2.6, BOOTH_Y1 - 0.32, BOOTH_Y1 - 0.02, 1.15, 1.75, wood_d, bevel=0.012))
	for i in range(6):
		for j in range(2):
			x = -4.13 + i * 0.255
			parts.append(bx("hole%d_%d" % (i, j), x, x + 0.2, BOOTH_Y1 - 0.33, BOOTH_Y1 - 0.25, 1.2 + j * 0.28, 1.43 + j * 0.28,
				ink, bevel=0.006, segments=1))
			if (i + j) % 3 == 0:
				parts.append(bx("tix%d_%d" % (i, j), x + 0.04, x + 0.16, BOOTH_Y1 - 0.345, BOOTH_Y1 - 0.33, 1.22 + j * 0.28,
					1.34 + j * 0.28, mustard, bevel=0.004, segments=1))
	parts.append(L.cyl("stool_seat", 0.17, 0.05, (-3.55, -0.95, 0.62), wood, verts=18, bevel=0.015))
	for k in range(3):
		a = TAU * k / 3
		parts.append(rod("stool_leg%d" % k, (-3.55 + 0.17 * math.cos(a), -0.95 + 0.17 * math.sin(a), 0.02),
			(-3.55 + 0.1 * math.cos(a), -0.95 + 0.1 * math.sin(a), 0.63), 0.022, wood_d))
	parts.append(rod("lamp_flex", (-3.4, -1.0, 2.7), (-3.4, -1.0, 2.35), 0.01, ink, sides=6))
	parts.append(L.cyl("lamp_shade", 0.16, 0.12, (-3.4, -1.0, 2.25), dark_teal, r2=0.05, verts=18, bevel=0.01))
	parts.append(L.sphere("lamp_bulb", 0.06, (-3.4, -1.0, 2.24), L.mat("bulb_noline", "lamp", emission="lamp",
		emission_strength=2.0), segs=12, rings=8))
	# Ticket hatch: counter, brackets, teal frame, a small hood and a sign with lettering blocks.
	hc = (HATCH_X0 + HATCH_X1) / 2
	parts.append(bx("counter", HATCH_X0 - 0.1, HATCH_X1 + 0.1, -hy - 0.35, -hy + T + 0.25, COUNTER_TOP - 0.06, COUNTER_TOP,
		wood_l, bevel=0.02))
	for x in (HATCH_X0 + 0.1, HATCH_X1 - 0.1):
		parts.append(rod("bracket%d" % int(x * 100), (x, -hy - 0.28, COUNTER_TOP - 0.05), (x, -hy - 0.01, 0.42), 0.03, dark_teal))
	ft = 0.06
	parts += lining("hatchfr", HATCH_X0 - 0.08, HATCH_X1 + 0.08, HATCH_Z0, HATCH_Z1 + 0.08, -hy, teal, w=0.08, depth=ft)
	parts.append(bx("hood", HATCH_X0 - 0.2, HATCH_X1 + 0.2, -hy - 0.4, -hy, HATCH_Z1 + 0.32, HATCH_Z1 + 0.4, dark_teal,
		bevel=0.02))
	parts.append(bx("hoodsnow", HATCH_X0 - 0.17, HATCH_X1 + 0.17, -hy - 0.37, -hy, HATCH_Z1 + 0.4, HATCH_Z1 + 0.46, snow,
		bevel=0.025))
	parts.append(bx("hatch_sign", hc - 0.45, hc + 0.45, -hy - 0.05, -hy, HATCH_Z1 + 0.1, HATCH_Z1 + 0.3, mustard, bevel=0.015))
	parts += letters("hatch_txt", hc - 0.36, hc + 0.38, HATCH_Z1 + 0.15, 0.1, -hy - 0.05, ink, rng, max_words=1)
	# Booth doorway frame (open: no leaf).
	parts += lining("bdoorfr", BDOOR_X0 - 0.08, BDOOR_X1 + 0.08, -0.08, BDOOR_H + 0.08, -hy, teal, w=0.08, depth=ft)
	parts.append(bx("bdoor_step", BDOOR_X0 - 0.05, BDOOR_X1 + 0.05, -hy - 0.12, -hy + T, 0, 0.03, stone_l, bevel=0.01))
	# Main entrance: closed double doors with glass, fanlight, stone surround, lamp above.
	ex0, ex1 = ENTRANCE_X0, ENTRANCE_X1
	parts.append(bx("door_recess", ex0, ex1, -hy - 0.01, -hy + 0.01, 0, 2.55, ink, bevel=0.0))
	for i, (a, b) in enumerate(((ex0 + 0.02, (ex0 + ex1) / 2 - 0.01), ((ex0 + ex1) / 2 + 0.01, ex1 - 0.02))):
		parts.append(bx("door%d" % i, a, b, -hy - 0.05, -hy, 0.02, 2.2, teal, bevel=0.02))
		parts.append(bx("doorglass%d" % i, a + 0.1, b - 0.1, -hy - 0.07, -hy - 0.04, 1.3, 2.05, glow, bevel=0.01))
		parts += lining("doorpanel%d" % i, a + 0.1, b - 0.1, 0.2, 1.1, -hy - 0.05, dark_teal, w=0.03, depth=0.015)
		k = b - 0.09 if i == 0 else a + 0.09
		parts.append(L.sphere("knob%d" % i, 0.035, (k, -hy - 0.08, 1.05), brass, segs=12, rings=8))
	parts.append(bx("fanlight", ex0 + 0.02, ex1 - 0.02, -hy - 0.04, -hy, 2.26, 2.5, glow, bevel=0.01))
	for i in range(1, 4):
		x = ex0 + (ex1 - ex0) * i / 4
		parts.append(bx("fanbar%d" % i, x - 0.02, x + 0.02, -hy - 0.06, -hy, 2.26, 2.5, quoin, bevel=0.005, segments=1))
	parts += lining("doorsurround", ex0 - 0.14, ex1 + 0.14, -0.1, 2.68, -hy, quoin, w=0.14, depth=0.07)
	parts.append(bx("transom", ex0, ex1, -hy - 0.06, -hy, 2.2, 2.26, quoin, bevel=0.01))
	parts.append(bx("doorstep", ex0 - 0.2, ex1 + 0.2, -hy - 0.3, -hy, 0, 0.06, stone_l, bevel=0.02))
	# Windows: front, back and east end, warm lamp-lit glass with cream glazing bars and stone sills.
	for i, (x0, x1) in enumerate(((-1.25, -0.45), (2.15, 2.95), (3.35, 4.15))):
		parts += window("fw%d" % i, x0, x1, 0.95, 2.25, -hy, glow, quoin, quoin, facing=-1, sill=stone_l)
	for i, (x0, x1) in enumerate(((-3.0, -2.2), (0.6, 1.4), (2.8, 3.6))):
		parts += window("bw%d" % i, x0, x1, 0.95, 2.25, hy, glow, quoin, quoin, facing=1, sill=stone_l)
	ew = window("ew", -0.4, 0.4, 0.95, 2.25, 0.0, glow, quoin, quoin, facing=-1, sill=stone_l)
	xform(ew, Matrix.Translation((hx, 0, 0)) @ Matrix.Rotation(math.radians(90), 4, "Z"))
	parts += ew
	# Plinth, corner quoins, brick string course.
	for name, x0, x1, y0, y1 in (("pf_a", -hx - 0.03, BDOOR_X0, -hy - 0.04, -hy + 0.1),
			("pf_b", BDOOR_X1, ex0 - 0.14, -hy - 0.04, -hy + 0.1), ("pf_c", ex1 + 0.14, hx + 0.03, -hy - 0.04, -hy + 0.1),
			("pb", -hx - 0.03, hx + 0.03, hy - 0.1, hy + 0.04), ("pw", -hx - 0.04, -hx + 0.1, -hy - 0.03, hy + 0.03),
			("pe", hx - 0.1, hx + 0.04, -hy - 0.03, hy + 0.03)):
		parts.append(bx(name, x0, x1, y0, y1, 0, 0.45, plinth, bevel=0.025))
	for sx in (-1, 1):
		for sy in (-1, 1):
			for k in range(6):
				z = 0.5 + k * 0.39
				ax, ay = (0.36, 0.2) if k % 2 == 0 else (0.2, 0.36)
				# Thin slabs on the two faces meeting at the corner, so nothing pokes into the booth.
				xa, xb = sorted((sx * (hx + 0.035), sx * (hx - ax)))
				ya, yb = sorted((sy * hy, sy * (hy + 0.035)))
				parts.append(bx("quoinf%d%d_%d" % (sx, sy, k), xa, xb, ya, yb, z, z + 0.35, quoin, bevel=0.015, segments=2))
				xa, xb = sorted((sx * hx, sx * (hx + 0.035)))
				ya, yb = sorted((sy * (hy + 0.035), sy * (hy - ay)))
				parts.append(bx("quoins%d%d_%d" % (sx, sy, k), xa, xb, ya, yb, z, z + 0.35, quoin, bevel=0.015, segments=2))
	for name, x0, x1, y0, y1 in (("sc_f", -hx - 0.04, hx + 0.04, -hy - 0.05, -hy + 0.1),
			("sc_b", -hx - 0.04, hx + 0.04, hy - 0.1, hy + 0.05), ("sc_w", -hx - 0.05, -hx + 0.1, -hy - 0.04, hy + 0.04),
			("sc_e", hx - 0.1, hx + 0.05, -hy - 0.04, hy + 0.04)):
		parts.append(bx(name, x0, x1, y0, y1, 2.82, 2.9, brick_d, bevel=0.015))
	# Teal fascia under the eaves.
	for sy in (-1, 1):
		parts.append(bx("fascia%d" % sy, -hx - 0.35, hx + 0.35, sy * (hy + 0.28) - 0.04, sy * (hy + 0.28) + 0.04, E - 0.16,
			E + 0.02, teal, bevel=0.015))
		parts.append(bx("soffit%d" % sy, -hx - 0.35, hx + 0.35, min(sy * hy, sy * (hy + 0.28)), max(sy * hy, sy * (hy + 0.28)),
			E - 0.04, E, dark_teal, bevel=0.0))
	# Slate roof, ridge along X, with snow and drifts at the eaves.
	pitch = 35
	tan = math.tan(math.radians(pitch))
	half = hy + 0.32
	slab = half / math.cos(math.radians(pitch))
	rise = tan * half
	ridge_z = E + tan * hy
	for sy in (-1, 1):
		yc = sy * half / 2
		zc = E - 0.32 * tan + rise / 2
		parts.append(L.box("roof%d" % sy, (ST_W + 0.7, slab, 0.14), (0, yc, zc - 0.07), slate, bevel=0.04,
			rot=(-sy * pitch, 0, 0)))
		parts.append(L.box("roofsnow%d" % sy, (ST_W + 0.6, slab - 0.08, 0.2), (0, yc + sy * 0.02, zc + 0.03), snow, bevel=0.08,
			rot=(-sy * pitch, 0, 0)))
		for sx in (-1, 1):
			parts.append(L.box("barge%d%d" % (sx, sy), (0.06, slab + 0.02, 0.18), (sx * (hx + 0.32), yc, zc - 0.11), teal,
				bevel=0.02, rot=(-sy * pitch, 0, 0)))
		for i, (x, s) in enumerate(((-3.2, 0.55), (-1.0, 0.7), (1.4, 0.5), (3.4, 0.65))):
			parts.append(ell("drift%d%d" % (sy, i), (x, sy * (hy + 0.18), E + 0.22), (s, 0.22, 0.09), snow,
				rot=(sy * pitch, 0, 0), segs=16, rings=8))
	parts.append(L.cyl("ridgesnow", 0.2, ST_W + 0.6, (-(ST_W + 0.6) / 2, 0, ridge_z + 0.13), snow, verts=16, bevel=0.06,
		rot=(0, 90, 0)))
	for sx in (-1, 1):
		parts.append(yz_prism("gable%d" % sx, [(-hy, E - 0.02), (hy, E - 0.02), (0, ridge_z + 0.03)], 0.1,
			sx * (hx - 0.05), brick))
	# Chimneys.
	for i, x in enumerate((-3.3, 2.9)):
		parts.append(bx("chim%d" % i, x - 0.3, x + 0.3, -0.25, 0.25, ridge_z - 0.8, ridge_z + 0.75, brick, bevel=0.03))
		parts.append(bx("chimband%d" % i, x - 0.34, x + 0.34, -0.29, 0.29, ridge_z + 0.55, ridge_z + 0.65, brick_d,
			bevel=0.02))
		parts.append(bx("chimcap%d" % i, x - 0.36, x + 0.36, -0.31, 0.31, ridge_z + 0.75, ridge_z + 0.85, stone_l, bevel=0.025))
		for k, dx in enumerate((-0.14, 0.14)):
			parts.append(lathe("pot%d_%d" % (i, k), [(0.1, 0), (0.08, 0.12), (0.07, 0.24), (0.09, 0.3), (0.06, 0.3), (0.05, 0.1),
				(0, 0.1)], L.mat("pot", "#B5654A"), segs=16))
			parts[-1].location = (x + dx, 0, ridge_z + 0.85)
		parts.append(ell("chimsnow%d" % i, (x, 0, ridge_z + 0.86), (0.33, 0.28, 0.06), snow, segs=16, rings=8))
	# Platform canopy on four iron posts.
	cz_back, cz_front = 3.05, 2.85
	depth = -hy - CANOPY_Y
	ang = math.degrees(math.atan2(cz_back - cz_front, depth))
	can = bx("canopy", -hx - 0.15, hx + 0.15, CANOPY_Y, -hy, -0.04, 0.04, wood_d, bevel=0.02)
	can_snow = bx("canopy_snow", -hx - 0.1, hx + 0.1, CANOPY_Y + 0.05, -hy, 0.04, 0.16, snow, bevel=0.05)
	xform([can, can_snow], Matrix.Translation((0, -hy, cz_back + 0.04)) @ Matrix.Rotation(math.radians(ang), 4, "X")
		@ Matrix.Translation((0, hy, 0)))
	parts += [can, can_snow]
	post_y = CANOPY_Y + 0.25
	beam_z = cz_front - 0.02 + 0.25 * math.tan(math.radians(ang))
	parts.append(bx("canopy_beam", -hx - 0.1, hx + 0.1, post_y - 0.07, post_y + 0.07, beam_z - 0.18, beam_z, dark_teal,
		bevel=0.02))
	parts.append(bx("wall_plate", -hx, hx, -hy - 0.1, -hy, cz_back - 0.15, cz_back + 0.02, dark_teal, bevel=0.015))
	for i, x in enumerate((-4.2, -1.4, 1.75, 4.2)):
		parts.append(lathe("post%d" % i, [(0.13, 0), (0.13, 0.08), (0.09, 0.14), (0.065, 0.3), (0.06, beam_z - 0.42),
			(0.08, beam_z - 0.32), (0.13, beam_z - 0.2), (0.13, beam_z - 0.18), (0, beam_z - 0.18)], teal, segs=14))
		parts[-1].location = (x, post_y, 0)
		for k in range(1, 4):
			parts.append(L.torus("postring%d_%d" % (i, k), 0.064, 0.012, (x, post_y, 0.4 + k * 0.6), dark_teal, major_segs=14,
				minor_segs=5))
		for s in (-1, 1):
			if abs(x + s * 0.5) > hx:
				continue
			pts = [(x + s * (0.56 - 0.5 * math.cos(math.radians(a))), post_y, beam_z - 0.69 + 0.5 * math.sin(math.radians(a)))
				for a in range(0, 91, 10)]
			parts.append(L.tube_path("spandrel%d_%d" % (i, s), pts, 0.022, teal, sides=6))
	# Saw-tooth valance boards along the front and the ends.
	n = 48
	w = (ST_W + 0.3) / n
	vz = cz_front + 0.02
	for i in range(n):
		x0 = -hx - 0.15 + i * w
		parts.append(L.prism("val%d" % i, [(x0 + 0.006, vz), (x0 + w - 0.006, vz), (x0 + w - 0.006, vz - 0.3),
			(x0 + w / 2, vz - 0.4), (x0 + 0.006, vz - 0.3)], 0.03, CANOPY_Y - 0.02, white, bevel=0.006))
	for sx in (-1, 1):
		m = int(depth / w)
		for i in range(m):
			y0 = CANOPY_Y + i * (depth / m)
			yw = depth / m
			zt = cz_front + (cz_back - cz_front) * (y0 - CANOPY_Y) / depth + 0.02
			ob = yz_prism("valend%d_%d" % (sx, i), [(y0 + 0.006, zt), (y0 + yw - 0.006, zt), (y0 + yw - 0.006, zt - 0.3),
				(y0 + yw / 2, zt - 0.4), (y0 + 0.006, zt - 0.3)], 0.03, sx * (hx + 0.17), white, bevel=0.006)
			parts.append(ob)
	# Two pendant lamps under the canopy and a few icicles along the valance.
	lamp_m = L.mat("lamp_noline", "lamp", emission="lamp", emission_strength=2.0)
	for i, x in enumerate((-2.9, 0.9)):
		parts.append(rod("lflex%d" % i, (x, -3.1, 2.95), (x, -3.1, 2.6), 0.012, ink, sides=6))
		parts.append(L.cyl("lglass%d" % i, 0.11, 0.2, (x, -3.1, 2.38), lamp_m, r2=0.13, verts=8, bevel=0.01))
		parts.append(L.cyl("lcap%d" % i, 0.17, 0.08, (x, -3.1, 2.56), dark_teal, r2=0.05, verts=8, bevel=0.01))
	ice = L.mat("ice")
	for i in range(14):
		x = -hx + 0.3 + i * (ST_W - 0.6) / 13 + rng.uniform(-0.1, 0.1)
		ln = rng.uniform(0.12, 0.3)
		parts.append(L.cyl("icicle%d" % i, 0.025, ln, (x, CANOPY_Y - 0.02, vz - 0.38 - ln), ice, r2=0.004, verts=6, bevel=0.0,
			rot=(180, 0, 0)))
		parts[-1].location = (x, CANOPY_Y - 0.02, vz - 0.36)
	# Snow banked against the back and ends.
	parts += snow_lumps("bank", [(-2.5, hy + 0.05, 0.0, 1.2, 0.3, 0.2), (1.8, hy + 0.05, 0.0, 1.4, 0.3, 0.22),
		(hx + 0.05, 1.0, 0.0, 0.3, 0.9, 0.2)], snow)
	clamp_ground(parts)
	L.join("station_building", parts)


def station_name_board():
	"""Free-standing name board: two posts 2.6 apart (x = -1.3, 1.3), board 3.0 x 0.6 at z 1.75..2.35 with
	cream border and abstract cream lettering on both faces, snow on top. Origin at the centre on the ground."""
	rng = random.Random(7)
	post = L.mat("post", DARK_TEAL)
	face = L.mat("board_face", "teal")
	cream = L.mat("cream")
	letters_m = mat_noline("letters", "cream")
	snow = L.mat("snow")
	parts = []
	for sx in (-1, 1):
		x = sx * 1.3
		parts.append(bx("post%d" % sx, x - 0.06, x + 0.06, -0.06, 0.06, 0, 2.45, post, bevel=0.025))
		parts.append(bx("foot%d" % sx, x - 0.11, x + 0.11, -0.11, 0.11, 0, 0.18, post, bevel=0.03))
		parts.append(L.sphere("finial%d" % sx, 0.07, (x, 0, 2.5), L.mat("finial", "mustard"), segs=14, rings=8))
		parts.append(ell("capsnow%d" % sx, (x, 0, 2.56), (0.07, 0.07, 0.03), snow, segs=10, rings=6))
	parts.append(bx("board", -1.5, 1.5, -0.04, 0.04, 1.75, 2.35, face, bevel=0.02))
	for sy in (-1, 1):
		parts += lining("border%d" % sy, -1.5, 1.5, 1.75, 2.35, sy * 0.04, cream, w=0.06, depth=0.015)
	front = letters("lf", -1.3, 1.3, 1.92, 0.26, -0.04, letters_m, rng, max_words=1, gap=0.07, count=8, widths=(0.5, 0.75))
	# Centre the word.
	xs = [v.co.x + o.location.x for o in front for v in o.data.vertices]
	shift = -(min(xs) + max(xs)) / 2
	for o in front:
		o.location.x += shift
	back = [o.copy() for o in front]
	for o in back:
		o.data = o.data.copy()
		bpy.context.scene.collection.objects.link(o)
	xform(back, Matrix.Rotation(math.pi, 4, "Z"))
	parts += front + back
	parts.append(bx("boardsnow", -1.48, 1.48, -0.05, 0.05, 2.35, 2.41, snow, bevel=0.025))
	parts += snow_lumps("bsnow", [(-0.7, 0, 2.41, 0.4, 0.05, 0.035), (0.6, 0, 2.41, 0.5, 0.05, 0.04)], snow)
	L.join("station_name_board", parts)


# ---------------------------------------------------------------- platform, track

def platform_edge():
	"""Platform section 4.0 (x -2..2, ends flush so sections tile along X) by 3.0 (y -1.5..1.5), walk
	surface exactly 0.5. Stone coping on the track side (-Y, Godot +Z) to y -1.05, a pale safety line
	y -1.05..-0.95, paving to -0.55, then snow to the back; a few snow lumps up to 2 cm proud.
	Place the origin 2.6 m north (Godot -Z) of the track centreline: the edge face is then 1.1 m from it,
	about 8 cm clear of the widest platform-side vehicle part. Origin at the centre of the footprint on the ground."""
	rng = random.Random(5)
	stone = L.mat("stone")
	stone_l = L.mat("stone_light")
	stone_b = L.mat("stone_b", "#9CA4B0")
	snow = L.mat("snow")
	line = L.mat("safety_line", "white")
	P = PLATFORM_H
	parts = [bx("core", -2.0, 2.0, -1.44, 1.5, 0, P - 0.03, stone, bevel=0.0)]
	for i in range(4):
		x0 = -2.0 + i
		parts.append(bx("coping%d" % i, x0 + 0.006, x0 + 1.0 - 0.006, -1.5, -1.05, P - 0.14, P, stone_l if i % 2 else stone_b,
			bevel=0.025))
	parts.append(bx("line", -2.0, 2.0, -1.05, -0.95, P - 0.04, P, line, bevel=0.006, segments=1))
	for i in range(8):
		x0 = -2.0 + i * 0.5
		parts.append(bx("pave%d" % i, x0 + 0.006, x0 + 0.5 - 0.006, -0.95, -0.55, P - 0.05, P, stone_l if i % 2 == 0 else stone_b,
			bevel=0.012, segments=2))
	parts.append(bx("snow", -2.0, 2.0, -0.55, 1.5, P - 0.05, P, snow, bevel=0.0))
	for i, x in enumerate((-1.6, -0.9, -0.2, 0.55, 1.3)):
		parts.append(ell("edge%d" % i, (x + rng.uniform(-0.1, 0.1), -0.56, P - 0.015), (rng.uniform(0.25, 0.4), 0.1, 0.03), snow,
			segs=14, rings=6))
	for i in range(5):
		parts.append(ell("lump%d" % i, (rng.uniform(-1.6, 1.6), rng.uniform(-0.3, 1.3), P - 0.01), (rng.uniform(0.15, 0.35),
			rng.uniform(0.1, 0.25), 0.03), snow, segs=14, rings=6))
	# Track-side wall face: two staggered courses of stone blocks below the coping lip.
	for c, edges in enumerate(((-2.0, -1.0, 0.0, 1.0, 2.0), (-2.0, -1.5, -0.5, 0.5, 1.5, 2.0))):
		z0 = c * 0.18
		for i in range(len(edges) - 1):
			parts.append(bx("blk%d_%d" % (c, i), edges[i] + 0.012, edges[i + 1] - 0.012, -1.49, -1.42, z0 + 0.01, z0 + 0.17,
				rng.choice((stone_l, stone_b)), bevel=0.02, segments=2))
	clamp_ground(parts)
	for o in parts:
		for v in o.data.vertices:
			v.co.x = max(-2.0, min(2.0, v.co.x))
	L.join("platform_edge", parts)


def platform_ramp():
	"""Platform ramp 3.0 along X (x -1.5..1.5) by 3.0 (y -1.5..1.5) rising from 0 at x = -1.5 to 0.5 at
	x = +1.5, where it butts against the end of a platform_edge (same y extents, coping and safety line on
	the -Y side). For the other end of the platform use scale.x = -1 (keeps the edge on the track side).
	Origin at the centre of the footprint on the ground."""
	stone = L.mat("stone")
	stone_l = L.mat("stone_light")
	snow = L.mat("snow")
	line = L.mat("safety_line", "white")
	P = PLATFORM_H
	k = P / 3.0

	def wedge(name, y0, y1, depth, material):
		# Slab under the slope surface, `depth` thick vertically, clipped at the ground.
		x_ground = -1.5 + depth / k
		pts = [(-1.5, 0.0), (1.5, P), (1.5, P - depth), (min(x_ground, 1.5), 0.0)]
		return L.prism(name, pts, y1 - y0, (y0 + y1) / 2, material, bevel=0.006)

	parts = [L.prism("core", [(-1.5, 0.0), (1.5, 0.0), (1.5, P - 0.03), (-1.5 + 0.03 / k, 0.0)], 2.94, 0.03, stone, bevel=0.0)]
	parts.append(wedge("coping", -1.5, -1.05, 0.14, stone_l))
	parts.append(wedge("line", -1.05, -0.95, 0.04, line))
	parts.append(wedge("paving", -0.95, -0.55, 0.05, stone_l))
	parts.append(wedge("snow", -0.55, 1.5, 0.05, snow))
	for i, x in enumerate((-0.8, 0.3, 1.1)):
		parts.append(ell("edge%d" % i, (x, -0.56, (x + 1.5) * k - 0.015), (0.3, 0.1, 0.03), snow, rot=(0, -math.degrees(math.atan(k)), 0),
			segs=14, rings=6))
	clamp_ground(parts)
	L.join("platform_ramp", parts)


def track_section():
	"""4.0 m of single track along X (x -2..2, ends flush so sections tile): ballast bed 2.6 wide at the
	foot and 0.08 high, eight sleepers 1.6 long, two rails with their centrelines at y = +-0.55 and rail
	tops at 0.22, light snow. Origin on the track centreline at rail-bed ground level."""
	rng = random.Random(3)
	ballast = L.mat("ballast", "#7E838E")
	ballast_l = L.mat("ballast_light", "#999EA8")
	sleeper = L.mat("sleeper", "bark")
	sleeper_b = L.mat("sleeper_b", "wood_dark")
	rail = L.mat("rail", "metal")
	head = L.mat("rail_head", "metal_light")
	chair = L.mat("chair", IRON)
	snow = L.mat("snow")
	parts = [yz_prism("ballast", [(-1.3, 0.0), (1.3, 0.0), (1.0, 0.08), (-1.0, 0.08)], 4.0, 0.0, ballast, bevel=0.0)]
	for i in range(30):
		x, y = rng.uniform(-1.9, 1.9), rng.choice((-1, 1)) * rng.uniform(0.85, 1.15)
		parts.append(ell("stone%d" % i, (x, y, 0.05 if abs(y) < 1.0 else 0.03), (0.05, 0.04, 0.03), ballast_l,
			rot=(0, 0, rng.uniform(0, 180)), segs=8, rings=5))
	for i in range(8):
		x = -1.75 + i * 0.5
		parts.append(bx("sleeper%d" % i, x - 0.12, x + 0.12, -0.8, 0.8, 0.05, 0.14, sleeper if i % 2 else sleeper_b, bevel=0.02))
		for s in (-1, 1):
			parts.append(bx("chair%d_%d" % (i, s), x - 0.09, x + 0.09, s * GAUGE_HALF - 0.1, s * GAUGE_HALF + 0.1, 0.14, 0.18,
				chair, bevel=0.012, segments=2))
	for s in (-1, 1):
		y = s * GAUGE_HALF
		parts.append(bx("foot%d" % s, -2.0, 2.0, y - 0.06, y + 0.06, 0.14, 0.16, rail, bevel=0.006, segments=1))
		parts.append(bx("web%d" % s, -2.0, 2.0, y - 0.018, y + 0.018, 0.15, 0.2, rail, bevel=0.004, segments=1))
		parts.append(bx("head%d" % s, -2.0, 2.0, y - 0.035, y + 0.035, 0.19, RAIL_TOP, head, bevel=0.01, segments=2))
	for i in range(7):
		x = -1.5 + i * 0.5
		parts.append(ell("snowmid%d" % i, (x + rng.uniform(-0.05, 0.05), rng.uniform(-0.15, 0.15), 0.1),
			(rng.uniform(0.12, 0.2), rng.uniform(0.2, 0.32), 0.035), snow, segs=12, rings=6))
	for s in (-1, 1):
		for i in range(3):
			x = -1.3 + i * 1.3 + rng.uniform(-0.15, 0.15)
			parts.append(ell("snowside%d_%d" % (s, i), (x, s * 1.05, 0.04), (rng.uniform(0.35, 0.55), 0.18, 0.05), snow,
				segs=14, rings=6))
		for i in range(8):
			if rng.random() < 0.6:
				x = -1.75 + i * 0.5
				parts.append(ell("snowend%d_%d" % (s, i), (x, s * 0.72, 0.14), (0.1, 0.06, 0.02), snow, segs=10, rings=5))
	clamp_ground(parts)
	L.join("track_section", parts)


# ---------------------------------------------------------------- rolling stock

def tank_engine():
	"""Small tank engine 5.5 long (x -2.75..2.75 over buffers) with the smokebox and funnel at -X, three
	coupled axles (wheels r 0.3 at x -1.2, 0, 1.2) on the track gauge. Footplate 0.84, boiler centre 1.32,
	funnel top about 2.6, cab roof about 2.84, half-width 1.02 at the handrails. Buffers at z 0.55, y +-0.6.
	Coupled with buffers touching: engine centre to carriage centre 5.75, carriage centre to van centre 5.25.
	Origin on the track centreline at rail-bed ground level (drop it on a track_section origin)."""
	pine = L.mat("pine")
	pine_d = L.mat("pine_dark")
	beam = L.mat("buffer_beam", "brick")
	mustard = L.mat("mustard")
	ink = L.mat("smokebox", "ink")
	metal = L.mat("metal")
	metal_l = L.mat("metal_light")
	brass = L.mat("brass")
	snow = L.mat("snow")
	coal = L.mat("coal", "#2E2A33")
	glass = L.mat("cab_glass", "glass")
	lamp_m = L.mat("lamp_noline", "lamp", emission="lamp", emission_strength=2.0)
	FP0, FP1 = 0.74, 0.84
	BZ = FP1 + 0.48
	parts = []
	# Frames, footplate, valance with lining, buffer beams.
	for s in (-1, 1):
		parts.append(bx("frame%d" % s, -2.45, 2.45, s * 0.42 - 0.03, s * 0.42 + 0.03, 0.3, FP0, ink, bevel=0.015))
	parts.append(bx("footplate", -2.45, 2.45, -0.95, 0.95, FP0, FP1, pine_d, bevel=0.02))
	for s in (-1, 1):
		parts.append(bx("valance%d" % s, -2.45, 2.45, s * 0.95 - 0.02, s * 0.95 + 0.02, FP0, FP1, pine, bevel=0.012))
		parts.append(bx("vline%d" % s, -2.4, 2.4, min(s * 0.97, s * 0.978), max(s * 0.97, s * 0.978), FP0 + 0.035, FP0 + 0.055,
			mustard, bevel=0.003, segments=1))
	for sx in (-1, 1):
		a, b = sorted((sx * 2.45, sx * 2.6))
		parts.append(bx("beam%d" % sx, a, b, -0.95, 0.95, 0.38, FP1, beam, bevel=0.025))
		parts += buffers("buf%d_" % sx, sx * 2.6, sx, beam, ink, metal_l)
	# Wheels with crank pins, coupling rods, cylinders and connecting rods.
	r = 0.3
	zc = RAIL_TOP + r
	pin = (0.13, -0.08)
	for i, x in enumerate((-1.2, 0.0, 1.2)):
		for s in (-1, 1):
			parts += wheel("w%d_%d" % (i, s), x, s, r, metal, pine_d, metal_l, spoke=pine, t=0.1, nspokes=10)
			parts.append(ell("cw%d_%d" % (i, s), (x - 0.12, s * 0.615, zc + 0.08), (0.11, 0.012, 0.07), pine_d, segs=12, rings=6))
			parts.append(cy("pin%d_%d" % (i, s), 0.035, s * 0.6, s * 0.74, x + pin[0], zc + pin[1], metal_l, verts=10, bevel=0.006))
	for s in (-1, 1):
		y0, y1 = sorted((s * 0.66, s * 0.7))
		parts.append(bx("crod%d" % s, -1.2 + pin[0] - 0.07, 1.2 + pin[0] + 0.07, y0, y1, zc + pin[1] - 0.035,
			zc + pin[1] + 0.035, metal_l, bevel=0.012))
		parts.append(cx("cyl%d" % s, 0.17, -2.3, -1.65, s * 0.74, 0.58, pine, verts=20, bevel=0.03))
		parts.append(cx("cylcap%d" % s, 0.18, -2.34, -2.28, s * 0.74, 0.58, metal_l, verts=20, bevel=0.01))
		y0, y1 = sorted((s * 0.71, s * 0.8))
		parts.append(bx("slide%d" % s, -1.66, -1.25, y0, y1, 0.66, 0.69, metal, bevel=0.006, segments=1))
		parts.append(bx("xhead%d" % s, -1.5, -1.36, y0, y1, 0.52, 0.66, metal, bevel=0.012))
		parts.append(rod("piston%d" % s, (-1.66, s * 0.74, 0.58), (-1.45, s * 0.74, 0.58), 0.025, metal_l, sides=8))
		parts.append(rod("conrod%d" % s, (-1.43, s * 0.77, 0.59), (pin[0], s * 0.77, zc + pin[1]), 0.03, metal_l, sides=8))
	# Boiler, smokebox, saddle, bands.
	parts.append(cx("boiler", 0.5, -1.5, 0.95, 0, BZ, pine, verts=32, bevel=0.02))
	parts.append(cx("smokebox", 0.53, -2.2, -1.48, 0, BZ, ink, verts=32, bevel=0.03))
	parts.append(cx("smokedoor", 0.45, -2.26, -2.19, 0, BZ, ink, verts=32, bevel=0.03))
	parts.append(L.torus("doorring", 0.46, 0.025, (-2.2, 0, BZ), metal, rot=(0, 90, 0), major_segs=32, minor_segs=6))
	parts.append(rod("dart", (-2.27, -0.12, BZ), (-2.27, 0.12, BZ), 0.025, metal_l))
	parts.append(cx("dartboss", 0.05, -2.32, -2.25, 0, BZ, metal_l, verts=12))
	for s in (-1, 1):
		parts.append(rod("strap%d" % s, (-2.27, 0.3, BZ + s * 0.22), (-2.27, -0.05, BZ + s * 0.22), 0.018, metal, sides=6))
	parts.append(bx("saddle", -2.2, -1.5, -0.38, 0.38, FP1, BZ - 0.25, ink, bevel=0.02))
	for i, x in enumerate((-1.0, -0.2, 0.6)):
		parts.append(L.torus("band%d" % i, 0.505, 0.018, (x, 0, BZ), mustard, rot=(0, 90, 0), major_segs=32, minor_segs=6))
	# Funnel with a brass rim, mustard dome, brass safety valve, whistle.
	fz = BZ + 0.42
	parts.append(lathe("funnel", [(0.22, fz - 0.05), (0.2, fz + 0.06), (0.15, fz + 0.18), (0.14, fz + 0.6), (0.19, fz + 0.75),
		(0.2, fz + 0.82), (0.14, fz + 0.82), (0.12, fz + 0.62), (0, fz + 0.62)], ink, segs=24))
	parts[-1].location = (-1.85, 0, 0)
	parts.append(L.torus("funnelrim", 0.195, 0.025, (-1.85, 0, fz + 0.79), brass, major_segs=24, minor_segs=6))
	dz = BZ + 0.42
	parts.append(lathe("dome", [(0.27, dz - 0.06), (0.26, dz + 0.1), (0.23, dz + 0.22), (0.16, dz + 0.32), (0.07, dz + 0.37),
		(0, dz + 0.38)], mustard, segs=24))
	parts[-1].location = (-0.45, 0, 0)
	parts.append(L.cyl("valvebase", 0.12, 0.12, (0.55, 0, BZ + 0.44), brass, verts=16, bevel=0.02))
	parts.append(L.sphere("valve", 0.08, (0.55, 0, BZ + 0.58), brass, scale=(1, 1, 1.3), segs=14, rings=8))
	parts.append(L.cyl("whistle", 0.035, 0.2, (0.8, 0, BZ + 0.44), brass, verts=12, bevel=0.01))
	parts.append(L.sphere("whistletop", 0.045, (0.8, 0, BZ + 0.66), brass, scale=(1, 1, 1.3), segs=12, rings=8))
	# Side tanks with lining and filler caps.
	for s in (-1, 1):
		y0, y1 = sorted((s * 0.45, s * 0.95))
		parts.append(bx("tank%d" % s, -1.35, 0.95, y0, y1, FP1, 1.78, pine, bevel=0.06))
		parts += lining("tline%d" % s, -1.25, 0.85, FP1 + 0.1, 1.68, s * 0.95, mustard, w=0.03, depth=0.008)
		parts.append(L.cyl("filler%d" % s, 0.09, 0.06, (-1.05, s * 0.7, 1.78), brass, verts=14, bevel=0.015))
		parts.append(ell("tanksnow%d" % s, (-0.2, s * 0.7, 1.78), (0.85, 0.2, 0.05), snow, segs=16, rings=8))
		parts.append(ell("sand%d" % s, (-1.55, s * 0.7, FP1), (0.12, 0.12, 0.12), pine, segs=12, rings=8))
	# Cab: spectacle plate, sides with openings, rear plate, bunker with coal, arched roof with snow.
	cab0, cab1, bunk1 = 0.95, 2.0, 2.45
	roof_z = 2.55
	parts.append(bx("cabfront", cab0, cab0 + 0.08, -0.95, 0.95, FP1, roof_z, pine, bevel=0.03))
	for s in (-1, 1):
		parts.append(cx("spec%d" % s, 0.16, cab0 - 0.02, cab0 + 0.01, s * 0.48, 2.08, glass, verts=24, bevel=0.005))
		parts.append(L.torus("specring%d" % s, 0.165, 0.025, (cab0 - 0.01, s * 0.48, 2.08), brass, rot=(0, 90, 0), major_segs=24,
			minor_segs=6))
		y0, y1 = sorted((s * 0.88, s * 0.95))
		parts.append(bx("cabside%d" % s, cab0, cab1, y0, y1, FP1, 1.72, pine, bevel=0.03))
		parts.append(bx("cabpillar%d" % s, cab1 - 0.14, cab1, y0, y1, FP1, roof_z, pine, bevel=0.03))
		parts.append(bx("cabpillarf%d" % s, cab0, cab0 + 0.14, y0, y1, 1.6, roof_z, pine, bevel=0.03))
		parts += lining("cline%d" % s, cab0 + 0.1, cab1 - 0.1, FP1 + 0.1, 1.62, s * 0.95, mustard, w=0.03, depth=0.008)
		parts.append(rod("handrail%d" % s, (cab1 - 0.05, s * 1.0, 1.1), (cab1 - 0.05, s * 1.0, 2.2), 0.018, brass, sides=6))
		parts.append(bx("step%d" % s, cab1 - 0.42, cab1 - 0.12, y0 - 0.02, y1, 0.42, 0.46, ink, bevel=0.01))
		parts.append(bx("stephang%d" % s, cab1 - 0.39, cab1 - 0.35, y0, y1, 0.42, FP0, ink, bevel=0.008, segments=1))
		parts.append(bx("stephang2%d" % s, cab1 - 0.19, cab1 - 0.15, y0, y1, 0.42, FP0, ink, bevel=0.008, segments=1))
		parts.append(ell("plate%d" % s, (2.22, s * 0.925, 1.42), (0.13, 0.012, 0.08), brass, segs=16, rings=8))
	parts.append(bx("cabrear", cab1 - 0.06, cab1 + 0.02, -0.95, 0.95, FP1, roof_z, pine, bevel=0.03))
	for s in (-1, 1):
		parts.append(cx("rspec%d" % s, 0.12, cab1 + 0.01, cab1 + 0.04, s * 0.5, 2.2, glass, verts=20, bevel=0.005))
	parts.append(bx("backhead", cab0 + 0.08, cab0 + 0.14, -0.4, 0.4, 1.0, 1.75, ink, bevel=0.03))
	for s in (-1, 1):
		parts.append(cx("gauge%d" % s, 0.06, cab0 + 0.13, cab0 + 0.17, s * 0.18, 1.85, brass, verts=14))
	parts.append(bx("bunker", cab1, bunk1, -0.92, 0.92, FP1, 2.0, pine, bevel=0.05))
	for s in (-1, 1):
		parts += lining("bline%d" % s, cab1 + 0.06, bunk1 - 0.08, FP1 + 0.1, 1.9, s * 0.92, mustard, w=0.03, depth=0.008)
	parts += lining("bline_r", -0.82, 0.82, FP1 + 0.1, 1.9, 0, mustard, w=0.03, depth=0.008)
	xform(parts[-4:], Matrix.Translation((bunk1, 0, 0)) @ Matrix.Rotation(math.radians(90), 4, "Z"))
	rng = random.Random(9)
	for i in range(16):
		parts.append(ell("coal%d" % i, (rng.uniform(cab1 + 0.1, bunk1 - 0.1), rng.uniform(-0.75, 0.75), 2.02 + rng.uniform(0, 0.08)),
			(rng.uniform(0.08, 0.14), rng.uniform(0.08, 0.14), rng.uniform(0.05, 0.08)), coal, rot=(0, 0, rng.uniform(0, 180)),
			segs=6, rings=4))
	parts.append(arc_roof("cabroof", cab0 - 0.1, cab1 + 0.12, 1.0, roof_z, 0.14, 0.07, pine_d, bevel=0.025))
	parts.append(arc_snow("cabroofsnow", cab0 - 0.06, cab1 + 0.08, 1.0, roof_z + 0.07, 0.14, 0.9, 0.08, snow))
	# Lamp on the front buffer beam.
	parts.append(bx("lampbody", -2.6, -2.45, -0.12, 0.12, FP1, FP1 + 0.24, L.mat("lamp_case", "white"), bevel=0.03))
	parts.append(cx("lampglass", 0.07, -2.63, -2.59, 0, FP1 + 0.12, lamp_m, verts=16, bevel=0.005))
	parts.append(rod("lamphandle", (-2.52, -0.06, FP1 + 0.24), (-2.52, 0.06, FP1 + 0.24), 0.012, ink, sides=6))
	clamp_ground(parts, 0.0)
	L.join("tank_engine", parts)


def carriage():
	"""One passenger coach, 6.0 long over buffers (x -3..3), body x -2.7..2.7, half-width 0.95 (footboards
	to 1.0). Plum lower panels, cream upper panels with windows, three doors per side, curved snowy roof to
	about 2.95. Wheels r 0.2 at x -1.9 and 1.9. Buffers at z 0.55, y +-0.6. Origin on the track
	centreline at rail-bed ground level."""
	plum = L.mat("plum")
	plum_l = L.mat("plum_light", "#8E5C8E")
	cream = L.mat("cream")
	mustard = L.mat("mustard")
	ink = L.mat("underframe", "ink")
	metal = L.mat("metal")
	metal_l = L.mat("metal_light")
	brass = L.mat("brass")
	beam = L.mat("buffer_beam", "brick")
	glass = L.mat("window", "water")
	shine = L.mat("window_shine_noline", "glass")
	roof = L.mat("roof", "metal")
	snow = L.mat("snow")
	B0, B1, HW = 0.78, 2.45, 0.95
	parts = []
	parts.append(bx("body", -2.7, 2.7, -0.92, 0.92, B0, B1, plum, bevel=0.06))
	for s in (-1, 1):
		y0, y1 = sorted((s * 0.86, s * 0.96))
		parts.append(bx("sole%d" % s, -2.7, 2.7, y0, y1, 0.6, B0 + 0.02, ink, bevel=0.015))
		parts.append(bx("footboard%d" % s, -2.45, 2.45, *sorted((s * 0.9, s * HW + s * 0.05)), 0.5, 0.55, ink, bevel=0.012))
		yo, yp = s * HW, s * (HW + 0.012)
		yy0, yy1 = sorted((s * 0.9, yp))
		parts.append(bx("upper%d" % s, -2.62, 2.62, yy0, yy1, 1.5, 2.32, cream, bevel=0.02))
		parts.append(bx("waist%d" % s, -2.68, 2.68, *sorted((s * 0.9, s * (HW + 0.02))), 1.44, 1.5, mustard, bevel=0.012))
		parts.append(bx("cant%d" % s, -2.68, 2.68, *sorted((s * 0.9, s * (HW + 0.02))), 2.32, 2.37, mustard, bevel=0.012))
		g0, g1 = sorted((s * 0.9, s * (HW + 0.02)))
		for i, xc in enumerate((-1.12, 1.12)):
			parts.append(bx("win%d_%d" % (s, i), xc - 0.6, xc + 0.6, g0, g1, 1.63, 2.2, glass, bevel=0.03))
			parts.append(bx("winbar%d_%d" % (s, i), xc - 0.02, xc + 0.02, *sorted((s * 0.9, s * (HW + 0.03))), 1.63, 2.2, cream,
				bevel=0.006, segments=1))
			for k, dx in enumerate((-0.45, 0.15)):
				pts = [(xc + dx, 1.68), (xc + dx + 0.1, 1.68), (xc + dx + 0.28, 2.15), (xc + dx + 0.18, 2.15)]
				parts.append(L.prism("shine%d_%d_%d" % (s, i, k), pts, 0.01, s * (HW + 0.025), shine, bevel=0.0))
			parts += lining("panel%d_%d" % (s, i), xc - 0.6, xc + 0.6, B0 + 0.12, 1.34, s * (HW - 0.03), plum_l, w=0.035, depth=0.04)
		for i, xc in enumerate((-2.25, 0.0, 2.25)):
			parts.append(bx("dwin%d_%d" % (s, i), xc - 0.18, xc + 0.18, g0, g1, 1.65, 2.15, glass, bevel=0.03))
			for e in (-1, 1):
				parts.append(bx("dline%d_%d_%d" % (s, i, e), xc + e * 0.3 - 0.012, xc + e * 0.3 + 0.012,
					*sorted((s * 0.9, s * (HW + 0.03))), B0 + 0.04, 2.3, ink, bevel=0.004, segments=1))
			parts.append(L.sphere("handle%d_%d" % (s, i), 0.03, (xc + 0.2, s * (HW + 0.04), 1.4), brass, segs=10, rings=6))
			parts.append(rod("grab%d_%d" % (s, i), (xc - 0.36, s * (HW + 0.05), 1.0), (xc - 0.36, s * (HW + 0.05), 1.9), 0.014,
				brass, sides=6))
			parts += lining("dpanel%d_%d" % (s, i), xc - 0.2, xc + 0.2, B0 + 0.12, 1.34, s * (HW - 0.03), plum_l, w=0.03, depth=0.04)
	for sx in (-1, 1):
		a, b = sorted((sx * 2.7, sx * 2.82))
		parts.append(bx("beam%d" % sx, a, b, -0.92, 0.92, 0.4, B0 + 0.02, beam, bevel=0.02))
		parts += buffers("buf%d_" % sx, sx * 2.82, sx, beam, ink, metal_l)
		parts.append(cx("endwin%d" % sx, 0.2, *sorted((sx * 2.69, sx * 2.72)), 0, 1.95, glass, verts=20, bevel=0.01))
		parts.append(L.torus("endring%d" % sx, 0.21, 0.02, (sx * 2.715, 0, 1.95), brass, rot=(0, 90, 0), major_segs=20,
			minor_segs=5))
	for i, x in enumerate((-1.9, 1.9)):
		for s in (-1, 1):
			parts += wheel("w%d_%d" % (i, s), x, s, 0.2, metal, ink, metal_l, t=0.09)
			y0, y1 = sorted((s * 0.64, s * 0.8))
			parts.append(bx("axlebox%d_%d" % (i, s), x - 0.12, x + 0.12, y0, y1, 0.3, 0.52, metal, bevel=0.03))
			parts.append(ell("spring%d_%d" % (i, s), (x, s * 0.78, 0.58), (0.5, 0.04, 0.05), ink, segs=14, rings=6))
	parts.append(arc_roof("roof", -2.76, 2.76, 1.0, B1, 0.3, 0.07, roof, bevel=0.03))
	parts.append(arc_snow("roofsnow", -2.68, 2.68, 1.0, B1 + 0.07, 0.3, 0.88, 0.1, snow, bevel=0.04))
	rng = random.Random(13)
	for i in range(4):
		parts.append(ell("rsnow%d" % i, (-2.0 + i * 1.3 + rng.uniform(-0.2, 0.2), rng.uniform(-0.2, 0.2), B1 + 0.45),
			(rng.uniform(0.4, 0.6), 0.4, 0.05), snow, segs=14, rings=8))
	for i, x in enumerate((-1.5, 0.0, 1.5)):
		parts.append(L.cyl("vent%d" % i, 0.07, 0.2, (x, 0, B1 + 0.3), metal, verts=12, bevel=0.015))
		parts.append(L.sphere("venttop%d" % i, 0.09, (x, 0, B1 + 0.51), metal, scale=(1, 1, 0.5), segs=12, rings=6))
	clamp_ground(parts)
	L.join("carriage", parts)


VAN_X0, VAN_X1 = -2.0, 2.0
VAN_FLOOR = 0.5
VAN_DOOR_X0, VAN_DOOR_X1, VAN_DOOR_H = -0.9, 0.9, 1.7
VAN_HALF = 0.95


def luggage_van():
	"""Luggage van 4.5 long over buffers (x -2.25..2.25), body x -2..2, half-width 0.95 (slid-open door
	leaves stand out to 0.99). Floor top exactly 0.5 above rail-bed ground, flat and clear from wall to
	wall: inside x -1.92..1.92, y -0.87..0.95. A doorway in the platform side (+Y, Godot -Z) x -0.9..0.9,
	z 0.5..2.2 (1.8 wide, 1.7 clear above the floor); the floor runs right to the outer face at y = 0.95.
	Walls 0.08 thick, plum outside and light wood inside, cream ceiling at 2.44, roof to about 2.85 with snow.
	Wheels r 0.14 at x -1.3 and 1.3. Buffers at z 0.55, y +-0.6. Origin on the track centreline at
	rail-bed ground level."""
	plum = ("plum", "plum_b")
	L.mat("plum")
	L.mat("plum_b", "#6C4170")
	plum_m = L.mat("plum")
	inner = L.mat("van_inner", "wood_light")
	floor_a = L.mat("wood")
	floor_b = L.mat("wood_light")
	backing = L.mat("wood_dark")
	cream = L.mat("cream")
	mustard = L.mat("mustard")
	ink = L.mat("underframe", "ink")
	metal = L.mat("metal")
	metal_l = L.mat("metal_light")
	brass = L.mat("brass")
	beam = L.mat("buffer_beam", "brick")
	roof = L.mat("roof", "metal")
	snow = L.mat("snow")
	lamp_m = L.mat("lamp_noline", "lamp", emission="lamp", emission_strength=1.5)
	F, HW, W0, W1 = VAN_FLOOR, VAN_HALF, VAN_X0, VAN_X1
	TOP = 2.5
	rng = random.Random(17)
	parts = []
	# Floor: boards along X with their tops exactly at F, on a dark backing slab.
	parts.append(bx("floorbase", W0, W1, -HW, HW, F - 0.1, F - 0.01, backing, bevel=0.0))
	n = 10
	bw = 2 * HW / n
	for i in range(n):
		y0 = -HW + i * bw
		parts.append(bx("board%d" % i, W0, W1, y0 + 0.004, y0 + bw - 0.004, F - 0.06, F, floor_a if i % 2 else floor_b,
			bevel=0.008, segments=1))
	# Underframe.
	for s in (-1, 1):
		y0, y1 = sorted((s * 0.86, s * HW))
		parts.append(bx("sole%d" % s, W0, W1, y0, y1, F - 0.13, F - 0.04, ink, bevel=0.012))
	for sx in (-1, 1):
		a, b = sorted((sx * W1, sx * (W1 + 0.1)))
		parts.append(bx("beam%d" % sx, a, b, -0.92, 0.92, 0.38, 0.72, beam, bevel=0.02))
		parts += buffers("buf%d_" % sx, sx * (W1 + 0.1), sx, beam, ink, metal_l)
	for i, x in enumerate((-1.3, 1.3)):
		for s in (-1, 1):
			parts += wheel("w%d_%d" % (i, s), x, s, 0.12, metal, ink, metal_l, t=0.08)
			y0, y1 = sorted((s * 0.62, s * 0.76))
			parts.append(bx("axlebox%d_%d" % (i, s), x - 0.09, x + 0.09, y0, y1, 0.27, 0.43, metal, bevel=0.025))
			parts.append(ell("spring%d_%d" % (i, s), (x, s * 0.8, F - 0.13), (0.38, 0.035, 0.04), ink, segs=14, rings=6))
	# Walls: outer plum planks, inner light boards. Far side (-Y) is solid.
	ot, it = 0.045, 0.035
	yo, yi = -HW + ot / 2, -HW + ot + it / 2
	parts += H.planks("far", W0, W1, yo, F, TOP, axis="x", thick=ot, width=0.22, colours=plum)
	parts.append(bx("far_in", W0 + 0.08, W1 - 0.08, -HW + ot, -HW + ot + it, F, TOP, inner, bevel=0.0))
	# Platform side (+Y): wall either side of the doorway and a header above it.
	yo2 = HW - ot / 2
	for name, a, b, z0, z1 in (("near_a", W0, VAN_DOOR_X0, F, TOP), ("near_b", VAN_DOOR_X1, W1, F, TOP),
			("near_head", VAN_DOOR_X0, VAN_DOOR_X1, F + VAN_DOOR_H, TOP)):
		parts += H.planks(name, a, b, yo2, z0, z1, axis="x", thick=ot, width=0.22, colours=plum)
		parts.append(bx(name + "_in", max(a, W0 + 0.08), min(b, W1 - 0.08), HW - ot - it, HW - ot, z0, z1, inner, bevel=0.0))
	# Ends.
	for sx in (-1, 1):
		parts += H.planks("end%d" % sx, -HW, HW, sx * (W1 - ot / 2), F, TOP, axis="y", thick=ot, width=0.22, colours=plum)
		a, b = sorted((sx * (W1 - ot), sx * (W1 - ot - it)))
		parts.append(bx("end_in%d" % sx, a, b, -HW + ot, HW - ot, F, TOP, inner, bevel=0.0))
	# Corner posts and door frame in mustard.
	for sx in (-1, 1):
		for sy in (-1, 1):
			parts.append(bx("corner%d%d" % (sx, sy), *sorted((sx * W1, sx * (W1 - 0.1))), *sorted((sy * HW, sy * (HW - 0.1))),
				F, TOP, plum_m, bevel=0.02))
	for name, a, b, z0, z1 in (("jamb0", VAN_DOOR_X0 - 0.08, VAN_DOOR_X0, F, F + VAN_DOOR_H + 0.08),
			("jamb1", VAN_DOOR_X1, VAN_DOOR_X1 + 0.08, F, F + VAN_DOOR_H + 0.08),
			("lintel", VAN_DOOR_X0 - 0.08, VAN_DOOR_X1 + 0.08, F + VAN_DOOR_H, F + VAN_DOOR_H + 0.08)):
		parts.append(bx(name, a, b, HW - 0.1, HW + 0.02, z0, z1, mustard, bevel=0.015))
	# Two sliding door leaves pushed aside on a top rail, outside the wall.
	parts.append(bx("door_rail", W0 + 0.05, W1 - 0.05, HW + 0.02, HW + 0.045, F + VAN_DOOR_H + 0.1, F + VAN_DOOR_H + 0.15,
		metal, bevel=0.008, segments=1))
	for i, (a, b) in enumerate(((W0 + 0.1, VAN_DOOR_X0 - 0.1), (VAN_DOOR_X1 + 0.1, W1 - 0.1))):
		parts.append(bx("leaf%d" % i, a, b, HW + 0.025, HW + 0.04, F + 0.02, F + VAN_DOOR_H + 0.12, plum_m, bevel=0.01))
		parts += lining("leafline%d" % i, a + 0.05, b - 0.05, F + 0.07, F + VAN_DOOR_H + 0.07, HW + 0.04, cream, w=0.04,
			depth=0.006)
		parts.append(rod("leafbrace%d" % i, (a + 0.1, HW + 0.045, F + 0.15), (b - 0.1, HW + 0.045, F + VAN_DOOR_H - 0.05), 0.012,
			cream, sides=6))
		parts.append(cy("hanger%d" % i, 0.035, HW + 0.03, HW + 0.05, (a + b) / 2, F + VAN_DOOR_H + 0.13, metal, verts=12))
	# Lettering blocks and a lamp on the far side, ventilator louvres on the ends.
	parts += letters("lettering", -1.3, 1.3, 1.6, 0.22, -HW - 0.002, cream, rng, max_words=2, gap=0.05, word_gap=0.22)
	parts.append(bx("lamp_bracket", 1.6, 1.75, -HW - 0.05, -HW, 1.9, 1.95, ink, bevel=0.01))
	parts.append(L.cyl("lamp", 0.07, 0.15, (1.68, -HW - 0.1, 1.95), L.mat("lamp_red_noline", "brick", emission="brick",
		emission_strength=1.0), verts=12, bevel=0.01))
	# Interior: cream ceiling, tie rings on the walls, a hanging lamp, clear floor.
	parts.append(bx("ceiling", W0 + 0.08, W1 - 0.08, -HW + 0.08, HW - 0.08, TOP - 0.06, TOP, cream, bevel=0.0))
	for i, x in enumerate((-1.4, -0.3, 1.4)):
		parts.append(L.torus("ring%d" % i, 0.05, 0.01, (x, -HW + 0.09, 1.2), brass, rot=(90, 0, 0), major_segs=14, minor_segs=5))
	parts.append(rod("vlampflex", (-1.0, 0, TOP - 0.06), (-1.0, 0, TOP - 0.2), 0.01, ink, sides=6))
	parts.append(L.sphere("vlamp", 0.07, (-1.0, 0, TOP - 0.25), lamp_m, segs=12, rings=8))
	parts.append(arc_roof("roof", W0 - 0.08, W1 + 0.08, 1.0, TOP, 0.28, 0.07, roof, bevel=0.03))
	parts.append(arc_snow("roofsnow", W0, W1, 1.0, TOP + 0.07, 0.28, 0.88, 0.1, snow, bevel=0.04))
	for i in range(3):
		parts.append(ell("rsnow%d" % i, (-1.3 + i * 1.3 + rng.uniform(-0.2, 0.2), rng.uniform(-0.2, 0.2), TOP + 0.43),
			(0.5, 0.38, 0.05), snow, segs=14, rings=8))
	clamp_ground(parts)
	L.join("luggage_van", parts)


def buffer_stop():
	"""Buffer stop for the end of the line: a brick-red beam on raking iron stays, sitting on the
	track_section rails. Buffer heads face -X at x = -0.62 (z 0.55, y +-0.6); the stays run back to
	x = +1.35. Red lamp on top, snow on the beam. Origin on the track centreline at rail-bed ground level."""
	beam = L.mat("buffer_beam", "brick")
	cream = L.mat("cream")
	ink = L.mat("ink")
	metal = L.mat("metal")
	metal_l = L.mat("metal_light")
	snow = L.mat("snow")
	red = L.mat("lamp_red_noline", "brick", emission="brick", emission_strength=1.2)
	parts = [bx("beam", -0.45, -0.2, -0.76, 0.76, 0.35, 0.78, beam, bevel=0.03)]
	for s in (-1, 1):
		y0, y1 = sorted((s * 0.75, s * 0.95))
		parts.append(bx("cap%d" % s, -0.46, -0.19, y0, y1, 0.35, 0.78, cream, bevel=0.03))
	parts += buffers("buf", -0.45, -1, beam, ink, metal_l)[:6]
	for s in (-1, 1):
		y = s * GAUGE_HALF
		parts.append(bx("upright%d" % s, -0.25, -0.15, y - 0.05, y + 0.05, RAIL_TOP, 0.78, metal, bevel=0.015))
		parts.append(rod("stay%d" % s, (-0.2, y, 0.72), (1.3, y, RAIL_TOP + 0.03), 0.045, metal, sides=8))
		parts.append(rod("tie%d" % s, (0.5, y, 0.48), (0.5, y, RAIL_TOP), 0.035, metal, sides=8))
		parts.append(bx("shoe%d" % s, 1.2, 1.4, y - 0.07, y + 0.07, RAIL_TOP - 0.01, RAIL_TOP + 0.05, ink, bevel=0.012))
		parts.append(bx("shoef%d" % s, -0.3, -0.1, y - 0.07, y + 0.07, RAIL_TOP - 0.01, RAIL_TOP + 0.05, ink, bevel=0.012))
	parts.append(rod("crossbar", (0.5, -0.6, 0.48), (0.5, 0.6, 0.48), 0.03, metal, sides=8))
	parts.append(bx("lampbase", -0.4, -0.25, -0.08, 0.08, 0.78, 0.82, ink, bevel=0.01))
	parts.append(L.cyl("lampbody", 0.1, 0.2, (-0.32, 0, 0.82), ink, verts=14, bevel=0.02))
	parts.append(L.cyl("lamptop", 0.12, 0.06, (-0.32, 0, 1.02), ink, r2=0.04, verts=14, bevel=0.01))
	parts.append(cx("lampglass", 0.065, -0.45, -0.41, 0, 0.92, red, verts=16, bevel=0.005))
	parts += snow_lumps("snow", [(-0.33, -0.45, 0.78, 0.13, 0.28, 0.04), (-0.33, 0.5, 0.78, 0.13, 0.3, 0.045)], snow)
	L.join("buffer_stop", parts)


def tunnel_mouth():
	"""Stone tunnel portal in a wall 8.0 wide (x -4..4), 4.0 high to the top of the coping (snow above to
	about 4.15), 0.7 thick (y -0.35..0.35) with pilasters to y -0.55. Opening 4.5 wide (x -2.25..2.25),
	straight jambs to 2.9, segmental arch crown at 3.45. Behind the face a dark lined tunnel recess runs
	back to y = +3.0 (Godot z -3.0) and ends in a dark back wall. Front faces -Y (Godot +Z): in a west
	wall facing east, rotate it +90 degrees about Godot Y. Origin at the centre of the opening on the ground."""
	rng = random.Random(29)
	stone = L.mat("stone")
	stone_l = L.mat("stone_light")
	stone_b = L.mat("stone_b", "#9CA4B0")
	dark = L.mat("tunnel_lining", "#3A3844")
	black = L.mat("tunnel_dark", "#1C1A22")
	snow = L.mat("snow")
	ice = L.mat("ice")
	W, HH, half, jamb, rise = 4.0, 4.0, 2.25, 2.9, 0.55
	R = (half ** 2 + rise ** 2) / (2 * rise)
	cz = jamb + rise - R
	phi0 = math.degrees(math.asin(half / R))

	def opening(off, n=18):
		pts = [(-half - off, 0), (-half - off, jamb)]
		for i in range(1, n):
			phi = math.radians(90 + phi0 - 2 * phi0 * i / n)
			pts.append(((R + off) * math.cos(phi), cz + (R + off) * math.sin(phi)))
		pts += [(half + off, jamb), (half + off, 0)]
		return pts

	inner = opening(0.0)
	wall = [(-W, 0)] + inner + [(W, 0), (W, HH - 0.12), (-W, HH - 0.12)]
	parts = [L.prism("core", wall, 0.7, 0.0, stone, bevel=0.015)]
	lining_pts = opening(0.35) + list(reversed(inner))
	parts.append(L.prism("lining", lining_pts, 3.2, 1.45, dark, bevel=0.0))
	parts.append(bx("back", -half - 0.4, half + 0.4, 3.0, 3.1, 0, cz + R + 0.4, black, bevel=0.0))
	parts.append(bx("floor", -half, half, -0.1, 3.0, 0, 0.004, black, bevel=0.0))

	def skip_arch(cx_, z, w, h):
		return abs(cx_) - w / 2 < half + 0.5 and z + h > jamb - 0.05

	for side in (-1, 1):
		x0, x1 = (half, 2.6) if side > 0 else (-2.6, -half)
		parts += [o for o in M._courses("jamb%d" % side, x0, x1, 0.0, jamb, 7, rng, y_out=0.35, thick=0.08) if o.location.y < 0]
		x0, x1 = (3.1, W) if side > 0 else (-W, -3.1)
		parts += [o for o in M._courses("wing%d" % side, x0, x1, 0.0, HH - 0.12, 9, rng, y_out=0.35, thick=0.08)
			if o.location.y < 0]
		# Pilasters framing the portal.
		px0, px1 = sorted((side * 2.6, side * 3.1))
		parts.append(bx("pilaster%d" % side, px0, px1, -0.55, 0.3, 0, HH - 0.12, stone_l, bevel=0.03))
		for k in range(4):
			parts.append(bx("pilband%d_%d" % (side, k), px0 - 0.02, px1 + 0.02, -0.57, 0.3, 0.9 * k + 0.4, 0.9 * k + 0.47, stone_b,
				bevel=0.015, segments=2))
		parts.append(bx("impost%d" % side, *sorted((side * (half - 0.05), side * 2.62)), -0.45, 0.35, jamb - 0.12, jamb,
			stone_l, bevel=0.02))
		parts += snow_lumps("impsnow%d" % side, [(side * 2.43, -0.38, jamb, 0.18, 0.08, 0.035)], snow)
	# Voussoirs with a proud keystone.
	n = 9
	for i in range(n):
		phi = 90 + phi0 - 2 * phi0 * (i + 0.5) / n
		rad = math.radians(phi)
		key = i == n // 2
		radial = 0.55 if key else 0.45
		width = R * math.radians(2 * phi0 / n) - 0.03
		loc = (R * math.cos(rad), -0.0, cz + R * math.sin(rad))
		parts.append(L.box("vou%d" % i, (width + (0.08 if key else 0), 0.8 if key else 0.74, radial), loc,
			stone_l if i % 2 == 0 else stone_b, bevel=0.025, segments=2, rot=(0, 90 - phi, 0)))
	# Coping and snow.
	parts.append(bx("coping", -W - 0.05, W + 0.05, -0.45, 0.45, HH - 0.12, HH, stone_l, bevel=0.035))
	parts.append(bx("copesnow", -W, W, -0.4, 0.4, HH, HH + 0.08, snow, bevel=0.04))
	for i, (x, s) in enumerate(((-3.2, 0.5), (-1.2, 0.7), (0.9, 0.55), (2.9, 0.6))):
		parts.append(ell("lump%d" % i, (x, 0, HH + 0.08), (s, 0.4, 0.06), snow, segs=16, rings=8))
	for i, x in enumerate((-0.18, -0.05, 0.1, 0.22)):
		ln = 0.18 + 0.1 * (i % 2)
		ic = L.cyl("icicle%d" % i, 0.03, ln, (0, 0, 0), ice, r2=0.004, verts=6, bevel=0.0, rot=(180, 0, 0))
		ic.location = (x, -0.38, jamb + rise - 0.005)
		parts.append(ic)
	# Banked snow at the foot of the wings.
	parts += snow_lumps("bank", [(-3.4, -0.45, 0.0, 0.7, 0.3, 0.25), (3.5, -0.45, 0.0, 0.6, 0.3, 0.22)], snow)
	clamp_ground(parts)
	L.join("tunnel_mouth", parts)


def coal_bunker():
	"""Coal bunker of stacked old sleepers: back wall along X (x -1.05..1.05, y 0.5..0.75) and two side walls
	(y -0.6..0.75), 0.84 high, open at the front (-Y). A heap of coal about 0.7 high spills out of the
	front to about y -0.95, with a shovel stuck in it. Origin at the centre on the ground."""
	rng = random.Random(37)
	sl = (L.mat("sleeper", "bark"), L.mat("sleeper_b", "wood_dark"))
	coal = L.mat("coal", "#2E2A33")
	coal_l = L.mat("coal_light", "#4A4552")
	metal = L.mat("metal")
	snow = L.mat("snow")
	parts = []
	h = 0.21
	for k in range(4):
		parts.append(bx("back%d" % k, -1.05, 1.05, 0.5, 0.75, k * h + 0.003, (k + 1) * h - 0.003, sl[k % 2], bevel=0.025))
		for s in (-1, 1):
			y0 = -0.6 + k * 0.12
			x0, x1 = sorted((s * 0.8, s * 1.05))
			parts.append(bx("side%d_%d" % (s, k), x0, x1, y0, 0.5, k * h + 0.003, (k + 1) * h - 0.003, sl[(k + 1) % 2], bevel=0.025))
	for s in (-1, 1):
		parts.append(rod("rail%d" % s, (s * 1.1, 0.8, 0.0), (s * 1.1, 0.8, 0.95), 0.04, metal, sides=8))
		parts.append(rod("railf%d" % s, (s * 1.1, -0.55, 0.0), (s * 1.1, -0.55, 0.45), 0.04, metal, sides=8))
	domes = (((0.0, 0.1), (0.8, 0.5, 0.66)), ((0.1, -0.4), (0.55, 0.4, 0.26)))
	for i, ((x, y), sc) in enumerate(domes):
		parts.append(M.cut_sphere("heap%d" % i, 1.0, (x, y, 0), coal, scale=sc, z_cut=0.0, keep_above=True, segs=20, rings=10))
	k = 0
	for (cxx, cyy), (sx, sy, sz) in domes:
		for i in range(90 if sz > 0.5 else 30):
			th = rng.uniform(0, TAU)
			ph = math.radians(rng.uniform(8, 80))
			x = cxx + sx * math.cos(ph) * math.cos(th)
			y = cyy + sy * math.cos(ph) * math.sin(th)
			if y > 0.5 or abs(x) > 0.8:
				continue
			r = rng.uniform(0.06, 0.1)
			parts.append(ell("lump%d" % k, (x, y, sz * math.sin(ph)), (r, r * 0.9, r * 0.75), coal_l if k % 3 == 0 else coal,
				rot=(rng.uniform(0, 40), rng.uniform(0, 40), rng.uniform(0, 180)), segs=6, rings=4))
			k += 1
	for i in range(7):
		r = rng.uniform(0.05, 0.08)
		parts.append(ell("spill%d" % i, (rng.uniform(-0.6, 0.7), rng.uniform(-0.95, -0.75), 0.03), (r, r, r * 0.6), coal,
			rot=(0, 0, rng.uniform(0, 180)), segs=6, rings=4))
	# Shovel stuck in the heap, handle towards the front right.
	base, top = Vector((0.32, -0.3, 0.26)), Vector((0.62, -0.66, 1.05))
	d = (top - base).normalized()
	shaft = rod("shaft", tuple(base + d * 0.26), tuple(top), 0.022, L.mat("wood"), sides=8)
	blade = bx("blade", -0.12, 0.12, -0.012, 0.012, 0.0, 0.28, metal, bevel=0.01)
	xform([blade], Matrix.Translation(base) @ d.to_track_quat("Z", "Y").to_matrix().to_4x4())
	side = d.cross(Vector((0, 0, 1))).normalized() * 0.08
	grip = rod("grip", tuple(top - side), tuple(top + side), 0.026, L.mat("wood_dark"), sides=8)
	parts += [shaft, blade, grip]
	parts += snow_lumps("snow", [(0, 0.62, 4 * h, 0.9, 0.14, 0.04), (-0.92, 0.0, 4 * h - 0.25, 0.12, 0.35, 0.03),
		(0.92, 0.1, 4 * h - 0.2, 0.12, 0.35, 0.03), (0.1, 0.1, 0.72, 0.25, 0.2, 0.04)], snow)
	clamp_ground(parts)
	L.join("coal_bunker", parts)


# ---------------------------------------------------------------- signal, lever frame

SIGNAL_PIVOT = (0.0, -0.13, 3.9)


def signal_post():
	"""Semaphore signal post 4.5 tall (finial to about 4.6): stone footing, white tapering post, ladder on
	the back (+Y), lamp on a bracket at x -0.28 behind the arm's spectacle, finial cap. The arm pivot is at
	Blender (0, -0.13, 3.9) = Godot (0, 3.9, 0.13): place signal_arm there. Origin at the foot of the post."""
	white = L.mat("post", "white")
	stone_l = L.mat("stone_light")
	ink = L.mat("ink")
	metal = L.mat("metal")
	teal = L.mat("trim", DARK_TEAL)
	red = L.mat("finial", "brick")
	snow = L.mat("snow")
	lamp_m = L.mat("lamp_noline", "lamp", emission="lamp", emission_strength=2.0)
	px, py, pz = SIGNAL_PIVOT
	parts = [bx("footing", -0.3, 0.3, -0.3, 0.3, 0, 0.3, stone_l, bevel=0.04)]
	post = L.cyl("post", 0.15, 4.2, (0, 0, 0.3), white, r2=0.1, verts=4, bevel=0.015)
	post.rotation_euler = (0, 0, math.radians(45))
	parts.append(post)
	parts.append(bx("cap", -0.1, 0.1, -0.1, 0.1, 4.5, 4.55, teal, bevel=0.015))
	parts.append(lathe("finial", [(0.09, 4.55), (0.06, 4.62), (0.02, 4.7), (0.0, 4.73)], red, segs=4))
	parts[-1].rotation_euler = (0, 0, math.radians(45))
	parts.append(L.sphere("finball", 0.04, (0, 0, 4.72), red, segs=10, rings=6))
	# Spindle bearing for the arm.
	parts.append(cy("bearing", 0.06, -0.06, py + 0.03, px, pz, metal, verts=14, bevel=0.01))
	# Lamp on a bracket behind the spectacle, facing -Y.
	parts.append(bx("lampbracket", -0.32, -0.05, -0.03, 0.03, pz - 0.06, pz - 0.02, ink, bevel=0.01))
	parts.append(bx("lampcase", -0.4, -0.16, -0.06, 0.1, pz - 0.14, pz + 0.12, ink, bevel=0.03))
	parts.append(cy("lampglass", 0.06, -0.075, -0.055, -0.28, pz, lamp_m, verts=16, bevel=0.005))
	parts.append(L.cyl("lamproof", 0.12, 0.08, (-0.28, 0.02, pz + 0.12), ink, r2=0.03, verts=10, bevel=0.01))
	# Ladder on the back with a small landing below the arm.
	for s in (-1, 1):
		parts.append(rod("stile%d" % s, (s * 0.17, 0.3, 0.3), (s * 0.17, 0.2, pz - 0.25), 0.02, ink, sides=6))
	for k in range(13):
		z = 0.55 + k * 0.27
		t = (z - 0.3) / (pz - 0.55)
		yy = 0.3 - 0.1 * t
		parts.append(rod("rung%d" % k, (-0.17, yy, z), (0.17, yy, z), 0.014, metal, sides=6))
	parts.append(bx("landing", -0.25, 0.25, 0.08, 0.4, pz - 0.3, pz - 0.26, ink, bevel=0.01))
	for s in (-1, 1):
		parts.append(rod("landrail%d" % s, (s * 0.25, 0.4, pz - 0.26), (s * 0.25, 0.4, pz + 0.3), 0.012, ink, sides=6))
	parts.append(rod("landrailtop", (-0.25, 0.4, pz + 0.3), (0.25, 0.4, pz + 0.3), 0.012, ink, sides=6))
	# Operating wire stub down to the footing and a balance lever.
	parts.append(rod("downrod", (0.09, -0.12, 0.35), (0.09, -0.12, pz - 0.2), 0.01, metal, sides=6))
	parts.append(rod("balance", (0.0, -0.18, 0.9), (0.4, -0.18, 0.85), 0.02, ink, sides=6))
	parts.append(L.sphere("weight", 0.07, (0.42, -0.18, 0.85), ink, segs=10, rings=6))
	parts += snow_lumps("snow", [(0, 0, 0.3, 0.25, 0.25, 0.04), (0, 0.24, pz - 0.26, 0.2, 0.12, 0.02)], snow)
	L.join("signal_post", parts)


def signal_arm():
	"""Semaphore arm. Origin at the pivot. The red blade (white stripe near the end) points along +X from
	x 0.1 to 1.25, 0.22 tall; the spectacle (red lens at x -0.28, green lens above-left of it) is on -X.
	Built horizontal = danger. Rotate about Godot Z (Blender -Y, the spindle axis): rotation_degrees.z = +45
	raises the blade to clear (and swings the green lens in front of the post's lamp)."""
	red = L.mat("arm", "brick")
	white = L.mat("stripe", "white")
	ink = L.mat("ink")
	metal = L.mat("metal")
	red_lens = L.mat("lens_red_noline", "brick", emission="brick", emission_strength=1.2)
	green_lens = L.mat("lens_green_noline", "green", emission="green", emission_strength=1.2)
	parts = [bx("blade", 0.06, 1.25, -0.018, 0.018, -0.11, 0.11, red, bevel=0.012)]
	for sy in (-1, 1):
		y0, y1 = sorted((sy * 0.018, sy * 0.024))
		parts.append(bx("stripe%d" % sy, 0.95, 1.07, y0, y1, -0.1, 0.1, white, bevel=0.003, segments=1))
	parts.append(cy("hub", 0.06, -0.035, 0.035, 0, 0, metal, verts=16, bevel=0.01))
	parts.append(cy("spindle", 0.025, -0.03, 0.13, 0, 0, metal, verts=10, bevel=0.005))
	# Spectacle: an iron frame with the two lenses on an arc around the pivot (radius 0.28).
	r = 0.28
	red_a, green_a = 180, 135
	for name, a, m in (("red", red_a, red_lens), ("green", green_a, green_lens)):
		x, z = r * math.cos(math.radians(a)), r * math.sin(math.radians(a))
		parts.append(cy("lens_" + name, 0.075, -0.025, 0.0, x, z, m, verts=20, bevel=0.005))
		parts.append(L.torus("rim_" + name, 0.08, 0.018, (x, -0.012, z), ink, rot=(90, 0, 0), major_segs=20, minor_segs=6))
	parts.append(L.tube_path("specarc", [(r * math.cos(math.radians(a)), 0.0, r * math.sin(math.radians(a)))
		for a in range(125, 196, 5)], 0.02, ink, sides=6))
	parts.append(rod("specarm", (-0.02, 0, 0), (-r * 0.98, 0, -0.02), 0.022, ink, sides=6))
	parts.append(rod("specarm2", (-0.02, 0, 0.02), (r * math.cos(math.radians(green_a)) * 0.95, 0, r * math.sin(math.radians(green_a)) * 0.95),
		0.02, ink, sides=6))
	L.join("signal_arm", parts)


LEVER_PIVOT_Z = 0.15


def lever_frame():
	"""Ground lever frame: two timber baulks along Y, an iron box 0.3 wide (x) x 0.7 long (y) to 0.3 high
	with a slot, and a quadrant (radius 0.42 about the pivot, +-30 degrees) that guides the lever. The
	lever pivot is at Blender (0, 0, 0.15) = Godot (0, 0.15, 0): place signal_lever there.
	Origin at the centre on the ground."""
	wood = L.mat("sleeper", "bark")
	iron = L.mat("iron", IRON)
	teal = L.mat("trim", DARK_TEAL)
	metal_l = L.mat("metal_light")
	snow = L.mat("snow")
	cream = L.mat("cream")
	pz = LEVER_PIVOT_Z
	parts = []
	for s in (-1, 1):
		parts.append(bx("baulk%d" % s, s * 0.3 - 0.08, s * 0.3 + 0.08, -0.5, 0.5, 0, 0.1, wood, bevel=0.02))
	for s in (-1, 1):
		x0, x1 = sorted((s * 0.045, s * 0.15))
		parts.append(bx("cheek%d" % s, x0, x1, -0.35, 0.35, 0.06, 0.3, teal, bevel=0.02))
	for sy in (-1, 1):
		y0, y1 = sorted((sy * 0.27, sy * 0.35))
		parts.append(bx("endblock%d" % sy, -0.045, 0.045, y0, y1, 0.06, 0.3, teal, bevel=0.015))
	parts.append(bx("base", -0.3, 0.3, -0.38, 0.38, 0.06, 0.1, iron, bevel=0.015))
	parts.append(cx("pivotpin", 0.035, -0.18, 0.18, 0, pz, metal_l, verts=12, bevel=0.008))
	R = 0.42
	for s in (-1, 1):
		pts = [(s * 0.065, R * math.sin(math.radians(a)), pz + R * math.cos(math.radians(a))) for a in range(-32, 33, 4)]
		parts.append(L.tube_path("quad%d" % s, pts, 0.016, iron, sides=6))
		for a in (-32, 32):
			parts.append(rod("qleg%d_%d" % (s, a), (s * 0.065, R * math.sin(math.radians(a)), pz + R * math.cos(math.radians(a))),
				(s * 0.09, 0.32 * (1 if a > 0 else -1), 0.29), 0.014, iron, sides=6))
	for a in (-34, 34):
		parts.append(bx("notch%d" % a, -0.08, 0.08, R * math.sin(math.radians(a)) - 0.02, R * math.sin(math.radians(a)) + 0.02,
			pz + R * math.cos(math.radians(a)) - 0.035, pz + R * math.cos(math.radians(a)) - 0.0, iron, bevel=0.008))
	# Number plate on the front of the box.
	parts.append(bx("plate", -0.07, 0.07, -0.37, -0.35, 0.14, 0.24, cream, bevel=0.008))
	parts.append(bx("plate_mark", -0.015, 0.015, -0.375, -0.37, 0.16, 0.22, L.mat("ink"), bevel=0.003, segments=1))
	parts += snow_lumps("snow", [(-0.3, 0.3, 0.1, 0.07, 0.18, 0.025), (0.3, -0.25, 0.1, 0.07, 0.2, 0.025)], snow)
	L.join("lever_frame", parts)


def signal_lever():
	"""Signal lever, built upright. Origin at the pivot (lever_frame's pivot pin). Red shaft with a polished
	handle; the handle top is 0.65 above the pivot (0.8 above the ground once placed). A catch handle and its
	rod run down the back (+Y). Swing about Godot X: rotation_degrees.x = -25 leans the top back (normal),
	+25 pulls it forward towards Godot +Z (reverse, signal off). The frame's quadrant allows +-30."""
	red = L.mat("lever", "brick")
	metal_l = L.mat("metal_light")
	metal = L.mat("metal")
	parts = [
		bx("shaft", -0.035, 0.035, -0.026, 0.026, -0.08, 0.5, red, bevel=0.014),
		cx("boss", 0.065, -0.044, 0.044, 0, 0, red, verts=16, bevel=0.012),
		rod("handle", (0, 0, 0.47), (0, 0, 0.62), 0.032, metal_l, sides=12),
		L.sphere("knob", 0.042, (0, 0, 0.63), metal_l, segs=14, rings=8),
		rod("catch", (0, 0.045, 0.4), (0, 0.085, 0.54), 0.016, metal_l, sides=6),
		rod("catchrod", (0, 0.04, 0.41), (0, 0.035, 0.12), 0.009, metal, sides=6),
		bx("latch", -0.025, 0.025, 0.02, 0.06, 0.1, 0.15, metal, bevel=0.008),
	]
	L.join("signal_lever", parts)


# ---------------------------------------------------------------- water crane

CRANE_ARM_Z = 3.0
CRANE_CHAIN_TOP = (0.2, -1.0, 2.92)


def water_crane():
	"""Water column 3.4 tall (lamp to about 3.45): stone footing, teal iron column, swivel head at 3.0 with a
	pipe arm reaching 1.6 out towards -Y (Godot +Z, the front), a down-turned nozzle and a leather hose to
	about 2.25 at the tip (Blender (0, -1.6), Godot (0, z 1.6)), a counterweight towards +Y and a lamp on top.
	A valve on the arm at y -1.0 has a lever whose tip, Blender (0.2, -1.0, 2.92) = Godot (0.2, 2.92, 1.0),
	is where crane_chain hangs. To aim the arm elsewhere rotate the whole crane about Godot Y.
	Origin at the centre of the column on the ground."""
	teal = L.mat("crane", "teal")
	dark = L.mat("crane_dark", DARK_TEAL)
	stone_l = L.mat("stone_light")
	brass = L.mat("brass")
	ink = L.mat("ink")
	leather = L.mat("leather", "bark")
	snow = L.mat("snow")
	ice = L.mat("ice")
	lamp_m = L.mat("lamp_noline", "lamp", emission="lamp", emission_strength=2.0)
	AZ = CRANE_ARM_Z
	parts = [bx("footing", -0.42, 0.42, -0.42, 0.42, 0, 0.22, stone_l, bevel=0.04)]
	parts.append(lathe("column", [(0.32, 0.22), (0.32, 0.32), (0.26, 0.36), (0.2, 0.5), (0.17, 0.75), (0.15, 2.7),
		(0.18, 2.76), (0.18, 2.84), (0, 2.84)], teal, segs=24))
	for z in (0.75, 1.6, 2.4):
		parts.append(L.torus("band%d" % int(z * 10), 0.16 - (z - 0.75) * 0.01, 0.02, (0, 0, z), dark, major_segs=24, minor_segs=6))
	parts.append(L.cyl("swivel", 0.2, 0.3, (0, 0, AZ - 0.16), dark, verts=24, bevel=0.03))
	parts.append(L.cyl("headcap", 0.14, 0.12, (0, 0, AZ + 0.14), teal, r2=0.06, verts=20, bevel=0.02))
	for k in range(8):
		a = TAU * k / 8
		parts.append(L.sphere("bolt%d" % k, 0.03, (0.37 * math.cos(a), 0.37 * math.sin(a), 0.23), dark, segs=8, rings=5))
	# Arm towards -Y with flanges, a nozzle elbow and a leather hose.
	parts.append(cy("arm", 0.1, 0.0, -1.6, 0, AZ, teal, verts=18, bevel=0.015))
	for y in (-0.5, -1.15):
		parts.append(cy("flange%d" % int(-y * 100), 0.14, y - 0.03, y + 0.03, 0, AZ, dark, verts=18, bevel=0.01))
	parts.append(L.sphere("elbow", 0.12, (0, -1.6, AZ), teal, segs=16, rings=10))
	parts.append(L.cyl("nozzle", 0.1, 0.25, (0, -1.6, AZ - 0.3), teal, verts=18, bevel=0.015))
	hose = [(0, -1.6, AZ - 0.3), (0.02, -1.62, AZ - 0.5), (0.05, -1.6, AZ - 0.65), (0.06, -1.56, AZ - 0.75)]
	parts.append(L.tube_path("hose", M.smooth_path(hose, 4), 0.1, leather, sides=14,
		radii=[0.1, 0.098, 0.096, 0.094, 0.092, 0.09, 0.088, 0.086, 0.085, 0.084, 0.083, 0.082, 0.081]))
	parts.append(L.torus("hosering", 0.092, 0.015, (0.06, -1.56, AZ - 0.72), brass, major_segs=18, minor_segs=5))
	for i, (dx, ln) in enumerate(((-0.05, 0.12), (0.06, 0.18), (0.12, 0.1))):
		ic = L.cyl("icicle%d" % i, 0.022, ln, (0, 0, 0), ice, r2=0.004, verts=6, bevel=0.0, rot=(180, 0, 0))
		ic.location = (0.06 + dx * 0.6, -1.56 + dx * 0.4, AZ - 0.75)
		parts.append(ic)
	# Counterweight arm towards +Y.
	parts.append(cy("tail", 0.05, 0.0, 0.6, 0, AZ, dark, verts=12, bevel=0.01))
	parts.append(L.sphere("weight", 0.15, (0, 0.65, AZ), ink, segs=16, rings=10))
	# Valve with a lever for the chain.
	cx_, cy_, cz_ = CRANE_CHAIN_TOP
	parts.append(L.cyl("valve", 0.13, 0.26, (0, cy_, AZ - 0.13), brass, verts=16, bevel=0.02))
	parts.append(L.cyl("valvestem", 0.02, 0.08, (0, cy_, AZ + 0.13), brass, verts=8, bevel=0.0))
	parts.append(L.torus("valvewheel", 0.08, 0.014, (0, cy_, AZ + 0.2), ink, major_segs=16, minor_segs=5))
	parts.append(rod("valvelever", (0.0, cy_, AZ - 0.0), (cx_, cy_, cz_), 0.022, ink, sides=8))
	parts.append(L.torus("chaineye", 0.025, 0.009, (cx_, cy_, cz_ - 0.01), ink, rot=(0, 90, 0), major_segs=12, minor_segs=5))
	# Lamp on top.
	parts.append(L.cyl("lampstem", 0.03, 0.12, (0, 0, AZ + 0.24), ink, verts=10, bevel=0.005))
	parts.append(L.cyl("lampbody", 0.08, 0.1, (0, 0, AZ + 0.33), lamp_m, verts=8, bevel=0.01))
	parts.append(L.cyl("lamproof", 0.11, 0.06, (0, 0, AZ + 0.43), ink, r2=0.03, verts=8, bevel=0.01))
	parts += snow_lumps("snow", [(0, -0.8, AZ + 0.1, 0.07, 0.55, 0.035), (0, 0, AZ + 0.27, 0.13, 0.13, 0.03),
		(0, 0, 0.22, 0.38, 0.38, 0.035)], snow)
	L.join("water_crane", parts)


def crane_chain():
	"""Pull chain for the water crane: links hanging straight down from the origin (its top, on the valve
	lever) to a brick-red ring handle whose bottom is 2.32 below the origin (0.6 above the ground when hung
	at the valve, 2.92 up). Swing it about Godot X or Z around the origin."""
	iron = L.mat("chain", IRON)
	red = L.mat("handle", "brick")
	parts = []
	link = 0.07
	n = int(2.08 / (link * 0.8))
	for i in range(n):
		z = -0.03 - i * link * 0.8
		rz = 90 if i % 2 else 0
		parts.append(L.torus("link%d" % i, link / 2 - 0.008, 0.009, (0, 0, z), iron, rot=(90, 0, rz), major_segs=10,
			minor_segs=5))
	bottom = -0.03 - (n - 1) * link * 0.8 - link / 2
	parts.append(L.torus("ringlink", 0.03, 0.01, (0, 0, bottom - 0.02), iron, rot=(90, 0, 90), major_segs=12, minor_segs=5))
	rr = 0.09
	parts.append(L.torus("ring", rr, 0.02, (0, 0, -2.32 + rr + 0.02), red, rot=(90, 0, 0), major_segs=24, minor_segs=8))
	# Stretch the links into ovals along Z.
	for o in parts[:n]:
		L.apply_all(o)
		c = sum((v.co for v in o.data.vertices), Vector()) / len(o.data.vertices)
		for v in o.data.vertices:
			v.co.z = c.z + (v.co.z - c.z) * 1.45
		o.data.update()
	L.join("crane_chain", parts)


# ---------------------------------------------------------------- platform furniture

def platform_clock():
	"""Pedestal clock 2.62 tall: stone base, fluted teal column, a drum head (centre at 2.18, radius 0.33)
	with white faces on both sides (front -Y and back +Y), hands at ten past four, brass finial.
	Origin at the centre on the ground."""
	teal = L.mat("clock", "teal")
	dark = L.mat("clock_dark", DARK_TEAL)
	stone_l = L.mat("stone_light")
	face = L.mat("clock_face", "white")
	ink = mat_noline("hands", "ink")
	ticks = mat_noline("ticks", "ink")
	brass = L.mat("brass")
	snow = L.mat("snow")
	cz = 2.18
	parts = [bx("plinth", -0.3, 0.3, -0.3, 0.3, 0, 0.18, stone_l, bevel=0.04)]
	parts.append(lathe("column", [(0.2, 0.18), (0.2, 0.26), (0.14, 0.32), (0.1, 0.5), (0.085, 1.6), (0.11, 1.7), (0.11, 1.76),
		(0.16, 1.82), (0, 1.82)], teal, segs=20))
	for k in range(8):
		a = TAU * k / 8
		parts.append(rod("flute%d" % k, (0.095 * math.cos(a), 0.095 * math.sin(a), 0.55), (0.085 * math.cos(a), 0.085 * math.sin(a),
			1.55), 0.012, dark, sides=5))
	parts.append(cy("drum", 0.33, -0.12, 0.12, 0, cz, teal, verts=32, bevel=0.03))
	for sy in (-1, 1):
		y0 = sy * 0.12
		parts.append(cy("face%d" % sy, 0.28, y0, y0 + sy * 0.012, 0, cz, face, verts=32, bevel=0.005))
		parts.append(L.torus("bezel%d" % sy, 0.29, 0.025, (0, y0 + sy * 0.01, cz), brass, rot=(90, 0, 0), major_segs=32,
			minor_segs=6))
		yf = y0 + sy * 0.014
		for k in range(12):
			a = math.radians(k * 30)
			big = k % 3 == 0
			r0, r1 = (0.19, 0.25) if big else (0.215, 0.25)
			parts.append(rod("tick%d_%d" % (sy, k), (r0 * math.sin(a), yf, cz + r0 * math.cos(a)), (r1 * math.sin(a), yf,
				cz + r1 * math.cos(a)), 0.012 if big else 0.007, ticks, sides=4))
		# Clockwise as seen from each side: the back face mirrors X.
		for name, deg, ln, w in (("hour", (4 + 10 / 60) * 30, 0.14, 0.018), ("minute", 60, 0.22, 0.012)):
			a = math.radians(deg)
			tip = (-sy * ln * math.sin(a), yf + sy * 0.008, cz + ln * math.cos(a))
			parts.append(rod("%s%d" % (name, sy), (0, yf + sy * 0.008, cz), tip, w, ink, sides=6))
		parts.append(cy("boss%d" % sy, 0.025, yf, yf + sy * 0.02, 0, cz, brass, verts=12, bevel=0.005))
	parts.append(L.cyl("neck", 0.06, 0.1, (0, 0, cz + 0.3), dark, verts=12, bevel=0.01))
	parts.append(L.sphere("finial", 0.06, (0, 0, cz + 0.44), brass, segs=14, rings=8))
	parts.append(ell("drumsnow", (0, 0, cz + 0.33), (0.13, 0.1, 0.03), snow, segs=12, rings=6))
	L.join("platform_clock", parts)


def _departures(cancelled):
	rng = random.Random(61)
	wood = L.mat("wood_dark")
	face = L.mat("board_face", DARK_TEAL)
	mustard = mat_noline("time_letters", "mustard")
	cream = mat_noline("letters", "cream")
	green = mat_noline("status_letters", "leaf")
	snow = L.mat("snow")
	roofm = L.mat("hood", "teal")
	parts = []
	for sx in (-1, 1):
		x = sx * 0.7
		parts.append(bx("leg%d" % sx, x - 0.04, x + 0.04, -0.04, 0.04, 0, 1.5, wood, bevel=0.015))
		parts.append(bx("foot%d" % sx, x - 0.06, x + 0.06, -0.25, 0.25, 0, 0.06, wood, bevel=0.02))
	parts.append(bx("frame", -0.78, 0.78, -0.03, 0.05, 0.32, 1.4, wood, bevel=0.02))
	parts.append(bx("face", -0.72, 0.72, -0.045, -0.03, 0.38, 1.34, face, bevel=0.006, segments=1))
	parts.append(bx("header", -0.72, 0.72, -0.05, -0.04, 1.2, 1.34, L.mat("header", "mustard"), bevel=0.006, segments=1))
	parts += letters("head", -0.5, 0.5, 1.23, 0.08, -0.05, L.mat("header_ink_noline", "ink"), rng, max_words=2, gap=0.025,
		word_gap=0.06)
	y = -0.045
	for row in range(4):
		z = 1.05 - row * 0.2
		# Time: two blocks, a dot, two blocks.
		x = -0.66
		for k, w in enumerate((0.05, 0.05, 0.02, 0.05, 0.05)):
			hgt = 0.02 if k == 2 else 0.1
			zz = z + (0.02 if k == 2 else 0)
			parts.append(bx("t%d_%d" % (row, k), x, x + w, y - 0.012, y, zz, zz + hgt, mustard, bevel=0.006, segments=1))
			x += w + 0.018
		parts += letters("d%d_" % row, -0.28, 0.4, z, 0.1, y, cream, rng, max_words=2, gap=0.022, word_gap=0.06)
		parts += letters("s%d_" % row, 0.47, 0.68, z, 0.1, y, green, rng, max_words=1, gap=0.02)
	parts.append(L.box("hood", (1.7, 0.22, 0.05), (0, -0.03, 1.42), roofm, bevel=0.02, rot=(-12, 0, 0)))
	parts.append(L.box("hoodsnow", (1.62, 0.18, 0.06), (0, -0.03, 1.46), snow, bevel=0.025, rot=(-12, 0, 0)))
	if cancelled:
		banner = L.mat("banner", "brick")
		ang = 24
		b = bx("banner", -0.88, 0.88, -0.075, -0.055, -0.15, 0.15, banner, bevel=0.012)
		t = L.text("cancelled", "CANCELLED", 0.15, (0, -0.08, 0), mat_noline("banner_letters", "cream"), depth=0.006)
		pins = [L.sphere("pin%d" % s, 0.022, (s * 0.8, -0.08, 0), L.mat("brass"), segs=10, rings=6) for s in (-1, 1)]
		group = [b, t] + pins
		xform(group, Matrix.Translation((0, 0, 0.83)) @ Matrix.Rotation(math.radians(-ang), 4, "Y"))
		parts += group
	return parts


def departures_board():
	"""Free-standing departures board 1.56 wide (x), legs at x = +-0.7, framed face z 0.32..1.4 with a
	mustard header and four rows of abstract lettering (mustard times, cream destinations, green status)
	from z 0.45 to 1.15, readable from goose height; teal hood with snow at 1.45. Faces -Y.
	Origin at the centre on the ground."""
	L.join("departures_board", _departures(False))


def departures_board_cancelled():
	"""departures_board with a brick-red CANCELLED banner pinned diagonally across the face (rising to +X)."""
	L.join("departures_board_cancelled", _departures(True))


LECTERN_LEDGE_Z = 0.6


def lectern():
	"""Station master's standing desk: column 0.32 x 0.26, sloped top (low front edge 0.94 at y -0.26, high
	back 1.1) carrying an open ledger, an ink pot on the flat back strip. A small ledge on the front face
	(-Y) with its top at 0.6, x -0.16..0.16, y -0.31..-0.13 (centre Godot (0, 0.6, 0.22)), with a lip and a
	brass hook above: the whistle sits there. Origin at the centre on the ground."""
	wood = L.mat("wood")
	dark = L.mat("wood_dark")
	light = L.mat("wood_light")
	cream = L.mat("pages", "cream")
	cover = L.mat("ledger", "plum")
	ink = L.mat("ink")
	brass = L.mat("brass")
	snow = L.mat("snow")
	parts = [bx("plinth", -0.25, 0.25, -0.2, 0.2, 0, 0.06, dark, bevel=0.02)]
	parts.append(bx("column", -0.16, 0.16, -0.13, 0.13, 0.06, 0.88, wood, bevel=0.025))
	parts += lining("panel", -0.11, 0.11, 0.15, 0.8, -0.13, dark, w=0.025, depth=0.01)
	parts.append(yz_prism("desk", [(-0.27, 0.86), (0.25, 0.86), (0.25, 1.1), (-0.27, 0.94)], 0.62, 0.0, light, bevel=0.015))
	parts.append(bx("backstrip", -0.31, 0.31, 0.16, 0.27, 1.08, 1.12, dark, bevel=0.012))
	parts.append(bx("lip", -0.3, 0.3, -0.29, -0.25, 0.92, 0.99, dark, bevel=0.01))
	slope = math.degrees(math.atan2(0.16, 0.52))
	book = [bx("cover", -0.24, 0.24, -0.17, 0.17, 0.0, 0.015, cover, bevel=0.006)]
	for s in (-1, 1):
		x0, x1 = sorted((s * 0.005, s * 0.225))
		book.append(bx("page%d" % s, x0, x1, -0.155, 0.155, 0.015, 0.04, cream, bevel=0.01))
		for k in range(4):
			book.append(bx("line%d_%d" % (s, k), x0 + 0.03, x1 - 0.03, 0.09 - k * 0.06, 0.1 - k * 0.06, 0.04, 0.043,
				mat_noline("writing", "ink"), bevel=0.0))
	xform(book, Matrix.Translation((0, -0.02, 1.02)) @ Matrix.Rotation(math.radians(slope), 4, "X"))
	parts += book
	parts.append(L.cyl("inkpot", 0.035, 0.05, (0.2, 0.22, 1.12), ink, verts=12, bevel=0.01))
	parts.append(rod("pen", (0.2, 0.22, 1.16), (0.24, 0.17, 1.3), 0.007, L.mat("quill", "white"), sides=6))
	# Ledge for the whistle with brackets and a hook.
	Z = LECTERN_LEDGE_Z
	parts.append(bx("ledge", -0.16, 0.16, -0.31, -0.13, Z - 0.03, Z, dark, bevel=0.01))
	parts.append(bx("ledgelip", -0.16, 0.16, -0.31, -0.29, Z, Z + 0.025, dark, bevel=0.006))
	for s in (-1, 1):
		parts.append(yz_prism("bracket%d" % s, [(-0.13, Z - 0.03), (-0.29, Z - 0.03), (-0.13, Z - 0.17)], 0.025, s * 0.12, dark,
			bevel=0.005))
	parts.append(rod("hookstem", (0.1, -0.13, Z + 0.18), (0.1, -0.18, Z + 0.18), 0.01, brass, sides=6))
	parts.append(rod("hookup", (0.1, -0.18, Z + 0.18), (0.1, -0.18, Z + 0.22), 0.01, brass, sides=6))
	parts.append(ell("snow", (-0.15, 0.22, 1.12), (0.1, 0.05, 0.015), snow, segs=10, rings=6))
	L.join("lectern", parts)


def luggage_trolley():
	"""Two-wheeled platform barrow 1.42 long along X: slatted deck top at 0.3 from x -0.72 to 0.45, nose lip
	at -X, two wheels (r 0.2) at x -0.3 outside the deck (y +-0.37), legs at x 0.38, a tall handle frame at +X
	to 1.05. Origin at the centre of the deck footprint on the ground."""
	wood = L.mat("wood")
	light = L.mat("wood_light")
	frame = L.mat("trolley", "brick")
	ink = L.mat("tyre", "ink")
	metal = L.mat("metal_light")
	parts = []
	for i in range(5):
		y0 = -0.3 + i * 0.12
		parts.append(bx("slat%d" % i, -0.7, 0.45, y0 + 0.005, y0 + 0.115, 0.26, 0.3, wood if i % 2 else light, bevel=0.01))
	for s in (-1, 1):
		y0, y1 = sorted((s * 0.25, s * 0.31))
		parts.append(bx("rail%d" % s, -0.72, 0.5, y0, y1, 0.2, 0.26, frame, bevel=0.012))
		parts.append(rod("upright%d" % s, (0.45, s * 0.28, 0.24), (0.66, s * 0.28, 1.0), 0.025, frame, sides=10))
		parts.append(rod("brace%d" % s, (0.2, s * 0.28, 0.26), (0.56, s * 0.28, 0.65), 0.018, frame, sides=8))
		parts.append(rod("leg%d" % s, (0.38, s * 0.27, 0.22), (0.4, s * 0.27, 0.0), 0.022, frame, sides=8))
		parts.append(L.sphere("legfoot%d" % s, 0.03, (0.4, s * 0.27, 0.02), ink, segs=8, rings=5))
		yw = s * 0.37
		parts.append(cy("tyre%d" % s, 0.2, yw - 0.025, yw + 0.025, -0.3, 0.2, ink, verts=24, bevel=0.012))
		parts.append(cy("rim%d" % s, 0.16, yw - 0.03, yw + 0.03, -0.3, 0.2, frame, verts=24, bevel=0.008))
		parts.append(cy("hub%d" % s, 0.045, yw - 0.045, yw + 0.045, -0.3, 0.2, metal, verts=12, bevel=0.008))
		for k in range(6):
			a = TAU * k / 6
			parts.append(rod("spoke%d_%d" % (s, k), (-0.3, yw, 0.2), (-0.3 + 0.15 * math.cos(a), yw, 0.2 + 0.15 * math.sin(a)),
				0.012, frame, sides=5))
	parts.append(cy("axle", 0.022, -0.37, 0.37, -0.3, 0.2, metal, verts=8, bevel=0.0))
	parts.append(bx("nose", -0.76, -0.7, -0.31, 0.31, 0.2, 0.4, frame, bevel=0.015))
	parts.append(rod("grip", (0.66, -0.3, 1.0), (0.66, 0.3, 1.0), 0.03, wood, sides=10))
	parts.append(rod("midbar", (0.56, -0.28, 0.65), (0.56, 0.28, 0.65), 0.018, frame, sides=8))
	clamp_ground(parts)
	L.join("luggage_trolley", parts)


# ---------------------------------------------------------------- luggage

def _suitcase(name, body_col, trim_col):
	"""Closed case standing upright: 0.6 (x) x 0.2 (y) x 0.4 high, handle on top to about 0.48."""
	body = L.mat(name + "_body", body_col)
	trim = L.mat(name + "_trim", trim_col)
	brass = L.mat("brass")
	tag = L.mat("tag", "cream")
	W, D, Hh = 0.6, 0.2, 0.4
	parts = [bx("body", -W / 2, W / 2, -D / 2, D / 2, 0, Hh, body, bevel=0.04)]
	parts.append(bx("seam", -W / 2 - 0.004, W / 2 + 0.004, -0.012, 0.012, -0.004, Hh + 0.004, trim, bevel=0.01))
	for sx in (-1, 1):
		for sy in (-1, 1):
			for sz in (0, 1):
				parts.append(L.sphere("corner%d%d%d" % (sx, sy, sz), 0.045, (sx * (W / 2 - 0.03), sy * (D / 2 - 0.03),
					0.03 + sz * (Hh - 0.06)), trim, segs=10, rings=6))
	for k, x in enumerate((-0.17, 0.17)):
		parts.append(bx("strap%d" % k, x - 0.025, x + 0.025, -D / 2 - 0.006, D / 2 + 0.006, -0.004, Hh + 0.006, trim, bevel=0.006))
		parts.append(bx("buckle%d" % k, x - 0.035, x + 0.035, -D / 2 - 0.012, -D / 2, Hh - 0.12, Hh - 0.07, brass, bevel=0.006))
	for s in (-1, 1):
		parts.append(bx("lug%d" % s, s * 0.09 - 0.02, s * 0.09 + 0.02, -0.025, 0.025, Hh - 0.005, Hh + 0.025, brass, bevel=0.006))
		parts.append(bx("clasp%d" % s, s * 0.22 - 0.03, s * 0.22 + 0.03, -D / 2 - 0.01, -D / 2 + 0.005, Hh - 0.05, Hh - 0.01,
			brass, bevel=0.006))
	parts.append(L.torus("handle", 0.07, 0.018, (0, 0, Hh + 0.015), trim, rot=(90, 0, 0), arc=180, major_segs=16, minor_segs=8))
	parts.append(bx("label", 0.1, 0.2, -D / 2 - 0.012, -D / 2 - 0.004, 0.12, 0.19, tag, bevel=0.006))
	parts.append(bx("labelline", 0.115, 0.185, -D / 2 - 0.014, -D / 2 - 0.011, 0.15, 0.16, L.mat("tag_ink_noline", "ink"),
		bevel=0.0))
	return parts


def suitcase():
	"""Closed tan suitcase standing on its edge: 0.6 wide (x) x 0.2 thick x 0.4 high, handle on top to about
	0.48, warm-wood corner caps and straps, a luggage label on the front. Origin at the centre of the base."""
	L.join("suitcase", clamp_ground(_suitcase("case", "wood_light", "wood_dark")))


def suitcase_blue():
	"""The suitcase in hat-band teal with dark teal trim."""
	L.join("suitcase_blue", clamp_ground(_suitcase("case_blue", "teal", DARK_TEAL)))


SUITCASE_OPEN_FLOOR = 0.04


def _suitcase_open_base():
	"""The open case's tray (everything but the lid, its stays and its hinge)."""
	body = L.mat("case_body", "wood")
	trim = L.mat("case_trim", "wood_dark")
	lining_m = L.mat("lining", "plum")
	brass = L.mat("brass")
	W, D, Hh, T = 0.8, 0.53, 0.16, 0.05
	F = SUITCASE_OPEN_FLOOR
	hw, hd = W / 2, D / 2
	parts = [bx("base", -hw, hw, -hd, hd, 0, F, body, bevel=0.015)]
	for name, x0, x1, y0, y1 in (("wf", -hw, hw, -hd, -hd + T), ("wb", -hw, hw, hd - T, hd), ("wl", -hw, -hw + T, -hd, hd),
			("wr", hw - T, hw, -hd, hd)):
		parts.append(bx(name, x0, x1, y0, y1, 0, Hh, body, bevel=0.015))
	parts.append(bx("liningfloor", -hw + T, hw - T, -hd + T, hd - T, F - 0.01, F, lining_m, bevel=0.0))
	for name, x0, x1, y0, y1 in (("lf", -hw + T, hw - T, -hd + T, -hd + T + 0.008), ("lb", -hw + T, hw - T, hd - T - 0.008, hd - T),
			("ll", -hw + T, -hw + T + 0.008, -hd + T, hd - T), ("lr", hw - T - 0.008, hw - T, -hd + T, hd - T)):
		parts.append(bx(name, x0, x1, y0, y1, F, Hh - 0.005, lining_m, bevel=0.0))
	for sx in (-1, 1):
		for sy in (-1, 1):
			parts.append(L.sphere("corner%d%d" % (sx, sy), 0.04, (sx * (hw - 0.025), sy * (hd - 0.025), 0.025), trim, segs=10,
				rings=6))
	for s in (-1, 1):
		parts.append(bx("clasp%d" % s, s * 0.25 - 0.03, s * 0.25 + 0.03, -hd - 0.01, -hd + 0.005, Hh - 0.06, Hh - 0.015, brass,
			bevel=0.006))
	parts.append(L.torus("handle", 0.07, 0.018, (0, -hd, 0.07), trim, rot=(0, 0, 180), arc=180, major_segs=16,
		minor_segs=8))
	return parts


def _suitcase_open_lid():
	"""The open case's lid, built closed (lining facing down) on top of the tray."""
	body = L.mat("case_body", "wood")
	trim = L.mat("case_trim", "wood_dark")
	lining_m = L.mat("lining", "plum")
	pocket = L.mat("pocket", "#6C4170")
	W, D, Hh, T = 0.8, 0.53, 0.16, 0.05
	hw, hd = W / 2, D / 2
	LT = 0.08
	lid = [bx("lid", -hw, hw, -hd, hd, Hh, Hh + LT, body, bevel=0.015),
		bx("lidlining", -hw + T, hw - T, -hd + T, hd - T, Hh - 0.002, Hh + 0.004, lining_m, bevel=0.0),
		bx("lidpocket", -hw + T + 0.03, hw - T - 0.03, -hd + T + 0.02, -0.02, Hh - 0.012, Hh, pocket, bevel=0.008)]
	for sx in (-1, 1):
		for sy in (-1, 1):
			lid.append(L.sphere("lidcorner%d%d" % (sx, sy), 0.04, (sx * (hw - 0.025), sy * (hd - 0.025), Hh + LT - 0.025), trim,
				segs=10, rings=6))
	for k, x in enumerate((-0.2, 0.2)):
		lid.append(bx("lidstrap%d" % k, x - 0.025, x + 0.025, -hd - 0.006, hd + 0.006, Hh + LT - 0.01, Hh + LT + 0.006, trim,
			bevel=0.005))
	return lid


def suitcase_open():
	"""Larger case lying open on the ground: base tray outer 0.8 (x) x 0.53 (y) x 0.16 high, walls 0.05 thick,
	empty plum-lined tray inside 0.7 x 0.43 with its floor at 0.04. The lid is hinged on the back (+Y) edge
	at 0.16 and stands open about 105 degrees, held by two straps. Origin at the centre of the tray on the
	ground."""
	trim = L.mat("case_trim", "wood_dark")
	brass = L.mat("brass")
	hw, hd, Hh = 0.4, 0.265, 0.16
	parts = _suitcase_open_base()
	# Lid, built closed (lining facing down) then swung open about the hinge.
	lid = _suitcase_open_lid()
	xform(lid, rot_about((0, hd, Hh), "X", -105))
	parts += lid
	for s in (-1, 1):
		a = (s * (hw - 0.02), hd - 0.18, Hh - 0.01)
		b = (s * (hw - 0.02), hd + 0.045, Hh + 0.21)
		parts.append(L.tube_path("stay%d" % s, M.smooth_path([a, (s * (hw - 0.02), hd - 0.1, Hh + 0.12), b], 4), 0.008, trim,
			sides=6))
	parts.append(cx("hinge", 0.012, -hw + 0.08, hw - 0.08, hd + 0.005, Hh, brass, verts=8, bevel=0.0))
	clamp_ground(parts)
	L.join("suitcase_open", parts)


def suitcase_tray():
	"""suitcase_open without its lid and stays, for a level that shuts the case: the same tray, origin at its
	centre on the ground, with the brass hinge along the back (+Y, Godot -Z) edge at 0.16. Pair with
	suitcase_lid at Godot (0, 0.16, -0.265)."""
	brass = L.mat("brass")
	parts = _suitcase_open_base()
	parts.append(cx("hinge", 0.012, -0.32, 0.32, 0.27, 0.16, brass, verts=8, bevel=0.0))
	clamp_ground(parts)
	L.join("suitcase_tray", parts)


def suitcase_lid():
	"""The open case's lid on its own, built shut, with its origin on the hinge line (the tray's back top
	edge). Place it at tray-local Godot (0, 0.16, -0.265): rotation 0 is shut; turning it -105 degrees about
	Godot X swings it open to stand as on suitcase_open."""
	lid = _suitcase_open_lid()
	xform(lid, Matrix.Translation((0, -0.265, -0.16)))
	L.join("suitcase_lid", lid)


# ---------------------------------------------------------------- small items

def newspaper():
	"""Folded newspaper lying flat: 0.32 (x) x 0.22 (y) x 0.036, fold along the back (+Y) edge, masthead,
	headline and column blocks on top. Origin at the centre on the ground."""
	rng = random.Random(71)
	paper = L.mat("newsprint", "cream")
	edge = L.mat("newsprint_edge", "#E2D3B6")
	ink = mat_noline("print", "ink")
	grey = mat_noline("photo", "#8E96A3")
	W, D = 0.32, 0.22
	parts = [bx("lower", -W / 2, W / 2, -D / 2, D / 2 - 0.012, 0, 0.018, edge, bevel=0.006),
		bx("upper", -W / 2, W / 2, -D / 2 + 0.004, D / 2 - 0.012, 0.018, 0.036, paper, bevel=0.006)]
	parts.append(cx("fold", 0.018, -W / 2, W / 2, D / 2 - 0.014, 0.018, paper, verts=12, bevel=0.004))
	top = 0.036
	parts.append(bx("mast", -W / 2 + 0.02, W / 2 - 0.02, D / 2 - 0.06, D / 2 - 0.03, top, top + 0.002, ink, bevel=0.0))
	parts.append(bx("rule", -W / 2 + 0.02, W / 2 - 0.02, D / 2 - 0.072, D / 2 - 0.066, top, top + 0.002, ink, bevel=0.0))
	parts.append(bx("photo", -W / 2 + 0.02, -0.01, -D / 2 + 0.02, D / 2 - 0.085, top, top + 0.002, grey, bevel=0.0))
	for k in range(5):
		y = D / 2 - 0.095 - k * 0.022
		for c, (x0, x1) in enumerate(((0.005, 0.07), (0.08, W / 2 - 0.02))):
			if y < -D / 2 + 0.02:
				continue
			parts.append(bx("line%d_%d" % (k, c), x0, x1 - rng.uniform(0, 0.02), y - 0.005, y + 0.005, top, top + 0.002, ink,
				bevel=0.0))
	L.join("newspaper", parts)


def sandwich():
	"""Triangular sandwich half in white paper: right triangle with 0.2 legs, about 0.07 tall,
	the cut face (bread, lettuce, tomato, cheese) on the diagonal turned to face the front (-Y). Origin at the
	centroid on the ground."""
	crumb = L.mat("bread", "#F6E7C4")
	crust = L.mat("crust", "wood_light")
	lettuce = L.mat("lettuce", "leaf")
	tomato = L.mat("tomato", "brick")
	cheese = L.mat("cheese", "mustard")
	paper = L.mat("paper", "white")
	sticker = L.mat("sticker", "teal")
	a = 0.2
	c = a / 3
	tri = [(-c, -c), (a - c, -c), (-c, a - c)]

	def shrink(pts, k, dx=0.0, dy=0.0):
		cxm = sum(p[0] for p in pts) / 3
		cym = sum(p[1] for p in pts) / 3
		return [(cxm + (p[0] - cxm) * k + dx, cym + (p[1] - cym) * k + dy) for p in pts]

	parts = [
		flat_poly("crust_lo", tri, 0.004, 0.026, crust, bevel=0.008),
		flat_poly("crumb_lo", shrink(tri, 0.94), 0.006, 0.028, crumb, bevel=0.006),
		flat_poly("lettuce", shrink(tri, 1.05), 0.028, 0.036, lettuce, bevel=0.003),
		flat_poly("tomato", shrink(tri, 0.99), 0.036, 0.043, tomato, bevel=0.002),
		flat_poly("cheese", shrink(tri, 1.02), 0.043, 0.048, cheese, bevel=0.002),
		flat_poly("crust_hi", tri, 0.048, 0.068, crust, bevel=0.008),
		flat_poly("crumb_hi", shrink(tri, 0.94), 0.05, 0.071, crumb, bevel=0.006),
	]
	# Paper: a sheet under it folded up the two short sides; the diagonal cut face is left showing.
	p0 = [(-c - 0.012, -c - 0.012), (a - c + 0.02, -c - 0.012), (-c - 0.012, a - c + 0.02)]
	parts.append(flat_poly("paper", p0, 0.0, 0.004, paper, bevel=0.0015))
	parts.append(bx("paper_y", -c - 0.012, a - c + 0.01, -c - 0.016, -c - 0.01, 0.0, 0.034, paper, bevel=0.002))
	parts.append(bx("paper_x", -c - 0.016, -c - 0.01, -c - 0.012, a - c + 0.01, 0.0, 0.034, paper, bevel=0.002))
	parts.append(bx("sticker", -0.01, 0.04, -c - 0.019, -c - 0.015, 0.008, 0.03, sticker, bevel=0.002))
	# Turn it so the cut face (the diagonal) looks towards the front (-Y).
	xform(parts, Matrix.Rotation(math.radians(-135), 4, "Z"))
	L.join("sandwich", parts)


def ticket():
	"""Chunky oversized card ticket lying flat: 0.14 (x) x 0.085 (y) x 0.014, mustard with an ink band,
	printed blocks and a punched hole. Origin at the centre on the ground."""
	rng = random.Random(83)
	card = L.mat("ticket", "mustard")
	ink = mat_noline("ticket_ink", "ink")
	W, D, T = 0.14, 0.085, 0.014
	parts = [bx("card", -W / 2, W / 2, -D / 2, D / 2, 0, T, card, bevel=0.004)]
	parts.append(bx("band", -W / 2 + 0.035, -W / 2 + 0.05, -D / 2 + 0.006, D / 2 - 0.006, T, T + 0.0015, ink, bevel=0.0))
	for k in range(3):
		y = D / 2 - 0.02 - k * 0.022
		parts.append(bx("print%d" % k, -0.01, W / 2 - 0.012 - rng.uniform(0, 0.03), y - 0.005, y + 0.005, T, T + 0.0015, ink, bevel=0.0))
	parts.append(L.cyl("hole", 0.008, 0.0015, (-W / 2 + 0.018, 0.0, T), ink, verts=12, bevel=0.0))
	L.join("ticket", parts)


def ticket_roll():
	"""Roll of tickets on a small spindle stand: wooden base 0.24 (x) x 0.14, brass uprights, a mustard roll
	(r 0.07, 0.12 wide) on a spindle at 0.11, with a strip of tickets running off the front onto the base.
	About 0.19 tall. Origin at the centre of the base on the ground."""
	wood = L.mat("wood_dark")
	brass = L.mat("brass")
	paper = L.mat("ticket", "mustard")
	ink = mat_noline("ticket_ink", "ink")
	zc = 0.11
	parts = [bx("base", -0.12, 0.12, -0.13, 0.07, 0, 0.02, wood, bevel=0.008)]
	for s in (-1, 1):
		parts.append(bx("upright%d" % s, s * 0.09 - 0.008, s * 0.09 + 0.008, -0.02, 0.02, 0.02, zc + 0.015, brass, bevel=0.004))
	parts.append(cx("spindle", 0.012, -0.1, 0.1, 0, zc, brass, verts=10, bevel=0.002))
	for s in (-1, 1):
		parts.append(L.sphere("nut%d" % s, 0.016, (s * 0.1, 0, zc), brass, segs=10, rings=6))
	parts.append(cx("roll", 0.07, -0.06, 0.06, 0, zc, paper, verts=28, bevel=0.006))
	parts.append(cx("core", 0.022, -0.062, 0.062, 0, zc, L.mat("core", "cream"), verts=14, bevel=0.002))
	# Strip leaving the bottom front of the roll and curling onto the base.
	path = [(-0.065, zc - 0.025), (-0.072, zc - 0.05), (-0.075, 0.04), (-0.085, 0.024), (-0.1, 0.022), (-0.125, 0.022)]
	strip = H.strip("strip", path, -0.055, 0.055, 0.004, paper, bevel=0.001)
	xform([strip], Matrix.Rotation(math.radians(90), 4, "Z"))
	parts.append(strip)
	for k, y in enumerate((-0.095, -0.115)):
		parts.append(bx("perf%d" % k, -0.05, 0.05, y - 0.002, y + 0.002, 0.024, 0.0255, ink, bevel=0.0))
	L.join("ticket_roll", parts)


def whistle():
	"""Chunky brass guard's whistle lying on its side, about 0.12 long along X: round chamber at +X, a
	flattened mouthpiece towards -X, a ring at the back with a short green lanyard loop. Origin at the
	centre on the ground."""
	brass = L.mat("whistle", "mustard")
	brass_d = L.mat("brass")
	cord = L.mat("lanyard", "green")
	ink = L.mat("ink")
	parts = [cy("chamber", 0.03, -0.018, 0.018, 0.025, 0.0, brass, verts=24, bevel=0.008)]
	parts.append(bx("mouth", -0.06, 0.02, -0.013, 0.013, -0.012, 0.022, brass, bevel=0.008))
	parts.append(bx("slot", -0.005, 0.02, -0.014, 0.014, 0.018, 0.03, brass, bevel=0.005))
	parts.append(bx("hole", 0.0, 0.016, -0.0145, 0.0145, 0.022, 0.028, ink, bevel=0.002))
	parts.append(cx("lip", 0.017, -0.066, -0.056, 0.0, 0.005, brass_d, verts=12, bevel=0.003))
	parts.append(L.torus("ring", 0.012, 0.0035, (0.062, 0.0, 0.0), brass_d, rot=(90, 0, 0), major_segs=12, minor_segs=5))
	loop = M.smooth_path([(0.072, 0.0, 0.0), (0.09, -0.02, -0.02), (0.11, -0.025, -0.025), (0.13, 0.0, -0.028),
		(0.11, 0.025, -0.025), (0.09, 0.02, -0.02), (0.072, 0.0, 0.0)], 4)
	parts.append(L.tube_path("lanyard", loop, 0.005, cord, sides=6))
	M.lift_to_ground(parts)
	L.join("whistle", parts)


# ---------------------------------------------------------------- level crossing

GATE_LEN, GATE_H = 3.6, 1.3


def crossing_gate_leaf():
	"""Level-crossing gate leaf 3.6 long (x 0..3.6) and 1.3 tall (red lamp on top to about 1.55): white
	frame with rails, pales and a diagonal brace, a red disc on a white diamond at mid-length on both faces.
	Origin at the hinge foot (x = 0); swings about Godot Y. Bottom rail 0.12 off the ground."""
	white = L.mat("gate", "white")
	red = L.mat("disc", "brick")
	iron = L.mat("iron", IRON)
	lamp_red = L.mat("lamp_red_noline", "brick", emission="brick", emission_strength=1.2)
	snow = L.mat("snow")
	parts = [bx("heel", 0.0, 0.12, -0.05, 0.05, 0.08, GATE_H, white, bevel=0.025)]
	parts.append(bx("toe", GATE_LEN - 0.09, GATE_LEN, -0.04, 0.04, 0.12, GATE_H - 0.1, white, bevel=0.02))
	parts.append(L.prism("top", [(0.1, GATE_H - 0.14), (GATE_LEN, GATE_H - 0.2), (GATE_LEN, GATE_H - 0.1), (0.1, GATE_H)], 0.08,
		0.0, white, bevel=0.02))
	for z in (0.12, 0.6):
		parts.append(bx("rail%d" % int(z * 100), 0.1, GATE_LEN, -0.035, 0.035, z, z + 0.09, white, bevel=0.018))
	n = 10
	for i in range(n):
		x = 0.3 + i * (GATE_LEN - 0.45) / (n - 1)
		ztop = GATE_H - 0.14 - 0.06 * x / GATE_LEN
		parts.append(bx("pale%d" % i, x - 0.025, x + 0.025, -0.02, 0.02, 0.14, ztop, white, bevel=0.01))
	ln = math.hypot(1.6, 0.95)
	brace = bx("brace", 0, ln, -0.045, 0.045, -0.04, 0.04, white, bevel=0.012)
	xform([brace], Matrix.Translation((0.12, 0, 0.2)) @ Matrix.Rotation(math.atan2(0.95, 1.6), 4, "Y").inverted())
	parts.append(brace)
	dx = GATE_LEN / 2
	dz = 0.72
	for sy in (-1, 1):
		y0, y1 = sorted((sy * 0.045, sy * 0.065))
		diamond = L.prism("diamond%d" % sy, [(dx - 0.42, dz), (dx, dz - 0.42), (dx + 0.42, dz), (dx, dz + 0.42)], 0.02,
			sy * 0.055, white, bevel=0.01)
		parts.append(diamond)
		parts.append(cy("disc%d" % sy, 0.28, sy * 0.06, sy * 0.075, dx, dz, red, verts=32, bevel=0.006))
	for z in (0.25, 1.05):
		parts.append(L.cyl("hinge%d" % int(z * 100), 0.045, 0.14, (-0.02, 0, z), iron, verts=12, bevel=0.01))
		parts.append(bx("strap%d" % int(z * 100), -0.02, 0.5, -0.06, 0.06, z + 0.02, z + 0.1, iron, bevel=0.01))
	parts.append(bx("catch", GATE_LEN - 0.12, GATE_LEN + 0.02, -0.07, 0.07, 0.7, 0.8, iron, bevel=0.012))
	# Lamp on the top rail at mid-length, red both ways.
	lz = GATE_H - 0.05 + 0.03
	parts.append(bx("lampbase", dx - 0.08, dx + 0.08, -0.06, 0.06, lz - 0.04, lz, iron, bevel=0.01))
	parts.append(L.cyl("lamp", 0.09, 0.18, (dx, 0, lz), iron, verts=14, bevel=0.02))
	parts.append(L.cyl("lamptop", 0.11, 0.05, (dx, 0, lz + 0.18), iron, r2=0.03, verts=14, bevel=0.01))
	for sy in (-1, 1):
		parts.append(cy("lens%d" % sy, 0.05, sy * 0.08, sy * 0.1, dx, lz + 0.09, lamp_red, verts=14, bevel=0.004))
	parts += snow_lumps("snow", [(0.9, 0, GATE_H - 0.02, 0.5, 0.05, 0.025), (2.6, 0, GATE_H - 0.12, 0.4, 0.05, 0.025)], snow)
	L.join("crossing_gate_leaf", parts)


def crossing_gate_posts():
	"""Pair of white crossing-gate posts 0.24 square and 1.55 tall, centred at x = -1.9 and +1.9 (inner faces
	3.56 apart at x = -1.78 and +1.78), stone footings, ink caps with snow, hinge pins on the left post's
	inner face and a catch on the right. Place crossing_gate_leaf at (-1.78, 0, 0) so it closes along +X
	to the right post. Origin on the ground midway between the posts."""
	white = L.mat("post", "white")
	stone_l = L.mat("stone_light")
	iron = L.mat("iron", IRON)
	red = L.mat("band", "brick")
	snow = L.mat("snow")
	parts = []
	for s in (-1, 1):
		x = s * 1.9
		parts.append(bx("footing%d" % s, x - 0.22, x + 0.22, -0.22, 0.22, 0, 0.15, stone_l, bevel=0.03))
		parts.append(bx("post%d" % s, x - 0.12, x + 0.12, -0.12, 0.12, 0.15, 1.55, white, bevel=0.03))
		for z in (0.5, 0.9):
			parts.append(bx("band%d_%d" % (s, int(z * 10)), x - 0.125, x + 0.125, -0.125, 0.125, z, z + 0.12, red, bevel=0.012,
				segments=2))
		parts.append(lathe("cap%d" % s, [(0.17, 1.55), (0.17, 1.6), (0.1, 1.68), (0.04, 1.73), (0, 1.74)], iron, segs=4))
		parts[-1].rotation_euler = (0, 0, math.radians(45))
		parts[-1].location = (x, 0, 0)
		parts.append(ell("snow%d" % s, (x, 0, 1.69), (0.11, 0.11, 0.05), snow, segs=12, rings=6))
		parts.append(ell("footsnow%d" % s, (x, -0.15, 0.15), (0.2, 0.08, 0.03), snow, segs=12, rings=6))
	for z in (0.25, 1.05):
		parts.append(bx("pin%d" % int(z * 100), -1.8, -1.74, -0.05, 0.05, z - 0.04, z + 0.2, iron, bevel=0.01))
	parts.append(bx("catch", 1.74, 1.8, -0.08, 0.08, 0.66, 0.84, iron, bevel=0.012))
	L.join("crossing_gate_posts", parts)


# ---------------------------------------------------------------- driver

BUILDERS = {
	"station_building": station_building,
	"station_name_board": station_name_board,
	"platform_edge": platform_edge,
	"platform_ramp": platform_ramp,
	"track_section": track_section,
	"tank_engine": tank_engine,
	"carriage": carriage,
	"luggage_van": luggage_van,
	"buffer_stop": buffer_stop,
	"tunnel_mouth": tunnel_mouth,
	"coal_bunker": coal_bunker,
	"signal_post": signal_post,
	"signal_arm": signal_arm,
	"lever_frame": lever_frame,
	"signal_lever": signal_lever,
	"water_crane": water_crane,
	"crane_chain": crane_chain,
	"platform_clock": platform_clock,
	"departures_board": departures_board,
	"departures_board_cancelled": departures_board_cancelled,
	"lectern": lectern,
	"luggage_trolley": luggage_trolley,
	"suitcase": suitcase,
	"suitcase_blue": suitcase_blue,
	"suitcase_open": suitcase_open,
	"suitcase_tray": suitcase_tray,
	"suitcase_lid": suitcase_lid,
	"newspaper": newspaper,
	"sandwich": sandwich,
	"ticket": ticket,
	"ticket_roll": ticket_roll,
	"whistle": whistle,
	"crossing_gate_leaf": crossing_gate_leaf,
	"crossing_gate_posts": crossing_gate_posts,
}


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
			H.build_one(name, fn, preview)
