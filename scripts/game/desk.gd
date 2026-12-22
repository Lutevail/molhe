class_name Desk
extends Control
## The design desk. Four pages: Harbour (HarbourPage: length and direction, waves at the quay),
## Design (the cross-section, its controls and checks), Quarry (the blast design, its yield
## curve and where every tonne comes from) and Build (BuildPage).
## Command line (renders and tests): -- engineer  design=good  storm=N (test storm N at once)
## brief=off  page=harbour|quarry|build  length=N  angle=N  hs=N  blasts=N  hire.<plant>=N  month=N  open=N  days=N  seed=N  sec.<field>=<value>

signal leave

const PAGES := ["harbour", "design", "quarry", "build", "lifetime", "drawings"]
const ABOUT := [
	"Design rubble-mound breakwaters, build them and watch them face storms.",
	"The rules and numbers come from the Rock Manual: The use of rock in hydraulic engineering, 2nd edition (CIRIA C683, CUR, CETMEF, 2007). Switch on the Engineer view to see which equation each check uses.",
	"Sites, prices, plant and some rules are game values, marked as such in the code. This is a game and a study aid, not a design tool.",
	"Made with the Godot Engine (MIT licence).",
]
const HOW := [
	"Harbour: set how long the breakwater is and where it points, so the quay is calm and ships can get in.",
	"Design: shape its cross-section with the controls or by dragging the blue squares, until every check is green. Send it a storm to see.",
	"Quarry: plan the blasts so the quarry makes the stone you need.",
	"Build: hire the plant and build it before the deadline, minding the forecast.",
	"Lifetime: watch fifty years of storms and choose when to repair. Up to three stars: safe, cheap and not overbuilt.",
	"Keys 1 to 6 open the steps, Ctrl+Z undoes, Space plays and pauses, E shows the engineer's numbers and W their whiteboard, every check worked out. H folds the controls away for a bigger drawing.",
]
## What each design row means, in plain words (tooltips).
const ROW_TIPS := {
	"Front slope": "How steep the sea side is: 1 up for this many along. Gentler slopes need lighter stone but more of it.",
	"Crest level": "Height of the top above the datum. Higher means less water over the top, but more stone.",
	"Crest width": "Width of the top. The road and the cranes need room on it.",
	"Armour": "The big outer stones or concrete units that take the waves.",
	"Harbour side": "The stones on the calm side, hit only by water coming over the top.",
	"Underlayer": "The layer under the armour. Its stones must be big enough not to wash out through the gaps.",
	"Core": "The cheap quarry run inside.",
	"Roundhead": "The end of the breakwater, where waves wrap round and hit hardest.",
	"Toe": "The stones at the foot of the front slope that hold the armour up.",
	"Toe level": "Height of the top of the toe. Deeper toes are safer from the waves.",
	"Scour apron": "On sand the waves dig a hole at the foot. A toe laid wider on the bed rolls into the hole and lines it; too narrow and the armour slips in.",
	"Sorting": "To the standard: the lightest stones of a pile are left out until it weighs what the grading promises. Limits only: more stone from each blast, but lighter.",
	"Head shape": "Round: the front slope turned round the end. Wide: a bigger circle bulging to the harbour side, which interlocking units need to lock together.",
	"Head slope": "A gentler slope round the head lets lighter stone hold, but the head spreads out and narrows the way in.",
	"Crown wall": "A concrete wall cast on the crest: it stops water coming over with less stone, but the waves push on it.",
	"Wall width": "Width of the wall's base. A wider, heavier wall slides and tips less, but leaves less armour in front.",
}

var site_id := "brando"
var site: Dictionary
var sec := Section.new()
var qp := Quarry.DEFAULT.duplicate()   # the quarry plan
var engineer := false
var page := "design"

var view: SectionView
var qview: QuarryView
var builder: BuildPage
var harbour: HarbourPage
var lifer: LifetimePage
var drawings: DrawingsPage
var board: WhiteboardPage   # Engineer view only: page "whiteboard", not one of the numbered steps
var _place: Label
var _panel: Control      # the Design and Quarry pages' controls
var _tabs := {}          # page -> StepTab
var _next: Button        # "Next: ..." to the following step
var _undo := []          # earlier states of the design and layout (snapshot())
var _redo := []
var _last := {}
var _last_at := 0
var _quarry_box: VBoxContainer
var _checks_col: VBoxContainer
var _piles_col: VBoxContainer
var _piles: VBoxContainer
var _blast_info: Label
var _hero: Label
var _hero_icon: StatusIcon
var _hero_sub: Label
var _rows := {}          # key -> value Label (steppers)
var _options := {}       # key -> OptionButton
var _checks: VBoxContainer
var _design_box: VBoxContainer
var _eng: CheckButton
var _storm_box: VBoxContainer
var _fold: Button
## The Design and Quarry controls folded away, leaving the verdict line: more room for the
## drawing (key H; kept between sessions).
var folded := false
var _overlay: PanelContainer
var _placing := false


