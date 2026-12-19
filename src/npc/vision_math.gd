class_name VisionMath
extends RefCounted
## Pure perception maths. Line of sight (raycasts) is done by the Perception node.


## Range at which the goose can be seen, shortened when it sneaks.
static func effective_range(base_range: float, sneaking: bool, sneak_multiplier: float) -> float:
	return base_range * (sneak_multiplier if sneaking else 1.0)


## True if `target` is within `view_range` and inside the horizontal cone of `fov_deg`
## around `forward`. Height differences are ignored for the angle test.
static func in_cone(eye: Vector3, forward: Vector3, target: Vector3, fov_deg: float, view_range: float) -> bool:
	var to := target - eye
	if to.length() > view_range:
		return false
	var flat_to := Vector2(to.x, to.z)
	var flat_fwd := Vector2(forward.x, forward.z)
	if flat_to.length_squared() < 0.0001:
		return true
	if flat_fwd.length_squared() < 0.0001:
		return false
	var angle := absf(rad_to_deg(flat_fwd.angle_to(flat_to)))
	return angle <= fov_deg * 0.5


## Peripheral awareness: very close targets are noticed whatever the facing, unless sneaking.
static func within_peripheral(eye: Vector3, target: Vector3, radius: float, sneaking: bool) -> bool:
	if sneaking:
		return false
	var d := Vector2(target.x - eye.x, target.z - eye.z).length()
	return d <= radius


## Combined test (without line of sight).
static func could_see(eye: Vector3, forward: Vector3, target: Vector3, fov_deg: float, base_range: float,
		sneaking: bool, sneak_multiplier: float, peripheral_radius: float) -> bool:
	if within_peripheral(eye, target, peripheral_radius, sneaking):
		return true
	return in_cone(eye, forward, target, fov_deg, effective_range(base_range, sneaking, sneak_multiplier))


## A honk of `loudness` (1 = normal) is heard within hearing_range * loudness.
static func can_hear(listener: Vector3, source: Vector3, loudness: float, hearing_range: float) -> bool:
	return listener.distance_to(source) <= hearing_range * maxf(loudness, 0.0)
