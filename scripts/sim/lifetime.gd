class_name Lifetime
extends RefCounted
## The breakwater's working life: storms drawn from the site's extremes, damage that builds up
## from one storm to the next (Box 5.18, Van der Meer), water over the crest, repairs, and the
## score at the end. Plain numbers, no nodes.
##
## Storms: the brief's storms give Hs for their return periods; in between and beyond,
## Hs(T) = A + B ln T (an exponential tail of the storm peaks, chapter 4 extreme statistics).
## RATE storms a year come above the threshold that makes that line true, each at a random
## point of the tide. Their period follows the brief's steepness, their length its hours.

const RATE := 4.0            # storms a year counted (game value)
const LEAST_HS := 0.5        # storms under this are not counted
const BREAK_HS := 0.55       # depth limit at the toe: Hs at most this share of the depth (Box 4.7: 0.5 to 0.6)


## The depth limit on the site's bed: 0.5 on 1:100 and flatter, rising to 0.6 on 1:20 and
## steeper (Box 4.7's range; a steeper foreshore lets higher waves reach the toe, as in Goda's
## breaker index). Game reading; BREAK_HS on 1:33.
static func break_hs(site: Dictionary) -> float:
	return clampf(0.5 + 2.5 * (Overtopping.foreshore(site) - 0.01), 0.5, 0.6)
const REPAIR_PRICE := 2.5    # repair stone costs this many times its market price: placed among the old (game value)
const MOBILISE := 150000.0   # euro to bring a crane and barge back for a repair (game value)
const EMERGENCY := 2.0       # a breach is repaired at once, at this many times the price (game value)
const OVER_OK := 2           # storms over the overtopping limit the "safe" star allows in a life (game value)
const SAFE_RISK := 0.1       # "safe": breached in at most this share of lives (game value)
const OVERSIZE := 0.3        # "elegant": the design storm still does this share of the damage allowed (game value)
const CREST_SPARE := 1.0     # "elegant": crest no more than this above what overtopping needs, m (game value)

## When to repair: at the start of damage, at intermediate damage, or only when it breaks.
const POLICIES := ["start", "intermediate", "never"]

var site: Dictionary
var sec: Section
var policy := "intermediate"
var years := 50
var storms := []    # {t (years), hs, tm, hours, level, sd, sd_head, q, over, repair, cost, failed}
var sd := 0.0       # trunk damage now (Sd, or Nod / units lost per strip for concrete)
var sd_head := 0.0
var repairs := 0.0  # euro
var failures := 0
var overtopped := 0
var biggest := {}
var scour := 0.0    # depth of the hole at the toe now, m (sandy beds; Scour)
var slipped := 0.0  # how far the hole has undermined the armour's foot, m
var slips := 0      # storms that made the foot slip

var _rng := RandomNumberGenerator.new()
var _a := 0.0
var _b := 0.0
var _levels := {}


func _init(site_: Dictionary, sec_: Section, policy_ := "intermediate", seed_ := 1) -> void:
	site = site_
	sec = sec_.duplicate_section()
	policy = policy_
	years = int(site.get("design_life", 50))
	_rng.seed = seed_
	_fit()
	_levels = levels(sec)


## Damage levels for the armour: {start, intermediate, failure}.
static func levels(s: Section) -> Dictionary:
	var g := s.armour_g()
	if Gradings.is_unit(g):
		if g.kind == "cube":
			return {start = Units.CUBE_START, intermediate = Units.CUBE_MID, failure = Units.CUBE_FAIL}
		return {start = 1.0, intermediate = 1.0, failure = 5.0}
	var lv := Stability.damage_levels(s.cot)
	return {start = lv.start, intermediate = lv.lo, failure = lv.failure}


## A and B of Hs(T) = A + B ln T through the brief's storms ("every" years).
func _fit() -> void:
	var st: Array = site.storms.duplicate()
	st.sort_custom(func(x: Dictionary, y: Dictionary) -> bool: return float(x.every) < float(y.every))
	var lo: Dictionary = st[0]
	var hi: Dictionary = st[-1]
	if st.size() == 1 or float(hi.every) == float(lo.every):
		_b = 0.15 * float(hi.hs)
	else:
		_b = (float(hi.hs) - float(lo.hs)) / log(float(hi.every) / float(lo.every))
	_a = float(hi.hs) - _b * log(float(hi.every))


## Hs that comes once in t years on average.
func hs_for(t: float) -> float:
	return _a + _b * log(t)


## Return period of a storm of hs, years.
func every(hs: float) -> float:
	return exp((hs - _a) / _b)


