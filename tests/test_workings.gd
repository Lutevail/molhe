extends SceneTree
## Headless: godot --headless --path . -s tests/test_workings.gd
## The whiteboard works every check out again step by step: its answers must be the checks'
## own, on every site and on designs that use each branch (rock deep and shallow, cubes,
## interlocking units, crown wall, lighter harbour side, short storms, gentle slopes).

var fails := 0


func check(name: String, ok: bool, detail := "") -> void:
	if not ok:
		fails += 1
		print("FAIL ", name, " ", detail)


func _init() -> void:
	for site: Dictionary in Site.all():
		var base := Examples.good() if site.id == "brando" else Finder.design(site)
		compare(site, base, "%s finder" % site.id)
		var variants := {
			cubes = {armour = "CUBE20", under = "HMA1000-3000", head = ""},
			lock = {armour = "LOCK8", under = "HMA300-1000", head = "", head_shape = "wide"},
			wall = {wall = 2.0, wall_width = 6.0, crest_width = 14.0},
			rear = {rear = "HMA1000-3000"},
			gentle = {cot = 4.0},
			light = {armour = "HMA300-1000"},
			head_rock = {head = "HMA10000-15000", head_cot = 3.0},
			no_toe = {toe = ""},
			sand = {core = "sand", under = "HMA300-1000"},
		}
		for k: String in variants:
			var s := base.duplicate_section()
			for f: String in variants[k]:
				s.set(f, variants[k][f])
			compare(site, s, "%s %s" % [site.id, k])
	# A storm under 1000 waves takes the N/1000 scaling.
	var short := Site.find("brando").duplicate(true)
	for st: Dictionary in short.storms:
		st.hours = 1
	compare(short, Examples.good(), "short storms")
	clash()
	flow()
	print("ALL PASS" if fails == 0 else "%d FAILED" % fails)
	quit(fails)


## Mares-Nasarre et al (2021) on two of their own tests (Appendix A, lab scale, m 2 %): the
## measured mid-crest h2% and u2% lie inside the formulas' 90 % bands.
func flow() -> void:
	# [kind, Hm0, Tm-1,0, Rc, hs, measured h2%, measured u2%]: Cubipod test 36, rock test 20.
	for t: Array in [["interlock", 0.152, 1.38, 0.074, 0.25, 0.047, 0.352], ["rock", 0.116, 1.73, 0.101, 0.25, 0.049, 0.352]]:
		var f := Overtopping.flow_at(t[0], 0.02, t[1], t[2], t[3], t[4])
		check("%s: h2%% %.3f m in band" % [t[0], t[5]], f.h_lo <= t[5] and t[5] <= f.h_hi, "%.3f..%.3f" % [f.h_lo, f.h_hi])
		check("%s: u2%% %.3f m/s in band" % [t[0], t[6]], f.u_lo <= t[6] and t[6] <= f.u_hi, "%.3f..%.3f" % [f.u_lo, f.u_hi])
		check("%s: inside its ranges" % t[0], (f.outside as Array).is_empty(), str(f.outside))
	var low := Overtopping.flow_at("rock", 0.02, 0.116, 1.73, 0.3, 0.25)
	check("a high crest gets no water", low.h == 0.0 and low.hd < 0.0, str(low.hd))
	var f := Overtopping.flow_at("rock", 0.02, 3.0, 10.0, 3.0, 8.0)
	var w := Overtopping.flow_worst(f, 2000.0)
	check("the worst wave is deeper and faster", w.h > f.h and w.u > f.u)
	for site: Dictionary in Site.all():
		var s := Examples.good() if site.id == "brando" else Finder.design(site)
		var tex := ""
		for b: Dictionary in Workings.boards(site, s):
			if b.id == "overtopping":
				for step: Array in b.steps:
					tex += String(step[1])
		check("%s: overtopping board has the crest flow" % site.id, tex.contains("Mares-Nasarre"))
		var m := Overtopping.foreshore(site)
		check("%s: a bottom slope of its own, 1:10 to 1:200" % site.id, site.has("slope") and m >= 0.005 and m <= 0.1, str(m))
		check("%s: the board uses it" % site.id, tex.contains("1:%d, the brief" % roundi(1.0 / m)))
	var steep := Overtopping.flow_at("rock", 0.067, 3.0, 10.0, 3.0, 8.0)
	check("a 1:15 foreshore is outside the tests", "m" in steep.outside, str(steep.outside))


## Q6 (Molines and Medina 2016) on their own worked example: Hm0 5 m, T-1,0 9 s, Rc 5 m,
## Ac 4 m, Gc 5 m, 1:1.5, cubes (gamma_f 0.51), h 12 m, a toe berm with ht 9 m: q = 49 l/s per m.
func clash() -> void:
	var s := Section.new()
	s.seabed = -12.0
	s.cot = 1.5
	s.armour = "CUBE20"
	s.crest = 4.0
	s.wall = 1.0
	s.crest_width = 10.0
	s.wall_width = 5.0
	s.toe = "HMA1000-3000"
	s.toe_top = -9.0
	var c := Overtopping.clash(s, 5.0, 9.0 / Overtopping.TM10_PER_TM, 0.0)
	check("Q6 worked example 49 l/s per m", absf(c.q * 1000.0 - 49.0) < 1.0, "%.2f l/s per m" % (c.q * 1000.0))
	check("Q6 band holds it", c.lo < c.q and c.q < c.hi)
	check("Q6 in its ranges", (c.outside as Array).is_empty(), str(c.outside))
	var higher := s.duplicate_section()
	higher.wall = 3.0
	check("Q6 higher wall less water", Overtopping.clash(higher, 5.0, 9.0 / Overtopping.TM10_PER_TM, 0.0).q < c.q)


