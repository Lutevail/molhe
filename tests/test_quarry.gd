extends SceneTree
## Headless: godot --headless --path . -s tests/test_quarry.gd
## Phase 2: Rosin-Rammler and Kuz-Ram behave as chapter 3 says, a blast's piles add up to
## 100 %, the supply plan shows shortfalls and surplus, and concrete units follow chapter 5.

var fails := 0


func _init() -> void:
	rosin_rammler()
	kuz_ram()
	yields()
	supply()
	units()
	stone_weights()
	print("ALL PASS" if fails == 0 else "%d FAILED" % fails)
	quit(fails)


func check(name: String, ok: bool, detail := "") -> void:
	if not ok:
		fails += 1
		print("FAIL ", name, " ", detail)


func near(name: String, got: float, want: float, tol: float) -> void:
	check(name, absf(got - want) <= absf(want) * tol, "got %.5f want %.5f" % [got, want])


## Real stone weights: a pile's M50 from the blast's curve; sorted to the standard it meets the
## grading's M50 range and yields less; limits only gives more, lighter stone; what reaches the
## breakwater mixes own and bought stone; the life is lived on them.
func stone_weights() -> void:
	var site := Site.find("brando")
	var sec := Examples.good()
	var b := Quarry.blast(site.quarry, Quarry.DEFAULT)
	var g := Gradings.find("HMA1000-3000")
	var m := Quarry.pile_m50(b.m50, b.n_rrm, float(g.nll), float(g.nul))
	check("pile M50 inside its limits", m > float(g.nll) and m < float(g.nul), str(m))
	near("half the pile lighter than its M50", Quarry.passing(m, b.m50, b.n_rrm) - Quarry.passing(float(g.nll), b.m50, b.n_rrm),
		Quarry.passing(float(g.nul), b.m50, b.n_rrm) - Quarry.passing(m, b.m50, b.n_rrm), 1e-6)
	check("a fine blast fills the pile from its light end", m < float(g.m50min), "%.0f < %.0f" % [m, float(g.m50min)])
	var std := Quarry.piles(sec, b, "standard")
	var loose := Quarry.piles(sec, b, "limits")
	for i in std.size():
		var gi := Gradings.find(std[i].id)
		if not gi.has("m50min") or std[i].hi <= std[i].lo:
			continue
		var ms := Quarry.pile_m50(b.m50, b.n_rrm, std[i].lo, std[i].hi)
		check(std[i].id + " sorted meets the standard", ms >= float(gi.m50min) * 0.999 and ms <= float(gi.m50max) * 1.001, str(ms))
		check(std[i].id + " sorted keeps inside the limits", std[i].lo >= loose[i].lo - 1e-6 and std[i].hi <= loose[i].hi + 1e-6)
	var qp := Quarry.DEFAULT.duplicate()
	qp.blasts = 10
	var a := Supply.plan(site, sec, qp)
	qp.sort = "limits"
	var l := Supply.plan(site, sec, qp)
	check("limits only makes more of a grading", l.made.get("HMA1000-3000", 0.0) > a.made.get("HMA1000-3000", 0.0))
	check("limits only: lighter rear stones", float(l.stones["HMA1000-3000"]) < float(a.stones["HMA1000-3000"]))
	check("standard: delivered meets the design", float(a.stones["HMA1000-3000"]) >= float(g.m50min) * 0.999)
	var none := Supply.plan(site, sec, Quarry.DEFAULT)
	near("bought stone at the middle of the range", none.stones["HMA1000-3000"], (float(g.m50min) + float(g.m50max)) / 2.0, 1e-9)
	near("a mix lies between", Supply.delivered(g, 1.0, 1.0, 1000.0), sqrt(1000.0 * (float(g.m50min) + float(g.m50max)) / 2.0), 1e-9)
	# Lighter stones on the slope: more damage in the same storm.
	var light := sec.duplicate_section()
	light.stones = {sec.armour: Gradings.m50(sec.armour_g()) * 0.8}
	check("lighter stones, smaller Dn50", light.armour_dn() < sec.armour_dn())
	var st := Site.worst(site)
	var n := Stability.waves(st.hours, st.tm)
	check("lighter stones move sooner", Checks.rock_damage(st, n, light.armour_dn(), light) > Checks.rock_damage(st, n, sec.armour_dn(), sec))
	check("a copy keeps its stones", light.duplicate_section().stones == light.stones)


