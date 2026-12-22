class_name Units
## Stability of concrete armour units (Rock Manual section 5.2.2.3). Plain numbers.

# Two-layer cubes: damage numbers Nod (Table 5.33).
const CUBE_START := 0.5
const CUBE_MID := 1.0
const CUBE_FAIL := 2.0

# Single-layer interlocking units: no damage up to Hs/(delta Dn) 3.7 (Eq 5.159), failure from
# 4.1 (Eq 5.160); designed at 2.7 on the trunk, non-breaking waves (Table 5.35), a safety
# factor of about 1.5 because start of damage and failure lie so close together.
const LOCK_DESIGN := 2.7
const LOCK_START := 3.7
const LOCK_FAIL := 4.1


## Two-layer cubes, Eq 5.152: Hs/(delta Dn) = (6.7 Nod^0.4 / N^0.3 + 1.0) s_om^-0.1.
static func cube_ns(nod: float, n: int, som: float) -> float:
	return (6.7 * pow(nod, 0.4) / pow(float(n), 0.3) + 1.0) * pow(som, -0.1)


## Eq 5.152 solved for Nod: units displaced per Dn-wide strip of the slope.
static func cube_nod(ns: float, n: int, som: float) -> float:
	var x := ns * pow(som, 0.1) - 1.0
	if x <= 0.0:
		return 0.0
	return pow(x * pow(float(n), 0.3) / 6.7, 2.5)


## Units an interlocking layer loses per Dn-wide strip: none below start of damage; once past
## it the layer unravels quickly (start and failure are close, Eqs 5.159 / 5.160).
static func lock_lost(ns: float) -> float:
	if ns < LOCK_START:
		return 0.0
	if ns < LOCK_FAIL:
		return 1.0
	return 5.0
