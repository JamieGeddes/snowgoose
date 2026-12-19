"""Level 1 small items (carriable / interactable): assets/props/*.glb.

Run: /Applications/Blender.app/Contents/MacOS/Blender -b -P tools/blender/props_items.py
Items are slightly chunky so they read from a sofa on a 4K TV. No colliders here:
the Item / Interactable scenes provide their own shapes.
"""

import math
import os
import sys

sys.path.insert(0, os.path.dirname(__file__))
import props_lib as L  # noqa: E402


def stool():
	"""Fishing stool, seat top at 0.27 m."""
	wood = L.mat("wood")
	dark = L.mat("wood_dark")
	parts = [L.cyl("seat", 0.19, 0.05, (0, 0, 0.22), wood, verts=24, bevel=0.018)]
	for i in range(3):
		a = math.radians(90 + i * 120)
		x, y = math.cos(a) * 0.12, math.sin(a) * 0.12
		leg = L.cyl("leg%d" % i, 0.024, 0.25, (x * 1.2, y * 1.2, 0), dark, r2=0.02, verts=10, bevel=0.008)
		leg.rotation_euler = (math.radians(-8) * math.sin(a), math.radians(8) * math.cos(a), 0)
		parts.append(leg)
	parts.append(L.torus("brace", 0.11, 0.011, (0, 0, 0.1), dark, major_segs=24, minor_segs=8))
	L.join("stool", parts)


def fishing_rod():
	"""Rod along Godot -Z (Blender +Y). Origin = grip point at the middle of the handle,
	handle axis; the reel hangs below it."""
	rod = L.mat("rod", "plum")
	cork = L.mat("cork", "wood_light")
	metal = L.mat("metal_light")
	parts = [
		L.cyl("handle", 0.024, 0.32, (0, -0.16, 0), cork, r2=0.021, verts=14, bevel=0.008, rot=(-90, 0, 0)),
		L.cyl("blank", 0.02, 1.0, (0, 0.16, 0), rod, r2=0.01, verts=10, bevel=0.004, rot=(-90, 0, 0)),
		L.cyl("reel", 0.05, 0.04, (0.02, 0.06, -0.055), metal, verts=18, bevel=0.01, rot=(0, 90, 0)),
		L.box("reelfoot", (0.012, 0.05, 0.03), (0, 0.06, -0.03), metal, bevel=0.004),
		L.torus("tip", 0.012, 0.004, (0, 1.15, 0), metal, rot=(90, 0, 0), major_segs=10, minor_segs=6),
	]
	for i, y in enumerate((0.4, 0.7, 0.95)):
		parts.append(L.torus("guide%d" % i, 0.016, 0.004, (0, y, -0.025), metal, rot=(90, 0, 0), major_segs=10,
			minor_segs=6))
	# Bright float dangling from the tip so the rod reads at a distance.
	parts.append(L.sphere("bobber", 0.03, (0, 1.17, -0.06), L.mat("bobber", "red"), segs=12, rings=8))
	L.join("fishing_rod", parts)


def bucket(with_fish=False):
	body = L.mat("bucket", "teal")
	rim = L.mat("metal_light")
	parts = [
		L.cyl("pail", 0.15, 0.3, (0, 0, 0), body, r2=0.18, verts=28, bevel=0.012, cap_ends=True),
		L.torus("rim", 0.178, 0.012, (0, 0, 0.3), rim, major_segs=32, minor_segs=8),
		L.torus("band", 0.162, 0.008, (0, 0, 0.1), rim, major_segs=32, minor_segs=6),
		L.torus("handle", 0.17, 0.007, (0, 0, 0.3), rim, rot=(90, 0, 0), arc=180, major_segs=24, minor_segs=6),
	]
	if with_fish:
		parts.append(L.cyl("water", 0.165, 0.01, (0, 0, 0.255), L.mat("water"), verts=28, bevel=0))
		for i, (x, y, rz, tilt) in enumerate(((0.04, -0.03, 20, 55), (-0.05, 0.04, 140, 60), (0.0, 0.07, 260, 50))):
			fish_parts = _fish_parts("f%d" % i, 0.7)
			for p in fish_parts:
				p.location = (p.location[0], p.location[1], p.location[2])
			f = L.join("fish%d" % i, fish_parts)
			f.rotation_euler = (0, math.radians(-tilt), math.radians(rz))
			f.location = (x, y, 0.25)
			parts.append(f)
	L.join("bucket_fish" if with_fish else "bucket", parts)


