class_name Swash
extends RefCounted
## Waves on the cross-section: the nonlinear shallow-water equations from just off the toe to
## the back of the crest, so the water really runs up the slope, back down and over. First
## order finite volumes (HLL fluxes, Audusse's hydrostatic reconstruction for the slope and
## the moving water line). Waves come in at the left edge and reflected ones leave there.
##
## Two numbers stand for the armour: FRICTION, and DRAIN for the water that sinks into it. They
## are fitted to the Rock Manual's run-up on rock slopes (Eqs 5.10, 5.11, Table 5.3; within 15 %
## in tests/test_swash.gd). Overtopping then comes out near Eqs 5.32/5.33 on 1:3 and gentler
## and several times too high on steep slopes, so checks use the equations and this shows the
## water. Not in it: flow through the core, spray, wave dispersion.

const G := 9.81
const FRICTION := 0.1      # for rock on a permeable core (roughness 0.40)
const DRAIN := 0.1         # m/s sinking into the armour above still water
const DRY := 0.01          # m
const WET := 0.10          # m of water that counts as the tongue of the run-up
const REACH := 12.0        # m of flat bed in front of the toe
const CFL := 0.8
const STEEP := 0.35        # least slope of a front that can be breaking (game value)

var dx := 0.5
var x0 := 0.0              # section x of the left edge
var n := 0
var bed := PackedFloat32Array()   # m CD, per cell
var h := PackedFloat32Array()     # water depth
var m := PackedFloat32Array()     # discharge, m2/s
var swl := 0.0
var friction := FRICTION
var drain := DRAIN
var comps: Array = []             # the incoming waves (Waves.components), x from the section's zero
var t := 0.0
var grow := 1.0                   # share of the incoming waves let in (a storm building up)
var eta_in := 0.0                 # incoming and outgoing wave at the left edge, now
var eta_out := 0.0
var front_cell := -1              # last cell of the tongue on the slope
var over := 0.0                   # m3 per m that went over the back of the crest
var _limit := PackedFloat32Array()   # per cell: the wave height that breaks there, m
var _fh := PackedFloat32Array()   # fluxes at the left face of each cell: mass ...
var _fl := PackedFloat32Array()   # ... momentum as the cell on its left / right feels it
var _fr := PackedFloat32Array()


## period: the waves' own, for where they break. foreshore: the seabed's slope seaward of the
## toe (the site's), so the bed in front falls away and the waves shoal up it as they come in.
func setup(sec: Section, water: float, waves: Array, t0 := 0.0, cell := 0.5, period := 10.0, foreshore := 0.0) -> void:
	dx = cell
	swl = water
	comps = waves
	t = t0
	var o := sec.outline()
	var toe := sec.toe_outline()
	x0 = (toe[0].x if toe.size() > 0 else 0.0) - REACH
	n = int(ceil((o[2].x - x0) / dx))
	friction = FRICTION * pow(sec.roughness() / Overtopping.ROUGH_PERMEABLE, -2.0)
	drain = DRAIN if Gradings.find(sec.core).get("permeable", true) else 0.0
	bed.resize(n)
	h.resize(n)
	m.resize(n)
	m.fill(0.0)
	_fh.resize(n + 1)
	_fl.resize(n + 1)
	_fr.resize(n + 1)
	var w := sec.wall_outline()
	var x_toe := toe[0].x if toe.size() > 0 else 0.0
	for i in n:
		var x := x_of(i)
		var b := sec.seabed - foreshore * maxf(x_toe - x, 0.0)
		if x > 0.0:
			b = minf(sec.seabed + x / sec.cot, sec.crest)
		if not w.is_empty() and x >= w[0].x:
			b = sec.top()      # the crown wall: a step the run-up hits
		if toe.size() > 0 and x > toe[0].x:
			b = maxf(b, minf(sec.seabed + (x - toe[0].x) / Section.TOE_FRONT_COT, sec.toe_top) if x < toe[2].x else b)
		bed[i] = b
		h[i] = maxf(swl - b, 0.0)
	_limit.resize(n)
	for i in n:
		var deep := maxf(swl - bed[i], 0.3)
		_limit[i] = deep * Waves.breaker_index(deep, 1.0 / sec.cot if x_of(i) > 0.0 else foreshore, period)
	# The waves are the brief's at the toe: at the left edge, in the deeper water, they are as
	# linear shoaling has them there (lower, longer), and grow again coming up the bed.
	if foreshore > 0.0:
		comps = Waves.at_point(waves, x0, x_toe, maxf(swl - sec.seabed, 0.3), foreshore)


func x_of(i: int) -> float:
	return x0 + (i + 0.5) * dx


## The water surface in cell i, m CD.
func level(i: int) -> float:
	return bed[i] + h[i]


## Level of the run-up's tip, m CD.
func runup() -> float:
	return level(front_cell) if front_cell >= 0 else swl


