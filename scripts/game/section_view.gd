class_name SectionView
extends Control
## The breakwater's cross-section at true scale on squared paper, the sea in front of it, and
## grips to drag the crest, the slope, the crest width and the toe. Also plays a storm test:
## a JONSWAP wave train comes in, Swash works out how it runs up the slope and over the crest,
## and stones are pulled out as the formulas say they should be.

signal changed
signal storm_done(result: Dictionary)

const STORM_SECONDS := 30.0
const STORM_PACE := 1.5      # waves run this much faster than real ones
const BUILD_UP := 4.0        # s for the storm's waves to grow
const GRIP_PX := 14.0

var sec: Section
var site: Dictionary
var engineer := false

# world (m) -> screen: origin + Vector2(x, -y) * zoom
var zoom := 6.0
var origin := Vector2.ZERO
var _goal_zoom := 6.0
var _goal_origin := Vector2.ZERO
var _fitted := false

var _rocks: Rocks
var _top: Control
var _t := 0.0
var _calm: Array
var _bed_terms := {}     # Waves.over_bed for the view as it is (_sea_line)
var _bed_comps: Array = []
var _bed_key := []
var _comps: Array

var _hover := ""
var _drag := ""
var _drag_anchor := 0.0
var _mouse := Vector2.ZERO

var storm := {}             # the storm being tested; empty while designing
var _storm_t := 0.0
var _storm_sd := 0.0
var _storm_lost := 0.0      # stones or units the whole storm pulls out of one strip
var _moved := 0
var _over := 0
var _was_over := false
var _runup := -INF          # the latest run-up level (m CD), -INF when the slope is dry
var _done := false
var swash: Swash            # the water on the slope during a storm test
var _plunge := false        # breaking waves curl over here (Eq 5.138); steeper slopes: they surge
var _curl := {}             # the breaking wave: {crest, foot (m), v, t, speed}
var _foam := PackedFloat32Array()  # per swash cell, 0..1
var _spray := []            # drops: [position, velocity]
var _surf := PackedVector2Array()   # the sea surface this frame
var _sent_back := []        # the reflected wave at the left edge of the swash: [t, m], newest last


func setup(s: Section, brief: Dictionary) -> void:
	sec = s
	site = brief
	clip_contents = true
	mouse_filter = Control.MOUSE_FILTER_STOP
	_rocks = Rocks.new()
	add_child(_rocks)
	_top = Control.new()
	_top.set_anchors_preset(Control.PRESET_FULL_RECT)
	_top.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_top.draw.connect(_draw_top)
	add_child(_top)
	_calm = Waves.components(0.9, 7.0, Site.depth(site), 12, 3)
	_comps = _calm
	resized.connect(func() -> void: _fit(not _fitted))
	rebuild()


## The design changed: new stones, and the view eases to the new shape.
func rebuild() -> void:
	_rocks.build(sec)
	_fit(not _fitted)


func w2s(p: Vector2) -> Vector2:
	return origin + Vector2(p.x, -p.y) * zoom


func s2w(p: Vector2) -> Vector2:
	return Vector2((p.x - origin.x) / zoom, -(p.y - origin.y) / zoom)


func _frame() -> Rect2:
	var o := sec.outline()
	var toe := sec.toe_outline()
	var x0 := (toe[0].x if toe.size() > 0 else 0.0) - 20.0
	var x1 := o[3].x + 26.0   # harbour water and room for the level labels
	var y0 := minf(sec.seabed - 2.5, bed_at(x0) - 1.0)
	var y1 := maxf(sec.top(), float(site.water_level) + 6.0) + 6.0
	return Rect2(x0, y0, x1 - x0, y1 - y0)


func _fit(instant: bool) -> void:
	if size.x < 10.0 or sec == null:
		return
	var r := _frame()
	var avail := size - Vector2(64, 96)
	_goal_zoom = minf(avail.x / r.size.x, avail.y / r.size.y)
	# Centred across; the bed near the bottom, so spare height becomes sky (the meter sits there).
	var c := r.get_center()
	_goal_origin = Vector2(size.x / 2.0 - c.x * _goal_zoom, size.y - 40.0 + r.position.y * _goal_zoom)
	if instant:
		zoom = _goal_zoom
		origin = _goal_origin
		_fitted = true


func _process(delta: float) -> void:
	if sec == null:
		return
	_t += delta * (STORM_PACE if swash != null else 1.0)
	if _drag == "":
		var k := 1.0 - exp(-8.0 * delta)
		zoom = lerpf(zoom, _goal_zoom, k)
		origin = origin.lerp(_goal_origin, k)
	_rocks.position = origin
	_rocks.scale = Vector2(zoom, -zoom)
	if not storm.is_empty():
		_storm_step(delta)
	_surf = _surface()
	queue_redraw()
	_top.queue_redraw()


