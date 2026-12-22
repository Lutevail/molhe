class_name Checks
## Every design check for a section on a site. Each result:
## {id, title, state (GOOD / WARN / BAD), value, need, source, detail, hero}
## value/need are plain words for the player; source and detail are for the Engineer view;
## hero is the one sentence the desk shows when this check is the worst problem.

enum {GOOD, WARN, BAD}

# Underlayer M50 between 1/15 and 1/10 of the armour's (Eq 5.192). Outside that, a game
# tolerance: up to 1/5 (coarser, still filters) or down to 1/25 (finer) is a warning.
const UNDER_LO := 1.0 / 15.0
const UNDER_HI := 1.0 / 10.0
const UNDER_WARN_LO := 1.0 / 25.0
const UNDER_WARN_HI := 1.0 / 5.0


## qp: the quarry plan (Quarry.DEFAULT keys); none, or 0 blasts, buys everything in.
## harbour: a solved Harbour for this layout, or null when it is not known yet.
static func run(site: Dictionary, s: Section, qp := {}, harbour: Harbour = null) -> Array:
	var out := []
	for storm: Dictionary in site.storms:
		out.append(armour(site, s, storm))
	out.append(overtopping(site, s))
	if s.has_wall():
		out.append(wall(site, s))
	if s.rear != "":
		out.append(rear(site, s))
	out.append(head(site, s))
	out.append(crest_width(site, s))
	out.append(filter(s))
	out.append(toe(site, s))
	if Scour.on_sand(site):
		out.append(scour(site, s))
	if site.has("harbour"):
		if harbour != null:
			out.append(quay(harbour))
		out.append(entrance(site, s))
	out.append(cost(site, s, qp))
	for r: Dictionary in out:
		r.hero = {
			armour = "The armour fails in the %s storm" % r.get("storm", ""),
			overtopping = "Too much water comes over the crest",
			wall = "The crown wall would be pushed off",
			rear = "The harbour-side armour washes off",
			head = "The roundhead breaks up",
			crest = "The crest is too narrow",
			filter = "The layers don't hold each other",
			toe = "The toe can't hold the armour's foot",
			scour = "The sea digs the sand from under the toe",
			quay = "The quay is too rough",
			entrance = "Ships can't get in",
			cost = "Over budget",
		}[r.id]
	return out


## Worst state of a list of results.
static func worst(results: Array) -> int:
	var w := GOOD
	for r: Dictionary in results:
		w = maxi(w, r.state)
	return w