func _ready() -> void:
	theme = Palette.theme()
	var args := OS.get_cmdline_user_args()
	for a in args:
		if a.begins_with("site="):
			site_id = a.get_slice("=", 1)
	site = Site.find(site_id).duplicate(true)   # its length and angle are the player's
	_start_design()
	engineer = "engineer" in args or bool(Save.setting("engineer", false))
	folded = "folded" in args or (bool(Save.setting("folded", false)) and not leave.get_connections().is_empty())
	if "design=good" in args:
		_good_design()
	for a in args:   # renders: sec.armour=LOCK8 sec.cot=1.5
		if a.begins_with("sec."):
			var kv := a.trim_prefix("sec.").split("=")
			var v: Variant = sec.get(kv[0])
			sec.set(kv[0], float(kv[1]) if v is float else kv[1])

	var bg := ColorRect.new()
	bg.color = Palette.BG
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(bg)
	var root := VBoxContainer.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.add_theme_constant_override("separation", 0)
	add_child(root)
	root.add_child(_top_bar())
	# A true-scale section is about six times wider than tall: it gets the full width, the
	# panel goes under it.
	view = SectionView.new()
	view.size_flags_vertical = Control.SIZE_EXPAND_FILL
	view.engineer = engineer
	root.add_child(view)
	view.setup(sec, site)
	view.changed.connect(_refresh)
	view.storm_done.connect(_storm_done)
	qview = QuarryView.new()
	qview.size_flags_vertical = Control.SIZE_EXPAND_FILL
	qview.visible = false
	root.add_child(qview)

	harbour = HarbourPage.new()
	harbour.size_flags_vertical = Control.SIZE_EXPAND_FILL
	harbour.visible = false
	for a in args:
		if a.begins_with("length=") or a.begins_with("angle=") or a.begins_with("bend="):
			site[a.get_slice("=", 0)] = float(a.get_slice("=", 1))
	harbour.setup(site, sec)
	harbour.layout_changed.connect(_refresh)
	harbour.solved.connect(_refresh)
	root.add_child(harbour)
	_panel = _bottom_panel()
	root.add_child(_panel)
	builder = BuildPage.new()
	builder.size_flags_vertical = Control.SIZE_EXPAND_FILL
	builder.visible = false
	builder.engineer = engineer
	builder.setup(site)
	root.add_child(builder)
	lifer = LifetimePage.new()
	lifer.size_flags_vertical = Control.SIZE_EXPAND_FILL
	lifer.visible = false
	lifer.engineer = engineer
	lifer.setup(site)
	lifer.scored.connect(func(s: Dictionary) -> void:
		if not leave.get_connections().is_empty():
			Save.record(site_id, s))
	root.add_child(lifer)
	drawings = DrawingsPage.new()
	drawings.size_flags_vertical = Control.SIZE_EXPAND_FILL
	drawings.visible = false
	drawings.setup()
	root.add_child(drawings)
	board = WhiteboardPage.new()
	board.size_flags_vertical = Control.SIZE_EXPAND_FILL
	board.visible = false
	root.add_child(board)
	for a in args:
		if a.begins_with("blasts="):
			qp.blasts = int(a.get_slice("=", 1))
	_set_folded(folded)
	_refresh()

	if "brief=off" not in args:
		_show_brief()
	for p in PAGES + ["whiteboard"]:
		if "page=" + p in args:
			_set_page(p)
	for a in args:
		if a.begins_with("hs="):
			harbour.view.hs = float(a.get_slice("=", 1))
	for a in args:   # renders: month=8 (0 = January), open=350 (m of bare core)
		if a.begins_with("month="):
			builder.build.set_start(int(a.get_slice("=", 1)))
		if a.begins_with("open="):
			builder.build.open_limit = float(a.get_slice("=", 1))
	for a in args:   # renders: hire.trucks=1 days=60
		if a.begins_with("hire."):
			builder.build.hire(a.get_slice("=", 0).trim_prefix("hire."), int(a.get_slice("=", 1)))
	for a in args:
		if a.begins_with("days="):
			for i in int(a.get_slice("=", 1)):
				builder.one_day()
			builder._toggle()
	for a in args:   # renders: years=30 (lifetime page), sheet=plan|section|head (drawings page)
		if a.begins_with("years="):
			lifer.view.now = float(a.get_slice("=", 1))
			lifer._tell()
			lifer.refresh()
		if a.begins_with("sheet="):
			drawings.show_sheet(a.get_slice("=", 1))
	for a in args:
		if a.begins_with("storm="):
			_close_overlay()
			_test_storm(int(a.get_slice("=", 1)))


## Copies the known good design into the live section (the view keeps its reference to sec).
func _good_design() -> void:
	Section.copy_from(Examples.good() if site_id == "brando" else Finder.design(site), sec)
	site.merge(Examples.LAYOUTS[site_id], true)
	if harbour != null:
		harbour._stale()


## The design the desk opens with: the one left here last time, or a plain first try for the
## site's depth.
func _start_design() -> void:
	sec.seabed = float(site.seabed)
	var wl := float(site.water_level)
	sec.crest = wl + 5.0
	sec.toe_top = minf(sec.seabed + 3.0, wl - 2.0)
	var saved: Dictionary = Save.site(site_id) if not leave.get_connections().is_empty() else {}
	if saved.has("design"):
		for k: String in Section.FIELDS:
			if saved.design.has(k):
				var v: Variant = saved.design[k]
				sec.set(k, float(v) if sec.get(k) is float else String(v))
		sec.seabed = float(site.seabed)
	if saved.has("layout"):
		site.length = float(saved.layout.length)
		site.angle = float(saved.layout.angle)
		site.bend = float(saved.layout.get("bend", 0.0))
	if saved.has("qp"):
		qp.merge(saved.qp, true)