# ---------------------------------------------------------------- storm test

func start_storm(s: Dictionary) -> void:
	storm = s
	_storm_t = 0.0
	_moved = 0
	_over = 0
	_was_over = false
	_done = false
	var c := Checks.armour(site, sec, s)
	_storm_sd = c.sd
	_storm_lost = c.lost
	_comps = Waves.components(s.hs, Waves.TP_PER_TM * float(s.tm), Site.depth(site), 32,
		hash(s.name) % 1000)
	swash = Swash.new()
	swash.setup(sec, site.water_level, _comps, _t, 0.5, Waves.TP_PER_TM * float(s.tm), Overtopping.foreshore(site))
	_plunge = Stability.plunging(s.hs, s.tm, sec.cot, sec.permeability())
	_curl = {}
	_spray = []
	_foam.resize(swash.n)
	_foam.fill(0.0)
	swash.grow = 0.0
	_sent_back = []
	_rocks.build(sec)


func end_storm() -> void:
	storm = {}
	swash = null
	_comps = _calm
	_runup = -INF
	_rocks.build(sec)


func storm_progress() -> float:
	return clampf(_storm_t / STORM_SECONDS, 0.0, 1.0)


func storm_moved() -> int:
	return _moved


func _storm_step(delta: float) -> void:
	_storm_t += delta
	var swl: float = site.water_level
	var hs: float = storm.hs
	swash.grow = smoothstep(0.0, BUILD_UP, _storm_t)
	swash.advance(delta * STORM_PACE)
	_break(delta * STORM_PACE)
	_sent_back.append([swash.t, swash.eta_out])
	if _sent_back.size() > 600:
		_sent_back = _sent_back.slice(200)
	_runup = swash.runup()
	var over := swash.h[swash.n - 1] > Swash.WET
	if over and not _was_over:
		_over += 1
	_was_over = over
	# After the report the sea keeps running until the player goes back; no more stones go.
	if _done:
		return
	# Damage grows with the square root of the number of waves (Eq 5.136): stones go on the
	# big run-ups, so many that the count matches what the check says one strip loses.
	var due := int(round(_storm_lost * sqrt(storm_progress())))
	var big := _runup > swl + 0.4 * hs
	if _moved < due and (big or storm_progress() >= 1.0):
		var level := swl - randf_range(0.2, 1.0) * hs
		var toe := sec.toe_outline()
		var x_rest := (toe[0].x if toe.size() > 0 else 0.0) - randf_range(1.0, 7.0)
		if _rocks.knock(sec, level, x_rest):
			_moved += 1
		else:
			_moved = due
	if storm_progress() >= 1.0 and _moved >= due:
		_done = true
		var q := Overtopping.section_q(sec, hs, storm.tm, swl)
		var c := Checks.armour(site, sec, storm)
		storm_done.emit({storm = storm, sd = _storm_sd, moved = _moved, overtopped = _over, q = q, spilled = swash.over,
			state = c.state, check = c})


# ---------------------------------------------------------------- drawing

func _draw() -> void:
	if sec == null:
		return
	draw_rect(Rect2(Vector2.ZERO, size), Palette.PAPER)
	_grid()
	_sea()
	# The bed under everything: flat under the breakwater and the harbour, falling out to sea.
	var line := _bed_line()
	var bed := line.duplicate()
	bed.append(Vector2(size.x, size.y))
	bed.append(Vector2(0, size.y))
	draw_colored_polygon(bed, Palette.BED)
	draw_polyline(line, Palette.BED_LINE, 1.0)
	if Scour.on_sand(site):
		_sand_band()


## The seabed at x (m): the site's level from the toe's seaward edge landward, below it falling
## at the site's bottom slope.
func bed_at(x: float) -> float:
	return sec.seabed - Overtopping.foreshore(site) * maxf(_scour_x() - x, 0.0)


## The bed's top edge across the view, on screen: from the left edge to the toe, then flat.
func _bed_line() -> PackedVector2Array:
	var x_l := s2w(Vector2(0, 0)).x
	var x_t := _scour_x()
	var pts := PackedVector2Array([w2s(Vector2(x_l, bed_at(x_l)))])
	if x_t > x_l:
		pts.append(w2s(Vector2(x_t, sec.seabed)))
	pts.append(Vector2(size.x, w2s(Vector2(0, sec.seabed)).y))
	return pts


## Where the scour hole's deepest point lies: the seaward edge of the toe (or of the armour).
func _scour_x() -> float:
	var toe := sec.toe_outline()
	if toe.size() > 0:
		return toe[0].x
	return sec.outline()[0].x