## Damage the armour takes in one storm (Eqs 5.136 / 5.137), against the brief and Table 5.23.
## Also lost: armour stones or units pulled out per stone-wide strip, for the storm view.
static func armour(site: Dictionary, s: Section, storm: Dictionary) -> Dictionary:
	if s.concrete():
		return _armour_units(s, storm)
	var hs: float = storm.hs
	var tm: float = storm.tm
	var n := Stability.waves(storm.hours, tm)
	var p := s.permeability()
	var dn := s.armour_dn()
	var sd := rock_damage(storm, n, dn, s)
	var lv := Stability.damage_levels(s.cot)
	var allowed: float = storm.sd_max
	var state := GOOD if sd <= allowed else (WARN if sd < lv.failure else BAD)
	var plunge := Stability.plunging(hs, tm, s.cot, p)
	var need := dn * pow(sd / allowed, 0.2)   # damage goes with Dn50^-5
	if storm.has("h2"):
		var ns_eq := "5.139" if _shallow_plunging(storm, s) else "5.140"
		return {id = "armour", title = "Armour in the %s storm" % storm.name, state = state,
			value = _damage_words(sd, allowed, lv.failure),
			need = "damage %.1f, allowed %.0f, fails at %.0f" % [sd, allowed, lv.failure],
			source = "Eq %s (shallow foreshore), Table 5.23" % ns_eq,
			detail = "Hs %.1f m, H2%% %.1f m (from a wave model, %.2f Hs), Tm-1,0 %.1f s, N %d, P %.1f, Hs/(delta Dn50) %.2f. Dn50 %.2f m, needed %.2f m (%.1f t). Van Gent et al (2004): valid 1:2 to 1:4, N under 3000." % [
				hs, hs * float(storm.h2), float(storm.h2), _tm10(storm), n, p, hs / (Stability.delta() * dn),
				dn, need, Stability.m50(need) / 1000.0],
			sd = sd, lost = sd * (1.0 - Section.POROSITY), storm = storm.name}
	var hud := hs / (Stability.delta() * Stability.ns_hudson(s.cot, allowed,
		4.0 if p > 0.1 else 1.0))
	return {id = "armour", title = "Armour in the %s storm" % storm.name, state = state,
		value = _damage_words(sd, allowed, lv.failure), need = "damage %.1f, allowed %.0f, fails at %.0f" % [sd, allowed, lv.failure],
		source = "Eq %s, Table 5.23" % ("5.136" if plunge else "5.137"),
		detail = "Hs %.1f m, Tm %.0f s, N %d, xi_m %.2f (%s, xi_cr %.2f), P %.1f, Hs/(delta Dn50) %.2f. Dn50 %.2f m, needed %.2f m (%.1f t). Hudson KD %s: %.2f m (Eq 5.135)." % [
			hs, tm, n, Stability.xi(hs, tm, s.cot), "plunging" if plunge else "surging",
			Stability.xi_cr(s.cot, p), p, hs / (Stability.delta() * dn), dn, need,
			Stability.m50(need) / 1000.0, "4" if p > 0.1 else "1", hud],
		sd = sd, lost = sd * (1.0 - Section.POROSITY), storm = storm.name}


static func _damage_words(sd: float, allowed: float, failure: float) -> String:
	return "no real damage" if sd < 1.0 else ("some stones move" if sd <= allowed
		else ("more damage than allowed" if sd < failure else "armour fails"))


## Damage Sd of rock armour of size dn after n waves of a storm: Van der Meer deep water
## (Eqs 5.136 / 5.137), or Van Gent et al on a shallow foreshore (Eqs 5.139 / 5.140) when the
## storm gives H2%/Hs at the toe ("h2").
static func rock_damage(storm: Dictionary, n: int, dn: float, s: Section, cot := -1.0) -> float:
	if cot <= 0.0:
		cot = s.cot
	var hs: float = storm.hs
	if storm.has("h2"):
		return Stability.damage_shallow(hs, hs * float(storm.h2), _tm10(storm), n, dn, cot, s.permeability())
	return Stability.damage(hs, float(storm.tm), n, dn, cot, s.permeability())


## Tm-1,0: from a wave model in shallow water ("tm10"), else the deep-water ratio.
static func _tm10(storm: Dictionary) -> float:
	return float(storm.get("tm10", float(storm.tm) * Overtopping.TM10_PER_TM))


static func _shallow_plunging(storm: Dictionary, s: Section) -> bool:
	var t := _tm10(storm)
	var x := (1.0 / s.cot) / sqrt(TAU * float(storm.hs) / (Stability.G * t * t))
	return x < Stability.xi_cr(s.cot, s.permeability(), Stability.C_PL_SHALLOW, Stability.C_S_SHALLOW)


