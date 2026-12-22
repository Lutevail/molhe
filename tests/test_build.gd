extends SceneTree
## Headless: godot --headless --path . -s tests/test_build.gd
## Phase 3, building: the climate matches the design storms, the tasks add up to the design,
## the build order holds, cranes reach what Table 9.5 says, and storms take what is uncovered.

var fails := 0
var site := Site.find("brando")


func _init() -> void:
	climate()
	tasks()
	plant()
	order()
	storms()
	money()
	wall()
	print("ALL PASS" if fails == 0 else "%d FAILED" % fails)
	quit(fails)


func check(name: String, ok: bool, detail := "") -> void:
	if not ok:
		fails += 1
		print("FAIL ", name, " ", detail)


func near(name: String, got: float, want: float, tol: float) -> void:
	check(name, absf(got - want) <= absf(want) * tol, "got %.5f want %.5f" % [got, want])


func fleet(b: Build, f := {trucks = 1, hopper = 1, crane350 = 1, side = 1, barge = 2}) -> Build:
	for id: String in f:
		b.hire(id, f[id])
	return b


func climate() -> void:
	var c: Dictionary = site.climate
	near("upper tail", Climate._upper(1.96), 0.025, 0.01)
	# The daily climate and the brief's storms tell one story: 4 m about once in 25 years.
	var years := 1.0 / (Climate.exceedance(c, 4.0) * 365.0)
	check("4 m about 1 in 25 years", years > 15.0 and years < 40.0, "%.0f" % years)
	var daily := 0.0
	for d in 365:
		daily += Climate._upper(log(2.0 / Climate.median(c, d)) / float(c.sigma)) / 365.0
	near("24 samples do for a year", Climate.exceedance(c, 2.0), daily, 1e-3)
	var sea := Waves.components(4.0, 10.0, 17.0, 32, 3)
	var line := Waves.profile(sea, -50.0, 1.3, 300, 77.0)
	near("profile is eta", line[299], Waves.eta(sea, -50.0 + 299 * 1.3, 77.0), 1e-3)
	check("dates", Climate.date(0) == "1 January" and Climate.date(Climate.first_day(2)) == "1 March"
		and Climate.date(364) == "31 December", Climate.date(364))
	# The series follows the medians: winter rougher than summer.
	var s := Climate.series(site, 0, 3650, 5)
	var jan := 0.0
	var jul := 0.0
	for y in 10:
		for d in 31:
			jan += s[y * 365 + d] / 310.0
			jul += s[y * 365 + Climate.first_day(6) + d] / 310.0
	check("winter rougher", jan > 1.7 * jul, "%.2f %.2f" % [jan, jul])
	check("same seed, same weather", s == Climate.series(site, 0, 3650, 5))


func tasks() -> void:
	var lock := Examples.good()
	lock.cot = 1.5
	lock.armour = "LOCK8"
	lock.under = "HMA1000-3000"
	lock.rear = ""
	for sec: Section in [Examples.good(), lock]:
		var b := Build.new(site, sec)
		var t := sec.tonnes()
		for layer: String in t:
			var sum := 0.0
			for task: String in Build.TASKS:
				if Build.LAYER[task] == layer:
					sum += b.qty[task]
			near("tonnes of " + layer, sum * b.n, t[layer] * float(site.length), 1e-4) if t[layer] > 0.0 \
				else check("no " + layer, sum == 0.0)
	var b := Build.new(site, Examples.good())
	near("band areas add up", Build.band(b.core_outline(), -99, 99), Section.area(b.core_outline()), 1e-5)


func plant() -> void:
	# Table 9.5: reach 5.2 M^0.4, moment 0.4 M^1.31.
	near("reach of 100 t", Plant.reach(100.0), 32.8, 0.01)
	near("moment of 100 t", Plant.moment(100.0), 167.0, 0.01)
	check("water carries part of the stone", Plant.reach_with(100.0, 10000.0, 2650.0, true)
		> Plant.reach_with(100.0, 10000.0, 2650.0, false))
	# On a 1:3 slope in 17 m of water no crane ashore reaches the foot; a floating one can.
	var b := Build.new(site, Examples.good())
	check("350 t crane can't reach the toe", b.why_not(Plant.find("crane350"), "toe") != "")
	check("crane barge can", b.why_not(Plant.find("barge"), "toe") == "")
	check("side dumper: not 6-10 t", b.why_not(Plant.find("side"), "armour_low") != "")
	# A steep slope of units can be built from land.
	var s := Examples.good()
	s.cot = 1.5
	var land := Build.new(site, s)
	check("1:1.5 from land", land.why_not(Plant.find("crane350"), "armour_low") == "",
		land.why_not(Plant.find("crane350"), "armour_low"))
	# A narrow core has no room for trucks.
	s = Examples.good()
	s.crest_width = 3.0
	check("narrow road stops trucks", Build.new(site, s).why_not(Plant.find("trucks"), "core_high") != "")


