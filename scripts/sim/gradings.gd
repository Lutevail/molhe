class_name Gradings
## Rock gradings, core materials and concrete armour units from data/gradings.json, loaded once.

static var _rock: Array = []
static var _cores: Array = []
static var _units: Array = []


static func _load() -> void:
	if not _rock.is_empty():
		return
	var d: Variant = JSON.parse_string(FileAccess.get_file_as_string("res://data/gradings.json"))
	if d is Dictionary:
		_rock = d.get("gradings", [])
		_cores = d.get("cores", [])
		_units = d.get("units", [])


## Rock gradings, heaviest first.
static func rock() -> Array:
	_load()
	return _rock


static func cores() -> Array:
	_load()
	return _cores


static func units() -> Array:
	_load()
	return _units


static func find(id: String) -> Dictionary:
	_load()
	for g: Dictionary in _rock + _cores + _units:
		if g.id == id:
			return g
	return {}


static func is_unit(g: Dictionary) -> bool:
	return g.has("kind")


## Mass density of the material itself (kg/m3): rock, or the unit's concrete.
static func density(g: Dictionary) -> float:
	return float(g.get("density", Stability.RHO_ROCK))


## The M50 used for design checks: a unit's mass; for rock the lowest M50 that still meets the
## standard (Table 3.6, column c), so a check that passes holds for any delivery.
static func m50(g: Dictionary) -> float:
	if is_unit(g):
		return float(g.mass)
	return float(g.get("m50min", g.get("m50", 0.0)))


static func dn50(g: Dictionary) -> float:
	return Stability.dn50(m50(g), density(g))


## Relative buoyant density of the material in sea water.
static func delta(g: Dictionary) -> float:
	return Stability.delta(density(g))
