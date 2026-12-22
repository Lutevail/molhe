class_name Harbour
extends RefCounted
## The harbour behind the breakwater, seen from above: how much of the sea gets in. The sea is
## a sum of regular waves from a few directions with slightly different periods, each solved
## by WaveField and added up by energy, as the Rock Manual asks for random waves (section
## 4.2.4.7). Plan coordinates: x along the breakwater's line from its root at the shore, y
## towards the harbour (so the sea is at negative y), both in m.
##
## Land lies at x < 0 and along the back at y = back; the quay is part of the back shore.
## Beyond the far end (x = width) is open sea.

const CELL := 7.5             # m, about 11 to a wavelength: answers within 2 % of 5 m cells, 3 times quicker
const QUAY_STRIP := 20.0     # m of water along the quay that ships lie in
## The sea: [degrees off the main direction, period factor, share of the energy]. Three parts
## standing in for a wind sea's spread (a game simplification of a directional spectrum).
const PARTS := [[-25.0, 0.92, 0.25], [0.0, 1.0, 0.5], [25.0, 1.08, 0.25]]

var site: Dictionary
var length := 350.0
var angle := 0.0             # degrees: positive swings the head out to sea
var nx := 0
var ny := 0
var sea := 0.0               # m of open sea above the breakwater line on the map
var front := 0.0             # half widths at the design water level, from the crest's middle
var rear := 0.0
var head_c := Vector2.ZERO    # the head: a wide head's circle (centre, radius; 0 = round head)
var head_r := 0.0
var head_f := 0.0             # a round head's reach to the sea and to the harbour
var head_l := 0.0
var wall := 0.0              # what the breakwater's slopes send back
var fields: Array = []       # WaveField per part
var kd := PackedFloat32Array()   # result: height over the height outside, per cell; -1 on land
var quay_kd := -1.0          # at the quay; -1 until solved
var _task := -1


func _init(site_: Dictionary, sec: Section) -> void:
	site = site_.duplicate(true)
	length = site.length
	angle = site.get("angle", 0.0)
	var h: Dictionary = site.harbour
	sea = h.sea
	nx = int(round(float(h.width) / CELL))
	ny = int(round((sea + float(h.back)) / CELL))
	front = front_width(site, sec)
	rear = rear_width(site, sec)
	head_c = Roundhead.centre(site, sec)
	head_r = Roundhead.radius(site, sec) if sec.head_shape == "wide" else 0.0
	head_f = Roundhead.round_radius(site, sec) if sec.head_cot > 0.0 else front
	head_l = Roundhead.lee(site, sec)
	var cells := PackedByteArray()
	cells.resize(nx * ny)
	var r := PackedFloat32Array()
	r.resize(nx * ny)
	wall = reflection(site, sec)
	for i in nx * ny:
		var c := centre(i)
		if on_breakwater(c):
			cells[i] = WaveField.WALL
			r[i] = wall
		elif c.y > shore_y(site, c.x):   # the beach, curving out from the back shore
			cells[i] = WaveField.WALL
			r[i] = float(h.beach_reflects)
	var back := PackedFloat32Array()
	for x in nx:
		var at := (x + 0.5) * CELL
		back.append(h.quay_reflects if at > h.quay[0] and at < h.quay[1] else h.beach_reflects)
	for p: Array in PARTS:
		var f := WaveField.new()
		f.setup(nx, ny, CELL, cells, r, [-1.0, float(h.shore_reflects), back, -1.0],
			Site.depth(site), float(h.wave_period) * float(p[1]),
			Vector2.DOWN.rotated(deg_to_rad(float(h.wave_from) + float(p[0]))))
		fields.append(f)


## How much of a wave a rock slope sends back (Postma 1989, Eq 5.73), for the waves the map
## is drawn with, taken at a steepness of sop = 0.03.
static func reflection(_site_: Dictionary, sec: Section) -> float:
	return clampf(0.081 * pow(sec.permeability(), -0.14) * pow(sec.cot, -0.78) * pow(0.03, -0.44), 0.0, 0.9)


## From the middle of the crest to the water line, sea side and harbour side, m.
static func front_width(site_: Dictionary, sec: Section) -> float:
	var o := sec.outline()
	return (o[1].x + o[2].x) / 2.0 - Build.front_at(o, site_.water_level)


static func rear_width(site_: Dictionary, sec: Section) -> float:
	var o := sec.outline()
	return Build.rear_at(o, site_.water_level) - (o[1].x + o[2].x) / 2.0


## Water between the breakwater's head and the back shore: the ships' way in, m.
static func gap(site_: Dictionary, sec: Section) -> float:
	if sec.head_shape == "wide":
		var c := Roundhead.centre(site_, sec)
		return shore_y(site_, c.x) - c.y - Roundhead.radius(site_, sec)
	var p := Plan.head(site_)
	return shore_y(site_, p.x) - p.y - Roundhead.lee(site_, sec)


