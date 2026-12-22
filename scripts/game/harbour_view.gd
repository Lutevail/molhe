class_name HarbourView
extends Control
## The harbour from above: the calculated waves, coloured by height, with the breakwater, the
## quay and its ships. Drag the breakwater's head to change its length and angle.

signal head_moved(length: float, angle: float)

const LAND := 30.0       # m of shore shown behind the quay
const LEGEND := [0.0, 0.5, 1.0, 2.0, 4.0]
const GRIP_PX := 16.0

var site: Dictionary
var sec: Section
var harbour: Harbour      # the last answer; may be for an older layout while a new one runs
var hs := 2.0             # m outside
var busy := 0.0           # share done of a running calculation; 1 = nothing running

var _sea: ColorRect
var _works: Node2D
var _head: Node2D
var _top: Control
var _t := 0.0
var _ready := 0.0
var _zoom := 1.0
var _origin := Vector2.ZERO
var _drag := false
var _hot := false
var _mouse := Vector2.ZERO


func setup(site_: Dictionary, sec_: Section) -> void:
	site = site_
	sec = sec_
	clip_contents = true
	_sea = ColorRect.new()
	_sea.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var m := ShaderMaterial.new()
	m.shader = load("res://scripts/game/harbour.gdshader")
	for i in Palette.HEIGHTS.size():
		m.set_shader_parameter("c%d" % i, Palette.HEIGHTS[i])
	m.set_shader_parameter("foam", Palette.FOAM)
	m.set_shader_parameter("limit", float(site.harbour.quay_limit))
	_sea.material = m
	add_child(_sea)
	_works = Node2D.new()
	add_child(_works)
	_head = Node2D.new()
	_head.draw.connect(_draw_head)
	_works.add_child(_head)
	_top = Control.new()
	_top.set_anchors_preset(Control.PRESET_FULL_RECT)
	_top.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_top.draw.connect(_draw_top)
	add_child(_top)
	resized.connect(_fit)
	rebuild()


func _fit() -> void:
	var h: Dictionary = site.harbour
	var tall := float(h.sea) + float(h.back) + LAND
	_zoom = minf((size.x - 60.0 - 220.0) / float(h.width), size.y / tall)
	_origin = Vector2(maxf((size.x - 220.0 - float(h.width) * _zoom) / 2.0, 60.0), float(h.sea) * _zoom)
	_sea.position = _origin - Vector2(0, float(h.sea) * _zoom)
	_sea.size = Vector2(float(h.width), float(h.sea) + float(h.back)) * _zoom
	_works.position = _origin
	_works.scale = Vector2(_zoom, _zoom)
	queue_redraw()


func w2s(p: Vector2) -> Vector2:
	return _origin + p * _zoom


func s2w(p: Vector2) -> Vector2:
	return (p - _origin) / _zoom


## The breakwater anew, stone by stone, after a change to the layout or the section.
func rebuild() -> void:
	var b := Build.new(site, sec)
	for t: String in Build.TASKS:
		var a := PackedFloat32Array()
		a.resize(b.n)
		a.fill(1.0)
		b.done[t] = a
	for c in _works.get_children():
		if c != _head:
			c.free()
	var mid := _mid()
	# On a curve, straight stretches leave wedges open on the outside of the bend: each is drawn
	# that much longer, so they overlap instead.
	var o := sec.outline()
	var bend := absf(deg_to_rad(Plan.bend(site))) / float(site.length)
	var longer := 1.0 + bend * maxf(mid - o[0].x, o[3].x - mid)
	for i in range(-2, b.n):     # two more under the shore, for when it leaves it at an angle
		var s := BuildStretch.new()
		# Each stretch is straight, set along the curve by its middle.
		var at := (i + 0.5) * b.stretch
		var phi := Plan.heading(site, at)
		s.rotation = phi
		s.scale = Vector2(longer, 1.0)
		s.position = Plan.point(site, at) - Plan.normal(site, at) * mid - Vector2.from_angle(phi) * b.stretch * longer / 2.0
		_works.add_child(s)
		s.setup(b, maxi(i, 0))
	_head.rotation = Plan.heading(site, float(site.length))
	_head.position = Plan.head(site)
	_head.queue_redraw()


