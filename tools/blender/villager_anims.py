"""Shared villager animation set, authored as semantic poses and baked per frame.

Poses are dictionaries of semantic channels (degrees / metres), e.g. `leg_fwd_r` (thigh swing
forward), `knee_l` (bend), `arm_out_r` (raise sideways), `bend` (upper body forward), `turn`
(head left). `to_bones` converts them to bone rotations, so every character with the shared
skeleton gets the same motion. With `ground` = 1 the hips height is solved each frame so the
lower foot touches the floor; `hz` then adds on top (jumps, bounces).

Looping actions are pure functions of phase, so first and last frames match exactly.
"""

import math
from dataclasses import dataclass

from mathutils import Euler

FPS = 30

BONES = ["root", "hips", "spine", "chest", "neck", "head", "head_top",
		 "upper_arm_r", "forearm_r", "hand_r", "grip_r", "upper_arm_l", "forearm_l", "hand_l", "grip_l",
		 "thigh_r", "shin_r", "foot_r", "thigh_l", "shin_l", "foot_l"]

LOOPING = ["idle", "walk", "run", "sit", "shoo", "carry_walk", "look_around", "skate"]


@dataclass
class Ctx:
	hip_z: float
	hip_x: float
	thigh: float
	shin: float
	ankle_h: float
	leg_r: float
	hem_drop: float
	sole: float = 0.0


def P(**kw):
	return dict(kw)


def mix(a, b, t):
	keys = set(a) | set(b)
	return {k: a.get(k, 0.0) + (b.get(k, 0.0) - a.get(k, 0.0)) * t for k in keys}


def add(a, b):
	keys = set(a) | set(b)
	return {k: a.get(k, 0.0) + b.get(k, 0.0) for k in keys}


def ease(t, kind="io"):
	if kind == "lin":
		return t
	if kind == "i":
		return t * t
	if kind == "o":
		return 1 - (1 - t) * (1 - t)
	if kind == "back":  # overshoot then settle
		c = 1.7
		return 1 + (c + 1) * (t - 1) ** 3 + c * (t - 1) ** 2
	return t * t * (3 - 2 * t)


def keyed(keys):
	"""keys: [(frame, pose, ease_into_this_key)], returns pose_at(frame)."""
	def at(f):
		if f <= keys[0][0]:
			return dict(keys[0][1])
		for (f0, p0, _), (f1, p1, e) in zip(keys, keys[1:]):
			if f <= f1:
				t = (f - f0) / (f1 - f0)
				return mix(p0, p1, ease(t, e))
		return dict(keys[-1][1])
	return at


# --- conversion ------------------------------------------------------------------------------
def g(p, k):
	return p.get(k, 0.0)


def leg_drop(ctx, p, side):
	"""Vertical distance from hip joint to ankle for the posed leg."""
	fwd = math.radians(g(p, "leg_fwd_" + side))
	knee = math.radians(g(p, "knee_" + side))
	out = math.radians(g(p, "leg_out_" + side))
	return (ctx.thigh * math.cos(fwd) + ctx.shin * math.cos(fwd - knee)) * math.cos(out)


def solve_hz(ctx, p):
	sx = {"r": 1, "l": -1}
	side_tilt = math.radians(g(p, "hip_side"))
	best = -10.0
	for s in ("r", "l"):
		joint = ctx.hip_z - sx[s] * ctx.hip_x * math.sin(side_tilt)
		need = ctx.ankle_h + leg_drop(ctx, p, s) - joint  # hz that puts this ankle on its rest height
		best = max(best, need)
	return best


def plant(ctx, p, side):
	"""Set knee_<side> so that foot reaches the floor for the hips height the pose solves to."""
	sx = 1 if side == "r" else -1
	hz = g(p, "hz") + g(p, "ground") * solve_hz(ctx, p)
	joint = ctx.hip_z - sx * ctx.hip_x * math.sin(math.radians(g(p, "hip_side")))
	target = joint + hz - ctx.ankle_h
	best, best_err = 0.0, 1e9
	for k in range(0, 161):
		p["knee_" + side] = float(k)
		err = abs(leg_drop(ctx, p, side) - target)
		if err < best_err - 1e-6:
			best, best_err = float(k), err
	p["knee_" + side] = best
	return p


