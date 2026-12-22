class_name Stars
extends Control
## Outline stars: earned ones bright and bold, the rest faint. A newly won star pops.

const POP := 0.45   # seconds a new star takes to settle

var earned: Array = [false, false, false]:
	set(v):
		for i in v.size():
			if v[i] and i < earned.size() and not earned[i] and is_inside_tree():
				_pop[i] = POP + i * 0.15   # one after another
		earned = v
		set_process(_pop.any(func(t: float) -> bool: return t > 0.0))
		queue_redraw()
var _pop: Array = []


func _init(px := 28.0, count := 3) -> void:
	custom_minimum_size = Vector2(px * count + 6.0 * (count - 1), px)
	_pop.resize(count)
	_pop.fill(0.0)
	var none := []
	none.resize(count)
	none.fill(false)
	earned = none
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func _process(delta: float) -> void:
	var busy := false
	for i in _pop.size():
		_pop[i] = maxf(0.0, _pop[i] - delta)
		busy = busy or _pop[i] > 0.0
	set_process(busy)
	queue_redraw()


func _draw() -> void:
	var px := size.y
	for i in earned.size():
		var c := Vector2(px / 2.0 + i * (px + 6.0), px / 2.0)
		var t: float = clampf(float(_pop[i]) / POP, 0.0, 1.0)   # 1 at the start of the pop, 0 when settled
		var grow := 1.0 + 0.6 * sin(t * PI) if earned[i] else 1.0
		var pts := PackedVector2Array()
		for k in 11:
			var r := px * (0.48 if k % 2 == 0 else 0.2) * grow
			var a := -PI / 2.0 + k * PI / 5.0 + t * 0.8
			pts.append(c + Vector2(cos(a), sin(a)) * r)
		if earned[i]:
			draw_polyline(pts, Palette.WARN, 2.2, true)
		else:
			draw_polyline(pts, Palette.LINE, 1.4, true)
