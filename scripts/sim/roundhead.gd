class_name Roundhead
extends RefCounted
## The breakwater's head seen from above (Rock Manual sections 5.2.2.13 and 6.1.4.1). Its two
## main parameters are the radius at the design water level and the side slope:
## - "round": a cone of the front slope round the end of the trunk (Fig 6.15);
## - "wide": a bigger circle whose centre is shifted to the lee side, so the sea side runs on
##   straight from the trunk (Fig 5.90), radius R = n Hs. Interlocking units need it: R at
##   least 3 Hs keeps the underlayer from being too convex for them to lock.
## A gentler side slope at the head than on the trunk lets lighter stone hold, but the head
## spreads out and narrows the way in.
## Plain data: no nodes, nothing drawn.

const SHAPES := ["round", "wide"]
const NAMES := {round = "Round", wide = "Wide, centre to the lee"}
## R = n Hs: interlocking single-layer units at least 3 (section 5.2.2.13); units that rely on
## their weight (cubes) 1.5 to 2, and rock "comparable" (no rule).
const N_LOCK := 3.0
const N_MASS := 1.5
const N_WIDE := 2.0     # what "wide" gives rock and cubes (the top of the manual's 1.5-2)
const SLOPES := [0.25, 4.0]   # head slope: steps, gentlest (game limits)


## Side slope of the head, 1:cot.
static func slope(s: Section) -> float:
	return maxf(s.head_cot, s.cot) if s.head_cot > 0.0 else s.cot


## The head's radius at water level for a round head: from the crest's middle down its slope.
static func round_radius(site: Dictionary, s: Section) -> float:
	return s.crest_width / 2.0 + maxf(s.crest - float(site.water_level), 0.0) * slope(s)


## R = n Hs the armour needs at least (0: no rule).
static func need_radius(site: Dictionary, s: Section) -> float:
	var g := s.head_g()
	if not Gradings.is_unit(g):
		return 0.0
	return float(Site.worst(site).hs) * (N_MASS if g.kind == "cube" else N_LOCK)


## Radius at the design water level.
static func radius(site: Dictionary, s: Section) -> float:
	var r := round_radius(site, s)
	if s.head_shape != "wide":
		return r
	var hs := float(Site.worst(site).hs)
	var g := s.head_g()
	var n := N_LOCK if Gradings.is_unit(g) and g.kind != "cube" else N_WIDE
	return maxf(r, n * hs)


## How far the circle's centre moves to the lee side of the breakwater's line, m.
static func shift(site: Dictionary, s: Section) -> float:
	return radius(site, s) - round_radius(site, s) if s.head_shape == "wide" else 0.0


## How far the head reaches past the breakwater's line on the harbour side, at water level.
## A round head wraps the trunk's own harbour side; a wide one is its full circle.
static func lee(site: Dictionary, s: Section) -> float:
	if s.head_shape == "wide":
		return shift(site, s) + radius(site, s)
	return maxf(Harbour.rear_width(site, s), round_radius(site, s) if s.head_cot > 0.0 else 0.0)


## The circle's centre on the map (plan coordinates).
static func centre(site: Dictionary, s: Section) -> Vector2:
	var length := float(site.length)
	return Plan.head(site) + Plan.normal(site, length) * shift(site, s)


## The trunk's half widths at level y from the crest's middle: x to the sea, y to the harbour.
static func trunk(s: Section, y: float) -> Vector2:
	var o := s.outline()
	var mid := (o[1].x + o[2].x) / 2.0
	return Vector2(mid - Build.front_at(o, y), Build.rear_at(o, y) - mid)


## The head's radius at level y (the circle about centre()).
static func radius_at(site: Dictionary, s: Section, y: float) -> float:
	return s.crest_width / 2.0 + maxf(s.crest - y, 0.0) * slope(s) + shift(site, s)


## The head's edge at level y, from above, in head coordinates: x on along the breakwater past
## its end, y across toward the harbour, 0 at the crest's middle at the end. The circle of the
## head, from where it leaves the trunk's sea-side line to where it meets its harbour-side line
## (both can be behind the end: x < 0).
static func level(site: Dictionary, s: Section, y: float, n := 40) -> PackedVector2Array:
	var w := trunk(s, y)
	var c := shift(site, s)
	var big := radius_at(site, s, y)
	var a0 := -PI / 2.0
	if w.x + c < big:
		a0 = -PI + asin((w.x + c) / big)
	var a1 := PI / 2.0
	if absf(w.y - c) < big:
		a1 = PI - asin((w.y - c) / big)
	var arc := PackedVector2Array()
	for j in n + 1:
		var a := lerpf(a0, a1, float(j) / n)
		arc.append(Vector2(cos(a) * big, c + sin(a) * big))
	return arc


## The same edge closed into a shape with the trunk run back to x = -back.
static func level_shape(site: Dictionary, s: Section, y: float, back: float) -> PackedVector2Array:
	var arc := level(site, s, y)
	var w := trunk(s, y)
	var bx := minf(-back, minf(arc[0].x, arc[-1].x))
	var out := PackedVector2Array([Vector2(bx, -w.x)])
	out.append_array(arc)
	out.append(Vector2(bx, w.y))
	return out


## How far the head reaches past the end along the breakwater's line at level y.
static func reach(site: Dictionary, s: Section, y: float) -> float:
	var big := radius_at(site, s, y)
	var c := shift(site, s)
	return sqrt(maxf(big * big - c * c, 0.0))


## Armour at the head over the trunk's own per metre, for HEAD_LEN m: Section.HEAD_AREA for
## the round head of the trunk's slope, growing with the radius and the slope's length
## (a game reading of the cone's surface).
static func area_factor(site: Dictionary, s: Section) -> float:
	var plain := s.crest_width / 2.0 + maxf(s.crest - float(site.water_level), 0.0) * s.cot
	var slant := sqrt(1.0 + slope(s) * slope(s)) / sqrt(1.0 + s.cot * s.cot)
	return Section.HEAD_AREA * radius(site, s) / maxf(plain, 1.0) * slant
