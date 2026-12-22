class_name LifetimeView
extends Control
## The breakwater's life on one chart: storms as bars along the years (red when water came
## over the crest), and under them the damage to the trunk and the head climbing storm by
## storm, the repair and breach marks, and the damage levels of Table 5.23. Shows up to now.

var life: Lifetime
var now := 0.0                 # years shown so far
var engineer := false

const PAD := Vector2(118, 28)
const BARS := 0.3              # share of the height for the storm bars


func _init() -> void:
	clip_contents = true


func show_life(l: Lifetime) -> void:
	life = l
	now = 0.0
	queue_redraw()


func _x(t: float, r: Rect2) -> float:
	return r.position.x + t / float(life.years) * r.size.x


func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), Palette.PAPER)
	if life == null:
		return
	var font := get_theme_default_font()
	var all := Rect2(PAD, size - PAD * 2.0)
	var bars := Rect2(all.position, Vector2(all.size.x, all.size.y * BARS))
	var chart := Rect2(all.position + Vector2(0, bars.size.y + 30), Vector2(all.size.x, all.size.y - bars.size.y - 30))

	# Years.
	for y in range(0, life.years + 1, 5 if life.years <= 60 else 10):
		var x := _x(y, all)
		draw_line(Vector2(x, all.position.y), Vector2(x, all.end.y), Palette.GRID, 1.0)
		var s := "year %d" % y if y == 0 else str(y)
		draw_string(font, Vector2(x - 12, all.end.y + 18), s, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Palette.MUTED)

	# Storm bars: Hs on a scale to the 1 in 500 years storm.
	var top := maxf(life.hs_for(500.0), 1.0)
	var design: Dictionary = Site.worst(life.site)
	var dy := bars.end.y - float(design.hs) / top * bars.size.y
	_dashed(Vector2(bars.position.x, dy), Vector2(bars.end.x, dy), Palette.DIM)
	draw_string(font, Vector2(4, dy + 4), "%s" % design.name, HORIZONTAL_ALIGNMENT_LEFT, PAD.x - 8, 12, Palette.DIM)
	draw_string(font, Vector2(4, bars.position.y + 4), "waves", HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Palette.MUTED)
	draw_line(Vector2(bars.position.x, bars.end.y), Vector2(bars.end.x, bars.end.y), Palette.LINE, 1.0)
	for s: Dictionary in life.storms:
		if s.t > now:
			break
		var x := _x(s.t, all)
		var h := minf(float(s.hs) / top, 1.0) * bars.size.y
		var c := Palette.BAD if s.over else (Palette.SURFACE if s.hs >= float(design.hs) * 0.8 else Palette.SEA)
		draw_line(Vector2(x, bars.end.y), Vector2(x, bars.end.y - h), c, 2.0 if s.hs >= float(design.hs) * 0.8 else 1.0)

	# Damage, on a scale to a little past failure.
	var lv := life._levels
	var most: float = lv.failure * 1.15
	var yof := func(d: float) -> float: return chart.end.y - minf(d / most, 1.0) * chart.size.y
	for k: String in ["start", "intermediate", "failure"]:
		var y: float = yof.call(lv[k])
		var c := Palette.BAD if k == "failure" else (Palette.WARN if k == "intermediate" else Palette.LINE)
		_dashed(Vector2(chart.position.x, y), Vector2(chart.end.x, y), c)
		var words: String = {start = "first damage", intermediate = "repair due", failure = "breach"}[k]
		if engineer:
			words += " %s" % String.num(lv[k], 1)
		draw_string(font, Vector2(4, y + 4), words, HORIZONTAL_ALIGNMENT_LEFT, PAD.x - 6, 12, Palette.MUTED if k == "start" else c)
	draw_string(font, Vector2(4, chart.position.y - 10), "damage", HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Palette.MUTED)
	for which in [["sd", Palette.ARMOUR_LINE, 2.0], ["sd_head", Palette.ACCENT, 1.5]]:
		var pts := PackedVector2Array([Vector2(chart.position.x, yof.call(0.0))])
		var d := 0.0
		for s: Dictionary in life.storms:
			if s.t > now:
				break
			var x := _x(s.t, all)
			pts.append(Vector2(x, yof.call(d)))
			d = s[which[0]]
			pts.append(Vector2(x, yof.call(d)))
			if s.repair:
				d = 0.0
				pts.append(Vector2(x, yof.call(0.0)))
		pts.append(Vector2(_x(minf(now, life.years), all), yof.call(d)))
		draw_polyline(pts, which[1], which[2], true)
	# Repairs (a ring) and breaches (a cross) along the bottom.
	for s: Dictionary in life.storms:
		if s.t > now:
			break
		if s.repair:
			var p := Vector2(_x(s.t, all), chart.end.y + 2)
			var c := Palette.BAD if s.failed else Palette.GOOD
			if s.failed:
				draw_line(p + Vector2(-5, -5), p + Vector2(5, 5), c, 2.0, true)
				draw_line(p + Vector2(5, -5), p + Vector2(-5, 5), c, 2.0, true)
			else:
				draw_arc(p, 5.0, 0.0, TAU, 16, c, 1.5, true)
	# Legend.
	var lx := chart.end.x - 330
	var ly := chart.position.y - 10
	for item in [[Palette.ARMOUR_LINE, "trunk"], [Palette.ACCENT, "roundhead"], [Palette.GOOD, "repaired"], [Palette.BAD, "breached, mended at once"]]:
		draw_line(Vector2(lx, ly - 4), Vector2(lx + 14, ly - 4), item[0], 2.0)
		draw_string(font, Vector2(lx + 18, ly), item[1], HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Palette.MUTED)
		lx += 18 + font.get_string_size(item[1], HORIZONTAL_ALIGNMENT_LEFT, -1, 12).x + 14
	# Now.
	if now < life.years:
		var x := _x(now, all)
		draw_line(Vector2(x, all.position.y), Vector2(x, all.end.y), Palette.ACCENT, 1.0)


func _dashed(a: Vector2, b: Vector2, c: Color) -> void:
	draw_dashed_line(a, b, Color(c, 0.8), 1.0, 6.0)
