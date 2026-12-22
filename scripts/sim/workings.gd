class_name Workings
## Every design check worked out step by step, the way an engineer writes it on a whiteboard:
## the givens, each formula with the numbers put in, the answer, and what it is compared with.
## The numbers are worked out again here, one step at a time, from the same formulas as
## Stability, Overtopping, CrownWall and Checks; tests/test_workings.gd checks that every
## answer comes out the same as theirs.
## Each board: {id, title, state, source, steps, answer}. steps: [kind, text] pairs, kinds:
## GIVEN (a value from the brief or the design), STEP (a formula with its numbers), NOTE (a
## remark), ANSWER (the result, boxed), VERDICT (the comparison, in the state's colour).
## Text between $ signs is maths in TeX (MathTeX sets it); a step starting with two spaces
## carries on the one before. answer: the number the check rests on (Sd, Nod, Hs/(delta Dn),
## q, the wall's least safety factor, u1%, the Dn50 needed), for the tests.

const GIVEN := "given"
const STEP := "step"
const NOTE := "note"
const ANSWER := "answer"
const VERDICT := "verdict"

const G := Stability.G
const SKIPPED := ["quay", "entrance", "cost"]   # worked on the Harbour and Quarry pages


static func boards(site: Dictionary, s: Section) -> Array:
	var out := [_givens(site, s)]
	for r: Dictionary in Checks.run(site, s):
		if r.id in SKIPPED:
			continue
		var b: Dictionary
		match r.id:
			"armour":
				var storm: Dictionary = site.storms.filter(func(x: Dictionary) -> bool: return x.name == r.storm)[0]
				b = _armour(s, storm)
			"overtopping":
				b = _overtopping(site, s)
			"wall":
				b = _wall(site, s)
			"rear":
				b = _rear(site, s)
			"head":
				b = _head(site, s)
			"crest":
				b = _crest(site, s)
			"filter":
				b = _filter(s)
			"toe":
				b = _toe(site, s)
			"scour":
				b = _scour(site, s)
		b.id = r.id
		b.title = r.title
		b.state = r.state
		b.source = r.source
		b.steps.append([VERDICT, "%s  (%s)" % [r.value, r.need]])
		out.append(b)
	return out


# ---------------------------------------------------------------- the brief

static func _givens(site: Dictionary, s: Section) -> Dictionary:
	var st := []
	st.append([GIVEN, "Seabed %s m, design water level %s m: depth $h = %s$ m" % [
		_lvl(float(site.seabed)), _lvl(float(site.water_level)), _n(Site.depth(site), 1)]])
	st.append([GIVEN, "Bottom slope seaward of the toe: 1:%d" % roundi(1.0 / Overtopping.foreshore(site))])
	for storm: Dictionary in site.storms:
		st.append([GIVEN, "%s storm: $H_s = %s$ m, $T_m = %s$ s, %d h, $S_d$ allowed %s" % [
			storm.name, _n(storm.hs), _n(storm.tm, 1), int(storm.hours), _n(storm.sd_max, 0)]])
	st.append([GIVEN, "$\\rho_r = %.0f$ kg/m³ (rock), $\\rho_w = %.0f$ kg/m³ (sea), $g = %s$ m/s²" % [
		Stability.RHO_ROCK, Stability.RHO_SEA, _n(G)]])
	st.append([STEP, r"$\Delta = \frac{\rho_r}{\rho_w} - 1 = \frac{%.0f}{%.0f} - 1 = %s$" % [
		Stability.RHO_ROCK, Stability.RHO_SEA, _n(Stability.delta(), 3)]])
	st.append([GIVEN, r"Front slope 1:%s ($\tan\alpha = %s$), crest %s m, %s m wide" % [
		_n(s.cot), _n(1.0 / s.cot, 3), _lvl(s.crest), _n(s.crest_width, 1)]])
	var p := s.permeability()
	st.append([GIVEN, "Notional permeability $P = %s$ (%s, Fig 5.39)" % [_n(p, 1), {0.1: "impermeable core",
		0.4: "underlayer on a permeable core", 0.5: "armour straight on the core"}.get(p, "")]])
	return {id = "givens", title = "The brief", state = -1, source = "Site brief, Box 5.13", steps = st, answer = 0.0}


# ---------------------------------------------------------------- armour

static func _armour(s: Section, storm: Dictionary) -> Dictionary:
	var g := s.armour_g()
	if Gradings.is_unit(g):
		return _units(s, storm, g, s.armour_dn())
	var st := []
	var m := Gradings.m50(g)
	st.append([GIVEN, "%s storm: $H_s = %s$ m, $T_m = %s$ s, %d h" % [storm.name, _n(storm.hs), _n(storm.tm, 1), int(storm.hours)]])
	st.append([GIVEN, "%s: $M_{50} = %s$ kg (the grading's least)" % [g.name, _n(m, 0)]])
	var dn := s.armour_dn()
	st.append([STEP, r"$D_{n50} = \left(\frac{M_{50}}{\rho_r}\right)^{1/3} = \left(\frac{%s}{%.0f}\right)^{1/3} = %s$ m" % [
		_n(m, 0), Gradings.density(g), _n(dn, 3)]])
	var sd := _rock_damage(st, s, storm, dn, s.cot)
	var lv := Stability.damage_levels(s.cot)
	var allowed := float(storm.sd_max)
	st.append([GIVEN, "Table 5.23 at 1:%s: start of damage %s, failure %s; the brief allows %s" % [
		_n(s.cot), _n(lv.start, 1), _n(lv.failure, 1), _n(allowed, 0)]])
	var need := dn * pow(sd / allowed, 0.2)
	st.append([NOTE, r"$S_d \propto D_{n50}^{-5}$, so $D_{n50} = %s \times \left(\frac{%s}{%s}\right)^{0.2} = %s$ m is enough ($M_{50}$ %s t)" % [
		_n(dn, 3), _n(sd), _n(allowed, 0), _n(need, 3), _n(Stability.m50(need) / 1000.0, 1)]])
	if not storm.has("h2"):
		var kd := 4.0 if s.permeability() > 0.1 else 1.0
		var ns := Stability.ns_hudson(s.cot, allowed, kd)
		st.append([NOTE, r"Hudson check (Eq 5.135): $\frac{H_s}{\Delta D_{n50}} = 0.7\,(K_D \cot\alpha)^{1/3} S_d^{0.15} = 0.7 \times (%s \times %s)^{1/3} \times %s^{0.15} = %s$, so $D_{n50} = %s$ m" % [
			_n(kd, 0), _n(s.cot), _n(allowed, 0), _n(ns, 3), _n(float(storm.hs) / (Stability.delta() * ns), 3)]])
	return {steps = st, answer = sd, plot = stability_plot(s, storm, dn, s.cot, lv.failure)}


