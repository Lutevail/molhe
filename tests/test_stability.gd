extends SceneTree
## Headless: godot --headless --path . -s tests/test_stability.gd
## The formulas against the Rock Manual's worked example (Boxes 5.13, 5.14) and the shape of
## the other checks.

var fails := 0


func _init() -> void:
	box_5_13()
	damage_round_trip()
	tables()
	overtopping()
	section()
	rear_side()
	site()
	crown_wall()
	print("ALL PASS" if fails == 0 else "%d FAILED" % fails)
	quit(fails)


func check(name: String, ok: bool, detail := "") -> void:
	if not ok:
		fails += 1
		print("FAIL ", name, " ", detail)


func near(name: String, got: float, want: float, tol: float) -> void:
	check(name, absf(got - want) <= absf(want) * tol, "got %.4f want %.4f" % [got, want])


## Box 5.13: slope 1:3, P 0.4, delta 1.6 (the box's rounding). The box rounds N to 2100.
func box_5_13() -> void:
	var cot := 3.0
	var p := 0.4
	near("xi_cr", Stability.xi_cr(cot, p), 3.0, 0.01)
	near("xi_m 1:100", Stability.xi(5.0, 10.0, cot), 1.85, 0.01)
	near("xi_m 1:25", Stability.xi(4.0, 8.0, cot), 1.65, 0.01)
	check("plunging", Stability.plunging(5.0, 10.0, cot, p) and Stability.plunging(4.0, 8.0, cot, p))
	var n100 := Stability.waves(6, 10.0)
	var n25 := Stability.waves(4, 8.0)
	check("N", n100 == 2160 and n25 == 1800, "%d %d" % [n100, n25])
	near("Ns 1:100", Stability.ns(5.0, 10.0, n100, 5.0, cot, p), 2.48, 0.01)
	near("Ns 1:25", Stability.ns(4.0, 8.0, n25, 2.0, cot, p), 2.23, 0.01)
	var d100 := Stability.dn50_needed(5.0, 10.0, n100, 5.0, cot, p, 1.6)
	var d25 := Stability.dn50_needed(4.0, 8.0, n25, 2.0, cot, p, 1.6)
	near("Dn50 1:100", d100, 1.26, 0.015)
	near("Dn50 1:25", d25, 1.12, 0.015)
	near("M50 1:100", Stability.m50(d100), 5500.0, 0.05)
	near("M50 1:25", Stability.m50(d25), 4000.0, 0.05)
	# Box 5.14: the 5 % value cpl = 5.5 for the 1:100 storm.
	var d5 := Stability.dn50_needed(5.0, 10.0, n100, 5.0, cot, p, 1.6, Stability.C_PL_5, Stability.C_S_5)
	near("Dn50 5%", d5, 1.42, 0.015)
	near("M50 5%", Stability.m50(d5), 7900.0, 0.05)


## Damage for the needed size gives back the damage asked for, both branches and N < 1000.
func damage_round_trip() -> void:
	for c in [[5.0, 10.0, 6.0, 3.0, 0.4], [3.0, 14.0, 6.0, 1.5, 0.5], [2.0, 6.0, 2.0, 2.0, 0.4]]:
		var n := Stability.waves(c[2], c[1])
		var dn := Stability.dn50_needed(c[0], c[1], n, 4.0, c[3], c[4])
		near("round trip %s" % [c], Stability.damage(c[0], c[1], n, dn, c[3], c[4]), 4.0, 1e-3)
	check("surging case", not Stability.plunging(3.0, 14.0, 1.5, 0.5))
	check("short storm", Stability.waves(1.5, 6.0) < 1000)
	var dn := Stability.dn50_needed(2.0, 6.0, 900, 4.0, 2.0, 0.4)
	near("round trip under 1000 waves", Stability.damage(2.0, 6.0, 900, dn, 2.0, 0.4), 4.0, 1e-3)
	# Heavier stone, less damage; more waves, more damage.
	var a := Stability.damage(5.0, 10.0, 2000, 1.2, 2.0, 0.4)
	check("heavier stone", Stability.damage(5.0, 10.0, 2000, 1.5, 2.0, 0.4) < a)
	check("longer storm", Stability.damage(5.0, 10.0, 4000, 1.2, 2.0, 0.4) > a)


func tables() -> void:
	var l2 := Stability.damage_levels(2.0)
	check("Table 5.23 at 1:2", l2.start == 2.0 and l2.failure == 8.0)
	var l25 := Stability.damage_levels(2.5)
	check("Table 5.23 between", l25.failure == 10.0, str(l25))
	check("Table 5.23 gentle", Stability.damage_levels(8.0).failure == 17.0)
	check("Table 5.46", Stability.ns_toe(0.5) == 3.3 and Stability.ns_toe(0.8) == 6.5
		and absf(Stability.ns_toe(0.65) - 4.95) < 1e-6 and Stability.ns_toe(0.4) == 0.0)


