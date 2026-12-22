class_name Build
extends RefCounted
## Building the breakwater, one day at a time (Rock Manual section 9.7.2). The length is cut
## into stretches; each has the same tasks, which must go down in order. Hired plant works
## when the sea lets it; storms wash out core and underlayer that nothing covers yet.
## Plain data: no nodes, nothing drawn.
##
## A task done to 0.4 in a stretch means it is finished over 40 % of the stretch's length.

const STRETCH := 25.0          # m, about
const BARGE_DRAUGHT := 3.0     # m: barges dump core up to this far below low water (section 9.7.2.3)
const MAX_DAYS := 1500
const FORECAST_DAYS := 5
const RUNUP_ROOM := 1.2        # land plant stops when Hs passes the platform's height above high water / this (game value)
const LAND_HS := [0.3, 2.5]    # ... between these
const HAUL_ROAD := 4.0         # m, least width for dump trucks (section 9.3.2)
const SHELTER := 0.2           # waves left behind the finished core (game value)
const EVERYDAY := 1.2         # m: loose stone goes down in seas like this and lies to their shape already (game value)
const WIDE := 1.8              # Dn85/Dn15 of quarry run: the widest range of Eq 5.181
const NARROW := 1.35           # ... of a standard grading (game value)
const CLEAR := 6.0             # euro per tonne to clear washed-out stone from the slope (game value)
const MIND := 100.0            # t: a day that takes less goes unremarked
const EPS := 1e-4

## Tasks in building order. "low" is under the level barges can reach, "high" above it.
const TASKS := ["core_low", "core_high", "under_low", "toe", "armour_low", "under_high",
	"armour_high", "rear", "wall"]
const NAMES := {core_low = "Core, under water", core_high = "Core, up to the road",
	under_low = "Underlayer, deep part", toe = "Toe", armour_low = "Armour, deep part",
	under_high = "Underlayer, top part", armour_high = "Armour, top part", rear = "Harbour-side armour",
	wall = "Crown wall"}
const NEEDS := {core_low = [], core_high = ["core_low"], under_low = ["core_low"], toe = ["core_low"],
	armour_low = ["under_low", "toe"], under_high = ["core_high", "under_low"],
	armour_high = ["armour_low", "under_high"], rear = ["under_high"], wall = ["armour_high", "rear"]}
const LAYER := {core_low = "core", core_high = "core", under_low = "under", under_high = "under",
	toe = "toe", armour_low = "armour", armour_high = "armour", rear = "rear", wall = "wall"}

var site: Dictionary
var sec: Section
var material_cost := 0.0     # euro: the whole supply plan
var n := 0                   # stretches
var stretch := STRETCH
var split := 0.0             # m CD, between the low and high tasks
var core_top := 0.0
var road := 0.0              # m, width of the core's crest
var qty := {}                # task -> tonnes per stretch
var far := {}                # task -> how far from the crane its farthest stone goes, m
var done := {}               # task -> PackedFloat32Array, 0..1 per stretch
var fleet := {}              # plant id -> how many are hired
var open_limit := 75.0       # m of core allowed to stand uncovered
var hold_core := false       # no more core until this is lifted (a storm is coming)
var started := false
var start_month := 3         # 0 = January
var day := 0
var waves := PackedFloat32Array()
var hire_cost := 0.0
var repair_cost := 0.0
var lost_t := 0.0
var idle_days := 0           # days when the sea stopped everything hired
var log: Array = []          # {day, text, bad}
var working := {}            # plant id -> [task, stretch] of the last day, for the view
var struck := []             # stretches damaged on the last day
var _rec := {core = PackedFloat32Array(), under = PackedFloat32Array()}
var _seed := 1
var _why := {}


func _init(site_: Dictionary, sec_: Section, qp := {}, seed_ := 1) -> void:
	site = site_.duplicate(true)     # built as drawn that day
	sec = sec_.duplicate_section()
	_seed = seed_
	material_cost = Supply.plan(site, sec, qp).total
	n = maxi(1, int(round(float(site.length) / STRETCH)))
	stretch = float(site.length) / n
	split = low_water() - BARGE_DRAUGHT
	_measure()
	for t: String in TASKS:
		var a := PackedFloat32Array()
		a.resize(n)
		if qty[t] <= 0.0:
			a.fill(1.0)      # nothing to do
		done[t] = a
	for k: String in _rec:
		var r := PackedFloat32Array()
		r.resize(n)
		_rec[k] = r
	set_start(start_month)