## Sand in front of the structure: a tinted band under the seabed line with a few specks.
func _sand_band() -> void:
	var x_end := w2s(Vector2(_scour_x(), 0)).x
	if x_end <= 0.0:
		return
	var depth := 1.2 * zoom
	var top_l := w2s(Vector2(s2w(Vector2.ZERO).x, bed_at(s2w(Vector2.ZERO).x)))
	var top_r := w2s(Vector2(_scour_x(), sec.seabed))
	draw_colored_polygon(PackedVector2Array([top_l, top_r, top_r + Vector2(0, depth), top_l + Vector2(0, depth)]),
		Color(Palette.SAND, 0.45))
	var x := 5.0
	var k := 0
	while x < x_end:
		var bed_y := w2s(Vector2(0, bed_at(s2w(Vector2(x, 0)).x))).y
		var y := bed_y + 4.0 + fmod(float(k) * 7.3, maxf(depth - 6.0, 4.0))
		draw_rect(Rect2(x, y, 2.0, 2.0), Palette.SAND_SPECK)
		x += 9.0 + float(k % 3) * 3.0
		k += 1


## The design storm's scour hole: a dashed bed line dipping into a hole at the toe's seaward edge.
func _scour_hole(font: Font) -> void:
	var hole := Scour.hole(site, sec, Site.worst(site))
	var d: float = hole.depth
	if d <= 0.05:
		return
	var x0 := _scour_x()
	var side := 2.0 * d   # 1:2 sides, game drawing
	var pts := PackedVector2Array([
		w2s(Vector2(x0 - side, bed_at(x0 - side))),
		w2s(Vector2(x0, sec.seabed - d)),
		w2s(Vector2(x0 + 0.01, sec.seabed))])
	var lined := Scour.covered(sec) >= d
	var col: Color = Palette.GOOD if lined else Palette.BAD
	_top.draw_colored_polygon(pts, Color(col, 0.18))
	_top.draw_dashed_line(pts[0], pts[1], col, 1.5, 5.0)
	var text := "scour hole %.1f m, lined by the toe" % d if lined else "scour hole %.1f m: undermines the toe" % d
	var w := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, 14).x
	var at := Vector2(maxf(pts[1].x - w - 8.0, 8.0), pts[1].y + 22.0)   # kept on screen when zoomed in
	_top.draw_string(font, at, text, HORIZONTAL_ALIGNMENT_LEFT, -1, 14, col)


func _grid() -> void:
	var w0 := s2w(Vector2.ZERO)
	var w1 := s2w(size)
	var minor := PackedVector2Array()
	var major := PackedVector2Array()
	var step := 1.0 if zoom >= 5.0 else 5.0
	var x := floorf(w0.x / step) * step
	while x <= w1.x:
		var sx := w2s(Vector2(x, 0)).x
		var l := major if is_zero_approx(fmod(absf(x), 5.0)) else minor
		l.append(Vector2(sx, 0))
		l.append(Vector2(sx, size.y))
		x += step
	var y := floorf(w1.y / step) * step
	while y <= w0.y:
		var sy := w2s(Vector2(0, y)).y
		var l := major if is_zero_approx(fmod(absf(y), 5.0)) else minor
		l.append(Vector2(0, sy))
		l.append(Vector2(size.x, sy))
		y += step
	if minor.size() > 0:
		draw_multiline(minor, Palette.GRID, 1.0)
	if major.size() > 0:
		draw_multiline(major, Palette.GRID_MAJOR, 1.0)


## The waves at n points step apart from x, now: shoaling over the sloping bed in front of
## the toe (Waves.over_bed). Its terms are kept while the view and the waves stay the same.
func _sea_line(comps: Array, x: float, step: float, n: int) -> PackedFloat32Array:
	var m := Overtopping.foreshore(site)
	if m <= 0.0:
		return Waves.profile(comps, x, step, n, _t)
	var key := [x, step, n, _scour_x(), m]
	if not is_same(comps, _bed_comps) or key != _bed_key:
		_bed_terms = Waves.over_bed(comps, x, step, n, _scour_x(), Site.depth(site), m)
		_bed_comps = comps
		_bed_key = key
	return Waves.profile_over(comps, _bed_terms, _t)


