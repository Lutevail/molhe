class_name WhiteboardPage
extends ScrollContainer
## The engineer's whiteboard (Engineer view, key W): every check of the design worked out step
## by step in marker (Workings), the way it would be written up in the site office. Givens in
## black, working in blue, remarks faded, answers boxed, each check ticked or crossed in its
## colour. Boards flow into as many columns as fit. Rewritten whenever the design changes.

const FRAME := 16.0        # the aluminium frame, px
const PAD := 40.0          # board edge to writing
const COL_MIN := 540.0     # least width of a column of working
const GUTTER := 56.0
const GAP := 44.0          # between two checks in a column
const INDENT := 28.0
const SIZES := {title = 22, step = 14, source = 12, head = 32, sub = 17}
const TRAY := 34.0         # the marker tray along the bottom
const PLOT_H := 250.0      # a chart, legend under it
const WALL_H := 300.0      # the crown wall's pressure sketch

var canvas := Control.new()
var _boards: Array = []
var _placed: Array = []    # per board: {x, y, w, title_h, lines: [{kind, text, y, h, x}]}
var _site_name := ""
var _hand: SystemFont
var _hand_bold: SystemFont
var _laid_for := -1.0


func _init() -> void:
	horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_hand = SystemFont.new()
	_hand.font_names = PackedStringArray(["Segoe Print", "Ink Free", "Comic Sans MS"])
	_hand_bold = SystemFont.new()
	_hand_bold.font_names = _hand.font_names
	_hand_bold.font_weight = 700
	canvas.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	canvas.mouse_filter = Control.MOUSE_FILTER_PASS
	canvas.draw.connect(_draw_board)
	add_child(canvas)
	resized.connect(_relayout)


func open(site: Dictionary, sec: Section) -> void:
	_site_name = String(site.name)
	_boards = Workings.boards(site, sec)
	_laid_for = -1.0
	_relayout()


func board_count() -> int:
	return _boards.size()


func _relayout() -> void:
	var w := size.x
	if w <= 0.0 or w == _laid_for and not _placed.is_empty():
		return
	_laid_for = w
	var inner := w - 2.0 * (FRAME + PAD)
	var cols := maxi(1, int((inner + GUTTER) / (COL_MIN + GUTTER)))
	var cw := (inner - GUTTER * (cols - 1)) / cols
	var top := FRAME + PAD + _height(_hand_bold, _title(), SIZES.head, inner) + 8.0 \
		+ _height(_hand, _subtitle(), SIZES.sub, inner) + GAP
	var heights := []
	for c in cols:
		heights.append(top)
	_placed.clear()
	for b: Dictionary in _boards:
		var c := heights.find(heights.min())   # the shortest column takes the next check
		var x := FRAME + PAD + c * (cw + GUTTER)
		var y: float = heights[c]
		var p := {x = x, y = y, w = cw, lines = []}
		var th := _height(_hand_bold, String(b.title), SIZES.title, cw - 48.0)
		p.title_h = th
		var yy := y + th + 6.0
		if String(b.source) != "":
			p.source_y = yy
			yy += _height(_hand, String(b.source), SIZES.source, cw) + 8.0
		for st: Array in b.steps:
			var kind: String = st[0]
			var text: String = st[1]
			var ix := 0.0
			if kind == Workings.VERDICT and b.has("plot"):   # the plot goes above the verdict
				var legend := _legend(b.plot, cw)
				var ph: float = (PLOT_H if b.plot.kind == "xy" else WALL_H) + legend.h
				yy += 10.0
				p.lines.append({kind = "plot", y = yy, h = ph, x = 0.0, w = cw, legend = legend})
				yy += ph + 16.0
			if text.begins_with("  "):
				ix = INDENT
				text = text.strip_edges(true, false)
			var boxed := kind in [Workings.ANSWER, Workings.VERDICT]
			var lw := cw - ix - (32.0 if boxed else 0.0)
			var fl := _flow(text, _hand_bold if kind == Workings.ANSWER else _hand, SIZES.step, lw)
			if boxed:
				yy += 6.0
			p.lines.append({kind = kind, flow = fl, y = yy, h = fl.h, x = ix, w = lw})
			yy += fl.h + (12.0 if boxed else 5.0)
		heights[c] = yy + GAP
		_placed.append(p)
	canvas.custom_minimum_size.y = maxf(heights.max() + PAD + TRAY + FRAME, size.y)
	canvas.queue_redraw()