## The wave breaking now, or {}: a steep front coming up the slope, higher from its foot to its
## crest than the water there can carry (Eq 4.102). {crest, foot (cells), height, speed}
func breaking() -> Dictionary:
	var span := maxi(int(round(1.5 / dx)), 1)
	var at := -1
	var most := STEEP * span * dx
	for i in n - span:
		if h[i + span] <= DRY:
			break
		var drop := level(i) - level(i + span)
		if drop > most:
			most = drop
			at = i
	if at < 0:
		return {}
	var crest := at
	while crest > 0 and level(crest - 1) >= level(crest):
		crest -= 1
	var foot := at + span
	while foot < n - 1 and h[foot + 1] > DRY and level(foot + 1) <= level(foot):
		foot += 1
	var speed := m[crest] / maxf(h[crest], DRY) + sqrt(G * h[crest])
	var high := level(crest) - level(foot)
	if m[crest] <= 0.0 or high < _limit[at]:
		return {}
	return {crest = crest, foot = foot, height = high, speed = speed}


## On by dt seconds, in as many steps as stability asks for.
func advance(dt: float) -> void:
	var left := dt
	while left > 1e-6:
		var fast := 1.0
		for i in n:
			if h[i] > DRY:
				fast = maxf(fast, absf(m[i]) / h[i] + sqrt(G * h[i]))
		var s := minf(CFL * dx / fast, left)
		_step(s)
		left -= s


func _step(dt: float) -> void:
	# Left edge: the incoming wave's characteristic from outside, the outgoing one from inside.
	var h0 := swl - bed[0]
	eta_in = grow * Waves.eta(comps, x0, t)
	var hi := maxf(h0 + eta_in, 0.5)
	var ui := 2.0 * (sqrt(G * hi) - sqrt(G * h0))      # a wave travelling into still water
	var plus := ui + 2.0 * sqrt(G * hi)
	var minus := m[0] / maxf(h[0], DRY) - 2.0 * sqrt(G * h[0])
	var ug := (plus + minus) / 2.0
	var hg := pow((plus - minus) / 4.0, 2.0) / G
	eta_out = hg - h0 - eta_in
	var hl := hg
	var ul := ug
	var bl := bed[0]
	for i in n + 1:
		var hr: float
		var ur: float
		var br: float
		if i < n:
			hr = h[i]
			ur = m[i] / hr if hr > DRY else 0.0
			br = bed[i]
		else:                  # over the back edge: whatever arrives falls away
			hr = 0.0
			ur = 0.0
			br = bl
		var b := maxf(bl, br)
		var a := maxf(hl + bl - b, 0.0)
		var c := maxf(hr + br - b, 0.0)
		if a <= 0.0 and c <= 0.0:
			_fh[i] = 0.0
			_fl[i] = 0.5 * G * hl * hl
			_fr[i] = 0.5 * G * hr * hr
		else:
			var ca := sqrt(G * a)
			var cc := sqrt(G * c)
			var sl := minf(ul - ca, ur - cc)
			var sr := maxf(ul + ca, ur + cc)
			var f1: float
			var f2: float
			var qa := a * ul
			var qc := c * ur
			var pa := qa * ul + 0.5 * G * a * a
			var pc := qc * ur + 0.5 * G * c * c
			if sl >= 0.0:
				f1 = qa
				f2 = pa
			elif sr <= 0.0:
				f1 = qc
				f2 = pc
			else:
				f1 = (sr * qa - sl * qc + sl * sr * (c - a)) / (sr - sl)
				f2 = (sr * pa - sl * pc + sl * sr * (qc - qa)) / (sr - sl)
			_fh[i] = f1
			_fl[i] = f2 + 0.5 * G * (hl * hl - a * a)
			_fr[i] = f2 + 0.5 * G * (hr * hr - c * c)
		hl = hr
		ul = ur
		bl = br
	over += maxf(_fh[n], 0.0) * dt
	var r := dt / dx
	front_cell = -1
	var joined := true
	for i in n:
		var hn := h[i] - r * (_fh[i + 1] - _fh[i])
		if bed[i] > swl:
			hn -= drain * dt
		hn = maxf(hn, 0.0)
		if hn > DRY:
			var mn := m[i] - r * (_fl[i + 1] - _fr[i])
			# Friction taken implicitly: strong in the thin tongue, nothing in deep water.
			m[i] = mn / (1.0 + dt * friction * absf(mn) / (hn * hn))
		else:
			m[i] = 0.0
		h[i] = hn
		if joined and hn > WET:
			front_cell = i
		elif hn <= WET:
			joined = false
	t += dt


## Highest run-ups in order, over `seconds`: one per wave (between down-crossings of still
## water by the tip). For tests and the storm report.
func runups(seconds: float, dt := 0.1) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	var top := -INF
	for k in int(seconds / dt):
		advance(dt)
		var z := runup() - swl
		if z > 0.0:
			top = maxf(top, z)
		elif top > -INF:
			out.append(top)
			top = -INF
	return out


## Run-up on rock exceeded by 2 % of the waves over Hs (Eqs 5.10, 5.11, Table 5.3), with the
## limit for permeable cores (Eq 5.12).
static func ru2(xi_m: float, permeable := true) -> float:
	var r := 0.96 * xi_m if xi_m <= 1.5 else 1.17 * pow(xi_m, 0.46)
	return minf(r, 1.97) if permeable else r
