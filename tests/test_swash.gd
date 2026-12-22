extends SceneTree
## Headless: godot --headless --path . -s tests/test_swash.gd
## The 1D solver on the slope: still water stays still, a lone wave comes back, and an
## irregular sea runs up rock slopes as high as the Rock Manual says (Eqs 5.10, 5.11).

var fails := 0


func check(name: String, ok: bool, detail := "") -> void:
	if not ok:
		fails += 1
		print("FAIL ", name, " ", detail)


func _init() -> void:
	still()
	breaking()
	run_up()
	shoaling()
	print("ALL PASS" if fails == 0 else "%d FAILED" % fails)
	quit(fails)


func still() -> void:
	var s := Swash.new()
	s.setup(Examples.good(), 3.0, [])
	s.advance(20.0)
	var worst := 0.0
	for i in s.n:
		if s.h[i] > Swash.DRY:
			worst = maxf(worst, absf(s.level(i) - 3.0))
	check("still water stays still", worst < 0.02 and s.over == 0.0, "%.4f" % worst)


## The sloping seabed in front of the toe: the waves there are the brief's at the toe, lower
## and longer out in the deeper water (linear shoaling), and the solver's edge matches them.
func shoaling() -> void:
	var w := TAU / 10.0
	check("Fenton-McKee wavenumber within 2 %", absf(Waves.wavenumber_fast(w, 8.0) / Waves.wavenumber(w, 8.0) - 1.0) < 0.02)
	var comps := Waves.components(3.0, 12.0, 10.0, 32, 4)
	var flat := Waves.profile(comps, -60.0, 0.5, 200, 33.0)
	var terms := Waves.over_bed(comps, -60.0, 0.5, 200, -20.0, 10.0, 1.0 / 15.0)
	var bed := Waves.profile_over(comps, terms, 33.0)
	var at_toe := 80   # x -20
	check("same as the flat sea at the toe and landward", absf(bed[at_toe] - flat[at_toe]) < 1e-3 and absf(bed[150] - flat[150]) < 1e-3)
	var a_toe := 0.0
	var a_far := 0.0
	for j in comps.size():
		a_toe += pow((terms.amp[j] as PackedFloat32Array)[at_toe], 2.0)
		a_far += pow((terms.amp[j] as PackedFloat32Array)[0], 2.0)
	check("lower out in 12.7 m than at the toe in 10 m", a_far < a_toe and a_far > 0.8 * a_toe, "%.3f" % sqrt(a_far / a_toe))
	var ph: PackedFloat32Array = terms.phase[16]
	var k_far := (ph[1] - ph[0]) / 0.5
	check("longer waves out there", k_far < float(comps[16].k), "%.4f vs %.4f" % [k_far, comps[16].k])
	var edge := Waves.at_point(comps, -60.0, -20.0, 10.0, 1.0 / 15.0)
	check("the solver's edge sees the same sea", absf(Waves.eta(edge, -60.0, 33.0) - bed[0]) < 1e-3, "%.4f vs %.4f" % [Waves.eta(edge, -60.0, 33.0), bed[0]])
	# A steeper bed lets higher waves stand before they break.
	check("Goda: 1:15 holds more than 1:100", Waves.breaker_index(6.0, 1.0 / 15.0, 11.0) > Waves.breaker_index(6.0, 0.01, 11.0))
	check("lifetime depth limit 0.5 on 1:100, 0.6 on 1:15", absf(Lifetime.break_hs({slope = 0.01}) - 0.5) < 1e-6 and absf(Lifetime.break_hs({slope = 0.067}) - 0.6) < 1e-6)
	# The solver on a 1:15 bed still runs up and stays stable.
	var s := Swash.new()
	s.setup(Examples.good(), 3.0, Waves.components(2.0, 10.0, 17.0, 32, 1), 0.0, 0.5, 10.0, 1.0 / 15.0)
	check("bed falls away seaward", s.bed[0] < Examples.good().seabed - 0.5, "%.2f" % s.bed[0])
	var top := -INF
	var sane := true
	for i in 400:
		s.advance(0.1)
		top = maxf(top, s.runup())
		for k in s.n:
			if is_nan(s.h[k]) or s.h[k] > 40.0:
				sane = false
	check("runs up on a sloping bed, stable", sane and top > 3.5, "%.2f" % top)


