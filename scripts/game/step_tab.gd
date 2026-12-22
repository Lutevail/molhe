class_name StepTab
extends Button
## A page tab that is also a step of the job: its number, its name and a small outline mark
## for how that step stands (none, done, needs a look, blocked).

const NONE := -1

var state := NONE:
	set(v):
		if v != state:
			state = v
			queue_redraw()


func _init(number: int, title: String) -> void:
	# Trailing spaces leave room for the mark.
	text = "%d  %s     " % [number, title] if number > 0 else title
	toggle_mode = true
	focus_mode = Control.FOCUS_NONE
	custom_minimum_size.y = 36
	tooltip_text = "Key %d" % number if number > 0 else ""


func _draw() -> void:
	if state == NONE:
		return
	# Room for the mark: the theme's right margin plus a little.
	var r := 6.0
	var c := Vector2(size.x - 12.0, size.y / 2.0)
	var col := Palette.state_color(state)
	draw_arc(c, r, 0.0, TAU, 20, col, 1.4, true)
	var k := r * 0.5
	match state:
		0:
			draw_polyline(PackedVector2Array([c + Vector2(-k, 0), c + Vector2(-k * 0.3, k * 0.7), c + Vector2(k, -k * 0.6)]), col, 1.5, true)
		1:
			draw_line(c + Vector2(0, -k), c + Vector2(0, k * 0.3), col, 1.5, true)
			draw_circle(c + Vector2(0, k * 0.85), 1.0, col)
		_:
			draw_line(c + Vector2(-k, -k) * 0.8, c + Vector2(k, k) * 0.8, col, 1.5, true)
			draw_line(c + Vector2(k, -k) * 0.8, c + Vector2(-k, k) * 0.8, col, 1.5, true)