## The sea surface from the left edge until it meets the front slope. Also sets the run-up.
func _surface() -> PackedVector2Array:
	var swl: float = site.water_level
	var pts := PackedVector2Array()
	var o := sec.outline()
	var x := s2w(Vector2.ZERO).x
	var step := 8.0 / zoom
	if swash != null:
		return _storm_surface(x, step)
	_runup = -INF
	var eta := _sea_line(_comps, x, step, maxi(ceili((o[1].x - x) / step), 0))
	for e in eta:
		var y := swl + e
		var slope_y := sec.seabed + x / sec.cot
		if x >= 0.0 and y <= slope_y:
			pts.append(Vector2(x, slope_y))
			# The tongue runs on up the slope past where the wave meets it (about 1.6 times
			# the wave's height there above still water: a rough run-up for rock slopes).
			if slope_y > swl:
				_runup = swl + 1.6 * (slope_y - swl)
			break
		pts.append(Vector2(x, y))
		x += step
	return pts


## Breaking waves: the solver says when and where; the falling lip, foam and drops are drawn
## from its speeds.
func _break(dt: float) -> void:
	# Foam rides with the water and fades.
	var next := _foam.duplicate()
	for i in swash.n:
		var u := swash.m[i] / swash.h[i] if swash.h[i] > 0.05 else 0.0
		var from := clampi(int(round(i - u * dt / swash.dx)), 0, swash.n - 1)
		next[i] = maxf(_foam[from] - 0.35 * dt, 0.0) if swash.h[i] > 0.03 else 0.0
	_foam = next
	var b := swash.breaking()
	if b.is_empty():
		_curl = {}
	else:
		for i in range(b.crest, b.foot + 1):
			_foam[i] = 1.0
		var crest := Vector2(swash.x_of(b.crest), swash.level(b.crest))
		var foot := Vector2(swash.x_of(b.foot), swash.level(b.foot))
		_curl = {crest = crest, foot = foot, speed = b.speed, t = _curl.get("t", 0.0) + dt}
		if _plunge:
			# Where the lip lands it throws water up.
			var fall := sqrt(2.0 * maxf(crest.y - foot.y, 0.1) / Swash.G)
			if _curl.t > fall:
				for k in 2:
					_spray.append([foot, Vector2(b.speed * randf_range(0.3, 0.9), sqrt(Swash.G * b.height) * randf_range(0.4, 1.1))])
		elif randf() < 0.5:
			_spray.append([crest, Vector2(b.speed * randf_range(0.4, 0.8), randf_range(0.5, 2.5))])
	for d: Array in _spray:
		d[0] += d[1] * dt
		d[1].y -= Swash.G * dt
	_spray = _spray.filter(func(d: Array) -> bool:
		var i := int((d[0].x - swash.x0) / swash.dx)
		return i >= 0 and i < swash.n and d[0].y > swash.level(i) - 0.1)


## The lip of a plunging wave: thrown forward from the crest, falling freely, longer the
## longer it has been breaking, until it meets the water in front.
func _draw_lip() -> void:
	if _curl.is_empty() or not _plunge:
		return
	var crest: Vector2 = _curl.crest
	var drop: float = crest.y - (_curl.foot as Vector2).y
	var reach := minf(_curl.t, sqrt(2.0 * drop / Swash.G))
	var v: float = 0.45 * _curl.speed      # ahead of the wave itself, which moves on too
	var thick := 0.28 * drop
	var last := []
	for k in 13:
		var s := reach * k / 12.0
		var p := crest + Vector2(v * s, -0.5 * Swash.G * s * s)
		var way := Vector2(v, -Swash.G * s).normalized()
		var in_ := p + Vector2(way.y, -way.x) * thick * (1.0 - 0.85 * k / 12.0)
		var now := [w2s(p), w2s(in_)]
		if not last.is_empty() and last[0].distance_to(now[0]) > 0.3:
			_top.draw_colored_polygon(PackedVector2Array([last[0], now[0], now[1], last[1]]),
				Palette.SURFACE.lerp(Palette.FOAM, k / 12.0))
			_top.draw_line(last[0], now[0], Palette.FOAM, 1.5, true)
		last = now


## In a storm: the incoming train plus what the slope sends back, then the solved water.
func _storm_surface(x: float, step: float) -> PackedVector2Array:
	var pts := PackedVector2Array()
	var swl: float = site.water_level
	var c := sqrt(Swash.G * Site.depth(site))
	for e in _sea_line(_comps, x, step, maxi(ceili((swash.x0 - x) / step), 0)):
		pts.append(Vector2(x, swl + swash.grow * e + _sent(_t - (swash.x0 - x) / c)))
		x += step
	for i in swash.n:
		if swash.h[i] <= Swash.WET:
			break
		pts.append(Vector2(swash.x_of(i), swash.level(i)))
	return pts


## The reflected wave that left the slope at time t.
func _sent(t: float) -> float:
	if _sent_back.is_empty() or t < _sent_back[0][0]:
		return 0.0
	var lo := 0
	var hi := _sent_back.size() - 1
	while hi - lo > 1:
		var mid := (lo + hi) / 2
		if _sent_back[mid][0] <= t:
			lo = mid
		else:
			hi = mid
	return _sent_back[lo][1]


