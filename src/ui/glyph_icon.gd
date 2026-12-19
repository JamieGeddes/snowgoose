class_name GlyphIcon
extends Control
## Draws a Glyphs dictionary in code: round face button, trigger pill, stick, or keyboard key.

const ICON := 64.0

var glyph: Dictionary = {}
var icon_size := ICON


func set_glyph(g: Dictionary, size: float = ICON) -> void:
	glyph = g
	icon_size = size
	custom_minimum_size = _measure()
	queue_redraw()


func _measure() -> Vector2:
	if glyph.is_empty():
		return Vector2(icon_size, icon_size)
	var kind: String = glyph.kind
	if kind == "face" or kind == "stick":
		return Vector2(icon_size, icon_size)
	var font := get_theme_default_font()
	var w := font.get_string_size(String(glyph.label), HORIZONTAL_ALIGNMENT_LEFT, -1, int(icon_size * 0.5)).x
	return Vector2(maxf(icon_size, w + icon_size * 0.6), icon_size)


func _draw() -> void:
	if glyph.is_empty():
		return
	var sz := size
	var c := sz * 0.5
	var r := minf(sz.x, sz.y) * 0.5
	var font := get_theme_default_font()
	var fs := int(icon_size * 0.5)
	var kind: String = glyph.kind
	var label := String(glyph.label)
	var col: Color = glyph.color
	if kind == "face" or kind == "stick":
		var dark_ps: bool = glyph.style == "playstation" and glyph.symbol != ""
		var disc := Glyphs.INK if dark_ps else col
		if kind == "stick":
			disc = Glyphs.INK
		draw_circle(c + Vector2(0, 3), r - 1.0, Color(0, 0, 0, 0.25))
		draw_circle(c, r - 2.0, disc)
		draw_arc(c, r - 2.0, 0, TAU, 40, Color(1, 1, 1, 0.85), 3.0, true)
		if dark_ps:
			_symbol(String(glyph.symbol), c, r * 0.42, col)
		else:
			_centred_text(font, label, c, fs, Color.WHITE)
	elif kind == "key":
		var box := StyleBoxFlat.new()
		box.bg_color = Color("FBF3DC")
		box.set_corner_radius_all(int(icon_size * 0.22))
		box.border_color = Glyphs.INK
		box.set_border_width_all(3)
		box.border_width_bottom = 7
		draw_style_box(box, Rect2(Vector2.ZERO, sz))
		_centred_text(font, label, c + Vector2(0, -2), fs, Glyphs.INK)
	else:
		var box2 := StyleBoxFlat.new()
		box2.bg_color = Glyphs.INK
		box2.set_corner_radius_all(int(icon_size * 0.4))
		box2.border_color = Color(1, 1, 1, 0.85)
		box2.set_border_width_all(3)
		draw_style_box(box2, Rect2(Vector2.ZERO, sz))
		_centred_text(font, label, c, int(icon_size * 0.42), Color.WHITE)


func _centred_text(font: Font, text: String, c: Vector2, fs: int, col: Color) -> void:
	var ts := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs)
	var asc := font.get_ascent(fs)
	var desc := font.get_descent(fs)
	draw_string(font, Vector2(c.x - ts.x * 0.5, c.y + (asc - desc) * 0.5), text,
			HORIZONTAL_ALIGNMENT_LEFT, -1, fs, col)


func _symbol(sym: String, c: Vector2, r: float, col: Color) -> void:
	var w := 5.0
	match sym:
		"cross":
			draw_line(c + Vector2(-r, -r), c + Vector2(r, r), col, w, true)
			draw_line(c + Vector2(-r, r), c + Vector2(r, -r), col, w, true)
		"circle":
			draw_arc(c, r * 1.05, 0, TAU, 32, col, w, true)
		"square":
			draw_rect(Rect2(c - Vector2(r, r), Vector2(r, r) * 2.0), col, false, w)
		"triangle":
			var pts := PackedVector2Array([c + Vector2(0, -r * 1.1), c + Vector2(r * 1.05, r * 0.8),
					c + Vector2(-r * 1.05, r * 0.8), c + Vector2(0, -r * 1.1)])
			draw_polyline(pts, col, w, true)
