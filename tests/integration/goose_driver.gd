class_name GooseDriver
extends RefCounted
## Drives the real goose in a loaded level by pressing the same input actions a player
## would (move_*, run, sneak, grab, honk), steering along the level's navmesh. Movement is
## camera-relative exactly as in play, so the driver converts world directions to stick
## values through the active camera each frame. Used by the playthrough tests.

var goose: Goose
var tree: SceneTree
## Printed progress, handy when a run fails.
var verbose := false

var _frame := 0


func _init(p_goose: Goose) -> void:
	goose = p_goose
	tree = p_goose.get_tree()


func wait_frames(n: int) -> void:
	for i in n:
		await tree.physics_frame
		_frame += 1


func wait_seconds(s: float) -> void:
	await wait_frames(int(ceil(s * Engine.physics_ticks_per_second)))


## Waits until `cond` returns true or `timeout` seconds pass. Returns the final value.
func wait_until(cond: Callable, timeout: float) -> bool:
	var frames := int(timeout * Engine.physics_ticks_per_second)
	for i in frames:
		if cond.call():
			return true
		await tree.physics_frame
		_frame += 1
	return cond.call()


func release_all() -> void:
	for a in [&"move_left", &"move_right", &"move_forward", &"move_back", &"run", &"sneak", &"grab", &"honk", &"flap"]:
		Input.action_release(a)


## Sets the stick so the goose heads along world direction `dir` (length = deflection 0..1).
func steer(dir: Vector3) -> void:
	var cam := goose.get_viewport().get_camera_3d()
	var b := cam.global_basis if cam else goose.global_basis
	var fwd := Vector3(-b.z.x, 0.0, -b.z.z).normalized()
	var right := Vector3(b.x.x, 0.0, b.x.z).normalized()
	var flat := Vector3(dir.x, 0.0, dir.z)
	var x := flat.dot(right)
	var y := -flat.dot(fwd)
	_axis(&"move_right", &"move_left", x)
	_axis(&"move_back", &"move_forward", y)


func _axis(pos: StringName, neg: StringName, v: float) -> void:
	if v > 0.0:
		Input.action_press(pos, minf(v, 1.0))
		Input.action_release(neg)
	elif v < 0.0:
		Input.action_press(neg, minf(-v, 1.0))
		Input.action_release(pos)
	else:
		Input.action_release(pos)
		Input.action_release(neg)


func set_gait(run: bool, sneak: bool) -> void:
	if run:
		Input.action_press(&"run")
	else:
		Input.action_release(&"run")
	if sneak:
		Input.action_press(&"sneak")
	else:
		Input.action_release(&"sneak")


func _path_to(target: Vector3) -> PackedVector3Array:
	var map := goose.get_world_3d().navigation_map
	return NavigationServer3D.map_get_path(map, goose.global_position, target, true)


## The path corner to head for: the end of the path segment the goose is closest to (so a
## path that starts behind the goose never pulls it backwards), skipping corners underfoot.
func _next_corner(path: PackedVector3Array, pos: Vector3, target: Vector3) -> Vector3:
	if path.size() < 2:
		return target
	var p2 := Vector2(pos.x, pos.z)
	var best := 0
	var best_d := INF
	for i in path.size() - 1:
		var a := Vector2(path[i].x, path[i].z)
		var b := Vector2(path[i + 1].x, path[i + 1].z)
		var ab := b - a
		var t := clampf((p2 - a).dot(ab) / maxf(ab.length_squared(), 1e-6), 0.0, 1.0)
		var dist := p2.distance_to(a + ab * t)
		if dist < best_d:
			best_d = dist
			best = i
	for j in range(best + 1, path.size()):
		if flat_distance(path[j], pos) > 0.3:
			return path[j]
	return target


func flat_distance(a: Vector3, b: Vector3) -> float:
	return Vector2(a.x - b.x, a.z - b.z).length()