func _sea() -> void:
	var swl: float = site.water_level
	var surf := _surf
	if surf.size() < 2:
		return
	var o := sec.outline()
	var poly := PackedVector2Array()
	for p in surf:
		if poly.size() > 0 and p.y > swl and p.x > (swl - sec.seabed) * sec.cot:
			break     # the tongue up the slope is drawn over the stones
		poly.append(w2s(p))
	# Across inside the breakwater (hidden by the stones) to the calm harbour behind it.
	var rear_x := o[3].x - (swl - sec.seabed) * Section.REAR_COT
	poly.append(w2s(Vector2(rear_x, swl)))
	poly.append(Vector2(size.x, w2s(Vector2(0, swl)).y))
	# Down past the bed, which is drawn over it (it falls away seaward).
	var bed := w2s(Vector2(0, sec.seabed)).y
	poly.append(Vector2(size.x, size.y))
	poly.append(Vector2(0, size.y))
	var colors := PackedColorArray()
	for p in poly:
		var depth := clampf((p.y - w2s(Vector2(0, swl)).y) / maxf(bed - w2s(Vector2(0, swl)).y, 1.0), 0.0, 1.0)
		colors.append(Palette.SEA.lerp(Palette.SEA_DEEP, depth))
	draw_polygon(poly, colors)


## The crown wall: a concrete block on the crest, lift joints marked every metre.
func _wall() -> void:
	var w := sec.wall_outline()
	if w.is_empty():
		return
	# An upright rectangle: drawn as one, so that a sliver (while dragging) never fails to triangulate.
	var box := Rect2(w2s(w[1]), Vector2.ZERO).expand(w2s(w[3]))
	if box.size.x < 0.5 or box.size.y < 0.5:
		return
	_top.draw_rect(box, Palette.CONCRETE)
	var y := ceilf(w[0].y)
	while y < w[1].y - 0.2:
		_top.draw_line(w2s(Vector2(w[0].x, y)), w2s(Vector2(w[3].x, y)), Palette.CONCRETE.darkened(0.15), 1.0)
		y += 1.0
	_top.draw_rect(box, Palette.CONCRETE_LINE, false, 1.5, true)


func _draw_top() -> void:
	if sec == null:
		return
	var swl: float = site.water_level
	var font := get_theme_default_font()
	var surf := _surf
	_wall()
	var line := PackedVector2Array()
	for p in surf:
		line.append(w2s(p))
	if line.size() > 1:
		_top.draw_polyline(line, Palette.SURFACE, 2.0, true)
	_heat()
	_tongue(surf)
	# Levels on the right.
	var o := sec.outline()
	var right := size.x - 12.0
	if sec.has_wall():   # one label: the two levels lie too close to tell apart
		_level("wall top %+.1f m, crest %+.1f m" % [sec.top(), sec.crest], w2s(Vector2(o[2].x, sec.top())).y, right, font, Palette.DIM)
	else:
		_level("crest %+.1f m" % sec.crest, w2s(Vector2(o[2].x, sec.crest)).y, right, font, Palette.DIM)
	_level("design water level %+.1f m" % swl, w2s(Vector2(0, swl)).y, right, font, Palette.SURFACE)
	_level("seabed %+.1f m, 1:%d seaward" % [sec.seabed, roundi(1.0 / Overtopping.foreshore(site))], w2s(Vector2(0, sec.seabed)).y, right, font, Palette.BED_LINE)
	if Scour.on_sand(site):
		_scour_hole(font)
	if engineer:
		_dims(font)
	if storm.is_empty():
		_grips(font)
	else:
		_meter(font)


func _level(text: String, y: float, right: float, font: Font, col: Color) -> void:
	var w := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, 14).x
	_top.draw_dashed_line(Vector2(right - w - 60, y), Vector2(right - w - 8, y), col, 1.0, 4.0)
	_top.draw_string(font, Vector2(right - w, y + 5), text, HORIZONTAL_ALIGNMENT_LEFT, -1, 14, col)


## Wave load along the front slope: highest a little under still water (the zone the
## damage formula's eroded area sits in), scaled by the storm. Shown in storms and Engineer view.
func _heat() -> void:
	var st: Dictionary = storm if not storm.is_empty() else (Site.worst(site) if engineer else {})
	if st.is_empty():
		return
	var swl: float = site.water_level
	var hs: float = st.hs
	var o := sec.outline()
	var n := 40
	var normal := Vector2(-1.0, sec.cot).normalized() * Vector2(1, -1)   # outward, screen space
	for i in n:
		var a := o[0].lerp(o[1], float(i) / n)
		var b := o[0].lerp(o[1], float(i + 1) / n)
		var y := (a.y + b.y) / 2.0
		var k := exp(-pow((y - (swl - 0.25 * hs)) / (0.9 * hs), 2.0)) * hs / float(Site.worst(site).hs)
		if k < 0.05:
			continue
		var col := Palette.LOAD_LOW.lerp(Palette.LOAD_HIGH, k)
		col.a = 0.35 + 0.5 * k
		_top.draw_line(w2s(a) + normal * 5.0, w2s(b) + normal * 5.0, col, 5.0)


