"""Level 1 environment pieces: assets/environment/*.glb.

Run: /Applications/Blender.app/Contents/MacOS/Blender -b -P tools/blender/env_nature.py [-- name ...]
Pines (3 sizes), snowbanks, rocks, reed clumps, snowy shrubs and the ice-fishing hole.
Materials named "snow" get the sparkly snow shader in Godot.
"""

import math
import os
import random
import sys

sys.path.insert(0, os.path.dirname(__file__))
import props_lib as L  # noqa: E402


def pine(height, tiers, seed, far=False):
	"""Stylised pine: stacked scalloped cones with snow lying on each tier.
	`far` makes a cheap version (fewer sides, no bevels) for the background forest."""
	verts = 16 if far else 40
	random.seed(seed)
	pine_m = L.mat("pine")
	dark = L.mat("pine_dark")
	snow = L.mat("snow")
	bark = L.mat("bark")
	trunk_h = height * 0.16
	base_r = height * 0.3
	parts = [L.cyl("trunk", height * 0.045, trunk_h + 0.4, (0, 0, 0), bark, r2=height * 0.035, verts=12,
		bevel=0.03)]
	top = height
	z0 = trunk_h
	span = top - z0
	for i in range(tiers):
		t = i / tiers
		zb = z0 + span * t * 0.82
		r = base_r * (1.0 - t * 0.72) * random.uniform(0.95, 1.05)
		h = span * (0.42 - t * 0.08) if i < tiers - 1 else top - zb
		waves = 7 + i % 2
		cone = L.cyl("tier%d" % i, r, h, (0, 0, zb), pine_m if i % 2 == 0 else dark, r2=r * 0.04, verts=verts,
			bevel=0 if far else min(0.08, r * 0.1), segments=2)
		L.ring_wave(cone, 0.12, waves, below_z=0.001)
		cone.rotation_euler = (0, 0, random.uniform(0, math.tau))
		parts.append(cone)
		# Snow frosting over the top three quarters of each tier, a touch proud of the
		# needles so it never interpenetrates, with a scalloped lower edge.
		f = 0.3
		rb = (r * (1 - f) + r * 0.04 * f) * 1.07 + 0.015
		cap = L.cyl("snow%d" % i, rb + 0.03, h * (1 - f) + 0.09, (0, 0, zb + h * f), snow, r2=r * 0.05 + 0.03,
			verts=verts, bevel=0 if far else min(0.05, r * 0.06), segments=2)
		L.ring_wave(cap, 0.1, waves + 3, below_z=0.001, outward_only=True)
		cap.rotation_euler = (0, 0, random.uniform(0, math.tau))
		parts.append(cap)
	L.join("pine", parts)
	if far:
		return
	L.collider_cyl("pine_trunk", max(0.25, base_r * 0.45), min(3.0, height), verts=8)


def snowbank(length, height, depth, seed):
	"""Long soft snow drift along X, used as a level boundary."""
	random.seed(seed)
	balls = []
	n = max(3, int(length / 1.1))
	for i in range(n):
		x = (i / (n - 1) - 0.5) * (length - depth * 0.6)
		h = height * random.uniform(0.75, 1.0) * (1.0 - 0.35 * abs(i / (n - 1) - 0.5) * 2)
		balls.append(((x, random.uniform(-0.15, 0.15) * depth, 0.0), depth * 0.55,
			(random.uniform(1.2, 1.6), 1.0, h / (depth * 0.55))))
	bank = L.blob("bank", balls, L.mat("snow"), resolution=0.2, threshold=0.6)
	# Drop the base slightly into the ground and flatten the underside.
	for v in bank.data.vertices:
		if v.co.z < 0.05:
			v.co.z = min(v.co.z, -0.05)
	bank.data.update()
	L.displace(bank, 0.06, 0.8, seed=seed)
	L.smooth(bank)
	L.collider_box("bank", (length * 0.85, depth * 0.8, height * 0.8))


def rock(size, seed, flat=0.65):
	random.seed(seed)
	stone = L.mat("stone")
	ob = L.sphere("rock", size, (0, 0, size * flat * 0.55), stone, scale=(1.0, 0.85, flat), segs=20, rings=12)
	L.displace(ob, size * 0.22, 1.4 / size, seed=seed)
	for v in ob.data.vertices:
		if v.co.z < 0.0:
			v.co.z = -0.02
	ob.data.update()
	parts = [ob]
	cap = L.sphere("rocksnow", size * 0.72, (size * 0.05, 0, size * flat * 1.05), L.mat("snow"),
		scale=(1.0, 0.85, 0.32), segs=20, rings=10)
	L.displace(cap, size * 0.08, 2.0 / size, seed=seed + 1)
	parts.append(cap)
	L.join("rock", parts)
	L.collider_box("rock", (size * 1.6, size * 1.35, size * flat * 1.2))


