class_name BuildView
extends Control
## The building site from above at true scale: the breakwater growing out from the shore, the
## plant at work, the sea coming in from the top, and a chart of the waves with the forecast.

const PAST := 45           # days of waves shown
const HS_TOP := 4.0        # m, top of the chart
const GUTTER := 122.0      # px left of the bars, for the limit labels
const FLASH := 2.5         # s

var build: Build
var day_part := 0.0        # 0..1 through the current day, for smooth movement
var running := false

var _sea: ColorRect
var _stones: Node2D
var _top: Control
var _t := 0.0
var _phase := 0.0
var _hs := 0.5
var _zoom := 2.0
var _origin := Vector2.ZERO
var _at := {}              # "plant id/number" -> shown world position
var _flash := {}           # stretch -> seconds since the sea hit it
var _hover := -1
var _fc := PackedFloat32Array()   # the forecast ...
var _risky := []                  # ... and which days of it would wash stone out
var _mouse := Vector2.ZERO


func _ready() -> void:
	clip_contents = true
	_sea = ColorRect.new()
	_sea.set_anchors_preset(Control.PRESET_FULL_RECT)
	_sea.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var m := ShaderMaterial.new()
	m.shader = load("res://scripts/game/sea.gdshader")
	m.set_shader_parameter("deep", Palette.SEA_DEEP)
	m.set_shader_parameter("sea", Palette.SEA)
	m.set_shader_parameter("foam", Palette.FOAM)
	_sea.material = m
	add_child(_sea)
	_stones = Node2D.new()
	add_child(_stones)
	_top = Control.new()
	_top.set_anchors_preset(Control.PRESET_FULL_RECT)
	_top.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_top.draw.connect(_draw_top)
	add_child(_top)
	resized.connect(_fit)


func setup(b: Build) -> void:
	build = b
	_at = {}
	_flash = {}
	for c in _stones.get_children():
		c.free()
	for i in b.n:
		var s := BuildStretch.new()
		s.position.x = i * b.stretch
		_stones.add_child(s)
		s.setup(b, i)
	_look_ahead()
	_fit()


## A day went by: redraw what changed, mark what the sea took.
func day_done() -> void:
	_look_ahead()
	for s: BuildStretch in _stones.get_children():
		s.refresh()
	if build.log.is_empty() or int(build.log[-1].day) != build.day - 1:
		return     # nothing worth a mark
	for i: int in build.struck:
		_flash[i] = 0.0


## Once a day: the chart is drawn every frame.
func _look_ahead() -> void:
	_fc = build.forecast()
	_risky = Array(_fc).map(func(hs: float) -> bool: return build.storm(hs, false) >= Build.MIND)


func _chart() -> Rect2:
	var w := clampf(size.x * 0.27, 260.0, 420.0)
	return Rect2(size.x - w - 16, 16, w, minf(size.y - 32, 230))


## Section x of the sea-side foot and the harbour-side foot.
func _feet() -> Vector2:
	var toe := build.sec.toe_outline()
	var o := build.outer_outline()
	return Vector2(toe[0].x if toe.size() > 0 else 0.0, o[3].x)


func _fit() -> void:
	if build == null or size.x < 10.0:
		return
	var f := _feet()
	var length := float(build.site.length)
	var room := Vector2(_chart().position.x - 90, size.y - 20)
	_zoom = minf(room.x / length, room.y / (f.y - f.x + 38.0))
	_origin = Vector2(64, size.y / 2.0 - ((f.x + f.y) / 2.0 - 5.0) * _zoom)
	_stones.position = _origin
	_stones.scale = Vector2(_zoom, _zoom)


func w2s(p: Vector2) -> Vector2:
	return _origin + p * _zoom


func _axis() -> float:
	var c := build.core_outline()
	return (c[1].x + c[2].x) / 2.0 if not c.is_empty() else 0.0


## How far out the core stands, m.
func _head() -> float:
	var x := 0.0
	for i in build.n:
		x += build.done.core_high[i] * build.stretch
		if build.done.core_high[i] < 1.0:
			break
	return x