## Run-up film on the slope, and spray over the crest when it overtops.
func _tongue(surf: PackedVector2Array) -> void:
	if swash != null:
		_film()
		return
	if surf.is_empty() or _runup == -INF:
		return
	var start: Vector2 = surf[surf.size() - 1]
	var top := minf(_runup, sec.crest)
	if top <= start.y:
		return
	var end := Vector2((top - sec.seabed) * sec.cot, top)
	var normal := Vector2(-1.0, sec.cot).normalized() * Vector2(1, -1)
	var a := w2s(start)
	var b := w2s(end)
	_top.draw_colored_polygon(PackedVector2Array([a, b, b + normal * 3.0, a + normal * 7.0]),
		Color(Palette.SURFACE, 0.8))
	if _runup > sec.crest:
		var o := sec.outline()
		var reach := clampf((_runup - sec.crest) * 3.0, 1.0, sec.crest_width + 6.0)
		var rng := RandomNumberGenerator.new()
		rng.seed = int(_t * 20.0)
		for i in 18:
			var p := Vector2(o[1].x + rng.randf() * reach, sec.crest + rng.randf_range(0.3, 2.5))
			_top.draw_circle(w2s(p), rng.randf_range(1.5, 3.5), Color(Palette.FOAM, 0.85))


## The water on the slope and the crest as solved, over the stones; white where it runs fast
## and thin, and falling off the back of the crest.
func _film() -> void:
	var from := maxi(int((0.0 - swash.x0) / swash.dx), 0)
	var top := PackedVector2Array()
	var low := PackedVector2Array()
	var cols := PackedColorArray()
	for i in range(from, swash.n):
		var wet: bool = swash.h[i] > 0.04
		if wet:
			top.append(w2s(Vector2(swash.x_of(i), swash.level(i))))
			low.append(w2s(Vector2(swash.x_of(i), swash.bed[i])))
			var u := absf(swash.m[i]) / swash.h[i]
			var thin := clampf(1.6 - swash.h[i] / 2.0, 0.0, 1.0)     # none over deep water: the sea is drawn there
			var white := clampf((u - 2.0) / 5.0, 0.0, 1.0) * thin
			cols.append(Color(Palette.SURFACE.lerp(Palette.FOAM, white), 0.25 * thin + 0.55 * white))
		if (not wet or i == swash.n - 1) and top.size() > 0:
			for j in top.size() - 1:
				# Two triangles: at a step (the crown wall's face) a quad would cross itself.
				var a := low[j] + Vector2(0, 0.5)
				var b := low[j + 1] + Vector2(0, 0.5)
				var c3 := PackedColorArray([cols[j], cols[j], cols[j]])
				_top.draw_primitive(PackedVector2Array([top[j], top[j + 1], b]), c3, PackedVector2Array())
				_top.draw_primitive(PackedVector2Array([top[j], b, a]), c3, PackedVector2Array())
			if top.size() > 1:
				_top.draw_polyline(top, Palette.SURFACE, 1.5, true)
			top.clear()
			low.clear()
			cols.clear()
	for i in range(from, swash.n - 1):
		if _foam[i] > 0.02 and swash.h[i] > 0.03 and swash.h[i + 1] > 0.03:
			var a := w2s(Vector2(swash.x_of(i), swash.level(i)))
			var b := w2s(Vector2(swash.x_of(i + 1), swash.level(i + 1)))
			var deep := minf(0.35 * swash.h[i], 0.9) * zoom * _foam[i]
			_top.draw_colored_polygon(PackedVector2Array([a, b, b + Vector2(0, deep + 1.0), a + Vector2(0, deep + 1.0)]),
				Color(Palette.FOAM, 0.75 * _foam[i]))
	_draw_lip()
	for d: Array in _spray:
		_top.draw_circle(w2s(d[0]), 1.8, Color(Palette.FOAM, 0.9))
	var spill: float = swash.h[swash.n - 1]
	if spill > 0.04:
		var o := sec.outline()
		var speed := absf(swash.m[swash.n - 1]) / spill
		var rng := RandomNumberGenerator.new()
		rng.seed = int(_t * 20.0)
		for k in int(clampf(spill * 30.0, 4.0, 40.0)):
			var s := rng.randf() * 1.3      # seconds since it left the edge
			var p := o[2] + Vector2(speed * s, 0.5 * spill - 4.9 * s * s)
			var slope_y := o[2].y - (p.x - o[2].x) / Section.REAR_COT
			p.y = maxf(p.y, slope_y + rng.randf() * 0.3)
			if p.y > float(site.water_level):
				_top.draw_circle(w2s(p), rng.randf_range(1.2, 3.0), Color(Palette.FOAM, 0.85))