func set_start(month: int) -> void:
	start_month = posmod(month, 12)
	waves = Climate.series(site, Climate.first_day(start_month), MAX_DAYS + FORECAST_DAYS + 1, _seed)


func low_water() -> float:
	return float(site.water_level) - float(site.tide_range)


# ---------------------------------------------------------------- the section, cut into tasks

## Area of a trapezoid outline (Section.outline) between two levels.
static func band(o: PackedVector2Array, y0: float, y1: float) -> float:
	if o.is_empty():
		return 0.0
	y0 = clampf(y0, o[0].y, o[1].y)
	y1 = clampf(y1, o[0].y, o[1].y)
	return (width_at(o, y0) + width_at(o, y1)) / 2.0 * (y1 - y0)


static func width_at(o: PackedVector2Array, y: float) -> float:
	return rear_at(o, y) - front_at(o, y)


## Where the front / rear face of an outline is at level y.
static func front_at(o: PackedVector2Array, y: float) -> float:
	return remap(clampf(y, o[0].y, o[1].y), o[0].y, o[1].y, o[0].x, o[1].x)


static func rear_at(o: PackedVector2Array, y: float) -> float:
	return remap(clampf(y, o[3].y, o[2].y), o[3].y, o[2].y, o[3].x, o[2].x)


func outer_outline() -> PackedVector2Array:
	return sec.outline()


func under_outline() -> PackedVector2Array:
	return sec.outline(sec.armour_t(), sec.rear_t())


func core_outline() -> PackedVector2Array:
	return sec.outline(sec.armour_t() + sec.under_t(), sec.rear_t() + sec.under_t())


func _measure() -> void:
	var o := outer_outline()
	var u := under_outline()
	var c := core_outline()
	var t := sec.tonnes()
	var a := sec.areas()
	for k: String in TASKS:
		qty[k] = 0.0
		far[k] = 0.0
	if c.is_empty():
		return
	core_top = c[1].y
	road = c[2].x - c[1].x
	var share := func(inner: PackedVector2Array, outer: PackedVector2Array) -> float:
		var low := band(outer, sec.seabed, split) - band(inner, sec.seabed, split)
		var all := Section.area(outer) - Section.area(inner)
		return clampf(low / all, 0.0, 1.0) if all > 1e-6 else 0.0
	var core_share := band(c, sec.seabed, split) / Section.area(c)
	qty.core_low = t.core * core_share
	qty.core_high = t.core * (1.0 - core_share)
	if sec.under != "":
		var s: float = share.call(c, u)
		qty.under_low = t.under * s
		qty.under_high = t.under * (1.0 - s)
	# The front armour, without the lighter rear band when there is one.
	var arm_low := band(o, sec.seabed, split) - band(u, sec.seabed, split)
	if sec.rear != "":
		arm_low -= sec.rear_t() * sqrt(1.0 + Section.REAR_COT * Section.REAR_COT) * maxf(split - sec.seabed, 0.0)
	var arm_share := clampf(arm_low / maxf(a.armour, 1e-6), 0.0, 1.0)
	qty.armour_low = t.armour * arm_share
	qty.armour_high = t.armour * (1.0 - arm_share)
	qty.rear = t.rear
	qty.toe = t.toe
	qty.wall = sec.wall_volume() * Section.RHO_CONCRETE / 1000.0
	for k: String in qty:
		qty[k] *= stretch
	# A crane stands on the middle of the core's crest.
	var stand := (c[1].x + c[2].x) / 2.0
	var toe := sec.toe_outline()
	far.under_low = stand - u[0].x
	far.armour_low = stand - o[0].x
	far.toe = stand - (toe[0].x if toe.size() > 0 else 0.0)
	far.under_high = maxf(stand - front_at(u, split), rear_at(u, split) - stand)
	far.armour_high = stand - front_at(o, split)
	far.rear = o[3].x - stand
	if sec.rear == "":
		far.armour_low = maxf(far.armour_low, far.rear)


func material(task: String) -> Dictionary:
	if task == "wall":
		return WALL_CONCRETE
	return Gradings.find(sec.layer_ids()[LAYER[task]])


## The crown wall's concrete, as a material (price per tonne).
const WALL_CONCRETE := {id = "wall_concrete", name = "Concrete", mass = 0.0, nul = 0.0,
	bulk = Section.RHO_CONCRETE, price = CrownWall.PRICE / (Section.RHO_CONCRETE / 1000.0)}


## Highest waves land plant works in: its road is only so far above high water.
func land_limit() -> float:
	return clampf((core_top - float(site.water_level)) / RUNUP_ROOM, LAND_HS[0], LAND_HS[1])


