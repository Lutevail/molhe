class_name CrownWall
extends RefCounted
## A concrete crown wall on the crest (Rock Manual section 5.2.2.12): wave loads by Pedersen
## (1996, Eqs 5.203-5.208), the method the manual finds most reliable, and the wall's
## stability against sliding (Eq 5.199) and overturning (Eq 5.200). Loads are the ones
## exceeded by 0.1 % of the waves in the storm. Per m of wall. Plain data, nothing drawn.

const G := 9.81
const RHO_W := 1025.0
const FRICTION := 0.5          # f, cast in place on the underlayer (section 5.2.2.12)
const PRICE := 160.0           # euro per m3 cast in place, formwork included (game value)
## Run-up exceeded by 0.1 % of the waves on rock, Table 5.3: a, b, c, and d for a permeable core.
const RU_A := 1.12
const RU_B := 1.34
const RU_C := 0.55
const RU_D := 2.58
## Table 5.50: where Pedersen's tests lie.
const RANGES := {xi = [1.1, 4.2], hs_rca = [0.5, 1.5], rc_rca = [1.0, 2.6], rca_ba = [0.3, 1.0], cot = [1.5, 3.5]}


## Run-up level exceeded by 0.1 % of the waves above still water, m (Eqs 5.10-5.12, Table 5.3).
static func ru01(hs: float, tm: float, cot: float, permeable := true) -> float:
	var xi := _xi(hs, tm, cot)
	var r := RU_A * xi if xi <= 1.5 else RU_B * pow(xi, RU_C)
	return hs * (minf(r, RU_D) if permeable else r)


## Surf similarity on the mean period, xi_m.
static func _xi(hs: float, tm: float, cot: float) -> float:
	return (1.0 / cot) / sqrt(TAU * hs / (G * tm * tm))


## Wave loads and resistance in a storm of hs, tm at still water level swl. Forces N per m,
## moments Nm per m about the wall's harbour-side heel.
static func loads(s: Section, hs: float, tm: float, swl: float) -> Dictionary:
	var ru := ru01(hs, tm, s.cot, s.permeability() > 0.2)
	var rca := s.crest - swl               # armour crest above still water
	var dca := s.wall                      # wall above the armour crest
	var bc := minf(s.wall_width, s.crest_width)
	var ba := maxf(s.wall_berm(), 0.5)     # Pedersen's berm width (kept off zero)
	var prot := s.crest - s.wall_base()    # face covered by the armour, dc,prot
	var alpha := atan(1.0 / s.cot)
	var out := {ru = ru, rca = rca, pi = 0.0, y = 0.0, yeff = 0.0, v = 0.0, fh = 0.0, mh = 0.0,
		pu = 0.0, fu = 0.0, mu = 0.0}
	var over := ru - rca
	if over > 0.0:
		var pi := RHO_W * G * over                                                     # Eq 5.203
		var y := maxf(over / sin(alpha) * sin(deg_to_rad(15.0)) / cos(alpha - deg_to_rad(15.0)), 0.0)  # Eq 5.204
		var yeff := minf(y / 2.0, dca)                                                 # Eq 5.205
		# V = V2/V1 of Fig 5.83: the share of the run-up wedge that is above the armour crest,
		# read as the ratio of the two triangles' areas (a game reading of the figure).
		var v := minf(pow(over / ru, 2.0), 1.0)
		var lom := G * tm * tm / TAU
		var fh := 0.21 * sqrt(lom / ba) * (1.6 * pi * yeff + v * pi * prot / 2.0)    # Eq 5.206
		var mh := 0.55 * (prot + yeff) * fh                                           # Eq 5.207
		var pu := 1.0 * v * pi                                                         # Eq 5.208
		var fu := 0.5 * pu * bc          # uplift falls from pu at the front to nothing at the back
		out.merge({pi = pi, y = y, yeff = yeff, v = v, fh = fh, mh = mh, pu = pu, fu = fu,
			mu = fu * bc * 2.0 / 3.0}, true)
	# Its own weight, less the water's lift on the part under still water.
	var h := s.top() - s.wall_base()
	var wet := clampf(swl - s.wall_base(), 0.0, h)
	var fg := (Section.RHO_CONCRETE * h - RHO_W * wet) * bc * G
	out.fg = fg
	out.mg = fg * bc / 2.0
	out.slide = FRICTION * (fg - out.fu) / out.fh if out.fh > 0.0 else INF      # Eq 5.199
	out.tip = (out.mg - out.mu) / out.mh if out.mh > 0.0 else INF               # Eq 5.200
	out.xi = _xi(hs, tm, s.cot)
	out.ba = s.wall_berm()
	return out


## Where the storm lies outside Pedersen's tests (Table 5.50): words, or "".
static func outside(s: Section, l: Dictionary, hs: float) -> String:
	var rc := s.top() - (s.crest - float(l.rca))
	var vals := {xi = l.xi, hs_rca = hs / maxf(l.rca, 0.01), rc_rca = rc / maxf(l.rca, 0.01),
		rca_ba = l.rca / maxf(l.ba, 0.01), cot = s.cot}
	var out := []
	for k: String in RANGES:
		var r: Array = RANGES[k]
		if vals[k] < r[0] - 1e-6 or vals[k] > r[1] + 1e-6:
			out.append("%s %.2f (tested %.1f-%.1f)" % [{xi = "xi_m", hs_rca = "Hs/Rca", rc_rca = "Rc/Rca",
				rca_ba = "Rca/Ba", cot = "cot"}[k], vals[k], r[0], r[1]])
	return ", ".join(out)