func _keep() -> void:
	if leave.get_connections().is_empty():
		return   # on its own (tests, renders): nothing is kept
	Save.keep_design(site_id, sec, site, qp)


# ---------------------------------------------------------------- layout

func _top_bar() -> Control:
	var bar := PanelContainer.new()
	bar.add_theme_stylebox_override("panel", Palette.panel_box(Palette.PANEL, 10))
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 12)
	bar.add_child(h)
	if not leave.get_connections().is_empty():
		var back := BuildPage.button("Sites", func() -> void:
			_keep()
			leave.emit())
		back.tooltip_text = "Back to the sites; this design is kept"
		h.add_child(back)
	var title := Label.new()
	title.text = "Molhe"
	title.add_theme_font_size_override("font_size", 17)
	h.add_child(title)
	var group := ButtonGroup.new()
	for i in PAGES.size():
		var p: String = PAGES[i]
		var b := StepTab.new(i + 1, p.capitalize())
		b.button_group = group
		b.button_pressed = p == page
		b.pressed.connect(_set_page.bind(p))
		h.add_child(b)
		_tabs[p] = b
	_next = Button.new()
	_next.focus_mode = Control.FOCUS_NONE
	_next.pressed.connect(func() -> void:
		var i := PAGES.find(page)
		if i < PAGES.size() - 1:
			_set_page(PAGES[i + 1]))
	h.add_child(_next)
	var place := Label.new()
	_place = place
	place.add_theme_color_override("font_color", Palette.MUTED)
	place.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	place.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	place.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	place.tooltip_text = place.text
	place.mouse_filter = Control.MOUSE_FILTER_PASS
	h.add_child(place)
	var brief := Button.new()
	brief.text = "Brief"
	brief.pressed.connect(_show_brief)
	h.add_child(brief)
	var wb := StepTab.new(0, "Whiteboard")
	wb.button_group = group
	wb.tooltip_text = "Every check worked out step by step (key W)"
	wb.visible = engineer
	wb.pressed.connect(_set_page.bind("whiteboard"))
	h.add_child(wb)
	_tabs.whiteboard = wb
	_eng = CheckButton.new()
	var eng := _eng
	eng.text = "Engineer view"
	eng.button_pressed = engineer
	eng.tooltip_text = "Show every check's numbers and its Rock Manual equation (key E)"
	eng.toggled.connect(func(on: bool) -> void:
		engineer = on
		if not leave.get_connections().is_empty():
			Save.set_setting("engineer", on)
		view.engineer = on
		builder.engineer = on
		harbour.engineer = on
		lifer.engineer = on
		_tabs.whiteboard.visible = on
		if not on and page == "whiteboard":
			_set_page("design")
		_refresh())
	h.add_child(eng)
	var about := Button.new()
	about.text = "About"
	about.pressed.connect(_show_about)
	h.add_child(about)
	return bar


