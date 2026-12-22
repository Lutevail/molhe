class_name QuarryView
extends Control
## What one blast gives: the Rosin-Rammler curve (fraction lighter than each mass, log mass
## axis) over the size bands of the piles the design needs, each with its share of the blast.

const M_MIN := 0.1       # kg
const M_MAX := 50000.0   # kg

var blast := {}
var piles := []
var split := {}
var quarry_name := ""


func show_blast(b: Dictionary, pile_list: Array, shares: Dictionary, name_: String) -> void:
	blast = b
	piles = pile_list
	split = shares
	quarry_name = name_
	queue_redraw()


func _plot() -> Rect2:
	return Rect2(Vector2(72, 56), size - Vector2(72 + 40, 56 + 56))


func _x(m: float) -> float:
	var r := _plot()
	var t := (log(m) - log(M_MIN)) / (log(M_MAX) - log(M_MIN))
	return r.position.x + clampf(t, 0.0, 1.0) * r.size.x


func _y(frac: float) -> float:
	var r := _plot()
	return r.end.y - frac * r.size.y


func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), Palette.PAPER)
	var font := get_theme_default_font()
	var r := _plot()
	draw_string(font, Vector2(r.position.x, 34), "One blast at the %s" % quarry_name,
		HORIZONTAL_ALIGNMENT_LEFT, -1, 17, Palette.TEXT)
	# Pile bands.
	for i in piles.size():
		var p: Dictionary = piles[i]
		var col := Palette.pile_color(i, piles.size())
		var x0 := _x(p.lo)
		var x1 := _x(p.hi)
		draw_rect(Rect2(x0, r.position.y, x1 - x0, r.size.y), Color(col, 0.16))
		draw_line(Vector2(x0, r.position.y), Vector2(x0, r.end.y), Color(col, 0.6), 1.0)
		draw_line(Vector2(x1, r.position.y), Vector2(x1, r.end.y), Color(col, 0.6), 1.0)
		var name_: String = Gradings.find(p.id).name
		var share := "%s: %.1f %%" % [name_, 100.0 * float(split.get(p.id, 0.0))]
		var w := font.get_string_size(share, HORIZONTAL_ALIGNMENT_LEFT, -1, 14).x
		# Labels stack downwards so narrow neighbouring bands don't overlap.
		var lx := clampf((x0 + x1) / 2.0 - w / 2.0, r.position.x, r.end.x - w)
		draw_string(font, Vector2(lx, r.position.y + 20 + 20 * i), share, HORIZONTAL_ALIGNMENT_LEFT, -1, 14, col)
	# Grid and axes.
	for frac in [0.0, 0.25, 0.5, 0.75, 1.0]:
		var y := _y(frac)
		draw_line(Vector2(r.position.x, y), Vector2(r.end.x, y), Palette.GRID_MAJOR, 1.0)
		draw_string(font, Vector2(r.position.x - 48, y + 5), "%d %%" % int(frac * 100.0),
			HORIZONTAL_ALIGNMENT_LEFT, -1, 14, Palette.MUTED)
	for tick in [[1.0, "1 kg"], [10.0, "10 kg"], [100.0, "100 kg"], [1000.0, "1 t"], [10000.0, "10 t"]]:
		var x := _x(tick[0])
		draw_line(Vector2(x, r.end.y), Vector2(x, r.end.y + 6), Palette.MUTED, 1.0)
		var w := font.get_string_size(tick[1], HORIZONTAL_ALIGNMENT_LEFT, -1, 14).x
		draw_string(font, Vector2(x - w / 2.0, r.end.y + 24), tick[1], HORIZONTAL_ALIGNMENT_LEFT, -1, 14, Palette.MUTED)
	draw_string(font, Vector2(r.end.x - 260, r.end.y + 46), "stone mass, and the share lighter than it",
		HORIZONTAL_ALIGNMENT_LEFT, -1, 14, Palette.MUTED)
	if blast.is_empty():
		return
	# The curve (Eq 3.12).
	var pts := PackedVector2Array()
	var n := 160
	for i in n + 1:
		var m := exp(log(M_MIN) + (log(M_MAX) - log(M_MIN)) * i / n)
		pts.append(Vector2(_x(m), _y(Quarry.passing(m, blast.m50, blast.n_rrm))))
	draw_polyline(pts, Palette.CURVE if blast.ok else Palette.BAD, 3.0, true)
	var mx := _x(blast.m50)
	draw_circle(Vector2(mx, _y(0.5)), 5.0, Palette.CURVE)
	draw_string(font, Vector2(mx + 10, _y(0.5) + 20), "half lighter than %s" % _mass(blast.m50),
		HORIZONTAL_ALIGNMENT_LEFT, -1, 14, Palette.TEXT)
	if not blast.ok:
		draw_string(font, Vector2(r.position.x + 12, r.end.y - 16), blast.problem,
			HORIZONTAL_ALIGNMENT_LEFT, -1, 17, Palette.BAD)


static func _mass(kg: float) -> String:
	return "%.1f t" % (kg / 1000.0) if kg >= 1000.0 else "%.0f kg" % kg
