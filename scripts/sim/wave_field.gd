class_name WaveField
extends RefCounted
## Regular waves over a plan with walls: the linear wave equation in constant depth,
## eta_tt = c^2 (eta_xx + eta_yy), stepped on a square grid until it repeats, then read as an
## amplitude and phase per cell. Diffraction and reflection come out by themselves; walls give
## back part of the wave (reflection coefficient R: the rest is damped in the cell in front).
## Open edges let waves out and the incoming wave in (first-order radiation condition).
## Not in it: changing depth (shoaling, refraction), breaking, waves through the core.
## Plain numbers; safe to run on another thread.

enum {WATER, WALL}

const COURANT := 0.6       # c dt / dx: the open edges go unstable from about 0.69
const CROSSINGS := 4.0     # gives up waiting after this many crossings of the area ...
const FIRST_LOOK := 1.0    # ... and doesn't look before this many
const SETTLED := 0.01      # settled when a period changes the waves by less than this (rms, incoming = 1)

var nx := 0
var ny := 0
var dx := 5.0
var c := 10.0              # phase speed, m/s
var period := 8.0
var dir := Vector2.DOWN    # where the waves travel to
var steps := 0             # to do in all
var step_now := 0
var stop := false          # set from outside to give up

var re := PackedFloat32Array()   # result: eta = re cos(wt) + im sin(wt) for a 1 m high incoming amplitude
var im := PackedFloat32Array()

var _cells := PackedByteArray()
var _runs := PackedInt32Array()      # [first, last + 1] of rows of plain water cells
var _edge := PackedInt32Array()      # the other water cells: [cell, east, west, south, north]
var _damp := PackedFloat32Array()    # per edge cell
var _mass := PackedFloat32Array()    # per edge cell: 1, less in front of faces that take waves in
var _push_c := PackedFloat32Array()  # per edge cell: the incoming wave's push, cos and sin parts
var _push_s := PackedFloat32Array()
var _per_period := 0
var _r2 := 0.0
var _first := 0            # step of the first look


## cells: WATER / WALL per cell, row by row. reflect: R per cell, used for WALL cells.
## edges: R of the four outer sides [east, west, south, north]; -1 = open sea. A side may
## also be a PackedFloat32Array with one value per cell along it.
func setup(nx_: int, ny_: int, dx_: float, cells: PackedByteArray, reflect: PackedFloat32Array,
		edges: Array, depth: float, period_: float, dir_: Vector2) -> void:
	nx = nx_
	ny = ny_
	dx = dx_
	period = period_
	dir = dir_.normalized()
	_cells = cells
	var w := TAU / period
	var k := Waves.wavenumber(w, depth)
	c = w / k
	_per_period = 4 * ceili(period * c / (COURANT * dx) / 4.0)     # quarter periods fall on a step
	var dt := period / _per_period
	_r2 = pow(c * dt / dx, 2.0)
	k = _grid_k(k, w * dt)
	var periods := ceili(CROSSINGS * Vector2(nx, ny).length() * dx / c / period)
	steps = periods * _per_period
	_first = ceili(FIRST_LOOK * Vector2(nx, ny).length() * dx / c / period) * _per_period
	var off := [1, -1, nx, -nx]
	var out := [Vector2(1, 0), Vector2(-1, 0), Vector2(0, 1), Vector2(0, -1)]
	var start := -1
	for i in nx * ny:
		var x := i % nx
		var y := i / nx
		var plain := cells[i] == WATER and x > 0 and x < nx - 1 and y > 0 and y < ny - 1
		if plain:
			for o: int in off:
				if cells[i + o] != WATER:
					plain = false
					break
		if plain:
			if start < 0:
				start = i
			continue
		if start >= 0:
			_runs.append_array([start, i])
			start = -1
		if cells[i] != WATER:
			continue
		_edge.append(i)
		var damp := 0.0
		var mass := 1.0
		var here := k * dir.dot(Vector2(x, y) * dx)   # the incoming wave's phase in this cell
		var push := Vector2.ZERO      # (cos, sin) parts of a wave of phase wt
		for s in 4:
			var outside: bool = [x == nx - 1, x == 0, y == ny - 1, y == 0][s]
			var r := 1.0
			if outside:
				var e: Variant = edges[s]
				r = e[y if s < 2 else x] if e is PackedFloat32Array else float(e)
				if r < 0.0:      # open: what leaves is gone, the incoming wave enters
					r = 0.0
					# What the scheme needs from outside so that the incoming wave alone
					# passes this face untouched.
					var there := here + k * dir.dot(out[s]) * dx
					var a := c * dt / dx / 2.0
					push += _r2 * (_wave(there) - _wave(here))
					push += a * (_wave(here - w * dt) - _wave(here + w * dt))
					push -= 0.5 * (_wave(here - w * dt) - 2.0 * _wave(here) + _wave(here + w * dt))
			elif cells[i + off[s]] != WATER:
				r = reflect[i + off[s]]
			else:
				_edge.append(i + off[s])
				continue
			_edge.append(i)      # no neighbour there: no slope across that face
			# A face taking waves in: eta_n = -b eta_t / c, with eta_t at the face, half a cell out.
			var b := (1.0 - r) / (1.0 + r)
			damp += b
			mass -= b * b / 2.0
		_damp.append(damp * c * dt / dx / 2.0)
		_mass.append(maxf(mass, 0.5))
		_push_c.append(push.x)
		_push_s.append(push.y)


