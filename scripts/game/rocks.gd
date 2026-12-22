class_name Rocks
extends Node2D
## Every stone of the section, drawn in world metres (the view sets position and a y-flipped
## scale). Redrawn only when the design changes or a stone is falling.

var core_poly := PackedVector2Array()
var core_sand := false
var core_stones := []
var under := []
var armour_in := []
var armour_out := []   # the outer row: the stones waves can pull out
var rear_in := []      # lighter rock on the harbour side, when chosen
var rear_out := []
var toe := []
var concrete := false    # the armour is concrete units
var falling := []      # {poly (around 0), from, to, t}
var lost := []         # stones that came to rest on the bed: {poly, at}


func build(sec: Section) -> void:
	var ta := sec.armour_t()
	var tr := sec.rear_t()
	var tu := sec.under_t()
	var toe_poly := sec.toe_outline()
	concrete = sec.concrete()
	var front := armour_rows(sec, "front" if sec.rear != "" else "", sec.armour_g(), ta, toe_poly, 11)
	armour_out = front[0]
	armour_in = front[1]
	if sec.rear != "":
		var back := armour_rows(sec, "rear", sec.rear_g(), tr, toe_poly, 21)
		rear_out = back[0]
		rear_in = back[1]
	else:
		rear_out = []
		rear_in = []
	under = Stones.layer(sec, func(f: float) -> PackedVector2Array:
		return sec.line(ta + f * tu, tr + f * tu), sec.under_dn(), 2, 13, toe_poly) if sec.under != "" else []
	toe = Stones.fill(toe_poly, sec.toe_dn(), sec.toe_dn(), 14) if sec.toe != "" else []
	core_poly = sec.outline(ta + tu, tr + tu)
	core_sand = not Gradings.find(sec.core).get("permeable", true)
	core_stones = [] if core_sand else Stones.fill(core_poly, 0.4, 0.95, 15)
	falling = []
	lost = []
	queue_redraw()


## The armour of one part of the slope (Section.line), t thick: [outer row, inner row].
## One-layer units have no inner row.
static func armour_rows(sec: Section, part: String, g: Dictionary, t: float,
		toe_poly: PackedVector2Array, seed_: int) -> Array:
	var dn := Gradings.dn50(g)
	var kind: String = g.get("kind", "")
	var at := func(d0: float, th: float) -> Callable:
		return func(f: float) -> PackedVector2Array:
			return sec.line(d0 + f * th, d0 + f * th, part)
	if int(g.get("layers", 2)) == 1:
		return [Stones.layer(sec, at.call(0.0, t), dn, 1, seed_, toe_poly, 0, kind), []]
	return [Stones.layer(sec, at.call(0.0, t / 2.0), dn, 1, seed_, toe_poly, 0, kind),
		Stones.layer(sec, at.call(t / 2.0, t / 2.0), dn, 1, seed_ + 1, toe_poly, 1, kind)]


## Pull the outer stone nearest level y off the sea-side slope (seaward of the crest's front
## corner: waves never reach the harbour side). The backwash plucks it out of the layer, then
## it rolls down over the armour face, over the toe, and comes to rest on the bed at x_rest.
func knock(sec: Section, y: float, x_rest: float) -> bool:
	var x_max := sec.outline()[1].x
	var best := -1
	var best_d := INF
	for i in armour_out.size():
		var c := centre(armour_out[i])
		var d := absf(c.y - y)
		if d < best_d and c.y > sec.seabed + 1.0 and c.x < x_max:
			best_d = d
			best = i
	if best < 0:
		return false
	var poly: PackedVector2Array = armour_out[best]
	armour_out.remove_at(best)
	var c := centre(poly)
	var local := PackedVector2Array()
	var r := 0.0
	for p in poly:
		local.append(p - c)
		r = maxf(r, (p - c).length())
	r *= 0.85   # rolls on its rounder side
	# The path its centre follows: out of the layer, down the face (riding on the stones under
	# it), over the toe's top and down its front, then along the bed.
	var n := Vector2(-1.0, sec.cot).normalized()   # outward from the front slope
	var on_face := func(level: float) -> Vector2:
		return Vector2((level - sec.seabed) * sec.cot, level) + n * r
	var path := PackedVector2Array([c, c + n * r * 0.9])
	var toe := sec.toe_outline()
	if toe.size() > 0:
		path.append(on_face.call(sec.toe_top))
		path.append(toe[1] + Vector2(-0.3, 1.0) * r)          # the toe's front top corner
		path.append(toe[0] + Vector2(-1.0, 1.0) * r * 1.2)    # its foot on the bed
	else:
		path.append(on_face.call(sec.seabed + r))
	path.append(Vector2(minf(x_rest, path[path.size() - 1].x - r), sec.seabed + r))
	var length := 0.0
	for i in path.size() - 1:
		length += path[i].distance_to(path[i + 1])
	falling.append({poly = local, path = path, length = length, r = r, t = 0.0,
		seconds = 1.4 + length / 10.0})
	queue_redraw()
	return true