func _process(delta: float) -> void:
	if build == null or not is_visible_in_tree():
		return
	_t += delta
	_hs = lerpf(_hs, build.hs_today(), 1.0 - exp(-4.0 * delta))
	var tm := Climate.period(build.site.climate, maxf(_hs, 0.5))
	_phase += delta * TAU / tm * 2.0    # twice real speed: calmer to watch than frozen
	var m: ShaderMaterial = _sea.material
	m.set_shader_parameter("origin", _origin)
	m.set_shader_parameter("zoom", _zoom)
	m.set_shader_parameter("rect_size", size)
	m.set_shader_parameter("hs", _hs)
	m.set_shader_parameter("wave_len", 34.0)
	m.set_shader_parameter("phase", _phase)
	m.set_shader_parameter("head", _head())
	m.set_shader_parameter("axis", _axis())
	for i: int in _flash.keys():
		_flash[i] += delta
		if _flash[i] > FLASH:
			_flash.erase(i)
	_move(delta)
	_top.queue_redraw()


## Each machine eases towards its job, or to where it waits.
func _move(delta: float) -> void:
	var row := 0
	for p: Dictionary in Plant.all():
		for k in int(build.fleet.get(p.id, 0)):
			var key := "%s/%d" % [p.id, k]
			var goal := _spot(p, k, row)
			row += 1
			_at[key] = (_at[key] as Vector2).lerp(goal, 1.0 - exp(-3.0 * delta)) if _at.has(key) else goal
	for key: String in _at.keys():
		if int(key.get_slice("/", 1)) >= int(build.fleet.get(key.get_slice("/", 0), 0)):
			_at.erase(key)


func _spot(p: Dictionary, k: int, row: int) -> Vector2:
	var f := _feet()
	var job: Array = build.working.get(p.id, [])
	if job.is_empty():
		if Plant.on_land(p):
			return Vector2(-12.0, _axis() - 14.0 + 9.0 * row)   # parked ashore
		return Vector2(24.0 + 34.0 * row, f.y + 11.0)       # behind the breakwater
	var x: float = (float(job[1]) + 0.3 + 0.4 * build.done[job[0]][job[1]]) * build.stretch - 9.0 * k
	if Plant.on_land(p):
		return Vector2(maxf(x - (6.0 if p.kind == "tip" else 0.0), 2.0), _axis())
	if job[0] == "core_low":
		return Vector2(x + 34.0 * k, _axis())
	x = maxf(x - 24.0 * k, 14.0) + (24.0 * k if x < 14.0 + 24.0 * k else 0.0)   # side by side, clear of the shore
	return Vector2(x, f.y + 11.0 if job[0] == "rear" else f.x - 14.0)


# ---------------------------------------------------------------- drawing

func _draw_top() -> void:
	if build == null:
		return
	var font := get_theme_default_font()
	var f := _feet()
	# The shore, and the line of what is still to come.
	_top.draw_rect(Rect2(0, 0, _origin.x, size.y), Palette.LAND)
	# The rock revetment along the coast that the breakwater's root runs into (as on the Harbour
	# page), and the site road coming down to it.
	var rev := minf(HarbourView.REVETMENT * _zoom, _origin.x)
	var stone := Palette.ARMOUR.darkened(0.12).lerp(Palette.SEA_DEEP, 0.45)
	_top.draw_rect(Rect2(_origin.x - rev, 0, rev, size.y), stone)
	var rng := RandomNumberGenerator.new()
	rng.seed = 5
	for i in int(rev * size.y / 18.0):
		var c := Palette.ARMOUR_LINE if rng.randf() < 0.5 else Palette.UNDER
		_top.draw_rect(Rect2(Vector2(_origin.x - rev + rng.randf() * rev, rng.randf() * size.y), Vector2(2, 2)), Color(c, 0.55))
	_top.draw_line(Vector2(_origin.x, 0), Vector2(_origin.x, size.y), Palette.ARMOUR_LINE, 1.5)
	_top.draw_rect(Rect2(0, w2s(Vector2(0, _axis() - 2.0)).y, _origin.x, 4.0 * _zoom), Palette.ROAD.darkened(0.25))
	var plan := Rect2(w2s(Vector2(0, f.x)), Vector2(float(build.site.length), f.y - f.x) * _zoom)
	for e: Array in [[plan.position, Vector2(plan.end.x, plan.position.y)],
			[Vector2(plan.end.x, plan.position.y), plan.end], [plan.end, Vector2(plan.position.x, plan.end.y)]]:
		_top.draw_dashed_line(e[0], e[1], Color(Palette.DIM, 0.5), 1.0, 6.0)
	var ax := _axis()
	var head := _head()
	if head > 0.0:
		_top.draw_rect(Rect2(w2s(Vector2(-22, ax - 2.0)), Vector2(head + 22.0, 4.0) * _zoom), Color(Palette.ROAD, 0.8))
	for i: int in _flash:
		var a: float = 1.0 - _flash[i] / FLASH
		var r := Rect2(w2s(Vector2(i * build.stretch, f.x)), Vector2(build.stretch, f.y - f.x) * _zoom)
		_top.draw_rect(r, Color(Palette.BAD, 0.18 * a))
		_top.draw_rect(r, Color(Palette.BAD, a), false, 2.0)
	for p: Dictionary in Plant.all():
		for k in int(build.fleet.get(p.id, 0)):
			var key := "%s/%d" % [p.id, k]
			if _at.has(key):
				_machine(p, k, _at[key])
	_text(font, Vector2(_origin.x + 12, 24), "Open sea", Palette.DIM)
	_text(font, Vector2(_origin.x + 12, size.y - 12), "Harbour", Palette.DIM)
	_wave_chart(font)
	_hover_tip(font)