func overtopping() -> void:
	var q0 := Overtopping.q(5.0, 10.0, 6.0, 2.0, 0.4)
	check("q falls with crest", Overtopping.q(5.0, 10.0, 8.0, 2.0, 0.4) < q0)
	check("smooth slope overtops more", Overtopping.q(5.0, 10.0, 6.0, 2.0, 0.55) > q0)
	var rc := Overtopping.freeboard_for(5.0, 10.0, 0.01, 2.0, 0.4)
	near("freeboard round trip", Overtopping.q(5.0, 10.0, rc, 2.0, 0.4), 0.01, 0.01)
	# Steep slope, xi_m-1,0 about 4: the non-breaking maximum (Eq 5.33) governs. By hand at
	# Rc = Hs: 0.2 exp(-2.3/0.4) sqrt(g Hs^3).
	near("Eq 5.33", Overtopping.q(5.0, 10.0, 5.0, 1.5, 0.4), 0.2 * exp(-2.3 / 0.4) * sqrt(9.81 * 125.0), 1e-6)
	# Gentle slope, xi about 1.4: breaking waves (Eq 5.32) by hand.
	var x := (1.0 / 4.0) / sqrt(2.0 * PI * 5.0 / (9.81 * 121.0))
	near("Eq 5.32", Overtopping.q(5.0, 10.0, 5.0, 4.0, 0.4),
		0.067 / sqrt(0.25) * x * exp(-4.3 / (x * 0.4)) * sqrt(9.81 * 125.0), 1e-6)


func section() -> void:
	var s := Section.new()
	var a := s.areas()
	check("layers positive", a.armour > 0.0 and a.under > 0.0 and a.core > 0.0 and a.toe > 0.0, str(a))
	# The outer area is a trapezoid: (2 B + (cot + rear) H) H / 2.
	var h := s.height()
	near("outer area", a.armour + a.under + a.core,
		(2.0 * s.crest_width + (s.cot + Section.REAR_COT) * h) * h / 2.0, 1e-6)
	check("P", s.permeability() == 0.4)
	s.under = ""
	check("P no underlayer", s.permeability() == 0.5)
	s.core = "sand"
	check("P sand", s.permeability() == 0.1)
	check("cost", Section.new().cost_per_m() > 0.0)
	# Lighter rear armour: the layers still fill the outline, and it costs less.
	var r := Section.new()
	var plain := r.cost_per_m()
	r.rear = "HMA1000-3000"
	a = r.areas()
	check("rear layer", a.rear > 0.0 and r.rear_t() < r.armour_t(), str(a))
	near("outer area with rear", a.armour + a.rear + a.under + a.core,
		(2.0 * r.crest_width + (r.cot + Section.REAR_COT) * h) * h / 2.0, 1e-6)
	check("rear cheaper", r.cost_per_m() < plain, "%.0f vs %.0f" % [r.cost_per_m(), plain])
	var lines := r.line(0.5, 0.5, "front")
	var back := r.line(0.5, 0.5, "rear")
	check("front line meets rear line", lines[-1].distance_to(back[0]) < 1e-6)
	near("rear line starts at rear_top", back[0].y, r.rear_top(), 1e-6)


## Rear armour by hand (Eqs 5.195-5.197, 5.121), 1 in 100 storm on the good design:
## crest +9, water +3, Hs 5, Tm 10 (Tm-1,0 11), cot 3, B 6.
func rear_side() -> void:
	var site := Site.find("brando")
	var s := good_design()
	var xi := (1.0 / 3.0) / sqrt(TAU * 5.0 / (9.81 * 121.0))
	var c2 := 0.25 * 5.1 * 5.1 / 1.45
	var ru := 0.55 * 5.0 * (5.1 - c2 / xi)      # xi above p = 1.76: Eq 5.197
	var u := 1.7 * sqrt(9.81 * 0.55) * sqrt((ru - 6.0) / 0.55) / (1.0 + 0.1 * 6.0 / 5.0)
	var need := 0.84 * u * u / (2.0 * 9.81 * Stability.delta() * 1.4)
	var r := Checks.rear(site, s)
	near("u1%", r.u, u, 1e-6)
	check("u1% about 6.7 m/s", absf(u - 6.74) < 0.05, "%.2f" % u)
	near("rear Dn50 about 0.88 m", need, 0.88, 0.02)
	check("1-3 t holds", r.state == Checks.GOOD, r.detail)
	s.rear = "HMA300-1000"
	check("300-1000 kg washes off", Checks.rear(site, s).state == Checks.BAD)
	s.under = "HMA300-1000"
	check("not heavier than the underlayer", Checks.rear(site, s).value.contains("heavier"))
	# High crest: no water over it, any stone heavier than the underlayer holds.
	s.crest = 16.0
	s.rear = "HMA1000-3000"
	check("no overtopping, no load", Checks.rear(site, s).u == 0.0)