## Waves break where Eq 4.102 says they must, and not out in deep water.
func breaking() -> void:
	# By hand: h 5 m, slope 1:3, T 12 s: Lo 224.8 m, 0.17 x 44.97 x (1 - exp(-0.1048 x 4.467)) = 2.86, held to 1.5.
	check("breaker index, steep bed", absf(Waves.breaker_index(5.0, 1.0 / 3.0, 12.0) - 1.5) < 1e-6)
	var flat := Waves.breaker_index(5.0, 0.0, 12.0)
	check("breaker index, flat bed near 0.78", flat > 0.7 and flat < 0.8, "%.2f" % flat)
	check("5 m waves don't break at sea (Miche)", Waves.steepest(17.0, TAU / Waves.wavenumber(TAU / 12.0, 17.0)) > 10.0)
	var big := Swash.new()
	big.setup(Examples.good(), 3.0, Waves.components(5.0, 12.0, 17.0, 32, 1), 0.0, 0.5, 12.0)
	var small := Swash.new()
	small.setup(Examples.good(), 3.0, Waves.components(0.2, 12.0, 17.0, 32, 1), 0.0, 0.5, 12.0)
	var broke := 0
	var ripple := 0
	var deepest := 0.0
	for i in 600:
		big.advance(0.1)
		small.advance(0.1)
		var b := big.breaking()
		if not b.is_empty():
			broke += 1
			deepest = maxf(deepest, 3.0 - big.bed[b.crest])
		if not small.breaking().is_empty():
			ripple += 1
	print("breaking %d of 600 looks, up to %.1f m deep; 0.2 m waves %d" % [broke, deepest, ripple])
	check("storm waves break on the slope", broke > 20 and deepest < 12.0, "%d, %.1f m" % [broke, deepest])
	check("ripples hardly do", ripple < broke / 4, str(ripple))


func run_up() -> void:
	# cot, Hs, Tm: slopes 1:1.5 to 1:4, steepness 0.03 to 0.04, about 100 waves each.
	var cases := [[3.0, 5.0, 10.0], [2.0, 5.0, 10.0], [4.0, 5.0, 10.0], [3.0, 3.0, 8.0], [2.0, 3.0, 7.0], [1.5, 4.0, 9.0]]
	Examples.good().roughness()       # loads the data before the threads need it
	var got := []
	got.resize(cases.size())
	var job := func(i: int) -> void:
		var c: Array = cases[i]
		var waves := Waves.components(c[1], Waves.TP_PER_TM * float(c[2]), 17.0, 48, i + 1)
		var high := Examples.good()      # too high to overtop: run-up alone
		high.cot = c[0]
		high.crest = 3.0 + 3.2 * float(c[1])
		var a := Swash.new()
		a.setup(high, 3.0, waves, 0.0, 1.0)
		a.advance(60.0)
		var r := a.runups(100.0 * float(c[2]))
		r.sort()
		var low := Examples.good()       # crest one wave height up: overtopping
		low.cot = c[0]
		low.crest = 3.0 + float(c[1])
		var b := Swash.new()
		b.setup(low, 3.0, waves, 0.0, 1.0)
		b.advance(60.0)
		b.over = 0.0
		b.advance(100.0 * float(c[2]))
		got[i] = [r[int(r.size() * 0.98)] / float(c[1]), b.over / (100.0 * float(c[2]))]
	WorkerThreadPool.wait_for_group_task_completion(WorkerThreadPool.add_group_task(job, cases.size()))
	for i in cases.size():
		var c: Array = cases[i]
		var want := Swash.ru2(Stability.xi(c[1], c[2], c[0]))
		var q := Overtopping.q(c[1], c[2], c[1], c[0], Overtopping.ROUGH_PERMEABLE)
		print("1:%.1f Hs %.0f Tm %.0f: Ru2%%/Hs %.2f (manual %.2f), over the crest %.0f l/s per m (Eqs 5.32, 5.33: %.0f)" % [
			c[0], c[1], c[2], got[i][0], want, got[i][1] * 1000.0, q * 1000.0])
		check("run-up on 1:%.1f" % c[0], absf(got[i][0] / want - 1.0) < 0.15, "%.2f want %.2f" % [got[i][0], want])
		check("overtopping within ten times on 1:%.1f" % c[0], got[i][1] < q * 10.0 and got[i][1] > q / 10.0)