## Between the brief's storms by Hs (held at the ends): steepness, hours, and in shallow water
## the H2%/Hs and Tm-1,0/Tm the wave model gave.
func _like(hs: float, key: String, fallback: float) -> float:
	var st: Array = site.storms.duplicate()
	st.sort_custom(func(x: Dictionary, y: Dictionary) -> bool: return float(x.hs) < float(y.hs))
	var val := func(s: Dictionary) -> float:
		match key:
			"steep": return Stability.steepness(s.hs, s.tm)
			"tm10": return float(s.get("tm10", float(s.tm) * Overtopping.TM10_PER_TM)) / float(s.tm)
			_: return float(s.get(key, fallback))
	if hs <= float(st[0].hs):
		return val.call(st[0])
	for i in st.size() - 1:
		if hs <= float(st[i + 1].hs):
			var f := (hs - float(st[i].hs)) / (float(st[i + 1].hs) - float(st[i].hs))
			return lerpf(val.call(st[i]), val.call(st[i + 1]), f)
	return val.call(st[-1])


## One storm, drawn: {t, hs, tm, hours, level, (h2, tm10)}.
func draw(t: float) -> Dictionary:
	var u := hs_for(1.0 / RATE)
	var hs := u + _b * -log(1.0 - _rng.randf())
	var level: float = float(site.water_level) - float(site.tide_range) * _rng.randf()
	hs = minf(hs, break_hs(site) * (level - sec.seabed))
	var s := _like(hs, "steep", 0.04)
	var tm := sqrt(TAU * hs / (Stability.G * s))
	var out := {t = t, hs = hs, tm = tm, hours = _like(hs, "hours", 6.0), level = level,
		name = "storm", sd_max = 1e9}
	if site.storms[0].has("h2"):
		out.h2 = _like(hs, "h2", 1.4)
		out.tm10 = tm * _like(hs, "tm10", Overtopping.TM10_PER_TM)
	return out


## The whole life, storm by storm.
func run() -> void:
	var t := 0.0
	while true:
		t += -log(1.0 - _rng.randf()) / RATE
		if t >= years:
			break
		var st := draw(t)
		if st.hs < LEAST_HS:
			continue
		step(st)


## One storm on the breakwater as it stands now.
func step(st: Dictionary) -> void:
	var n := Stability.waves(st.hours, st.tm)
	sd = grow(sd, n, func(k: int) -> float: return trunk_damage(st, k))
	sd_head = grow(sd_head, n, func(k: int) -> float: return Checks.head_damage(sec, st, k))
	# Scour: the hole only deepens (sand settling back in between storms isn't counted); once
	# deeper than the toe lines, the armour's foot slips into it.
	st.slip = false
	if Scour.on_sand(site):
		scour = maxf(scour, Scour.hole(site, sec, st, float(st.level)).depth)
		var under := scour - Scour.covered(sec)
		if under > slipped + 1e-6:
			sd += Scour.slip(sec, under) - Scour.slip(sec, slipped)
			slipped = under
			slips += 1
			st.slip = true
	st.scour = scour
	st.sd = sd
	st.sd_head = sd_head
	var lim: float = Overtopping.LIMITS[site.behind].q
	st.q = Overtopping.section_q(sec, st.hs, st.tm, float(st.level))
	st.over = st.q > lim
	if st.over:
		overtopped += 1
	st.failed = sd >= _levels.failure or sd_head >= _levels.failure
	st.repair = false
	st.cost = 0.0
	var at: float = {start = _levels.start, intermediate = _levels.intermediate, never = INF}[policy]
	if st.failed:
		failures += 1
		_repair(st, EMERGENCY)
	elif sd >= at or sd_head >= at:
		_repair(st, 1.0)
	if biggest.is_empty() or st.hs > biggest.hs:
		biggest = st
	storms.append(st)


## Damage after n more waves of a storm, on top of the damage there already: the waves that
## storm would need to do the damage already done, plus its own (Box 5.18). Up to N_MAX waves
## in all: the slope has then reached its equilibrium (Table 5.24).
static func grow(now: float, n: int, f: Callable) -> float:
	var lo := 0
	var hi := Stability.N_MAX
	if f.call(hi) <= now:
		return now
	while hi - lo > 1:
		var mid := (lo + hi) / 2
		if f.call(mid) < now:
			lo = mid
		else:
			hi = mid
	return maxf(now, f.call(mini(hi + n, Stability.N_MAX)))


## Trunk damage after k waves of a storm.
func trunk_damage(st: Dictionary, k: int) -> float:
	var g := sec.armour_g()
	if not Gradings.is_unit(g):
		return Checks.rock_damage(st, k, sec.armour_dn(), sec)
	var ns := float(st.hs) / (Gradings.delta(g) * sec.armour_dn())
	if g.kind == "cube":
		return Units.cube_nod(ns, k, Stability.steepness(st.hs, st.tm))
	return Units.lock_lost(ns)