func rosin_rammler() -> void:
	near("half passes at M50 (Eq 3.12)", Quarry.passing(500.0, 500.0, 0.4), 0.5, 1e-3)
	for y in [0.1, 0.5, 0.9]:
		near("Eq 3.13 inverts 3.12 at %.1f" % y, Quarry.passing(Quarry.mass_at(y, 300.0, 0.5), 300.0, 0.5), y, 1e-6)
	# split against adding the curve up in small steps.
	var piles := Quarry.piles(Examples.good())
	var sum := {}
	for i in 4000:
		var lo := exp(log(1.0) + log(1e5) * i / 4000.0)
		var hi := exp(log(1.0) + log(1e5) * (i + 1) / 4000.0)
		for p: Dictionary in piles:
			if sqrt(lo * hi) >= p.lo and sqrt(lo * hi) < p.hi:
				sum[p.id] = sum.get(p.id, 0.0) + Quarry.passing(hi, 500.0, 0.4) - Quarry.passing(lo, 500.0, 0.4)
				break
	var got := Quarry.split(500.0, 0.4, piles)
	for id: String in sum:
		near("split " + id, got[id], sum[id], 0.01)
	near("gamma(5)", Quarry.gamma(5.0), 24.0, 1e-9)
	near("gamma(0.5)", Quarry.gamma(0.5), sqrt(PI), 1e-9)
	# Spathis: at nRRD 0.8 Kuznetsov's size is 1.8 times the median.
	near("Spathis at n 0.8", Quarry.gamma(1.0 + 1.0 / 0.8) / pow(log(2.0), 1.0 / 0.8), 1.8, 0.02)


func kuz_ram() -> void:
	var rock := {factor = 11.0, density = 2650.0, explosive = 100.0}
	var b := Quarry.blast(rock, Quarry.DEFAULT)
	check("default blast works", b.ok, b.problem)
	check("default M50 plausible", b.m50 > 20.0 and b.m50 < 3000.0, str(b.m50))
	check("armourstone blast uniformity", b.n_rrd > 0.6 and b.n_rrd < 2.0, str(b.n_rrd))
	# Less explosive: Kuznetsov's mean size grows (Eq 3.71), the shorter charge column spreads
	# the curve (Eq 3.72), and more of the blast comes out as heavy armourstone.
	var less := Quarry.DEFAULT.duplicate()
	less.charge = 0.25
	var lb := Quarry.blast(rock, less)
	check("less explosive, bigger mean size", lb.mean > b.mean)
	check("less explosive, wider spread", lb.n_rrd < b.n_rrd)
	check("less explosive, more heavy stone", 1.0 - Quarry.passing(6000.0, lb.m50, lb.n_rrm)
		> 1.0 - Quarry.passing(6000.0, b.m50, b.n_rrm))
	var hard := rock.duplicate()
	hard.factor = 13.0
	check("harder rock, bigger blocks", Quarry.blast(hard, Quarry.DEFAULT).m50 > b.m50)
	var wide := Quarry.DEFAULT.duplicate()
	wide.spacing = 7.0
	check("wider spacing, more uniform (Eq 3.72)", Quarry.blast(rock, wide).n_rrd > b.n_rrd)
	var full := Quarry.DEFAULT.duplicate()
	full.charge = 0.8
	full.diameter = 76.0
	check("too much charge for the hole", not Quarry.blast(rock, full).ok)
	near("tonnes per blast", b.tonnes, 3.5 * 4.5 * 15.0 * 2.65 * Quarry.HOLES_PER_BLAST, 1e-6)


func yields() -> void:
	var sec := Examples.good()
	var piles := Quarry.piles(sec)
	check("piles heaviest first", piles.size() == 5 and piles[0].id == "HMA10000-15000"
		and piles[1].id == "HMA6000-10000" and piles[2].id == "HMA1000-3000" and piles[-1].id == "quarry_run", str(piles))
	for c in [[500.0, 0.35], [40.0, 0.25], [3000.0, 0.5], [5.0, 0.7]]:
		var f := Quarry.split(c[0], c[1], piles)
		var sum := 0.0
		for k: String in f:
			sum += f[k]
			check("no negative share", f[k] >= -1e-9, k)
		near("yields add up to 100 %% at M50 %.0f" % c[0], sum, 1.0, 1e-9)
	# Overlapping ranges: 300-500 kg goes to the underlayer, not the quarry run.
	var f := Quarry.split(400.0, 5.0, piles)
	check("overlap goes to the heavier pile", f["HMA300-1000"] > f["quarry_run"], str(f))