func _title() -> String:
	return "Workings: %s" % _site_name


func _subtitle() -> String:
	return "Every check on this design worked out step by step. Change the design and the board is written again."


func _height(f: Font, text: String, fs: int, w: float) -> float:
	return f.get_multiline_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, w, fs, -1,
		TextServer.BREAK_MANDATORY | TextServer.BREAK_WORD_BOUND).y


## A line of working laid out: words in handwriting, $...$ parts set as maths (MathTeX), both
## wrapped to w between words and whole formulas. {w, h, lines: [{top, base, atoms}]}, each
## atom {x, word, box}.
func _flow(text: String, f: Font, fs: int, w: float) -> Dictionary:
	var atoms := []   # {word | box, w, asc, desc, space (a space before it)}
	var parts := text.split("$")
	var space_w := f.get_string_size(" ", HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
	for i in parts.size():
		var part: String = parts[i]
		if i % 2 == 1:
			var pieces := MathTeX.split_rel(part)   # a long formula breaks before an =
			for k in pieces.size():
				var b := MathTeX.layout(pieces[k])
				atoms.append({box = b, w = b.w, asc = b.asc, desc = b.desc,
					space = k > 0 or parts[i - 1].ends_with(" ")})
			continue
		var words := part.split(" ", false)
		for k in words.size():
			var word: String = words[k]
			atoms.append({word = word, w = f.get_string_size(word, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x,
				asc = f.get_ascent(fs) * 0.8, desc = f.get_descent(fs) * 0.8,
				space = k > 0 or part.begins_with(" ")})
	var lines := []
	var line := {atoms = [], asc = 0.0, desc = 0.0}
	var x := 0.0
	var widest := 0.0
	for a: Dictionary in atoms:
		var gap := space_w if a.space and x > 0.0 else 0.0
		if x > 0.0 and x + gap + a.w > w:
			lines.append(line)
			line = {atoms = [], asc = 0.0, desc = 0.0}
			x = 0.0
			gap = 0.0
		a.x = x + gap
		x = a.x + a.w
		widest = maxf(widest, x)
		line.atoms.append(a)
		line.asc = maxf(line.asc, a.asc)
		line.desc = maxf(line.desc, a.desc)
	lines.append(line)
	var y := 0.0
	for l: Dictionary in lines:
		l.base = y + l.asc
		y += l.asc + l.desc + 3.0
	return {w = widest, h = y - 3.0, lines = lines}


func _draw_flow(fl: Dictionary, pos: Vector2, f: Font, fs: int, col: Color) -> void:
	for l: Dictionary in fl.lines:
		for a: Dictionary in l.atoms:
			var p := pos + Vector2(a.x, l.base)
			if a.has("box"):
				MathTeX.draw(canvas, a.box, p, col)
			else:
				canvas.draw_string(f, p, a.word, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, col)


func _text(f: Font, pos: Vector2, text: String, fs: int, w: float, col: Color) -> void:
	canvas.draw_multiline_string(f, pos + Vector2(0, f.get_ascent(fs)), text, HORIZONTAL_ALIGNMENT_LEFT,
		w, fs, -1, col, TextServer.BREAK_MANDATORY | TextServer.BREAK_WORD_BOUND)


# ---------------------------------------------------------------- drawing

func _draw_board() -> void:
	var r := Rect2(Vector2.ZERO, canvas.size)
	canvas.draw_rect(r, Palette.BOARD_FRAME)
	canvas.draw_rect(r.grow(-FRAME * 0.45), Palette.BOARD_FRAME_DARK, false, 1.0)
	var board := r.grow(-FRAME)
	canvas.draw_rect(board, Palette.BOARD)
	# Where the eraser swept earlier sums off: wide, faint arcs.
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	var smudge := Color(Palette.BOARD_SMUDGE, 0.55)
	for i in int(board.size.x * board.size.y / 400000.0) + 2:
		var c := board.position + Vector2(rng.randf() * board.size.x, rng.randf() * board.size.y)
		var w := 220.0 + rng.randf() * 320.0
		var bow := rng.randf_range(-40.0, 40.0)
		var pts := PackedVector2Array()
		for k in 13:
			var t := k / 12.0
			pts.append(c + Vector2(t * w, sin(t * PI) * bow))
		canvas.draw_polyline(pts, smudge, 46.0 + rng.randf() * 20.0, true)
	if _boards.is_empty():
		return
	var inner := board.size.x - 2.0 * PAD
	var y := FRAME + PAD
	_text(_hand_bold, Vector2(FRAME + PAD, y), _title(), SIZES.head, inner, Palette.MARKER)
	var th := _height(_hand_bold, _title(), SIZES.head, inner)
	var tw := minf(_hand_bold.get_string_size(_title(), HORIZONTAL_ALIGNMENT_LEFT, -1, SIZES.head).x, inner)
	_wobble(Vector2(FRAME + PAD, y + th + 2.0), Vector2(FRAME + PAD + tw, y + th), Palette.MARKER, 3.0, 1)
	_text(_hand, Vector2(FRAME + PAD, y + th + 8.0), _subtitle(), SIZES.sub, inner, Palette.MARKER_FADED)
	for i in _placed.size():
		_draw_check(_boards[i], _placed[i], i)
	_draw_tray(board)


func _draw_check(b: Dictionary, p: Dictionary, seed: int) -> void:
	var x: float = p.x
	var w: float = p.w
	var title := String(b.title)
	_text(_hand_bold, Vector2(x, p.y), title, SIZES.title, w - 48.0, Palette.MARKER)
	var tw := minf(_hand_bold.get_string_size(title, HORIZONTAL_ALIGNMENT_LEFT, -1, SIZES.title).x, w - 48.0)
	_wobble(Vector2(x, p.y + p.title_h), Vector2(x + tw, p.y + p.title_h - 1.0), Palette.MARKER, 2.0, seed * 13 + 2)
	if int(b.state) >= 0:
		_mark(Vector2(x + w - 18.0, p.y + 16.0), int(b.state), seed)
	if p.has("source_y"):
		_text(_hand, Vector2(x, p.source_y), String(b.source), SIZES.source, w, Palette.MARKER_FADED)
	for l: Dictionary in p.lines:
		var kind: String = l.kind
		var pos := Vector2(x + float(l.x), l.y)
		if kind == "plot":
			var area := Rect2(pos, Vector2(l.w, float(l.h) - float(l.legend.h)))
			if b.plot.kind == "xy":
				_draw_xy(b.plot, area, seed)
			else:
				_draw_wall(b.plot, area, seed)
			_draw_legend(l.legend, Vector2(pos.x, area.end.y))
			continue
		var fl: Dictionary = l.flow
		match kind:
			Workings.GIVEN:
				_draw_flow(fl, pos, _hand, SIZES.step, Palette.MARKER)
			Workings.STEP:
				_draw_flow(fl, pos, _hand, SIZES.step, Palette.MARKER_BLUE)
			Workings.NOTE:
				_draw_flow(fl, pos, _hand, SIZES.step, Palette.MARKER_FADED)
			Workings.ANSWER:
				_box(Rect2(pos - Vector2(10, 6), Vector2(fl.w + 20.0, l.h + 12.0)), Palette.MARKER, seed * 31 + int(l.y))
				_draw_flow(fl, pos, _hand_bold, SIZES.step, Palette.MARKER)
			Workings.VERDICT:
				var col := Palette.marker_color(int(b.state))
				_mark(pos + Vector2(10, 11), int(b.state), seed + 50, 9.0)
				_draw_flow(fl, pos + Vector2(28, 0), _hand, SIZES.step, col)


## A line drawn by hand: a little sag and wander, the same every time for the same seed.
func _wobble(a: Vector2, b: Vector2, col: Color, width: float, seed: int) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed
	var n := maxi(3, int(a.distance_to(b) / 40.0))
	var normal := (b - a).orthogonal().normalized()
	var pts := PackedVector2Array()
	var phase := rng.randf() * TAU
	for i in n + 1:
		var t := float(i) / n
		pts.append(a.lerp(b, t) + normal * (sin(t * PI) * 1.5 + sin(t * 7.0 + phase) * 0.8))
	canvas.draw_polyline(pts, col, width, true)


## An answer's box, drawn as four strokes that overshoot at the corners.
func _box(r: Rect2, col: Color, seed: int) -> void:
	var o := 4.0
	var c := [r.position, Vector2(r.end.x, r.position.y), r.end, Vector2(r.position.x, r.end.y)]
	for i in 4:
		var a: Vector2 = c[i]
		var b: Vector2 = c[(i + 1) % 4]
		var d := (b - a).normalized() * o
		_wobble(a - d * 0.5, b + d, col, 2.0, seed + i)


# ---------------------------------------------------------------- plots

static func _ink(name: String) -> Color:
	return {blue = Palette.MARKER_BLUE, red = Palette.MARKER_RED, faded = Palette.MARKER_FADED}.get(name, Palette.MARKER)


## Legend rows under a chart: a sample of each labelled line, then its words.
func _legend(plot: Dictionary, w: float) -> Dictionary:
	var rows := []
	var h := 0.0
	for ln: Dictionary in plot.get("lines", []):
		if String(ln.label) == "":
			continue
		var fl := _flow(String(ln.label), _hand, SIZES.source, w - 44.0)
		rows.append({flow = fl, color = ln.color, dash = ln.dash, y = h})
		h += fl.h + 4.0
	return {rows = rows, h = h + (8.0 if h > 0.0 else 0.0)}


func _draw_legend(legend: Dictionary, at: Vector2) -> void:
	for r: Dictionary in legend.rows:
		var y: float = at.y + 8.0 + r.y + 9.0
		var col := _ink(r.color)
		_polyline(PackedVector2Array([Vector2(at.x + 4.0, y), Vector2(at.x + 34.0, y)]), col, 2.0, r.dash)
		_draw_flow(r.flow, Vector2(at.x + 44.0, at.y + 8.0 + r.y), _hand, SIZES.source, col)


## A polyline in marker, dashed or not.
func _polyline(pts: PackedVector2Array, col: Color, width: float, dash: bool) -> void:
	if pts.size() < 2:
		return
	if not dash:
		canvas.draw_polyline(pts, col, width, true)
		return
	var on := true
	var left := 8.0
	for i in pts.size() - 1:
		var a := pts[i]
		var b := pts[i + 1]
		while a.distance_to(b) > 0.01:
			var step := minf(left, a.distance_to(b))
			var c := a.move_toward(b, step)
			if on:
				canvas.draw_line(a, c, col, width, true)
			left -= step
			if left <= 0.0:
				on = not on
				left = 8.0 if on else 6.0
			a = c


## A chart in marker: axes with arrow heads, ticks (decades on a log axis), the lines clipped to
## the frame, and the design's point circled in its state's colour with its label.
func _draw_xy(plot: Dictionary, r: Rect2, seed: int) -> void:
	var xa: Dictionary = plot.x
	var ya: Dictionary = plot.y
	var area := Rect2(r.position + Vector2(62, 26), r.size - Vector2(62 + 18, 26 + 40))
	var tx := func(v: float) -> float:
		return area.position.x + (v - float(xa.min)) / (float(xa.max) - float(xa.min)) * area.size.x
	var ty := func(v: float) -> float:
		var t: float
		if ya.log:
			t = (log(maxf(v, 1e-300)) - log(float(ya.min))) / (log(float(ya.max)) - log(float(ya.min)))
		else:
			t = (v - float(ya.min)) / (float(ya.max) - float(ya.min))
		return area.end.y - clampf(t, -0.02, 1.02) * area.size.y
	var col := Palette.MARKER
	canvas.draw_rect(r, Palette.BOARD)   # wiped clean for the chart: no eraser streaks behind it
	var o := Vector2(area.position.x, area.end.y)
	_wobble(o, Vector2(area.end.x + 10.0, area.end.y), col, 2.0, seed * 7 + 1)
	_wobble(o, Vector2(area.position.x, area.position.y - 10.0), col, 2.0, seed * 7 + 2)
	_arrow_head(Vector2(area.end.x + 12.0, area.end.y), Vector2.RIGHT, col)
	_arrow_head(Vector2(area.position.x, area.position.y - 12.0), Vector2.UP, col)
	# Ticks.
	for v: float in _ticks(float(xa.min), float(xa.max), false):
		var x: float = tx.call(v)
		canvas.draw_line(Vector2(x, area.end.y), Vector2(x, area.end.y + 5.0), col, 1.5, true)
		var b := MathTeX.layout(_tick_text(v, false), 2)
		MathTeX.draw(canvas, b, Vector2(x - b.w / 2.0, area.end.y + 8.0 + b.asc), Palette.MARKER_FADED)
	for v: float in _ticks(float(ya.min), float(ya.max), ya.log):
		var y: float = ty.call(v)
		canvas.draw_line(Vector2(area.position.x - 5.0, y), Vector2(area.position.x, y), col, 1.5, true)
		var b := MathTeX.layout(_tick_text(v, ya.log), 2)
		MathTeX.draw(canvas, b, Vector2(area.position.x - 9.0 - b.w, y + b.asc * 0.4), Palette.MARKER_FADED)
	var xl := MathTeX.layout(String(xa.label), 1)
	MathTeX.draw(canvas, xl, Vector2(area.end.x - xl.w, area.end.y + 34.0 + xl.asc * 0.3), col)
	var yl := MathTeX.layout(String(ya.label), 1)
	MathTeX.draw(canvas, yl, Vector2(area.position.x + 10.0, r.position.y + yl.asc), col)
	# Lines; the parts above the top of the chart are left out.
	for ln: Dictionary in plot.lines:
		var pts := PackedVector2Array()
		for p: Vector2 in ln.pts:
			if p.y > float(ya.max) * 1.001:   # (Vector2 is single precision: a line ending on the top stays)
				_polyline(pts, _ink(ln.color), 2.2, ln.dash)
				pts = PackedVector2Array()
				continue
			pts.append(Vector2(tx.call(p.x), ty.call(p.y)))
		_polyline(pts, _ink(ln.color), 2.2, ln.dash)
	for pt: Dictionary in plot.points:
		var c := Vector2(tx.call(pt.p.x), ty.call(pt.p.y))
		var sc := Palette.marker_color(int(pt.state))
		canvas.draw_circle(c, 4.0, sc)
		canvas.draw_arc(c, 9.0, 0.0, TAU, 24, sc, 2.0, true)
		var fl := _flow(String(pt.label), _hand, SIZES.source, 240.0)
		var at := c + Vector2(14.0, -fl.h - 6.0)
		if at.x + fl.w > area.end.x:
			at.x = c.x - 14.0 - fl.w
		at.y = maxf(at.y, area.position.y - 20.0)
		canvas.draw_rect(Rect2(at - Vector2(3, 2), Vector2(fl.w + 6.0, fl.h + 4.0)), Color(Palette.BOARD, 0.92))
		_draw_flow(fl, at, _hand, SIZES.source, sc)


func _arrow_head(tip: Vector2, dir: Vector2, col: Color, s := 7.0) -> void:
	var back := -dir * s
	var side := dir.orthogonal() * s * 0.55
	canvas.draw_polyline(PackedVector2Array([tip + back + side, tip, tip + back - side]), col, 2.0, true)


## Round tick values: about five steps of 1, 2 or 5 times a power of ten; decades on a log axis.
static func _ticks(lo: float, hi: float, logscale: bool) -> Array:
	var out := []
	if logscale:
		for e in range(ceili(log(lo) / log(10.0) - 1e-9), floori(log(hi) / log(10.0) + 1e-9) + 1):
			out.append(pow(10.0, e))
		while out.size() > 6:   # every other decade when there are many
			var thin := []
			for i in range(0, out.size(), 2):
				thin.append(out[i])
			out = thin
		return out
	var raw := (hi - lo) / 5.0
	var mag := pow(10.0, floor(log(raw) / log(10.0)))
	var step := mag
	for m: float in [1.0, 2.0, 5.0, 10.0]:
		if m * mag >= raw:
			step = m * mag
			break
	var v := ceilf(lo / step - 1e-9) * step
	while v <= hi + 1e-9:
		out.append(v)
		v += step
	return out


static func _tick_text(v: float, logscale: bool) -> String:
	if logscale:
		return "10^{%d}" % roundi(log(v) / log(10.0))
	var s := snappedf(v, 0.01)
	return "%d" % roundi(s) if absf(s - roundf(s)) < 1e-6 else String.num(s)


## The crown wall's loads after Pedersen, as an engineer sketches them: the wall on the
## underlayer, the armour crest in front, still water and run-up levels; the wave pressure on
## its face (pi over y_eff above the armour, falling from V pi to nothing below it, the terms
## of Eq 5.206), the uplift under its base (Eq 5.208), and arrows for FH, FU and FG.
func _draw_wall(w: Dictionary, r: Rect2, seed: int) -> void:
	var col := Palette.MARKER
	var blue := Palette.MARKER_BLUE
	var red := Palette.MARKER_RED
	var hi := maxf(maxf(float(w.top), float(w.ru)), float(w.crest) + float(w.yeff)) + 0.6
	# From still water (often below the wall) to the top, with room for the uplift under the base.
	var lo := minf(float(w.base) - 0.35 * (hi - float(w.base)), float(w.swl) - 0.4)
	var k := minf((r.size.y - 30.0) / (hi - lo), 0.42 * r.size.x / maxf(float(w.b), 1.0))
	var x0 := r.position.x + r.size.x * 0.42   # the wall's sea-side face
	var lvl := func(z: float) -> float: return r.end.y - 16.0 - (z - lo) * k
	var yb: float = lvl.call(w.base)
	var yt: float = lvl.call(w.top)
	var yc: float = lvl.call(w.crest)
	var wx := float(w.b) * k
	# The armour crest in front of the wall and the underlayer under both, as real sections
	# draw them (Stonehaven, Ericeira): a tinted band per layer, a few stones outlined in the
	# armour, a sparse stipple in the underlayer.
	var front := maxf(r.position.x + 8.0, x0 - float(w.berm) * k)
	var armour := Rect2(front, yc, x0 - front, yb - yc)
	var under := Rect2(r.position.x + 8.0, yb, x0 + wx + 30.0 - r.position.x - 8.0, r.end.y - 8.0 - yb)
	canvas.draw_rect(armour, Color(Palette.MARKER_FADED, 0.16))
	canvas.draw_rect(under, Color(Palette.MARKER_FADED, 0.07))
	_stones(armour, seed + 11)
	_stipple(under, seed + 12)
	_wobble(Vector2(r.position.x, yb), Vector2(x0 + wx + 30.0, yb), Palette.MARKER_FADED, 1.5, seed + 3)
	_wobble(Vector2(front, yc), Vector2(x0, yc), col, 1.8, seed + 4)
	_label(MathTeX.layout(r"\text{underlayer}", 2), Vector2(x0 + wx + 34.0, yb + 14.0), Palette.MARKER_FADED)
	# Still water and the run-up it would reach.
	var ys: float = lvl.call(w.swl)
	_polyline(PackedVector2Array([Vector2(r.position.x, ys), Vector2(x0, ys)]), blue, 1.6, true)
	var tri := Vector2(r.position.x + 26.0, ys)
	canvas.draw_polyline(PackedVector2Array([tri + Vector2(-6, -10), tri + Vector2(6, -10), tri, tri + Vector2(-6, -10)]), blue, 1.6, true)
	_label(MathTeX.layout(r"\text{SWL}", 2), tri + Vector2(12, -2), blue)
	var yr: float = lvl.call(w.ru)
	if yr > r.position.y:
		_polyline(PackedVector2Array([Vector2(r.position.x, yr), Vector2(x0, yr)]), Palette.MARKER_FADED, 1.4, true)
		_label(MathTeX.layout(r"R_{u0.1\%}", 2), Vector2(r.position.x + 4.0, yr - 4.0), Palette.MARKER_FADED)
	# The wall: concrete with a few stones in it.
	var wall := Rect2(x0, yt, wx, yb - yt)
	canvas.draw_rect(wall, Palette.BOARD_SMUDGE)
	for i in 4:
		var a := wall.position + Vector2(wall.size.x, 0)
		var b := [wall.position, Vector2(wall.position.x, wall.end.y), wall.end, a]
		_wobble(b[i], b[(i + 1) % 4], col, 2.2, seed * 5 + i)
	var rocks := RandomNumberGenerator.new()
	rocks.seed = seed + 21
	for i in int(wall.size.x * wall.size.y / 2600.0) + 3:   # a few aggregate marks, not a pattern
		var c := wall.position + Vector2(rocks.randf() * wall.size.x, rocks.randf() * wall.size.y)
		var s := 3.0
		canvas.draw_polyline(PackedVector2Array([c + Vector2(-s, s), c + Vector2(0, -s), c + Vector2(s, s), c + Vector2(-s, s)]),
			Palette.MARKER_FADED, 1.0, true)
	var fh := float(w.fh)
	var pk := 0.30 * r.size.x / maxf(float(w.pi), 1.0)   # px per Pa
	if fh > 0.0:
		# Face pressure: pi over y_eff above the armour crest, V pi down to nothing below it.
		var pw := float(w.pi) * pk
		var ytop: float = lvl.call(float(w.crest) + float(w.yeff))
		var vw := float(w.v) * pw
		var shape := PackedVector2Array([Vector2(x0, ytop), Vector2(x0 - pw, ytop), Vector2(x0 - pw, yc),
			Vector2(x0 - vw, yc), Vector2(x0, yb)])
		canvas.draw_colored_polygon(shape, Palette.BOARD)
		canvas.draw_colored_polygon(shape, Color(blue, 0.10))
		_polyline(shape, blue, 1.8, false)
		var yy := ytop + 5.0
		while yy < yb - 4.0:   # little arrows onto the face
			var reach := pw if yy <= yc else vw * (yb - yy) / maxf(yb - yc, 1.0)
			if reach > 10.0:
				canvas.draw_line(Vector2(x0 - reach + 2.0, yy), Vector2(x0 - 3.0, yy), Color(blue, 0.6), 1.0, true)
				_arrow_head(Vector2(x0 - 2.0, yy), Vector2.RIGHT, Color(blue, 0.6), 4.0)
			yy += 14.0
		_label(MathTeX.layout(r"p_i = %s\ \text{kPa}" % _num(float(w.pi) / 1000.0), 2), Vector2(x0 - pw, ytop - 6.0), blue)
		_label(MathTeX.layout(r"y_{eff}", 2), Vector2(x0 - pw - 34.0, (ytop + yc) / 2.0 + 4.0), blue)
		# Uplift: pu at the sea side, nothing at the harbour side.
		var uh := maxf(float(w.pu) * pk * 0.5, 6.0)
		var up := PackedVector2Array([Vector2(x0, yb), Vector2(x0, yb + uh), Vector2(x0 + wx, yb)])
		canvas.draw_colored_polygon(up, Palette.BOARD)
		canvas.draw_colored_polygon(up, Color(blue, 0.10))
		_polyline(PackedVector2Array([up[0], up[1], up[2]]), blue, 1.8, false)
		var pul := MathTeX.layout(r"p_u = %s\ \text{kPa}" % _num(float(w.pu) / 1000.0), 2)
		_label(pul, Vector2(x0 - float(pul.w) - 10.0, yb + uh + 14.0), blue)
		# The forces.
		var yh: float = lvl.call(float(w.base) + float(w.lever))
		_force(Vector2(x0 - 64.0, yh), Vector2(x0 - 4.0, yh), red)
		_label(MathTeX.layout(r"F_H = %s" % _num(fh / 1000.0), 2), Vector2(x0 - 64.0, yh - 8.0), red)
		var xu := x0 + wx / 3.0
		_force(Vector2(xu, yb + uh + 30.0), Vector2(xu, yb + 3.0), red)
		_label(MathTeX.layout(r"F_U = %s" % _num(float(w.fu) / 1000.0), 2), Vector2(xu + 8.0, yb + uh + 32.0), red)
	else:
		_label(MathTeX.layout(r"\text{no wave load: } R_u < R_{ca}", 2), Vector2(r.position.x + 4.0, yc - 10.0), Palette.MARKER_FADED)
	var xg := x0 + wx / 2.0
	_force(Vector2(xg, yt + 10.0), Vector2(xg, yb - 6.0), col)
	_label(MathTeX.layout(r"F_G = %s" % _num(float(w.fg) / 1000.0), 2), Vector2(xg + 8.0, (yt + yb) / 2.0), col)
	_label(MathTeX.layout(r"\text{kN/m}", 2), Vector2(x0 + wx + 10.0, yt + 12.0), Palette.MARKER_FADED)


func _force(from: Vector2, to: Vector2, col: Color) -> void:
	canvas.draw_line(from, to, col, 3.0, true)
	_arrow_head(to, (to - from).normalized(), col, 10.0)


## A label on a clear patch of board, so lines and stones behind it don't hide it.
func _label(b: Dictionary, at: Vector2, col: Color) -> void:
	canvas.draw_rect(Rect2(at + Vector2(-3.0, -float(b.asc) - 2.0), Vector2(float(b.w) + 6.0, float(b.asc) + float(b.desc) + 4.0)),
		Color(Palette.BOARD, 0.92))
	MathTeX.draw(canvas, b, at, col)


## A handful of armour stones outlined along the top of a layer, close to the wall, as a
## drawing shows a few to say what the band is.
func _stones(area: Rect2, seed: int) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed
	var rad := clampf(area.size.y * 0.28, 4.0, 11.0)
	var x := area.end.x - rad * 1.2
	for i in 4:
		if x - rad < area.position.x:
			break
		var c := Vector2(x, area.position.y + rad * 1.05 + (rad * 1.6 if i % 2 == 1 else 0.0))
		if c.y + rad > area.end.y:
			c.y = area.position.y + rad * 1.05
		var pts := PackedVector2Array()
		for k in 8:
			var a := k * TAU / 8.0 + rng.randf() * 0.3
			pts.append(c + Vector2(cos(a), sin(a) * 0.8) * rad * rng.randf_range(0.82, 1.0))
		pts.append(pts[0])
		canvas.draw_polyline(pts, Palette.MARKER_FADED, 1.3, true)
		x -= rad * 2.1


## A sparse stipple of dots: the finer layer under the armour.
func _stipple(area: Rect2, seed: int) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed
	for i in int(area.size.x * area.size.y / 260.0):
		canvas.draw_circle(area.position + Vector2(rng.randf() * area.size.x, rng.randf() * area.size.y), 1.1,
			Color(Palette.MARKER_FADED, 0.55))


static func _num(x: float) -> String:
	return "%.1f" % x


## Tick (holds), exclamation mark (warning) or cross (fails), in a circle, in marker.
func _mark(c: Vector2, state: int, seed: int, r := 14.0) -> void:
	var col := Palette.marker_color(state)
	var rng := RandomNumberGenerator.new()
	rng.seed = seed
	var start := rng.randf() * TAU
	canvas.draw_arc(c, r, start, start + TAU * 0.96, 28, col, 2.0, true)
	var k := r * 0.55
	match state:
		Checks.GOOD:
			canvas.draw_polyline(PackedVector2Array([c + Vector2(-k, 0), c + Vector2(-k * 0.25, k * 0.75),
				c + Vector2(k, -k * 0.8)]), col, 2.5, true)
		Checks.WARN:
			canvas.draw_line(c + Vector2(0, -k), c + Vector2(0, k * 0.3), col, 2.5, true)
			canvas.draw_circle(c + Vector2(0, k * 0.85), 1.6, col)
		_:
			canvas.draw_line(c + Vector2(-k, -k) * 0.85, c + Vector2(k, k) * 0.85, col, 2.5, true)
			canvas.draw_line(c + Vector2(k, -k) * 0.85, c + Vector2(-k, k) * 0.85, col, 2.5, true)


## The tray along the bottom of the board, with three markers and the eraser in it.
func _draw_tray(board: Rect2) -> void:
	var y := board.end.y - TRAY * 0.55
	canvas.draw_rect(Rect2(board.position.x, y, board.size.x, TRAY * 0.55), Palette.BOARD_FRAME)
	canvas.draw_line(Vector2(board.position.x, y), Vector2(board.end.x, y), Palette.BOARD_FRAME_DARK, 1.0)
	var x := board.end.x - 360.0
	for col: Color in [Palette.MARKER, Palette.MARKER_BLUE, Palette.MARKER_RED]:
		var body := Rect2(x, y - 12.0, 92.0, 14.0)
		canvas.draw_rect(body, Palette.BOARD)
		canvas.draw_rect(body, Palette.BOARD_FRAME_DARK, false, 1.0)
		canvas.draw_rect(Rect2(x + 92.0, y - 11.0, 22.0, 12.0), col)
		canvas.draw_rect(Rect2(x + 30.0, y - 12.0, 6.0, 14.0), col)
		x += 128.0
	var eraser := Rect2(board.position.x + 40.0, y - 22.0, 120.0, 24.0)
	canvas.draw_rect(eraser, Palette.MARKER_FADED)
	canvas.draw_rect(Rect2(eraser.position.x, eraser.end.y - 7.0, eraser.size.x, 7.0), Palette.BOARD_SMUDGE)
