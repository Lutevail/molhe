class_name DrawingSheet
extends Control
## A drawing sheet of the design, as an engineer's office would issue it: A3 landscape, a
## border and a title block, standard scales, levels in m above chart datum with the water
## level triangle, slopes as 1:n, dimension lines, labelled layers with leaders, hatching by
## material, thick lines for outlines and thin ones for dimensions and hatching, dashed for
## water levels and dash-dot for centre lines (ISO 128 line types). Four sheets, after the
## manual's Figs 6.2, 6.13 and 6.15 and real contract drawings (Ericeira's rebuilt breakwater,
## Costa et al. 2011 Figs 9 and 10): the general arrangement (plan), the typical cross-section,
## the roundhead's plan and its section. Drawn in mm on the sheet; wheel zooms, dragging moves.

const A3 := Vector2(420, 297)
const SCALES := [50, 100, 200, 250, 500, 1000, 1250, 2000, 2500, 5000, 10000]
const SHEETS := ["plan", "section", "head", "head_section"]
const TITLES := {plan = "General arrangement", section = "Sections A-A and B-B", head = "Roundhead",
	head_section = "Roundhead section C-C"}
const THICK := 0.5    # mm
const THIN := 0.25
const TEXT := 5.0     # mm: bigger than an office's 2.5-3.5 so it reads on screen
const SMALL := 4.0
const BOTTOM := 232.0 # mm: the band with notes, quantities and the title block starts here

var site: Dictionary
var sec: Section
var sheet := "section"
var zoom := 1.0
var pan := Vector2.ZERO
var fixed := false        # for saving: no zoom, fills the control

var _heading := ""
var _heading_scale := 100
var _k := 1.0             # px per mm
var _o := Vector2.ZERO    # px of the sheet's corner
var _drag := false


func show_design(site_: Dictionary, sec_: Section) -> void:
	site = site_
	sec = sec_
	queue_redraw()


# ---------------------------------------------------------------- sheet to screen

func _p(mm: Vector2) -> Vector2:
	return _o + mm * _k


func _w(mm: float) -> float:
	return maxf(mm * _k, 1.0)


func _line(a: Vector2, b: Vector2, w := THIN, c := Palette.INK) -> void:
	draw_line(_p(a), _p(b), c, _w(w), true)


func _poly(pts: PackedVector2Array, w := THICK, c := Palette.INK, closed := false) -> void:
	var out := PackedVector2Array()
	for q in pts:
		out.append(_p(q))
	if closed and pts.size() > 0:
		out.append(_p(pts[0]))
	if out.size() > 1:
		draw_polyline(out, c, _w(w), true)


func _dash(a: Vector2, b: Vector2, c := Palette.INK, w := THIN, dash := 3.0) -> void:
	draw_dashed_line(_p(a), _p(b), c, _w(w), dash * _k)


## Dash-dot (centre line).
func _chain(a: Vector2, b: Vector2, c := Palette.INK_SOFT) -> void:
	var d := b - a
	var n := int(d.length() / 8.0)
	for i in n:
		var s := a + d * (float(i) / n)
		_line(s, s + d / n * 0.6, THIN, c)
		_line(s + d / n * 0.75, s + d / n * 0.8, THIN, c)


func _text(at: Vector2, s: String, mm := TEXT, c := Palette.INK, align := HORIZONTAL_ALIGNMENT_LEFT, width := -1.0) -> void:
	var px := maxi(int(round(mm * _k)), 6)
	var font := get_theme_default_font()
	var w := font.get_string_size(s, HORIZONTAL_ALIGNMENT_LEFT, -1, px).x
	var p := _p(at)
	if align == HORIZONTAL_ALIGNMENT_CENTER:
		p.x -= w / 2.0
	elif align == HORIZONTAL_ALIGNMENT_RIGHT:
		p.x -= w
	draw_string(font, p, s, HORIZONTAL_ALIGNMENT_LEFT, width * _k if width > 0 else -1.0, px, c)


## Text turned to run along a direction, on clear paper.
func _text_along(at: Vector2, s: String, dir: Vector2, mm := SMALL, c := Palette.INK) -> void:
	var px := maxi(int(round(mm * _k)), 6)
	var w := _text_w(s, mm) * _k
	draw_set_transform(_p(at), dir.angle(), Vector2.ONE)
	draw_rect(Rect2(Vector2(-0.6 * _k, -mm * 0.85 * _k), Vector2(w + 1.2 * _k, mm * 1.15 * _k)), Palette.SHEET)
	draw_string(get_theme_default_font(), Vector2.ZERO, s, HORIZONTAL_ALIGNMENT_LEFT, -1, px, c)
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)


## Width of text on the sheet, mm.
func _text_w(s: String, mm: float) -> float:
	var px := maxi(int(round(mm * _k)), 6)
	return get_theme_default_font().get_string_size(s, HORIZONTAL_ALIGNMENT_LEFT, -1, px).x / _k


## The labels drawn so far on this sheet (mm), so that no two land on each other.
var _taken: Array[Rect2] = []


## A label on clear paper (lines under it hidden), its baseline at at. With avoid, moved up or
## down in steps to the nearest place that touches no label drawn before it. Returns how far
## it moved, for a leader to follow.
func _label(at: Vector2, s: String, mm := SMALL, c := Palette.INK, align := HORIZONTAL_ALIGNMENT_LEFT, avoid := true) -> Vector2:
	var w := _text_w(s, mm)
	var x0 := at.x - (w / 2.0 if align == HORIZONTAL_ALIGNMENT_CENTER else (w if align == HORIZONTAL_ALIGNMENT_RIGHT else 0.0))
	var box := Rect2(x0 - 0.8, at.y - mm * 0.85, w + 1.6, mm * 1.15)
	var off := Vector2.ZERO
	if avoid:
		for i in 13:
			var dy := mm * 1.2 * ceilf(i / 2.0) * (-1.0 if i % 2 == 1 else 1.0)
			if not _taken.any(func(t: Rect2) -> bool: return t.intersects(Rect2(box.position + Vector2(0, dy), box.size))):
				off = Vector2(0, dy)
				break
	box.position += off
	draw_rect(Rect2(_p(box.position), box.size * _k), Palette.SHEET)
	_taken.append(box)
	_text(at + off, s, mm, c, align)
	return off


# ---------------------------------------------------------------- the sheet

func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), Palette.BG if not fixed else Palette.SHEET)
	if sec == null:
		return
	var fit := minf(size.x / A3.x, size.y / A3.y) * (1.0 if fixed else 0.96)
	_k = fit * zoom
	_o = (size - A3 * _k) / 2.0 + pan
	draw_rect(Rect2(_p(Vector2.ZERO), A3 * _k), Palette.SHEET)
	# The heading and the bottom band are taken before anything else is labelled.
	_taken = [Rect2(15, 16, 95, 18), Rect2(10, BOTTOM, 400, 287 - BOTTOM)]
	_poly(PackedVector2Array([Vector2(10, 10), Vector2(410, 10), Vector2(410, 287), Vector2(10, 287)]), 0.7, Palette.INK, true)
	match sheet:
		"plan": _sheet_plan()
		"head": _sheet_head()
		"head_section": _sheet_head_section()
		_: _sheet_section()
	# The drawing's heading, on clear paper over whatever lies under it.
	var font := get_theme_default_font()
	var wide := font.get_string_size(_heading, HORIZONTAL_ALIGNMENT_LEFT, -1, maxi(int(round((TEXT + 1.0) * _k)), 6)).x / _k
	draw_rect(Rect2(_p(Vector2(15, 16)), Vector2(wide + 6.0, 18.0) * _k), Palette.SHEET)
	_text(Vector2(18, 24), _heading, TEXT + 1.0)
	_text(Vector2(18, 31), "Scale 1:%d" % _heading_scale if _heading_scale > 0 else "Scales as shown", SMALL, Palette.INK_SOFT)
	_title_block()


func _title_block() -> void:
	var x0 := 250.0
	var y0 := BOTTOM
	_line(Vector2(10, y0), Vector2(410, y0), THICK)
	_line(Vector2(x0, y0), Vector2(x0, 287), THICK)
	_line(Vector2(x0, y0 + 19), Vector2(410, y0 + 19), THIN)
	_line(Vector2(x0, y0 + 36), Vector2(410, y0 + 36), THIN)
	_line(Vector2(x0 + 80, y0 + 36), Vector2(x0 + 80, 287), THIN)
	_text(Vector2(x0 + 3, y0 + 7), "%s breakwater" % site.name, SMALL, Palette.INK_SOFT)
	_text(Vector2(x0 + 3, y0 + 15), TITLES[sheet], TEXT + 1.5)
	_text(Vector2(x0 + 3, y0 + 26), "Levels in m above chart datum (CD), sizes in m.", SMALL, Palette.INK_SOFT)
	_text(Vector2(x0 + 3, y0 + 32), "For study only, not for construction.", SMALL, Palette.INK_RED)
	_text(Vector2(x0 + 3, y0 + 43), "Drawn: Molhe", SMALL)
	_text(Vector2(x0 + 3, y0 + 50), "Date: %s" % Time.get_date_string_from_system(), SMALL)
	_text(Vector2(x0 + 83, y0 + 43), "Sheet %d of %d, A3" % [SHEETS.find(sheet) + 1, SHEETS.size()], SMALL)
	_text(Vector2(x0 + 83, y0 + 50), "Drawing MOL-%03d, rev A" % (SHEETS.find(sheet) + 1), SMALL)


## Notes in the bottom band, between the quantities and the title block, wrapped to fit.
func _notes(lines: Array, x := 136.0, width := 110.0) -> void:
	var font := get_theme_default_font()
	var px := maxi(int(round(SMALL * _k)), 6)
	var y := BOTTOM + 7.0
	_text(Vector2(x, y), "Notes", TEXT)
	y += 6.5
	for l: String in lines:
		var row := ""
		for word in l.split(" "):
			var next := word if row == "" else row + " " + word
			if font.get_string_size(next, HORIZONTAL_ALIGNMENT_LEFT, -1, px).x > width * _k and row != "":
				_text(Vector2(x, y), row, SMALL)
				y += 5.0
				row = "   " + word
			else:
				row = next
		_text(Vector2(x, y), row, SMALL)
		y += 5.5