## Engineer view: depth, freeboard, slope, layer sizes, water over the toe.
func _dims(font: Font) -> void:
	var swl: float = site.water_level
	var o := sec.outline()
	var col := Palette.DIM
	var x_l := s2w(Vector2(40, 0)).x
	var b := bed_at(x_l)
	_vdim(x_l, b, swl, "h %.1f m" % (swl - b), font)   # here, on the falling bed
	# Freeboard: in front of the slope, where it meets the water.
	_vdim((swl - sec.seabed) * sec.cot - 6.0, swl, sec.top(), "Rc %.1f m" % (sec.top() - swl), font, true)
	var mid := o[0].lerp(o[1], 0.35)
	var s := w2s(mid) + Vector2(-80, -8)
	_top.draw_string(font, s, "1:%.2f" % sec.cot, HORIZONTAL_ALIGNMENT_LEFT, -1, 14, col)
	# Layer callouts in the sky, with leaders down to the layer.
	var ag := Gradings.find(sec.armour)
	var sky := w2s(o[1]) + Vector2(-260, -70)
	var slope_pt := o[0].lerp(o[1], 0.8) + Vector2(-0.25, 0.25) * sec.armour_t()
	_callout(font, sky, w2s(slope_pt),
		"armour %s: Dn50 %.2f m, layer %.1f m" % [ag.name, sec.armour_dn(), sec.armour_t()])
	if sec.under != "":
		var ug := Gradings.find(sec.under)
		var p := sec.outline(sec.armour_t() + sec.under_t() / 2.0)
		if p.size() > 0:
			_callout(font, sky + Vector2(0, 22), w2s(p[1].lerp(p[2], 0.5)),
				"underlayer %s: layer %.1f m" % [ug.name, sec.under_t()])
	if sec.rear != "":
		var back := sec.line(sec.rear_t() / 2.0, sec.rear_t() / 2.0, "rear")
		if back.size() > 1:
			_callout(font, w2s(o[2]) + Vector2(120, -70), w2s(back[0].lerp(back[1], 0.3)),
				"harbour side %s: Dn50 %.2f m, layer %.1f m" % [sec.rear_g().name, sec.rear_dn(), sec.rear_t()])
	var toe := sec.toe_outline()
	if toe.size() > 0:
		_vdim(toe[0].x - 3.0, sec.toe_top, swl, "ht %.1f m" % (swl - sec.toe_top), font)


func _callout(font: Font, at: Vector2, to: Vector2, text: String) -> void:
	var w := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, 14).x
	var end := at + Vector2(w + 6, -5)
	_top.draw_line(end, to, Color(Palette.DIM, 0.6), 1.0, true)
	_top.draw_circle(to, 2.5, Palette.DIM)
	_top.draw_string(font, at, text, HORIZONTAL_ALIGNMENT_LEFT, -1, 14, Palette.DIM)


## A vertical dimension; its label to the right, or to the left when that side is in the way.
func _vdim(x: float, y0: float, y1: float, text: String, font: Font, left := false) -> void:
	var a := w2s(Vector2(x, y0))
	var b := w2s(Vector2(x, y1))
	_top.draw_line(a, b, Palette.DIM, 1.0)
	for p in [a, b]:
		_top.draw_line(p - Vector2(5, 0), p + Vector2(5, 0), Palette.DIM, 1.0)
	var w := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, 14).x
	var at := (a + b) / 2.0 + (Vector2(-w - 8, 5) if left else Vector2(8, 5))
	_top.draw_string(font, at, text, HORIZONTAL_ALIGNMENT_LEFT, -1, 14, Palette.DIM)


