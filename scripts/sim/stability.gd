class_name Stability
## Armour stability of rock slopes (Rock Manual, CIRIA C683, section 5.2.2). Plain numbers in
## and out, no nodes: the tests and a later 3D view use this unchanged.

const G := 9.81
const RHO_ROCK := 2650.0    # kg/m3
const RHO_SEA := 1025.0     # kg/m3
const N_MAX := 7500         # Table 5.24: after this many waves the armour is in equilibrium

# Van der Meer deep water (Eqs 5.136, 5.137), average values; Box 5.14's 5 % values: 5.5 / 0.87.
const C_PL := 6.2
const C_S := 1.0
const C_PL_5 := 5.5
const C_S_5 := 0.87

## Table 5.23, double armour layer: cot(slope) -> [start of damage, intermediate lo, hi, failure].
const DAMAGE_LEVELS := {
	1.5: [2.0, 3.0, 5.0, 8.0],
	2.0: [2.0, 4.0, 6.0, 8.0],
	3.0: [2.0, 6.0, 9.0, 12.0],
	4.0: [3.0, 8.0, 12.0, 17.0],
	6.0: [3.0, 8.0, 12.0, 17.0],
}

## Table 5.46, toe protection: ht/h -> Hs / (delta Dn50), for low damage (Nod about 0.5 to 2).
const TOE := [[0.5, 3.3], [0.6, 4.5], [0.7, 5.4], [0.8, 6.5]]


static func delta(rho_rock := RHO_ROCK, rho_water := RHO_SEA) -> float:
	return rho_rock / rho_water - 1.0


static func dn50(m50_kg: float, rho_rock := RHO_ROCK) -> float:
	return pow(m50_kg / rho_rock, 1.0 / 3.0)


static func m50(dn50_m: float, rho_rock := RHO_ROCK) -> float:
	return rho_rock * dn50_m * dn50_m * dn50_m


## Number of waves in a storm (Box 5.13, step 3), capped at N_MAX.
static func waves(hours: float, tm: float) -> int:
	return mini(int(round(hours * 3600.0 / tm)), N_MAX)


## Wave steepness s_om and surf similarity xi_m (Eq 5.2), on the mean period Tm.
static func steepness(hs: float, tm: float) -> float:
	return 2.0 * PI * hs / (G * tm * tm)


static func xi(hs: float, tm: float, cot: float) -> float:
	return (1.0 / cot) / sqrt(steepness(hs, tm))


## Transition between plunging and surging (Eq 5.138).
static func xi_cr(cot: float, p: float, c_pl := C_PL, c_s := C_S) -> float:
	return pow(c_pl / c_s * pow(p, 0.31) * sqrt(1.0 / cot), 1.0 / (p + 0.5))


## True when the waves plunge (Eq 5.136 applies). Slopes gentler than 1:4 always use 5.136 (Box 5.13 step 5).
static func plunging(hs: float, tm: float, cot: float, p: float, c_pl := C_PL, c_s := C_S) -> bool:
	return cot >= 4.0 or xi(hs, tm, cot) < xi_cr(cot, p, c_pl, c_s)


## Stability number Hs/(delta Dn50) that gives damage sd after n waves (Eqs 5.136 / 5.137).
## Under 1000 waves damage grows linearly with N: use N_eq = N^2/1000 (note under Table 5.23).
static func ns(hs: float, tm: float, n: int, sd: float, cot: float, p: float,
		c_pl := C_PL, c_s := C_S) -> float:
	var nn := float(mini(n, N_MAX))
	if nn < 1000.0:
		nn = nn * nn / 1000.0
	var x := xi(hs, tm, cot)
	var dmg := pow(sd / sqrt(nn), 0.2)
	if plunging(hs, tm, cot, p, c_pl, c_s):
		return c_pl * pow(p, 0.18) * dmg / sqrt(x)
	return c_s * pow(p, -0.13) * dmg * sqrt(cot) * pow(x, p)


## Least Dn50 (m) that keeps the damage at sd or less.
static func dn50_needed(hs: float, tm: float, n: int, sd: float, cot: float, p: float,
		dlt := delta(), c_pl := C_PL, c_s := C_S) -> float:
	return hs / (dlt * ns(hs, tm, n, sd, cot, p, c_pl, c_s))