# ---------------------------------------------------------------- who can do what

## "" when plant p can do this task, or the reason it can't. The section never changes while
## it is built, so each answer is worked out once.
func why_not(p: Dictionary, task: String) -> String:
	var key: String = p.id + "/" + task
	if not _why.has(key):
		_why[key] = _why_not(p, task)
	return _why[key]


func _why_not(p: Dictionary, task: String) -> String:
	if (task == "wall") != (p.kind == "pour"):
		return "only casts the crown wall" if p.kind == "pour" else "the concrete crew casts the wall"
	if task == "wall":
		return ""
	var g := material(task)
	var is_core := task.begins_with("core")
	match String(p.kind):
		"tip":
			if not is_core:
				return "only tips core"
			if road < HAUL_ROAD:
				return "the road on the core is %.1f m wide, trucks need %.0f m" % [road, HAUL_ROAD]
		"dump":
			if task != "core_low":
				return "only drops core under water"
		"side":
			if task not in ["core_low", "under_low", "toe", "armour_low"]:
				return "only works under water"
			if not is_core and (Gradings.is_unit(g) or float(g.nul) > Plant.SIDE_MAX):
				return "the stones are too heavy for it"
		"crane":
			if is_core:
				return "the trucks place the core"
			var m := float(g.mass) if Gradings.is_unit(g) else float(g.nul)
			# The farthest stone always goes in under water.
			var r := Plant.reach_with(p.mass, m, Gradings.density(g), true)
			if r < far[task]:
				return "reaches %.0f m with these stones, needs %.0f m" % [r, far[task]]
		"float":
			if is_core:
				return "too slow for core"
	return ""


## Highest waves p works in on a task.
func wave_limit(p: Dictionary, task: String) -> float:
	if Plant.on_land(p):
		return land_limit()
	var lim := float(p.hs_dump) if task.begins_with("core") else float(p.hs_place)
	return lim / SHELTER if task == "rear" else lim


## Tonnes a day p does on a task.
func rate(p: Dictionary, task: String) -> float:
	return float(p.rate) if p.has("rate") else Plant.crane_rate(p, material(task))


## Hired plant (ids) that can do a task.
func hired_for(task: String) -> Array:
	return fleet.keys().filter(func(id: String) -> bool:
		return int(fleet[id]) > 0 and why_not(Plant.find(id), task) == "")


## Tasks with work left that nothing hired can do.
func stuck() -> Array:
	return TASKS.filter(func(t: String) -> bool:
		return progress(t) < 1.0 - EPS and hired_for(t).is_empty())


# ---------------------------------------------------------------- state

func progress(task: String) -> float:
	var s := 0.0
	for v in done[task]:
		s += v
	return s / n


## Share of all tonnes in place.
func built() -> float:
	var have := 0.0
	var all := 0.0
	for t: String in TASKS:
		have += progress(t) * qty[t]
		all += qty[t]
	return have / maxf(all, 1e-6)


func finished() -> bool:
	return TASKS.all(func(t: String) -> bool: return progress(t) >= 1.0 - EPS)


func _is(task: String, i: int) -> bool:
	return done[task][i] >= 1.0 - EPS


## Stretches with core up and no armour over it yet.
func open_stretches() -> int:
	var c := 0
	for i in n:
		if done.core_high[i] > EPS and not _is("armour_high", i):
			c += 1
	return c


func open_metres() -> float:
	return open_stretches() * stretch


func spent() -> float:
	return material_cost * built() + hire_cost + repair_cost


## What it costs in the end if nothing else is lost and no more is hired.
func final_cost() -> float:
	return material_cost + hire_cost + repair_cost


func hire_per_day() -> float:
	var s := 0.0
	for id: String in fleet:
		s += float(Plant.find(id).hire) * int(fleet[id])
	return s


func date(d := -1) -> String:
	return Climate.date(Climate.first_day(start_month) + (day if d < 0 else d))


func hs_today() -> float:
	return waves[mini(day, waves.size() - 1)]


## The forecast for the next days: less sure the further ahead. Same day, same forecast.
func forecast() -> PackedFloat32Array:
	var out := PackedFloat32Array()
	for k in FORECAST_DAYS:
		var rng := RandomNumberGenerator.new()
		rng.seed = hash([_seed, day, k])
		out.append(waves[mini(day + k, waves.size() - 1)] * exp(Climate.FORECAST_ERROR * k * rng.randfn()))
	return out


