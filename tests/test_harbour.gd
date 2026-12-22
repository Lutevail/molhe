extends SceneTree
## Headless: godot --headless --path . -s tests/test_harbour.gd
## The 2D wave field against exact answers: a plane wave stays itself, a wall reflects what it
## should, and the shelter behind a long thin breakwater follows Sommerfeld's solution.

var fails := 0


func check(name: String, ok: bool, detail := "") -> void:
	if not ok:
		fails += 1
		print("FAIL ", name, " ", detail)


func near(name: String, got: float, want: float, tol: float) -> void:
	check(name, absf(got - want) <= tol, "got %.4f want %.4f" % [got, want])


func _init() -> void:
	plane()
	wall()
	diffraction()
	layouts()
	curve()
	heads()
	print("ALL PASS" if fails == 0 else "%d FAILED" % fails)
	quit(fails)


func field(nx: int, ny: int, cells: PackedByteArray, r: PackedFloat32Array, edges: Array, dir: Vector2) -> WaveField:
	var f := WaveField.new()
	f.setup(nx, ny, 5.0, cells, r, edges, 17.0, 7.7, dir)
	f.solve()
	return f


func water(n: int) -> Array:
	var c := PackedByteArray()
	c.resize(n)
	var r := PackedFloat32Array()
	r.resize(n)
	return [c, r]


func plane() -> void:
	for a: float in [0.0, 25.0]:
		var w := water(60 * 60)
		var f := field(60, 60, w[0], w[1], [-1, -1, -1, -1], Vector2.DOWN.rotated(deg_to_rad(a)))
		var lo := 9.0
		var hi := 0.0
		for i in 3600:
			lo = minf(lo, f.ratio(i))
			hi = maxf(hi, f.ratio(i))
		check("open sea is even at %.0f deg" % a, lo > 0.95 and hi < 1.05, "%.3f to %.3f" % [lo, hi])


## A wall across the bottom.
func wall() -> void:
	for r: float in [1.0, 0.4, 0.0]:
		var w := water(20 * 100)
		var f := field(20, 100, w[0], w[1], [1.0, 1.0, r, -1], Vector2.DOWN)
		# Over whole half wavelengths the mean square height is 1 + R^2.
		var half := PI / (TAU / f.period / f.c) / 5.0
		var rows := int(round(4.0 * half))
		var sum := 0.0
		for y in range(100 - rows, 100):
			sum += pow(f.ratio(y * 20 + 10), 2.0) / rows
		near("R %.1f" % r, sqrt(maxf(sum - 1.0, 0.0)), r, 0.1 if r == 0.0 else 0.05)


## Sommerfeld's half plane (Penney and Price 1952), the wave coming straight at it.
static func exact(x: float, y: float, k: float) -> float:
	# x from the tip along the open side, y behind the breakwater.
	var r := Vector2(x, y).length()
	var s1 := sqrt(4.0 / PI * k * maxf(r - y, 0.0) / 2.0) * signf(x)
	var s2 := -sqrt(4.0 / PI * k * (r + y) / 2.0)
	var a := _f(s1)
	var b := _f(s2)
	var p1 := -k * y
	var p2 := k * y
	var z := Vector2(a.x * cos(p1) - a.y * sin(p1), a.x * sin(p1) + a.y * cos(p1)) \
		+ Vector2(b.x * cos(p2) - b.y * sin(p2), b.x * sin(p2) + b.y * cos(p2))
	return z.length()


## (1 + i)/2 times the integral of exp(-i pi u^2 / 2) from minus infinity to s.
static func _f(s: float) -> Vector2:
	var n := maxi(int(absf(s) * 200.0), 2)
	var cs := 0.0
	var sn := 0.0
	for i in n:
		var u := s * (i + 0.5) / n
		cs += cos(PI * u * u / 2.0) * s / n
		sn += sin(PI * u * u / 2.0) * s / n
	var a := Vector2(0.5 + cs, -(0.5 + sn))
	return Vector2((a.x - a.y) / 2.0, (a.x + a.y) / 2.0)


