class_name HarbourPage
extends VBoxContainer
## The Harbour page: the breakwater's length and angle, and how calm that leaves the quay.
## The waves are worked out on other threads a moment after the last change.

signal layout_changed          # site.length or site.angle is new
signal solved                  # result is ready

const WAIT := 0.12             # s without changes before working it out
const LENGTHS := [150.0, 500.0, 25.0]
const ANGLES := [-35.0, 30.0, 5.0]
const BENDS := [-30.0, 75.0, 5.0]     # degrees the line turns from root to head (game limits)
const SEAS := [0.5, 5.0, 0.5]

var site: Dictionary
var sec: Section
var result: Harbour            # for the layout as it is now, or null while unknown
var view: HarbourView
var engineer := false

var _running: Harbour
var _wait := -1.0
var _hero: Label
var _sub: Label
var _length: Label
var _angle: Label
var _bend: Label
var _hs: Label
var _facts: VBoxContainer


func setup(site_: Dictionary, sec_: Section) -> void:
	site = site_
	sec = sec_
	add_theme_constant_override("separation", 0)
	view = HarbourView.new()
	view.size_flags_vertical = Control.SIZE_EXPAND_FILL
	add_child(view)
	view.setup(site, sec)
	view.head_moved.connect(set_layout)
	add_child(_panel())
	_wait = 0.0


func _exit_tree() -> void:
	if _running != null:
		_running.cancel()


static func angle_words(a: float) -> String:
	if absf(a) < 0.5:
		return "straight out"
	return "%d degrees %s" % [int(absf(a)), "towards the harbour" if a < 0.0 else "out to sea"]


static func bend_words(b: float) -> String:
	if absf(b) < 0.5:
		return "straight"
	return "%d degrees %s" % [int(absf(b)), "towards the harbour" if b > 0.0 else "out to sea"]


## bend = NAN keeps the current curve.
func set_layout(length: float, angle: float, bend := NAN) -> void:
	# From a short stub to most of the way across the map.
	var longest := maxf(LENGTHS[1], floorf(float(site.harbour.width) * 0.85 / LENGTHS[2]) * LENGTHS[2])
	length = clampf(snappedf(length, LENGTHS[2]), minf(LENGTHS[0], float(site.harbour.width) * 0.25), longest)
	angle = clampf(snappedf(angle, ANGLES[2]), ANGLES[0], ANGLES[1])
	bend = Plan.bend(site) if is_nan(bend) else clampf(snappedf(bend, BENDS[2]), BENDS[0], BENDS[1])
	if length == float(site.length) and angle == float(site.angle) and bend == Plan.bend(site):
		return
	# The whole line has to stay on the map and off the back shore.
	var t := {length = length, angle = angle, bend = bend}
	for p in Plan.line(t, 25.0):
		if p.x > float(site.harbour.width) - Harbour.CELL * 2.0 or p.y > Harbour.shore_y(site, p.x) - 30.0 \
				or p.y < -float(site.harbour.sea) + 30.0 or p.x < -1.0:
			return
	site.length = length
	site.angle = angle
	site.bend = bend
	_stale()
	view.rebuild()
	layout_changed.emit()


## On opening the page: a section that is now much wider or narrower at the water line
## changes the harbour too.
func open() -> void:
	view.rebuild()
	var h := result if result != null else _running
	if h == null or absf(h.front + h.rear - Harbour.front_width(site, sec) - Harbour.rear_width(site, sec)) > Harbour.CELL \
			or absf(Harbour.reflection(site, sec) - h.wall) > 0.05 \
			or absf(h.head_l - Roundhead.lee(site, sec)) > Harbour.CELL \
			or absf(h.head_f - (Roundhead.round_radius(site, sec) if sec.head_cot > 0.0 else h.front)) > Harbour.CELL:
		_stale()
	refresh([])


func _stale() -> void:
	result = null
	if _running != null:
		_running.cancel()
		_running = null
	_wait = WAIT


func _process(delta: float) -> void:
	if _wait >= 0.0:
		_wait -= delta
		if _wait < 0.0:
			_running = Harbour.new(site, sec)
			_running.start()
	elif _running != null and _running.done():
		result = _running
		_running = null
		view.show_field(result)
		solved.emit()
	view.busy = 1.0 if result != null else (_running.progress() if _running != null else 0.0)


# ---------------------------------------------------------------- the panel

func _panel() -> Control:
	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", Palette.panel_box(Palette.PANEL, 20))
	panel.custom_minimum_size.y = 270
	var cols := HBoxContainer.new()
	cols.add_theme_constant_override("separation", 40)
	panel.add_child(cols)
	var left := BuildPage.col(cols, 380)
	_hero = BuildPage.label("", 22)
	_hero.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	left.add_child(_hero)
	_sub = BuildPage.muted()
	left.add_child(_sub)
	var mid := BuildPage.col(cols, 430)
	mid.add_child(BuildPage.label("Breakwater", 17))
	_length = _row(mid, "Length", func(d: int) -> void: set_layout(float(site.length) + d * LENGTHS[2], site.angle))
	_angle = _row(mid, "Direction", func(d: int) -> void: set_layout(site.length, float(site.angle) + d * ANGLES[2]))
	_bend = _row(mid, "Curve", func(d: int) -> void: set_layout(site.length, site.angle, Plan.bend(site) + d * BENDS[2]))
	mid.add_child(BuildPage.muted_text("Or drag the blue square at its head."))
	mid.add_child(BuildPage.label("Sea on the map", 17))
	_hs = _row(mid, "Waves outside", func(d: int) -> void:
		view.hs = clampf(view.hs + d * SEAS[2], SEAS[0], SEAS[1])
		refresh([]))
	var right := BuildPage.col(cols, 0)
	right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right.add_child(BuildPage.label("Checks", 17))
	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	right.add_child(scroll)
	_facts = VBoxContainer.new()
	_facts.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_facts.add_theme_constant_override("separation", 10)
	scroll.add_child(_facts)
	return panel


func _row(parent: Container, name_: String, act: Callable) -> Label:
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 8)
	var l := BuildPage.label(name_)
	l.custom_minimum_size.x = 120
	h.add_child(l)
	parent.add_child(h)
	return BuildPage.step_buttons(h, 230, act).count


## rows: the check rows for this page, made by the desk; [] keeps the ones there.
func refresh(rows: Array) -> void:
	_length.text = "%d m" % int(site.length)
	_angle.text = angle_words(float(site.angle))
	_bend.text = bend_words(Plan.bend(site))
	_hs.text = "%.1f m" % view.hs
	if result == null:
		_hero.text = "Working out the waves"
		_sub.text = "How much of the sea gets past the breakwater to the quay."
	else:
		var days := result.rough_days()
		_hero.text = "Quay calm %d days a year" % int(365.0 - days)
		_sub.text = "Ships work there in waves under %s m. With %.1f m outside it gets %.1f m; it is too rough when the sea outside passes %.1f m." % [
			String.num(float(site.harbour.quay_limit), 1), view.hs, view.hs * result.quay_kd, result.hs_limit()]
	if rows.is_empty():
		return
	for c in _facts.get_children():
		c.queue_free()
	for r: Control in rows:
		_facts.add_child(r)