## The damage Sd on rock armour of size dn on a slope 1:cot, written out: Van der Meer in deep
## water (Eqs 5.136-5.138) or Van Gent et al on a shallow foreshore (Eqs 5.139/5.140).
static func _rock_damage(st: Array, s: Section, storm: Dictionary, dn: float, cot: float) -> float:
	var hs := float(storm.hs)
	var tm := float(storm.tm)
	var p := s.permeability()
	var dlt := Stability.delta()
	var raw := int(round(float(storm.hours) * 3600.0 / tm))
	var n := mini(raw, Stability.N_MAX)
	st.append([STEP, r"$N = \frac{t}{T_m} = \frac{%d \times 3600}{%s} = %d$ waves%s" % [int(storm.hours), _n(tm, 1), raw,
		", capped at %d (Table 5.24)" % Stability.N_MAX if raw > Stability.N_MAX else ""]])
	var ns := hs / (dlt * dn)
	st.append([STEP, r"$N_s = \frac{H_s}{\Delta D_{n50}} = \frac{%s}{%s \times %s} = %s$" % [_n(hs), _n(dlt, 3), _n(dn, 3), _n(ns, 3)]])
	var shallow := storm.has("h2")
	var t := Checks._tm10(storm) if shallow else tm
	var tname := "T_{m-1,0}" if shallow else "T_m"
	if shallow:
		st.append([GIVEN, "Shallow foreshore: $H_{2\\%%} = %s\\,H_s = %s$ m, $T_{m-1,0} = %s$ s (wave model)" % [
			_n(float(storm.h2)), _n(hs * float(storm.h2)), _n(t, 2)]])
	var som := TAU * hs / (G * t * t)
	st.append([STEP, r"$s = \frac{2\pi H_s}{g %s^2} = \frac{2\pi \times %s}{%s \times %s^2} = %s$" % [tname, _n(hs), _n(G), _n(t, 2), _n(som, 4)]])
	var x := (1.0 / cot) / sqrt(som)
	st.append([STEP, r"$\xi = \frac{\tan\alpha}{\sqrt{s}} = \frac{1/%s}{\sqrt{%s}} = %s$" % [_n(cot), _n(som, 4), _n(x, 3)]])
	var cpl := Stability.C_PL_SHALLOW if shallow else Stability.C_PL
	var cs := Stability.C_S_SHALLOW if shallow else Stability.C_S
	var xcr := Stability.xi_cr(cot, p, cpl, cs)
	st.append([STEP, r"Eq 5.138: $\xi_{cr} = \left(\frac{%s}{%s} P^{0.31} \sqrt{\tan\alpha}\right)^{\frac{1}{P+0.5}} = (%s \times %s \times %s)^{1/%s} = %s$" % [
		_n(cpl, 1), _n(cs, 1), _n(cpl / cs, 2), _n(pow(p, 0.31), 3), _n(sqrt(1.0 / cot), 3), _n(p + 0.5, 1), _n(xcr, 3)]])
	var plunge := x < xcr if shallow else (cot >= 4.0 or x < xcr)
	st.append([NOTE, ((r"$\xi < \xi_{cr}$" if x < xcr else r"$\xi \ge \xi_{cr}$, but the slope is 1:4 or gentler") + ": plunging waves")
		if plunge else r"$\xi \ge \xi_{cr}$: surging waves"])
	var base: float
	var sd: float
	var fit := r"$N_s = c \left(\frac{S_d}{\sqrt{N}}\right)^{0.2}$ with "
	if shallow:
		var hr := 1.0 / float(storm.h2)
		if plunge:
			base = cpl * pow(p, 0.18) * hr * pow(x, -0.5)
			st.append([STEP, "Eq 5.139: " + fit + r"$c = 8.4\,P^{0.18} \frac{H_s}{H_{2\%}} \xi^{-0.5}$"])
			st.append([STEP, r"  $c = 8.4 \times %s \times %s \times %s^{-0.5} = %s$" % [_n(pow(p, 0.18), 3), _n(hr, 3), _n(x, 3), _n(base, 3)]])
		else:
			base = cs * pow(p, -0.13) * hr * sqrt(cot) * pow(x, p)
			st.append([STEP, "Eq 5.140: " + fit + r"$c = 1.3\,P^{-0.13} \frac{H_s}{H_{2\%}} \sqrt{\cot\alpha}\, \xi^P$"])
			st.append([STEP, r"  $c = 1.3 \times %s \times %s \times %s \times %s^{%s} = %s$" % [_n(pow(p, -0.13), 3), _n(hr, 3),
				_n(sqrt(cot), 3), _n(x, 3), _n(p, 1), _n(base, 3)]])
		var nn := maxi(n, 1)
		sd = pow(ns / base, 5.0) * sqrt(float(nn))
		st.append([STEP, r"$S_d = \left(\frac{N_s}{c}\right)^5 \sqrt{N} = \left(\frac{%s}{%s}\right)^5 \times \sqrt{%d} = %s$" % [_n(ns, 3), _n(base, 3), nn, _n(sd)]])
	else:
		if plunge:
			base = cpl * pow(p, 0.18) / sqrt(x)
			st.append([STEP, "Eq 5.136: " + fit + r"$c = 6.2\,P^{0.18} \xi^{-0.5}$"])
			st.append([STEP, r"  $c = 6.2 \times %s \times %s^{-0.5} = %s$" % [_n(pow(p, 0.18), 3), _n(x, 3), _n(base, 3)]])
		else:
			base = cs * pow(p, -0.13) * sqrt(cot) * pow(x, p)
			st.append([STEP, "Eq 5.137: " + fit + r"$c = 1.0\,P^{-0.13} \sqrt{\cot\alpha}\, \xi^P$"])
			st.append([STEP, r"  $c = %s \times %s \times %s^{%s} = %s$" % [_n(pow(p, -0.13), 3), _n(sqrt(cot), 3), _n(x, 3), _n(p, 1), _n(base, 3)]])
		var nn := float(n)
		var scale := 1.0
		if nn < 1000.0:
			scale = nn / 1000.0
			nn = 1000.0
		sd = pow(ns / base, 5.0) * sqrt(nn) * scale
		st.append([STEP, r"$S_d = \left(\frac{N_s}{c}\right)^5 \sqrt{N} = \left(\frac{%s}{%s}\right)^5 \times \sqrt{%d} = %s$" % [_n(ns, 3), _n(base, 3), int(nn), _n(sd / scale)]])
		if scale < 1.0:
			st.append([STEP, r"Under 1000 waves: $\times \frac{N}{1000} = \times %s = %s$ (note to Table 5.23)" % [_n(scale, 3), _n(sd)]])
	st.append([ANSWER, "$S_d = %s$" % _n(sd)])
	return sd