func _mid() -> float:
	var o := sec.outline()
	return (o[1].x + o[2].x) / 2.0


## The head: its level lines at a few levels (Roundhead.level), round or wide, the trunk run
## back under the stretches.
func _draw_head() -> void:
	var swl: float = site.water_level
	var base := Palette.CONCRETE if sec.concrete() else Palette.ARMOUR_LINE
	for k in 9:
		var y := lerpf(sec.seabed, sec.crest, k / 8.0)
		var pts := Roundhead.level_shape(site, sec, y, 4.0)
		var col := base.darkened(0.12)
		if y < swl:
			col = col.lerp(Palette.SEA_DEEP, clampf(0.35 + 0.45 * (swl - y) / Site.depth(site), 0.0, 0.8))
		_head.draw_colored_polygon(pts, col)


## A finished calculation: into the shader's two textures.
func show_field(h: Harbour) -> void:
	harbour = h
	var a := PackedFloat32Array()
	var b := PackedFloat32Array()
	a.resize(h.kd.size() * 4)
	b.resize(h.kd.size() * 4)
	var f0: WaveField = h.fields[0]
	var f1: WaveField = h.fields[1]
	var f2: WaveField = h.fields[2]
	for i in h.kd.size():
		var j := i * 4
		a[j] = f0.re[i]
		a[j + 1] = f0.im[i]
		a[j + 2] = f1.re[i]
		a[j + 3] = f1.im[i]
		b[j] = f2.re[i]
		b[j + 1] = f2.im[i]
		b[j + 2] = maxf(h.kd[i], 0.0)
		b[j + 3] = 1.0
	var m: ShaderMaterial = _sea.material
	for p: Array in [["field_a", a], ["field_b", b]]:
		var img := Image.create_from_data(h.nx, h.ny, false, Image.FORMAT_RGBAF, (p[1] as PackedFloat32Array).to_byte_array())
		img.convert(Image.FORMAT_RGBAH)     # half floats can be smoothed on every card
		m.set_shader_parameter(p[0], ImageTexture.create_from_image(img))
	m.set_shader_parameter("share", Vector3(sqrt(Harbour.PARTS[0][2]), sqrt(Harbour.PARTS[1][2]), sqrt(Harbour.PARTS[2][2])))
	m.set_shader_parameter("period", Vector3(f0.period, f1.period, f2.period))


func _process(delta: float) -> void:
	if not is_visible_in_tree():
		return
	_t += delta
	_ready = move_toward(_ready, 0.0 if harbour == null else (1.0 if busy >= 1.0 else 0.45), delta * 2.0)
	var m: ShaderMaterial = _sea.material
	m.set_shader_parameter("t", _t)
	m.set_shader_parameter("hs", hs)
	m.set_shader_parameter("ready", _ready)
	_top.queue_redraw()


func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), Palette.PAPER)


