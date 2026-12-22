extends SceneTree
## Headless: godot --headless --path . -s tests/test_lifetime.gd
## Damage over many storms (Box 5.18), storms drawn from the brief's extremes, roundheads
## (Table 5.52a), shallow foreshores (Eqs 5.139 / 5.140), repairs and the score.

var fails := 0


func check(name: String, ok: bool, detail := "") -> void:
	if not ok:
		fails += 1
		print("FAIL ", name, " ", detail)


func _init() -> void:
	var site := Site.find("brando")
	var good := Examples.good()

	# Box 5.18: two equal storms do what one storm twice as long does.
	var st: Dictionary = site.storms[1]
	var n := Stability.waves(st.hours, st.tm)
	var f := func(k: int) -> float: return Checks.rock_damage(st, k, good.armour_dn(), good)
	var one := Lifetime.grow(0.0, n, f)
	var two := Lifetime.grow(one, n, f)
	check("one storm", absf(one - f.call(n)) < 1e-3 * one, "%.3f %.3f" % [one, f.call(n)])
	check("two storms = twice the waves", absf(two - f.call(2 * n)) < 0.01 * two, "%.3f %.3f" % [two, f.call(2 * n)])
	check("then the slope settles", absf(Lifetime.grow(f.call(Stability.N_MAX), n, f) - f.call(Stability.N_MAX)) < 1e-6)
	check("a small storm adds little", Lifetime.grow(two, 500, func(k: int) -> float:
		return Checks.rock_damage({hs = 2.0, tm = 6.0}, k, good.armour_dn(), good)) - two < 0.05)

	# Storms drawn: the brief's return periods come back.
	var life := Lifetime.new(site, good)
	check("100 years", absf(life.hs_for(100.0) - 5.0) < 1e-6)
	check("25 years", absf(life.hs_for(25.0) - 4.0) < 1e-6)
	var over5 := 0
	var counted := 0
	var runs := 300
	for i in runs:
		var l := Lifetime.new(site, good, "intermediate", i + 1)
		l.run()
		counted += l.storms.size()
		for s: Dictionary in l.storms:
			if s.hs >= 5.0:
				over5 += 1
	var per_life := float(over5) / runs
	print("storms per life %.0f; Hs 5 m or more: %.2f per 50 years (expected 0.50)" % [float(counted) / runs, per_life])
	check("design storm as often as the brief says", per_life > 0.38 and per_life < 0.62, "%.2f" % per_life)

	# The good design mostly lasts; light armour doesn't.
	var light := good.duplicate_section()
	light.armour = "HMA1000-3000"
	light.under = "LMA60-300"
	var fail_good := 0
	var fail_kept := 0
	var fail_light := 0
	var never_cost := 0.0
	for i in 100:
		var a := Lifetime.new(site, good, "never", i + 1)
		a.run()
		fail_good += int(a.failures > 0)
		never_cost += a.repairs if a.failures == 0 else 0.0
		var k := Lifetime.new(site, good, "intermediate", i + 1)
		k.run()
		fail_kept += int(k.failures > 0)
		var b := Lifetime.new(site, light, "intermediate", i + 1)
		b.run()
		fail_light += int(b.failures > 0)
	print("lives with a breach: good design %d of 100 never repaired, %d repaired; 1-3 t armour %d of 100" % [
		fail_good, fail_kept, fail_light])
	# Designed for the 1 in 100 years storm, which comes in 39 % of 50-year lives (Table 2.4):
	# rougher storms than that breach it now and then, repaired or not.
	check("Table 2.4", absf(Lifetime.chance(100.0, 50.0) - 0.39) < 0.005 and absf(Lifetime.chance(10.0, 20.0) - 0.88) < 0.005)
	check("good design, looked after, mostly holds", fail_kept < 30, str(fail_kept))
	check("left alone no better", fail_good >= fail_kept, "%d %d" % [fail_good, fail_kept])
	var t0 := Time.get_ticks_msec()
	var r := Lifetime.risk(site, good, "intermediate")
	print("risk over 60 lives: breach %.0f %%, repairs %s on average, %d ms" % [r.breach * 100.0, Checks.money(r.repairs), Time.get_ticks_msec() - t0])
	check("risk", r.breach > 0.05 and r.breach < 0.4, str(r.breach))
	check("light armour often breached", fail_light > 50, str(fail_light))
	check("never repaired costs nothing", never_cost == 0.0)

	# Damage grows with storm count (PLAN phase 4 test).
	var short_life := 0.0
	var long_life := 0.0
	for i in 60:
		var a := Lifetime.new(site, good, "never", i + 1)
		a.years = 10
		a.run()
		short_life += a.sd
		var b := Lifetime.new(site, good, "never", i + 1)
		b.years = 50
		b.run()
		long_life += b.sd
	check("more storms, more damage", long_life > short_life * 1.3, "%.1f %.1f" % [short_life / 60, long_life / 60])

	# Repairs at the start of damage cost more often, but less each time.
	var at_start := Lifetime.new(site, good, "start", 7)
	at_start.run()
	var at_mid := Lifetime.new(site, good, "intermediate", 7)
	at_mid.run()
	var reps := func(l: Lifetime) -> int: return l.storms.filter(func(s: Dictionary) -> bool: return s.repair).size()
	check("earlier repairs are more often", reps.call(at_start) >= reps.call(at_mid))

	# Score: with the trunk's stone at the head it breaches too often; the reference design's
	# heavier head makes it safe, cheap and lean; heavier armour all along is oversized.
	var plain_head := good.duplicate_section()
	plain_head.head = ""
	var rp := Lifetime.risk(site, plain_head, "intermediate")
	var sp := Lifetime.new(site, plain_head).score(Checks.cost(site, plain_head).plan.total, rp)
	print("trunk stone at the head: ", sp.why)
	check("trunk stone at the head: not safe", sp.cheap and not sp.safe)
	var sc := Lifetime.new(site, good, "intermediate", 3).score(Checks.cost(site, good).plan.total, r)
	print("reference design: ", sc.why)
	check("reference: three stars", sc.stars == 3)
	var heavier := good.duplicate_section()
	heavier.armour = "HMA10000-15000"
	heavier.under = "HMA1000-3000"
	var rh := Lifetime.risk(site, heavier, "intermediate")
	var sh := Lifetime.new(site, heavier).score(Checks.cost(site, heavier).plan.total, rh)
	print("10-15 t armour: ", sh.why)
	check("heavier armour safe, not lean", sh.safe and not sh.elegant, str(rh))

	# Table 5.52a.
	check("head 1:2", absf(Stability.head_share(2.0) - pow(0.7, 1.0 / 3.0)) < 1e-6)
	check("head 1:3", absf(Stability.head_share(3.0) - pow(2.3 / 4.0, 1.0 / 3.0)) < 1e-6)
	var head := Checks.head(site, plain_head)
	check("trunk stone fails the head check", head.state != Checks.GOOD, head.value)
	check("heavier head stone is better", Checks.head(site, good).sd < head.sd and Checks.head(site, good).state == Checks.GOOD)
	check("heavier head costs more", Checks.cost(site, good).plan.total > Checks.cost(site, plain_head).plan.total)

	# Eqs 5.139 / 5.140 with deep-water ratios (H2% 1.4 Hs, Tm-1,0 1.1 Tm): a little more damage
	# than 5.136 / 5.137 (by hand: base 8.4 / 1.4 / sqrt(1.1) = 5.72 against 6.2, (6.2/5.72)^5 = 1.49),
	# as the manual says: shallow foreshores usually need heavier stone (Fig 5.42).
	for c: Array in [[5.0, 10.0, 3.0], [4.0, 8.0, 2.0], [3.0, 7.0, 3.0]]:
		var deep := Stability.damage(c[0], c[1], 3000, 1.3, c[2], 0.4)
		var shallow := Stability.damage_shallow(c[0], 1.4 * c[0], 1.1 * c[1], 3000, 1.3, c[2], 0.4)
		check("shallow formula a little above deep %s" % str(c), shallow / deep > 1.0 and shallow / deep < 1.6,
			"%.2f %.2f" % [deep, shallow])
	# Lower H2%/Hs (waves broken on the foreshore) does less damage.
	check("broken waves do less", Stability.damage_shallow(3.0, 3.6, 8.0, 2000, 1.0, 3.0, 0.4)
		< Stability.damage_shallow(3.0, 4.2, 8.0, 2000, 1.0, 3.0, 0.4))

	scour()
	print("ALL PASS" if fails == 0 else "%d FAILED" % fails)
	quit(fails)