## Where a rolling stone is at time t in 0..1: distance along its path, slow out of the
## layer, faster as it rolls down, slowing to a stop on the bed.
static func _roll(f: Dictionary) -> Array:
	var t: float = f.t
	var e := t * t * (3.0 - 2.0 * t)
	var s: float = e * f.length
	var path: PackedVector2Array = f.path
	var left := s
	var at := path[path.size() - 1]
	for i in path.size() - 1:
		var seg := path[i].distance_to(path[i + 1])
		if left <= seg:
			at = path[i].lerp(path[i + 1], left / maxf(seg, 1e-6))
			break
		left -= seg
	return [at, s / f.r]   # rolling seaward (to -x) turns it anticlockwise


static func centre(poly: PackedVector2Array) -> Vector2:
	var c := Vector2.ZERO
	for p in poly:
		c += p
	return c / poly.size()


func _process(delta: float) -> void:
	if falling.is_empty():
		return
	for f: Dictionary in falling:
		f.t = minf(f.t + delta / float(f.seconds), 1.0)
	for f: Dictionary in falling.duplicate():
		if f.t >= 1.0:
			var end := _roll(f)
			lost.append({poly = _turned(f.poly, end[1]), at = end[0]})
			falling.erase(f)
	queue_redraw()


func _draw() -> void:
	if core_poly.size() >= 3:
		draw_colored_polygon(core_poly, Palette.SAND if core_sand else Palette.CORE)
		if core_sand:
			_speckle(core_poly)
	for s: PackedVector2Array in core_stones:
		draw_colored_polygon(s, Palette.CORE_SPECK)
	var fill := Palette.CONCRETE if concrete else Palette.ARMOUR
	var line := Palette.CONCRETE_LINE if concrete else Palette.ARMOUR_LINE
	_stones(under, Palette.UNDER, Palette.UNDER_LINE)
	_stones(armour_in, fill, line)
	_stones(rear_in, Palette.REAR, Palette.ARMOUR_LINE)
	_stones(rear_out, Palette.REAR, Palette.ARMOUR_LINE)
	_stones(toe, Palette.TOE, Palette.ARMOUR_LINE)
	_stones(armour_out, fill, line)
	for l: Dictionary in lost:
		_at(l.poly, l.at, Palette.BAD)
	for f: Dictionary in falling:
		var now := _roll(f)
		_at(_turned(f.poly, now[1]), now[0], Palette.BAD)


static func _turned(local: PackedVector2Array, angle: float) -> PackedVector2Array:
	var out := PackedVector2Array()
	for p in local:
		out.append(p.rotated(angle))
	return out


func _stones(list: Array, fill: Color, line: Color) -> void:
	for s: PackedVector2Array in list:
		draw_colored_polygon(s, fill)
		var closed := s.duplicate()
		closed.append(s[0])
		draw_polyline(closed, line, -1.0)


func _at(local: PackedVector2Array, at: Vector2, line: Color) -> void:
	var s := PackedVector2Array()
	for p in local:
		s.append(p + at)
	draw_colored_polygon(s, Palette.CONCRETE if concrete else Palette.ARMOUR)
	s.append(s[0])
	draw_polyline(s, line, -1.0)


## Sand: a fine scatter of grains.
func _speckle(poly: PackedVector2Array) -> void:
	for s: PackedVector2Array in Stones.fill(poly, 0.12, 0.7, 16):
		draw_colored_polygon(s, Palette.SAND_SPECK)