func diffraction() -> void:
	near("exact: half height on the shadow line", exact(0.0, 400.0, 0.08), 0.5, 0.03)
	near("exact: far out in the open", exact(900.0, 100.0, 0.08), 1.0, 0.08)
	var nx := 160
	var ny := 100
	var w := water(nx * ny)
	for x in 80:             # a wall one cell thick from the left edge to the middle
		w[0][40 * nx + x] = WaveField.WALL
		w[1][40 * nx + x] = 1.0
	var t0 := Time.get_ticks_msec()
	# Straight in, and the harbour's whole spread of directions, all at once.
	var runs: Array = [[Vector2.DOWN, 1.0, 1.0]]
	for p: Array in Harbour.PARTS:
		runs.append([Vector2.DOWN.rotated(deg_to_rad(p[0])), p[1], -1.0])
	var fields := runs.map(func(d: Array) -> WaveField:
		var one := WaveField.new()
		one.setup(nx, ny, 5.0, w[0], w[1], [-1, d[2], -1, -1], 17.0, 7.7 * d[1], d[0])
		return one)
	var task := WorkerThreadPool.add_group_task(func(i: int) -> void: fields[i].solve(), fields.size())
	WorkerThreadPool.wait_for_group_task_completion(task)
	var f: WaveField = fields[0]
	print("%d x %d cells, %d steps: %d ms" % [nx, ny, f.steps, Time.get_ticks_msec() - t0])
	var k := TAU / f.period / f.c
	var worst := 0.0
	var sum := 0.0
	var count := 0
	for y in range(48, 92, 4):
		for x in range(40, 125, 5):
			var e := exact((x + 0.5 - 80.0) * 5.0, (y - 40.0) * 5.0, k)
			var d := absf(f.ratio(y * nx + x) - e)
			worst = maxf(worst, d)
			sum += d
			count += 1
	print("half plane: mean error %.3f, worst %.3f" % [sum / count, worst])
	check("diffraction matches Sommerfeld", sum / count < 0.05 and worst < 0.2, "%.3f %.3f" % [sum / count, worst])
	# On the shadow line a regular wave keeps half its height; a spread sea keeps more (Goda's
	# diagrams, Figure 4.35: about 0.7), which is why the harbour uses several directions.
	var i := 75 * nx + 80
	var e := 0.0
	for j in Harbour.PARTS.size():
		e += float(Harbour.PARTS[j][2]) * pow(fields[j + 1].ratio(i), 2.0)
	print("shadow line: regular %.2f, spread sea %.2f" % [f.ratio(i), sqrt(e)])
	near("regular waves on the shadow line", f.ratio(i), 0.5, 0.06)
	check("spread sea on the shadow line", sqrt(e) > 0.58 and sqrt(e) < 0.8, "%.2f" % sqrt(e))


## The real harbour: longer or turned in is calmer.
func layouts() -> void:
	var site: Dictionary = Site.find("brando").duplicate(true)
	var jobs := []
	for l: Array in [[250.0, 0.0], [375.0, 0.0], [375.0, -20.0]]:
		site.length = l[0]
		site.angle = l[1]
		var h := Harbour.new(site, Examples.good())
		h.start()
		jobs.append(h)
	for h: Harbour in jobs:
		while not h.done():
			OS.delay_msec(5)
	var kd := jobs.map(func(h: Harbour) -> float: return h.quay_kd)
	check("longer is calmer, turned in calmer still", kd[0] > kd[1] and kd[1] > kd[2], str(kd))
	check("good layout meets the brief", jobs[2].rough_days() <= 20.0 and Harbour.gap(site, Examples.good()) >= 125.0,
		"%.1f days, %.0f m" % [jobs[2].rough_days(), Harbour.gap(site, Examples.good())])
	# The map's big cells and early stop against the same waves worked out finely and for long.
	var fine := WaveField.new()
	var w := water(20 * 100)
	fine.setup(20, 100, 5.0, w[0], w[1], [1.0, 1.0, 0.5, -1], 17.0, 7.7, Vector2.DOWN)
	var most := fine.steps
	fine.solve()
	check("stops once settled", fine.steps < most * 0.7, "%d of %d" % [fine.steps, most])
	check("land reads as land", jobs[1].kd_at(Vector2(100, 0)) < 0.0)
	print("quay Kd ", kd)


