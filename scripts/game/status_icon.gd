class_name StatusIcon
extends Control
## Outline icon for a check: a circle with a tick (good), a bang (warning) or a cross (bad).

var state := 0:
	set(v):
		state = v
		queue_redraw()


func _init(s := 0, px := 20.0) -> void:
	state = s
	custom_minimum_size = Vector2(px, px)
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func _draw() -> void:
	var c := Palette.state_color(state)
	var r := minf(size.x, size.y) / 2.0 - 1.5
	var m := size / 2.0
	draw_arc(m, r, 0.0, TAU, 32, c, 1.6, true)
	var k := r * 0.45
	match state:
		0:
			draw_polyline(PackedVector2Array([m + Vector2(-k, 0), m + Vector2(-k * 0.3, k * 0.7),
				m + Vector2(k, -k * 0.6)]), c, 1.8, true)
		1:
			draw_line(m + Vector2(0, -k), m + Vector2(0, k * 0.35), c, 1.8, true)
			draw_circle(m + Vector2(0, k * 0.85), 1.3, c)
		_:
			draw_line(m + Vector2(-k, -k) * 0.8, m + Vector2(k, k) * 0.8, c, 1.8, true)
			draw_line(m + Vector2(k, -k) * 0.8, m + Vector2(-k, k) * 0.8, c, 1.8, true)