## The smallest standard scale 1:N that fits world_m metres into mm millimetres.
static func pick_scale(world_m: Vector2, mm: Vector2) -> int:
	for n: int in SCALES:
		if world_m.x * 1000.0 / n <= mm.x and world_m.y * 1000.0 / n <= mm.y:
			return n
	return SCALES[-1]


## A scale bar: 0 to a round length, at 1:n, from at.
func _scale_bar(at: Vector2, n: int) -> void:
	var mm_per_m := 1000.0 / n
	var len_m := 10.0
	for m: float in [1.0, 2.0, 5.0, 10.0, 20.0, 25.0, 50.0, 100.0, 200.0, 250.0, 500.0]:
		if m * mm_per_m <= 60.0:
			len_m = m
	var w := len_m * mm_per_m
	for i in 4:
		var a := at + Vector2(w * i / 4.0, 0)
		var r := Rect2(_p(a), Vector2(w / 4.0, 1.5) * _k)
		if i % 2 == 0:
			draw_rect(r, Palette.INK)
		else:
			draw_rect(r, Palette.INK, false, _w(THIN))
	_text(at + Vector2(0, 6), "0", SMALL)
	_text(at + Vector2(w, 6), "%s m" % String.num(len_m), SMALL, Palette.INK, HORIZONTAL_ALIGNMENT_CENTER)
	_text(at + Vector2(w + 8, 2), "1:%d" % n, SMALL)


## Level triangle with its words, the point on y; the words to the right, or the left.
func _level(at: Vector2, words: String, c := Palette.INK, left := false) -> void:
	var s := 2.2
	var pts := PackedVector2Array([at + Vector2(-s, -s * 1.6), at + Vector2(s, -s * 1.6), at])
	_poly(pts, THIN, c, true)
	if left:
		_label(at + Vector2(-s - 1.2, -s * 0.6), words, SMALL, c, HORIZONTAL_ALIGNMENT_RIGHT)
	else:
		_label(at + Vector2(s + 1.2, -s * 0.6), words, SMALL, c)


## Dimension line between a and b, its words offset to the side, ticks at the ends.
func _dim(a: Vector2, b: Vector2, words: String, side := Vector2(0, -1.5), align := HORIZONTAL_ALIGNMENT_CENTER) -> void:
	_line(a, b, THIN)
	var d := (b - a).normalized()
	var n := Vector2(-d.y, d.x)
	for e in [a, b]:
		_line(e - (d + n) * 1.2, e + (d + n) * 1.2, THIN)
		_line(e - n * 2.0, e + n * 2.0, THIN)
	if words != "":
		_label((a + b) / 2.0 + side, words, SMALL, Palette.INK, align, false)


## A row of dimensions along y under the points xs (mm, left to right), each with its length
## in m (mm / m per mm) written over it; the narrow ones carry no words.
func _dim_chain(xs: Array, y: float, mm_per_m: float, from_y := NAN) -> void:
	for i in xs.size() - 1:
		var a := Vector2(xs[i], y)
		var b := Vector2(xs[i + 1], y)
		if b.x - a.x < 0.5:
			continue
		var words := "%.1f" % ((b.x - a.x) / mm_per_m)
		_dim(a, b, words if _text_w(words, SMALL) + 2.0 < b.x - a.x else "")
	if not is_nan(from_y):
		for x: float in xs:
			_line(Vector2(x, from_y + 1.0), Vector2(x, y + 2.0), THIN * 0.7, Palette.INK_SOFT)


## A leader: a line from the thing to the words, with a dot on the thing.
func _leader(at: Vector2, words: String, to: Vector2) -> void:
	var right := to.x >= at.x
	var off := _label(to + Vector2(5.5 if right else -5.5, 1.4), words, SMALL, Palette.INK,
		HORIZONTAL_ALIGNMENT_LEFT if right else HORIZONTAL_ALIGNMENT_RIGHT)
	draw_circle(_p(at), _w(0.6), Palette.INK)
	_line(at, to + off, THIN)
	_line(to + off, to + off + Vector2(4.5 if right else -4.5, 0), THIN)


## Leaders straight up from their things to rows above them, never crossing: words to the left
## (the sea side), the thing furthest left takes the lowest row; to the right, mirrored.
## items: [mm point, words]. row0 is the lowest row's y; rows step 7 mm up.
func _leaders_up(items: Array, row0: float, left: bool) -> void:
	items.sort_custom(func(a: Array, b: Array) -> bool: return a[0].x < b[0].x if left else a[0].x > b[0].x)
	for i in items.size():
		var at: Vector2 = items[i][0]
		var y := row0 - i * 7.0
		var tail := Vector2(at.x + (-4.0 if left else 4.0), y)
		_label(tail + Vector2(-1.0 if left else 1.0, 1.4), items[i][1], SMALL, Palette.INK,
			HORIZONTAL_ALIGNMENT_RIGHT if left else HORIZONTAL_ALIGNMENT_LEFT, false)
		draw_circle(_p(at), _w(0.6), Palette.INK)
		_line(at, Vector2(at.x, y), THIN)
		_line(Vector2(at.x, y), tail, THIN)


## Earth under a line: short slanted strokes.
func _earth(a: Vector2, b: Vector2) -> void:
	_line(a, b, THICK)
	var x := a.x
	while x < b.x:
		var y := lerpf(a.y, b.y, (x - a.x) / maxf(b.x - a.x, 1e-6))   # on a sloping bed too
		_line(Vector2(x, y), Vector2(x - 2.0, y + 2.0), THIN, Palette.INK_SOFT)
		x += 2.5


## The seabed at x (m) on a cross-section whose sea-side toe edge is at x_toe: level from there
## landward, falling at the site's bottom slope out to sea.
func _bed_at(x: float, x_toe: float) -> float:
	return sec.seabed - Overtopping.foreshore(site) * maxf(x_toe - x, 0.0)


func _sea_side() -> String:
	return "SEA SIDE, BED 1:%d" % roundi(1.0 / Overtopping.foreshore(site))


## A cross-section's seabed from x0 to x1 (m), hatched, sloping seaward of x_toe.
func _seabed(x0: float, x_toe: float, x1: float) -> void:
	if x0 < x_toe:
		_earth(_s(Vector2(x0, _bed_at(x0, x_toe))), _s(Vector2(x_toe, sec.seabed)))
	_earth(_s(Vector2(maxf(x0, x_toe), sec.seabed)), _s(Vector2(x1, sec.seabed)))


## A view's title under it, underlined, with its scale.
func _view_title(at: Vector2, words: String, scale: String) -> void:
	var w := _text_w(words, TEXT)
	_label(at, words, TEXT, Palette.INK, HORIZONTAL_ALIGNMENT_CENTER, false)
	_line(at + Vector2(-w / 2.0, 1.2), at + Vector2(w / 2.0, 1.2), THIN)
	_label(at + Vector2(0, 5.5), scale, SMALL, Palette.INK_SOFT, HORIZONTAL_ALIGNMENT_CENTER, false)


## A slope's mark as real sections draw it: a small right-angled triangle on the slope at p
## (mm), its upright leg 1 and its level leg n. side +1 for a slope rising to the right, -1
## for one falling to the right.
func _slope_mark(p: Vector2, n: float, side: float) -> void:
	var run := 10.0
	var rise := run / n
	var corner := p + Vector2(0, -rise)
	_line(p, corner, THIN)
	_line(corner, corner + Vector2(side * run, 0), THIN)
	var s := SMALL * 0.85
	_label(p + Vector2(-side * 1.2, -rise / 2.0 + s * 0.35), "1", s, Palette.INK,
		HORIZONTAL_ALIGNMENT_RIGHT if side > 0.0 else HORIZONTAL_ALIGNMENT_LEFT, false)
	_label(corner + Vector2(side * run / 2.0, -1.0), _cot(n), s, Palette.INK, HORIZONTAL_ALIGNMENT_CENTER, false)


## Layer thicknesses measured square to a slope, as on real sections: a line from outside the
## surface at p (mm) inward (a unit direction on the sheet), a tick at each layer's face. Each
## thickness ts (m, at most two) is written along the line beside its own stretch when it has
## room there; else the first outside the surface and the second past the line's inner end.
func _thick_dims(p: Vector2, inward: Vector2, ts: Array) -> void:
	var mm := SMALL * 0.85
	var words := []
	var total := 0.0
	for t: float in ts:
		words.append("%.1f" % t)
		total += t
	var roomy := true
	for i in ts.size():
		roomy = roomy and _text_w(words[i], mm) + 1.5 < float(ts[i]) * _sm
	var out := 4.0 if roomy else _text_w(words[0], mm) + 3.0
	var past := 0.0 if roomy or ts.size() < 2 else _text_w(words[1], mm) + 3.0
	var end := p + inward * total * _sm
	_line(p - inward * out, end + inward * past, THIN)
	var nrm := inward.rotated(PI / 2.0)
	var read := inward if inward.x >= 0.0 else -inward
	var up := -read.rotated(PI / 2.0)
	var d := 0.0
	for i in ts.size() + 1:
		var e := p + inward * d * _sm
		_line(e - (inward + nrm) * 1.0, e + (inward + nrm) * 1.0, THIN)
		if i < ts.size():
			var mid := p + inward * (d + float(ts[i]) / 2.0) * _sm
			if not roomy:
				mid = p - inward * (out - 0.5) / 2.0 if i == 0 else end + inward * (past - 0.5) / 2.0
			_text_along(mid - read * _text_w(words[i], mm) / 2.0 + up * 0.9, words[i], read, mm)
			d += float(ts[i])


## Words inside a layer, along it, as on real sections: on the line a-b (mm) through the
## layer's middle, the layer t mm thick, centred at the share at of the way. False when the
## layer is too thin or too short for them: the caller gives them a leader instead.
func _in_layer(a: Vector2, b: Vector2, t: float, words: String, at := 0.5) -> bool:
	var mm := minf(SMALL * 0.85, t * 0.7)
	if mm < 2.4:
		return false
	if b.x < a.x:
		var swap := a
		a = b
		b = swap
		at = 1.0 - at
	var dir := (b - a).normalized()
	var w := _text_w(words, mm)
	var length := a.distance_to(b)
	if w > length * 0.8:
		return false
	var mid := a + dir * clampf(at * length, w / 2.0 + 2.0, length - w / 2.0 - 2.0)
	_text_along(mid - dir * w / 2.0 + dir.rotated(PI / 2.0) * mm * 0.35, words, dir, mm)
	return true