func _bottom_panel() -> Control:
	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", Palette.panel_box(Palette.PANEL, 20))
	var cols := HBoxContainer.new()
	cols.add_theme_constant_override("separation", 40)
	panel.add_child(cols)
	var v := VBoxContainer.new()   # left: the answer, then the storm tests
	v.custom_minimum_size.x = 380
	v.add_theme_constant_override("separation", 8)
	cols.add_child(v)

	# The one answer: does it hold?
	var hero := HBoxContainer.new()
	hero.add_theme_constant_override("separation", 12)
	_hero_icon = StatusIcon.new(0, 32)
	hero.add_child(_hero_icon)
	_hero = Label.new()
	_hero.add_theme_font_size_override("font_size", 22)
	_hero.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_hero.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hero.add_child(_hero)
	_fold = Button.new()   # folds the controls away: the section gets the room
	_fold.custom_minimum_size = Vector2(0, 32)
	_fold.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_fold.pressed.connect(func() -> void: _set_folded(not folded))
	hero.add_child(_fold)
	v.add_child(hero)
	_hero_sub = _muted("")
	v.add_child(_hero_sub)
	v.add_child(_gap(8))
	_storm_box = VBoxContainer.new()
	_storm_box.add_theme_constant_override("separation", 6)
	v.add_child(_storm_box)

	_design_box = VBoxContainer.new()   # middle: the design
	_design_box.custom_minimum_size.x = 400
	_design_box.add_theme_constant_override("separation", 4)
	cols.add_child(_design_box)
	_design_box.add_child(_heading("Design"))
	_stepper("cot", "Front slope", func(d: int) -> void: sec.cot = clampf(sec.cot + d * 0.25, 1.5, 4.0))
	_stepper("crest", "Crest level", func(d: int) -> void:
		sec.crest = clampf(sec.crest + d * 0.5, float(site.water_level) + 1.0, float(site.water_level) + 16.0))
	_stepper("width", "Crest width", func(d: int) -> void: sec.crest_width = clampf(sec.crest_width + d * 0.5, 3.0, 20.0))
	_option("armour", "Armour", Gradings.rock() + Gradings.units(), false)
	_option("rear", "Harbour side", Gradings.rock(), true, "Same as the front")
	_option("under", "Underlayer", Gradings.rock(), true)
	_option("core", "Core", Gradings.cores(), false)
	_option("head", "Roundhead", Gradings.rock() + Gradings.units(), true, "Same as the trunk")
	_option("head_shape", "Head shape", Roundhead.SHAPES.map(func(k: String) -> Dictionary:
		return {id = k, name = Roundhead.NAMES[k]}), false)
	_stepper("head_cot", "Head slope", func(d: int) -> void:
		var c := clampf(Roundhead.slope(sec) + d * Roundhead.SLOPES[0], sec.cot, Roundhead.SLOPES[1])
		sec.head_cot = 0.0 if c <= sec.cot + 1e-6 else c)
	_option("toe", "Toe", Gradings.rock(), true)
	_stepper("toe_top", "Toe level", func(d: int) -> void:
		sec.toe_top = clampf(sec.toe_top + d * 0.5, sec.seabed + 1.0, float(site.water_level) - 2.0))
	var ap := Scour.APRON
	_stepper("apron", "Scour apron", func(d: int) -> void: sec.apron = clampf(sec.apron + d * float(ap[2]), ap[0], ap[1]))
	var ws := Section.WALL_STEPS
	_stepper("wall", "Crown wall", func(d: int) -> void: sec.wall = clampf(sec.wall + d * float(ws[2]), ws[0], ws[1]))
	var ww := Section.WALL_WIDTHS
	_stepper("wall_width", "Wall width", func(d: int) -> void:
		sec.wall_width = clampf(sec.wall_width + d * float(ww[2]), ww[0], minf(ww[1], sec.crest_width)))
	var hint := _muted("Or drag the blue squares on the drawing.")
	_design_box.add_child(hint)

	# Middle, quarry page: the blast design.
	_quarry_box = VBoxContainer.new()
	_quarry_box.custom_minimum_size.x = 400
	_quarry_box.add_theme_constant_override("separation", 4)
	_quarry_box.visible = false
	cols.add_child(_quarry_box)
	_quarry_box.add_child(_heading("Blast design"))
	for key: String in ["diameter", "burden", "spacing", "bench", "charge", "blasts"]:
		var label: String = {diameter = "Hole size", burden = "Burden", spacing = "Spacing",
			bench = "Bench height", charge = "Explosive", blasts = "Blasts"}[key]
		var step := func(d: int) -> void:
			var lim: Array = Quarry.LIMITS[key]
			qp[key] = clampf(float(qp[key]) + d * float(lim[2]), lim[0], lim[1])
			if key == "blasts":
				qp[key] = int(qp[key])
		_stepper("q_" + key, label, step, _quarry_box)
	_stepper("q_sort", "Sorting", func(_d: int) -> void:
		qp.sort = "limits" if qp.sort == "standard" else "standard", _quarry_box)
	_blast_info = _muted("")
	_quarry_box.add_child(_blast_info)

	_checks_col = _column(cols, "Checks")   # right: the checks, scrolling
	_checks = _checks_col.get_meta("list")
	_piles_col = _column(cols, "Where the stone comes from")
	_piles_col.visible = false
	_piles = _piles_col.get_meta("list")
	_storm_buttons()
	return panel


## A right-hand column: a heading over a scrolling list (kept as the "list" meta).
func _column(cols: Container, title: String) -> VBoxContainer:
	var col := VBoxContainer.new()
	col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	col.add_theme_constant_override("separation", 8)
	cols.add_child(col)
	col.add_child(_heading(title))
	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	col.add_child(scroll)
	var list := VBoxContainer.new()
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	list.add_theme_constant_override("separation", 10)
	scroll.add_child(list)
	col.set_meta("list", list)
	return col


func _set_page(p: String) -> void:
	page = p
	_keep()
	for k: String in _tabs:
		_tabs[k].set_pressed_no_signal(k == p)
	view.visible = p == "design"
	qview.visible = p == "quarry"
	_panel.visible = p in ["design", "quarry"]
	_set_folded(folded)
	harbour.visible = p == "harbour"
	if p == "harbour":
		harbour.open()
	builder.visible = p == "build"
	if p == "build":
		builder.open(sec, qp, Checks.run(site, sec, qp, harbour.result))
	else:
		builder.close()
	lifer.visible = p == "lifetime"
	if p == "lifetime":
		var b := builder.build
		var built := b != null and b.finished()
		var life_sec: Section = b.sec if built else sec
		var plan := Supply.plan(site, life_sec, qp)
		lifer.open(life_sec, b.final_cost() if built else float(plan.total), built, plan.stones)
	else:
		lifer.close()
	drawings.visible = p == "drawings"
	if p == "drawings":
		drawings.open(site, sec)
	board.visible = p == "whiteboard"
	_refresh()


## Folds the Design and Quarry controls away (only the verdict line and its button stay) or
## opens them again.
func _set_folded(on: bool) -> void:
	if on != folded and not leave.get_connections().is_empty():   # in the game, not in tests
		Save.set_setting("folded", on)
	folded = on
	_design_box.visible = page == "design" and not on
	_checks_col.visible = page == "design" and not on
	_quarry_box.visible = page == "quarry" and not on
	_piles_col.visible = page == "quarry" and not on
	_hero_sub.visible = not on
	_storm_box.visible = not on
	_fold.text = "Show the controls" if on else "Hide the controls"
	_fold.tooltip_text = "Key H: %s" % ("the controls and checks come back" if on else "fold them away for a bigger drawing")


