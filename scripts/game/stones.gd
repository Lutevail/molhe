class_name Stones
## Stones drawn at true size: rows that follow a layer's outline, or a fill for the toe and core.
## World coordinates (m). Same input, same stones.


## One irregular stone outline around c, nominal size dn.
static func stone(c: Vector2, dn: float, rng: RandomNumberGenerator) -> PackedVector2Array:
	var n := rng.randi_range(6, 8)
	var rot := rng.randf() * TAU
	var flat := rng.randf_range(0.75, 1.0)   # a little longer than tall, at a random angle
	var pts := PackedVector2Array()
	for i in n:
		var ang := (i + rng.randf_range(-0.25, 0.25)) * TAU / n
		var r := 0.56 * dn * rng.randf_range(0.8, 1.05)
		var v := Vector2(cos(ang) * r, sin(ang) * r * flat).rotated(rot)
		pts.append(c + v)
	return pts


## A concrete unit: a cube (a square, tipped a little) or a generic interlocking unit (a
## stubby four-armed shape, not any maker's design).
static func unit(c: Vector2, dn: float, kind: String, rng: RandomNumberGenerator) -> PackedVector2Array:
	var rot := rng.randf_range(-0.35, 0.35) + (PI / 4.0 if kind == "interlock" and rng.randf() < 0.5 else 0.0)
	var pts := PackedVector2Array()
	if kind == "cube":
		var h := dn / 2.0
		for v in [Vector2(-h, -h), Vector2(h, -h), Vector2(h, h), Vector2(-h, h)]:
			pts.append(c + (v as Vector2).rotated(rot))
		return pts
	var arm := 0.62 * dn    # half length of an arm
	var w := 0.24 * dn      # half width of an arm
	for q in 4:   # each arm: the inner corner before it, then its two tip corners
		for v in [Vector2(w, -w), Vector2(arm, -w * 0.8), Vector2(arm, w * 0.8)]:
			pts.append(c + (v as Vector2).rotated(q * PI / 2.0 + rot))
	return pts


## Points along the polyline every `step` m, with a start offset.
static func along(line: PackedVector2Array, step: float, offset: float) -> PackedVector2Array:
	var out := PackedVector2Array()
	var carry := offset
	for i in line.size() - 1:
		var a := line[i]
		var b := line[i + 1]
		var seg := a.distance_to(b)
		var s := carry
		while s < seg:
			out.append(a.lerp(b, s / seg))
			s += step
		carry = s - seg
	return out


## A layer of `rows` stones. line_at(f) gives the line through the layer at f (0 its top, 1
## its bottom), as Section.line does.
## skip: polygons whose stones are left out (the toe in front of the armour foot).
## first_row: the row number of the first row, so separate calls stay staggered.
## kind: "" for rock, or a concrete unit kind ("cube", "interlock").
static func layer(sec: Section, line_at: Callable, dn: float, rows: int, seed_: int,
		skip := PackedVector2Array(), first_row := 0, kind := "") -> Array:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_
	var out := []
	var step := dn * float({"": 1.02, "cube": 1.12, "interlock": 1.3}[kind])
	for j in rows:
		var line: PackedVector2Array = line_at.call((j + 0.5) / rows)
		if line.is_empty():
			continue
		for p in along(line, step, step * (0.5 + 0.5 * ((j + first_row) % 2))):
			var c := p + Vector2(rng.randf_range(-0.08, 0.08), rng.randf_range(-0.08, 0.08)) * dn
			if c.y < sec.seabed + dn * 0.3:
				continue
			if not skip.is_empty() and Geometry2D.is_point_in_polygon(c, skip):
				continue
			out.append(stone(c, dn, rng) if kind == "" else unit(c, dn, kind, rng))
	return out


## Stones filling a polygon on a staggered grid.
static func fill(poly: PackedVector2Array, dn: float, spacing: float, seed_: int) -> Array:
	var out := []
	if poly.size() < 3:
		return out
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_
	var r := Rect2(poly[0], Vector2.ZERO)
	for p in poly:
		r = r.expand(p)
	var row := 0
	var y := r.position.y + spacing * 0.5
	while y < r.end.y:
		var x := r.position.x + spacing * (0.5 if row % 2 == 0 else 1.0)
		while x < r.end.x:
			var c := Vector2(x, y) + Vector2(rng.randf_range(-0.2, 0.2), rng.randf_range(-0.2, 0.2)) * spacing
			if Geometry2D.is_point_in_polygon(c, poly):
				out.append(stone(c, dn, rng))
			x += spacing
		y += spacing * 0.87
		row += 1
	return out
