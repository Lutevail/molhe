class_name BuildPage
extends VBoxContainer
## The Build page: hire plant, pick the month, set how much core may stand open, then watch
## the days go by. The simulation is Build; this only shows it and passes the choices on.

const SPEEDS := [2.0, 8.0]      # days per second
const WARN_TONNES := 500.0      # a forecast that would wash out more than this stops the clock

var build: Build
var view: BuildView
var engineer := false
var playing := false

var _site: Dictionary
var _sec: Section
var _qp: Dictionary
var _seed := 1
var _ready_to_build := false
var _why_not := ""
var _speed := 0
var _clock := 0.0
var _warned_until := -1      # day of the storm already warned about
var _auto_pause := true

var _hero: Label
var _sub: Label
var _money: Label
var _note: Label
var _note_icon: StatusIcon
var _go: Button
var _fast: Button
var _hold: CheckButton
var _again: Button
var _month: Label
var _month_row: Control
var _open: Label
var _fleet := {}             # plant id -> {count, state, plus, minus}
var _tasks: VBoxContainer
var _task_rows := {}


func setup(site: Dictionary) -> void:
	_site = site
	_seed = randi() % 100000 + 1
	for a in OS.get_cmdline_user_args():
		if a.begins_with("seed="):
			_seed = int(a.get_slice("=", 1))
	add_theme_constant_override("separation", 0)
	view = BuildView.new()
	view.size_flags_vertical = Control.SIZE_EXPAND_FILL
	add_child(view)
	add_child(_panel())


## Called when the page opens: before work starts the plan follows the design; once it has
## started, it is built as it was drawn that day.
func open(sec: Section, qp: Dictionary, results: Array) -> void:
	_sec = sec
	_qp = qp
	var bad := results.filter(func(r: Dictionary) -> bool: return r.state == Checks.BAD)
	_ready_to_build = bad.is_empty()
	_why_not = "" if bad.is_empty() else bad[0].hero
	if build == null or not build.started:
		_new_plan(build)
	refresh()


func close() -> void:
	_pause()


## A fresh plan for the design, keeping the choices already made.
func _new_plan(from: Build) -> void:
	build = Build.new(_site, _sec, _qp, _seed)
	if from != null:
		build.fleet = from.fleet.duplicate()
		build.open_limit = from.open_limit
		build.set_start(from.start_month)
	_warned_until = -1
	view.setup(build)


# ---------------------------------------------------------------- layout