## The back shore's water line, y at x: straight along the quay, then a beach curving out to
## sea towards the far side of the map, the way a sandy bay sweeps round to a headland
## (crenulate bay, as in plans of real ports). bay: how far the far end comes out, a share of
## the back shore's distance (harbour "bay" in sites.json, else BAY). A drawn shape, not a
## littoral model.
const BAY := 0.28
const SWEEP := 0.3


static func shore_y(site_: Dictionary, x: float) -> float:
	var h: Dictionary = site_.harbour
	var back := float(h.back)
	var q1 := float(h.quay[1])
	if x <= q1:
		return back
	# Straight for the first SWEEP of the beach (where heads end, so the way in is the back
	# shore's), then sweeping round towards the headland, with a slight second curve along the
	# sand so it doesn't read as one geometric arc.
	var u := clampf(((x - q1) / maxf(float(h.width) - q1, 1.0) - SWEEP) / (1.0 - SWEEP), 0.0, 1.0)
	var bay := float(h.get("bay", BAY)) * back
	return back - bay * (u * u * (3.0 - 2.0 * u)) - 0.04 * back * sin(TAU * u) * (1.0 - u)


## Middle of cell i.
func centre(i: int) -> Vector2:
	return Vector2((i % nx + 0.5) * CELL, (i / nx + 0.5) * CELL - sea)


func head() -> Vector2:
	return Plan.head(site)


## Inside the breakwater's footprint at the water line; its head is round.
func on_breakwater(p: Vector2) -> bool:
	if head_r > 0.0 and p.distance_to(head_c) < head_r:
		return true      # inside a wide head's circle
	var q := Plan.local(site, p)      # back to a breakwater along x
	if q.x <= length:
		return absf(q.y) < (front if q.y < 0.0 else rear)
	return head_r <= 0.0 and Vector2(q.x - length, q.y).length() < (head_f if q.y < 0.0 else head_l)


# ---------------------------------------------------------------- solving

## Works it out on other threads; poll done().
func start() -> void:
	_task = WorkerThreadPool.add_group_task(func(i: int) -> void: fields[i].solve(), fields.size())


func progress() -> float:
	var s := 0.0
	for f: WaveField in fields:
		s += float(f.step_now) / f.steps
	return s / fields.size()


## True once, when the answer is in.
func done() -> bool:
	if _task < 0 or not WorkerThreadPool.is_group_task_completed(_task):
		return false
	WorkerThreadPool.wait_for_group_task_completion(_task)
	_task = -1
	_sum_up()
	return true


## Gives up (or waits out the last step): threads must never outlive this.
func cancel() -> void:
	if _task < 0:
		return
	for f: WaveField in fields:
		f.stop = true
	WorkerThreadPool.wait_for_group_task_completion(_task)
	_task = -1


## Starts and waits, for tests.
func solve() -> void:
	start()
	WorkerThreadPool.wait_for_group_task_completion(_task)
	_task = -1
	_sum_up()


func _sum_up() -> void:
	kd.resize(nx * ny)
	for i in nx * ny:
		var c := centre(i)
		if on_breakwater(c) or c.y > shore_y(site, c.x):
			kd[i] = -1.0
			continue
		var e := 0.0
		for j in PARTS.size():
			var f: WaveField = fields[j]
			e += float(PARTS[j][2]) * (f.re[i] * f.re[i] + f.im[i] * f.im[i])
		kd[i] = sqrt(e)
	var h: Dictionary = site.harbour
	var sum := 0.0
	var n := 0
	for i in nx * ny:
		var p := centre(i)
		if kd[i] >= 0.0 and p.x > h.quay[0] and p.x < h.quay[1] and p.y > float(h.back) - QUAY_STRIP:
			sum += kd[i] * kd[i]
			n += 1
	quay_kd = sqrt(sum / maxi(n, 1))


## kd at a point of the plan, -1 on land or off the map.
func kd_at(p: Vector2) -> float:
	var x := floori(p.x / CELL)
	var y := floori((p.y + sea) / CELL)
	if kd.is_empty() or x < 0 or y < 0 or x >= nx or y >= ny:
		return -1.0
	return kd[y * nx + x]


# ---------------------------------------------------------------- the quay

## Waves outside that make the quay too rough to work at.
func hs_limit() -> float:
	return float(site.harbour.quay_limit) / maxf(quay_kd, 1e-3)


## Days a year with more than that.
func rough_days() -> float:
	return 365.0 * Climate.exceedance(site.climate, hs_limit())