def keep_above_floor(ctx, p):
	"""Bend any knee whose foot would sink below the floor so it rests on it instead."""
	hz = g(p, "hz") + g(p, "ground") * solve_hz(ctx, p)
	for side, sx in (("r", 1), ("l", -1)):
		joint = ctx.hip_z - sx * ctx.hip_x * math.sin(math.radians(g(p, "hip_side")))
		if leg_drop(ctx, p, side) > joint + hz - ctx.ankle_h + 1e-4:
			plant(ctx, p, side)
	return p


def to_bones(ctx, p):
	"""Semantic pose -> {bone: (euler_deg_xyz, location or None)}."""
	out = {}
	hb, ht, hs = g(p, "hip_bend"), g(p, "hip_twist"), g(p, "hip_side")
	bend, twist, side = g(p, "bend"), g(p, "twist"), g(p, "side")
	nod, turn, tilt = g(p, "nod"), g(p, "turn"), g(p, "tilt")
	hz = g(p, "hz") + g(p, "ground") * solve_hz(ctx, p)
	hx, hy = g(p, "hx"), g(p, "hy")
	out["root"] = ((0, 0, 0), (0, 0, 0))
	# hips bone points up: local (x, y, z) = world (x, z, -y)
	out["hips"] = ((-hb, ht, -hs), (hx, hz, -hy))
	out["spine"] = ((-bend * 0.45, twist * 0.5, -side * 0.5), None)
	out["chest"] = ((-bend * 0.55, twist * 0.5, -side * 0.5), None)
	out["neck"] = ((-nod * 0.4, turn * 0.4, -tilt * 0.4), None)
	out["head"] = ((-nod * 0.6, turn * 0.6, -tilt * 0.6), None)
	out["head_top"] = ((0, 0, 0), None)
	for s, sx in (("r", 1), ("l", -1)):
		out["upper_arm_" + s] = ((g(p, "arm_fwd_" + s), sx * g(p, "arm_twist_" + s), -sx * g(p, "arm_out_" + s)), None)
		out["forearm_" + s] = ((g(p, "elbow_" + s), sx * g(p, "fore_twist_" + s), 0), None)
		out["hand_" + s] = ((g(p, "wrist_" + s), 0, -sx * g(p, "wrist_side_" + s)), None)
		out["grip_" + s] = ((0, 0, 0), None)
		out["thigh_" + s] = ((g(p, "leg_fwd_" + s) + hb, ht + sx * g(p, "leg_twist_" + s),
							  -sx * g(p, "leg_out_" + s) + hs * 0.0), None)
		out["shin_" + s] = ((-g(p, "knee_" + s), 0, 0), None)
		out["foot_" + s] = ((g(p, "foot_" + s), 0, 0), None)
	return out


# --- base poses ------------------------------------------------------------------------------
def stand(**kw):
	p = P(ground=1, elbow_r=10, elbow_l=10, arm_fwd_r=2, arm_fwd_l=2, knee_r=3, knee_l=3)
	p.update(kw)
	return p


def sym(p, **kw):
	"""Set both sides: sym(p, elbow=20) -> elbow_r, elbow_l."""
	for k, v in kw.items():
		p[k + "_r"] = v
		p[k + "_l"] = v
	return p


# --- looping actions -------------------------------------------------------------------------
def idle(ctx, f, n):
	ph = 2 * math.pi * f / n
	b = math.sin(2 * ph)          # two breaths per loop
	w = math.sin(ph)              # one weight shift per loop
	p = stand()
	p["hx"] = 0.022 * w
	p["hip_side"] = 3.0 * w
	p["side"] = -2.5 * w
	p["knee_l"] = 4 + 8 * max(0.0, w)
	p["knee_r"] = 4 + 8 * max(0.0, -w)
	p["foot_l"] = 0.5 * p["knee_l"]
	p["foot_r"] = 0.5 * p["knee_r"]
	p["bend"] = -1.5 * b + 2
	p["hz"] = 0.006 * b
	sym(p, arm_out=2 + 2.5 * b, elbow=12 + 3 * b)
	p["arm_fwd_r"] = 3 + 2 * math.sin(ph + 0.6)
	p["arm_fwd_l"] = 3 - 2 * math.sin(ph + 0.6)
	p["tilt"] = 4 * math.sin(ph + 0.9)
	p["turn"] = 5 * math.sin(ph * 1.0 + 2.0)
	p["nod"] = -1.5 * b
	return p