func _heading(text: String) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", 17)
	return l


func _muted(text: String) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_color_override("font_color", Palette.MUTED)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	return l


func _gap(px: int) -> Control:
	var c := Control.new()
	c.custom_minimum_size.y = px
	return c


func _row(label: String, parent: Container = null) -> HBoxContainer:
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 8)
	var l := Label.new()
	l.text = label
	l.custom_minimum_size.x = 120
	if ROW_TIPS.has(label):
		l.tooltip_text = ROW_TIPS[label]
		l.mouse_filter = Control.MOUSE_FILTER_PASS   # labels ignore the mouse, so no tooltip otherwise
	h.add_child(l)
	(parent if parent != null else _design_box).add_child(h)
	return h


func _stepper(key: String, label: String, step: Callable, parent: Container = null) -> void:
	var h := _row(label, parent)
	var minus := Button.new()
	minus.text = "-"
	minus.custom_minimum_size = Vector2(40, 32)
	h.add_child(minus)
	var val := Label.new()
	val.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	val.custom_minimum_size.x = 90
	h.add_child(val)
	var plus := Button.new()
	plus.text = "+"
	plus.custom_minimum_size = Vector2(40, 32)
	h.add_child(plus)
	_rows[key] = val
	for pair in [[minus, -1], [plus, 1]]:
		pair[0].pressed.connect(func() -> void:
			step.call(pair[1])
			_changed())


func _option(key: String, label: String, items: Array, none: bool, none_label := "None") -> void:
	var h := _row(label)
	var ob := OptionButton.new()
	ob.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	ob.fit_to_longest_item = false
	var ids := []
	if none:
		ob.add_item(none_label)
		ids.append("")
	for g: Dictionary in items:
		ob.add_item(g.name)
		ids.append(g.id)
	ob.set_meta("ids", ids)
	ob.item_selected.connect(func(i: int) -> void:
		sec.set(key, ids[i])
		_changed())
	h.add_child(ob)
	_options[key] = ob


func _storm_buttons() -> void:
	for c in _storm_box.get_children():
		c.queue_free()
	_storm_box.add_child(_heading("Test it"))
	for i in site.storms.size():
		var s: Dictionary = site.storms[i]
		var b := Button.new()
		b.text = "Send the %s storm" % s.name
		b.tooltip_text = "Waves %.1f m, period %.0f s, for %d hours" % [s.hs, s.tm, int(s.hours)]
		b.pressed.connect(_test_storm.bind(i))
		_storm_box.add_child(b)


# ---------------------------------------------------------------- refresh

func _changed() -> void:
	view.rebuild()
	_refresh()


func _refresh() -> void:
	_rows.cot.text = "1:%.2f" % sec.cot
	_rows.crest.text = "%+.1f m" % sec.crest
	_rows.width.text = "%.1f m" % sec.crest_width
	_rows.toe_top.text = "%+.1f m" % sec.toe_top
	_rows.apron.text = "none" if sec.apron <= 0.0 else "%.0f m wider" % sec.apron
	(_rows.apron as Label).get_parent().visible = Scour.on_sand(site)
	_rows.wall.text = "none" if not sec.has_wall() else "%+.1f m top" % sec.top()
	_rows.wall_width.text = "%.1f m" % sec.wall_width
	_rows.head_cot.text = "as the trunk" if sec.head_cot <= 0.0 else "1:%.2f" % sec.head_cot
	(_rows.wall_width as Label).get_parent().visible = sec.has_wall()
	for key: String in _options:
		var ob: OptionButton = _options[key]
		ob.select((ob.get_meta("ids") as Array).find(sec.get(key)))

	_place.text = "%s   %d m breakwater, %d year design life" % [site.name, int(site.length), int(site.design_life)]
	var results := Checks.run(site, sec, qp, harbour.result)
	var worst := Checks.worst(results)
	_hero_icon.state = worst
	var bad := results.filter(func(r: Dictionary) -> bool: return r.state == Checks.BAD)
	var warn := results.filter(func(r: Dictionary) -> bool: return r.state == Checks.WARN)
	if worst == Checks.GOOD:
		_hero.text = "Ready to build"
	elif not bad.is_empty():
		_hero.text = bad[0].hero
	else:
		_hero.text = "Builds, with %d warning%s" % [warn.size(), "" if warn.size() == 1 else "s"]
	var cost: Dictionary = results[-1]
	_hero_sub.text = "%s, %s" % [cost.value, cost.need]
	if bad.size() + warn.size() > 1 and worst != Checks.GOOD:
		_hero_sub.text += ". %d checks to fix." % (bad.size() + warn.size())
	_steps(results)
	_remember()

	# Only the open page is filled in; _set_page refreshes again.
	if page == "build":
		builder.refresh()
	elif page == "quarry":
		_refresh_quarry(cost.plan)
	elif page == "design":
		for c in _checks.get_children():
			c.queue_free()
		for r: Dictionary in results:
			_checks.add_child(_check_row(r))
	elif page == "whiteboard":
		board.open(site, sec)
	elif page in ["lifetime", "drawings"]:
		pass
	else:
		harbour.refresh(results.filter(func(r: Dictionary) -> bool:
			return r.id in ["quay", "entrance", "cost"]).map(_check_row))


