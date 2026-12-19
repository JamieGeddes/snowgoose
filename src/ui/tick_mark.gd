class_name TickMark
extends Control
## A hand-drawn tick that can draw itself: tween `progress` from 0 to 1.

@export var ink := Color("26222B")
@export var line_width := 7.0
var progress := 1.0:
	set(v):
		progress = v
		queue_redraw()


## Polyline for a tick inside `rect`, cut off at `t` (0..1) of its length.
static func points(rect: Rect2, t: float) -> PackedVector2Array:
	var p0 := rect.position + rect.size * Vector2(0.10, 0.52)
	var p1 := rect.position + rect.size * Vector2(0.38, 0.82)
	var p2 := rect.position + rect.size * Vector2(0.95, 0.12)
	var l1 := p0.distance_to(p1)
	var l2 := p1.distance_to(p2)
	var target := (l1 + l2) * clampf(t, 0.0, 1.0)
	var out := PackedVector2Array([p0])
	if target <= 0.0:
		return out
	if target <= l1:
		out.append(p0.lerp(p1, target / l1))
	else:
		out.append(p1)
		out.append(p1.lerp(p2, (target - l1) / l2))
	return out


func _draw() -> void:
	var pts := points(Rect2(Vector2.ZERO, size), progress)
	if pts.size() > 1:
		draw_polyline(pts, ink, line_width, true)
		for p in pts:
			draw_circle(p, line_width * 0.5, ink)