## Hire (or send back) plant. Bringing one to site costs its mobilisation: what is hired
## before the start is only charged when work begins.
func hire(id: String, count: int) -> void:
	var p := Plant.find(id)
	count = clampi(count, 0, int(p.max))
	if started:
		hire_cost += maxi(count - int(fleet.get(id, 0)), 0) * float(p.mob)
	fleet[id] = count


func begin() -> void:
	if started:
		return
	started = true
	for id: String in fleet:
		hire_cost += int(fleet[id]) * float(Plant.find(id).mob)


## The day the client wants it finished by.
func deadline() -> int:
	return int(round(float(site.build_months) * 365.0 / 12.0))


func total_tonnes() -> float:
	var s := 0.0
	for t: String in qty:
		s += qty[t] * n
	return s


## The worst day in the forecast for the work as it stands now: {ahead, hs, tonnes};
## tonnes 0 when nothing would wash out.
func threat() -> Dictionary:
	var out := {ahead = 0, hs = 0.0, tonnes = 0.0}
	var f := forecast()
	for k in range(1, f.size()):
		var t := storm(f[k], false)
		if t > out.tonnes:
			out = {ahead = k, hs = f[k], tonnes = t}
	return out


# ---------------------------------------------------------------- one day

func step() -> void:
	if finished() or day >= MAX_DAYS:
		return
	begin()
	var hs := hs_today()
	hire_cost += hire_per_day()
	struck = []
	working = {}
	var t := storm(hs, true)
	if t >= MIND:
		log.append({day = day, bad = true, text = "Waves of %.1f m washed out %s." % [hs, words(t)]})
	var any := false
	for p: Dictionary in Plant.all():
		for k in int(fleet.get(p.id, 0)):
			if _work(p, hs):
				any = true
	if not any and hire_per_day() > 0.0:
		idle_days += 1
	day += 1
	if finished():
		log.append({day = day, bad = false, text = "The last stone is in place."})


## Loose stone in tonnes, in words.
static func words(t: float) -> String:
	return "%.1f thousand tonnes" % (t / 1000.0) if t >= 1000.0 else "%.0f tonnes" % t


func _work(p: Dictionary, hs: float) -> bool:
	var left := 1.0     # of the day
	var worked := false
	for guard in 50:
		var job := _next_job(p, hs)
		if job.is_empty() or left < 1e-3:
			break
		var task: String = job[0]
		var i: int = job[1]
		var per_day := rate(p, task)
		var missing: float = (1.0 - done[task][i]) * qty[task]
		var t := minf(missing, left * per_day)
		left -= t / per_day
		_place(task, i, t)
		if not worked:
			working[p.id] = job
		worked = true
	return worked


func _place(task: String, i: int, t: float) -> void:
	var a: PackedFloat32Array = done[task]
	var gap := 1.0 - a[i]
	var add: float = t / qty[task]
	a[i] = 1.0 if add >= gap - EPS else a[i] + add
	done[task] = a
	# Refilling a washed-out face makes it whole, and open to the next storm, again.
	var layer: String = {core_high = "core", under_high = "under"}.get(task, "")
	if layer != "":
		var r: PackedFloat32Array = _rec[layer]
		r[i] *= clampf(1.0 - add / maxf(gap, EPS), 0.0, 1.0)
		_rec[layer] = r


## The first thing p can do now: nearest the shore first. [] when there is nothing.
func _next_job(p: Dictionary, hs: float) -> Array:
	var tasks := TASKS.filter(func(t: String) -> bool:
		return why_not(p, t) == "" and hs <= wave_limit(p, t))
	if tasks.is_empty():
		return []
	var land := Plant.on_land(p)
	var room := not hold_core and open_metres() < open_limit - 1e-3
	for i in n:
		for t: String in tasks:
			if _is(t, i) or not _ready(t, i):
				continue
			if t == "core_high" and done.core_high[i] <= EPS and not room:
				continue     # enough core stands open already
			if land:
				# Trucks and cranes drive out along the core.
				if t.begins_with("core") and i > 0 and not _is("core_high", i - 1):
					continue
				if t == "core_low" and not room:
					continue
				if not t.begins_with("core") and not _is("core_high", i):
					continue
			return [t, i]
	return []


## True when p has a job it could do today if only the sea were calmer.
func weather_bound(p: Dictionary, hs: float) -> bool:
	return not _next_job(p, 0.0).is_empty() and _next_job(p, hs).is_empty()


func _ready(task: String, i: int) -> bool:
	return (NEEDS[task] as Array).all(func(need: String) -> bool: return _is(need, i))


# ---------------------------------------------------------------- storms on unfinished work