def reeds(seed):
	"""Clump of reeds and bulrushes on a little snow mound, about 1 m across."""
	random.seed(seed)
	stem = L.mat("reed", "#C9A55A")
	blade_m = L.mat("reed_blade", "#9DA35A")
	head = L.mat("bulrush", "#6B4A35")
	parts = [L.blob("mound", [((0, 0, 0.0), 0.45, (1.2, 1.0, 0.35))], L.mat("snow"), resolution=0.05)]
	for i in range(9):
		a = random.uniform(0, math.tau)
		r = random.uniform(0.0, 0.3)
		x, y = math.cos(a) * r, math.sin(a) * r
		h = random.uniform(0.85, 1.35)
		lx, ly = math.cos(a) * random.uniform(0.05, 0.2), math.sin(a) * random.uniform(0.05, 0.2)
		pts = [(x, y, 0.0), (x + lx * 0.3, y + ly * 0.3, h * 0.5), (x + lx, y + ly, h)]
		parts.append(L.tube_path("stem%d" % i, pts, 0.016, stem, sides=6, radii=[0.022, 0.017, 0.008]))
		if i % 2 == 0:
			parts.append(L.cyl("rush%d" % i, 0.038, 0.2, (x + lx * 0.85, y + ly * 0.85, h * 0.74), head, verts=12,
				bevel=0.016))
	# Long blade leaves arching outwards.
	for i in range(7):
		a = math.tau * i / 7 + random.uniform(-0.3, 0.3)
		d = (math.cos(a), math.sin(a))
		h = random.uniform(0.5, 0.8)
		pts = [(d[0] * 0.05, d[1] * 0.05, 0.0), (d[0] * 0.15, d[1] * 0.15, h * 0.55), (d[0] * 0.38, d[1] * 0.38, h * 0.85),
			(d[0] * 0.55, d[1] * 0.55, h * 0.7)]
		blade = L.tube_path("blade%d" % i, pts, 0.02, blade_m, sides=4, radii=[0.03, 0.026, 0.018, 0.006])
		for v in blade.data.vertices:
			# Flatten across the blade direction.
			px, py = v.co.x, v.co.y
			along = px * d[0] + py * d[1]
			side = -px * d[1] + py * d[0]
			side *= 1.0
			v.co.x = along * d[0] - side * d[1]
			v.co.y = along * d[1] + side * d[0]
		parts.append(blade)
	L.join("reeds", parts)


def shrub(seed):
	"""Round snowy shrub, 1.2 m across, for softening edges."""
	random.seed(seed)
	balls = [((random.uniform(-0.3, 0.3), random.uniform(-0.3, 0.3), random.uniform(0.25, 0.55)),
		random.uniform(0.35, 0.5)) for _ in range(5)]
	bush = L.blob("bush", balls, L.mat("pine_dark"), resolution=0.06)
	L.displace(bush, 0.05, 3.0, seed=seed)
	snow = L.blob("bushsnow", [((b[0][0] * 0.9, b[0][1] * 0.9, b[0][2] + 0.2), b[1] * 0.75, (1.0, 1.0, 0.5))
		for b in balls], L.mat("snow"), resolution=0.06)
	L.join("shrub", [bush, snow])
	L.collider_cyl("shrub", 0.5, 0.9)


def fishing_hole():
	"""Round hole in the ice with dark water, a snowy lip and a few cut ice blocks.
	Origin is the ice surface at the hole centre. Water sits just below the ice."""
	random.seed(9)
	water = L.mat("water")
	ice = L.mat("ice_block", "#CBEAF3")
	parts = [L.cyl("water", 0.42, 0.02, (0, 0, -0.012), water, verts=32, bevel=0)]
	lip = L.torus("lip", 0.48, 0.07, (0, 0, 0.0), L.mat("snow"), major_segs=40, minor_segs=10)
	for v in lip.data.vertices:
		v.co.z *= 0.5
	L.displace(lip, 0.025, 6.0, seed=3)
	parts.append(lip)
	for i, (a, d) in enumerate(((30, 0.95), (75, 1.05), (210, 1.0))):
		x, y = math.cos(math.radians(a)) * d, math.sin(math.radians(a)) * d
		parts.append(L.box("block%d" % i, (0.32, 0.22, 0.12), (x, y, 0), ice, bevel=0.03, rot=(0, 0, a + 20)))
	L.join("fishing_hole", parts)


BUILDERS = {
	"pine_small": lambda: pine(3.2, 3, 1),
	"pine_medium": lambda: pine(5.5, 4, 2),
	"pine_large": lambda: pine(8.5, 5, 3),
	"pine_far": lambda: pine(8.0, 4, 4, far=True),
	"snowbank_a": lambda: snowbank(6.0, 1.3, 2.6, 1),
	"snowbank_b": lambda: snowbank(4.0, 1.0, 2.2, 2),
	"snowbank_c": lambda: snowbank(8.0, 1.6, 3.0, 3),
	"rock_a": lambda: rock(0.6, 1),
	"rock_b": lambda: rock(1.0, 2, 0.55),
	"rock_c": lambda: rock(0.35, 3, 0.8),
	"reeds": lambda: reeds(1),
	"shrub": lambda: shrub(1),
	"fishing_hole": fishing_hole,
}

if __name__ == "__main__":
	only = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
	for name, fn in BUILDERS.items():
		if not only or name in only:
			L.build("assets/environment/%s.glb" % name, fn)