## Concrete units on the trunk (dn = the units' own) or the head (dn already cut by 1.15).
static func _units(s: Section, storm: Dictionary, g: Dictionary, dn: float, head := false) -> Dictionary:
	var st := []
	var hs := float(storm.hs)
	var tm := float(storm.tm)
	var dlt := Gradings.delta(g)
	st.append([GIVEN, "%s storm: $H_s = %s$ m, $T_m = %s$ s, %d h" % [storm.name, _n(hs), _n(tm, 1), int(storm.hours)]])
	st.append([GIVEN, "%s: %s t of concrete at %.0f kg/m³" % [g.name, _n(float(g.mass) / 1000.0, 1), Gradings.density(g)]])
	st.append([STEP, r"$\Delta = \frac{\rho_c}{\rho_w} - 1 = \frac{%.0f}{%.0f} - 1 = %s$" % [Gradings.density(g), Stability.RHO_SEA, _n(dlt, 3)]])
	var dn0 := Gradings.dn50(g)
	st.append([STEP, r"$D_n = \left(\frac{M}{\rho_c}\right)^{1/3} = \left(\frac{%s}{%.0f}\right)^{1/3} = %s$ m" % [_n(float(g.mass), 0), Gradings.density(g), _n(dn0, 3)]])
	if head:
		st.append([STEP, "At the head the units count for less: $D_n / %s = %s$ m (game value, the manual's 1 to 1.3)" % [
			_n(Checks.UNIT_HEAD), _n(dn, 3)]])
	var ns := hs / (dlt * dn)
	st.append([STEP, r"$N_s = \frac{H_s}{\Delta D_n} = \frac{%s}{%s \times %s} = %s$" % [_n(hs), _n(dlt, 3), _n(dn, 3), _n(ns, 3)]])
	if g.kind == "cube":
		var n := Stability.waves(storm.hours, tm)
		var som := Stability.steepness(hs, tm)
		st.append([STEP, r"$N = %d$ waves, $s_{om} = \frac{2\pi H_s}{g T_m^2} = %s$" % [n, _n(som, 4)]])
		st.append([STEP, r"Eq 5.152: $N_s = \left(6.7 \frac{N_{od}^{0.4}}{N^{0.3}} + 1.0\right) s_{om}^{-0.1}$"])
		var xx := ns * pow(som, 0.1) - 1.0
		st.append([STEP, r"  $N_s\, s_{om}^{0.1} - 1 = %s \times %s - 1 = %s$" % [_n(ns, 3), _n(pow(som, 0.1), 3), _n(xx, 3)]])
		var nod := Units.cube_nod(ns, n, som)
		if xx > 0.0:
			st.append([STEP, r"$N_{od} = \left(\frac{%s \times N^{0.3}}{6.7}\right)^{2.5} = \left(\frac{%s \times %s}{6.7}\right)^{2.5} = %s$" % [
				_n(xx, 3), _n(xx, 3), _n(pow(float(n), 0.3), 2), _n(nod, 3)]])
		else:
			st.append([NOTE, "Below 0: no cube moves"])
		st.append([ANSWER, "$N_{od} = %s$ units per strip" % _n(nod, 3)])
		st.append([GIVEN, "Table 5.33: start of damage 0.5, some damage 1, failure 2"])
		return {steps = st, answer = nod}
	st.append([GIVEN, "Interlocking, one layer (Table 5.35): design %s, damage starts %s (Eq 5.159), fails %s (Eq 5.160)" % [
		_n(Units.LOCK_DESIGN, 1), _n(Units.LOCK_START, 1), _n(Units.LOCK_FAIL, 1)]])
	st.append([ANSWER, "$N_s = %s$" % _n(ns, 3)])
	var need := Gradings.density(g) * pow(hs / (dlt * Units.LOCK_DESIGN), 3.0)
	st.append([NOTE, r"For $N_s = %s$: $M = \rho_c \left(\frac{H_s}{%s\,\Delta}\right)^3 = %s$ t" % [
		_n(Units.LOCK_DESIGN, 1), _n(Units.LOCK_DESIGN, 1), _n(need / 1000.0, 1)]])
	return {steps = st, answer = ns}


# ---------------------------------------------------------------- overtopping

static func _overtopping(site: Dictionary, s: Section) -> Dictionary:
	var st := []
	var storm := Site.worst(site)
	var hs := float(storm.hs)
	var swl := float(site.water_level)
	st.append([GIVEN, "%s storm (the highest waves): $H_s = %s$ m, $T_m = %s$ s" % [storm.name, _n(hs), _n(storm.tm, 1)]])
	var t := float(storm.tm) * Overtopping.TM10_PER_TM
	st.append([STEP, r"$T_{m-1,0} = 1.1\,T_m = %s$ s (JONSWAP, game value)" % _n(t, 2)])
	var rc := s.top() - swl
	st.append([STEP, "$R_c = %s - (%s) = %s$ m, the %s above the water level" % [
		_lvl(s.top()), _lvl(swl), _n(rc), "wall top" if s.has_wall() else "crest"]])
	var gf := s.roughness()
	st.append([GIVEN, r"Roughness $\gamma_f = %s$ (%s)" % [_n(gf), "Table 5.10" if s.concrete() else "rock, Table 5.8 notes"]])
	var tan_a := 1.0 / s.cot
	var x := tan_a / sqrt(TAU * hs / (G * t * t))
	st.append([STEP, r"$\xi = \frac{\tan\alpha}{\sqrt{2\pi H_s / (g T_{m-1,0}^2)}} = \frac{%s}{\sqrt{2\pi \times %s / (%s \times %s^2)}} = %s$" % [
		_n(tan_a, 3), _n(hs), _n(G), _n(t, 2), _n(x, 3)]])
	var a := Overtopping.A / sqrt(tan_a) * x * exp(-Overtopping.B * rc / (hs * x * gf))
	st.append([STEP, r"Eq 5.32: $\frac{q}{\sqrt{g H_s^3}} = \frac{0.067}{\sqrt{\tan\alpha}}\, \xi \exp\left(-4.3 \frac{R_c}{H_s\, \xi\, \gamma_f}\right)$"])
	st.append([STEP, r"  $= \frac{0.067}{\sqrt{%s}} \times %s \times \exp\left(-4.3 \times \frac{%s}{%s \times %s \times %s}\right) = %s$" % [
		_n(tan_a, 3), _n(x, 3), _n(rc), _n(hs), _n(x, 3), _n(gf), _sci(a)]])
	var b := Overtopping.C * exp(-Overtopping.D * rc / (hs * gf))
	st.append([STEP, r"Eq 5.33, the most: $0.2 \exp\left(-2.3 \frac{R_c}{H_s \gamma_f}\right) = 0.2 \times \exp\left(-2.3 \times \frac{%s}{%s \times %s}\right) = %s$" % [
		_n(rc), _n(hs), _n(gf), _sci(b)]])
	var root := sqrt(G * hs * hs * hs)
	var q := minf(a, b) * root
	st.append([STEP, r"$q = %s \times \sqrt{%s \times %s^3} = %s$ m³/s per m (the smaller of the two)" % [
		_sci(minf(a, b)), _n(G), _n(hs), _sci(q)]])
	if s.has_wall():
		var cr := Overtopping.wall_factor(s, hs)
		st.append([STEP, r"Wall behind %s m of armour crest: $C_r = 3.06 \exp\left(-1.5 \frac{G_c}{H_s}\right) = 3.06 \times \exp\left(-1.5 \times \frac{%s}{%s}\right) = %s$, at most 1 (EurOtop Eq 6.8)" % [
			_n(s.wall_berm(), 1), _n(s.wall_berm(), 1), _n(hs), _n(cr, 3)]])
		q *= cr
		st.append([STEP, r"$q = %s \times %s = %s$ m³/s per m" % [_sci(q / cr), _n(cr, 3), _sci(q)]])
	st.append([ANSWER, "$q = %s$ l/s per m" % _n(q * 1000.0, 3)])
	var lim: Dictionary = Overtopping.LIMITS[site.behind]
	st.append([GIVEN, "Table 5.4, %s: $q$ under %s l/s per m" % [String(lim.label).to_lower(), Checks._num(lim.q * 1000.0)]])
	var need := Overtopping.freeboard_for(hs, float(storm.tm), lim.q, s.cot, gf, Overtopping.wall_factor(s, hs))
	st.append([NOTE, "For the limit (solved by halving): $R_c = %s$ m, top at %s m" % [_n(need), _lvl(swl + need)]])
	_clash(st, s, storm, swl, q)
	_flow(st, s, storm, swl, Overtopping.foreshore(site))
	return {steps = st, answer = q, plot = _overtopping_plot(s, storm, rc, q, need, lim)}