## The roundhead in the worst storm: Table 5.52a makes its stones count for less (Stability.head_share).
## Its own heavier armour, or the trunk's. Units: the manual's 1 to 1.3 times the size for the
## head, taken as 1.15 (game value).
static func head(site: Dictionary, s: Section) -> Dictionary:
	var st := Site.worst(site)
	var g := s.head_g()
	var out := {id = "head", title = "Roundhead armour", source = "Sections 5.2.2.13, 6.1.4.1, Table 5.52a"}
	var c := Roundhead.slope(s)
	var lv := Stability.damage_levels(c)
	var allowed: float = st.sd_max
	var r := Roundhead.radius(site, s)
	var shape := "%s head, radius %.0f m at water level, slope 1:%s%s" % [Roundhead.NAMES[s.head_shape],
		r, String.num(c, 2), " (the trunk's)" if c == s.cot else ""]
	if Gradings.is_unit(g):
		var d := head_damage(s, st)
		var ns := float(st.hs) / (Gradings.delta(g) * Gradings.dn50(g) / UNIT_HEAD)
		if g.kind == "cube":
			out.state = GOOD if d <= Units.CUBE_MID else (WARN if d < Units.CUBE_FAIL else BAD)
		else:
			out.state = GOOD if d == 0.0 else (WARN if d <= 1.0 else BAD)
		out.value = "%s: %s" % [g.name, "holds" if out.state == GOOD else ("damaged" if out.state == WARN else "fails")]
		out.need = "units about 1.5 times the trunk's weight"
		out.detail = "%s. Hs/(delta Dn) %.2f with the head's Dn taken as 1/%.2f of the units'." % [shape, ns, UNIT_HEAD]
		# Units can't lock on a tight curve: R = n Hs at least (section 5.2.2.13).
		var need_r := Roundhead.need_radius(site, s)
		if r < need_r - 1e-6:
			out.state = BAD
			out.value = "%s: too tight a curve for them" % g.name
			out.need = "a radius of at least %.0f m (%.1f Hs): make the head wide" % [need_r, need_r / float(st.hs)]
		out.detail += " Least radius %.0f m." % need_r
		out.sd = d
		return out
	var sd := head_damage(s, st)
	var dn := Gradings.dn50(g)
	var need := dn * pow(maxf(sd, 1e-6) / allowed, 0.2)
	out.state = GOOD if sd <= allowed else (WARN if sd < lv.failure else BAD)
	out.value = "%s: %s" % [g.name, _damage_words(sd, allowed, lv.failure)]
	out.need = "stones of %.1f t or more" % (Stability.m50(need) / 1000.0)
	out.detail = "%s. %s storm. KD head/trunk from Table 5.52a: the head's Dn50 %.2f m counts as %.2f m. Damage %.1f, allowed %.0f. Needed Dn50 %.2f m. Heads often lose stone faster once damage starts (Jensen 1984)." % [
		shape, st.name, dn, dn * Stability.head_share(c), sd, allowed, need]
	out.sd = sd
	return out


const UNIT_HEAD := 1.15


## Damage at the head in one storm (Sd for rock, Nod or units lost per strip for concrete).
static func head_damage(s: Section, storm: Dictionary, n := -1) -> float:
	var g := s.head_g()
	if n < 0:
		n = Stability.waves(storm.hours, storm.tm)
	if Gradings.is_unit(g):
		var ns := float(storm.hs) / (Gradings.delta(g) * Gradings.dn50(g) / UNIT_HEAD)
		if g.kind == "cube":
			return Units.cube_nod(ns, n, Stability.steepness(storm.hs, storm.tm))
		return Units.lock_lost(ns)
	var c := Roundhead.slope(s)   # the head on its own side slope
	return rock_damage(storm, n, s.dn_of(g) * Stability.head_share(c), s, c)


