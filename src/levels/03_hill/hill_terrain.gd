class_name HillTerrain
extends RefCounted
## The shape of the Sledging Hill: one height function shared by the world builder (terrain
## mesh, prop placement) and the level at run time (where a sliding sledge sits on the run).
## Inside the playable rectangle the ground is purely analytic, so both always agree.
##
## Layout (1 unit = 1 m, -Z north and uphill): playable x in [-24, 24], z in [-30, 22]. A stone
## wall closes the south side at z = 22, with the market arch at x = 14 and the station arch at
## x = -14. The base (z >= 10) is flat; the slope climbs 7 m to the summit plateau (z <= -18).
## The sledge run is a packed groove straight down x = -14 from the start line to the station
## arch. Two flat terraces are cut into the slope: the snow fort and the sculptor's pitch.

const HALF_X := 24.0
const NORTH_Z := -30.0
const SOUTH_Z := 22.0
const BASE_Z := 10.0
const TOP_Z := -18.0
const TOP_H := 7.0

const MARKET_GATE := Vector3(14.0, 0.0, 22.0)
const STATION_GATE := Vector3(-14.0, 0.0, 22.0)
## Clear opening of wall_arch, and how far the walkable pocket runs beyond the wall.
const ARCH_OPEN := 2.4
const POCKET_DEPTH := 4.0

const RUN_X := -14.0
const RUN_HALF := 1.3
## The start line (just downhill of the banner) and where an ordinary slide comes to rest.
const RUN_START_Z := -18.6
const RUN_REST_Z := 17.2
## Where a sledge that bursts through the station gate ends up.
const RUN_CRASH_Z := 24.4

## Terraces: [centre x, centre z, flat radius, blend width].
const FORT := Vector2(-3.0, -6.0)
const SCULPT := Vector2(12.0, -4.0)
const TERRACES := [[-3.0, -6.0, 3.9, 3.0], [12.0, -4.0, 3.2, 3.0]]

var noise := FastNoiseLite.new()


func _init() -> void:
	noise.seed = 23
	noise.frequency = 0.05


## Height of the bare slope at this z (no terraces, no run).
static func slope(z: float) -> float:
	var t := clampf((BASE_Z - z) / (BASE_Z - TOP_Z), 0.0, 1.0)
	return TOP_H * t * t * (3.0 - 2.0 * t)


## Signed distance outside the playable rectangle (negative inside).
static func outside(x: float, z: float) -> float:
	var cz := (NORTH_Z + SOUTH_Z) * 0.5
	var hz := (SOUTH_Z - NORTH_Z) * 0.5
	var q := Vector2(absf(x) - HALF_X, absf(z - cz) - hz)
	return Vector2(maxf(q.x, 0.0), maxf(q.y, 0.0)).length() + minf(maxf(q.x, q.y), 0.0)


## 0..1: on the packed sledge run.
static func run_amount(x: float, z: float) -> float:
	if z < RUN_START_Z - 4.5 or z > SOUTH_Z + POCKET_DEPTH + 1.0:
		return 0.0
	return 1.0 - smoothstep(RUN_HALF - 0.3, RUN_HALF + 0.3, absf(x - RUN_X))


## 0..1: on a trodden path (the run, the way in from the market, the zig-zag up the hill).
func path_amount(x: float, z: float) -> float:
	var p := Vector2(x, z)
	var best := run_amount(x, z)
	var trail: Array[Vector2] = [Vector2(14, 26), Vector2(14, 18), Vector2(8, 14.5), Vector2(-3, 16.2),
		Vector2(-11.5, 15.5)]
	var climb: Array[Vector2] = [Vector2(8, 14.5), Vector2(9, 9), Vector2(3, 3), Vector2(6.5, -3.5),
		Vector2(1.5, -10), Vector2(6, -15), Vector2(4.5, -22)]
	var branch: Array[Vector2] = [Vector2(1.5, -10), Vector2(-9, -15), Vector2(-11.5, -20)]
	for line: Array[Vector2] in [trail, climb, branch]:
		for i in line.size() - 1:
			var c := Geometry2D.get_closest_point_to_segment(p, line[i], line[i + 1])
			var w := 0.75 + noise.get_noise_2d(x * 2.0, z * 2.0) * 0.25
			best = maxf(best, 1.0 - smoothstep(w * 0.6, w * 1.5, p.distance_to(c)))
	return clampf(best, 0.0, 1.0)


func height(x: float, z: float) -> float:
	var d := outside(x, z)
	# The pockets beyond the arches are dead flat.
	for g: Vector3 in [MARKET_GATE, STATION_GATE]:
		if z > SOUTH_Z - 1.0 and absf(x - g.x) < ARCH_OPEN * 0.5 + 1.0 and z < SOUTH_Z + POCKET_DEPTH + 1.5:
			return 0.0
	var h := slope(z)
	for t: Array in TERRACES:
		var dist := Vector2(x - float(t[0]), z - float(t[1])).length()
		var w := 1.0 - smoothstep(float(t[2]), float(t[2]) + float(t[3]), dist)
		h = lerpf(h, slope(float(t[1])), w)
	# The run: a shallow groove with a low bank either side.
	var dx := absf(x - RUN_X)
	if z > RUN_START_Z - 1.0:
		var along := smoothstep(RUN_START_Z - 1.0, RUN_START_Z + 2.0, z)
		h -= 0.1 * (1.0 - smoothstep(RUN_HALF - 0.4, RUN_HALF + 0.2, dx)) * along
		h += 0.16 * smoothstep(RUN_HALF, RUN_HALF + 0.5, dx) * (1.0 - smoothstep(RUN_HALF + 0.6, RUN_HALF + 1.5, dx)) \
				* along * (1.0 - smoothstep(BASE_Z - 2.0, BASE_Z + 1.0, z))
	if d <= 0.3:
		return h
	# Beyond the playable area: banked snow, rolling hills, and the fells rising to the north.
	var far := smoothstep(0.3, 8.0, d) * 0.9 + smoothstep(8.0, 45.0, d) * 5.0
	far += noise.get_noise_2d(x * 0.5 + 100.0, z * 0.5) * smoothstep(3.0, 25.0, d) * 2.0
	far += smoothstep(0.0, 45.0, NORTH_Z - z) * 11.0
	if z > SOUTH_Z:
		# The town side stays low, and the roads out of the gates level.
		far *= 0.6
		for g: Vector3 in [MARKET_GATE, STATION_GATE]:
			far *= smoothstep(1.4, 4.5, absf(x - g.x))
	return h + far


## A point on the ground.
func ground(x: float, z: float, lift := 0.0) -> Vector3:
	return Vector3(x, height(x, z) + lift, z)


## Transform of something sitting on the run at `z`, its -Z axis pointing downhill (+Z in
## the world: south), tilted to the slope.
func run_transform(z: float, lift := 0.0) -> Transform3D:
	var here := ground(RUN_X, z, lift)
	var ahead := ground(RUN_X, z + 0.5, lift)
	var fwd := (ahead - here).normalized()
	var right := fwd.cross(Vector3.UP).normalized()
	var up := right.cross(fwd).normalized()
	return Transform3D(Basis(right, up, -fwd), here)