## Damage Sd an armour of nominal size dn (m) takes in one storm: Eqs 5.136 / 5.137 solved for Sd.
## Under 1000 waves: the damage for 1000 waves, scaled by N/1000 (note under Table 5.23).
static func damage(hs: float, tm: float, n: int, dn: float, cot: float, p: float,
		dlt := delta(), c_pl := C_PL, c_s := C_S) -> float:
	var nn := float(mini(n, N_MAX))
	var scale := 1.0
	if nn < 1000.0:
		scale = nn / 1000.0
		nn = 1000.0
	var x := xi(hs, tm, cot)
	var stab := hs / (dlt * dn)
	var base: float   # the stability number for Sd/sqrt(N) = 1
	if plunging(hs, tm, cot, p, c_pl, c_s):
		base = c_pl * pow(p, 0.18) / sqrt(x)
	else:
		base = c_s * pow(p, -0.13) * sqrt(cot) * pow(x, p)
	return pow(stab / base, 5.0) * sqrt(nn) * scale


## Van Gent et al (2004), shallow foreshores (Eqs 5.139 / 5.140): damage Sd from Hs and H2%
## at the toe and the spectral period Tm-1,0. Same transition as deep water (Eq 5.138), with
## xi on Tm-1,0. Valid for 1:2 to 1:4 and under 3000 waves (Table 5.26).
const C_PL_SHALLOW := 8.4
const C_S_SHALLOW := 1.3


static func damage_shallow(hs: float, h2: float, tm10: float, n: int, dn: float, cot: float,
		p: float, dlt := delta()) -> float:
	var nn := float(maxi(n, 1))
	var x := (1.0 / cot) / sqrt(TAU * hs / (G * tm10 * tm10))
	var stab := hs / (dlt * dn)
	var base: float   # Hs/(delta Dn50) for (Sd/sqrt(N))^0.2 = 1
	if x < xi_cr(cot, p, C_PL_SHALLOW, C_S_SHALLOW):
		base = C_PL_SHALLOW * pow(p, 0.18) * (hs / h2) * pow(x, -0.5)
	else:
		base = C_S_SHALLOW * pow(p, -0.13) * (hs / h2) * sqrt(cot) * pow(x, p)
	return pow(stab / base, 5.0) * sqrt(nn)


## Roundheads (Section 5.2.2.13): the head needs a lower stability number than the trunk.
## Table 5.52a, Hudson KD for armourstone, non-breaking waves: trunk 4.0; head 3.2 (1:1.5),
## 2.8 (1:2), 2.3 (1:3). Ns goes with KD^(1/3), so the head's stones act as if their Dn50
## were this share of their own. Gentler than 1:3: held at the 1:3 value.
static func head_share(cot: float) -> float:
	var kd: float
	if cot <= 1.5:
		kd = 3.2
	elif cot <= 2.0:
		kd = lerpf(3.2, 2.8, (cot - 1.5) / 0.5)
	elif cot <= 3.0:
		kd = lerpf(2.8, 2.3, cot - 2.0)
	else:
		kd = 2.3
	return pow(kd / 4.0, 1.0 / 3.0)


## Hudson with damage (Eq 5.135): Hs/(delta Dn50) = 0.7 (KD cot)^(1/3) Sd^0.15.
## KD = 4 on a permeable core, 1 on an impermeable one.
static func ns_hudson(cot: float, sd: float, kd := 4.0) -> float:
	return 0.7 * pow(kd * cot, 1.0 / 3.0) * pow(sd, 0.15)


## Table 5.23 for any slope: linear between the listed slopes, clamped at the ends.
## Returns {start, lo, hi, failure}.
static func damage_levels(cot: float) -> Dictionary:
	var keys: Array = DAMAGE_LEVELS.keys()
	keys.sort()
	var row: Array = DAMAGE_LEVELS[keys[0]]
	if cot >= keys[-1]:
		row = DAMAGE_LEVELS[keys[-1]]
	else:
		for i in keys.size() - 1:
			var a: float = keys[i]
			var b: float = keys[i + 1]
			if cot >= a and cot <= b:
				var t := (cot - a) / (b - a)
				row = []
				for j in 4:
					row.append(lerpf(DAMAGE_LEVELS[a][j], DAMAGE_LEVELS[b][j], t))
				break
	return {start = row[0], lo = row[1], hi = row[2], failure = row[3]}


## Table 5.46: the toe's stability number for ht/h (water over the toe / water at the bed).
## Below 0.5 the table does not apply (returns 0: the toe then needs armour-sized stone).
static func ns_toe(ht_over_h: float) -> float:
	if ht_over_h < TOE[0][0]:
		return 0.0
	if ht_over_h >= TOE[-1][0]:
		return TOE[-1][1]
	for i in TOE.size() - 1:
		if ht_over_h <= TOE[i + 1][0]:
			var t: float = (ht_over_h - TOE[i][0]) / (TOE[i + 1][0] - TOE[i][0])
			return lerpf(TOE[i][1], TOE[i + 1][1], t)
	return TOE[-1][1]
