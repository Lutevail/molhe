class_name Site
## The brief for one place, from data/sites.json.

static var _all: Array = []


static func all() -> Array:
	if _all.is_empty():
		var d: Variant = JSON.parse_string(FileAccess.get_file_as_string("res://data/sites.json"))
		if d is Dictionary:
			_all = d.get("sites", [])
	return _all


static func find(id: String) -> Dictionary:
	for s: Dictionary in all():
		if s.id == id:
			return s
	return {}


## Water depth at the toe at the design water level.
static func depth(site: Dictionary) -> float:
	return float(site.water_level) - float(site.seabed)


## The storm with the highest waves: it sets the overtopping and toe checks.
static func worst(site: Dictionary) -> Dictionary:
	var w: Dictionary = site.storms[0]
	for s: Dictionary in site.storms:
		if float(s.hs) > float(w.hs):
			w = s
	return w