func order() -> void:
	var b := fleet(Build.new(site, Examples.good(), {}, 3))
	b.open_limit = 50.0
	while not b.finished() and b.day < Build.MAX_DAYS:
		var had := {}
		for t: String in Build.TASKS:
			had[t] = b.done[t].duplicate()
		b.step()
		check("bare core within the limit", b.open_metres() <= 50.0 + 1e-3, "%.0f" % b.open_metres())
		for t: String in Build.TASKS:
			for i in b.n:
				if b.done[t][i] > had[t][i] + 1e-3:   # work went on here: what it needs was there
					for need: String in Build.NEEDS[t]:
						check("%s before %s" % [need, t], b.done[need][i] >= 1.0 - 1e-3, "stretch %d day %d" % [i, b.day])
		if fails > 5:
			return
	check("finishes", b.finished(), "%d days" % b.day)
	near("all of it", b.built(), 1.0, 1e-3)
	print("spring start: %d days, plant %s, repairs %s, lost %s" % [b.day, Checks.money(b.hire_cost),
		Checks.money(b.repair_cost), Build.words(b.lost_t)])
	# Nothing hired: nothing happens.
	var idle := Build.new(site, Examples.good())
	idle.step()
	check("no plant, no work", idle.built() == 0.0 and idle.hire_cost == 0.0)
	check("says what is missing", idle.stuck().size() == Build.TASKS.filter(func(t: String) -> bool: return idle.qty[t] > 0.0).size())


func storms() -> void:
	# Eq 5.177 by hand: Ns 3, gradation 1.35: -12.4 + 0.39 x 15.59 + 12.08 - 2.31 = 3.44 Dn50.
	var dn := 1.0
	near("Hall and Kao", Build.recession(3.0 * Stability.delta(), dn, 3000.0, 1.35), 3.44, 0.01)
	near("Eq 5.178", Build.recession(3.0 * Stability.delta(), dn, 6000.0, 1.35), 3.44 * (1.0 + 0.111 * log(2.0)), 0.01)
	check("calm moves nothing", Build.recession(1.0, 1.0, 3000.0, 1.35) == 0.0)
	var bare := Build.new(site, Examples.good())
	var a: PackedFloat32Array = bare.done.core_low
	a.fill(1.0)
	bare.done.core_low = a
	check("core below the waves is safe", bare.storm(2.0, false) == 0.0)
	a = bare.done.core_high
	a.fill(1.0)
	bare.done.core_high = a
	var covered := Build.new(site, Examples.good())
	for t: String in Build.TASKS:
		var f: PackedFloat32Array = covered.done[t]
		f.fill(1.0)
		covered.done[t] = f
	var full: float = bare.qty.core_high * bare.n
	check("everyday seas take nothing", bare.storm(1.2, false) == 0.0)
	check("a day of 2 m waves takes a little", bare.storm(2.0, false) < 0.25 * full, "%.2f" % (bare.storm(2.0, false) / full))
	check("4 m waves take most of the bare core", bare.storm(4.0, false) > 0.5 * full, "%.2f" % (bare.storm(4.0, false) / full))
	check("armour holds the same waves", covered.storm(4.0, false) == 0.0, str(covered.storm(4.0, false)))
	# Asking what a storm would do changes nothing; the same storm twice finds a face already cut.
	check("asking is free", bare.lost_t == 0.0 and bare.done.core_high[0] == 1.0)
	var said := bare.storm(3.0, false)
	near("the warning is right", bare.storm(3.0, true), said, 1e-6)
	check("lost stone is counted and paid", bare.lost_t > 0.0 and bare.repair_cost > 0.0 and bare.struck.size() == bare.n)
	check("second day of the same storm does no more", bare.storm(3.0, false) < 0.01 * said)


func money() -> void:
	var b := Build.new(site, Examples.good(), {blasts = 10})
	b.hire("trucks", 2)
	check("free until work starts", b.hire_cost == 0.0)
	b.begin()
	near("mobilisation", b.hire_cost, 2.0 * float(Plant.find("trucks").mob), 1e-6)
	b.hire("trucks", 1)
	near("sending back is free", b.hire_cost, 2.0 * float(Plant.find("trucks").mob), 1e-6)
	# Leaving the whole core bare through a winter costs far more stone than covering it.
	var lost := []
	for limit in [50.0, 350.0]:
		var sum := 0.0
		for sd in 3:
			b = fleet(Build.new(site, Examples.good(), {blasts = 10}, sd + 1))
			b.set_start(8)
			b.open_limit = limit
			while not b.finished() and b.day < 700:
				b.step()
			sum += b.lost_t
		lost.append(sum)
	check("bare core in winter is dear", lost[1] > 2.0 * lost[0], str(lost))


## A crown wall goes on last, cast by the concrete crew only.
func wall() -> void:
	var s := Examples.good()
	s.wall = 1.5
	s.crest_width = 10.0
	var b := fleet(Build.new(site, s, {}, 3))
	check("wall to cast", b.qty.wall > 0.0)
	check("stuck without a crew", "wall" in b.stuck(), str(b.stuck()))
	check("crane can't", b.why_not(Plant.find("crane350"), "wall") != "")
	b.hire("pour", 1)
	check("crew can", b.why_not(Plant.find("pour"), "wall") == "" and b.stuck().is_empty(), str(b.stuck()))
	check("crew casts nothing else", b.why_not(Plant.find("pour"), "armour_high") != "")
	while not b.finished() and b.day < Build.MAX_DAYS:
		b.step()
		for i in b.n:
			if b.done.wall[i] > 1e-3:
				check("armour before the wall", b.done.armour_high[i] >= 1.0 - 1e-3, "stretch %d" % i)
		if fails > 5:
			return
	check("finishes with the wall", b.finished(), "%d days" % b.day)
	print("with a crown wall: %d days" % b.day)