## The second opinion: the CLASH neural network, through Molines and Medina's explicit Q6.
static func _clash(st: Array, s: Section, storm: Dictionary, swl: float, q: float) -> void:
	var hs := float(storm.hs)
	var c := Overtopping.clash(s, hs, float(storm.tm), swl)
	var tau: Array = c.tau
	st.append([NOTE, "Second opinion, outside the manual: the CLASH neural network (10,000 lab tests), as Molines and Medina's formula Q6 (2016)"])
	st.append([STEP, r"$\ln Q_1 = -1.6 - 2.6 \frac{R_c}{\gamma_f H_s} = -1.6 - 2.6 \times \frac{%s}{%s \times %s} = %s$  ($\gamma_f = %s$, its Table 4)" % [
		_n(c.rc), _n(c.gf), _n(hs), _n(c.ln_q1, 3), _n(c.gf)]])
	st.append([STEP, r"$Ir = %s$ with $T_{m-1,0} = %s$ s: $\tau_2 = 1.20 - 0.05\,Ir \sqrt{\frac{R_c}{H_s}} = %s$" % [_n(c.ir, 3), _n(c.t, 2), _n(tau[0], 3)]])
	st.append([STEP, r"Depth $h = %s$ m: $\tau_3 = 1 + 2 \exp\left(-35 \frac{R_c}{h}\right) = %s$" % [_n(c.h), _n(tau[1], 3)]])
	st.append([STEP, r"Armour crest $G_c = %s$ m: $\tau_4 = \max\left(0.95, 0.85 + 0.13 \frac{G_c}{H_s}\right) = %s$" % [_n(c.gc * hs, 1), _n(tau[2], 3)]])
	st.append([STEP, r"$\frac{A_c}{R_c} = %s$: $\tau_5 = 0.85 + 0.15 \frac{A_c}{R_c} = %s$; toe berm: $\tau_6 = %s$" % [_n(c.ac, 3), _n(tau[3], 3), _n(tau[4], 3)]])
	st.append([STEP, r"$\ln Q = \tau_2 \tau_3 \tau_4 \tau_5 \tau_6 \ln Q_1 = %s$; $q = e^{%s} \sqrt{g H_s^3} = %s$ m³/s per m" % [
		_n(c.ln_q, 3), _n(c.ln_q, 3), _sci(c.q)]])
	st.append([NOTE, "  90 %% band (its Eq 18): %s to %s l/s per m" % [_n(c.lo * 1000.0, 3), _n(c.hi * 1000.0, 3)]])
	var words := {r = r"$R_c/H_s$", ir = "$Ir$", rch = r"$R_c/h$", gc = r"$G_c/H_s$", ac = r"$A_c/R_c$", ht = r"$h_t/H_s$"}
	if not (c.outside as Array).is_empty():
		st.append([NOTE, "  outside what it was fitted on: %s; take it as a rough guide" % ", ".join((c.outside as Array).map(func(k: String) -> String: return words[k]))])
	var ratio: float = c.q / maxf(q, 1e-15)
	st.append([NOTE, "  %s the manual's: %s" % ["about the same as" if ratio > 0.5 and ratio < 2.0 else ("%s times" % _n(ratio, 1) if ratio >= 2.0 else "%s of" % _n(ratio, 2)),
		"the two agree" if c.lo <= q and q <= c.hi else ("the manual is on the safe side" if q > c.hi else "the network expects more water: worth a margin")]])


## "- 0.45 \times 0.51 + 0.08 \times 3.22 ...": signed coefficients times their values.
static func _terms(coefs: Array, vals: Array) -> String:
	var out := ""
	for i in coefs.size():
		var k: float = coefs[i]
		var v: String = vals[i]
		out += " %s %s \\times %s" % ["-" if k < 0.0 else "+", String.num(absf(k), 3), "(%s)" % v if v.begins_with("-") else v]
	return out


## How deep and fast the water runs over the crest: Mares-Nasarre et al (2021), Eqs 9 and 15.
static func _flow(st: Array, s: Section, storm: Dictionary, swl: float, m: float) -> void:
	var hs := float(storm.hs)
	var f := Overtopping.flow(s, hs, float(storm.tm), swl, m)
	var c: Array = Overtopping.FLOW_C[f.kind]
	var e: Array = Overtopping.FLOW_D[f.kind]
	var names := {rock = "rock, 2 layers", cube = "cubes, 2 layers", interlock = "their single-layer Cubipod"}
	st.append([NOTE, "The water on the crest (outside the manual): Mares-Nasarre, Molines, Gómez-Martín and Medina (2021), the layer thickness and speed at mid-crest that 2 % of the waves exceed"])
	st.append([GIVEN, r"Crest $R_c = %s$ m, depth at the toe $h_s = %s$ m, bottom slope $m = %s$ (1:%d, the brief), $Ir = %s$; coefficients for %s (Tables 3 and 4)" % [
		_n(f.rc), _n(f.d), String.num(m, 3), roundi(1.0 / m), _n(f.ir, 3), names[f.kind]]])
	var r1 := _n(f.r - 1.0, 2)
	var ir := _n(f.ir, 2)
	var hh := _n(f.hh, 2)
	st.append([STEP, r"Eq 9: $\frac{h_{c2\%}}{H_s} = C_1 + C_2 m + C_3 \left(\frac{R_c}{H_s} - 1\right) + C_4 Ir + C_5 \frac{h_s}{H_s}$"])
	st.append([STEP, "  $= %s %s = %s$" % [String.num(c[0], 3), _terms([c[1], c[2], c[3], c[4]], [String.num(m, 3), r1, ir, hh]), _n(f.hd, 3)]])
	st.append([STEP, r"Eq 15: $\frac{u_{c2\%}}{H_s / T_{m-1,0}} = D_1 + D_2 m + D_3 \left(\frac{R_c}{H_s} - 1\right) + D_4 Ir^2 + D_5 \frac{h_s}{H_s}$"])
	st.append([STEP, "  $= %s %s = %s$" % [String.num(e[0], 3), _terms([e[1], e[2], e[3], e[4]], [String.num(m, 3), r1, ir + "^2", hh]), _n(f.ud, 3)]])
	if f.hd <= 0.0:
		st.append([NOTE, "  Below 0: hardly any water reaches the middle of the crest"])
		return
	st.append([STEP, r"$h_{c2\%%} = %s \times %s = %s$ m deep, $u_{c2\%%} = %s \times \frac{%s}{%s} = %s$ m/s" % [
		_n(f.hd, 3), _n(hs), _n(f.h, 2), _n(f.ud, 3), _n(hs), _n(f.t10, 2), _n(f.u, 2)]])
	st.append([NOTE, "  90 %% bands (its Eqs 12 and 16): %s to %s m, %s to %s m/s" % [_n(f.h_lo, 2), _n(f.h_hi, 2), _n(f.u_lo, 2), _n(f.u_hi, 2)]])
	var n := Stability.waves(storm.get("hours", 6.0), float(storm.tm))
	var w := Overtopping.flow_worst(f, n)
	st.append([STEP, r"Worst of %s waves (Eqs 13, 17): $h = h_{c2\%%} \frac{\ln N}{4} = %s$ m, $u = u_{c2\%%} \sqrt{\frac{\ln N}{3.5}} = %s$ m/s" % [
		Checks._num(n), _n(w.h, 2), _n(w.u, 2)]])
	var words := {m = "a bottom slope outside 1:50 to 1:25", r = r"$R_c/H_s$", hh = r"$h_s/H_s$", ir = "$Ir$", slope = "a slope other than 1:1.5", wall = "a crown wall behind the crest"}
	if not (f.outside as Array).is_empty():
		st.append([NOTE, "  outside its tests: %s; take it as a rough guide" % ", ".join((f.outside as Array).map(func(k: String) -> String: return words[k]))])