## How far a loose slope is cut back (m): Hall and Kao (1991), Eq 5.177 for 3000 waves, with
## Eq 5.178 for other numbers of waves. Fitted for Hs/(delta Dn50) 2 to 5; no movement below
## 1.5 (Table 5.45). Bare core in a storm lies above 5: then it is an extrapolation.
static func recession(hs: float, dn: float, waves_n: float, grading: float) -> float:
	var ns := hs / (Stability.delta() * dn)
	if ns < 1.5:
		return 0.0
	var r := -12.4 + 0.39 * pow(ns, 2.5) + 8.95 * grading - 1.27 * grading * grading
	return maxf(r, 0.0) * dn * maxf(1.0 + 0.111 * log(waves_n / 3000.0), 0.0)


## Section area (m2) gone when a face is cut back by rec: a wedge from one wave height under
## low water up to the top (a simplification: the manual gives the cut-back, not the volume).
func _wedge(rec: float, hs: float, o: PackedVector2Array) -> float:
	var bottom := maxf(low_water() - hs, split)
	var top := o[1].y
	return minf(0.5 * rec * maxf(top - bottom, 0.0), band(o, bottom, top))


## A day of waves on the work as it stands: tonnes washed out. With apply false nothing
## changes: the answer to "what if these waves came now?".
func storm(hs: float, apply: bool) -> float:
	var c := core_outline()
	if c.is_empty():
		return 0.0
	var tm := Climate.period(site.climate, hs)
	var waves_n := 86400.0 / tm
	var total := 0.0
	var u := under_outline()
	var under_dn := sec.under_dn()
	var cut := {core = recession(hs, Gradings.dn50(material("core_high")), waves_n, WIDE) \
			if Gradings.m50(material("core_high")) > 0.0 else INF,   # sand: all of it goes
		under = recession(hs, under_dn, waves_n, NARROW) if sec.under != "" else 0.0}
	if cut.core == INF:
		cut.core = 1000.0 if hs > 0.5 else 0.0
	var next := {core = "under_high" if sec.under != "" else "armour_high", under = "armour_high"}
	for layer: String in ["core", "under"]:
		var task := layer + "_high"
		if qty[task] <= 0.0 or cut[layer] <= 0.0:
			continue
		var shape := c if layer == "core" else u
		var dn := under_dn if layer == "under" else Gradings.dn50(material(task))
		var settled := recession(EVERYDAY, dn, 86400.0 / Climate.period(site.climate, EVERYDAY),
			NARROW if layer == "under" else WIDE) if dn > 0.0 else 0.0
		# Tonnes per m2 of section over one stretch, from the task's own totals.
		var rho := float(material(task).get("bulk", Stability.RHO_ROCK * (1.0 - Section.POROSITY))) / 1000.0
		for i in n:
			var bare: float = done[task][i] - done[next[layer]][i]
			var before := maxf(_rec[layer][i], settled)
			if bare <= EPS or cut[layer] <= before:
				continue
			var t := minf((_wedge(cut[layer], hs, shape) - _wedge(before, hs, shape)) * rho * stretch,
				qty[task]) * bare
			if t < 1.0:
				continue
			total += t
			if apply:
				_lose(task, i, t)
				var r: PackedFloat32Array = _rec[layer]
				r[i] = cut[layer]
				_rec[layer] = r
	total += _armour_storm(hs, tm, apply)
	return total


## Finished armour takes the damage its design says (start of damage and up; less is ignored).
func _armour_storm(hs: float, tm: float, apply: bool) -> float:
	var r := Checks.armour(site, sec, {name = "day", hs = hs, tm = tm, hours = 24.0, sd_max = 2.0})
	var floor_ := 0.5 if sec.concrete() else 2.0 * (1.0 - Section.POROSITY)
	if float(r.lost) < floor_:
		return 0.0
	var dn := sec.armour_dn()
	var t := minf(float(r.lost) * dn * dn * Gradings.density(sec.armour_g()) / 1000.0 * stretch, qty.armour_high)
	var total := 0.0
	for i in n:
		var a: float = done.armour_high[i]
		if a > EPS:
			total += t * a
			if apply:
				_lose("armour_high", i, t * a)
	return total


func _lose(task: String, i: int, t: float) -> void:
	var a: PackedFloat32Array = done[task]
	a[i] = maxf(a[i] - t / qty[task], 0.0)
	done[task] = a
	lost_t += t
	repair_cost += t * (float(material(task).get("price", 0.0)) + CLEAR)
	if i not in struck:
		struck.append(i)