## How each step of the job stands, on its tab, and where "Next" goes.
func _steps(results: Array) -> void:
	var of := func(ids: Array) -> int:
		return Checks.worst(results.filter(func(r: Dictionary) -> bool: return r.id in ids))
	var section := results.filter(func(r: Dictionary) -> bool: return r.id not in ["quay", "entrance", "cost"])
	_tabs.harbour.state = of.call(["quay", "entrance"]) if harbour.result != null else StepTab.NONE
	_tabs.design.state = Checks.worst(section)
	_tabs.quarry.state = of.call(["cost"])
	var b := builder.build
	_tabs.build.state = Checks.GOOD if b != null and b.finished() else (Checks.WARN if b != null and b.started else StepTab.NONE)
	_tabs.lifetime.state = StepTab.NONE if lifer.score.is_empty() or not lifer.score.built else (
		Checks.GOOD if lifer.score.stars >= 2 else Checks.WARN)
	var i := PAGES.find(page)
	_next.visible = i >= 0 and i < PAGES.size() - 1   # none from the whiteboard
	if _next.visible:
		_next.text = "Next: %s" % String(PAGES[i + 1]).capitalize()
		var ready: bool = _tabs[page].state == Checks.GOOD
		_next.theme_type_variation = "PrimaryButton" if ready else ""
		_next.tooltip_text = "This step is done: on to the next" if ready else "This step isn't finished yet, but you can look ahead"


## Undo: a snapshot of what the player chose, kept when it changes (changes within a moment,
## like one drag, count as one).
func snapshot() -> Dictionary:
	var f := {}
	for k: String in Section.FIELDS:
		f[k] = sec.get(k)
	return {fields = f, length = float(site.length), angle = float(site.get("angle", 0.0)), bend = Plan.bend(site), qp = qp.duplicate()}


func _remember() -> void:
	var now := snapshot()
	if _last.is_empty():
		_last = now
		return
	if now == _last:
		return
	if Time.get_ticks_msec() - _last_at > 700 or _undo.is_empty():
		_undo.append(_last)
		if _undo.size() > 100:
			_undo.pop_front()
	_last_at = Time.get_ticks_msec()
	_last = now
	_redo.clear()


func _go_back(from: Array, to: Array) -> void:
	if from.is_empty() or not _design_box.modulate.a == 1.0:
		return
	to.append(snapshot())
	var s: Dictionary = from.pop_back()
	for k: String in Section.FIELDS:
		sec.set(k, s.fields[k])
	qp.merge(s.qp, true)
	_last = s
	if float(site.length) != s.length or float(site.get("angle", 0.0)) != s.angle or Plan.bend(site) != s.bend:
		harbour.set_layout(s.length, s.angle, s.bend)
	view.rebuild()
	_refresh()   # its _remember sees no change: the redo list stays
	if page == "drawings":
		drawings.open(site, sec)


func undo() -> void:
	_go_back(_undo, _redo)


func redo() -> void:
	_go_back(_redo, _undo)


func _refresh_quarry(plan: Dictionary) -> void:
	_rows.q_diameter.text = "%d mm" % int(qp.diameter)
	_rows.q_burden.text = "%.2f m" % qp.burden
	_rows.q_spacing.text = "%.2f m" % qp.spacing
	_rows.q_bench.text = "%d m" % int(qp.bench)
	_rows.q_charge.text = "%.3f kg/m3" % qp.charge
	_rows.q_blasts.text = "%d" % int(qp.blasts)
	_rows.q_sort.text = "to the standard" if qp.sort == "standard" else "limits only"
	var b: Dictionary = plan.blast
	var piles := Quarry.piles(sec, b, String(qp.sort))
	var shares := Quarry.split(b.m50, b.n_rrm, piles)
	qview.show_blast(b, piles, shares, site.quarry.name)
	var info := "Each blast: %s of rock from %d holes. Half of it lighter than %s." % [
		_tonnes(b.tonnes), Quarry.HOLES_PER_BLAST, QuarryView._mass(b.m50)]
	if engineer:
		info += " Kuz-Ram: mean size %.2f m, median %.2f m (Spathis), n %.2f (Eq 3.72), charge %.0f kg per hole in %.1f m of hole." % [
			b.mean, b.db50, b.n_rrd, b.charge_kg, b.charge_length]
	if not b.ok:
		info = b.problem + ". " + info
	_blast_info.text = info

	for c in _piles.get_children():
		c.queue_free()
	var seen := []   # a grading used in two layers gets one row
	var ids := sec.layer_ids()
	for layer: String in ids:
		var id: String = ids[layer]
		if id != "" and plan.demand.has(id) and id not in seen:
			seen.append(id)
			_piles.add_child(_pile_row(id, plan))
	var c: Dictionary = plan.cost
	var lines := "Blasted %s in %d blast%s: blasting %s, handling %s. Sold off %s of spare sizes and fines." % [
		_tonnes(plan.blasted), plan.blasts, "" if plan.blasts == 1 else "s", Checks.money(c.blasting),
		Checks.money(c.handling), _tonnes(plan.spare + plan.fines + _sum(plan.surplus))]
	if plan.blasts == 0:
		lines = "No blasts yet: every tonne is bought in."
	var sum := _muted(lines + "  Job total %s." % Checks.money(plan.total))
	_piles.add_child(sum)