## cos(wt - phase) as its (cos wt, sin wt) parts.
static func _wave(phase: float) -> Vector2:
	return Vector2(cos(phase), sin(phase))


## The wavenumber the grid itself gives waves of this frequency in direction dir: a little
## more than the real one. Using it for the incoming wave keeps the open sea even.
func _grid_k(k0: float, wdt: float) -> float:
	var want := pow(sin(wdt / 2.0), 2.0) / _r2
	var lo := k0 * 0.8
	var hi := k0 * 1.3
	for i in 40:
		var m := (lo + hi) / 2.0
		var got := pow(sin(m * dir.x * dx / 2.0), 2.0) + pow(sin(m * dir.y * dx / 2.0), 2.0)
		if got < want:
			lo = m
		else:
			hi = m
	return (lo + hi) / 2.0


## Runs to the end. Call from a thread for a big area.
func solve() -> void:
	var n := nx * ny
	var now := PackedFloat32Array()
	now.resize(n)
	var old := now.duplicate()
	var next := now.duplicate()
	re = now.duplicate()
	im = now.duplicate()
	var ne := _damp.size()
	var ramp := 2.0 * _per_period
	var r2 := _r2
	var width := nx
	var quarter := _per_period / 4
	for s in steps:
		if stop:
			return
		step_now = s
		for q in range(0, _runs.size(), 2):
			for i in range(_runs[q], _runs[q + 1]):
				var e := now[i]
				next[i] = 2.0 * e - old[i] + r2 * (now[i + 1] + now[i - 1] + now[i + width] + now[i - width] - 4.0 * e)
		var t := TAU * s / _per_period
		var grow := minf(s / ramp, 1.0)
		var ct := cos(t) * grow
		var st := sin(t) * grow
		for j in ne:
			var b := j * 5
			var i := _edge[b]
			var e := now[i]
			var a := _damp[j]
			var m := _mass[j]
			var v := 2.0 * m * e - (m - a) * old[i] + r2 * (now[_edge[b + 1]] + now[_edge[b + 2]]
				+ now[_edge[b + 3]] + now[_edge[b + 4]] - 4.0 * e)
			next[i] = (v + _push_c[j] * ct + _push_s[j] * st) / (m + a)
		var spare := old
		old = now
		now = next
		next = spare
		# Once waves repeat, eta = re cos(wt) + im sin(wt): the surface at wt = 0 is re and a
		# quarter period later im, so two looks replace averaging over a whole period.
		var k := (s + 1) % _per_period
		if k == 0:
			if s >= _first and _change(re, now) < SETTLED:
				re = now.duplicate()
				steps = s + 1
				break
			re = now.duplicate()
		elif k == quarter:
			im = now.duplicate()
	step_now = steps


## Rms difference between two looks, over a scatter of cells.
static func _change(a: PackedFloat32Array, b: PackedFloat32Array) -> float:
	var sum := 0.0
	var count := 0
	for i in range(0, a.size(), 7):
		var d := a[i] - b[i]
		sum += d * d
		count += 1
	return sqrt(sum / count)


## Height relative to the incoming wave.
func ratio(i: int) -> float:
	return sqrt(re[i] * re[i] + im[i] * im[i])