## Chart datum, the level everything is measured from: a thin dash-dot line across the view
## from x0 to x1 (mm) at level 0, its mark at the right end.
func _datum(x0: float, x1: float) -> void:
	var y := _s(Vector2.ZERO).y
	_chain(Vector2(x0, y), Vector2(x1, y))
	_level(Vector2(x1 - 3.0, y), "CD 0.0", Palette.INK_SOFT)


# ---------------------------------------------------------------- sheet 2: the section

## World (x m, level m CD) to sheet mm in a frame: x0, y of level 0 and mm per m.
var _sx := 0.0
var _sy := 0.0
var _sm := 1.0


func _s(q: Vector2) -> Vector2:
	return Vector2(_sx + q.x * _sm, _sy - q.y * _sm)


func _spoly(pts: PackedVector2Array) -> PackedVector2Array:
	var out := PackedVector2Array()
	for q in pts:
		out.append(_s(q))
	return out


## Fills the band between two outlines (same bed) with a pattern: "stones" of size d m,
## "dots" for core, "concrete" (dots and aggregate), nothing for "".
func _hatch(outer: PackedVector2Array, inner: PackedVector2Array, kind: String, d: float, seed_ := 1) -> void:
	var band := PackedVector2Array(outer)
	if not inner.is_empty():
		var rev := inner.duplicate()
		rev.reverse()
		band.append_array(rev)
	var lo := band[0]
	var hi := band[0]
	for q in band:
		lo = lo.min(q)
		hi = hi.max(q)
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_
	var step := d if kind == "stones" else maxf(d, 1.2 / _sm)
	var y := lo.y + step / 2.0
	var row := 0
	while y < hi.y:
		var x := lo.x + (step / 2.0 if row % 2 == 1 else 0.0)
		while x < hi.x:
			var q := Vector2(x, y) + Vector2(rng.randf_range(-0.15, 0.15), rng.randf_range(-0.15, 0.15)) * step
			if Geometry2D.is_point_in_polygon(q, band):
				if kind == "stones":
					var r := step * 0.45 * _sm
					var pts := PackedVector2Array()
					var turn := rng.randf() * TAU
					for k in 7:
						var a := turn + k * TAU / 6.0
						pts.append(_s(q) + Vector2(cos(a), sin(a) * 0.8) * r * rng.randf_range(0.8, 1.05))
					_poly(pts, THIN * 0.8, Palette.INK)
				elif kind == "concrete" and rng.randf() < 0.22:
					# Aggregate in concrete: small triangles among the dots (BS 8888 / ISO 128-50).
					var c := _s(q)
					var turn := rng.randf() * TAU
					var tri := PackedVector2Array()
					for k in 3:
						tri.append(c + Vector2.from_angle(turn + k * TAU / 3.0) * 0.8)
					_poly(tri, THIN * 0.8, Palette.INK_SOFT, true)
				else:
					draw_circle(_p(_s(q)), _w(0.25), Palette.INK_SOFT)
			x += step
		y += step * (0.87 if kind == "stones" else 1.0)
		row += 1


## The head seen beyond a cross-section, when it isn't the trunk's own shape: the cone's sides at
## the head slope round the circle's centre shifted to the lee (m, section coordinates).
func _head_ghost() -> PackedVector2Array:
	var c := Roundhead.shift(site, sec)
	var sl := Roundhead.slope(sec)
	if c < 0.05 and sl < sec.cot + 0.01:
		return PackedVector2Array()
	var o := sec.outline()
	var mid := (o[1].x + o[2].x) / 2.0
	var hw := sec.crest_width / 2.0
	var h := sec.crest - sec.seabed
	return PackedVector2Array([Vector2(mid - hw - h * sl, sec.seabed), Vector2(mid - hw, sec.crest),
		Vector2(mid + hw + 2.0 * c, sec.crest), Vector2(mid + hw + 2.0 * c + h * sl, sec.seabed)])


