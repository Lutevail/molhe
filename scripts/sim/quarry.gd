class_name Quarry
## What a blast gives (Rock Manual section 3.9): the Kuz-Ram model sets the blasted block size
## distribution from the rock and the blast design, a Rosin-Rammler curve describes it, and the
## blasted rock is sorted into the piles the design needs. Plain numbers.

const ANFO_DENSITY := 850.0     # kg/m3 in the hole
const HOLES_PER_BLAST := 150    # game value: a large production blast
const DRILL_DEVIATION := 0.25   # m, standard deviation of drilling accuracy W
const SUBDRILL := 1.0           # m drilled below the bench floor
const STEMMING_PER_BURDEN := 0.8   # unloaded hole top, as a share of the burden
const BOTTOM_SHARE := 0.3       # bottom charge as a share of the hole's charge
const FINES := 1.0              # kg: below this it is fines, not quarry run

## A blast design the player can change; levels the game allows for each.
const DEFAULT := {diameter = 115.0, burden = 3.5, spacing = 4.5, bench = 15.0, charge = 0.35, blasts = 0,
	sort = "standard"}
## How the piles are sorted: "standard" (EN 13383, Table 3.6: a pile whose stones would come out
## lighter than the grading's lowest M50 leaves its lightest ones out, one that would come out
## heavier than its highest M50 its heaviest, until its M50 lies in the range) or "limits"
## (everything between NLL and NUL goes in: more stone, but a lighter pile than the standard's).
const SORTS := ["standard", "limits"]
const LIMITS := {diameter = [76.0, 165.0, 5.0], burden = [2.0, 7.0, 0.25], spacing = [2.0, 9.0, 0.25],
	bench = [8.0, 20.0, 1.0], charge = [0.15, 0.8, 0.025], blasts = [0, 60, 1]}


## Rosin-Rammler (Eq 3.12): mass fraction passing (lighter than) m.
static func passing(m: float, m50: float, n: float) -> float:
	if m <= 0.0:
		return 0.0
	return 1.0 - exp(-0.693 * pow(m / m50, n))


## Eq 3.13: the mass with fraction y passing.
static func mass_at(y: float, m50: float, n: float) -> float:
	return m50 * pow(-log(1.0 - minf(y, 1.0 - 1e-12)) / 0.693, 1.0 / n)


## The M50 of the stones a pile [lo, hi] gets from a blast: the mass with half the pile's tonnes
## lighter, on the blast's own curve (between the limits the curve's shape decides it: a fine
## blast fills a pile mostly from its light end).
static func pile_m50(m50: float, n: float, lo: float, hi: float) -> float:
	return mass_at((passing(lo, m50, n) + passing(hi, m50, n)) / 2.0, m50, n)


## Gamma function (Lanczos, g = 7), for Spathis's correction.
static func gamma(x: float) -> float:
	if x < 0.5:
		return PI / (sin(PI * x) * gamma(1.0 - x))
	var c := [0.99999999999980993, 676.5203681218851, -1259.1392167224028, 771.32342877765313,
		-176.61502916214059, 12.507343278686905, -0.13857109526572012, 9.9843695780195716e-6,
		1.5056327351493116e-7]
	x -= 1.0
	var a: float = c[0]
	var t := x + 7.5
	for i in range(1, 9):
		a += c[i] / (x + i)
	return sqrt(TAU) * pow(t, x + 0.5) * exp(-t) * a