## The storm's mean overtopping against the limit behind, on a log scale (top left).
func _meter(font: Font) -> void:
	var swl: float = site.water_level
	var q := Overtopping.section_q(sec, storm.hs, storm.tm, swl)
	var lim: float = Overtopping.LIMITS[site.behind].q
	var r := Rect2(16, 16, 260, 10)
	var f := func(v: float) -> float: return clampf((log(maxf(v, 1e-7)) / log(10.0) + 7.0) / 7.0, 0.0, 1.0)
	_top.draw_string(font, Vector2(r.position.x, r.position.y + 2), "Water over the wall" if sec.has_wall() else "Water over the crest",
		HORIZONTAL_ALIGNMENT_LEFT, -1, 14, Palette.TEXT)
	r.position.y += 12
	_top.draw_rect(r, Palette.RAISED)
	var col := Palette.GOOD if q <= lim else Palette.BAD
	_top.draw_rect(Rect2(r.position, Vector2(r.size.x * f.call(q), r.size.y)), col)
	var lx: float = r.position.x + r.size.x * f.call(lim)
	_top.draw_line(Vector2(lx, r.position.y - 4), Vector2(lx, r.end.y + 4), Palette.TEXT, 2.0)
	_top.draw_string(font, Vector2(r.position.x, r.end.y + 20),
		"%.1f l/s per m, limit %s" % [q * 1000.0, Checks._num(lim * 1000.0)],
		HORIZONTAL_ALIGNMENT_LEFT, -1, 14, Palette.MUTED)


# ---------------------------------------------------------------- grips

func _grip_points() -> Dictionary:
	var o := sec.outline()
	var swl: float = site.water_level
	var g := {
		crest = (o[1] + o[2]) / 2.0,
		width = o[2],
		slope = Vector2((swl - sec.seabed) * sec.cot, swl),
	}
	var toe := sec.toe_outline()
	if toe.size() > 0:
		g.toe = (toe[1] + toe[2]) / 2.0
	return g


const GRIP_TIPS := {crest = "Crest level", width = "Crest width", slope = "Front slope", toe = "Toe level"}


func _grips(font: Font) -> void:
	for k: String in _grip_points():
		var p := w2s(_grip_points()[k])
		var hot := k == _hover or k == _drag
		var r := Rect2(p - Vector2(6, 6), Vector2(12, 12))
		_top.draw_rect(r, Palette.GRIP if hot else Color(Palette.GRIP, 0.55), hot)
		if not hot:
			_top.draw_rect(r, Palette.GRIP, false, 1.5)
	var k := _drag if _drag != "" else _hover
	if k != "":
		var text: String = GRIP_TIPS[k] + ": " + {
			crest = "%+.1f m" % sec.crest, width = "%.1f m" % sec.crest_width,
			slope = "1:%.2f" % sec.cot, toe = "%+.1f m" % sec.toe_top}[k]
		var p := _mouse + Vector2(16, -12)
		var w := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, 14).x
		_top.draw_rect(Rect2(p - Vector2(8, 18), Vector2(w + 16, 26)), Palette.RAISED)
		_top.draw_string(font, p, text, HORIZONTAL_ALIGNMENT_LEFT, -1, 14, Palette.TEXT)


func _gui_input(e: InputEvent) -> void:
	if sec == null or not storm.is_empty():
		return
	if e is InputEventMouseMotion:
		_mouse = e.position
		if _drag != "":
			_drag_to(e.position)
		else:
			_hover = ""
			var near := GRIP_PX
			var grips := _grip_points()
			for k: String in grips:
				var d := w2s(grips[k]).distance_to(e.position)
				if d <= near:
					near = d
					_hover = k
			mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND if _hover != "" else Control.CURSOR_ARROW
	elif e is InputEventMouseButton and e.button_index == MOUSE_BUTTON_LEFT:
		if e.pressed and _hover != "":
			_drag = _hover
			# The slope turns about the crest's front corner, which stays put on screen.
			_drag_anchor = w2s(sec.outline()[1]).x
			accept_event()
		elif not e.pressed and _drag != "":
			_drag = ""
			_fit(false)


func _drag_to(p: Vector2) -> void:
	var w := s2w(p)
	var swl: float = site.water_level
	var before := [sec.crest, sec.crest_width, sec.cot, sec.toe_top]
	match _drag:
		"crest":
			sec.crest = clampf(snappedf(w.y, 0.5), swl + 1.0, swl + 16.0)
		"width":
			sec.crest_width = clampf(snappedf(w.x - sec.outline()[1].x, 0.5), 3.0, 20.0)
		"slope":
			var old := sec.cot
			var cot := (_drag_anchor - p.x) / ((sec.crest - swl) * zoom)
			sec.cot = clampf(snappedf(cot, 0.25), 1.5, 4.0)
			# Keep the crest where it was on screen: the toe is at x = 0, so the shape moved.
			origin.x -= (sec.cot - old) * sec.height() * zoom
		"toe":
			sec.toe_top = clampf(snappedf(w.y, 0.5), sec.seabed + 1.0, swl - 2.0)
	if before != [sec.crest, sec.crest_width, sec.cot, sec.toe_top]:
		_rocks.build(sec)
		changed.emit()