func _panel() -> Control:
	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", Palette.panel_box(Palette.PANEL, 20))
	var cols := HBoxContainer.new()
	cols.add_theme_constant_override("separation", 40)
	panel.add_child(cols)

	var left := col(cols, 380)
	_hero = label("", 22)
	left.add_child(_hero)
	_sub = muted()
	left.add_child(_sub)
	_money = muted()
	left.add_child(_money)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	_go = Palette.primary(button("Start building", _toggle))
	_go.tooltip_text = "Key Space"
	_go.custom_minimum_size = Vector2(150, 40)
	row.add_child(_go)
	_fast = button("Faster", func() -> void:
		_speed = 1 - _speed
		refresh())
	_fast.custom_minimum_size.y = 40
	row.add_child(_fast)
	_again = button("Build again", _restart)
	_again.custom_minimum_size.y = 40
	row.add_child(_again)
	left.add_child(row)
	_hold = CheckButton.new()
	_hold.text = "Hold the core: only cover what is up"
	_hold.toggled.connect(func(on: bool) -> void:
		build.hold_core = on
		refresh())
	left.add_child(_hold)
	var auto := CheckButton.new()
	auto.text = "Stop the clock when a storm is coming"
	auto.button_pressed = true
	auto.toggled.connect(func(on: bool) -> void: _auto_pause = on)
	left.add_child(auto)
	var note := HBoxContainer.new()
	note.add_theme_constant_override("separation", 10)
	_note_icon = StatusIcon.new(0, 20)
	_note_icon.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	note.add_child(_note_icon)
	_note = muted()
	_note.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	note.add_child(_note)
	left.add_child(note)

	var mid := col(cols, 470)
	mid.add_theme_constant_override("separation", 4)
	mid.add_child(label("Plant on hire", 17))
	for p: Dictionary in Plant.all():
		var h := HBoxContainer.new()
		h.add_theme_constant_override("separation", 8)
		h.tooltip_text = _about(p)
		h.mouse_filter = Control.MOUSE_FILTER_STOP
		var name_ := label(p.name)
		name_.custom_minimum_size.x = 190
		h.add_child(name_)
		var parts := step_buttons(h, 28, func(d: int) -> void:
			build.hire(p.id, int(build.fleet.get(p.id, 0)) + d)
			refresh())
		var state := muted(false)
		state.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		state.clip_text = true
		h.add_child(state)
		parts.state = state
		_fleet[p.id] = parts
		mid.add_child(h)
	_month_row = HBoxContainer.new()
	_month_row.add_theme_constant_override("separation", 8)
	var ml := label("Start in")
	ml.custom_minimum_size.x = 190
	_month_row.add_child(ml)
	_month = step_buttons(_month_row, 80, func(d: int) -> void:
		build.set_start(build.start_month + d)
		refresh()).count
	mid.add_child(_month_row)
	var orow := HBoxContainer.new()
	orow.add_theme_constant_override("separation", 8)
	orow.tooltip_text = "How much core may stand without armour. More is quicker; a storm takes more of it."
	orow.mouse_filter = Control.MOUSE_FILTER_STOP
	var ol := label("Bare core allowed")
	ol.custom_minimum_size.x = 190
	orow.add_child(ol)
	_open = step_buttons(orow, 80, func(d: int) -> void:
		build.open_limit = clampf(build.open_limit + d * build.stretch, build.stretch, float(_site.length))
		refresh()).count
	mid.add_child(orow)

	var right := col(cols, 0)
	right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right.add_child(label("What goes down, in order", 17))
	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	right.add_child(scroll)
	_tasks = VBoxContainer.new()
	_tasks.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_tasks.add_theme_constant_override("separation", 6)
	scroll.add_child(_tasks)
	for t: String in Build.TASKS:
		var h := HBoxContainer.new()
		h.add_theme_constant_override("separation", 10)
		var icon := StatusIcon.new(0, 20)
		icon.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
		h.add_child(icon)
		var v := VBoxContainer.new()
		v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		v.add_theme_constant_override("separation", 0)
		h.add_child(v)
		var title := label("")
		v.add_child(title)
		var words := muted()
		v.add_child(words)
		_tasks.add_child(h)
		_task_rows[t] = {row = h, icon = icon, title = title, words = words}
	return panel


static func col(parent: Container, width: float) -> VBoxContainer:
	var v := VBoxContainer.new()
	v.custom_minimum_size.x = width
	v.add_theme_constant_override("separation", 8)
	parent.add_child(v)
	return v


static func label(text: String, px := 14) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", px)
	return l


static func muted(wrap := true) -> Label:
	var l := label("")
	l.add_theme_color_override("font_color", Palette.MUTED)
	if wrap:
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	return l


static func muted_text(text: String) -> Label:
	var l := muted()
	l.text = text
	return l


static func button(text: String, act: Callable) -> Button:
	var b := Button.new()
	b.text = text
	b.pressed.connect(act)
	return b


## "- value +" added to a row: {count (the value's label), minus, plus}.
static func step_buttons(h: Container, width: float, act: Callable) -> Dictionary:
	var minus := button("-", act.bind(-1))
	minus.custom_minimum_size = Vector2(36, 32)
	h.add_child(minus)
	var count := label("")
	count.custom_minimum_size.x = width
	count.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	h.add_child(count)
	var plus := button("+", act.bind(1))
	plus.custom_minimum_size = Vector2(36, 32)
	h.add_child(plus)
	return {count = count, minus = minus, plus = plus}


func _about(p: Dictionary) -> String:
	var s: String = "%s\n%s a day, %s to bring to site." % [p.about, _hire(p), Checks.money(p.mob)]
	if p.has("hs_place"):
		s += "\nPlaces stone in waves up to %.2f m." % p.hs_place
	if p.has("hs_dump") and p.kind != "float":
		s += "\nDumps core in waves up to %.2f m." % p.hs_dump
	if p.has("mass"):
		s += "\nReach %.0f m, lifts %.0f tonne-metres." % [Plant.reach(p.mass), Plant.moment(p.mass)]
	return s


# ---------------------------------------------------------------- running

