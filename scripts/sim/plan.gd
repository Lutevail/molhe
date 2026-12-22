class_name Plan
extends RefCounted
## The breakwater's line seen from above: from its root at the shore, it leaves at
## site.angle (degrees, positive out to sea) and turns by site.bend degrees by the time it
## reaches its head (positive curls towards the harbour, like a hook; 0 is straight). A curve
## is a circular arc, the way breakwaters are set out on site.
##
## Plan coordinates as in Harbour: x along the shore's normal line, y towards the harbour.
## s = chainage along the line from the root, m.

const MAX_BEND := 90.0     # degrees: past this the head turns back on itself (a game limit)


static func bend(site: Dictionary) -> float:
	return float(site.get("bend", 0.0))


## Direction of the line at chainage s, radians (0 = along x, positive towards the harbour).
static func heading(site: Dictionary, s: float) -> float:
	var phi0 := -deg_to_rad(float(site.get("angle", 0.0)))
	return phi0 + _kappa(site) * clampf(s, 0.0, float(site.length))


## The line's curvature, 1/m (0 when straight).
static func _kappa(site: Dictionary) -> float:
	return deg_to_rad(bend(site)) / maxf(float(site.length), 1.0)


static func _straight(site: Dictionary) -> bool:
	return absf(bend(site)) < 0.5


## The point at chainage s. Before the root (s < 0) the line runs on straight under the shore.
static func point(site: Dictionary, s: float) -> Vector2:
	var phi0 := -deg_to_rad(float(site.get("angle", 0.0)))
	if s <= 0.0 or _straight(site):
		return Vector2.from_angle(phi0) * s
	var k := _kappa(site)
	var phi := phi0 + k * s
	return Vector2(sin(phi) - sin(phi0), cos(phi0) - cos(phi)) / k


static func head(site: Dictionary) -> Vector2:
	return point(site, float(site.length))


## Unit vector to the harbour side of the line at chainage s.
static func normal(site: Dictionary, s: float) -> Vector2:
	return Vector2.from_angle(heading(site, s) + PI / 2.0)


## Where p lies against the line: x = chainage of the nearest point on the line (or beyond
## its ends: < 0 behind the root, > length past the head), y = distance from it towards
## the harbour (negative on the sea side).
static func local(site: Dictionary, p: Vector2) -> Vector2:
	var phi0 := -deg_to_rad(float(site.get("angle", 0.0)))
	var length := float(site.length)
	if _straight(site):
		return p.rotated(-phi0)
	var k := _kappa(site)
	var r := 1.0 / k
	var c := Vector2(-sin(phi0), cos(phi0)) * r     # the arc's centre, on the inside of the turn
	var v := p - c
	# Angle of the line's direction at the nearest point of the circle.
	var phi := atan2(v.x, -v.y) if r > 0.0 else atan2(-v.x, v.y)
	var mid := phi0 + k * length / 2.0
	var s := (wrapf(phi - mid, -PI, PI) + mid - phi0) / k
	var y := absf(r) - v.length()
	if r < 0.0:
		y = -y
	if s > length:      # past the head: measured from the head along its own direction
		return Vector2(length, 0.0) + (p - head(site)).rotated(-heading(site, length))
	if s < 0.0:
		return p.rotated(-phi0)
	return Vector2(s, y)


## The line from the root to the head, a point every step m (and the head).
static func line(site: Dictionary, step := 10.0) -> PackedVector2Array:
	var pts := PackedVector2Array()
	var length := float(site.length)
	var n := maxi(1, ceili(length / step))
	for i in n + 1:
		pts.append(point(site, length * i / n))
	return pts


## Length and angle (degrees) that put the head at p with the given bend: for the head grip.
static func from_head(p: Vector2, bend_deg: float) -> Vector2:
	var half := deg_to_rad(bend_deg) / 2.0
	var chord := p.length()
	var length := chord if absf(half) < 0.005 else chord * half / sin(half)
	var phi0 := p.angle() - half
	return Vector2(length, -rad_to_deg(phi0))
