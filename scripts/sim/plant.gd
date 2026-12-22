class_name Plant
## Construction plant from data/plant.json, and what each machine can do (Rock Manual
## chapter 9). Plain numbers.

const GRAB_SHARE := 0.3      # a grab weighs 30 % of the crane's largest payload (section 9.7.2.2)
const SIDE_MAX := 3000.0     # kg: heaviest stone a side stone dumper handles (1-3 t, section 9.7.2.3)
const TRAY := 5000.0         # kg of smaller stone moved in one lift (game value)
const UNIT_PACE := 0.7       # concrete units go down slower than rock (game value)

static var _all: Array = []


static func all() -> Array:
	if _all.is_empty():
		var d: Variant = JSON.parse_string(FileAccess.get_file_as_string("res://data/plant.json"))
		if d is Dictionary:
			_all = d.get("plant", [])
	return _all


static func find(id: String) -> Dictionary:
	for p: Dictionary in all():
		if p.id == id:
			return p
	return {}


## Works from the breakwater itself.
static func on_land(p: Dictionary) -> bool:
	return p.kind in ["tip", "crane", "pour"]


## Table 9.5, crawler cranes: longest reach (m) and hoist moment (tonne-metres) from the mass (t).
static func reach(mass: float) -> float:
	return 5.2 * pow(mass, 0.4)


static func moment(mass: float) -> float:
	return 0.4 * pow(mass, 1.31)


## How far out (m) a crane can place a stone of m kg: its reach, or less when the stone and
## the grab are too heavy that far out. Stones held under water weigh less (Figure 9.57).
static func reach_with(mass: float, m: float, rho: float, wet: bool) -> float:
	var load_t := m / 1000.0
	var hook := load_t * (1.0 - Stability.RHO_SEA / rho if wet else 1.0) \
		+ load_t * GRAB_SHARE / (1.0 - GRAB_SHARE)
	return minf(reach(mass), moment(mass) / hook)


## Tonnes a day a crane places of a material.
static func crane_rate(p: Dictionary, g: Dictionary) -> float:
	var m := Gradings.m50(g)
	if Gradings.is_unit(g):
		return float(p.lifts) * UNIT_PACE * m / 1000.0
	return float(p.lifts) * maxf(m, TRAY) / 1000.0