## The cross-section in frame: the drawing in the upper part, two rows of dimensions under the
## seabed, the labels on leaders above it. Returns its scale.
func _section_in(frame: Rect2, labels := true) -> int:
	var o := sec.outline()
	var toe := sec.toe_outline()
	var ghost := _head_ghost()
	var x_lo := toe[0].x if not toe.is_empty() else o[0].x
	var x_hi := o[3].x
	for q in ghost:
		x_lo = minf(x_lo, q.x)
		x_hi = maxf(x_hi, q.x)
	var bed_y := frame.end.y - 24.0
	var room := Vector2(frame.size.x * 0.74, bed_y - frame.position.y - 44.0)
	var n := pick_scale(Vector2(x_hi - x_lo + 16.0, sec.top() - sec.seabed), room)
	_sm = 1000.0 / n
	_sx = frame.position.x + (frame.size.x - (x_hi - x_lo) * _sm) / 2.0 - x_lo * _sm
	_sy = bed_y + sec.seabed * _sm
	var ta := sec.armour_t()
	var tu := sec.under_t()
	var tr := sec.rear_t()
	var under_o := sec.outline(ta, tr)
	var core_o := sec.outline(ta + tu, tr + tu)
	# Seabed with earth hatching, falling out to sea from the toe's edge.
	var scour_x := toe[0].x if not toe.is_empty() else o[0].x
	_seabed(x_lo - 8.0, scour_x, x_hi + 10.0)
	var sea_bed := _bed_at(x_lo - 8.0, scour_x)
	# Sand bed: the design storm's scour hole in front of the toe, dashed thin.
	var scour_d := 0.0
	if Scour.on_sand(site):
		var hole := Scour.hole(site, sec, Site.worst(site))
		scour_d = hole.depth
		if scour_d > 0.05:
			var sp := [Vector2(scour_x - 2.0 * scour_d, _bed_at(scour_x - 2.0 * scour_d, scour_x)), Vector2(scour_x, sec.seabed - scour_d),
				Vector2(scour_x + 0.3, sec.seabed)]
			_dash(_s(sp[0]), _s(sp[1]), Palette.INK_RED, THIN, 2.0)
			_dash(_s(sp[1]), _s(sp[2]), Palette.INK_RED, THIN, 2.0)
	# The head beyond, dashed (hidden outline).
	for i in ghost.size() - 1:
		_dash(_s(ghost[i]), _s(ghost[i + 1]), Palette.INK_SOFT, THIN, 2.0)
	# Layers.
	_hatch(core_o, PackedVector2Array(), "dots", 0.0)
	if sec.under != "":
		_hatch(under_o, core_o, "stones", sec.under_dn(), 2)
	_hatch(o, under_o, "stones", sec.armour_dn(), 3)
	if not toe.is_empty():
		_hatch(toe, PackedVector2Array(), "stones", sec.toe_dn(), 4)
		_poly(_spoly(toe), THICK, Palette.INK, false)
	_poly(_spoly(core_o), THIN, Palette.INK)
	if sec.under != "":
		_poly(_spoly(under_o), THIN, Palette.INK)
	_poly(_spoly(o), THICK, Palette.INK)
	# The crown wall: concrete (dots), cut over the armour it sits in.
	var wall := sec.wall_outline()
	if not wall.is_empty():
		var fill := PackedVector2Array()
		for q in _spoly(wall):
			fill.append(_p(q))
		draw_colored_polygon(fill, Palette.SHEET)
		_hatch(wall, PackedVector2Array(), "concrete", 0.0, 5)
		_poly(_spoly(wall), THICK, Palette.INK, true)
	# Water.
	var dwl := float(site.water_level)
	var lw := dwl - float(site.tide_range)
	var front_dwl := Build.front_at(o, dwl)
	var front_lw := Build.front_at(o, lw)
	var rear_dwl := Build.rear_at(o, dwl)
	_line(_s(Vector2(x_lo - 6.0, dwl)), _s(Vector2(front_dwl, dwl)), THIN, Palette.INK_WATER)
	_dash(_s(Vector2(x_lo - 6.0, lw)), _s(Vector2(front_lw, lw)), Palette.INK_WATER)
	_line(_s(Vector2(rear_dwl, dwl)), _s(Vector2(x_hi + 9.0, dwl)), THIN, Palette.INK_WATER)
	if sec.seabed < 0.0 and sec.top() > 0.0:
		_datum(_s(Vector2(x_lo - 8.0, 0)).x, _s(Vector2(x_hi + 10.0, 0)).x)
	# Dimensions: the crest (or the berm before the wall, and the wall) over it, the freeboard
	# beyond the harbour side, the widths in a chain under the seabed and the whole base under that.
	var top_mm := _s(Vector2(0, sec.top())).y
	var dim_y := top_mm - 7.0
	var crest_end := wall[0].x if not wall.is_empty() else o[2].x
	var ends := [o[1].x, crest_end]
	if not wall.is_empty():
		ends.append(wall[2].x)
	for x: float in ends:
		var from := _s(Vector2(x, sec.top() if not wall.is_empty() and x > o[1].x + 0.01 else sec.crest)).y
		_line(Vector2(_s(Vector2(x, 0)).x, from - 1.0), Vector2(_s(Vector2(x, 0)).x, dim_y - 1.0), THIN * 0.7, Palette.INK_SOFT)
	if wall.is_empty():
		_dim(Vector2(_s(o[1]).x, dim_y), Vector2(_s(o[2]).x, dim_y), "B = %.1f" % sec.crest_width, Vector2(0, -2.6))
	else:
		# The berm and the wall side by side; both are narrow at these scales, so one line of
		# words over the two.
		_dim(Vector2(_s(o[1]).x, dim_y), Vector2(_s(Vector2(crest_end, 0)).x, dim_y), "")
		_dim(Vector2(_s(wall[1]).x, dim_y), Vector2(_s(wall[2]).x, dim_y), "")
		_label(Vector2((_s(o[1]).x + _s(wall[2]).x) / 2.0, dim_y - 2.6), "berm %.1f, wall %.1f" % [crest_end - o[1].x, wall[2].x - wall[1].x],
			SMALL, Palette.INK, HORIZONTAL_ALIGNMENT_CENTER, false)
	var rc_x := _s(Vector2(x_hi, 0)).x + 6.0
	_line(_s(Vector2(o[2].x, sec.top())) + Vector2(1.0, 0), Vector2(rc_x + 2.0, top_mm), THIN * 0.7, Palette.INK_SOFT)
	_dim(Vector2(rc_x, _s(Vector2(0, dwl)).y), Vector2(rc_x, top_mm), "Rc %.1f" % (sec.top() - dwl), Vector2(2.5, 1.5), HORIZONTAL_ALIGNMENT_LEFT)
	var xs := [x_lo, o[1].x, o[2].x, o[3].x]
	if not toe.is_empty() and toe[1].x > x_lo + 0.5:
		xs.insert(1, toe[1].x)
	var chain := []
	for x: float in xs:
		chain.append(_s(Vector2(x, 0)).x)
	_dim_chain(chain, bed_y + 6.0, _sm, bed_y + 2.0)
	_dim(Vector2(chain[0], bed_y + 12.0), Vector2(chain[-1], bed_y + 12.0), "%.1f" % (o[3].x - xs[0]))
	# Slopes: the small triangle on each, in the water or the air beside it.
	_slope_mark(_s(o[0]).lerp(_s(o[1]), 0.36), sec.cot, 1.0)
	_slope_mark(_s(o[2]).lerp(_s(o[3]), 0.42), Section.REAR_COT, -1.0)
	# Layer thicknesses square to both slopes, near the crest.
	var front_t := [ta] + ([tu] if sec.under != "" else [])
	var rear_t := [tr if sec.rear != "" else ta] + ([tu] if sec.under != "" else [])
	var fv := (_s(o[1]) - _s(o[0])).normalized()
	_thick_dims(_s(o[0]).lerp(_s(o[1]), 0.86), fv.rotated(PI / 2.0), front_t)
	var rv := (_s(o[3]) - _s(o[2])).normalized()
	_thick_dims(_s(o[2]).lerp(_s(o[3]), 0.22 if sec.rear == "" else 0.52), rv.rotated(PI / 2.0), rear_t)
	# The axis.
	var mid_x := (_s(o[1]).x + _s(o[2]).x) / 2.0
	_chain(Vector2(mid_x, dim_y - 3.0), Vector2(mid_x, _s(Vector2(0, sec.seabed)).y + 3.0))
	if labels:
		# Each layer's name inside it, along it; on a leader when it is too thin for the words.
		# Leaders go straight up to rows over the drawing: the sea side's words run left, the rest right.
		var row0 := dim_y - 9.0
		var front := []
		var back := []
		var arm_words := "ARMOUR: %s, %s" % [sec.armour_g().name,
			"one layer" if int(sec.armour_g().get("layers", 2)) == 1 else "two layers"]
		var mid_a := sec.outline(ta / 2.0, tr / 2.0)
		if not _in_layer(_s(mid_a[0]), _s(mid_a[1]), ta * _sm, arm_words, 0.42):
			front.append([_s(o[1].lerp(o[0], 0.3)) + Vector2(0.5, 0.6), arm_words])
		if sec.under != "":
			var u_words := "UNDERLAYER: %s" % Gradings.find(sec.under).name
			var mid_u := sec.outline(ta + tu / 2.0, tr + tu / 2.0)
			if not _in_layer(_s(mid_u[0]), _s(mid_u[1]), tu * _sm, u_words, 0.5):
				# Past the armour's words, short of the thicknesses near the crest.
				front.append([_s(under_o[0].lerp(under_o[1], 0.78)) + Vector2(0.4, 0.3), u_words])
		if not toe.is_empty():
			front.append([_s((toe[1] + toe[0]) / 2.0) + Vector2(0.5, 0.8), "TOE BERM: %s" % Gradings.find(sec.toe).name])
		# The core's name across it, under the crest.
		var c_words := "CORE: %s" % Gradings.find(sec.core).name
		var cy := lerpf(sec.seabed, core_o[1].y, 0.45)
		var c_wide := (Build.rear_at(core_o, cy) - Build.front_at(core_o, cy)) * _sm
		if _text_w(c_words, SMALL) + 6.0 < c_wide:
			_label(_s(Vector2((Build.rear_at(core_o, cy) + Build.front_at(core_o, cy)) / 2.0, cy)) + Vector2(0, SMALL * 0.35),
				c_words, SMALL, Palette.INK, HORIZONTAL_ALIGNMENT_CENTER, false)
		else:
			var q := core_o[2].lerp(core_o[3], 0.3)
			back.append([_s(Vector2(q.x - 0.5, (q.y + sec.seabed) / 2.0)), c_words])
		if sec.rear != "":
			var r_words := "HARBOUR SIDE: %s" % Gradings.find(sec.rear).name
			var mid_r := sec.outline(ta / 2.0, tr / 2.0)
			var r_top := mid_r[2].lerp(mid_r[3], (mid_r[2].y - sec.rear_top()) / maxf(mid_r[2].y - mid_r[3].y, 0.01))
			if not _in_layer(_s(r_top), _s(mid_r[3]), tr * _sm, r_words, 0.4):
				back.append([_s(o[2].lerp(o[3], 0.65)) + Vector2(-0.6, 0.3), r_words])
		if not wall.is_empty():
			back.append([_s(Vector2(lerpf(wall[1].x, wall[2].x, 0.6), lerpf(wall[0].y, wall[1].y, 0.6))),
				"CROWN WALL: concrete %.1f x %.1f m" % [wall[2].x - wall[1].x, wall[1].y - wall[0].y]])
		if not ghost.is_empty():
			back.append([_s(ghost[2].lerp(ghost[3], 0.55)), "ROUNDHEAD BEYOND"])
		_leaders_up(front, row0, true)
		_leaders_up(back, row0, false)
		_label(_s(Vector2(x_lo - 8.0, sea_bed)) + Vector2(-1.0, -3.0), _sea_side(), SMALL, Palette.INK_SOFT, HORIZONTAL_ALIGNMENT_RIGHT)
		_label(_s(Vector2(x_hi + 10.0, sec.seabed)) + Vector2(1.0, -3.0), "HARBOUR SIDE", SMALL, Palette.INK_SOFT)
	# Levels, after the labels so that they make way for them.
	_level(_s(Vector2(x_lo - 3.0, dwl)), "DWL %+.1f" % dwl, Palette.INK_WATER, true)
	_level(_s(Vector2(x_lo - 3.0, lw)), "LW %+.1f" % lw, Palette.INK_WATER, true)
	_level(_s(Vector2(lerpf(o[1].x, crest_end, 0.4), sec.crest)) + Vector2(0, -0.5), "%+.1f" % sec.crest, Palette.INK, true)
	if not wall.is_empty():
		_level(_s((wall[1] + wall[2]) / 2.0) + Vector2(0, -0.5), "%+.1f" % sec.top())
		_level(_s(wall[3]) + Vector2(3.0, -0.3), "%+.1f" % sec.wall_base())
	_level(_s(Vector2(x_hi + 3.0, sec.seabed)) + Vector2(0, -0.3), "%+.1f" % sec.seabed)
	if Scour.on_sand(site):
		_label(_s(Vector2(x_lo - 8.0, sea_bed)) + Vector2(2.0, 5.0), "SAND", SMALL, Palette.INK_SOFT)
		if scour_d > 0.05:
			_level(_s(Vector2(scour_x, sec.seabed - scour_d)), "DESIGN SCOUR %+.1f" % (sec.seabed - scour_d), Palette.INK_RED, true)
	if not toe.is_empty():
		_level(_s(toe[1]) + Vector2(0, -0.3), "%+.1f" % sec.toe_top, Palette.INK, true)
	return n


# ---------------------------------------------------------------- the long section B-B

var _bx := 0.0   # long section: sheet mm of chainage 0, of the seabed; mm per m along, up
var _by := 0.0
var _bh := 1.0
var _bv := 1.0


func _b(ch: float, lvl: float) -> Vector2:
	return Vector2(_bx + ch * _bh, _by - (lvl - sec.seabed) * _bv)