## The first site has a design that passes everything; the starting section does not.
func site() -> void:
	var site := Site.find("brando")
	check("site", not site.is_empty())
	var s := good_design()
	for r: Dictionary in Checks.run(site, s):
		check("good design: " + r.title, r.state == Checks.GOOD, "%s / %s / %s" % [r.value, r.need, r.detail])
	print("good design: %s per m, %s in all" % [Checks.money(s.cost_per_m()),
		Checks.money(s.cost_per_m() * float(site.length))])
	check("start fails", Checks.worst(Checks.run(site, Section.new())) == Checks.BAD)
	# Steep 1:2 slope: 10-15 t armour is needed, and no standard underlayer fits it (Eq 5.192).
	var steep := good_design()
	steep.cot = 2.0
	steep.armour = "HMA10000-15000"
	for u: Dictionary in Gradings.rock():
		steep.under = u.id
		check("no underlayer fits 10-15 t: " + u.id, Checks.filter(steep).state != Checks.GOOD)


static func good_design() -> Section:
	return Examples.good()


## Crown wall: Pedersen's loads by hand (Eqs 5.203-5.206), a wall cuts overtopping, a wider
## wall stands better, and one out of the run-up's reach feels nothing.
func crown_wall() -> void:
	var brando := Site.find("brando")
	var st := Site.worst(brando)
	var swl := float(brando.water_level)
	var s := Examples.good()
	check("no wall by default", not s.has_wall() and s.top() == s.crest and Overtopping.wall_factor(s, 5.0) == 1.0)
	check("no wall check without a wall", not Checks.run(brando, s).any(func(r: Dictionary) -> bool: return r.id == "wall"))
	var q_bare := Overtopping.section_q(s, st.hs, st.tm, swl)
	s.crest -= 1.0
	s.wall = 2.0
	s.crest_width = 10.0
	s.wall_width = 5.0
	check("top is the wall", is_equal_approx(s.top(), s.crest + 2.0))
	check("wall cuts overtopping", Overtopping.section_q(s, st.hs, st.tm, swl) < q_bare,
		"%s against %s" % [Overtopping.section_q(s, st.hs, st.tm, swl), q_bare])
	near("berm factor Eq 6.8", Overtopping.wall_factor(s, st.hs), 3.06 * exp(-1.5 * 5.0 / st.hs), 1e-6)
	var l := CrownWall.loads(s, st.hs, st.tm, swl)
	var xi := (1.0 / s.cot) / sqrt(TAU * st.hs / (9.81 * st.tm * st.tm))
	var ru: float = st.hs * minf(1.12 * xi if xi <= 1.5 else 1.34 * pow(xi, 0.55), 2.58)
	near("Ru0.1% Table 5.3", l.ru, ru, 1e-6)
	var rca := s.crest - swl
	near("pi Eq 5.203", l.pi, 1025.0 * 9.81 * (ru - rca), 1e-6)
	var a := atan(1.0 / s.cot)
	var y: float = (ru - rca) / sin(a) * sin(deg_to_rad(15.0)) / cos(a - deg_to_rad(15.0))
	near("y Eq 5.204", l.y, y, 1e-6)
	near("yeff Eq 5.205", l.yeff, minf(y / 2.0, 2.0), 1e-6)
	var lom: float = 9.81 * st.tm * st.tm / TAU
	var prot := s.armour_t()
	near("FH Eq 5.206", l.fh, 0.21 * sqrt(lom / 5.0) * (1.6 * l.pi * l.yeff + l.v * l.pi * prot / 2.0), 1e-6)
	near("MH Eq 5.207", l.mh, 0.55 * (prot + l.yeff) * l.fh, 1e-6)
	near("sliding Eq 5.199", l.slide, 0.5 * (l.fg - l.fu) / l.fh, 1e-6)
	var wider := s.duplicate_section()
	wider.wall_width = 8.0
	wider.crest_width = 13.0
	var lw := CrownWall.loads(wider, st.hs, st.tm, swl)
	check("wider stands better", lw.slide > l.slide and lw.tip > l.tip, "%.2f/%.2f against %.2f/%.2f" % [lw.slide, lw.tip, l.slide, l.tip])
	var calm := CrownWall.loads(s, 1.0, 5.0, swl)
	check("out of reach", calm.fh == 0.0 and is_inf(calm.slide), str(calm.fh))
	var c := Checks.wall(brando, s)
	check("check reads the loads", c.state == (Checks.GOOD if minf(l.slide, l.tip) >= 1.0 else (Checks.WARN if minf(l.slide, l.tip) >= 0.85 else Checks.BAD)), c.value)
	var narrow := s.duplicate_section()
	narrow.wall_width = narrow.crest_width - 1.0
	check("needs armour in front", Checks.wall(brando, narrow).state == Checks.BAD)
	check("costs concrete", Supply.plan(brando, s, {}).cost.wall > 0.0)
	print("wall 2 m on a 1 m lower crest: FH %.0f kN/m, sliding %.2f, tipping %.2f, q %.2f l/s per m (bare %.2f)" % [
		l.fh / 1000.0, l.slide, l.tip, Overtopping.section_q(s, st.hs, st.tm, swl) * 1000.0, q_bare * 1000.0])