## Concrete units. Cubes: damage number Nod (Eq 5.152) against Table 5.33; the brief's
## "start of damage" storms allow Nod 0.5, the others Nod 1. Interlocking units: the stability
## number against the design value (Table 5.35), start of damage and failure (Eqs 5.159, 5.160).
static func _armour_units(s: Section, storm: Dictionary) -> Dictionary:
	var g := s.armour_g()
	var hs: float = storm.hs
	var tm: float = storm.tm
	var n := Stability.waves(storm.hours, tm)
	var dn := s.armour_dn()
	var dlt := Gradings.delta(g)
	var ns := hs / (dlt * dn)
	var som := Stability.steepness(hs, tm)
	var lv := Stability.damage_levels(s.cot)
	var out := {id = "armour", title = "Armour in the %s storm" % storm.name, storm = storm.name}
	if g.kind == "cube":
		var nod := Units.cube_nod(ns, n, som)
		var allowed := Units.CUBE_START if float(storm.sd_max) <= lv.start else Units.CUBE_MID
		out.state = GOOD if nod <= allowed else (WARN if nod < Units.CUBE_FAIL else BAD)
		out.value = "no real damage" if nod < 0.1 else ("a few cubes move" if nod <= allowed
			else ("more damage than allowed" if nod < Units.CUBE_FAIL else "armour fails"))
		out.need = "units moved %.2f per strip, allowed %.1f, fails at %.0f" % [nod, allowed, Units.CUBE_FAIL]
		out.source = "Eq 5.152, Table 5.33"
		out.detail = "Hs %.1f m, Tm %.0f s, N %d, s_om %.3f, delta %.2f, Dn %.2f m, Hs/(delta Dn) %.2f. Formula tested on 1:1.5 slopes." % [
			hs, tm, n, som, dlt, dn, ns]
		out.sd = nod
		out.lost = nod
	else:
		out.state = GOOD if ns <= Units.LOCK_DESIGN else (WARN if ns < Units.LOCK_FAIL else BAD)
		out.value = "holds with margin" if ns <= Units.LOCK_DESIGN else ("no margin left" if ns < Units.LOCK_START
			else ("units start to rock out" if ns < Units.LOCK_FAIL else "armour fails"))
		out.need = "Hs/(delta Dn) %.2f, design %.1f, damage from %.1f, fails at %.1f" % [
			ns, Units.LOCK_DESIGN, Units.LOCK_START, Units.LOCK_FAIL]
		out.source = "Eqs 5.159, 5.160, Table 5.35"
		out.detail = "One layer, interlocking. Hs %.1f m, delta %.2f, Dn %.2f m. Needed for the design value: %.1f t.%s" % [
			hs, dlt, dn, Gradings.density(g) * pow(hs / (dlt * Units.LOCK_DESIGN), 3.0) / 1000.0,
			" Gentler than 1:2 gains nothing for these units." if s.cot > 2.0 else ""]
		out.sd = ns
		out.lost = Units.lock_lost(ns)
	return out


## Mean overtopping in the worst storm (Eqs 5.32 / 5.33) against what sits behind (Table 5.4).
static func overtopping(site: Dictionary, s: Section) -> Dictionary:
	var st := Site.worst(site)
	var rc := s.top() - float(site.water_level)
	var lim: Dictionary = Overtopping.LIMITS[site.behind]
	var cr := Overtopping.wall_factor(s, st.hs)
	var q := Overtopping.section_q(s, st.hs, st.tm, float(site.water_level))
	var need := Overtopping.freeboard_for(st.hs, st.tm, lim.q, s.cot, s.roughness(), cr)
	var state := GOOD if q <= lim.q else (WARN if q <= lim.q * 10.0 else BAD)
	var detail := "%s storm at water level %+.1f m: freeboard Rc %.1f m, needed %.1f m (%s %+.1f m). Roughness %.2f, q %s m3/s per m." % [
		st.name, float(site.water_level), rc, need, "wall top" if s.has_wall() else "crest",
		float(site.water_level) + need, s.roughness(), sci(q)]
	if s.has_wall():
		detail += " The %.1f m of armour crest in front of the wall lets through %.0f %% (Cr, EurOtop Eq 6.8)." % [s.wall_berm(), cr * 100.0]
	return {id = "overtopping", title = "Water over the %s" % ("wall" if s.has_wall() else "crest"), state = state,
		value = "%.1f l/s per m" % (q * 1000.0) if q >= 1e-4 else "almost none",
		need = "%s: under %s l/s per m" % [lim.label, _num(lim.q * 1000.0)],
		source = "Eqs 5.32, 5.33, Tables 5.4, 5.8",
		detail = detail,
		q = q}