func _draw_top() -> void:
	var font := get_theme_default_font()
	var h: Dictionary = site.harbour
	var back := float(h.back)
	var right := w2s(Vector2(float(h.width), 0)).x
	# The shore: to the left, and along the back.
	_top.draw_rect(Rect2(0, 0, _origin.x, size.y), Palette.LAND)
	_top.draw_rect(Rect2(0, w2s(Vector2(0, back)).y, right, size.y), Palette.LAND)
	_shore(back, right)
	var quay := Rect2(w2s(Vector2(h.quay[0], back)), Vector2(float(h.quay[1]) - float(h.quay[0]), 9.0) * _zoom)
	_top.draw_rect(quay, Palette.CONCRETE_LINE)
	_ships(back)
	_text(font, Vector2(quay.position.x, quay.end.y + 15), "Quay", Palette.TEXT)
	var bx := lerpf(float(h.quay[1]), float(h.width), 0.35)
	_text(font, w2s(Vector2(bx, Harbour.shore_y(site, bx))) + Vector2(0, 26), "Beach", Palette.DIM)
	# Which way the waves come.
	var way := Vector2.DOWN.rotated(deg_to_rad(float(h.wave_from)))
	var at := Vector2(right - 60, 34)
	_top.draw_line(at, at + way * 42, Palette.FOAM, 2.0, true)
	for s in [-1.0, 1.0]:
		_top.draw_line(at + way * 42, at + way * 42 - way.rotated(0.45 * s) * 12, Palette.FOAM, 2.0, true)
	_text(font, at + Vector2(-64, -14), "Waves %.1f m" % hs, Palette.FOAM)
	# The way in.
	var head := _head_at()
	var r := Harbour.rear_width(site, sec)
	var a := w2s(Vector2(head.x, head.y + r))
	var b := w2s(Vector2(head.x, Harbour.shore_y(site, head.x)))
	var gap := Harbour.gap(site, sec)
	var ok := gap >= float(h.entrance)
	var col := Palette.FOAM if ok else Palette.BAD
	_top.draw_dashed_line(a, b, col, 1.5, 5.0)
	_label(font, (a + b) / 2.0 + Vector2(8, 5), "way in %.0f m" % gap, col)
	# The grip on the head.
	var g := w2s(head)
	var box := Rect2(g - Vector2(7, 7), Vector2(14, 14))
	_top.draw_rect(box, Palette.GRIP, _hot or _drag)
	if not (_hot or _drag):
		_top.draw_rect(box, Color(Palette.GRIP, 0.4))
	if _hot or _drag:
		_label(font, g + Vector2(14, -14), "%d m long, %s" % [int(site.length), HarbourPage.angle_words(float(site.angle))], Palette.TEXT)
	elif harbour != null and busy >= 1.0:
		var kd := harbour.kd_at(s2w(_mouse))
		if kd >= 0.0 and Rect2(_sea.position, _sea.size).has_point(_mouse):
			_label(font, _mouse + Vector2(14, -8), "%.1f m" % (kd * hs), Palette.TEXT)
	_legend(font, right + 24.0)
	if busy < 1.0:
		_label(font, w2s(Vector2(float(h.width) / 2.0 - 60.0, -float(h.sea) + 30.0)), "Working out the waves: %d %%" % int(busy * 100.0), Palette.TEXT)


## What the breakwater joins on land, so that it reads as part of the port and not a bar laid
## on the map: a rock revetment along the coast in the same stone as its armour, its slopes
## flaring onto the shore at the root, its crest road carried ashore and round behind the quay
## to a concrete apron, and the beach as sand. Drawn only, nothing here is worked out.
const REVETMENT := 14.0  # m of rock along the coast
const FLARE := 0.45      # how far the root's armour spreads along the coast, a share of the mound's width