def gait(ctx, f, n, amp=26.0, knee_swing=55.0, lean=6.0, arm=24.0, elbow=16.0, bounce=0.02,
		 twist=7.0, carry=False):
	ph = 2 * math.pi * f / n
	s = math.sin(ph)
	c = math.cos(ph)
	p = P(ground=1)
	for side, sg in (("r", 1), ("l", -1)):
		ss, cc = sg * s, sg * c
		p["leg_fwd_" + side] = amp * ss
		swing = max(0.0, math.cos(ph if sg > 0 else ph + math.pi)) ** 1.6
		p["knee_" + side] = 5 + knee_swing * swing + 10 * max(0.0, ss) ** 2
		p["foot_" + side] = 10 * ss - 4 + 0.75 * knee_swing * swing - 4 * max(0.0, -ss)
		if not carry:
			p["arm_fwd_" + side] = -arm * ss + 3
			p["elbow_" + side] = elbow + 14 * max(0.0, -ss)
			p["arm_out_" + side] = 4
	p["hx"] = -0.018 * c
	p["hip_twist"] = twist * s
	p["twist"] = -twist * 1.7 * s
	p["hip_side"] = 3 * c
	p["side"] = -2 * c
	p["bend"] = lean + 2 * math.cos(2 * ph)
	p["hz"] = bounce * math.cos(2 * ph) + bounce
	p["nod"] = -2 * math.cos(2 * ph)
	p["turn"] = 3 * s
	if carry:
		for side, sg in (("r", 1), ("l", -1)):
			p["arm_fwd_" + side] = 32 + 3 * math.sin(2 * ph)
			p["elbow_" + side] = 58 + 4 * math.sin(2 * ph + 0.5)
			p["arm_out_" + side] = -6
			p["wrist_" + side] = 0
		p["bend"] = -7 + 2 * math.cos(2 * ph)
		p["hip_side"] = 6 * c
		p["side"] = -4 * c
	return p


def walk(ctx, f, n):
	return gait(ctx, f, n)


def run(ctx, f, n):
	ph = 2 * math.pi * f / n
	p = gait(ctx, f, n, amp=42, knee_swing=95, lean=16, arm=0, elbow=0, bounce=0.045, twist=10)
	s = math.sin(ph)
	for side, sg in (("r", 1), ("l", -1)):
		ss = sg * s
		p["arm_fwd_" + side] = -48 * ss + 8
		p["elbow_" + side] = 80 + 10 * ss
		p["arm_out_" + side] = 10
		p["wrist_" + side] = 10
	p["nod"] = -10 - 3 * math.cos(2 * ph)
	return p


def carry_walk(ctx, f, n):
	return gait(ctx, f, n, amp=20, knee_swing=40, bounce=0.022, twist=4, carry=True)


def sit(ctx, f, n):
	ph = 2 * math.pi * f / n
	b = math.sin(2 * ph)
	jig = math.sin(6 * ph)  # rod jigging
	p = P(ground=0)
	sym(p, leg_fwd=86, knee=94, foot=8, leg_out=8)
	p["leg_twist_r"] = -6
	p["leg_twist_l"] = -6
	p["hz"] = solve_hz(ctx, p)
	p["hip_bend"] = 0
	p["bend"] = 14 + 1.5 * b
	p["nod"] = 8 - 1.5 * b + 3 * math.sin(ph)
	p["turn"] = 6 * math.sin(ph + 1)
	# right hand holds the rod forward, left rests on the knee
	p["arm_fwd_r"] = 28
	p["elbow_r"] = 62 + 4 * jig
	p["wrist_r"] = -18 + 8 * jig
	p["arm_out_r"] = -4
	p["fore_twist_r"] = 30
	p["arm_fwd_l"] = 24
	p["elbow_l"] = 34
	p["arm_out_l"] = 2
	p["wrist_l"] = 10
	p["hz"] += 0.004 * b
	return p