# ---------------------------------------------------------------- crown wall

static func _wall(site: Dictionary, s: Section) -> Dictionary:
	var st := []
	var storm := Site.worst(site)
	var hs := float(storm.hs)
	var tm := float(storm.tm)
	var swl := float(site.water_level)
	var l := CrownWall.loads(s, hs, tm, swl)
	st.append([GIVEN, "%s storm: $H_s = %s$ m, $T_m = %s$ s; wall %s m wide, %s to %s m" % [storm.name, _n(hs), _n(tm, 1),
		_n(minf(s.wall_width, s.crest_width), 1), _lvl(s.wall_base()), _lvl(s.top())]])
	var x := CrownWall._xi(hs, tm, s.cot)
	var permeable := s.permeability() > 0.2
	var r := CrownWall.RU_A * x if x <= 1.5 else CrownWall.RU_B * pow(x, CrownWall.RU_C)
	st.append([STEP, r"$\xi_m = %s$, Table 5.3: $\frac{R_{u0.1\%%}}{H_s} = %s = %s$%s" % [_n(x, 3),
		r"1.12\,\xi_m" if x <= 1.5 else r"1.34\,\xi_m^{0.55}", _n(r, 3),
		", at most 2.58 (permeable core)" if permeable and r > CrownWall.RU_D else ""]])
	st.append([STEP, r"$R_{u0.1\%%} = %s \times %s = %s$ m; armour crest $R_{ca} = %s$ m above water" % [
		_n(minf(r, CrownWall.RU_D) if permeable else r, 3), _n(hs), _n(l.ru), _n(l.rca)]])
	if l.fh <= 0.0:
		st.append([NOTE, "$R_u$ below $R_{ca}$: the waves don't reach the wall, no wave load"])
	else:
		var over: float = l.ru - l.rca
		st.append([STEP, r"Eq 5.203: $p_i = \rho_w g (R_u - R_{ca}) = %.0f \times %s \times %s = %s$ kPa" % [CrownWall.RHO_W, _n(G), _n(over), _n(l.pi / 1000.0, 1)]])
		st.append([STEP, r"Eq 5.204: $y = \frac{R_u - R_{ca}}{\sin\alpha} \cdot \frac{\sin 15°}{\cos(\alpha - 15°)} = %s$ m" % _n(l.y, 3)])
		st.append([STEP, r"Eq 5.205: $y_{eff} = \min\left(\frac{y}{2}, %s\right) = %s$ m (%s m: the wall above the crest)" % [_n(s.wall, 1), _n(l.yeff, 3), _n(s.wall, 1)]])
		st.append([STEP, r"$V = \left(\frac{R_u - R_{ca}}{R_u}\right)^2 = \left(\frac{%s}{%s}\right)^2 = %s$ (Fig 5.83, game reading)" % [_n(over), _n(l.ru), _n(l.v, 3)]])
		var lom := G * tm * tm / TAU
		var ba := maxf(s.wall_berm(), 0.5)
		var prot := s.crest - s.wall_base()
		st.append([STEP, r"$L_{0m} = \frac{g T_m^2}{2\pi} = %s$ m; berm $B_a = %s$ m; face behind the armour $d = %s$ m" % [_n(lom, 1), _n(ba, 1), _n(prot)]])
		st.append([STEP, r"Eq 5.206: $F_H = 0.21 \sqrt{\frac{L_{0m}}{B_a}} \left(1.6\, p_i\, y_{eff} + \frac{V p_i d}{2}\right) = 0.21 \times %s \times (%s + %s) = %s$ kN/m" % [
			_n(sqrt(lom / ba), 3), _n(1.6 * l.pi * l.yeff / 1000.0, 1), _n(l.v * l.pi * prot / 2000.0, 1), _n(l.fh / 1000.0, 1)]])
		st.append([STEP, r"Eq 5.207: $M_H = 0.55\,(d + y_{eff})\,F_H = 0.55 \times %s \times %s = %s$ kNm/m" % [_n(prot + l.yeff, 3), _n(l.fh / 1000.0, 1), _n(l.mh / 1000.0, 1)]])
		st.append([STEP, r"Eq 5.208: $p_u = V p_i = %s$ kPa; $F_U = \frac{p_u B}{2} = %s$ kN/m; $M_U = F_U \frac{2B}{3} = %s$ kNm/m" % [
			_n(l.pu / 1000.0, 1), _n(l.fu / 1000.0, 1), _n(l.mu / 1000.0, 1)]])
	var h := s.top() - s.wall_base()
	var wet := clampf(swl - s.wall_base(), 0.0, h)
	var b2 := minf(s.wall_width, s.crest_width)
	st.append([STEP, r"$F_G = (\rho_c h - \rho_w h_{wet})\, B g = (%.0f \times %s - %.0f \times %s) \times %s \times %s = %s$ kN/m; $M_G = \frac{F_G B}{2} = %s$ kNm/m" % [
		Section.RHO_CONCRETE, _n(h), CrownWall.RHO_W, _n(wet), _n(b2, 1), _n(G), _n(l.fg / 1000.0, 1), _n(l.mg / 1000.0, 1)]])
	var least := minf(l.slide, l.tip)
	if l.fh > 0.0:
		st.append([STEP, r"Eq 5.199, sliding: $\frac{f\,(F_G - F_U)}{F_H} = \frac{%s \times (%s - %s)}{%s} = %s$" % [_n(CrownWall.FRICTION, 1),
			_n(l.fg / 1000.0, 1), _n(l.fu / 1000.0, 1), _n(l.fh / 1000.0, 1), _n(l.slide)]])
		st.append([STEP, r"Eq 5.200, tipping: $\frac{M_G - M_U}{M_H} = \frac{%s - %s}{%s} = %s$" % [_n(l.mg / 1000.0, 1),
			_n(l.mu / 1000.0, 1), _n(l.mh / 1000.0, 1), _n(l.tip)]])
		st.append([ANSWER, "Least safety factor $%s$ (needs 1.0)" % _n(least)])
	st.append([STEP, r"Armour crest in front: %s m, needs $3 D_{n50} = 3 \times %s = %s$ m" % [_n(s.wall_berm(), 1), _n(s.armour_dn(), 3), _n(3.0 * s.armour_dn())]])
	var face := s.crest - s.wall_base()
	var plot := {kind = "wall", base = s.wall_base(), top = s.top(), crest = s.crest, swl = swl,
		ru = swl + float(l.ru), b = b2, berm = s.wall_berm(), pi = l.pi, yeff = l.yeff, v = l.v,
		pu = l.pu, fh = l.fh, fu = l.fu, fg = l.fg,
		lever = 0.55 * (face + float(l.yeff))}   # FH acts this high above the base (Eq 5.207)
	return {steps = st, answer = least, plot = plot}


