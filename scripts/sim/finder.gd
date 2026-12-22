class_name Finder
## Looks for a design that passes every check on a site, cheapest first, with all stone bought
## in: the proof that a level can be beaten, the sites' budgets, and the hint the game gives.
## Not an engineer's method: a plain search over the choices the player has.

const ROCK_SLOPES := [1.5, 2.0, 2.5, 3.0, 3.5, 4.0]
const UNIT_SLOPES := [1.5, 2.0]


## The cheapest section found, or null. Harbour, entrance and cost are not checked here.
static func design(site: Dictionary) -> Section:
	var best: Section = null
	var best_cost := INF
	for g: Dictionary in Gradings.rock() + Gradings.units():
		for cot: float in (UNIT_SLOPES if Gradings.is_unit(g) else ROCK_SLOPES):
			var s := _try(site, g, cot)
			if s == null:
				continue
			var c: float = Checks.cost(site, s).plan.total
			if c < best_cost:
				best_cost = c
				best = s
	return best


static func _try(site: Dictionary, g: Dictionary, cot: float) -> Section:
	var s := Section.new()
	s.seabed = float(site.seabed)
	s.cot = cot
	s.armour = g.id
	s.core = "quarry_run"
	s.rear = ""
	s.head = ""
	for st: Dictionary in site.storms:
		if Checks.armour(site, s, st).state != Checks.GOOD:
			return null
	# Underlayer: the first that fits the filter rule.
	s.under = ""
	for u: Dictionary in Gradings.rock():
		s.under = u.id
		if Checks.filter(s).state == Checks.GOOD:
			break
		s.under = ""
	if s.under == "":
		return null
	# Crest: high enough for the overtopping limit, wide enough for the road and three stones.
	var wl := float(site.water_level)
	var st := Site.worst(site)
	var need := Overtopping.freeboard_for(st.hs, st.tm, Overtopping.LIMITS[site.behind].q, s.cot, s.roughness())
	s.crest = ceilf((wl + maxf(need, 1.0)) * 2.0) / 2.0
	s.crest_width = maxf(3.0, ceilf(maxf(float(site.get("crest_road", 0.0)), 3.0 * s.armour_dn()) * 2.0) / 2.0)
	if Checks.overtopping(site, s).state != Checks.GOOD:
		return null
	# Toe: the cheapest grading and level that holds.
	var toe_best := INF
	var keep := ["", 0.0]
	var top := s.seabed + 1.0
	while top <= wl - 2.0:
		for t: Dictionary in Gradings.rock():
			s.toe = t.id
			s.toe_top = top
			if Checks.toe(site, s).state == Checks.GOOD:
				var c: float = s.tonnes().toe * float(t.price)
				if c < toe_best:
					toe_best = c
					keep = [t.id, top]
		top += 1.0
	if keep[0] == "":
		return null
	s.toe = keep[0]
	s.toe_top = keep[1]
	if Scour.on_sand(site):
		s.apron = Scour.apron_for(site, s)   # wide enough on the bed to line the scour hole
	# Harbour side: lighter stone if one holds, else the front's.
	var rock := Gradings.rock().duplicate()
	rock.reverse()   # lightest first
	for r: Dictionary in rock:
		s.rear = r.id
		if Checks.rear(site, s).state == Checks.GOOD and Gradings.m50(r) < Gradings.m50(g):
			break
		s.rear = ""
	if s.rear == "" and Checks.rear(site, s).state != Checks.GOOD:
		return null
	# Roundhead: interlocking units need a wide one (R = 3 Hs). Then the trunk's armour if it
	# holds, else the lightest heavier one of the same family.
	s.head_shape = "wide" if Roundhead.need_radius(site, s) > Roundhead.round_radius(site, s) else "round"
	if Checks.head(site, s).state != Checks.GOOD:
		var family: Array = Gradings.units().filter(func(u: Dictionary) -> bool: return u.kind == g.get("kind", "")) \
			if Gradings.is_unit(g) else rock
		var found := false
		for h: Dictionary in family:
			if Gradings.m50(h) <= Gradings.m50(g):
				continue
			s.head = h.id
			if Checks.head(site, s).state == Checks.GOOD:
				found = true
				break
		if not found:
			return null
	for r: Dictionary in Checks.run(site, s):
		if r.id not in ["cost", "entrance"] and r.state != Checks.GOOD:
			return null
	# Wide enough on top for the trucks that build the core.
	var all := {}
	for p: Dictionary in Plant.all():
		all[p.id] = int(p.max)
	for i in 30:
		var b := Build.new(site, s)
		for id: String in all:
			b.hire(id, all[id])
		if b.stuck().is_empty():
			return s
		s.crest_width += 0.5
	return null


## The shortest layout (length, angle) that keeps the quay calm and lets ships in: {length, angle}
## or {} when none is found. Solves the harbour for each try (slow: for tests and the finder).
static func layout(site: Dictionary, s: Section, angles := [-30.0, -20.0, -10.0, 0.0, 10.0]) -> Dictionary:
	var w := float(site.harbour.width)
	var length := roundf(w * 0.2 / 25.0) * 25.0
	while length <= w * 0.9:
		for a: float in angles:
			var t := site.duplicate(true)
			t.length = length
			t.angle = a
			if Checks.entrance(t, s).state != Checks.GOOD:
				continue
			var h := Harbour.new(t, s)
			h.solve()
			if Checks.quay(h).state == Checks.GOOD:
				return {length = length, angle = a, days = h.rough_days()}
		length += 25.0
	return {}