## Along the breakwater's line from the shore past the head, as in the long sections of real
## sheets: the crest, the armour's underside, the head's end slope, the wall, chainages and
## the water. Upright scale larger when the length needs it. Returns [along, upright] scales.
func _long_in(frame: Rect2) -> Array:
	var L := float(site.length)
	var reach := Roundhead.reach(site, sec, sec.seabed)
	var x0 := -24.0
	var x1 := L + reach + 14.0
	var bed_y := frame.end.y - 25.0
	var rows := 4 if sec.has_wall() else 3
	var nh := pick_scale(Vector2(x1 - x0, 0.0), Vector2(frame.size.x * 0.9, 1.0))
	var nv := mini(nh, pick_scale(Vector2(0.0, sec.top() - sec.seabed + 2.0), Vector2(1.0, bed_y - frame.position.y - 10.0 - 7.0 * (rows - 1))))
	_bh = 1000.0 / nh
	_bv = 1000.0 / nv
	_bx = frame.position.x + (frame.size.x - (x1 - x0) * _bh) / 2.0 - x0 * _bh
	_by = bed_y
	var ta := sec.armour_t()
	var sl := Roundhead.slope(sec)
	var dwl := float(site.water_level)
	var lw := dwl - float(site.tide_range)
	# The shore: the ground's top and a bank down to the seabed under the breakwater's root.
	var land := sec.top() + 2.0
	var bank := 14.0
	var x_crest := -bank * (sec.crest - sec.seabed) / (land - sec.seabed)   # where the bank is at a level
	var x_under := -bank * (sec.crest - ta - sec.seabed) / (land - sec.seabed)
	var x_top := -bank * (sec.top() - sec.seabed) / (land - sec.seabed)
	_earth(_b(x0, land), _b(-bank, land))
	_line(_b(-bank, land), _b(x_top, sec.top()), THICK)
	_dash(_b(x_crest, sec.crest), _b(0, sec.seabed), Palette.INK_SOFT)
	_earth(_b(0, sec.seabed), _b(x1, sec.seabed))
	# The crown wall along the trunk.
	if sec.has_wall():
		var wb := -bank * (sec.wall_base() - sec.seabed) / (land - sec.seabed)
		_poly(PackedVector2Array([_b(x_top, sec.top()), _b(L, sec.top()), _b(L, sec.wall_base()), _b(wb, sec.wall_base())]), THICK, Palette.INK)
	# The outline and the armour's underside, the head's end at the head slope.
	var out := PackedVector2Array([_b(x_crest, sec.crest), _b(L, sec.crest)])
	var inner := PackedVector2Array([_b(x_under, sec.crest - ta)])
	var thick := ta * sqrt(1.0 + sl * sl)
	for k in 9:
		var y := lerpf(sec.crest, sec.seabed, k / 8.0)
		out.append(_b(L + Roundhead.reach(site, sec, y), y))
		var yi := lerpf(sec.crest - ta, sec.seabed, k / 8.0)
		inner.append(_b(L + Roundhead.reach(site, sec, yi) - thick, yi))
	_poly(inner, THIN, Palette.INK)
	_poly(out, THICK)
	# Where the head armour starts.
	var hx := L - Section.HEAD_LEN
	_chain(_b(hx, sec.top() + 1.5), _b(hx, sec.seabed), Palette.INK_RED)
	# Water past the head.
	var w0 := L + Roundhead.reach(site, sec, dwl)
	_line(_b(w0, dwl), _b(x1, dwl), THIN, Palette.INK_WATER)
	_dash(_b(L + Roundhead.reach(site, sec, lw), lw), _b(x1, lw), Palette.INK_WATER)
	# Chainages under the seabed.
	var step := 50.0 if 50.0 * _bh >= 14.0 else 100.0
	var c := 0.0
	while c <= L + 0.1:
		_line(_b(c, sec.seabed) + Vector2(0, 2.5), _b(c, sec.seabed) + Vector2(0, 4.5), THIN)
		_label(_b(c, sec.seabed) + Vector2(0, 8.5), "%d+%03d" % [int(c) / 1000, int(c) % 1000], SMALL * 0.85, Palette.INK, HORIZONTAL_ALIGNMENT_CENTER, false)
		c += step
	# Section A-A, where the plan cuts it.
	var ax := L * 0.45
	_line(_b(ax, sec.top() + 2.0), _b(ax, sec.seabed - 0.5), THICK, Palette.INK_RED)
	_label(_b(ax, sec.top() + 2.0) + Vector2(1.5, -0.5), "A", TEXT, Palette.INK_RED, HORIZONTAL_ALIGNMENT_LEFT, false)
	# Labels, up from the layers, words to the left.
	var items := [[_b(L * 0.35, sec.crest - ta / 2.0), "TRUNK ARMOUR: %s" % sec.armour_g().name],
		[_b(L * 0.62, (sec.crest - ta + sec.seabed) / 2.0), "CORE: %s" % Gradings.find(sec.core).name],
		[_b(L - Section.HEAD_LEN / 2.0, sec.crest - ta / 2.0), "HEAD ARMOUR: %s, last %.0f m" % [sec.head_g().name, Section.HEAD_LEN]]]
	if sec.has_wall():
		items.append([_b(L * 0.18, (sec.wall_base() + sec.top()) / 2.0), "CROWN WALL"])
	_leaders_up(items, _b(0, sec.top()).y - 5.0, true)
	_label(_b(x0, land) + Vector2(1.0, 5.0), "SHORE", SMALL, Palette.INK_SOFT)
	# Levels: the crest over the head's end, the water at the sea end (side by side).
	_level(_b(L, sec.top()) + Vector2(1.5, -0.4), "%+.1f" % sec.top(), Palette.INK)
	_level(_b(x1 - 3.0, dwl), "DWL %+.1f" % dwl, Palette.INK_WATER, true)
	_level(_b(x1 - 3.0, lw) + Vector2(3.0, 0), "LW %+.1f" % lw, Palette.INK_WATER)
	_level(_b(x1 - 3.0, sec.seabed) + Vector2(0, -0.3), "%+.1f" % sec.seabed, Palette.INK, true)
	return [nh, nv]


static func _cot(c: float) -> String:
	return String.num(c, 2).trim_suffix("0").trim_suffix(".0") if fmod(c, 1.0) != 0.0 else "%d" % int(c)


func _sheet_section() -> void:
	_heading = "SECTIONS"
	_heading_scale = 0
	var n := _section_in(Rect2(14, 14, 392, 130))
	_view_title(Vector2(210, 139), "TYPICAL SECTION A-A", "Scale 1:%d" % n)
	_line(Vector2(14, 148), Vector2(406, 148), THIN * 0.6, Palette.INK_SOFT)
	var nb := _long_in(Rect2(14, 148, 392, 84))
	_view_title(Vector2(210, 222), "SECTION B-B ALONG THE BREAKWATER" + (", DEVELOPED" if absf(Plan.bend(site)) >= 0.5 else ""),
		"Along 1:%d, upright 1:%d" % nb if nb[0] != nb[1] else "Scale 1:%d" % nb[0])
	_schedule(Vector2(14, BOTTOM))
	var st := Site.worst(site)
	_notes([
		"1. Design storm %s: Hs %.1f m, Tm %.0f s, %d h." % [st.name, st.hs, st.tm, int(st.hours)],
		"2. Armour: Van der Meer, Rock Manual Eqs 5.136/5.137. Crest: Eqs 5.32/5.33.",
		"3. Toe: Table 5.46. Layers: Eq 5.192.",
	])


## Quantities for the whole breakwater, by layer.
func _schedule(at: Vector2) -> void:
	_text(at + Vector2(2, 7), "Quantities, whole breakwater", TEXT)
	var t := sec.tonnes()
	var ids := sec.layer_ids()
	var length := float(site.length)
	var head := Supply.head_tonnes(site, sec)
	var y := at.y + 14.0
	var words := {armour = "Armour", rear = "Harbour side", under = "Underlayer", toe = "Toe", core = "Core"}
	for layer: String in ["armour", "rear", "under", "toe", "core"]:
		if ids[layer] == "" or t[layer] <= 0.0:
			continue
		var q: float = t[layer] * length + (head.get(ids[layer], 0.0) if layer == "armour" else 0.0)
		_text(Vector2(at.x + 2, y), words[layer], SMALL)
		_text(Vector2(at.x + 32, y), Gradings.find(ids[layer]).name, SMALL, Palette.INK_SOFT)
		_text(Vector2(at.x + 118, y), Desk._tonnes(q), SMALL, Palette.INK, HORIZONTAL_ALIGNMENT_RIGHT)
		y += 5.3
	if sec.head != "":
		_text(Vector2(at.x + 2, y), "Roundhead", SMALL)
		_text(Vector2(at.x + 32, y), Gradings.find(sec.head).name, SMALL, Palette.INK_SOFT)
		_text(Vector2(at.x + 118, y), Desk._tonnes(head[sec.head]), SMALL, Palette.INK, HORIZONTAL_ALIGNMENT_RIGHT)


# ---------------------------------------------------------------- sheet 1: the plan

var _po := Vector2.ZERO   # plan: sheet mm of the breakwater's root, mm per m
var _pm := 1.0


func _pl(q: Vector2) -> Vector2:
	return _po + q * _pm


## The point off the breakwater's line at chainage s, off m towards the harbour (plan, m).
func _along(s: float, off: float) -> Vector2:
	return Plan.point(site, s) + Plan.normal(site, s) * off