func _shore(back: float, right: float) -> void:
	var h: Dictionary = site.harbour
	var q0 := float(h.quay[0])
	var q1 := float(h.quay[1])
	var stone := Palette.ARMOUR.darkened(0.12).lerp(Palette.SEA_DEEP, 0.45)   # the breakwater's own slopes, half under water
	# Revetment: down the coast to the back shore, and along it as far as the quay.
	var coast := PackedVector2Array([w2s(Vector2(-REVETMENT, -float(h.sea))), w2s(Vector2(0, -float(h.sea))),
		w2s(Vector2(0, back)), w2s(Vector2(q0, back)), w2s(Vector2(q0, back + REVETMENT)), w2s(Vector2(-REVETMENT, back + REVETMENT))])
	_top.draw_colored_polygon(coast, stone)
	_top.draw_polyline(PackedVector2Array([coast[1], coast[2], coast[3]]), Palette.ARMOUR_LINE, 1.5, true)
	_speckle(Rect2(coast[0], coast[2] - coast[0]))
	# The root: the mound's two feet, its armour flaring along the coast on both sides.
	var o := sec.outline()
	var mid := _mid()
	var n := Plan.normal(site, 0.0)
	var along := Vector2.from_angle(Plan.heading(site, 0.0))
	var ax := maxf(absf(along.x), 0.2)
	var spread := FLARE * (o[3].x - o[0].x)
	for side: float in [o[0].x - mid, o[3].x - mid]:   # sea-side and harbour-side foot
		var foot := n * side
		var slope := along.y / ax
		var on_coast := Vector2(0.0, foot.y - slope * foot.x)   # the foot's line where it meets x = 0
		var out := signf(side)
		# A wedge between the coast and the foot's line: stone spread round the root.
		var wedge := PackedVector2Array([w2s(on_coast + Vector2(0, out * spread)), w2s(on_coast),
			w2s(on_coast + Vector2(spread * 0.6, slope * spread * 0.6))])
		_top.draw_colored_polygon(wedge, stone)
		_top.draw_line(wedge[0], wedge[2], Color(Palette.ARMOUR_LINE, 0.6), 1.2, true)   # its toe in the water
		var box := Rect2(wedge[0], Vector2.ZERO).expand(wedge[1]).expand(wedge[2])
		_speckle(box, wedge)
	# The crest road carried ashore, inland and round to the back of the quay.
	var road := float(site.get("crest_road", 4.0))
	var inland := -REVETMENT - 28.0
	var apron := back + REVETMENT + road
	_top.draw_polyline(PackedVector2Array([w2s(Vector2(2.0, 0)), w2s(Vector2(inland, 0)),
		w2s(Vector2(inland, apron)), w2s(Vector2(q1, apron))]), Palette.ROAD.darkened(0.25), road * _zoom, true)
	# The quay apron, and the beach beyond it.
	_top.draw_rect(Rect2(w2s(Vector2(q0, back + 9.0)), Vector2(q1 - q0, apron - back - 9.0) * _zoom), Palette.CONCRETE)
	# The beach follows Harbour.shore_y: land behind the curve, a band of sand along it, wet
	# sand at the water's edge.
	var w := float(h.width)
	var edge := PackedVector2Array()
	var inner := PackedVector2Array()
	var surf := PackedVector2Array()
	var steps := 48
	for i in steps + 1:
		var x := lerpf(q1, w, float(i) / steps)
		var y := Harbour.shore_y(site, x)
		edge.append(w2s(Vector2(x, y)))
		inner.append(w2s(Vector2(x, y + 16.0 + 4.0 * sin(x * 0.05))))   # dunes, not a ruled line
		surf.append(w2s(Vector2(x, y - Harbour.CELL)))   # the breaking waves, over the wave map's cell steps
	var land := edge.duplicate()
	land.append(w2s(Vector2(w, back)))
	land.append(w2s(Vector2(q1, back)))
	if Harbour.shore_y(site, w) < back - 0.5:
		_top.draw_colored_polygon(land, Palette.LAND)
	for i in steps:   # in quads: the band as one polygon can fold where the curve is tight
		_top.draw_colored_polygon(PackedVector2Array([surf[i], surf[i + 1], edge[i + 1], edge[i]]), Color(Palette.FOAM, 0.35))
		_top.draw_colored_polygon(PackedVector2Array([edge[i], edge[i + 1], inner[i + 1], inner[i]]), Palette.SAND)
	_top.draw_polyline(surf, Color(Palette.FOAM, 0.7), 1.2, true)
	_top.draw_polyline(edge, Palette.SAND_SPECK, 2.0, true)