## The crown wall in the design storm: Pedersen's loads (Eqs 5.203-5.208), and it must not
## slide (Eq 5.199) or tip over (Eq 5.200). It needs armour crest in front of it, three stones
## wide like any crest (section 6.1.3.3).
static func wall(site: Dictionary, s: Section) -> Dictionary:
	var st := Site.worst(site)
	var l := CrownWall.loads(s, st.hs, st.tm, float(site.water_level))
	var least := minf(l.slide, l.tip)
	var berm_need := 3.0 * s.armour_dn()
	var state := GOOD if least >= 1.0 else (WARN if least >= 0.85 else BAD)
	var words := "the waves don't reach it" if l.fh <= 0.0 else ("holds" if least >= 1.0
		else ("slides" if l.slide <= l.tip else "tips over"))
	if s.wall_berm() < berm_need - 1e-6:
		state = BAD
		words = "no room for the armour in front"
	var shown := func(x: float) -> String: return "-" if is_inf(x) else "%.2f" % x
	var detail := "%s storm: run-up Ru0.1%% %.1f m over the armour crest's %.1f m; impact %.0f kPa over %.2f m (y %.2f m). FH %.0f kN, uplift %.0f kN, weight %.0f kN per m. Sliding f(FG-FU)/FH %s, overturning (MG-MU)/MH %s; armour crest in front %.1f m (needs %.1f m)." % [
		st.name, l.ru, l.rca, l.pi / 1000.0, l.yeff, l.y, l.fh / 1000.0, l.fu / 1000.0, l.fg / 1000.0,
		shown.call(l.slide), shown.call(l.tip), s.wall_berm(), berm_need]
	var odd := CrownWall.outside(s, l, st.hs)
	if odd != "" and l.fh > 0.0:
		detail += " Outside Pedersen's tests (Table 5.50): %s; the manual advises model tests." % odd
	return {id = "wall", title = "Crown wall", state = state,
		value = "%.1f m high, %.1f m wide: %s" % [s.top() - s.wall_base(), minf(s.wall_width, s.crest_width), words],
		need = "safe against sliding and tipping, %.1f m of armour in front" % berm_need,
		source = "Eqs 5.199, 5.200, 5.203-5.208",
		detail = detail, slide = l.slide, tip = l.tip}


## Lighter armour on the harbour side, below the front armour that wraps the crest. Waves
## don't reach it; water running over the crest does. Fictitious run-up Ru1% (Eqs 5.196,
## 5.197) and the flow speed at the rear of the crest u1% (Eq 5.195, Van Gent 2003) in the
## worst storm; the stone that flow can't move, by Izbash for stones set in a layer (Eq 5.121).
## The manual's own rear-side formula (Eq 5.194) is fitted to model tests and isn't used here.
## The rear stones must also be heavier than the underlayer they cover.
static func rear(site: Dictionary, s: Section) -> Dictionary:
	var st := Site.worst(site)
	var hs: float = st.hs
	var t := float(st.tm) * Overtopping.TM10_PER_TM
	var rc := s.top() - float(site.water_level)   # water comes over the wall when there is one
	var gf := 0.45 if s.concrete() else 0.55   # roughness of the front slope and crest, Eq 5.195
	var xi := (1.0 / s.cot) / sqrt(TAU * hs / (Stability.G * t * t))
	var p := 0.5 * REAR_C1 / REAR_C0
	var ru := gf * hs * (REAR_C0 * xi if xi <= p else REAR_C1 - REAR_C2 / xi)
	var u := 0.0
	if ru > rc:
		u = 1.7 * sqrt(Stability.G * gf) * sqrt((ru - rc) / gf) / (1.0 + 0.1 * s.crest_width / hs)
	var g := s.rear_g()
	var dlt := Gradings.delta(g)
	var need := 0.84 * u * u / (2.0 * Stability.G * dlt * IZBASH_EMBEDDED)   # Dn50 = 0.84 D50
	var dn := s.rear_dn()
	var heavier := s.under == "" or Gradings.m50(g) > Gradings.m50(Gradings.find(s.under))
	var state := GOOD if dn >= need - 1e-6 else (WARN if dn >= need * 0.85 else BAD)
	if not heavier:
		state = BAD
	var words := "no water reaches it" if u == 0.0 else ("holds in the overtopping flow"
		if state == GOOD else "the overtopping flow moves it")
	if not heavier:
		words = "no heavier than the underlayer"
	return {id = "rear", title = "Harbour-side armour", state = state,
		value = "%s: %s" % [g.name, words],
		need = "stones of %s or more, heavier than the underlayer" % _mass(Gradings.density(g) * pow(need, 3.0)),
		source = "Eqs 5.195-5.197, 5.121",
		detail = "%s storm: Ru1%% %.1f m over freeboard Rc %.1f m (xi %.2f), flow at the rear of the crest u1%% %.1f m/s. Izbash, stones in a layer: Dn50 %.2f m needed, %.2f m used." % [
			st.name, ru, rc, xi, u, need, dn],
		u = u}