func _sheet_plan() -> void:
	var h: Dictionary = site.harbour
	var frame := Rect2(14, 14, 392, 204)
	_heading = "GENERAL ARRANGEMENT  PLAN"
	var world := Vector2(float(h.width) + 80.0, float(h.sea) + float(h.back) + 20.0)
	var n := pick_scale(world, frame.size * Vector2(0.9, 0.92))
	var m := 1000.0 / n
	_heading_scale = n
	var origin := Vector2(frame.position.x + (frame.size.x - float(h.width) * m) / 2.0 + 20.0,
		frame.position.y + (frame.size.y - (float(h.sea) + float(h.back) + 20.0) * m) / 2.0 + float(h.sea) * m)
	_po = origin
	_pm = m
	# Land: left of the root and behind the back shore, hatched.
	var back := float(h.back)
	var land := [Rect2(_pl(Vector2(-60, -float(h.sea))), Vector2(60, float(h.sea) + back + 30) * m),
		Rect2(_pl(Vector2(0, back)), Vector2(float(h.width), 30) * m)]
	for r: Rect2 in land:
		var d := 0.0
		while d < r.size.x + r.size.y:
			var a := r.position + Vector2(minf(d, r.size.x), maxf(0.0, d - r.size.x))
			var b := r.position + Vector2(maxf(0.0, d - r.size.y), minf(d, r.size.y))
			_line(a, b, THIN * 0.7, Palette.INK_SOFT)
			d += 3.0
	_line(_pl(Vector2(0, -float(h.sea))), _pl(Vector2(0, back)), THICK)
	# The beach beyond the quay curves out (Harbour.shore_y): its water line, hatched behind.
	var prev := _pl(Vector2(0, back))
	for i in 49:
		var x := float(h.width) * i / 48.0
		var p := _pl(Vector2(x, Harbour.shore_y(site, x)))
		_line(prev, p, THICK)
		var d := 0.0
		while x > float(h.quay[1]) and d < (_pl(Vector2(x, back)).y - p.y):
			_line(p + Vector2(0, d), p + Vector2(-3.0, d + 3.0), THIN * 0.7, Palette.INK_SOFT)
			d += 3.0
		prev = p
	var q0 := _pl(Vector2(float(h.quay[0]), back))
	var q1 := _pl(Vector2(float(h.quay[1]), back))
	_line(q0 + Vector2(0, -0.8), q1 + Vector2(0, -0.8), 1.0)
	_text((q0 + q1) / 2.0 + Vector2(0, -3.0), "QUAY", SMALL, Palette.INK, HORIZONTAL_ALIGNMENT_CENTER)
	_text(_pl(Vector2(float(h.width) * 0.75, -float(h.sea) + 12.0)), "OPEN SEA", SMALL, Palette.INK_SOFT)
	# The breakwater: crest, water line and toe, the head's level lines from Roundhead.
	var o := sec.outline()
	var mid := (o[1].x + o[2].x) / 2.0
	var L := float(site.length)
	var phi_l := Plan.heading(site, L)
	var steps := maxi(2, ceili(L / 10.0)) if absf(Plan.bend(site)) >= 0.5 else 1
	var head_at := Plan.head(site)
	var fwd := Vector2.from_angle(phi_l)
	var side := Plan.normal(site, L)
	var head_back := head_at
	for lv: float in [sec.crest, float(site.water_level), sec.seabed]:
		var tw := Roundhead.trunk(sec, lv)
		var arc := Roundhead.level(site, sec, lv)
		var pts := PackedVector2Array()
		var s0 := L + minf(arc[0].x, 0.0)
		for k in steps + 1:
			pts.append(_pl(_along(s0 * k / steps, -tw.x)))
		for q in arc:
			var p := head_at + fwd * q.x + side * q.y
			pts.append(_pl(p))
			if lv == float(site.water_level) and p.y > head_back.y:
				head_back = p
		var s1 := L + minf(arc[-1].x, 0.0)
		for k in range(steps, -1, -1):
			pts.append(_pl(_along(s1 * k / steps, tw.y)))
		var thick := lv == sec.crest
		_poly(pts, THICK if thick else THIN, Palette.INK if thick else Palette.INK_SOFT)
	var axis := PackedVector2Array()
	for p in Plan.line(site, 10.0):
		axis.append(_pl(p))
	axis.append(_pl(Plan.head(site) + Vector2.from_angle(phi_l) * 20.0))
	for i in axis.size() - 1:
		_chain(axis[i], axis[i + 1])
	# Chainages every 50 m.
	var c := 0.0
	while c <= L + 0.1:
		var a: Vector2 = _pl(Plan.point(site, c))
		var nrm := -Plan.normal(site, c)
		var labelled := int(round(c)) % 100 == 0 or 50.0 * m >= 12.0
		_line(a, a + nrm * (3.0 if labelled else 1.8), THIN)
		if labelled:
			_text_along(a + nrm * 4.0, "%d+%03d" % [int(c) / 1000, int(c) % 1000], Vector2.from_angle(Plan.heading(site, c)).rotated(-PI / 2.0), SMALL * 0.85)
		c += 50.0
	# Section mark A-A on the trunk.
	var at := L * 0.45
	var w0 := (mid - o[0].x) + 12.0
	var sa: Vector2 = _pl(_along(at, -w0))
	var sb: Vector2 = _pl(_along(at, o[3].x - mid + 12.0))
	_line(sa, sb, THICK, Palette.INK_RED)
	var dirx := Vector2.from_angle(Plan.heading(site, at))
	for e: Vector2 in [sa, sb]:
		_poly(PackedVector2Array([e, e + dirx * 5.0 + (sb - sa).normalized() * -1.5 * (1 if e == sa else -1), e + dirx * 5.0]), THICK, Palette.INK_RED)
		_text(e + dirx * 6.5 + Vector2(0, 1.5), "A", TEXT, Palette.INK_RED)
	# Roundhead zone and the way in.
	# Section B-B along the line, its letters off both ends.
	var bb := [_pl(Plan.point(site, 0.0) - Vector2.from_angle(Plan.heading(site, 0.0)) * 6.0),
		_pl(head_at + fwd * (Roundhead.reach(site, sec, sec.seabed) + 26.0))]
	for e: Vector2 in bb:
		_label(e + Vector2(-1.5, 1.8), "B", TEXT, Palette.INK_RED)
	_label(_pl(head_at + fwd * 30.0) + Vector2(2, -2), "ROUNDHEAD (sheet 3)", SMALL)
	var gap := Harbour.gap(site, sec)
	_dim(_pl(head_back), _pl(Vector2(head_back.x, back)), "way in %.0f m" % gap, Vector2(2.5, 1.5), HORIZONTAL_ALIGNMENT_LEFT)
	_label(Vector2(_pl(head_back).x - 4.0, (_pl(head_back).y + _pl(Vector2(0, back)).y) / 2.0 + 1.5), "HARBOUR", SMALL, Palette.INK_SOFT, HORIZONTAL_ALIGNMENT_RIGHT)
	# North arrow and waves.
	var na := Vector2(frame.end.x - 18, frame.position.y + 22)
	_poly(PackedVector2Array([na + Vector2(-3, 6), na + Vector2(0, -8), na + Vector2(3, 6), na + Vector2(0, 3)]), THIN, Palette.INK, true)
	_text(na + Vector2(0, -10), "N", SMALL, Palette.INK, HORIZONTAL_ALIGNMENT_CENTER)
	var wd := Vector2.DOWN.rotated(deg_to_rad(float(h.wave_from)))
	var wa := Vector2(frame.end.x - 50, frame.position.y + 14)
	_line(wa, wa + wd * 16.0, THICK, Palette.INK_WATER)
	_poly(PackedVector2Array([wa + wd * 16.0 + wd.rotated(2.6) * 4.0, wa + wd * 16.0, wa + wd * 16.0 + wd.rotated(-2.6) * 4.0]), THICK, Palette.INK_WATER)
	_text(wa + Vector2(-12, -2), "Design waves", SMALL, Palette.INK_WATER)
	_scale_bar(Vector2(20, 220), n)
	_notes([
		"1. Breakwater %.0f m long from its root (chainage 0+000), turned %+.0f degrees%s." % [L, float(site.angle),
			", on a curve of radius %.0f m turning %.0f degrees" % [L / deg_to_rad(absf(Plan.bend(site))), Plan.bend(site)] if absf(Plan.bend(site)) >= 0.5 else ""],
		"2. Thick: crest. Thin: design water line and toe.",
		"3. The quay wants waves under %s m on all but %d days a year." % [String.num(float(h.quay_limit), 1), int(h.rough_days)],
	], 18.0, 225.0)


# ---------------------------------------------------------------- sheet 3: the roundhead

var _head_c := Vector2.ZERO   # roundhead sheet: mm of the crest's middle at the head's end, mm per m
var _head_m := 1.0


## Head coordinates (m: x on past the end, y toward the harbour) to the sheet, sea side up.
func _h(q: Vector2) -> Vector2:
	return _head_c + q * _head_m


## One level line of the head (Roundhead.level), the trunk's lines run back to x = -back and
## everything behind that cut off (the drawing's break).
func _ring(y: float, back: float, w: float, col: Color) -> void:
	var src := Roundhead.level_shape(site, sec, y, back)
	var pts := PackedVector2Array()
	for i in src.size():
		var q := src[i]
		if i > 0 and (q.x >= -back) != (src[i - 1].x >= -back):
			var p := src[i - 1]
			pts.append(_h(p.lerp(q, (-back - p.x) / (q.x - p.x))))
		if q.x >= -back:
			pts.append(_h(q))
	_poly(pts, w, col)


