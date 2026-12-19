extends GutTest

const EYE := Vector3(0, 1.6, 0)
const FWD := Vector3(0, 0, -1)


func test_in_cone_ahead_and_behind() -> void:
	assert_true(VisionMath.in_cone(EYE, FWD, Vector3(0, 0.5, -5), 110.0, 14.0))
	assert_false(VisionMath.in_cone(EYE, FWD, Vector3(0, 0.5, 5), 110.0, 14.0))


func test_in_cone_edge_angles() -> void:
	# 50 degrees off-axis is inside a 110 degree cone, 60 is outside.
	var inside := Vector3(sin(deg_to_rad(50.0)), 0, -cos(deg_to_rad(50.0))) * 5.0
	var outside := Vector3(sin(deg_to_rad(60.0)), 0, -cos(deg_to_rad(60.0))) * 5.0
	assert_true(VisionMath.in_cone(EYE, FWD, EYE + inside, 110.0, 14.0))
	assert_false(VisionMath.in_cone(EYE, FWD, EYE + outside, 110.0, 14.0))


func test_in_cone_ignores_height_for_angle() -> void:
	assert_true(VisionMath.in_cone(EYE, FWD, Vector3(0, 0, -1.0), 110.0, 14.0))


func test_range_limit() -> void:
	assert_false(VisionMath.in_cone(EYE, FWD, Vector3(0, 1.6, -15), 110.0, 14.0))


func test_sneaking_reduces_range() -> void:
	assert_almost_eq(VisionMath.effective_range(14.0, true, 0.45), 6.3, 0.001)
	assert_eq(VisionMath.effective_range(14.0, false, 0.45), 14.0)
	var target := Vector3(0, 1.6, -8)
	assert_true(VisionMath.could_see(EYE, FWD, target, 110.0, 14.0, false, 0.45, 1.8))
	assert_false(VisionMath.could_see(EYE, FWD, target, 110.0, 14.0, true, 0.45, 1.8))


func test_peripheral_only_when_not_sneaking() -> void:
	var behind := Vector3(0, 0.5, 1.0)
	assert_true(VisionMath.could_see(EYE, FWD, behind, 110.0, 14.0, false, 0.45, 1.8))
	assert_false(VisionMath.could_see(EYE, FWD, behind, 110.0, 14.0, true, 0.45, 1.8))


func test_hearing_scales_with_loudness() -> void:
	var src := Vector3(0, 0, 10)
	assert_true(VisionMath.can_hear(Vector3.ZERO, src, 1.0, 18.0))
	assert_false(VisionMath.can_hear(Vector3.ZERO, src, 0.5, 18.0))
	assert_false(VisionMath.can_hear(Vector3.ZERO, Vector3(0, 0, 19), 1.0, 18.0))