def _fish_parts(prefix, s=1.0):
	"""Fish along +X, nose at +X, centred on its belly line."""
	body = L.mat("fish")
	belly = L.mat("fish_belly")
	fin = L.mat("fin", "teal")
	eye = L.mat("eye", "ink")
	parts = [
		L.sphere(prefix + "body", 0.16 * s, (0, 0, 0.055 * s), body, scale=(1.0, 0.32, 0.36), segs=24, rings=12),
		L.sphere(prefix + "belly", 0.13 * s, (0.01 * s, 0, 0.042 * s), belly, scale=(1.0, 0.3, 0.26), segs=20, rings=10),
		L.cyl(prefix + "tail", 0.075 * s, 0.012 * s, (-0.2 * s, 0.006 * s, 0.055 * s), fin, r2=0.075 * s, verts=3,
			bevel=0.004, rot=(90, 0, 180)),
		L.cyl(prefix + "dorsal", 0.045 * s, 0.01 * s, (0.0, 0.005 * s, 0.11 * s), fin, verts=3, bevel=0.003,
			rot=(90, 0, 90)),
	]
	for side in (-1, 1):
		parts.append(L.sphere(prefix + "eye%d" % side, 0.014 * s, (0.11 * s, side * 0.04 * s, 0.07 * s), eye,
			segs=10, rings=6))
	return parts


def fish():
	L.join("fish", _fish_parts("", 1.0))


def flask():
	body = L.mat("flask", "plum")
	metal = L.mat("metal_light")
	cup = L.mat("cup", "cream")
	L.join("flask", [
		L.cyl("body", 0.06, 0.24, (0, 0, 0), body, verts=24, bevel=0.015),
		L.cyl("neck", 0.05, 0.03, (0, 0, 0.235), metal, verts=24, bevel=0.006),
		L.cyl("cup", 0.062, 0.08, (0, 0, 0.26), cup, r2=0.066, verts=24, bevel=0.012),
		L.torus("band", 0.061, 0.006, (0, 0, 0.06), metal, major_segs=24, minor_segs=6),
	])


def radio():
	body = L.mat("radio", "mustard")
	grille = L.mat("grille", "wood_dark")
	dial = L.mat("dial", "cream")
	metal = L.mat("metal_light")
	parts = [
		L.box("case", (0.32, 0.13, 0.2), (0, 0, 0), body, bevel=0.03),
		L.cyl("speaker", 0.065, 0.012, (-0.07, -0.062, 0.095), grille, verts=24, bevel=0.004, rot=(90, 0, 0)),
		L.box("dialwin", (0.1, 0.012, 0.05), (0.085, -0.062, 0.115), dial, bevel=0.006, rot=(0, 0, 0)),
		L.cyl("knob1", 0.018, 0.02, (0.06, -0.06, 0.05), grille, verts=12, bevel=0.005, rot=(90, 0, 0)),
		L.cyl("knob2", 0.018, 0.02, (0.11, -0.06, 0.05), grille, verts=12, bevel=0.005, rot=(90, 0, 0)),
		L.torus("handle", 0.1, 0.012, (0, 0, 0.2), metal, rot=(90, 0, 0), arc=180, major_segs=20, minor_segs=8),
		L.cyl("aerial", 0.005, 0.32, (0.13, 0.03, 0.19), metal, verts=6, bevel=0.002, rot=(0, 25, 0)),
		L.sphere("aerialtip", 0.012, (0.13 + math.sin(math.radians(25)) * 0.32, 0.03, 0.19 + math.cos(math.radians(25)) * 0.32),
			metal, segs=8, rings=6),
	]
	for i in range(4):
		parts.append(L.box("slot%d" % i, (0.09, 0.006, 0.008), (-0.07, -0.072, 0.065 + i * 0.02), dial, bevel=0.003))
	L.join("radio", parts)