## Put the lost armour back: tonnes lost on the trunk and the head, at the repair price.
func _repair(st: Dictionary, factor: float) -> void:
	var t := lost_tonnes(sd, sec.armour_g(), float(site.length) - Section.HEAD_LEN) \
		+ lost_tonnes(sd_head, sec.head_g(), Section.HEAD_LEN * Roundhead.area_factor(site, sec))
	var c := (MOBILISE + t * float(sec.armour_g().get("price", 100)) * REPAIR_PRICE) * factor
	st.repair = true
	st.cost = c
	st.tonnes = t
	repairs += c
	sd = 0.0
	sd_head = 0.0
	if slipped > 0.0:   # the slipped foot is rebuilt on stone dumped in the hole
		scour = 0.0
		slipped = 0.0


## Tonnes of armour lost along metres of breakwater at damage d. Rock: Sd = eroded area / Dn50^2
## (Eq 5.129); units: Nod units per Dn-wide strip.
static func lost_tonnes(d: float, g: Dictionary, metres: float) -> float:
	var dn := Gradings.dn50(g)
	var per_m := d * dn * dn * Gradings.density(g) / 1000.0
	if not Gradings.is_unit(g):
		per_m *= 1.0 - Section.POROSITY
	return per_m * maxf(metres, 0.0)


## Chance that a storm of return period t years comes at least once in life years (Table 2.4).
static func chance(t: float, life: float) -> float:
	return 1.0 - pow(1.0 - 1.0 / t, life)


## Share of many lives with at least one breach, and their mean repair bill:
## {breach, repairs} (lives drawn from seeds 1000 on, so every design meets the same weather).
static func risk(site: Dictionary, s: Section, policy_: String, lives := 60) -> Dictionary:
	var breached := 0
	var cost := 0.0
	var over := 0.0
	for i in lives:
		var l := Lifetime.new(site, s, policy_, 1000 + i)
		l.run()
		breached += int(l.failures > 0)
		cost += l.repairs
		over += l.overtopped
	return {breach = float(breached) / lives, repairs = cost / lives, over = over / lives}


## The score of a design, judged on many lives (risk()), not on the one watched: chapter 10's
## life-cycle cost is the building plus the repairs to expect. build_cost: what the building
## really cost (or the design's estimate). {safe, cheap, elegant, stars, total, why: [3 lines]}
func score(build_cost: float, r: Dictionary) -> Dictionary:
	var total := build_cost + float(r.repairs)
	var budget: float = site.get("budget", 0.0)
	var safe: bool = r.breach <= SAFE_RISK and r.over <= OVER_OK
	var cheap := budget <= 0.0 or total <= budget
	var st := Site.worst(site)
	# Oversized is the design's choice: judged on the standard's stones, not the ones delivered.
	var delivered := sec.stones
	sec.stones = {}
	var d := trunk_damage(st, Stability.waves(st.hours, st.tm))
	sec.stones = delivered
	var lim: float = Overtopping.LIMITS[site.behind].q
	var need_rc := Overtopping.freeboard_for(st.hs, st.tm, lim, sec.cot, sec.roughness(), Overtopping.wall_factor(sec, st.hs))
	var spare := sec.top() - float(site.water_level) - need_rc
	var g := sec.armour_g()
	var heavy: bool
	if Gradings.is_unit(g) and g.kind != "cube":
		heavy = float(st.hs) / (Gradings.delta(g) * sec.armour_dn()) < 0.8 * Units.LOCK_DESIGN
	else:
		heavy = d < OVERSIZE * (Units.CUBE_MID if Gradings.is_unit(g) else float(st.sd_max))
	var elegant := not heavy and spare <= CREST_SPARE
	var why := [
		"Breached in %.0f %% of %d-year lives (%.0f %% allowed); too much water over the crest %.1f times a life (%d allowed)." % [
			r.breach * 100.0, years, SAFE_RISK * 100.0, r.over, OVER_OK],
		"Building %s and repairs %s to expect: %s, budget %s." % [Checks.money(build_cost),
			Checks.money(r.repairs), Checks.money(total), Checks.money(budget)],
		"Nothing oversized." if elegant else ("The armour is heavier than it needs to be." if heavy
			else "The crest is %.1f m higher than it needs to be." % spare),
	]
	return {safe = safe, cheap = cheap, elegant = elegant,
		stars = int(safe) + int(cheap) + int(elegant), total = total, why = why}
