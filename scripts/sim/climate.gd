class_name Climate
## The site's everyday sea: one significant wave height per day, lognormal around a seasonal
## median (high in January, low in July), each day partly remembering the last, so rough
## weather comes in spells. An invented climate per site; plain numbers.

const MEMORY := 0.6          # correlation from one day to the next (game value)
const FORECAST_ERROR := 0.07 # spread of a forecast per day ahead (game value)
const DAYS_IN := [31, 28, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31]
const MONTHS := ["January", "February", "March", "April", "May", "June", "July", "August",
	"September", "October", "November", "December"]


## Median daily Hs on day-of-year d (0-364).
static func median(c: Dictionary, d: float) -> float:
	var k := (1.0 + cos(TAU * (d - 15.0) / 365.0)) / 2.0
	return lerpf(c.summer, c.winter, k)


## Mean period going with a wave height (constant steepness).
static func period(c: Dictionary, hs: float) -> float:
	return float(c.get("tm_at_1m", 4.5)) * sqrt(maxf(hs, 0.05))


## Day of the year on the first of a month (0 = January).
static func first_day(month: int) -> int:
	var d := 0
	for i in month:
		d += DAYS_IN[i]
	return d


## "14 March" for a day of the year.
static func date(day_of_year: int) -> String:
	var d := posmod(day_of_year, 365)
	var m := 0
	while d >= DAYS_IN[m]:
		d -= DAYS_IN[m]
		m += 1
	return "%d %s" % [d + 1, MONTHS[m]]


## Daily Hs for `days` days from day-of-year `start`; never more than the depth can carry.
static func series(site: Dictionary, start: int, days: int, seed_: int) -> PackedFloat32Array:
	var c: Dictionary = site.climate
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_
	var top := 0.6 * Site.depth(site)
	var out := PackedFloat32Array()
	var z := rng.randfn()
	for i in days:
		out.append(minf(median(c, start + i) * exp(float(c.sigma) * z), top))
		z = MEMORY * z + sqrt(1.0 - MEMORY * MEMORY) * rng.randfn()
	return out


## Share of days in a year with waves of hs or more (for tests and return periods).
static func exceedance(c: Dictionary, hs: float) -> float:
	# A smooth yearly cycle: evenly spaced samples converge so fast that 24 do for 365.
	var s := 0.0
	for i in 24:
		s += _upper(log(hs / median(c, i * 365.0 / 24.0)) / float(c.sigma))
	return s / 24.0


## The normal distribution's upper tail (Abramowitz and Stegun 26.2.17).
static func _upper(z: float) -> float:
	if z < 0.0:
		return 1.0 - _upper(-z)
	var t := 1.0 / (1.0 + 0.2316419 * z)
	return exp(-z * z / 2.0) / sqrt(TAU) * t * (0.319381530 + t * (-0.356563782
		+ t * (1.781477937 + t * (-1.821255978 + t * 1.330274429))))