def shoo(ctx, f, n):
	ph = 2 * math.pi * f / n
	s = math.sin(ph)
	p = stand()
	p["bend"] = 16
	p["hip_bend"] = 6
	p["nod"] = -14
	p["turn"] = 7 * math.sin(2 * ph)
	sym(p, knee=12)
	for side, sg in (("r", 1), ("l", -1)):
		ss = sg * s
		lag = sg * math.sin(ph - 0.9)
		p["arm_fwd_" + side] = 62 + 34 * ss
		p["elbow_" + side] = 42 - 24 * ss
		p["arm_out_" + side] = 16
		p["wrist_" + side] = -35 * lag
		p["fore_twist_" + side] = 40
	# stamp the right foot once per loop
	st = max(0.0, math.sin(ph)) ** 2
	p["leg_fwd_r"] = 18 * st
	p["knee_r"] = 12 + 34 * st
	p["foot_r"] = 12 * st
	p["hz"] = -0.02 * abs(math.sin(ph))
	p["side"] = 3 * s
	return p


def skate(ctx, f, n):
	ph = 2 * math.pi * f / n
	p = P(ground=1)
	p["bend"] = 26
	p["hip_bend"] = 12
	p["nod"] = -26
	for side, sg in (("r", 1), ("l", -1)):
		push = max(0.0, sg * math.sin(ph)) ** 1.5     # this leg strokes out and back
		p["leg_out_" + side] = 5 + 22 * push
		p["leg_fwd_" + side] = 12 - 24 * push
		p["knee_" + side] = 52 - 30 * push
		p["foot_" + side] = 6 - 4 * push
		p["leg_twist_" + side] = -12 * push
		p["arm_fwd_" + side] = 10 + 42 * sg * math.sin(ph + 0.5)
		p["elbow_" + side] = 24 + 14 * max(0.0, sg * math.sin(ph + 0.5))
		p["arm_out_" + side] = 14 + 10 * push
	p["hx"] = -0.06 * math.sin(ph)
	p["hip_side"] = -6 * math.sin(ph)
	# hips ride on the gliding leg; the stroking leg's knee is solved so its blade stays on the ice
	push = "r" if math.sin(ph) > 0 else "l"
	glide = "l" if push == "r" else "r"
	sx = 1 if glide == "r" else -1
	joint = ctx.hip_z - sx * ctx.hip_x * math.sin(math.radians(p["hip_side"]))
	p["ground"] = 0
	p["hz"] = ctx.ankle_h + leg_drop(ctx, p, glide) - joint
	plant(ctx, p, push)
	p["side"] = 4 * math.sin(ph)
	p["twist"] = -10 * math.sin(ph + 0.5)
	p["turn"] = 4 * math.sin(ph)
	return p


def look_around(ctx, f, n):
	base = stand()
	left = stand(turn=48, twist=20, hip_twist=4, nod=-6, tilt=-4)
	left["leg_twist_r"] = -6
	right = stand(turn=-48, twist=-20, hip_twist=-4, nod=-4, tilt=4)
	shade_eyes = dict(arm_fwd_r=20, arm_out_r=58, arm_twist_r=SHADE_TWIST, elbow_r=125, wrist_r=-20)
	mid = stand(nod=-8, **shade_eyes)
	right.update(shade_eyes)
	right_end = dict(right)
	at = keyed([
		(0, base, "io"),
		(18, left, "back"),
		(44, add(left, P(nod=-3, turn=4)), "io"),
		(58, mid, "io"),
		(76, right, "back"),
		(98, add(right_end, P(turn=-4, nod=2)), "io"),
		(112, base, "io"),
		(n, base, "io"),
	])
	return at(f)


# --- one-shot actions ------------------------------------------------------------------------
def reach_keys(ctx):
	n0 = stand()
	antic = stand(bend=-10, nod=6, knee_r=14, knee_l=14, arm_fwd_r=-28, elbow_r=55, arm_out_r=8,
				  arm_fwd_l=-8, elbow_l=20)
	reach = stand(hip_bend=34, bend=30, nod=-38, knee_r=48, knee_l=24, leg_fwd_r=26, leg_fwd_l=-14,
				  foot_r=-6, foot_l=8,
				  arm_fwd_r=10, elbow_r=8, arm_out_r=4, wrist_r=10,
				  arm_fwd_l=-12, elbow_l=30, arm_out_l=38)
	grab = add(reach, P(wrist_r=-25, elbow_r=18, arm_fwd_r=-4, bend=-3))
	return [(0, n0, "io"), (8, antic, "io"), (17, reach, "o"), (25, grab, "io"), (40, n0, "io")], 40