def flat_cap():
	"""Worn item. Origin = villager `head_top` (crown); brim points Godot -Z (forward).
	Band sits 0.07 m below the crown with a 0.17 m inner radius."""
	felt = L.mat("cap_felt", "#8C6A4E")
	band = L.mat("capband_felt", "#6E513C")
	crown = L.sphere("crown", 0.185, (0, 0, 0), felt, scale=(1.0, 1.07, 0.55), segs=28, rings=14)
	for v in crown.data.vertices:
		if v.co.z < 0:
			v.co.z *= 0.05
	crown.location = (0, 0.01, -0.07)
	ring = L.torus("band", 0.178, 0.014, (0, 0, -0.065), band, major_segs=32, minor_segs=8)
	for v in ring.data.vertices:
		v.co.y *= 1.06
	brim = L.sphere("brim", 0.13, (0, 0.19, -0.072), band, scale=(1.0, 0.6, 0.1), segs=24, rings=10)
	button = L.sphere("button", 0.018, (0, 0.01, 0.033), band, segs=10, rings=6)
	L.join("flat_cap", [crown, ring, brim, button])


def earmuffs():
	"""Worn item. Origin = villager `head_top` (crown). Cup centres 0.185 m below and
	+/-0.175 m to the sides; the band arcs over the crown at +0.02 m."""
	pad = L.mat("earmuff_felt", "#E58FA8")
	band = L.mat("band", "plum")
	pts = []
	for k in range(15):
		a = math.pi * k / 14
		pts.append((math.cos(a) * 0.175, 0, -0.185 + math.sin(a) * 0.205))
	parts = [L.tube_path("band", pts, 0.013, band, sides=8)]
	for side in (-1, 1):
		parts.append(L.sphere("pad%d" % side, 0.062, (side * 0.18, 0, -0.185), pad, scale=(0.55, 1.0, 1.0), segs=18,
			rings=10))
	L.join("earmuffs", parts)


def mug():
	body = L.mat("mug", "red")
	band = L.mat("mugband", "cream")
	cocoa = L.mat("cocoa")
	L.join("mug", [
		L.cyl("cup", 0.055, 0.11, (0, 0, 0), body, verts=24, bevel=0.012),
		L.cyl("drink", 0.047, 0.01, (0, 0, 0.1), cocoa, verts=24, bevel=0),
		L.torus("band", 0.0555, 0.006, (0, 0, 0.075), band, major_segs=24, minor_segs=6),
		L.torus("handle", 0.032, 0.01, (0.06, 0, 0.055), body, rot=(90, 0, 0), arc=360, major_segs=16, minor_segs=8),
	])


def marshmallow_jar():
	glass = L.mat("jar", "glass")
	lid = L.mat("lid", "mustard")
	label = L.mat("label", "cream")
	mm = L.mat("marshmallow")
	pink = L.mat("pink", "#F2B6C6")
	parts = [
		L.cyl("jar", 0.075, 0.18, (0, 0, 0), glass, verts=24, bevel=0.02),
		L.cyl("lid", 0.07, 0.035, (0, 0, 0.18), lid, verts=24, bevel=0.01),
		L.cyl("label", 0.0765, 0.07, (0, 0, 0.05), label, verts=24, bevel=0, cap_ends=False),
	]
	# Marshmallows piled on top of the lid... no: a few visible as a cheerful decal-like row on the label.
	for i, a in enumerate((-40, 0, 40)):
		x = math.sin(math.radians(a)) * 0.078
		y = -math.cos(math.radians(a)) * 0.078
		parts.append(L.box("mm%d" % i, (0.026, 0.012, 0.026), (x, y, 0.072), pink if i == 1 else mm, bevel=0.006,
			rot=(0, 0, a)))
	L.join("marshmallow_jar", parts)


def carrot():
	orange = L.mat("carrot")
	leaf = L.mat("leaf")
	body = L.cyl("root", 0.032, 0.2, (0, 0, 0), orange, r2=0.006, verts=12, bevel=0.005, rot=(0, 90, 0))
	parts = [body]
	for i in range(3):
		parts.append(L.torus("ridge%d" % i, 0.026 - i * 0.006, 0.003, (0.04 + i * 0.045, 0, 0), orange, rot=(0, 90, 0),
			major_segs=12, minor_segs=4))
	for i, a in enumerate((-30, 0, 30)):
		lf = L.sphere("leaf%d" % i, 0.05, (-0.03, 0, 0), leaf, scale=(1.0, 0.18, 0.35), segs=10, rings=6)
		lf.rotation_euler = (math.radians(a), 0, 0)
		lf.location = (-0.04, math.sin(math.radians(a)) * 0.02, math.cos(math.radians(a)) * 0.01)
		parts.append(lf)
	ob = L.join("carrot", parts)
	ob.location = (0, 0, 0.032)
	L.apply_all(ob)