## One blast design on a rock: Kuz-Ram (Eqs 3.71, 3.72). Returns the blasted block size
## distribution {db50 (m, sieve), n_rrd, m50 (kg), n_rrm, charge_kg, charge_length, volume,
## tonnes (per blast), ok, problem}.
static func blast(rock: Dictionary, b: Dictionary) -> Dictionary:
	var a_rock: float = rock.get("factor", 11.0)
	var rho: float = rock.get("density", Stability.RHO_ROCK)
	var e: float = rock.get("explosive", 100.0)   # relative mass strength, ANFO = 100
	var d: float = b.diameter
	var burden: float = b.burden
	var spacing: float = b.spacing
	var h: float = b.bench
	var vol := burden * spacing * h                # rock broken per hole, m3
	var q: float = b.charge * vol                  # kg per hole
	var per_m := ANFO_DENSITY * PI * pow(d / 1000.0, 2.0) / 4.0
	var length := q / per_m                        # charge column, m
	var room := h + SUBDRILL - STEMMING_PER_BURDEN * burden
	var out := {volume = vol, charge_kg = q, charge_length = length,
		tonnes = vol * rho / 1000.0 * HOLES_PER_BLAST, ok = true, problem = ""}
	if length > room:
		out.ok = false
		out.problem = "The charge doesn't fit in the hole: wider holes or less explosive"
		length = room
	if burden > 0.157 * d * 0.9:
		out.ok = false
		out.problem = "The burden is too large for this hole size"
	# Eq 3.71: Kuznetsov's size, metres (the equation's cm / 100).
	var x := a_rock / 100.0 * pow(vol / q, 0.8) * pow(q, 0.167) * pow(e / 115.0, -0.633)
	# Eq 3.72: Cunningham's uniformity index.
	var bcl := BOTTOM_SHARE * length
	var ccl := length - bcl
	var n := (2.2 - 14.0 * burden / d) * sqrt((1.0 + spacing / burden) / 2.0) \
		* (1.0 - DRILL_DEVIATION / burden) * pow(absf(bcl - ccl) / length + 0.1, 0.1) \
		* minf(length / h, 1.0)
	n = maxf(n, 0.3)
	# Spathis (2004): Kuznetsov's size is the mean, not the median; for low n the median is
	# much smaller (1.8 times for n = 0.8).
	var db50 := x * pow(log(2.0), 1.0 / n) / gamma(1.0 + 1.0 / n)
	out.mean = x
	out.db50 = db50
	out.n_rrd = n
	out.n_rrm = n / 3.0                                 # nRRD = 3 nRRM (section 3.4.3.3)
	out.m50 = rho * pow(0.84 * db50, 3.0)               # Dn = 0.84 D
	return out


## The piles a blast is sorted into: each rock grading the design uses, heaviest first (a
## stone goes to the first pile whose range [NLL, NUL] holds it), then quarry run for the core.
## With a blast b and sort "standard", each grading's range is narrowed until its M50 meets
## the standard (SORTS); the sizes left out go to spare. [{id, lo, hi}]
static func piles(sec: Section, b := {}, sort := "standard") -> Array:
	var out := _piles(sec)
	if b.is_empty() or sort != "standard":
		return out
	var m50: float = b.m50
	var n: float = b.n_rrm
	for p: Dictionary in out:
		var g := Gradings.find(p.id)
		if not g.has("m50min"):
			continue   # the core: no M50 to meet
		var lo := passing(p.lo, m50, n)
		var hi := passing(p.hi, m50, n)
		var least := passing(float(g.m50min), m50, n)
		var most := passing(float(g.m50max), m50, n)
		if (lo + hi) / 2.0 < least:
			p.lo = mass_at(2.0 * least - hi, m50, n) if 2.0 * least - hi < hi else p.hi   # all too light: empty
		elif (lo + hi) / 2.0 > most:
			p.hi = mass_at(maxf(2.0 * most - lo, lo), m50, n)
	return out


static func _piles(sec: Section) -> Array:
	var ids := []
	for id: String in [sec.head, sec.armour, sec.rear, sec.toe, sec.under]:
		var g := Gradings.find(id)
		if id != "" and not Gradings.is_unit(g) and id not in ids:
			ids.append(id)
	ids.sort_custom(func(a: String, b: String) -> bool:
		return float(Gradings.find(a).nll) > float(Gradings.find(b).nll))
	var out := []
	for id: String in ids:
		var g := Gradings.find(id)
		out.append({id = id, lo = float(g.nll), hi = float(g.nul)})
	var core_g := Gradings.find(sec.core)
	if core_g.has("nll"):
		out.append({id = sec.core, lo = float(core_g.nll), hi = float(core_g.nul)})
	return out


## Mass fractions of one blast per pile, plus "fines" (under 1 kg) and "spare" (sizes no pile
## takes: between the piles, and oversize). Sums to 1.
static func split(m50: float, n: float, pile_list: Array) -> Dictionary:
	var out := {fines = passing(FINES, m50, n), spare = 0.0}
	for p: Dictionary in pile_list:
		out[p.id] = 0.0
	# Between two neighbouring limits every stone goes to the same pile, so each stretch of
	# the curve is one subtraction.
	var cuts := [FINES]
	for p: Dictionary in pile_list:
		for m: float in [p.lo, p.hi]:
			if m > FINES and m not in cuts:
				cuts.append(m)
	cuts.sort()
	for i in cuts.size():
		var last := i == cuts.size() - 1
		var share := (1.0 if last else passing(cuts[i + 1], m50, n)) - passing(cuts[i], m50, n)
		var to := "spare"
		if not last:
			for p: Dictionary in pile_list:
				if cuts[i] >= p.lo and cuts[i] < p.hi:
					to = p.id
					break
		out[to] += share
	return out