func _toggle() -> void:
	if playing:
		_pause()
	elif _can_go():
		playing = true
		build.begin()
	refresh()


func _can_go() -> bool:
	return (_ready_to_build or build.started) and not build.finished() and build.day < Build.MAX_DAYS


func _pause() -> void:
	playing = false


## A new job with the design as it is now, and other weather.
func _restart() -> void:
	_pause()
	_seed += 1
	_hold.set_pressed_no_signal(false)
	_new_plan(build)
	refresh()


func _process(delta: float) -> void:
	view.running = playing
	if not playing:
		return
	_clock += delta * SPEEDS[_speed]
	var stepped := false
	while _clock >= 1.0 and playing:
		_clock -= 1.0
		one_day()
		stepped = true
	if stepped:
		refresh()


func one_day() -> void:
	build.step()
	view.day_done()
	if not _can_go():
		_pause()
		return
	if _auto_pause and build.day > _warned_until:
		var t := build.threat()
		if t.tonnes >= WARN_TONNES:
			_warned_until = build.day + int(t.ahead)
			_pause()


# ---------------------------------------------------------------- words

func refresh() -> void:
	if build == null:
		return
	var b := build
	var over := b.finished()
	var budget := float(_site.budget)
	if over:
		_hero.text = "Built in %d days" % b.day
	elif b.started:
		_hero.text = "%s: %d %% built" % [b.date(), int(100.0 * b.built())]
	else:
		_hero.text = "Plan the work" if _ready_to_build else "Not ready to build"
	var late := b.day - b.deadline()
	_sub.text = "Day %d. The town wants it by %s (%s)." % [b.day, b.date(b.deadline()),
		"%d days left" % -late if late <= 0 else "%d days late" % late] if b.started \
		else "The town wants it finished in %d months." % int(_site.build_months)
	if over:
		_sub.text = "Finished on %s, %s." % [b.date(), "%d days early" % -late if late <= 0 else "%d days late" % late]
	# Selling the quarry's spare stone can earn more than the rest of the stone costs.
	var stone := "stone %s" % Checks.money(b.material_cost) if b.material_cost >= 0.0 \
		else "spare stone sold earns %s" % Checks.money(-b.material_cost)
	_money.text = "%s: %s, plant %s%s. Budget %s." % [Checks.money(b.final_cost()),
		stone, Checks.money(b.hire_cost),
		", storm repairs %s" % Checks.money(b.repair_cost) if b.repair_cost > 0.0 else "", Checks.money(budget)]
	_go.text = "Pause" if playing else ("Go on" if b.started else "Start building")
	_go.disabled = not _can_go() or (not b.started and b.hire_per_day() <= 0.0)
	_go.visible = not over
	_fast.text = "Slower" if _speed == 1 else "Faster"
	_fast.visible = not over
	_again.visible = b.started and not playing
	_hold.visible = b.started and not over
	_hold.set_pressed_no_signal(b.hold_core)
	_say(over, budget, late)

	for id: String in _fleet:
		var p := Plant.find(id)
		var row: Dictionary = _fleet[id]
		var count := int(b.fleet.get(id, 0))
		row.count.text = str(count)
		row.minus.disabled = count == 0 or over
		row.plus.disabled = count >= int(p.max) or over
		row.state.text = _plant_state(p, count)
	_month_row.modulate.a = 0.4 if b.started else 1.0
	for c in _month_row.get_children():
		if c is Button:
			c.disabled = b.started
	_month.text = Climate.MONTHS[b.start_month]
	_open.text = "%d m" % int(b.open_limit)
	for t: String in Build.TASKS:
		_task_row(t)