## Walks to `target` along the navmesh. Options: run, sneak, tolerance (m), timeout (s),
## until (Callable: stop early when it returns true). Returns true on arrival.
func go_to(target: Vector3, opts := {}) -> bool:
	var run: bool = opts.get("run", false)
	var sneak: bool = opts.get("sneak", false)
	var tol: float = opts.get("tolerance", 0.4)
	var timeout: float = opts.get("timeout", 40.0)
	var until: Callable = opts.get("until", Callable())
	set_gait(run, sneak)
	var frames := int(timeout * Engine.physics_ticks_per_second)
	var path := PackedVector3Array()
	var ok := false
	var stuck_ref := goose.global_position
	var stuck_frames := 0
	for i in frames:
		if until.is_valid() and until.call():
			ok = true
			break
		var pos := goose.global_position
		if flat_distance(pos, target) <= tol:
			ok = true
			break
		if i % 15 == 0:
			path = _path_to(target)
		var next := _next_corner(path, pos, target)
		var d := Vector3(next.x - pos.x, 0.0, next.z - pos.z)
		var remaining := flat_distance(pos, target)
		var deflection := 1.0 if remaining > 0.8 else clampf(remaining / 0.8, 0.45, 1.0)
		steer(d.normalized() * deflection)
		# Unstick: if barely moving for a second, wiggle sideways.
		stuck_frames = stuck_frames + 1 if pos.distance_to(stuck_ref) < 0.05 else 0
		if pos.distance_to(stuck_ref) >= 0.05:
			stuck_ref = pos
		if stuck_frames > 60:
			steer(d.normalized().rotated(Vector3.UP, PI * 0.5))
			await wait_frames(12)
			stuck_frames = 0
		await tree.physics_frame
		_frame += 1
	steer(Vector3.ZERO)
	set_gait(false, false)
	if verbose:
		print("go_to %v -> %s at %v" % [target, ok, goose.global_position])
	return ok


## Turns on the spot to face `point` using small stick deflections.
func face(point: Vector3, max_frames := 60) -> void:
	for i in max_frames:
		var to := point - goose.global_position
		to.y = 0.0
		var fwd := -goose.global_basis.z
		if to.length() < 0.01 or fwd.angle_to(to.normalized()) < 0.12:
			break
		steer(to.normalized() * 0.3)
		await tree.physics_frame
		_frame += 1
	steer(Vector3.ZERO)
	await wait_frames(6)


func tap(action: StringName) -> void:
	Input.action_press(action)
	await tree.physics_frame
	_frame += 1
	Input.action_release(action)
	await tree.physics_frame
	_frame += 1


## The node the goose would grab or use right now (same targeting code as play).
func current_target() -> Node3D:
	return goose.get(&"_target") as Node3D


## Gets the goose's beak onto `node` (an Item or Interactable) and presses grab.
## Returns true once the goose holds the item / the interaction fired (checked by `done`).
func grab(node: Node3D, done: Callable, opts := {}) -> bool:
	var attempts: int = opts.get("attempts", 4)
	for attempt in attempts:
		if done.call():
			return true
		var p := node.global_position
		var offset_dir := Vector3(goose.global_position.x - p.x, 0.0, goose.global_position.z - p.z)
		if offset_dir.length() < 0.05:
			offset_dir = Vector3.BACK
		var stand := p + offset_dir.normalized() * float(opts.get("stand", 0.45))
		await go_to(stand, {sneak = opts.get("sneak", false), run = opts.get("run", false), tolerance = 0.12, timeout = 15.0,
			until = func() -> bool: return current_target() == node})
		set_gait(false, opts.get("sneak", false))
		await face(p)
		var sneak: bool = opts.get("sneak", false)
		set_gait(false, sneak)
		if current_target() != node:
			# Creep forward a little until it is in reach.
			for i in 40:
				if current_target() == node:
					break
				steer((p - goose.global_position).normalized() * 0.35)
				await tree.physics_frame
			steer(Vector3.ZERO)
		if current_target() == node:
			await tap(&"grab")
			await wait_until(done, 0.7)
			# Stay low while backing off if sneaking (the caller's next move sets the gait).
			if done.call():
				return true
		set_gait(false, false)
		if verbose:
			print("grab attempt %d on %s failed (target %s)" % [attempt, node.name, current_target()])
	return done.call()


func drop() -> void:
	if goose.held_item != null:
		await tap(&"grab")
		await wait_frames(4)