## Scour on sand: the hole follows the reflection and the wave, the toe lines a third of its
## width, too narrow a toe lets the armour's foot slip in over a life, a wide apron stops it;
## a rock bed never scours.
func scour() -> void:
	var site := Site.find("fundo")
	var s := Finder.design(site)
	s.seabed = float(site.seabed)
	var st := Site.worst(site)
	var o := Scour.hole(site, s, st)
	check("hole: Cr Hmax at the bed", absf(o.eq - o.cr * o.hmax * o.reach) < 1e-9 and o.depth < o.eq and o.depth > 0.0)
	var gentle := s.duplicate_section()
	gentle.cot = s.cot + 2.0
	check("a gentler slope reflects less and scours less", Scour.hole(site, gentle, st).depth < o.depth)
	var longer := st.duplicate()
	longer.hours = 100.0
	check("a long storm nears the equilibrium", absf(Scour.hole(site, s, longer).depth - o.eq) < 1e-6 * o.eq)
	check("toe lines a third of its width", absf(Scour.covered(s) - Scour.toe_width(s) / 3.0) < 1e-9)
	check("the finder lays the apron the check wants", Checks.scour(site, s).state == Checks.GOOD, Checks.scour(site, s).value)
	var narrow := s.duplicate_section()
	narrow.apron = 0.0
	check("no apron: undermined", Checks.scour(site, narrow).state != Checks.GOOD)
	check("the apron is toe stone", narrow.tonnes().toe < s.tonnes().toe)
	var slips_narrow := 0
	var slips_wide := 0
	for i in 40:
		var a := Lifetime.new(site, narrow, "intermediate", i + 1)
		a.run()
		slips_narrow += a.slips
		var w := s.duplicate_section()
		w.apron = Scour.APRON[1]
		var b := Lifetime.new(site, w, "intermediate", i + 1)
		b.run()
		slips_wide += b.slips
	print("scour at Porto Fundo: hole %.1f m in the design storm; foot slipped %d times in 40 lives without an apron, %d with the widest" % [
		o.depth, slips_narrow, slips_wide])
	check("without an apron the foot slips", slips_narrow > 0)
	check("a wide apron holds", slips_wide == 0)
	check("on rock nothing scours", not Checks.run(Site.find("alta"), Finder.design(Site.find("alta"))).any(
		func(r: Dictionary) -> bool: return r.id == "scour"))