func _text(font: Font, at: Vector2, text: String, col: Color) -> void:
	_top.draw_string(font, at, text, HORIZONTAL_ALIGNMENT_LEFT, -1, 14, col)


func _machine(p: Dictionary, k: int, at: Vector2) -> void:
	var job: Array = build.working.get(p.id, [])
	var busy := running and not job.is_empty()
	var s := w2s(at)
	var z := maxf(_zoom, 1.8)      # stay readable when the map is small
	match String(p.kind):
		"tip":
			# Trucks shuttling between the shore and the core's end.
			for j in 3:
				var u := fposmod(_t * 0.12 + (j + k * 0.5) / 3.0, 1.0) if busy else 0.0
				var way := 1.0 - absf(2.0 * u - 1.0)
				var x := lerpf(-14.0, at.x, way) if busy else at.x
				var c := w2s(Vector2(x, at.y + (-1.2 if u < 0.5 else 1.2) + (0.0 if busy else 4.0 * j)))
				_top.draw_rect(Rect2(c - Vector2(4, 1.6) * z * 0.7, Vector2(8, 3.2) * z * 0.7), Palette.MACHINE)
		"crane":
			var to := _job_point(job, at) if busy else at + Vector2(9, 0)
			var tip := w2s(to)
			_top.draw_line(s, tip, Palette.BG, 3.5)
			_top.draw_line(s, tip, Palette.MACHINE, 2.0, true)
			_top.draw_rect(Rect2(s - Vector2(3.5, 3) * z, Vector2(7, 6) * z), Palette.MACHINE)
			_top.draw_rect(Rect2(s - Vector2(3.5, 3) * z, Vector2(7, 6) * z), Palette.BG, false, 1.0)
			if busy:
				_top.draw_circle(tip, 1.4 * z, Palette.ARMOUR_LINE)
		"pour":
			# A concrete mixer truck: cab and drum, turning while it pours.
			var spin := _t * 3.0 if busy else 0.0
			_top.draw_rect(Rect2(s - Vector2(5, 2.2) * z * 0.7, Vector2(10, 4.4) * z * 0.7), Palette.MACHINE)
			_top.draw_circle(s + Vector2(-1.0, 0) * z * 0.7, 1.9 * z * 0.7, Palette.CONCRETE)
			_top.draw_line(s + Vector2(-1.0, 0) * z * 0.7, s + (Vector2(-1.0, 0) + Vector2.from_angle(spin) * 1.9) * z * 0.7,
				Palette.BG, 1.0)
		_:
			var l: float = {dump = 24.0, side = 28.0, float = 26.0}[p.kind] * z * 0.5
			var w := 5.0 * z
			var hull := PackedVector2Array([s + Vector2(-l, -w), s + Vector2(l * 0.75, -w), s + Vector2(l, 0),
				s + Vector2(l * 0.75, w), s + Vector2(-l, w)])
			_top.draw_colored_polygon(hull, Palette.HULL)
			_top.draw_rect(Rect2(s + Vector2(-l * 0.55, -w * 0.6), Vector2(l * 1.1, w * 1.2)), Palette.HULL_DARK)
			_top.draw_rect(Rect2(s + Vector2(-l * 0.95, -w * 0.5), Vector2(l * 0.25, w)), Palette.MACHINE)
			if p.kind == "float":
				var tip := w2s(_job_point(job, at)) if busy else s + Vector2(l * 0.7, 0)
				_top.draw_line(s, tip, Palette.BG, 3.5)
				_top.draw_line(s, tip, Palette.MACHINE, 2.0, true)
				if busy:
					_top.draw_circle(tip, 1.4 * z, Palette.ARMOUR_LINE)