def service_bell():
	brass = L.mat("brass")
	base = L.mat("bellbase", "wood_dark")
	L.join("service_bell", [
		L.cyl("base", 0.075, 0.022, (0, 0, 0), base, verts=24, bevel=0.008),
		L.sphere("dome", 0.06, (0, 0, 0.022), brass, scale=(1, 1, 0.8), segs=24, rings=12),
		L.cyl("stem", 0.006, 0.03, (0, 0, 0.065), brass, verts=8, bevel=0),
		L.sphere("button", 0.012, (0, 0, 0.098), brass, segs=10, rings=6),
	])


def hut_sign():
	"""Hanging board: OPEN (green) faces -Y/front, CLOSED (red) faces +Y. Origin at the bottom edge centre."""
	wood = L.mat("wood")
	open_m = L.mat("sign_open", "green")
	closed_m = L.mat("sign_closed", "red")
	letters = L.mat("letters_noline", "cream")
	rope = L.mat("rope")
	parts = [
		L.box("frame", (0.56, 0.05, 0.3), (0, 0, 0), wood, bevel=0.02),
		L.box("open_face", (0.5, 0.008, 0.24), (0, -0.024, 0.03), open_m, bevel=0.004),
		L.box("closed_face", (0.5, 0.008, 0.24), (0, 0.024, 0.03), closed_m, bevel=0.004),
		L.text("open_txt", "OPEN", 0.11, (0, -0.031, 0.15), letters, depth=0.005),
		L.text("closed_txt", "CLOSED", 0.085, (0, 0.031, 0.15), letters, depth=0.005, rot=(90, 0, 180)),
		L.tube_path("rope", [(-0.2, 0, 0.29), (-0.1, 0, 0.42), (0, 0, 0.45), (0.1, 0, 0.42), (0.2, 0, 0.29)], 0.008, rope,
			sides=6),
	]
	L.join("hut_sign", parts)


def key_ring():
	brass = L.mat("brass")
	fob = L.mat("fob", "red")
	metal = L.mat("metal_light")
	parts = [L.torus("ring", 0.032, 0.005, (0, 0, 0.007), metal, major_segs=20, minor_segs=6)]
	for i, (a, m) in enumerate(((-25, brass), (20, metal))):
		k = [
			L.torus("bow%d" % i, 0.018, 0.007, (0.05, 0, 0.007), m, major_segs=14, minor_segs=6),
			L.box("shaft%d" % i, (0.07, 0.01, 0.01), (0.1, 0, 0.002), m, bevel=0.003),
			L.box("bit%d" % i, (0.012, 0.022, 0.01), (0.125, 0.012, 0.002), m, bevel=0.003),
		]
		kk = L.join("key%d" % i, k)
		kk.rotation_euler = (0, 0, math.radians(a))
		parts.append(kk)
	parts.append(L.cyl("fob", 0.035, 0.016, (-0.06, 0, 0.0), fob, verts=20, bevel=0.006))
	L.join("key_ring", parts)


def padlock():
	brass = L.mat("brass")
	metal = L.mat("metal_light")
	L.join("padlock", [
		L.box("body", (0.1, 0.04, 0.085), (0, 0, 0), brass, bevel=0.015),
		L.torus("shackle", 0.033, 0.009, (0, 0, 0.085), metal, rot=(90, 0, 0), arc=180, major_segs=14, minor_segs=8),
		L.cyl("keyhole", 0.009, 0.006, (0, -0.02, 0.035), L.mat("ink"), verts=10, bevel=0, rot=(90, 0, 0)),
	])


def log():
	bark = L.mat("bark")
	end = L.mat("logend", "wood_light")
	L.join("log", [
		L.cyl("bark", 0.085, 0.5, (-0.25, 0, 0.085), bark, verts=14, bevel=0.02, rot=(0, 90, 0)),
		L.cyl("end1", 0.068, 0.012, (0.25, 0, 0.085), end, verts=14, bevel=0.004, rot=(0, 90, 0)),
		L.cyl("end2", 0.068, 0.012, (-0.262, 0, 0.085), end, verts=14, bevel=0.004, rot=(0, 90, 0)),
	])