func supply() -> void:
	var site := Site.find("brando")
	var sec := Examples.good()
	var none := Supply.plan(site, sec, Quarry.DEFAULT)
	var head := 0.0   # the roundhead's armour beyond the trunk's
	var extra := Supply.head_tonnes(site, sec)
	for id: String in extra:
		head += extra[id] * float(Gradings.find(id).price)
	near("no blasts: buy all at market", none.total, sec.cost_per_m() * float(site.length) + head, 1e-6)
	check("no blasts: everything short", none.short.size() == none.demand.size())
	var qp := Quarry.DEFAULT.duplicate()
	qp.blasts = 10
	var p := Supply.plan(site, sec, qp)
	check("blasts make stone", p.made.get("quarry_run", 0.0) > 0.0 and p.made.get("HMA6000-10000", 0.0) > 0.0)
	var a := "HMA6000-10000"
	near("armour short = need - made", p.short.get(a, 0.0), p.demand[a] - p.made[a], 1e-6)
	var made := 0.0
	for k: String in p.made:
		made += p.made[k]
	near("all blasted rock accounted for", made + p.spare + p.fines, p.blasted, 1e-6)
	check("own quarry is cheaper here", p.total < none.total, "%s vs %s" % [Checks.money(p.total), Checks.money(none.total)])
	var lots := qp.duplicate()
	lots.blasts = 60
	var l := Supply.plan(site, sec, lots)
	check("too many blasts: core surplus sold", l.surplus.get("quarry_run", 0.0) > 0.0 and l.cost.sold > p.cost.sold)
	print("10 blasts: %s (bought %s, sold %s); all bought: %s" % [Checks.money(p.total),
		Checks.money(p.cost.bought), Checks.money(p.cost.sold), Checks.money(none.total)])


func units() -> void:
	# Eq 5.152 by hand and solved back for Nod.
	var som := Stability.steepness(5.0, 10.0)
	near("Eq 5.152", Units.cube_ns(1.0, 2000, som), (6.7 / pow(2000.0, 0.3) + 1.0) * pow(som, -0.1), 1e-9)
	near("Nod round trip", Units.cube_nod(Units.cube_ns(0.7, 2000, som), 2000, som), 0.7, 1e-6)
	check("no damage below the threshold", Units.cube_nod(0.5, 2000, som) == 0.0)
	var site := Site.find("brando")
	for id in ["CUBE20", "LOCK8"]:
		var sec := Examples.good()
		sec.cot = 1.5
		sec.armour = id
		sec.under = "HMA1000-3000"
		sec.toe = "HMA1000-3000"
		check(id + " concrete", sec.concrete())
		for r: Dictionary in Checks.run(site, sec):
			if r.id in ["armour", "filter"]:
				check(id + ": " + r.title, r.state == Checks.GOOD, "%s / %s" % [r.value, r.need])
		check(id + " roughness", sec.roughness() == float(Gradings.find(id).rough))
		check(id + " not quarried", Quarry.piles(sec).all(func(p: Dictionary) -> bool: return p.id != id))
		var plan := Supply.plan(site, sec, Quarry.DEFAULT)
		check(id + " cast, not bought", plan.cost.concrete > 0.0 and not plan.short.has(id))
	# The smallest interlocking unit sits just past the design value: no margin, a warning.
	var weak := Examples.good()
	weak.cot = 1.5
	weak.armour = "LOCK2"
	weak.under = "HMA300-1000"
	check("small units: no margin", Checks.armour(site, weak, site.storms[0]).state == Checks.WARN)
	check("units past Eq 5.160 fail", Units.lock_lost(4.2) > 1.0 and Units.lock_lost(2.0) == 0.0)
	check("2.6 m3 units fit 300-1000 kg", Checks.filter(weak).state == Checks.GOOD, Checks.filter(weak).detail)