func _pile_row(id: String, plan: Dictionary) -> Control:
	var g := Gradings.find(id)
	var need: float = plan.demand[id]
	var made: float = plan.made.get(id, 0.0)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 2)
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 10)
	var state := Checks.GOOD
	var words := ""
	if Gradings.is_unit(g):
		words = "cast at the yard: %s" % Checks.money(need * float(g.price))
	elif not plan.made.has(id):
		state = Checks.WARN
		words = "bought in: %s" % Checks.money(need * float(g.price))
	elif made >= need:
		words = "enough; %s spare, sold" % _tonnes(made - need)
	else:
		state = Checks.WARN
		words = "%s short, bought in for %s" % [_tonnes(need - made), Checks.money((need - made) * float(g.price))]
	# What the stones really weigh: the own pile's M50 on the blast's curve, against the
	# standard's range the design counts on.
	if plan.pile_m50.has(id) and g.has("m50min"):
		var m: float = plan.pile_m50[id]
		var light := m < float(g.m50min) * 0.999
		words += ". Own stones weigh %s (M50; the standard: %s to %s)%s" % [QuarryView._mass(m),
			QuarryView._mass(float(g.m50min)), QuarryView._mass(float(g.m50max)),
			": lighter than the design counts on" if light else ""]
		if light:
			state = maxi(state, Checks.WARN)
	h.add_child(StatusIcon.new(state, 20))
	var t := Label.new()
	t.text = "%s: need %s, quarry makes %s" % [g.name, _tonnes(need), _tonnes(made)]
	t.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	t.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	h.add_child(t)
	v.add_child(h)
	var m := _muted(words)
	v.add_child(m)
	return v


static func _tonnes(t: float) -> String:
	if t >= 1e6:
		return "%.2f Mt" % (t / 1e6)
	if t >= 1000.0:
		return "%.0f kt" % (t / 1000.0)
	return "%.0f t" % t


static func _sum(d: Dictionary) -> float:
	var s := 0.0
	for k in d:
		s += float(d[k])
	return s


func _check_row(r: Dictionary) -> Control:
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 10)
	var icon := StatusIcon.new(r.state, 20)
	icon.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	h.add_child(icon)
	var v := VBoxContainer.new()
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	v.add_theme_constant_override("separation", 2)
	h.add_child(v)
	var t := Label.new()
	t.text = "%s: %s" % [r.title, r.value]
	t.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	v.add_child(t)
	v.add_child(_muted(r.need))
	if engineer and r.detail != "":
		var d := _muted(r.detail + ("  [%s]" % r.source if r.source != "" else ""))
		d.add_theme_font_size_override("font_size", 12)
		v.add_child(d)
	return h


# ---------------------------------------------------------------- storm test

func _test_storm(i: int) -> void:
	var s: Dictionary = site.storms[i]
	if page != "design":
		_set_page("design")
	_set_designing(false)
	for c in _storm_box.get_children():
		c.queue_free()
	_storm_box.add_child(_heading("The %s storm" % s.name))
	var live := _muted("")
	_storm_box.add_child(live)
	view.start_storm(s)
	# A ticking line while it plays.
	var tick := func() -> void:
		if is_instance_valid(live) and not view.storm.is_empty():
			live.text = "Hour %.1f of %d. Waves %.1f m. %d pulled out so far." % [
				view.storm_progress() * float(s.hours), int(s.hours), float(s.hs), view.storm_moved()]
	var timer := Timer.new()
	timer.wait_time = 0.2
	timer.timeout.connect(tick)
	live.add_child(timer)
	timer.start()


func _storm_done(r: Dictionary) -> void:
	for c in _storm_box.get_children():
		c.queue_free()
	var s: Dictionary = r.storm
	_storm_box.add_child(_heading("After the %s storm" % s.name))
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 10)
	h.add_child(StatusIcon.new(r.state, 24))
	var words := Label.new()
	words.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	words.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	words.text = ["It held.", "It held, but took more damage than the brief allows.",
		"The armour failed: the underlayer is showing."][r.state]
	h.add_child(words)
	_storm_box.add_child(h)
	var lim: float = Overtopping.LIMITS[site.behind].q
	var what := "unit" if sec.concrete() else "stone"
	_storm_box.add_child(_muted("%d armour %s%s pulled out per strip one %s wide (%s)." % [
		r.moved, what, "" if r.moved == 1 else "s", what, r.check.need]))
	_storm_box.add_child(_muted("Water over the crest: %.1f l/s per m on average (limit %s). %d wave%s went over while you watched, %.1f m3 per m." % [
		r.q * 1000.0, Checks._num(lim * 1000.0), r.overtopped, "" if r.overtopped == 1 else "s", r.spilled]))
	_storm_box.add_child(_muted("The sea keeps running at the storm's height for as long as you watch."))
	var back := Button.new()
	back.text = "Back to the design"
	back.pressed.connect(func() -> void:
		view.end_storm()
		_set_designing(true)
		_storm_buttons())
	_storm_box.add_child(back)


