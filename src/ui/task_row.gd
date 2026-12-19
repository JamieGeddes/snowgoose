class_name TaskRow
extends Control
## One to-do line: wobbly hand-drawn checkbox, wrapped text, strike-through when done,
## and an "n/m" counter for multi-step tasks.

const INK := Color("26222B")
const FONT_SIZE := 38
const BOX := 44.0
const TEXT_X := 66.0
const COUNT_W := 110.0

var text := ""
var done := false
var progress := 0
var count := 1
var _para := TextParagraph.new()


func setup(p_text: String, p_done: bool, p_progress: int, p_count: int, width: float) -> void:
	text = p_text
	done = p_done
	progress = p_progress
	count = p_count
	var font := get_theme_default_font()
	_para = TextParagraph.new()
	var text_w := width - TEXT_X - (COUNT_W if count > 1 else 0.0)
	_para.width = text_w
	_para.add_string(text, font, FONT_SIZE)
	custom_minimum_size = Vector2(width, maxf(_para.get_size().y, BOX) + 6.0)
	queue_redraw()


func _draw() -> void:
	var col := INK if not done else Color(INK, 0.6)
	# Wobbly box.
	var b := Rect2(Vector2(3, 6), Vector2(BOX, BOX))
	var pts := PackedVector2Array([
		b.position + Vector2(1, 2), b.position + Vector2(BOX - 2, 0),
		b.position + Vector2(BOX, BOX - 3), b.position + Vector2(2, BOX),
		b.position + Vector2(1, 2), b.position + Vector2(-1, 8)])
	draw_polyline(pts, INK, 4.0, true)
	if done:
		draw_polyline(TickMark.points(Rect2(b.position + Vector2(2, -6), Vector2(BOX, BOX)), 1.0),
				Color("4C9A3F"), 8.0, true)
	var pos := Vector2(TEXT_X, 4)
	_para.draw(get_canvas_item(), pos, col)
	if done:
		var y := pos.y
		for i in _para.get_line_count():
			var ls := _para.get_line_size(i)
			var lw := _para.get_line_width(i)
			draw_line(Vector2(pos.x - 4, y + ls.y * 0.58), Vector2(pos.x + lw + 4, y + ls.y * 0.58), INK, 4.0, true)
			y += ls.y
	if count > 1:
		var font := get_theme_default_font()
		var s := "%d/%d" % [progress, count]
		var w := font.get_string_size(s, HORIZONTAL_ALIGNMENT_LEFT, -1, FONT_SIZE).x
		draw_string(font, Vector2(size.x - w, 4 + font.get_ascent(FONT_SIZE)), s,
				HORIZONTAL_ALIGNMENT_LEFT, -1, FONT_SIZE, Color("7A4B7A") if not done else col)