func _sheet_head() -> void:
	var frame := Rect2(14, 14, 392, 204)
	_heading = "ROUNDHEAD  PLAN"
	var dwl := float(site.water_level)
	var c := Roundhead.shift(site, sec)
	var r_toe := Roundhead.radius_at(site, sec, sec.seabed)
	var r_dwl := Roundhead.radius_at(site, sec, dwl)
	var r_crest := Roundhead.radius_at(site, sec, sec.crest)
	var tw_toe := Roundhead.trunk(sec, sec.seabed)
	var tw_crest := Roundhead.trunk(sec, sec.crest)
	var back := Section.HEAD_LEN + 20.0
	var far := Roundhead.reach(site, sec, sec.seabed)
	var lo := -tw_toe.x
	var hi := maxf(c + r_toe, tw_toe.y)
	var n := pick_scale(Vector2(back + far + 12.0, hi - lo + 12.0), Vector2(230, 168))
	var m := 1000.0 / n
	_heading_scale = n
	_head_m = m
	# The drawing and its column of labels (about 95 mm) centred in the room left of the table.
	var spare := maxf(0.0, 280.0 - (back + far) * m - 95.0)
	_head_c = Vector2(frame.position.x + 14.0 + spare / 2.0 + back * m, frame.position.y + 30.0 + (frame.size.y - 30.0 - (hi - lo) * m) / 2.0 - lo * m)
	var centre := Vector2(0, c)
	# Level lines: toe and crest thick, the design water line blue.
	_ring(sec.seabed, back, THICK, Palette.INK)
	_ring(dwl, back, THIN, Palette.INK_WATER)
	_ring(sec.crest, back, THICK, Palette.INK)
	# Slope hachures, long and short in turn, down the slope from the crest's edge: radial on
	# the head (square to its circles), square to the trunk's lines.
	var arc := Roundhead.level(site, sec, sec.crest)
	var a0 := (arc[0] - centre).angle()
	var a1 := (arc[-1] - centre).angle()
	if a1 < a0:
		a1 += TAU
	var count := maxi(12, int((a1 - a0) * r_dwl * m / 3.0))   # about 3 mm apart at the water line
	for k in count + 1:
		var a := lerpf(a0, a1, float(k) / count)
		var d := Vector2.from_angle(a)
		_line(_h(centre + d * r_crest), _h(centre + d * lerpf(r_crest, r_toe, 0.45 if k % 2 == 0 else 0.22)), THIN, Palette.INK_SOFT)
	var x := minf(arc[0].x, 0.0) - 2.2 / m
	var k2 := 0
	while x > -back:
		var f := 0.45 if k2 % 2 == 0 else 0.22
		_line(_h(Vector2(x, -tw_crest.x)), _h(Vector2(x, -lerpf(tw_crest.x, tw_toe.x, f))), THIN, Palette.INK_SOFT)
		x -= 2.2 / m
		k2 += 1
	x = minf(arc[-1].x, 0.0) - 2.2 / m
	k2 = 0
	while x > -back:
		var f := 0.45 if k2 % 2 == 0 else 0.22
		_line(_h(Vector2(x, tw_crest.y)), _h(Vector2(x, lerpf(tw_crest.y, tw_toe.y, f))), THIN, Palette.INK_SOFT)
		x -= 2.2 / m
		k2 += 1
	# The breakwater's line and the circle's centre.
	_chain(_h(Vector2(-back, 0)), _h(Vector2(far + 8.0, 0)))
	var cm := _h(centre)
	_line(cm + Vector2(-2.5, 0), cm + Vector2(2.5, 0), THIN)
	_line(cm + Vector2(0, -2.5), cm + Vector2(0, 2.5), THIN)
	# Section C-C (sheet 4): through the circle's centre, square to the breakwater's line, looking
	# out to sea; thick ends with arrows and letters, as cut lines are drawn.
	var cut_a := _h(Vector2(0, c - r_toe)) + Vector2(0, -5.0)
	var cut_b := _h(Vector2(0, c + r_toe)) + Vector2(0, 5.0)
	_chain(cut_a, cut_b, Palette.INK_RED)
	for e: Vector2 in [cut_a, cut_b]:
		var inward := 1.0 if e == cut_a else -1.0
		_line(e, e + Vector2(0, inward * 5.0), THICK * 1.6, Palette.INK_RED)
		_line(e, e + Vector2(6.0, 0), THIN * 1.6, Palette.INK_RED)
		_poly(PackedVector2Array([e + Vector2(4.0, -1.3), e + Vector2(6.0, 0), e + Vector2(4.0, 1.3)]), THIN * 1.6, Palette.INK_RED)
		_label(e + Vector2(-1.5, 1.8), "C", TEXT, Palette.INK_RED, HORIZONTAL_ALIGNMENT_RIGHT, false)
	# Radius at the design water level, into the open sea-side quarter.
	var rd := Vector2.from_angle(deg_to_rad(14.0))
	_dim(_h(centre), _h(centre + rd * r_dwl), "", Vector2.ZERO)
	# The head slope, along a hachure.
	var sd := Vector2.from_angle(deg_to_rad(48.0))
	_text_along(_h(centre + sd * lerpf(r_crest, r_toe, 0.62)) + Vector2(0.5, -0.8), "1:%s" % _cot(Roundhead.slope(sec)), sd)
	if c > 0.05:
		_dim(_h(Vector2(0, 0)), _h(centre), "", Vector2.ZERO)
	# Where the head armour starts.
	var end_top := _h(Vector2(-Section.HEAD_LEN, -tw_toe.x)) + Vector2(0, -4.0)
	_chain(end_top, _h(Vector2(-Section.HEAD_LEN, tw_toe.y)) + Vector2(0, 4.0), Palette.INK_RED)
	_label(end_top + Vector2(1.5, -1.5), "head armour from here", SMALL, Palette.INK_RED)
	# Most severe attack: 120 to 150 degrees from where the waves come from, on the lee side
	# (Section 5.2.2.13); waves turned into the head's own frame.
	var wave := Vector2.DOWN.rotated(deg_to_rad(float(site.harbour.wave_from))).rotated(-Plan.heading(site, float(site.length)))
	var from := wave.angle() + PI
	var worst := from + deg_to_rad(135.0)
	if Vector2.from_angle(worst).y < Vector2.from_angle(from - deg_to_rad(135.0)).y:
		worst = from - deg_to_rad(135.0)   # the side toward the harbour
	var pts := PackedVector2Array()
	for k in 7:
		pts.append(_h(centre + Vector2.from_angle(worst + deg_to_rad(lerpf(-15.0, 15.0, k / 6.0))) * r_dwl))
	_poly(pts, 1.2, Palette.INK_RED)
	var wd := Vector2.from_angle(worst)
	# Its words under the head, to the right, clear of the sheet's edge.
	var attack := _h(centre + wd * r_dwl)
	_leader(attack, "MOST SEVERE WAVE ATTACK", Vector2(maxf(attack.x, _h(Vector2(-back * 0.4, 0)).x) + 12.0, _h(Vector2(0, hi)).y + 7.0))
	# Waves.
	var wa := Vector2(frame.end.x - 60.0, frame.position.y + 14.0)
	_line(wa, wa + wave * 14.0, THICK, Palette.INK_WATER)
	_poly(PackedVector2Array([wa + wave * 14.0 + wave.rotated(2.6) * 4.0, wa + wave * 14.0, wa + wave * 14.0 + wave.rotated(-2.6) * 4.0]), THICK, Palette.INK_WATER)
	_label(wa + Vector2(5, 0), "Design waves", SMALL, Palette.INK_WATER)
	# Labels on the right, each at its own height: the outermost line takes the top row.
	var lx := _h(Vector2(far, 0)).x + 18.0
	var up := Vector2.from_angle(deg_to_rad(-62.0))
	var ly := _h(centre + up * r_toe).y - 6.0
	var marks := [[r_toe, "TOE ON THE SEABED %+.1f" % sec.seabed], [r_dwl, "DESIGN WATER LINE %+.1f" % dwl],
		[lerpf(r_crest, r_dwl, 0.5), "ARMOUR: %s" % sec.head_g().name], [r_crest, "CREST %+.1f, WIDTH %.1f" % [sec.crest, sec.crest_width]]]
	for i in marks.size():
		_leader(_h(centre + up * float(marks[i][0])), marks[i][1], Vector2(lx, ly + i * 7.0))
	_label(_h(centre + rd * r_dwl) + Vector2(2.0, 4.5), "R %.1f at DWL" % r_dwl, SMALL)
	if c > 0.05:
		_label(_h(centre) + Vector2(3.0, 5.0), "centre %.1f to the lee" % c, SMALL)
	_label(_h(Vector2(-back, 0)) + Vector2(1.0, -1.5), "TRUNK", SMALL, Palette.INK_SOFT)
	_label(_h(Vector2(-back, -tw_toe.x)) + Vector2(1.0, -2.0), "SEA SIDE", SMALL, Palette.INK_SOFT)
	_label(_h(Vector2(-back, tw_toe.y)) + Vector2(1.0, 5.5), "HARBOUR SIDE", SMALL, Palette.INK_SOFT)
	_setting_out(Vector2(300, 150))
	_scale_bar(Vector2(20, 220), n)
	var r := Checks.head(site, sec)
	_notes([
		"1. Head armour %s over the last %.0f m: heads need heavier stone than the trunk (Table 5.52a)." % [sec.head_g().name, Section.HEAD_LEN],
		"2. In the %s storm: %s." % [Site.worst(site).name, r.value],
		"3. Test a roundhead in a 3D model before building it (Section 5.2.2.13).",
	], 18.0, 225.0)


# ---------------------------------------------------------------- sheet 4: the roundhead's section

## The head cut through its circle's centre, square to the breakwater's line: the "rotation
## profile" of real sheets (Costa et al. 2011, Fig 10), the cone at the head slope, the same on
## both sides and in every direction round the centre, its crest as wide as the circle there
## (at that cut the circle lies outside the trunk at every level, so this is the whole outline).
## Shrunk inward by d (a layer's face). x from the centre, levels m CD; empty when nothing is left.
func _head_profile(d: float) -> PackedVector2Array:
	var sl := Roundhead.slope(sec)
	var r_top := sec.crest_width / 2.0 + Roundhead.shift(site, sec)
	var slant := d * sqrt(1.0 + sl * sl)
	var top := r_top + d * sl - slant
	var bed := r_top + (sec.crest - sec.seabed) * sl - slant
	if sec.crest - d <= sec.seabed or top <= 0.0:
		return PackedVector2Array()
	return PackedVector2Array([Vector2(-bed, sec.seabed), Vector2(-top, sec.crest - d),
		Vector2(top, sec.crest - d), Vector2(bed, sec.seabed)])


## The head armour's layer thickness, t = n kt Dn like the trunk's (Eq 3.25).
func _head_t() -> float:
	var g := sec.head_g()
	return float(g.get("layers", 2)) * float(g.get("kt", Section.KT)) * Gradings.dn50(g)