# ---------------------------------------------------------------- harbour side

static func _rear(site: Dictionary, s: Section) -> Dictionary:
	var st := []
	var storm := Site.worst(site)
	var hs := float(storm.hs)
	var t := float(storm.tm) * Overtopping.TM10_PER_TM
	var rc := s.top() - float(site.water_level)
	var gf := 0.45 if s.concrete() else 0.55
	st.append([GIVEN, r"%s storm: $H_s = %s$ m, $T_{m-1,0} = %s$ s; freeboard $R_c = %s$ m; $\gamma_f = %s$ (Eq 5.195)" % [
		storm.name, _n(hs), _n(t, 2), _n(rc), _n(gf)]])
	var xi := (1.0 / s.cot) / sqrt(TAU * hs / (G * t * t))
	var p := 0.5 * Checks.REAR_C1 / Checks.REAR_C0
	st.append([STEP, r"$\xi = %s$; the formulas switch at $p = \frac{c_1}{2 c_0} = \frac{5.1}{2 \times 1.45} = %s$" % [_n(xi, 3), _n(p, 3)]])
	var ru: float
	if xi <= p:
		ru = gf * hs * Checks.REAR_C0 * xi
		st.append([STEP, r"Eq 5.196: $R_{u1\%%} = \gamma_f H_s c_0 \xi = %s \times %s \times 1.45 \times %s = %s$ m" % [_n(gf), _n(hs), _n(xi, 3), _n(ru)]])
	else:
		ru = gf * hs * (Checks.REAR_C1 - Checks.REAR_C2 / xi)
		st.append([STEP, r"Eq 5.197: $R_{u1\%%} = \gamma_f H_s \left(c_1 - \frac{c_2}{\xi}\right)$ with $c_2 = \frac{c_1^2}{4 c_0} = %s$" % _n(Checks.REAR_C2, 3)])
		st.append([STEP, r"  $= %s \times %s \times \left(5.1 - \frac{%s}{%s}\right) = %s$ m" % [_n(gf), _n(hs), _n(Checks.REAR_C2, 3), _n(xi, 3), _n(ru)]])
	var u := 0.0
	if ru > rc:
		u = 1.7 * sqrt(G * gf) * sqrt((ru - rc) / gf) / (1.0 + 0.1 * s.crest_width / hs)
		st.append([STEP, r"Eq 5.195: $u_{1\%%} = \frac{1.7 \sqrt{g \gamma_f} \sqrt{(R_{u1\%%} - R_c) / \gamma_f}}{1 + 0.1\,B / H_s} = \frac{1.7 \times %s \times %s}{%s} = %s$ m/s" % [
			_n(sqrt(G * gf), 3), _n(sqrt((ru - rc) / gf), 3), _n(1.0 + 0.1 * s.crest_width / hs, 3), _n(u)]])
	else:
		st.append([NOTE, r"$R_{u1\%} < R_c$: no water runs over the crest"])
	st.append([ANSWER, r"$u_{1\%%} = %s$ m/s" % _n(u)])
	var g := s.rear_g()
	var dlt := Gradings.delta(g)
	var need := 0.84 * u * u / (2.0 * G * dlt * Checks.IZBASH_EMBEDDED)
	st.append([STEP, r"Eq 5.121 (Izbash, stones in a layer): $D_{n50} = \frac{0.84\, u^2}{2 g \Delta \times 1.4} = \frac{0.84 \times %s^2}{2 \times %s \times %s \times 1.4} = %s$ m" % [
		_n(u), _n(G), _n(dlt, 3), _n(need, 3)]])
	st.append([GIVEN, "%s: $D_{n50} = %s$ m" % [g.name, _n(s.rear_dn(), 3)]])
	return {steps = st, answer = u}


# ---------------------------------------------------------------- roundhead

static func _head(site: Dictionary, s: Section) -> Dictionary:
	var storm := Site.worst(site)
	var g := s.head_g()
	var c := Roundhead.slope(s)
	var r := Roundhead.radius(site, s)
	var pre := []
	pre.append([GIVEN, "%s head: radius %s m at water level, slope 1:%s" % [Roundhead.NAMES[s.head_shape], _n(r, 1), _n(c)]])
	if Gradings.is_unit(g):
		var b := _units(s, storm, g, Gradings.dn50(g) / Checks.UNIT_HEAD, true)
		var need_r := Roundhead.need_radius(site, s)
		b.steps.append([STEP, r"Least radius $R = %s\,H_s = %s \times %s = %s$ m (section 5.2.2.13)" % [
			_n(need_r / float(storm.hs), 1), _n(need_r / float(storm.hs), 1), _n(storm.hs), _n(need_r, 1)]])
		b.steps = pre + b.steps
		b.answer = Checks.head_damage(s, storm)
		return b
	var st := pre
	var kd := pow(Stability.head_share(c), 3.0) * 4.0
	st.append([STEP, "Table 5.52a, Hudson $K_D$ at 1:%s: head %s, trunk 4.0" % [_n(c), _n(kd, 2)]])
	var share := Stability.head_share(c)
	var dn := Gradings.dn50(g)
	st.append([STEP, r"$N_s \propto K_D^{1/3}$: the head's $D_{n50}$ counts as $%s \times \left(\frac{%s}{4}\right)^{1/3} = %s \times %s = %s$ m" % [
		_n(dn, 3), _n(kd, 2), _n(dn, 3), _n(share, 3), _n(dn * share, 3)]])
	st.append([GIVEN, "%s: $M_{50} = %s$ kg" % [g.name, _n(Gradings.m50(g), 0)]])
	var sd := _rock_damage(st, s, storm, dn * share, c)
	return {steps = st, answer = sd, plot = stability_plot(s, storm, dn * share, c, Stability.damage_levels(c).failure)}


# ---------------------------------------------------------------- crest, layers, toe

static func _crest(site: Dictionary, s: Section) -> Dictionary:
	var st := []
	var dn := s.armour_dn()
	st.append([STEP, r"Three armour %s: $3 D_{n50} = 3 \times %s = %s$ m" % ["units" if s.concrete() else "stones", _n(dn, 3), _n(3.0 * dn)]])
	st.append([GIVEN, "Road on the crest (brief): %s m" % _n(float(site.get("crest_road", 0.0)), 1)])
	var need := maxf(3.0 * dn, float(site.get("crest_road", 0.0)))
	st.append([ANSWER, r"$B \ge %s$ m; designed %s m" % [_n(need), _n(s.crest_width, 1)]])
	return {steps = st, answer = need}