func _say(over: bool, budget: float, late: int) -> void:
	var b := build
	var state := Checks.GOOD
	var text := ""
	var threat := b.threat() if b.started and not over else {tonnes = 0.0}
	var stuck := b.stuck()
	if over:
		var share := b.lost_t / b.total_tonnes()
		text = "%s, %s, and the sea took %s (%s of it all)." % ["On time" if late <= 0 else "Late",
			"within budget" if b.final_cost() <= budget else "over budget", Build.words(b.lost_t),
			"%.1f %%" % (share * 100.0) if share >= 0.001 else "under 0.1 %"]
		state = Checks.GOOD if late <= 0 and b.final_cost() <= budget else Checks.WARN
	elif not _ready_to_build and not b.started:
		state = Checks.BAD
		text = _why_not + ". Fix the design first."
	elif threat.tonnes >= Build.MIND:
		state = Checks.BAD if threat.tonnes >= WARN_TONNES else Checks.WARN
		text = "Waves of %.1f m expected on %s. As it stands, about %s would wash out." % [
			threat.hs, b.date(b.day + int(threat.ahead)), Build.words(threat.tonnes)]
	elif b.hire_per_day() <= 0.0:
		state = Checks.WARN
		text = "Nothing on hire. The list on the right says what can place each layer."
	elif not stuck.is_empty():
		state = Checks.WARN
		text = "Nothing on hire can do: %s." % ", ".join(stuck.map(func(t: String) -> String:
			return (Build.NAMES[t] as String).to_lower()))
	elif not b.log.is_empty() and b.day - int(b.log[-1].day) < 20:
		state = Checks.WARN if b.log[-1].bad else Checks.GOOD
		text = "%s: %s" % [b.date(b.log[-1].day), b.log[-1].text]
	elif b.started:
		text = "%d m of core stands bare." % int(b.open_metres()) if b.open_stretches() > 0 else "Nothing stands open to the sea."
	else:
		text = "Every layer has plant that can place it. Winter is rough: pick the month with care."
	_note.text = text
	_note_icon.state = state


static func _hire(p: Dictionary) -> String:
	return "%s k euro" % String.num(float(p.hire) / 1000.0, 1)


func _plant_state(p: Dictionary, count: int) -> String:
	if count == 0:
		return _hire(p) + " a day"
	if not build.started or build.finished():
		return ""
	var job: Array = build.working.get(p.id, [])
	if not job.is_empty():
		return (Build.NAMES[job[0]] as String).to_lower()
	var can := Build.TASKS.filter(func(t: String) -> bool:
		return build.progress(t) < 1.0 - Build.EPS and build.why_not(p, t) == "")
	if can.is_empty():
		return "done: send it back"
	if build.weather_bound(p, build.waves[maxi(build.day - 1, 0)]):
		return "waiting for calm"
	return "waiting for its turn"


func _task_row(t: String) -> void:
	var r: Dictionary = _task_rows[t]
	r.row.visible = build.qty[t] > 0.0
	if not r.row.visible:
		return
	var tonnes: float = build.qty[t] * build.n
	var got := build.progress(t)
	r.title.text = "%s: %s of %s" % [Build.NAMES[t], "%d %%" % int(100.0 * got), Desk._tonnes(tonnes)]
	var hired := build.hired_for(t)
	if got >= 1.0 - Build.EPS:
		r.icon.state = Checks.GOOD
		r.words.text = "Done"
	elif hired.is_empty():
		r.icon.state = Checks.BAD
		var able := Plant.all().filter(func(p: Dictionary) -> bool: return build.why_not(p, t) == "")
		r.words.text = "Needs: " + " or ".join(able.map(func(p: Dictionary) -> String:
			return (p.name as String).to_lower())) if not able.is_empty() else "No plant can do this: change the design"
	else:
		r.icon.state = Checks.GOOD
		var per_day := 0.0
		for id: String in hired:
			per_day += build.rate(Plant.find(id), t) * int(build.fleet[id])
		var days := ceili(tonnes * (1.0 - got) / per_day)
		r.words.text = "%d good day%s of work left" % [days, "" if days == 1 else "s"]
	if engineer:
		var bits := []
		if build.far[t] > 0.0:
			bits.append("Farthest stone %.0f m from a crane on the crest" % build.far[t])
		for p: Dictionary in Plant.all():
			if p.kind == "crane" and int(build.fleet.get(p.id, 0)) > 0 and not t.begins_with("core"):
				var no := build.why_not(p, t)
				if no != "":
					bits.append("%s: %s (Table 9.5)" % [p.name, no])
		if not hired.is_empty():
			bits.append("Works in waves up to " + ", ".join(hired.map(func(id: String) -> String:
				var p := Plant.find(id)
				return "%.2f m (%s)" % [build.wave_limit(p, t), "road above high water" if Plant.on_land(p) else "Table 9.6"])))
		if not bits.is_empty():
			r.words.text += ". " + ". ".join(bits) + "."