def broom():
	handle = L.mat("wood")
	straw = L.mat("straw", "mustard")
	tie = L.mat("tie", "red")
	head = L.cyl("bristles", 0.06, 0.32, (0, 0, 0), straw, r2=0.03, verts=16, bevel=0.015)
	L.ring_wave(head, 0.12, 9, below_z=0.01)
	L.join("broom", [
		head,
		L.torus("tie", 0.036, 0.008, (0, 0, 0.26), tie, major_segs=16, minor_segs=6),
		L.cyl("handle", 0.016, 1.05, (0, 0, 0.3), handle, verts=10, bevel=0.006),
	])


def crate():
	wood = L.mat("wood")
	dark = L.mat("wood_dark")
	parts = [L.box("core", (0.5, 0.5, 0.44), (0, 0, 0.015), dark, bevel=0.01)]
	for side in (-1, 1):
		for i in range(3):
			z = 0.03 + i * 0.15
			parts.append(L.box("slat_y%d_%d" % (side, i), (0.52, 0.025, 0.12), (0, side * 0.255, z), wood, bevel=0.01))
			parts.append(L.box("slat_x%d_%d" % (side, i), (0.025, 0.52, 0.12), (side * 0.255, 0, z), wood, bevel=0.01))
	parts.append(L.box("lid", (0.54, 0.54, 0.03), (0, 0, 0.45), wood, bevel=0.012))
	L.join("crate", parts)
	L.collider_box("crate", (0.54, 0.54, 0.48))


def sledge():
	wood = L.mat("wood")
	runner = L.mat("runner", "red")
	parts = []
	for i in range(4):
		parts.append(L.box("slat%d" % i, (0.95, 0.085, 0.025), (0, -0.15 + i * 0.1, 0.2), wood, bevel=0.01))
	for side in (-1, 1):
		y = side * 0.17
		pts = [(-0.5, y, 0.05), (-0.2, y, 0.03), (0.3, y, 0.03), (0.5, y, 0.06), (0.6, y, 0.16), (0.56, y, 0.24),
			(0.48, y, 0.2)]
		parts.append(L.tube_path("runner%d" % side, pts, 0.018, runner, sides=8))
		for x in (-0.35, 0.0, 0.35):
			parts.append(L.box("strut%d%d" % (side, x * 10), (0.04, 0.03, 0.17), (x, y, 0.035), runner, bevel=0.008))
	parts.append(L.tube_path("rope", [(0.55, -0.15, 0.22), (0.75, -0.05, 0.03), (0.75, 0.05, 0.03), (0.55, 0.15, 0.22)],
		0.008, L.mat("rope"), sides=6))
	L.join("sledge", parts)


GRIPS = {
	# Hand attachment point (Blender coords) for handheld items whose origin is their base.
	# Exported as an empty node named "Grip"; frame matches the item's own axes.
	"bucket": (0, 0, 0.47),
	"bucket_fish": (0, 0, 0.47),
	"flask": (0, 0, 0.13),
	"mug": (0.09, 0, 0.055),
	"radio": (0, 0, 0.31),
	"broom": (0, 0, 1.0),
	"log": (0, 0, 0.085),
	"key_ring": (0, 0, 0.007),
	"carrot": (0, 0, 0.032),
	"fish": (0.0, 0, 0.055),
	"marshmallow_jar": (0, 0, 0.1),
	"service_bell": (0, 0, 0.05),
	"padlock": (0, 0, 0.12),
	"stool": (0, 0, 0.25),
	"crate": (0, 0, 0.25),
}


def with_grip(name, fn):
	def build():
		fn()
		if name in GRIPS:
			g = L.bpy.data.objects.new("Grip", None)
			g.location = GRIPS[name]
			L.bpy.context.scene.collection.objects.link(g)
	return build


ITEMS = {
	"stool": stool,
	"fishing_rod": fishing_rod,
	"bucket": bucket,
	"bucket_fish": lambda: bucket(True),
	"fish": fish,
	"flask": flask,
	"radio": radio,
	"flat_cap": flat_cap,
	"earmuffs": earmuffs,
	"mug": mug,
	"marshmallow_jar": marshmallow_jar,
	"carrot": carrot,
	"service_bell": service_bell,
	"hut_sign": hut_sign,
	"key_ring": key_ring,
	"padlock": padlock,
	"log": log,
	"broom": broom,
	"crate": crate,
	"sledge": sledge,
}

if __name__ == "__main__":
	only = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
	for name, fn in ITEMS.items():
		if not only or name in only:
			L.build("assets/props/%s.glb" % name, with_grip(name, fn))
