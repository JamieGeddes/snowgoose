"""Dev helper: builds the goose (no export) and renders quick Workbench previews.

Run: Blender -b -P tools/blender/goose_preview.py -- --out /abs/dir [--action walk --frame 5] [--views front,side,three,back]
"""

import importlib.util
import math
import os
import sys

import bpy
from mathutils import Vector

HERE = os.path.dirname(os.path.abspath(__file__))
spec = importlib.util.spec_from_file_location("goose_build", os.path.join(HERE, "goose.py"))
goose = importlib.util.module_from_spec(spec)
spec.loader.exec_module(goose)

args = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
opts = {"out": "/tmp", "action": "", "frame": "0", "views": "front,side,three", "size": "900", "dist": "1.9"}
for i in range(0, len(args) - 1, 2):
	opts[args[i].lstrip("-")] = args[i + 1]

arm = goose.build()
# --shots "walk:5,run:3" renders each action/frame; default is the rest pose
shots = [s.split(":") for s in opts.get("shots", "").split(",") if s] or [[opts["action"], opts["frame"]]]

scene = bpy.context.scene
scene.render.engine = "BLENDER_WORKBENCH"
sh = scene.display.shading
sh.light = "STUDIO"
sh.color_type = "MATERIAL"
sh.show_object_outline = True
sh.object_outline_color = (0.15, 0.13, 0.17)
sh.show_cavity = False
sh.show_shadows = False
scene.render.resolution_x = int(opts["size"])
scene.render.resolution_y = int(opts["size"])
scene.render.film_transparent = False
world = bpy.data.worlds.new("w")
scene.world = world
world.color = (0.75, 0.85, 0.92)

cam_data = bpy.data.cameras.new("cam")
cam_data.lens = 70
cam = bpy.data.objects.new("cam", cam_data)
scene.collection.objects.link(cam)
scene.camera = cam

target = Vector((0, 0.03, 0.45))
dist = float(opts["dist"])
angles = {"front": 0, "three": 40, "side": 90, "back": 180, "threeback": 140}
os.makedirs(opts["out"], exist_ok=True)
def render(action: str, frame: str) -> None:
	if action:
		arm.animation_data.action = bpy.data.actions[action]
		scene.frame_set(int(frame))
	for v in opts["views"].split(","):
		a = math.radians(angles[v])
		elev = math.radians(float(opts.get("elev", "8")))
		pos = target + Vector((math.sin(a) * math.cos(elev), math.cos(a) * math.cos(elev), math.sin(elev))) * dist
		cam.location = pos
		cam.rotation_euler = (target - pos).to_track_quat("-Z", "Y").to_euler()
		name = "%s_%s%s.png" % (action or "rest", v, ("_f" + frame) if action else "")
		scene.render.filepath = os.path.join(opts["out"], name)
		bpy.ops.render.render(write_still=True)
		print("Rendered", scene.render.filepath)


for action, frame in shots:
	render(action, frame)
