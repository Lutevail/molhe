class_name Overtopping
## Mean wave overtopping of a rock slope, TAW method (Rock Manual Eqs 5.32 and 5.33, Table 5.8).

const G := 9.81

# Table 5.8, values with safety margin (deterministic design).
const A := 0.067
const B := 4.30
const C := 0.20
const D := 2.30

# Roughness gamma_f: two layers of rock on a permeable core, or on an impermeable one.
const ROUGH_PERMEABLE := 0.40
const ROUGH_IMPERMEABLE := 0.55

## Tm-1,0 from the mean period Tm. A single-peaked (JONSWAP) sea has Tp about 1.2 Tm and
## Tm-1,0 = Tp/1.1 (chapter 4), so Tm-1,0 is about 1.1 Tm.
const TM10_PER_TM := 1.1

## Table 5.4 (Allsop et al 2005): what may sit behind the crest -> the mean discharge q (m3/s per m)
## above which it is unsafe or damaged. The lower end of each published range.
const LIMITS := {
	pedestrians_unaware = {q = 3e-5, label = "People walking, unaware of the sea"},
	pedestrians = {q = 1e-4, label = "People walking, aware of the sea"},
	staff = {q = 1e-3, label = "Trained staff only"},
	cars_fast = {q = 1e-5, label = "Cars at moderate or high speed"},
	cars_slow = {q = 0.01, label = "Vehicles at low speed"},
	small_boats = {q = 0.01, label = "Small boats moored 5-10 m behind"},
	yachts = {q = 0.05, label = "Larger yachts moored behind"},
	buildings = {q = 1e-6, label = "Buildings right behind"},
}


## Mean overtopping discharge q (m3/s per m) for a crest rc (m) above still water.
## Breaking waves (Eq 5.32), capped by the non-breaking maximum (Eq 5.33). Berm, oblique waves
## are not modelled: their reduction factors are 1. Crown walls: section_q.
static func q(hs: float, tm: float, rc: float, cot: float, rough: float) -> float:
	var tan_a := 1.0 / cot
	var t := tm * TM10_PER_TM
	var x := tan_a / sqrt(2.0 * PI * hs / (G * t * t))
	var breaking := A / sqrt(tan_a) * x * exp(-B * rc / (hs * x * rough))
	var top := C * exp(-D * rc / (hs * rough))
	return minf(breaking, top) * sqrt(G * hs * hs * hs)


## Least crest freeboard (m) that keeps q at or under limit (bisection: q falls as rc rises).
static func freeboard_for(hs: float, tm: float, limit: float, cot: float, rough: float, factor := 1.0) -> float:
	var lo := 0.0
	var hi := 6.0 * hs
	for i in 50:
		var mid := (lo + hi) / 2.0
		if q(hs, tm, mid, cot, rough) * factor > limit:
			lo = mid
		else:
			hi = mid
	return hi


## Overtopping of a section: freeboard to its top (the crown wall's, when it has one), and a
## crown wall behind an armour crest Gc wide lets less over: Cr = 3.06 exp(-1.5 Gc/Hs), at
## most 1 (Besley 1999 / EurOtop 2007 Eq 6.8, outside the Rock Manual).
static func section_q(s: Section, hs: float, tm: float, swl: float) -> float:
	return q(hs, tm, s.top() - swl, s.cot, s.roughness()) * wall_factor(s, hs)


## A second opinion, from outside the Rock Manual: Molines and Medina's "Q6" (2016, Journal of
## Waterway, Port, Coastal and Ocean Engineering), an explicit formula they fitted to the CLASH
## neural network's predictions and checked on 1,307 CLASH tests of mound breakwaters with
## crown walls in non-breaking waves (rMSE 12 % of log Q). Eq 15 with Table 3:
## ln Q = tau2 tau3 tau4 tau5 tau6 (a1 + b1 Rc / (gamma_f Hm0)), Q = q / sqrt(g Hm0^3).
## gamma_f from its Table 4 (Q6 column): rock 2 layers 0.48, cubes 2 layers random 0.51, the
## interlocking single layer as Accropode 0.48. Perpendicular waves (gamma_beta 1).
const Q6_ROUGH := {rock = 0.48, cube = 0.51, interlock = 0.48}
## Table 1, the ranges Q6 was fitted in: Rc/Hm0, Ir, Rc/h, Gc/Hm0, Ac/Rc, ht/Hm0.
const Q6_RANGE := {r = [0.52, 3.75], ir = [1.65, 7.21], rch = [0.09, 1.34], gc = [0.0, 3.5],
	ac = [0.38, 1.38], ht = [1.45, 17.5]}