## A curved breakwater: the arc is as long as asked, points map back to where they came
## from, the head grip finds the same layout again, and the harbour solves round it.
func curve() -> void:
	var site: Dictionary = Site.find("brando").duplicate(true)
	site.length = 375.0
	site.angle = -10.0
	site.bend = 0.0
	var old := Vector2(375.0, 0.0).rotated(deg_to_rad(10.0))
	check("straight as before", Plan.head(site).distance_to(old) < 0.01, str(Plan.head(site)))
	for b in [30.0, -20.0, 60.0]:
		site.bend = b
		var pts := Plan.line(site, 5.0)
		var run := 0.0
		for i in pts.size() - 1:
			run += pts[i].distance_to(pts[i + 1])
		near("arc length bend %d" % b, run, 375.0, 0.5)
		near("turns bend %d" % b, rad_to_deg(Plan.heading(site, 375.0) - Plan.heading(site, 0.0)), b, 0.01)
		for s in [0.0, 100.0, 300.0]:
			for off in [-30.0, 25.0]:
				var q := Plan.local(site, Plan.point(site, s) + Plan.normal(site, s) * off)
				check("back to (%d, %d) bend %d" % [s, off, b], q.distance_to(Vector2(s, off)) < 0.01, str(q))
		var la := Plan.from_head(Plan.head(site), b)
		check("grip finds it bend %d" % b, absf(la.x - 375.0) < 0.01 and absf(la.y + 10.0) < 0.01, str(la))
	# Curling the head towards the harbour narrows the way in.
	site.bend = 0.0
	var straight_gap := Harbour.gap(site, Examples.good())
	site.bend = 30.0
	check("a hook narrows the way in", Harbour.gap(site, Examples.good()) < straight_gap - 20.0,
		"%.0f m against %.0f m" % [Harbour.gap(site, Examples.good()), straight_gap])
	var h := Harbour.new(site, Examples.good())
	check("on the curve", h.on_breakwater(Plan.point(site, 200.0)) and not h.on_breakwater(Plan.point(site, 200.0) + Plan.normal(site, 200.0) * 60.0))
	h.solve()
	check("curved harbour solves", h.quay_kd > 0.0 and h.quay_kd < 1.0, str(h.quay_kd))
	print("curved 30 degrees: quay Kd %.3f, rough %.1f days, way in %.0f m" % [h.quay_kd, h.rough_days(), Harbour.gap(site, Examples.good())])


## Head shapes: the round head of the trunk's slope is the old one; units need a wide head
## (R at least 3 Hs); a wide head and a gentler head slope reach further into the way in.
func heads() -> void:
	var site: Dictionary = Site.find("brando").duplicate(true)
	site.bend = 0.0
	var s := Examples.good()
	near("round head on the trunk's slope keeps the old area", Roundhead.area_factor(site, s), Section.HEAD_AREA, 1e-6)
	check("round head: no shift", Roundhead.shift(site, s) == 0.0)
	var arc := Roundhead.level(site, s, float(site.water_level))
	var tw := Roundhead.trunk(s, float(site.water_level))
	check("round head leaves the sea-side line square", arc[0].distance_to(Vector2(0, -tw.x)) < 1e-3, str(arc[0]))
	var gap_round := Harbour.gap(site, s)
	s.head_shape = "wide"
	s.head = "LOCK8"
	var hs := float(Site.worst(site).hs)
	near("units want 3 Hs", Roundhead.need_radius(site, s), 3.0 * hs, 1e-6)
	check("wide head is at least 3 Hs", Roundhead.radius(site, s) >= 3.0 * hs - 1e-6)
	check("wide head's sea side runs on straight", Roundhead.level(site, s, float(site.water_level))[0].distance_to(Vector2(0, -tw.x)) < 1e-3)
	check("wide head narrows the way in", Harbour.gap(site, s) < gap_round, "%.0f vs %.0f" % [Harbour.gap(site, s), gap_round])
	check("wide head on the map's breakwater", Harbour.new(site, s).on_breakwater(Roundhead.centre(site, s)))
	s.head_shape = "round"
	s.cot = 1.5   # round radius 3 + 6 x 1.5 = 12 m, under 3 Hs = 15 m
	var r := Checks.head(site, s)
	check("units on a tight round head fail", r.state == Checks.BAD and "tight" in String(r.value), String(r.value))
	s.head_shape = "wide"
	check("and pass the radius rule when wide", not "tight" in String(Checks.head(site, s).value))
	s = Examples.good()
	s.head_cot = 4.0
	check("gentler head slope: lighter stone holds", Checks.head_damage(s, Site.worst(site)) < Checks.head_damage(Examples.good(), Site.worst(site)))
	check("gentler head slope: more stone", Roundhead.area_factor(site, s) > Section.HEAD_AREA)
	check("gentler head slope: narrower way in", Harbour.gap(site, s) < gap_round)