func _set_designing(on: bool) -> void:
	_design_box.modulate.a = 1.0 if on else 0.4
	for c in _design_box.find_children("*", "BaseButton", true, false):
		(c as BaseButton).disabled = not on
	for b: Button in _tabs.values():
		b.disabled = not on


# ---------------------------------------------------------------- overlays

func _overlay_panel(width: float) -> VBoxContainer:
	_close_overlay()
	_overlay = PanelContainer.new()
	_overlay.add_theme_stylebox_override("panel", Palette.panel_box(Palette.PANEL, 28))
	_overlay.custom_minimum_size.x = width
	add_child(_overlay)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 10)
	_overlay.add_child(v)
	_overlay.minimum_size_changed.connect(_place_overlay)
	if not resized.is_connected(_place_overlay):
		resized.connect(_place_overlay)
	_place_overlay.call_deferred()
	return v


## Wrapping labels report a huge height until they know their width, and a container never
## shrinks on its own: fit the panel to its content, then centre it.
func _place_overlay() -> void:
	if not is_instance_valid(_overlay) or _placing:
		return
	_placing = true
	_overlay.reset_size()
	_overlay.position = ((size - _overlay.size) / 2.0).floor()
	_placing = false


func _close_overlay() -> void:
	if is_instance_valid(_overlay):
		_overlay.queue_free()
	_overlay = null


func _close_button(v: VBoxContainer, text: String) -> Button:
	var b := Button.new()
	b.text = text
	b.size_flags_horizontal = Control.SIZE_SHRINK_END
	b.pressed.connect(_close_overlay)
	v.add_child(b)
	return b


func _show_brief() -> void:
	var v := _overlay_panel(620)
	var t := _heading("Brief: " + site.name)
	t.add_theme_font_size_override("font_size", 22)
	v.add_child(t)
	var story := Label.new()
	story.text = site.story
	story.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	v.add_child(story)
	var lim: Dictionary = Overtopping.LIMITS[site.behind]
	var lines := [
		"Seabed at %+.1f m, sloping 1:%d out to sea; design water level %+.1f m (tide range %.1f m)." % [
			site.seabed, roundi(1.0 / Overtopping.foreshore(site)), site.water_level, site.tide_range],
		"Behind the crest: %s. Water over it must stay under %s l/s per m." % [lim.label.to_lower(), Checks._num(lim.q * 1000.0)],
		"Ships lie at the quay: waves there over %s m on at most %d days a year, and a way in at least %d m wide." % [
			String.num(float(site.harbour.quay_limit), 1), int(site.harbour.rough_days), int(site.harbour.entrance)],
		"A road at least %.0f m wide runs along the crest." % float(site.crest_road),
	]
	for s: Dictionary in site.storms:
		lines.append("%s storm: waves %.1f m, period %.0f s, %d hours. Damage up to %.0f is accepted." % [
			s.name, s.hs, s.tm, int(s.hours), s.sd_max])
	lines.append("Budget: %s, plant hire included. Finished within %d months of starting." % [
		Checks.money(float(site.budget)), int(site.build_months)])
	for l: String in lines:
		var row := _muted(l)
		row.add_theme_color_override("font_color", Palette.TEXT)
		v.add_child(row)
	v.add_child(_gap(4))
	v.add_child(_heading("How to play"))
	for i in HOW.size():
		v.add_child(_muted("%d   %s" % [i + 1, HOW[i]]))
	Palette.primary(_close_button(v, "Start designing"))


func _show_about() -> void:
	var v := _overlay_panel(560)
	v.add_child(_heading("About Molhe"))
	for l: String in ABOUT:
		v.add_child(_muted(l))
	_close_button(v, "Close")


## Keys: Esc closes a box; 1 to 6 open the steps; Ctrl+Z / Ctrl+Y undo and redo the design;
## Space plays or pauses the building and the years; E switches the Engineer view.
func _unhandled_input(e: InputEvent) -> void:
	if not (e is InputEventKey and e.pressed and not e.echo):
		return
	var k := e as InputEventKey
	if k.keycode == KEY_ESCAPE and is_instance_valid(_overlay):
		_close_overlay()
	elif is_instance_valid(_overlay) or not _design_box.modulate.a == 1.0:
		return   # a box is open, or a storm is playing
	elif k.ctrl_pressed and k.keycode == KEY_Z:
		redo() if k.shift_pressed else undo()
	elif k.ctrl_pressed and k.keycode == KEY_Y:
		redo()
	elif k.keycode >= KEY_1 and k.keycode <= KEY_6 and not k.ctrl_pressed:
		_set_page(PAGES[k.keycode - KEY_1])
	elif k.keycode == KEY_SPACE:
		if page == "build":
			builder._toggle()
		elif page == "lifetime":
			lifer._toggle()
	elif k.keycode == KEY_E and not k.ctrl_pressed:
		_eng.button_pressed = not _eng.button_pressed
	elif k.keycode == KEY_W and not k.ctrl_pressed and engineer:
		_set_page("design" if page == "whiteboard" else "whiteboard")
	elif k.keycode == KEY_H and not k.ctrl_pressed and page in ["design", "quarry"]:
		_set_folded(not folded)
	else:
		return
	get_viewport().set_input_as_handled()


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST:
		_keep()