## Stones on the revetment: speckles of the armour's light and dark, fixed for the map.
## inside: only within this polygon, when given.
func _speckle(r: Rect2, inside := PackedVector2Array()) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 5
	for i in int(r.size.x * r.size.y / 18.0):
		var p := r.position + Vector2(rng.randf() * r.size.x, rng.randf() * r.size.y)
		if not inside.is_empty() and not Geometry2D.is_point_in_polygon(p, inside):
			continue
		var c := Palette.ARMOUR_LINE if rng.randf() < 0.5 else Palette.UNDER
		_top.draw_rect(Rect2(p, Vector2(2, 2)), Color(c, 0.55))


func _head_at() -> Vector2:
	return Plan.head(site)


func _legend(font: Font, x: float) -> void:
	_text(font, Vector2(x, 30), "Wave height", Palette.TEXT)
	var y0 := 46.0
	var step := 34.0
	for i in LEGEND.size() - 1:
		var pts := PackedVector2Array([Vector2(x, y0 + i * step), Vector2(x + 18, y0 + i * step),
			Vector2(x + 18, y0 + (i + 1) * step), Vector2(x, y0 + (i + 1) * step)])
		_top.draw_polygon(pts, PackedColorArray([Palette.HEIGHTS[i], Palette.HEIGHTS[i], Palette.HEIGHTS[i + 1], Palette.HEIGHTS[i + 1]]))
	for i in LEGEND.size():
		_text(font, Vector2(x + 28, y0 + i * step + 5), "%s m%s" % [String.num(LEGEND[i], 1), " or more" if i == LEGEND.size() - 1 else ""], Palette.MUTED)
	var y := y0 + 4 * step + 34
	_top.draw_line(Vector2(x, y), Vector2(x + 18, y), Palette.FOAM, 2.0)
	_text(font, Vector2(x + 28, y + 5), "%s m, the quay's limit" % String.num(float(site.harbour.quay_limit), 1), Palette.MUTED)


## Ships at the quay, heaving with the waves there.
func _ships(back: float) -> void:
	var h: Dictionary = site.harbour
	var rough := harbour.quay_kd * hs if harbour != null else 0.0
	var span := float(h.quay[1]) - float(h.quay[0])
	for i in 3:
		var sway := Vector2(sin(_t * 0.8 + i * 1.7) * 1.2, sin(_t * 1.1 + i * 2.3) * 2.0) * minf(rough, 2.0)
		var c := w2s(Vector2(float(h.quay[0]) + span * (i + 0.5) / 3.0, back - 9.0) + sway)
		var l := 19.0 * _zoom
		var w := 5.0 * _zoom
		_top.draw_colored_polygon(PackedVector2Array([c + Vector2(-l, -w), c + Vector2(l * 0.7, -w), c + Vector2(l, 0),
			c + Vector2(l * 0.7, w), c + Vector2(-l, w)]), Palette.HULL)
		_top.draw_rect(Rect2(c + Vector2(-l * 0.85, -w * 0.6), Vector2(l * 0.4, w * 1.2)), Palette.HULL_DARK)


func _text(font: Font, at: Vector2, text: String, col: Color) -> void:
	_top.draw_string(font, at, text, HORIZONTAL_ALIGNMENT_LEFT, -1, 14, col)


func _label(font: Font, at: Vector2, text: String, col: Color) -> void:
	var w := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, 14).x
	at.x = minf(at.x, size.x - w - 12.0)
	_top.draw_rect(Rect2(at - Vector2(6, 17), Vector2(w + 12, 24)), Color(Palette.PANEL, 0.85))
	_text(font, at, text, col)


func _gui_input(e: InputEvent) -> void:
	if e is InputEventMouseMotion:
		_mouse = e.position
		_hot = e.position.distance_to(w2s(_head_at())) <= GRIP_PX
		mouse_default_cursor_shape = CURSOR_POINTING_HAND if _hot or _drag else CURSOR_ARROW
		if _drag:
			var p := s2w(e.position)
			var la := Plan.from_head(p, Plan.bend(site))
			head_moved.emit(la.x, la.y)
	elif e is InputEventMouseButton and e.button_index == MOUSE_BUTTON_LEFT:
		_drag = e.pressed and _hot
		accept_event()