def startled_keys(ctx):
	n0 = stand()
	antic = stand(bend=12, nod=10, knee_r=22, knee_l=22, foot_r=10, foot_l=10, arm_out_r=-4, arm_out_l=-4,
				  elbow_r=40, elbow_l=40, arm_fwd_r=12, arm_fwd_l=12)
	jump = stand(hz=0.13, bend=-20, nod=-24, knee_r=34, knee_l=24, foot_r=-28, foot_l=-22,
				 leg_fwd_r=14, leg_fwd_l=4, leg_out_r=6, leg_out_l=6,
				 arm_out_r=78, arm_out_l=74, arm_fwd_r=30, arm_fwd_l=36, elbow_r=40, elbow_l=50,
				 wrist_r=-30, wrist_l=-30)
	land = stand(bend=16, nod=8, knee_r=40, knee_l=40, foot_r=18, foot_l=18,
				 arm_out_r=46, arm_out_l=46, arm_fwd_r=50, arm_fwd_l=50, elbow_r=60, elbow_l=60)
	wary = stand(bend=-4, nod=-4, knee_r=10, knee_l=10, arm_fwd_r=34, arm_fwd_l=34, elbow_r=78,
				 elbow_l=78, arm_out_r=12, arm_out_l=12, wrist_r=-20, wrist_l=-20, tilt=-6)
	end = stand(arm_fwd_r=10, arm_fwd_l=10, elbow_r=30, elbow_l=30)
	return [(0, n0, "io"), (4, antic, "io"), (9, jump, "o"), (14, land, "i"), (21, wary, "back"),
			(36, end, "io")], 36


def fallen_pose(ctx):
	p = P(ground=0, hip_bend=-24, bend=-6, nod=16, tilt=12, turn=-6,
		  leg_fwd_r=94, knee_r=10, foot_r=-10, leg_fwd_l=122, knee_l=0, foot_l=-4,
		  leg_out_r=10, leg_out_l=8,
		  arm_fwd_r=-72, arm_out_r=26, elbow_r=6, wrist_r=-50,
		  arm_fwd_l=-68, arm_out_l=24, elbow_l=8, wrist_l=-50, hy=-0.2)
	p["hz"] = seat_hz(ctx)
	plant(ctx, p, "l")
	p["foot_l"] = -(p["leg_fwd_l"] - p["knee_l"]) + 4  # sole roughly flat on the floor
	return p


def seat_hz(ctx):
	"""Hips offset that leaves the character sitting on the ground."""
	clear = max(ctx.leg_r + 0.01, ctx.hem_drop * 0.7 + 0.02)
	return clear - ctx.hip_z


def fall_keys(ctx):
	n0 = stand()
	slip = stand(leg_fwd_r=40, knee_r=6, foot_r=20, leg_fwd_l=-8, knee_l=24, hip_bend=-10, bend=-14, nod=16,
				 arm_out_r=60, arm_out_l=55, arm_fwd_r=60, arm_fwd_l=40, elbow_r=20, elbow_l=30, hy=-0.03)
	air = P(ground=0, hz=-ctx.hip_z * 0.4, hy=-0.12, hip_bend=-32, bend=-14, nod=22,
			leg_fwd_r=78, knee_r=12, leg_fwd_l=58, knee_l=30, foot_r=10, foot_l=0,
			arm_fwd_r=130, arm_out_r=60, elbow_r=30, arm_fwd_l=100, arm_out_l=70, elbow_l=40)
	impact = fallen_pose(ctx)
	impact.update(hip_bend=-26, bend=-8, nod=30, tilt=0, turn=0, arm_fwd_r=-60, arm_fwd_l=-56,
				  leg_fwd_r=100, leg_fwd_l=92, knee_l=30)
	impact["hz"] = seat_hz(ctx) - 0.01
	bounce = dict(impact)
	bounce.update(hz=seat_hz(ctx) + 0.05, leg_fwd_r=108, leg_fwd_l=112, nod=-12, hip_bend=-30,
				  arm_out_r=55, arm_out_l=50, arm_fwd_r=-30, arm_fwd_l=-25, elbow_r=30, elbow_l=30)
	for pose in (air, impact, bounce):
		keep_above_floor(ctx, pose)
	settle = fallen_pose(ctx)
	end = fallen_pose(ctx)
	return [(0, n0, "io"), (5, slip, "o"), (11, air, "lin"), (15, impact, "i"), (20, bounce, "o"),
			(26, settle, "back"), (40, end, "io")], 40


