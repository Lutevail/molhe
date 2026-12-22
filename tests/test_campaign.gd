extends SceneTree
## Headless: godot --headless --path . -s tests/test_campaign.gd [-- site=<id>]
## Every site can be beaten: a design passes every check, its layout keeps the quay calm and
## lets ships in, a fleet builds it in time, and building plus repairs fit the budget.
## Also the save file: stars kept, sites opening in order.

const FLEETS := [
	{trucks = 1, hopper = 1, crane350 = 1, side = 1, barge = 2},
	{trucks = 2, hopper = 1, crane350 = 2, side = 1, barge = 2},
	{trucks = 3, hopper = 2, crane350 = 3, side = 2, barge = 3},
]

var fails := 0


func check(name: String, ok: bool, detail := "") -> void:
	if not ok:
		fails += 1
		print("FAIL ", name, " ", detail)


func _init() -> void:
	var only := ""
	for a in OS.get_cmdline_user_args():
		if a.begins_with("site="):
			only = a.get_slice("=", 1)
	check("five sites", Site.all().size() == 5)
	for s: Dictionary in Site.all():
		if only == "" or s.id == only:
			beatable(s)
	if only == "":
		saving()
	print("ALL PASS" if fails == 0 else "%d FAILED" % fails)
	quit(fails)


func beatable(s0: Dictionary) -> void:
	var site := s0.duplicate(true)
	var id: String = site.id
	var sec := Examples.good() if id == "brando" else Finder.design(site)
	check(id + ": a design passes", sec != null)
	if sec == null:
		return
	site.merge(Examples.LAYOUTS[id], true)
	var h := Harbour.new(site, sec)
	h.solve()
	# Cost is judged below, with the quarry plan that builds it cheapest.
	var bad := Checks.run(site, sec, {}, h).filter(func(r: Dictionary) -> bool: return r.state != Checks.GOOD and r.id != "cost")
	check(id + ": every check green", bad.is_empty(), str(bad.map(func(r: Dictionary) -> String: return "%s %s" % [r.id, r.value])))
	# The cheapest of a few fleets and quarry plans that finishes in time.
	var b: Build = null
	for f: Dictionary in FLEETS:
		for qp: Dictionary in [{blasts = 0}, {blasts = 10}]:
			var t := Build.new(site, sec, qp, 3)
			for p: String in f:
				t.hire(p, f[p])
			if not t.stuck().is_empty():
				continue
			t.set_start(3)
			t.begin()
			while not t.finished() and t.day < Build.MAX_DAYS:
				t.step()
			if t.finished() and t.day <= t.deadline() and (b == null or t.final_cost() < b.final_cost()):
				b = t
	check(id + ": built in time", b != null)
	if b == null:
		return
	var r := Lifetime.risk(site, sec, "intermediate", 30)
	var sc := Lifetime.new(site, sec).score(b.final_cost(), r)
	check(id + ": within budget", sc.cheap, str(sc.why))
	print("%s: %s %s at 1:%s, %d m, built in %d days for %s; %d stars (%s)" % [id, sec.armour,
		"head " + sec.head if sec.head != "" else "", sec.cot, int(site.length), b.day,
		Checks.money(b.final_cost()), sc.stars, " / ".join(sc.why)])


func saving() -> void:
	Save.path_override = ProjectSettings.globalize_path("user://test_save.json")
	DirAccess.remove_absolute(Save.path_override)
	Save.load_all()
	check("first site open", Save.is_open(0) and not Save.is_open(1))
	Save.record("cala", {built = false, safe = true, cheap = true, elegant = true})
	check("not built: nothing kept", not Save.is_open(1) and Save.stars("cala") == [false, false, false])
	Save.record("cala", {built = true, safe = true, cheap = false, elegant = true})
	Save.record("cala", {built = true, safe = false, cheap = true, elegant = false})
	check("best of each star", Save.stars("cala") == [true, true, true], str(Save.stars("cala")))
	check("next site opens", Save.is_open(1) and not Save.is_open(2))
	var sec := Examples.good()
	Save.keep_design("brando", sec, {length = 375.0, angle = -20.0}, {blasts = 7})
	Save.data = {}
	Save.load_all()
	check("kept on disk", Save.site("brando").design.armour == sec.armour and int(Save.site("brando").qp.blasts) == 7
		and Save.stars("cala") == [true, true, true])
	DirAccess.remove_absolute(Save.path_override)
	Save.path_override = ""