## Q6 for a section in a storm at still water swl: {q (m3/s per m), lo, hi (the 90 % band,
## Eq 18), ln_q1, tau: [tau2..tau6], gf, ir, r, rch, gc, ac, ht, h, t, outside: [names]}.
## rc: another freeboard to the top, the armour crest moving with it (for the chart).
static func clash(s: Section, hs: float, tm: float, swl: float, rc := NAN) -> Dictionary:
	var top_rc := s.top() - swl
	var ac_rc := (s.crest - swl) / top_rc if top_rc > 0.0 else 1.0
	if is_nan(rc):
		rc = top_rc
	var ac := rc * ac_rc
	var g := s.armour_g()
	var gf: float = Q6_ROUGH[g.kind if Gradings.is_unit(g) else "rock"]
	var t := tm * TM10_PER_TM
	var h := swl - s.seabed
	var ht := swl - s.toe_top if s.toe != "" and s.toe_top > s.seabed else h
	var gc := s.wall_berm() if s.has_wall() else s.crest_width
	var ir := (1.0 / s.cot) / sqrt(TAU * hs / (G * t * t))
	var r := rc / hs
	var ln_q1 := -1.6 - 2.6 * r / gf
	var tau := [1.20 - 0.05 * ir * sqrt(maxf(r, 0.0)),
		1.0 + 2.0 * exp(-35.0 * rc / h),
		maxf(0.95, 0.85 + 0.13 * gc / hs),
		0.85 + 0.15 * ac / rc if rc > 0.0 else 1.0,
		maxf(1.0, 1.2 - 0.5 * rc / h) if ht < h else 1.0]
	var ln_q := ln_q1
	for k: float in tau:
		ln_q *= k
	var spread := 1.65 * sqrt(maxf(-0.15 * ln_q - 0.51, 0.0))
	var root := sqrt(G * hs * hs * hs)
	var v := {r = r, ir = ir, rch = rc / h, gc = gc / hs, ac = ac / rc if rc > 0.0 else 1.0, ht = ht / hs}
	var outside := []
	for k: String in Q6_RANGE:
		if v[k] < Q6_RANGE[k][0] or v[k] > Q6_RANGE[k][1]:
			outside.append(k)
	return {q = exp(ln_q) * root, lo = exp(ln_q - spread) * root, hi = exp(ln_q + spread) * root,
		ln_q1 = ln_q1, ln_q = ln_q, tau = tau, gf = gf, ir = ir, r = r, rch = v.rch, gc = v.gc, ac = v.ac,
		ht = v.ht, h = h, t = t, rc = rc, outside = outside}


## The water on the crest, after Mares-Nasarre, Molines, Gomez-Martin and Medina (2021, Coastal
## Engineering 164, 103810): the overtopping layer thickness and flow velocity in the middle of
## the crest exceeded by 2 % of the waves, fitted on 2D tests of mound breakwaters with no crown
## wall (slope 1:1.5) in breaking waves, and on a neural network trained on them.
## Eq 9: h2%/Hm0 = C1 + C2 m + C3 (Rc/Hm0 - 1) + C4 Ir + C5 hs/Hm0 >= 0, 90 % band +-0.064 (Eq 12).
## Eq 15: u2%/(Hm0/Tm-1,0) = D1 + D2 m + D3 (Rc/Hm0 - 1) + D4 Ir^2 + D5 hs/Hm0 >= 0, band +-0.744 (Eq 16).
## m the bottom slope, hs the depth at the toe, Ir with Tm-1,0. Tables 3 and 4; the interlocking
## single layer as their Cubipod single layer.
const FLOW_C := {interlock = [0.0, -4.0, -1.0 / 3.0, 0.095, -0.03], cube = [0.0, -2.0, -0.3, 0.085, -0.02],
	rock = [1.0 / 3.0, -10.0, -0.45, 0.08, -0.03]}