def get_up_keys(ctx):
	start = fallen_pose(ctx)
	tuck = P(ground=0, hz=seat_hz(ctx), hy=-0.17, hip_bend=8, bend=30, nod=-6,
			 leg_fwd_r=128, knee_r=0, leg_fwd_l=132, knee_l=0, leg_out_r=10, leg_out_l=10,
			 arm_fwd_r=40, arm_out_r=16, elbow_r=30, arm_fwd_l=30, arm_out_l=20, elbow_l=20)
	for sd in ("r", "l"):
		plant(ctx, tuck, sd)
		tuck["foot_" + sd] = -(tuck["leg_fwd_" + sd] - tuck["knee_" + sd]) + 4
	crouch = P(ground=1, hy=-0.08, hip_bend=40, bend=28, nod=-30,
			   leg_fwd_r=96, knee_r=126, leg_fwd_l=96, knee_l=126, foot_r=30, foot_l=30, leg_out_r=8, leg_out_l=8,
			   arm_fwd_r=40, arm_out_r=10, elbow_r=30, arm_fwd_l=40, arm_out_l=10, elbow_l=30)
	rise = stand(hy=-0.02, hip_bend=14, bend=10, nod=-8, knee_r=30, knee_l=30, leg_fwd_r=14, leg_fwd_l=14,
				 foot_r=16, foot_l=16, arm_out_r=26, arm_out_l=26, elbow_r=30, elbow_l=30)
	tall = stand(hz=0.015, bend=-6, nod=-6, arm_out_r=6, arm_out_l=6)
	dust = stand(bend=8, nod=10, arm_fwd_r=34, elbow_r=70, arm_out_r=-8, fore_twist_r=40,
				 arm_fwd_l=30, elbow_l=60, arm_out_l=-6, fore_twist_l=40)
	dust2 = add(dust, P(elbow_r=-24, elbow_l=-24, wrist_r=20, wrist_l=20))
	n0 = stand()
	return [(0, start, "io"), (10, tuck, "io"), (20, crouch, "io"), (30, rise, "io"), (36, tall, "o"),
			(41, dust, "io"), (45, dust2, "io"), (49, dust, "io"), (60, n0, "io")], 60


SHADE_TWIST = 90

LOOP_FRAMES = {"idle": 90, "walk": 30, "run": 18, "sit": 90, "shoo": 24, "carry_walk": 32,
			   "look_around": 130, "skate": 48}
LOOP_FUNCS = {"idle": idle, "walk": walk, "run": run, "sit": sit, "shoo": shoo, "carry_walk": carry_walk,
			  "look_around": look_around, "skate": skate}
ONESHOTS = {"reach": reach_keys, "startled": startled_keys, "fall": fall_keys, "get_up": get_up_keys}


# --- baking ----------------------------------------------------------------------------------
def bake(arm, name, ctx, pose_at, frames):
	import bpy
	act = bpy.data.actions.new(name)
	act.use_fake_user = True
	arm.animation_data_create()
	arm.animation_data.action = act
	pbs = arm.pose.bones
	prev = {}
	for f in range(frames + 1):
		bones = to_bones(ctx, pose_at(f))
		for b in BONES:
			rot, loc = bones[b]
			pb = pbs[b]
			pb.rotation_mode = "QUATERNION"
			q = Euler([math.radians(a) for a in rot], "XYZ").to_quaternion()
			if b in prev and prev[b].dot(q) < 0:
				q.negate()
			prev[b] = q
			pb.rotation_quaternion = q
			pb.keyframe_insert("rotation_quaternion", frame=f, group=b)
			if b in ("hips", "root"):
				pb.location = loc if loc else (0, 0, 0)
				pb.keyframe_insert("location", frame=f, group=b)
	arm.animation_data.action = None
	return act


def build_actions(arm, ctx):
	import bpy
	bpy.context.preferences.edit.keyframe_new_interpolation_type = "LINEAR"
	for name, fn in LOOP_FUNCS.items():
		n = LOOP_FRAMES[name]
		bake(arm, name, ctx, lambda f, fn=fn, n=n: fn(ctx, f % n, n), n)
	for name, kf in ONESHOTS.items():
		keys, n = kf(ctx)
		bake(arm, name, ctx, keyed(keys), n)
	arm.animation_data.action = bpy.data.actions["idle"]