static func _filter(s: Section) -> Dictionary:
	var st := []
	var a := Gradings.m50(s.armour_g())
	var name := String(s.armour_g().name)
	if s.concrete():
		st.append([GIVEN, "%s: %s t a unit" % [name, _n(a / 1000.0, 1)]])
		st.append([STEP, r"Underlayer: $NLL \ge 0.05\,M = %s$ kg, $NUL \le 0.15\,M = %s$ kg (10 %% game tolerance each)" % [_n(0.05 * a, 0), _n(0.15 * a, 0)]])
		if s.under != "":
			var u := Gradings.find(s.under)
			st.append([GIVEN, "%s: %s to %s kg" % [u.name, Checks._num(float(u.nll)), Checks._num(float(u.nul))]])
			st.append([ANSWER, r"$\frac{M_{50}}{M} = \frac{1}{%s}$" % _n(a / Gradings.m50(u), 0)])
		return {steps = st, answer = 0.0}
	st.append([GIVEN, "Armour %s: $M_{50} = %s$ kg" % [name, _n(a, 0)]])
	var r := 0.0
	if s.under != "":
		var u := Gradings.find(s.under)
		r = Gradings.m50(u) / a
		st.append([STEP, r"Underlayer %s: $M_{50} = %s$ kg; $\frac{%s}{%s} = \frac{1}{%s}$" % [u.name, _n(Gradings.m50(u), 0), _n(Gradings.m50(u), 0), _n(a, 0), _n(1.0 / r, 1)]])
		var core := Gradings.find(s.core)
		if core.get("permeable", true):
			st.append([STEP, r"Core %s: $M_{50} = %s$ kg, $\frac{1}{%s}$ of the underlayer's" % [core.name, _n(float(core.m50), 0), _n(Gradings.m50(u) / float(core.m50), 1)]])
	else:
		var core := Gradings.find(s.core)
		if core.get("permeable", true):
			r = float(core.m50) / a
			st.append([STEP, r"Straight on the core %s: $M_{50} = %s$ kg, $\frac{1}{%s}$" % [core.name, _n(float(core.m50), 0), _n(1.0 / r, 1)]])
	st.append([GIVEN, r"Eq 5.192: between $\frac{1}{15}$ and $\frac{1}{10}$ of the armour's $M_{50}$ (game: $\frac{1}{25}$ to $\frac{1}{5}$ warns)"])
	if r > 0.0:
		st.append([ANSWER, r"$\frac{M_{50,under}}{M_{50,armour}} = \frac{1}{%s}$" % _n(1.0 / r, 1)])
	return {steps = st, answer = r}


static func _toe(site: Dictionary, s: Section) -> Dictionary:
	var st := []
	if s.toe == "" or s.toe_top <= s.seabed:
		st.append([NOTE, "No toe berm: nothing to work out"])
		return {steps = st, answer = 0.0}
	var storm := Site.worst(site)
	var h := Site.depth(site)
	var ht := float(site.water_level) - s.toe_top
	st.append([STEP, "Water over the toe $h_t = %s - (%s) = %s$ m; depth $h = %s$ m" % [_lvl(float(site.water_level)), _lvl(s.toe_top), _n(ht), _n(h)]])
	var nst := Stability.ns_toe(ht / h)
	if nst > 0.0:
		st.append([STEP, r"$\frac{h_t}{h} = %s \to$ Table 5.46: $\frac{H_s}{\Delta D_{n50}} = %s$" % [_n(ht / h, 3), _n(nst)]])
	else:
		st.append([STEP, r"$\frac{h_t}{h} = %s$: below Table 5.46 (under 0.5), armour-sized stone" % _n(ht / h, 3)])
	var need := s.armour_dn() if nst == 0.0 else float(storm.hs) / (Stability.delta() * nst)
	if nst > 0.0:
		st.append([STEP, r"$D_{n50} = \frac{H_s}{\Delta N_s} = \frac{%s}{%s \times %s} = %s$ m ($M_{50}$ %s t)" % [_n(storm.hs), _n(Stability.delta(), 3), _n(nst), _n(need, 3), _n(Stability.m50(need) / 1000.0, 1)]])
	st.append([ANSWER, r"$D_{n50} \ge %s$ m; %s has %s m" % [_n(need, 3), Gradings.find(s.toe).name, _n(s.toe_dn(), 3)]])
	st.append([STEP, r"Two stones tall: $%s - (%s) = %s \ge 2 \times %s = %s$ m" % [_lvl(s.toe_top), _lvl(s.seabed), _n(s.toe_top - s.seabed), _n(s.toe_dn(), 3), _n(2.0 * s.toe_dn())]])
	return {steps = st, answer = need}


static func _scour(site: Dictionary, s: Section) -> Dictionary:
	var st := []
	var storm := Site.worst(site)
	var o := Scour.hole(site, s, storm)
	st.append([GIVEN, "Sandy bed; %s storm: $H_s = %s$ m, $T_m = %s$ s, %s hours; depth at the toe $h = %s$ m" % [
		storm.name, _n(storm.hs), _n(storm.tm, 1), _n(float(storm.get("hours", 6.0)), 0), _n(o.h)]])
	var tp := Waves.TP_PER_TM * float(storm.tm)
	var lo := Waves.G * tp * tp / TAU
	var m := Overtopping.foreshore(site)
	st.append([STEP, r"Goda's breaker index (Eq 4.102), bed 1:%d, $L_0 = \frac{g T_p^2}{2\pi} = %s$ m: $\frac{H_b}{h} = 0.17 \frac{L_0}{h} \left[1 - \exp\left(-1.5\pi \frac{h}{L_0} (1 + 15 m^{4/3})\right)\right] = %s$" % [
		roundi(1.0 / m), _n(lo, 1), _n(o.brk, 3)]])
	st.append([STEP, r"Highest unbroken wave: $H_{max} = \min(%s\,H_s, %s\,h) = %s$ m" % [_n(Scour.HMAX, 1), _n(o.brk, 3), _n(o.hmax)]])
	var steep := Stability.steepness(storm.hs, storm.tm)
	st.append([STEP, r"Eq 5.73: $C_r = 0.081\,P^{-0.14} \cot\alpha^{-0.78} s^{-0.44} = 0.081 \times %s^{-0.14} \times %s^{-0.78} \times %s^{-0.44} = %s$" % [
		_n(s.permeability(), 1), _n(s.cot), _n(steep, 4), _n(o.cr, 3)]])
	st.append([STEP, r"Waves at the bed: $k h = %s$, $\min\left(1, \frac{1}{\sinh kh}\right) = %s$" % [_n(o.kh), _n(o.reach, 3)]])
	st.append([STEP, r"Eq 5.191, times $C_r$: $y_{eq} = C_r\,H_{max} \times %s = %s$ m" % [_n(o.reach, 3), _n(o.eq)]])
	st.append([STEP, r"After the storm: $y = y_{eq} \left(1 - e^{-t/%s}\right) = %s$ m" % [_n(Scour.HOURS, 0), _n(o.depth)]])
	st.append([NOTE, "  game readings of the manual's rules of thumb, not a sand transport model"])
	var w := Scour.toe_width(s)
	st.append([STEP, r"Toe on the bed (falling apron, Section 6.1): $B = %s$ m lines $\frac{B}{3} = %s$ m" % [_n(w, 1), _n(w / Scour.WIDTH)]])
	st.append([ANSWER, r"$y = %s$ m; needs $B \ge 3 y = %s$ m" % [_n(o.depth), _n(Scour.WIDTH * o.depth, 1)]])
	return {steps = st, answer = o.depth}