const REAR_C0 := 1.45   # run-up coefficients, Eqs 5.196 / 5.197
const REAR_C1 := 5.1
const REAR_C2 := 0.25 * REAR_C1 * REAR_C1 / REAR_C0
const IZBASH_EMBEDDED := 1.4   # Eq 5.121


static func _mass(kg: float) -> String:
	return "%.1f t" % (kg / 1000.0) if kg >= 1000.0 else "%.0f kg" % kg


static func crest_width(site: Dictionary, s: Section) -> Dictionary:
	var stones := 3.0 * s.armour_dn()
	var road: float = site.get("crest_road", 0.0)
	var need := maxf(stones, road)
	return {id = "crest", title = "Crest width", state = GOOD if s.crest_width >= need - 1e-6 else BAD,
		value = "%.1f m" % s.crest_width,
		need = "at least %.1f m (%s)" % [need, "the road" if road >= stones
			else ("three units" if s.concrete() else "three stones")],
		source = "Section 6.1.3.3",
		detail = "Three armour stones: %.1f m. Road on the crest: %.1f m." % [stones, road]}


## Each layer must hold the one under it: underlayer M50 1/15 to 1/10 of the armour's (Eq 5.192).
static func filter(s: Section) -> Dictionary:
	if s.concrete():
		return _filter_units(s)
	var a := Gradings.m50(Gradings.find(s.armour))
	var core_g := Gradings.find(s.core)
	var r: float
	var what: String
	if s.under != "":
		r = Gradings.m50(Gradings.find(s.under)) / a
		what = "underlayer"
	elif core_g.get("permeable", true):
		r = float(core_g.m50) / a
		what = "core"
	else:
		return {id = "filter", title = "Layers hold each other", state = BAD,
			value = "armour straight on sand", need = "an underlayer between them",
			source = "Section 5.2.2.10", detail = "Sand washes out through the armour."}
	var state := GOOD if r >= UNDER_LO - 1e-6 and r <= UNDER_HI + 1e-6 else \
		(WARN if r >= UNDER_WARN_LO and r <= UNDER_WARN_HI else BAD)
	var words := "a good fit" if state == GOOD else ("too fine: it can wash out" if r < UNDER_LO
		else "coarse: a rough bed for the armour")
	var detail := "M50 of the %s is 1/%.0f of the armour's." % [what, 1.0 / r]
	# The underlayer must hold the core too: the same game tolerance.
	if s.under != "" and core_g.get("permeable", true):
		var rc := float(core_g.m50) / Gradings.m50(Gradings.find(s.under))
		detail += " Core is 1/%.0f of the underlayer." % (1.0 / rc)
		if rc < UNDER_WARN_LO:
			state = maxi(state, WARN)
			words = "core too fine for the underlayer"
	return {id = "filter", title = "Layers hold each other", state = state,
		value = "%s: %s" % [what, words], need = "1/15 to 1/10 of the armour's weight",
		source = "Eq 5.192", detail = detail}