## Where the machine is placing: sweeps over the job's strips.
func _job_point(job: Array, at: Vector2) -> Vector2:
	var st := BuildStretch.strips(build, job[0])
	if st.is_empty():
		return at
	var u := 0.5 + 0.5 * sin(_t * 0.9 + at.x)
	var a: Array = st[0]
	var x: float = (float(job[1]) + clampf(build.done[job[0]][job[1]], 0.05, 0.95)) * build.stretch
	return Vector2(x, lerpf(a[0], a[1], u))


## Waves of the last weeks, the forecast, and the seas each kind of plant can work in.
func _wave_chart(font: Font) -> void:
	var box := _chart()
	_top.draw_rect(box, Color(Palette.PANEL, 0.92))
	var r := Rect2(box.position + Vector2(14 + GUTTER, 40), box.size - Vector2(28 + GUTTER, 40 + 32))
	_text(font, box.position + Vector2(14, 24), "Waves today %.1f m" % build.hs_today(), Palette.TEXT)
	var y := func(hs: float) -> float: return r.end.y - minf(hs / HS_TOP, 1.0) * r.size.y
	var n := PAST + Build.FORECAST_DAYS
	var w := r.size.x / n
	for j in n:
		var d := build.day - PAST + j
		if d < 0:
			continue
		var ahead := d - build.day
		var hs: float = build.waves[d] if ahead < 0 else _fc[ahead]
		var col := Palette.SURFACE if ahead <= 0 else Color(Palette.SURFACE, 0.45)
		if ahead > 0 and _risky[ahead]:
			col = Color(Palette.BAD, 0.8)
		var top: float = y.call(hs)
		_top.draw_rect(Rect2(r.position.x + j * w, top, maxf(w - 1.0, 1.0), r.end.y - top), col)
	var lines := []
	if _hired("float"):
		lines.append([float(Plant.find("barge").hs_place), "crane barge"])
	if _hired("side"):
		lines.append([float(Plant.find("side").hs_place), "side dumper"])
	if _hired("tip") or _hired("crane") or _hired("pour"):
		lines.append([build.land_limit(), "on the crest"])
	for l: Array in lines:
		var ly: float = y.call(l[0])
		_top.draw_line(Vector2(r.position.x, ly), Vector2(r.end.x, ly), Color(Palette.MACHINE, 0.8), 1.0)
		_text(font, Vector2(box.position.x + 14, ly + 5), "%s %s" % [l[1], String.num(l[0], 1)], Palette.MACHINE)
	_top.draw_line(Vector2(r.position.x, r.end.y), r.end, Palette.LINE, 1.0)
	_text(font, Vector2(r.position.x, r.end.y + 20), build.date(maxi(build.day - PAST, 0)) if build.day > 20 else "", Palette.MUTED)
	var tail := "next %d days" % (Build.FORECAST_DAYS - 1)
	var tw := font.get_string_size(tail, HORIZONTAL_ALIGNMENT_LEFT, -1, 14).x
	_text(font, Vector2(r.end.x - tw, r.end.y + 20), tail, Palette.MUTED)


func _hired(kind: String) -> bool:
	return Plant.all().any(func(p: Dictionary) -> bool: return p.kind == kind and int(build.fleet.get(p.id, 0)) > 0)


func _hover_tip(font: Font) -> void:
	if _hover < 0:
		return
	var lines := ["Metres %d to %d" % [int(_hover * build.stretch), int((_hover + 1) * build.stretch)]]
	for t: String in Build.TASKS:
		if build.qty[t] > 0.0:
			lines.append("%s: %d %%" % [Build.NAMES[t], int(100.0 * build.done[t][_hover])])
	var w := 0.0
	for l: String in lines:
		w = maxf(w, font.get_string_size(l, HORIZONTAL_ALIGNMENT_LEFT, -1, 14).x)
	var box := Rect2(_mouse + Vector2(16, 8), Vector2(w + 20, lines.size() * 20 + 12))
	box.position = box.position.min(size - box.size - Vector2(4, 4)).max(Vector2(4, 4))
	_top.draw_rect(box, Palette.RAISED)
	for i in lines.size():
		_text(font, box.position + Vector2(10, 20 + 20 * i), lines[i], Palette.TEXT if i == 0 else Palette.MUTED)


func _gui_input(e: InputEvent) -> void:
	if e is InputEventMouseMotion and build != null:
		_mouse = e.position
		var w: Vector2 = (e.position - _origin) / _zoom
		var f := _feet()
		_hover = int(w.x / build.stretch) if w.x >= 0.0 and w.x < float(build.site.length) \
			and w.y > f.x and w.y < f.y else -1


func _notification(what: int) -> void:
	if what == NOTIFICATION_MOUSE_EXIT:
		_hover = -1