# ---------------------------------------------------------------- plots
# A plot is plain data for the board to draw: {kind = "xy", x, y: {min, max, log, label (TeX)},
# lines: [{pts, color, dash, label}], points: [{p, state, label}]} or the crown wall's sketch
# {kind = "wall", ...levels, pressures and forces}. Colours are marker names: blue, red, faded.

## The stability number a rock slope holds at damage sd for surf similarity xi: Van der Meer
## (Eqs 5.136 / 5.137) or Van Gent on a shallow foreshore (Eqs 5.139 / 5.140), the same
## constants and wave counts as Stability. plunge picks the formula.
static func ns_at(storm: Dictionary, s: Section, cot: float, xi: float, sd: float, plunge: bool) -> float:
	var p := s.permeability()
	var n := Stability.waves(storm.hours, storm.tm)
	if storm.has("h2"):
		var hr := 1.0 / float(storm.h2)
		var d := pow(sd / sqrt(float(maxi(n, 1))), 0.2)
		if plunge:
			return Stability.C_PL_SHALLOW * pow(p, 0.18) * hr * pow(xi, -0.5) * d
		return Stability.C_S_SHALLOW * pow(p, -0.13) * hr * sqrt(cot) * pow(xi, p) * d
	var nn := float(n)
	if nn < 1000.0:
		nn = nn * nn / 1000.0   # under 1000 waves (as Stability.ns)
	var dmg := pow(sd / sqrt(nn), 0.2)
	if plunge:
		return Stability.C_PL * pow(p, 0.18) * dmg / sqrt(xi)
	return Stability.C_S * pow(p, -0.13) * dmg * sqrt(cot) * pow(xi, p)


## Van der Meer's chart for this storm: Ns against xi at the allowed damage and at failure, the
## plunging branch left of xi_cr and the surging one right of it (each dashed where it doesn't
## apply), and this design's point.
static func stability_plot(s: Section, storm: Dictionary, dn: float, cot: float, failure: float) -> Dictionary:
	var hs := float(storm.hs)
	var shallow := storm.has("h2")
	var t := Checks._tm10(storm) if shallow else float(storm.tm)
	var x := (1.0 / cot) / sqrt(TAU * hs / (G * t * t))
	var p := s.permeability()
	var xcr := Stability.xi_cr(cot, p, Stability.C_PL_SHALLOW if shallow else Stability.C_PL,
		Stability.C_S_SHALLOW if shallow else Stability.C_S)
	var always_plunge := cot >= 4.0 and not shallow   # Box 5.13 step 5
	var x0 := 0.6
	var x1 := maxf(maxf(x * 1.8, xcr * 1.5), 4.0)
	var ns := hs / (Stability.delta() * dn)
	var lines := []
	var top := ns
	for pair: Array in [[float(storm.sd_max), "blue", r"$S_d = %s$, allowed" % _n(storm.sd_max, 0)],
			[failure, "red", r"$S_d = %s$, failure" % _n(failure, 0)]]:
		for plunge: bool in [true, false]:
			var on := PackedVector2Array()    # where this branch applies
			var off := PackedVector2Array()
			for k in 61:
				var xi := lerpf(x0, x1, k / 60.0)
				var y := ns_at(storm, s, cot, xi, pair[0], plunge)
				top = maxf(top, minf(y, ns * 3.0))
				var applies := always_plunge or (xi < xcr) == plunge
				if not always_plunge or plunge:
					(on if applies else off).append(Vector2(xi, y))
			if on.size() > 1:
				lines.append({pts = on, color = pair[1], dash = false, label = pair[2] if plunge else ""})
			if off.size() > 1:
				lines.append({pts = off, color = pair[1], dash = true, label = ""})
	if not always_plunge:
		lines.append({pts = PackedVector2Array([Vector2(xcr, 0.0), Vector2(xcr, top * 1.1)]), color = "faded",
			dash = true, label = r"$\xi_{cr} = %s$: plunging to the left, surging to the right" % _n(xcr, 2)})
	var sd := Checks.rock_damage(storm, Stability.waves(storm.hours, storm.tm), dn, s, cot)
	var allowed := float(storm.sd_max)
	var state := Checks.GOOD if sd <= allowed else (Checks.WARN if sd < failure else Checks.BAD)
	return {kind = "xy", x = {min = x0, max = x1, log = false, label = r"\xi"},
		y = {min = 0.0, max = top * 1.1, log = false, label = r"\frac{H_s}{\Delta D_{n50}}"},
		lines = lines, points = [{p = Vector2(x, ns), state = state, label = "this design, $S_d = %s$" % _n(sd, 1)}]}


## Overtopping against freeboard, q on a log scale: the curve for this slope and storm (cut by
## the wall's Cr when there is one), the brief's limit and this design.
static func _overtopping_plot(s: Section, storm: Dictionary, rc: float, q: float, need: float, lim: Dictionary) -> Dictionary:
	var hs := float(storm.hs)
	var cr := Overtopping.wall_factor(s, hs)
	var r1 := maxf(maxf(rc * 1.5, need * 1.4), 2.0)
	var lo := minf(float(lim.q), maxf(q, 1e-12)) / 300.0
	var pts := PackedVector2Array()
	var hi := 0.0
	for k in 61:
		var r := r1 * k / 60.0
		var y := Overtopping.q(hs, float(storm.tm), r, s.cot, s.roughness()) * cr
		hi = maxf(hi, y)
		if y >= lo:
			pts.append(Vector2(r, y))
	var state := Checks.GOOD if q <= float(lim.q) else (Checks.WARN if q <= float(lim.q) * 10.0 else Checks.BAD)
	var swl := float(s.top()) - rc
	var clash := PackedVector2Array()
	for k in range(1, 61):
		var r := r1 * k / 60.0
		var y: float = Overtopping.clash(s, hs, float(storm.tm), swl, r).q   # above the chart: clipped when drawn
		if y >= lo:
			clash.append(Vector2(r, y))
	return {kind = "xy", x = {min = 0.0, max = r1, log = false, label = "R_c"},
		y = {min = lo, max = hi * 2.0, log = true, label = r"q\ (\text{m}^3\text{/s per m})"},
		lines = [{pts = pts, color = "blue", dash = false, label = "Eqs 5.32, 5.33 for this slope%s" % (", with the wall's $C_r$" if s.has_wall() else "")},
			{pts = PackedVector2Array([Vector2(0.0, lim.q), Vector2(r1, lim.q)]), color = "red", dash = false,
				label = "limit: %s l/s per m" % Checks._num(float(lim.q) * 1000.0)},
			{pts = PackedVector2Array([Vector2(need, lo), Vector2(need, hi * 2.0)]), color = "faded", dash = true,
				label = "freeboard needed, $R_c = %s$ m" % _n(need)},
			{pts = clash, color = "black", dash = true, label = "second opinion: CLASH network (Q6)"}],
		points = [{p = Vector2(rc, maxf(q, lo)), state = state, label = "this design, $R_c = %s$ m" % _n(rc)}]}


# ---------------------------------------------------------------- numbers

static func _n(x: float, d := 2) -> String:
	return ("%." + str(d) + "f") % x


static func _lvl(x: float) -> String:
	return "%+.1f" % x


## 2.3 × 10^-4 in TeX.
static func _sci(x: float) -> String:
	if x <= 0.0:
		return "0"
	var e := floori(log(x) / log(10.0))
	return "%.1f \\times 10^{%d}" % [x / pow(10.0, e), e]