## Under concrete units (section 5.2.2.3): underlayer M50 about 1/10 of the unit mass, its NUL
## at most 15 % and its NLL at least 5 % of it.
static func _filter_units(s: Section) -> Dictionary:
	var out := {id = "filter", title = "Layers hold each other", source = "Section 5.2.2.3",
		need = "underlayer about 1/10 of a unit, all of it 5 to 15 %"}
	if s.under == "":
		out.state = BAD
		out.value = "units straight on the core"
		out.detail = "Concrete units always need an underlayer of a set size."
		return out
	var u := Gradings.find(s.under)
	var m := Gradings.m50(s.armour_g())
	# Standard gradings meet both limits at only a few unit masses (real jobs order
	# non-standard ones): a game tolerance of 10 % on each limit.
	var ok_hi := float(u.nul) <= 0.15 * m * 1.1
	var ok_lo := float(u.nll) >= 0.05 * m / 1.1
	var r := Gradings.m50(u) / m
	out.state = GOOD if ok_hi and ok_lo else (WARN if r >= 1.0 / 20.0 and r <= 1.0 / 5.0 else BAD)
	out.value = "underlayer: %s" % ("a good fit" if out.state == GOOD else
		("too coarse: a rough bed for the units" if not ok_hi else "too fine: it can wash out"))
	out.detail = "Underlayer %s to %s kg under %.0f t units: limits %.0f to %.0f kg. M50 1/%.0f of a unit." % [
		_num(float(u.nll)), _num(float(u.nul)), m / 1000.0, 0.05 * m, 0.15 * m, 1.0 / r]
	return out


## Toe berm (Table 5.46) against the worst storm.
static func toe(site: Dictionary, s: Section) -> Dictionary:
	var st := Site.worst(site)
	var h := Site.depth(site)
	if s.toe == "" or s.toe_top <= s.seabed:
		return {id = "toe", title = "Toe", state = BAD, value = "none",
			need = "a toe berm at the foot of the armour", source = "Section 5.2.2.9",
			detail = "Without a toe the armour slides off its foot."}
	var ht := float(site.water_level) - s.toe_top
	var nst := Stability.ns_toe(ht / h)
	var need := s.armour_dn() if nst == 0.0 else float(st.hs) / (Stability.delta() * nst)
	var dn := s.toe_dn()
	var tall := s.toe_top - s.seabed >= 2.0 * dn - 1e-6
	var state := GOOD if dn >= need - 1e-6 and tall else (WARN if dn >= need * 0.85 and tall else BAD)
	return {id = "toe", title = "Toe", state = state,
		value = "%s, top %+.1f m" % [Gradings.find(s.toe).name, s.toe_top],
		need = "stones of %.1f t or more%s" % [Stability.m50(need) / 1000.0,
			"" if tall else ", two stones tall"],
		source = "Table 5.46",
		detail = "Water over the toe ht %.1f m, depth h %.1f m, ht/h %.2f -> Hs/(delta Dn50) %s. Dn50 %.2f m, needed %.2f m." % [
			ht, h, ht / h, "below the table: armour size" if nst == 0.0 else "%.1f" % nst, dn, need]}


