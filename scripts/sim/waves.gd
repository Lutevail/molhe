class_name Waves
## An irregular sea from a JONSWAP spectrum (Rock Manual chapter 4) as a sum of linear wave
## components: surface height eta(x, t) anywhere in front of the breakwater. Plain numbers.

const G := 9.81
const GAMMA := 3.3           # peak enhancement, standard JONSWAP
const TP_PER_TM := 1.2       # peak period from the mean period for a JONSWAP sea


## JONSWAP spectral shape at frequency f (Hz) for peak fp, unscaled.
static func shape(f: float, fp: float) -> float:
	var sigma := 0.07 if f <= fp else 0.09
	var r := exp(-pow(f - fp, 2.0) / (2.0 * sigma * sigma * fp * fp))
	return pow(f, -5.0) * exp(-1.25 * pow(fp / f, 4.0)) * pow(GAMMA, r)


## Wavenumber k for angular frequency w in depth h: w^2 = g k tanh(k h) (Newton).
static func wavenumber(w: float, h: float) -> float:
	var k := w * w / G
	for i in 30:
		var t := tanh(k * h)
		var f := G * k * t - w * w
		var df := G * t + G * k * h * (1.0 - t * t)
		k -= f / df
	return k


## n components scaled so that Hm0 = 4 sqrt(m0) = hs. Random phases from the seed.
## Each: {a (m), k (1/m), w (rad/s), phase}.
static func components(hs: float, tp: float, depth: float, n := 32, wave_seed := 1) -> Array:
	var rng := RandomNumberGenerator.new()
	rng.seed = wave_seed
	var fp := 1.0 / tp
	var f0 := 0.6 * fp
	var df := (2.5 * fp - f0) / n
	var raw := []
	var m0 := 0.0
	for i in n:
		var f := f0 + (i + rng.randf()) * df   # jittered so the train does not repeat
		var s := shape(f, fp) * df
		raw.append([f, s])
		m0 += s
	var scale := pow(hs / 4.0, 2.0) / m0
	var out := []
	for r: Array in raw:
		var w: float = 2.0 * PI * r[0]
		out.append({a = sqrt(2.0 * r[1] * scale), k = wavenumber(w, depth), w = w,
			phase = rng.randf() * TAU})
	return out


static func eta(comps: Array, x: float, t: float) -> float:
	var e := 0.0
	for c: Dictionary in comps:
		e += c.a * cos(c.k * x - c.w * t + c.phase)
	return e


## Highest wave a depth can carry, as H/h, on a bed of slope m for waves of period t: Goda
## (1970), Eq 4.102, held to the 1.5 that single waves reach at most (Box 4.7).
static func breaker_index(depth: float, m: float, t: float) -> float:
	var lo := G * t * t / TAU
	var g := 0.17 * lo / depth * (1.0 - exp(-1.5 * PI * depth / lo * (1.0 + 15.0 * pow(m, 4.0 / 3.0))))
	return minf(g, 1.5)


## Highest wave before it is too steep and breaks anywhere: Miche (1944), Eq 4.100.
static func steepest(depth: float, length: float) -> float:
	return 0.14 * length * tanh(TAU * depth / length)


## eta at n points dx apart from x0, all at time t. Each component is turned by k dx from one
## point to the next (a rotation: four products) instead of taking a cosine per point.
static func profile(comps: Array, x0: float, dx: float, n: int, t: float) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	out.resize(n)
	for q: Dictionary in comps:
		var phase: float = q.k * x0 - q.w * t + q.phase
		var c: float = q.a * cos(phase)
		var s: float = q.a * sin(phase)
		var cd := cos(q.k * dx)
		var sd := sin(q.k * dx)
		for i in n:
			out[i] += c
			var next := c * cd - s * sd
			s = s * cd + c * sd
			c = next
	return out


## Wavenumber in depth h without iterating: Fenton and McKee (1990), within about 1.5 %.
static func wavenumber_fast(w: float, h: float) -> float:
	var k0 := w * w / G
	return k0 / pow(tanh(pow(k0 * h, 0.75)), 2.0 / 3.0)


## Linear shoaling over a bed that falls seaward of x_toe at slope m, the components being the
## waves at the toe (depth d_toe). For n points dx apart from x0: per component, the phase
## from x (the integral of the local k, so waves get longer in the deep) and the amplitude
## (energy flux kept: a sqrt(cg_toe / cg), so they are lower out there and grow coming in).
## {phase: [PackedFloat32Array], amp: [PackedFloat32Array]}, for profile_over.
static func over_bed(comps: Array, x0: float, dx: float, n: int, x_toe: float, d_toe: float, m: float) -> Dictionary:
	var phases := []
	var amps := []
	for q: Dictionary in comps:
		var w: float = q.w
		var k_toe: float = q.k
		var cg_toe := _cg(w, k_toe, d_toe)
		var ph := PackedFloat32Array()
		var am := PackedFloat32Array()
		ph.resize(n)
		am.resize(n)
		# From the toe out: phase = k_toe x_toe - (integral of k from x to x_toe).
		var x_prev := x_toe
		var k_prev := k_toe
		var acc := k_toe * x_toe
		for i in range(n - 1, -1, -1):
			var x := x0 + i * dx
			if x >= x_toe:
				ph[i] = k_toe * x
				am[i] = q.a
				continue
			var d := d_toe + m * (x_toe - x)
			var k := wavenumber_fast(w, d) * (k_toe / wavenumber_fast(w, d_toe))   # same as k_toe at the toe
			acc -= 0.5 * (k + k_prev) * (x_prev - x)
			ph[i] = acc
			am[i] = q.a * sqrt(cg_toe / _cg(w, k, d))
			x_prev = x
			k_prev = k
		phases.append(ph)
		amps.append(am)
	return {phase = phases, amp = amps}


## The components as they are at x over that bed, for eta(.., x, t) there (a model's edge).
static func at_point(comps: Array, x: float, x_toe: float, d_toe: float, m: float) -> Array:
	# The phase is summed up the bed in half-metre steps, as for the drawn sea; x is point 0.
	var terms := over_bed(comps, x, 0.5, maxi(ceili((x_toe - x) / 0.5), 0) + 1, x_toe, d_toe, m)
	var out := []
	for j in comps.size():
		var q: Dictionary = comps[j].duplicate()
		q.phase = float(q.phase) + (terms.phase[j] as PackedFloat32Array)[0] - float(q.k) * x
		q.a = (terms.amp[j] as PackedFloat32Array)[0]
		out.append(q)
	return out


## eta at the points of over_bed's terms at time t.
static func profile_over(comps: Array, terms: Dictionary, t: float) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	var phases: Array = terms.phase
	var amps: Array = terms.amp
	if phases.is_empty():
		return out
	var n: int = (phases[0] as PackedFloat32Array).size()
	out.resize(n)
	for j in comps.size():
		var q: Dictionary = comps[j]
		var ph: PackedFloat32Array = phases[j]
		var am: PackedFloat32Array = amps[j]
		var shift: float = q.phase - q.w * t
		for i in n:
			out[i] += am[i] * cos(ph[i] + shift)
	return out


## Group speed of a component in depth h.
static func _cg(w: float, k: float, h: float) -> float:
	var kh := minf(k * h, 20.0)
	return 0.5 * (w / k) * (1.0 + 2.0 * kh / sinh(2.0 * kh))


## Hm0 of the components (for tests): 4 sqrt(sum a^2 / 2).
static func hm0(comps: Array) -> float:
	var m0 := 0.0
	for c: Dictionary in comps:
		m0 += c.a * c.a / 2.0
	return 4.0 * sqrt(m0)