## Section C-C in frame, laid out like A-A. Returns its scale.
func _head_section_in(frame: Rect2) -> int:
	var g := sec.head_g()
	var th := _head_t()
	var tu := sec.under_t() if sec.under != "" else 0.0
	var o := _head_profile(0.0)
	var under_o := _head_profile(th)
	var core_o := _head_profile(th + tu)
	var sl := Roundhead.slope(sec)
	var x_lo := o[0].x
	var x_hi := o[3].x
	var bed_y := frame.end.y - 24.0
	# The levels' words and the sides' names need about 30 mm each side.
	var room := Vector2(frame.size.x - 64.0, bed_y - frame.position.y - 44.0)
	var n := pick_scale(Vector2(x_hi - x_lo + 16.0, sec.crest - sec.seabed), room)
	_sm = 1000.0 / n
	_sx = frame.position.x + frame.size.x / 2.0
	_sy = bed_y + sec.seabed * _sm
	_seabed(x_lo - 8.0, x_lo, x_hi + 10.0)
	var sea_bed := _bed_at(x_lo - 8.0, x_lo)
	# Layers.
	if not core_o.is_empty():
		_hatch(core_o, PackedVector2Array(), "dots", 0.0)
		_poly(_spoly(core_o), THIN)
	if tu > 0.0 and not under_o.is_empty():
		_hatch(under_o, core_o, "stones", sec.under_dn(), 2)
		_poly(_spoly(under_o), THIN)
	_hatch(o, under_o, "stones", Gradings.dn50(g), 3)
	_poly(_spoly(o), THICK)
	# Water on both sides, the datum across.
	var dwl := float(site.water_level)
	var lw := dwl - float(site.tide_range)
	var r_dwl := Roundhead.radius_at(site, sec, dwl)
	var r_lw := Roundhead.radius_at(site, sec, lw)
	_line(_s(Vector2(x_lo - 6.0, dwl)), _s(Vector2(-r_dwl, dwl)), THIN, Palette.INK_WATER)
	_line(_s(Vector2(r_dwl, dwl)), _s(Vector2(x_hi + 9.0, dwl)), THIN, Palette.INK_WATER)
	_dash(_s(Vector2(x_lo - 6.0, lw)), _s(Vector2(-r_lw, lw)), Palette.INK_WATER)
	_dash(_s(Vector2(r_lw, lw)), _s(Vector2(x_hi + 9.0, lw)), Palette.INK_WATER)
	if sec.seabed < 0.0 and sec.crest > 0.0:
		_datum(_s(Vector2(x_lo - 8.0, 0)).x, _s(Vector2(x_hi + 10.0, 0)).x)
	# Dimensions: the crest over it, the widths under the seabed (the radii are on sheet 3).
	var top_mm := _s(Vector2(0, sec.crest)).y
	var dim_y := top_mm - 7.0
	for q: Vector2 in [o[1], o[2]]:
		_line(Vector2(_s(q).x, top_mm - 1.0), Vector2(_s(q).x, dim_y - 1.0), THIN * 0.7, Palette.INK_SOFT)
	_dim(Vector2(_s(o[1]).x, dim_y), Vector2(_s(o[2]).x, dim_y), "%.1f" % (o[2].x - o[1].x), Vector2(0, -2.6))
	var chain := []
	for x: float in [x_lo, o[1].x, o[2].x, x_hi]:
		chain.append(_s(Vector2(x, 0)).x)
	_dim_chain(chain, bed_y + 6.0, _sm, bed_y + 2.0)
	_dim(Vector2(chain[0], bed_y + 12.0), Vector2(chain[-1], bed_y + 12.0), "%.1f" % (x_hi - x_lo))
	# Slopes and thicknesses on both sides.
	var ts := [th] + ([tu] if tu > 0.0 else [])
	_slope_mark(_s(o[0]).lerp(_s(o[1]), 0.36), sl, 1.0)
	_slope_mark(_s(o[2]).lerp(_s(o[3]), 0.64), sl, -1.0)
	var lv := (_s(o[1]) - _s(o[0])).normalized()
	var rv := (_s(o[3]) - _s(o[2])).normalized()
	_thick_dims(_s(o[0]).lerp(_s(o[1]), 0.86), lv.rotated(PI / 2.0), ts)
	_thick_dims(_s(o[2]).lerp(_s(o[3]), 0.14), rv.rotated(PI / 2.0), ts)
	# The axis the head turns round.
	_chain(Vector2(_sx, dim_y - 3.0), Vector2(_sx, _s(Vector2(0, sec.seabed)).y + 3.0))
	_label(Vector2(_sx + 1.5, dim_y - 9.0), "AXIS OF THE HEAD", SMALL, Palette.INK_SOFT, HORIZONTAL_ALIGNMENT_LEFT, false)
	# Names inside the layers, on both sides (both are head armour); leaders when too thin.
	var row0 := dim_y - 16.0
	var left := []
	var right := []
	var arm_words := "HEAD ARMOUR: %s, %s" % [g.name, "one layer" if int(g.get("layers", 2)) == 1 else "two layers"]
	var mid_a := _head_profile(th / 2.0)
	if not _in_layer(_s(mid_a[0]), _s(mid_a[1]), th * _sm, arm_words, 0.45):
		left.append([_s(o[1].lerp(o[0], 0.3)) + Vector2(0.5, 0.6), arm_words])
	_in_layer(_s(mid_a[2]), _s(mid_a[3]), th * _sm, arm_words, 0.55)
	if tu > 0.0:
		var u_words := "UNDERLAYER: %s" % Gradings.find(sec.under).name
		var mid_u := _head_profile(th + tu / 2.0)
		if not _in_layer(_s(mid_u[0]), _s(mid_u[1]), tu * _sm, u_words, 0.45):
			left.append([_s(under_o[0].lerp(under_o[1], 0.72)) + Vector2(0.4, 0.3), u_words])
	if not core_o.is_empty():
		var c_words := "CORE: %s" % Gradings.find(sec.core).name
		var cy := lerpf(sec.seabed, core_o[1].y, 0.45)
		if _text_w(c_words, SMALL) + 6.0 < (Build.rear_at(core_o, cy) - Build.front_at(core_o, cy)) * _sm:
			_label(_s(Vector2(0, cy)) + Vector2(0, SMALL * 0.35), c_words, SMALL, Palette.INK, HORIZONTAL_ALIGNMENT_CENTER, false)
		else:
			right.append([_s(core_o[2].lerp(core_o[3], 0.5)) + Vector2(-2.0, 0), c_words])
	_leaders_up(left, row0, true)
	_leaders_up(right, row0, false)
	_label(_s(Vector2(x_lo - 8.0, sea_bed)) + Vector2(-1.0, -3.0), _sea_side(), SMALL, Palette.INK_SOFT, HORIZONTAL_ALIGNMENT_RIGHT)
	_label(_s(Vector2(x_hi + 10.0, sec.seabed)) + Vector2(1.0, -3.0), "HARBOUR SIDE", SMALL, Palette.INK_SOFT)
	# Levels.
	_level(_s(Vector2(x_lo - 3.0, dwl)), "DWL %+.1f" % dwl, Palette.INK_WATER, true)
	_level(_s(Vector2(x_lo - 3.0, lw)), "LW %+.1f" % lw, Palette.INK_WATER, true)
	_level(_s(Vector2(lerpf(o[1].x, 0.0, 0.5), sec.crest)) + Vector2(0, -0.5), "%+.1f" % sec.crest, Palette.INK, true)
	_level(_s(Vector2(x_hi + 3.0, sec.seabed)) + Vector2(0, -0.3), "%+.1f" % sec.seabed)
	return n


func _sheet_head_section() -> void:
	_heading = "ROUNDHEAD  SECTION"
	var n := _head_section_in(Rect2(14, 30, 392, 172))
	_view_title(Vector2(210, 212), "SECTION C-C THROUGH THE HEAD", "Scale 1:%d" % n)
	_heading_scale = n
	_setting_out(Vector2(18, BOTTOM + 13.0))
	var g := sec.head_g()
	var lines := [
		"1. Cut C-C (sheet 3) through the circle's centre, square to the breakwater's line, looking out to sea: the head's rotation profile, the same all round the centre.",
		"2. Head armour %s, %.1f m thick, on the trunk's underlayer and core; slope 1:%s all round." % [g.name, _head_t(), _cot(Roundhead.slope(sec))],
	]
	if sec.has_wall():
		lines.append("3. The crown wall stops at the end of the trunk, behind this cut.")
	_notes(lines, 136.0, 110.0)


## The head's setting-out table: what a builder needs to peg it out.
func _setting_out(at: Vector2) -> void:
	var hs := float(Site.worst(site).hs)
	var r_dwl := Roundhead.radius_at(site, sec, float(site.water_level))
	var need := Roundhead.need_radius(site, sec)
	var rows := [
		["Shape", Roundhead.NAMES[sec.head_shape]],
		["Radius at DWL", "%.1f m (%.1f Hs)" % [r_dwl, r_dwl / hs]],
		["Least for the armour", ("%.1f m" % need) if need > 0.0 else "no rule for rock"],
		["Head slope", "1:%s" % _cot(Roundhead.slope(sec))],
		["Centre to the lee", "%.1f m" % Roundhead.shift(site, sec)],
		["Reach past the end", "%.1f m at the toe" % Roundhead.reach(site, sec, sec.seabed)],
	]
	var w := 104.0
	_taken.append(Rect2(at - Vector2(0, 7), Vector2(w, 8.0 + rows.size() * 6.0)))
	draw_rect(Rect2(_p(at - Vector2(0, 7)), Vector2(w, 8.0 + rows.size() * 6.0) * _k), Palette.SHEET)
	_text(at + Vector2(2, -1.5), "HEAD SETTING OUT", SMALL)
	_line(at + Vector2(0, 1), at + Vector2(w, 1), THIN)
	for i in rows.size():
		var y := at.y + 6.0 + i * 6.0
		_text(Vector2(at.x + 2, y), rows[i][0], SMALL, Palette.INK_SOFT)
		_text(Vector2(at.x + 46, y), rows[i][1], SMALL)
	_poly(PackedVector2Array([at - Vector2(0, 7), at + Vector2(w, -7), at + Vector2(w, 1.0 + rows.size() * 6.0), at + Vector2(0, 1.0 + rows.size() * 6.0)]), THIN, Palette.INK, true)


# ---------------------------------------------------------------- zoom and save

func _gui_input(e: InputEvent) -> void:
	if fixed:
		return
	if e is InputEventMouseButton and e.pressed and e.button_index in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN]:
		var f := 1.15 if e.button_index == MOUSE_BUTTON_WHEEL_UP else 1.0 / 1.15
		var before := zoom
		zoom = clampf(zoom * f, 1.0, 6.0)
		# Keep the point under the mouse still.
		var centre := size / 2.0 + pan
		pan += (e.position - centre) * (1.0 - zoom / before)
		if zoom == 1.0:
			pan = Vector2.ZERO
		queue_redraw()
		accept_event()
	elif e is InputEventMouseButton and e.button_index in [MOUSE_BUTTON_LEFT, MOUSE_BUTTON_MIDDLE]:
		_drag = e.pressed
	elif e is InputEventMouseMotion and _drag and zoom > 1.0:
		pan += e.relative
		queue_redraw()


## Saves the sheet as a picture at 150 dots per inch; returns the file's path or an error.
func save_png(dir: String) -> String:
	var vp := SubViewport.new()
	vp.size = Vector2i(2480, 1754)
	vp.render_target_update_mode = SubViewport.UPDATE_ONCE
	vp.transparent_bg = false
	var copy := DrawingSheet.new()
	copy.fixed = true
	copy.sheet = sheet
	copy.theme = theme
	copy.size = Vector2(vp.size)
	copy.show_design(site, sec)
	vp.add_child(copy)
	add_child(vp)
	await RenderingServer.frame_post_draw
	var img := vp.get_texture().get_image()
	vp.queue_free()
	if img == null or img.is_empty():
		return "Couldn't draw the sheet."
	DirAccess.make_dir_recursive_absolute(dir)
	var path := dir.path_join("%s-%s.png" % [String(site.id), sheet])
	var err := img.save_png(path)
	return path if err == OK else "Couldn't save %s (error %d)." % [path, err]