## Scour of a sandy bed at the toe in the worst storm (Scour): the hole against the depth the
## toe, laid on the bed as a falling apron, can line.
static func scour(site: Dictionary, s: Section) -> Dictionary:
	var hole := Scour.hole(site, s, Site.worst(site))
	var cover := Scour.covered(s)
	var d: float = hole.depth
	var state := GOOD if cover >= d - 1e-6 else (WARN if cover >= 0.8 * d else BAD)
	return {id = "scour", title = "Scour at the toe", state = state, depth = d, cover = cover,
		value = "hole %.1f m deep, the toe lines %.1f m" % [d, cover],
		need = "a toe %.0f m wide on the bed, 3 times the hole" % ceilf(Scour.WIDTH * d),
		source = "Eqs 5.73, 5.191, Section 6.1",
		detail = "Hmax %.1f m (%.1f Hs, at most %.2f h), the slope reflects Cr %.2f, waves reach the bed %.2f (kh %.2f): equilibrium hole %.1f m, %.1f m after %s hours. Toe %.1f m wide on the bed." % [
			hole.hmax, Scour.HMAX, hole.brk, hole.cr, hole.reach, hole.kh, hole.eq, d,
			_num(float(Site.worst(site).get("hours", 6.0))), Scour.toe_width(s)]}


## Waves at the quay, from the wave field and the site's everyday sea.
static func quay(h: Harbour) -> Dictionary:
	var days := h.rough_days()
	var most: float = h.site.harbour.rough_days
	return {id = "quay", title = "Calm at the quay", state = GOOD if days <= most else (WARN if days <= most * 1.5 else BAD),
		value = "rough %s a year" % ("less than a day" if days < 1.0 else ("1 day" if days < 1.5 else "%.0f days" % days)),
		need = "waves over %s m on %.0f days at most" % [String.num(float(h.site.harbour.quay_limit), 1), most],
		source = "Sections 4.2.4.7, 5.1.1.5",
		detail = "Kd at the quay %.2f: too rough from Hs %.1f m outside. Linear waves in even depth, %d directions about Tp %.1f s; the slopes reflect %.2f (Eq 5.73)." % [
			h.quay_kd, h.hs_limit(), Harbour.PARTS.size(), float(h.site.harbour.wave_period), h.wall]}


## Room for ships between the head and the back shore (the width is the brief's, a game value).
static func entrance(site: Dictionary, s: Section) -> Dictionary:
	var gap := Harbour.gap(site, s)
	var want: float = site.harbour.entrance
	return {id = "entrance", title = "Way in for ships", state = GOOD if gap >= want else BAD,
		value = "%.0f m" % gap, need = "at least %.0f m" % want, source = "",
		detail = "Breakwater %.0f m long, head %.0f m towards the back shore." % [float(site.length),
			Plan.head(site).y]}


## The whole job with the quarry plan: own blasts, stone bought in, concrete cast, leftovers sold.
static func cost(site: Dictionary, s: Section, qp := {}) -> Dictionary:
	var plan := Supply.plan(site, s, qp)
	var total: float = plan.total
	var budget: float = site.get("budget", 0.0)
	var state := GOOD if budget <= 0.0 or total <= budget else (WARN if total <= budget * 1.1 else BAD)
	var c: Dictionary = plan.cost
	return {id = "cost", title = "Cost", state = state,
		value = "%s for %d m" % [money(total), int(site.length)],
		need = "budget %s" % money(budget) if budget > 0.0 else "no budget set",
		source = "", detail = "%s per m. Blasting %s, handling %s, placing own stone %s, bought in %s, concrete %s, sold %s." % [
			money(total / float(site.length)), money(c.blasting), money(c.handling), money(c.placing),
			money(c.bought), money(c.concrete), money(c.sold)],
		plan = plan}


static func money(euro: float) -> String:
	if euro >= 1e6:
		return "%.1f M euro" % (euro / 1e6)
	return "%.0f k euro" % (euro / 1e3)


## 2.3e-4 style (GDScript's % has no %e).
static func sci(x: float) -> String:
	if x <= 0.0:
		return "0"
	var e := floori(log(x) / log(10.0))
	return "%.1fe%d" % [x / pow(10.0, e), e]


static func _num(x: float) -> String:
	return ("%.3f" % x).rstrip("0").rstrip(".") if x < 1.0 else "%.0f" % x
