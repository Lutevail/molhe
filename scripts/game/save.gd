class_name Save
## The player's progress: per site the best stars and the design left on the desk, plus a few
## settings. One JSON file: data/molhe_save.json next to the exported game, else the user folder.

static var data := {}
static var path_override := ""   # tests write somewhere else


static func path() -> String:
	if path_override != "":
		return path_override
	if OS.has_feature("template"):
		return OS.get_executable_path().get_base_dir().path_join("data/molhe_save.json")
	return ProjectSettings.globalize_path("user://molhe_save.json")


static func load_all() -> void:
	data = {sites = {}, settings = {}}
	if not FileAccess.file_exists(path()):
		return
	var d: Variant = JSON.parse_string(FileAccess.get_file_as_string(path()))
	if d is Dictionary:
		data.sites = d.get("sites", {}) if d.get("sites") is Dictionary else {}
		data.settings = d.get("settings", {}) if d.get("settings") is Dictionary else {}


static func write() -> void:
	DirAccess.make_dir_recursive_absolute(path().get_base_dir())
	var f := FileAccess.open(path(), FileAccess.WRITE)
	if f != null:
		f.store_string(JSON.stringify(data, "\t"))


static func site(id: String) -> Dictionary:
	if data.is_empty():
		load_all()
	if not data.sites.has(id):
		data.sites[id] = {}
	return data.sites[id]


static func setting(key: String, fallback: Variant) -> Variant:
	if data.is_empty():
		load_all()
	return data.settings.get(key, fallback)


static func set_setting(key: String, value: Variant) -> void:
	if data.is_empty():
		load_all()
	data.settings[key] = value
	write()


## Stars kept for a site: the best of each star over every scored, built breakwater.
static func stars(id: String) -> Array:
	var s := site(id)
	var b: Array = s.get("best", [false, false, false])
	return b


static func record(id: String, score: Dictionary) -> void:
	if not score.get("built", false):
		return
	var s := site(id)
	var b: Array = s.get("best", [false, false, false]).duplicate()
	b[0] = b[0] or score.safe
	b[1] = b[1] or score.cheap
	b[2] = b[2] or score.elegant
	s.best = b
	s.done = true
	write()


## The design, layout and quarry plan left on the desk.
static func keep_design(id: String, sec: Section, site_: Dictionary, qp: Dictionary) -> void:
	var s := site(id)
	var f := {}
	for k: String in Section.FIELDS:
		f[k] = sec.get(k)
	s.design = f
	s.layout = {length = float(site_.length), angle = float(site_.get("angle", 0.0)), bend = Plan.bend(site_)}
	s.qp = qp.duplicate()
	write()


## A site is open once the one before it has been built and scored (the first is always open).
static func is_open(index: int) -> bool:
	if index <= 0:
		return true
	var prev: Dictionary = Site.all()[index - 1]
	return site(prev.id).get("done", false)