const FLOW_D := {interlock = [2.0, 20.0, -2.0, 0.20, -1.0], cube = [4.0, -30.0, -2.0, 0.20, -1.0],
	rock = [2.0, -30.0, -3.0, 0.25, -0.5]}
## Exponential and Rayleigh tails above the 2 % values (Eqs 13 and 17): Ch 4, Cu 3.5.
const FLOW_CH := 4.0
const FLOW_CU := 3.5
## A site without a "slope" (the seabed's rise per metre, seaward of the toe): 1:50.
const FORESHORE_M := 0.02
## Its tests (Table 2): bottom slopes 2..4 %, Rc/Hm0 0.29..1.77, hs/Hm0 about 1.2..4.3 and Ir
## about 2.5..5 (worked out from the test matrix).
const FLOW_RANGE := {m = [0.02, 0.04], r = [0.29, 1.77], hh = [1.2, 4.3], ir = [2.5, 5.0]}


static func foreshore(site: Dictionary) -> float:
	return float(site.get("slope", FORESHORE_M))


## The formulas alone: kind rock/cube/interlock, bottom slope m, Hm0, Tm-1,0, crest freeboard
## rc, depth at the toe d. {h, u (2 %), h_lo, h_hi, u_lo, u_hi, ir, r, hh, outside: [names]}.
static func flow_at(kind: String, m: float, hs: float, t10: float, rc: float, d: float, cot := 1.5) -> Dictionary:
	var ir := (1.0 / cot) / sqrt(TAU * hs / (G * t10 * t10))
	var r := rc / hs
	var hh := d / hs
	var c: Array = FLOW_C[kind]
	var e: Array = FLOW_D[kind]
	var hd: float = c[0] + c[1] * m + c[2] * (r - 1.0) + c[3] * ir + c[4] * hh
	var ud: float = e[0] + e[1] * m + e[2] * (r - 1.0) + e[3] * ir * ir + e[4] * hh
	var v := {m = m, r = r, hh = hh, ir = ir}
	var outside := []
	for k: String in FLOW_RANGE:
		if v[k] < FLOW_RANGE[k][0] or v[k] > FLOW_RANGE[k][1]:
			outside.append(k)
	var uh := hs / t10
	return {h = maxf(hd, 0.0) * hs, u = maxf(ud, 0.0) * uh, hd = hd, ud = ud,
		h_lo = maxf(hd - 0.064, 0.0) * hs, h_hi = maxf(hd + 0.064, 0.0) * hs,
		u_lo = maxf(ud - 0.744, 0.0) * uh, u_hi = maxf(ud + 0.744, 0.0) * uh,
		ir = ir, r = r, hh = hh, outside = outside}


## For a section in a storm (Tm): on the armour crest, in front of any wall. Adds kind, t10, rc, d,
## m, and "slope" / "wall" to outside when the section is not like the tested ones. m: the
## site's bottom slope (foreshore(site)).
static func flow(s: Section, hs: float, tm: float, swl: float, m := FORESHORE_M) -> Dictionary:
	var g := s.armour_g()
	var kind: String = g.kind if Gradings.is_unit(g) else "rock"
	var t10 := tm * TM10_PER_TM
	var rc := s.crest - swl
	var d := swl - s.seabed
	var f := flow_at(kind, m, hs, t10, rc, d, s.cot)
	f.merge({kind = kind, t10 = t10, rc = rc, d = d, m = m})
	if absf(s.cot - 1.5) > 0.01:
		f.outside.append("slope")
	if s.has_wall():
		f.outside.append("wall")
	return f


## How deep or fast the water gets on the worst of n waves, from the 2 % values and the tails.
static func flow_worst(f: Dictionary, n: float) -> Dictionary:
	return {h = f.h * log(n) / FLOW_CH, u = f.u * sqrt(log(n) / FLOW_CU)}


static func wall_factor(s: Section, hs: float) -> float:
	return minf(1.0, 3.06 * exp(-1.5 * s.wall_berm() / hs)) if s.has_wall() else 1.0