## The plots: rock armour and rock heads get Van der Meer's chart with the design on its own
## curve; overtopping its q(Rc) curve through the design; the crown wall its loads.
func plots(site: Dictionary, s: Section, r: Dictionary, b: Dictionary, what: String) -> void:
	var name := "%s %s plot" % [what, r.title]
	var rock_head: bool = r.id == "head" and not Gradings.is_unit(s.head_g())
	if (r.id == "armour" and not s.concrete()) or rock_head:
		check(name, b.has("plot") and b.plot.kind == "xy")
		if not b.has("plot"):
			return
		var storm: Dictionary = Site.worst(site) if rock_head else \
			site.storms.filter(func(x: Dictionary) -> bool: return x.name == r.storm)[0]
		var cot := Roundhead.slope(s) if rock_head else s.cot
		var p: Vector2 = b.plot.points[0].p
		var t := Checks._tm10(storm) if storm.has("h2") else float(storm.tm)
		var plunge := Stability.plunging(storm.hs, t, cot, s.permeability(),
			Stability.C_PL_SHALLOW if storm.has("h2") else Stability.C_PL,
			Stability.C_S_SHALLOW if storm.has("h2") else Stability.C_S)
		if storm.has("h2"):
			plunge = p.x < Stability.xi_cr(cot, s.permeability(), Stability.C_PL_SHALLOW, Stability.C_S_SHALLOW)
		var on_curve := Workings.ns_at(storm, s, cot, p.x, float(b.answer), plunge)
		check(name + " point on its curve", absf(on_curve - p.y) < 1e-6 * maxf(1.0, p.y), "%s vs %s" % [on_curve, p.y])
		# Allowed and failure, each with both branches; 1:4 and gentler only plunge.
		check(name + " lines", b.plot.lines.size() >= (2 if cot >= 4.0 and not storm.has("h2") else 4))
	elif r.id == "overtopping":
		# Plot points are Vector2s, single precision: compared to 1e-5.
		var near := func(a: float, e: float) -> bool: return absf(a - e) <= 1e-5 * absf(e) + 1e-9
		check(name, b.has("plot") and near.call(b.plot.points[0].p.x, s.top() - float(site.water_level)))
		check(name + " point is q", near.call(b.plot.points[0].p.y, maxf(float(r.q), float(b.plot.y.min))))
		for pt: Vector2 in b.plot.lines[0].pts:
			check(name + " curve in range", pt.y >= float(b.plot.y.min) * 0.99999 and pt.y <= float(b.plot.y.max))
	elif r.id == "wall":
		var l := CrownWall.loads(s, Site.worst(site).hs, Site.worst(site).tm, float(site.water_level))
		check(name, b.has("plot") and b.plot.kind == "wall" and b.plot.fh == l.fh and b.plot.fg == l.fg)
	else:
		check(name + " none", not b.has("plot"))


func compare(site: Dictionary, s: Section, what: String) -> void:
	var results := Checks.run(site, s)
	var boards := Workings.boards(site, s)
	check(what + " givens first", boards[0].id == "givens")
	var want := results.filter(func(r: Dictionary) -> bool: return r.id not in Workings.SKIPPED)
	check(what + " one board a check", boards.size() == want.size() + 1, "%d vs %d" % [boards.size(), want.size() + 1])
	for i in want.size():
		var r: Dictionary = want[i]
		var b: Dictionary = boards[i + 1]
		check("%s %s same check" % [what, r.id], b.id == r.id and b.state == r.state)
		var expected := NAN
		match r.id:
			"armour", "head":
				expected = r.sd
			"overtopping":
				expected = r.q
			"wall":
				expected = minf(r.slide, r.tip)
			"rear":
				expected = r.u
			"scour":
				expected = r.depth
		if r.id == "armour" and s.concrete() and s.armour_g().kind != "cube":
			expected = r.sd   # the stability number
		if not is_nan(expected):
			var a := float(b.answer)
			var same := (is_inf(a) and is_inf(expected)) or absf(a - expected) <= 1e-9 * maxf(1.0, absf(expected))
			check("%s %s answer" % [what, r.title], same, "%s vs %s" % [a, expected])
		plots(site, s, r, b, what)
	for b: Dictionary in boards:
		for step: Array in b.steps:
			var text := String(step[1])
			check("%s %s step text" % [what, b.id], step.size() == 2 and text.length() > 0)
			var parts := text.split("$")
			check("%s %s $ in pairs" % [what, b.id], parts.size() % 2 == 1, text)
			for k in range(1, parts.size(), 2):
				var err: String = MathTeX.parse(parts[k]).error
				check("%s %s TeX" % [what, b.id], err == "", "%s: %s" % [err, parts[k]])
