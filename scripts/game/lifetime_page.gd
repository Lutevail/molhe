class_name LifetimePage
extends VBoxContainer
## The Lifetime page: the breakwater's working life played out, storm by storm, with the
## repair plan the player picks; then the score, weighed on many lives (Lifetime.risk).

signal scored(score: Dictionary)

const SPEEDS := [2.0, 8.0]     # years per second
const POLICY_WORDS := {start = "At the first damage", intermediate = "When a repair is due", never = "Only when it breaks"}

var view: LifetimeView
var life: Lifetime
var engineer := false:
	set(v):
		engineer = v
		if view != null:
			view.engineer = v
			view.queue_redraw()
var playing := false
var score := {}

var _site: Dictionary
var _sec: Section
var _build_cost := 0.0
var _built := false
var _policy := "intermediate"
var _seed := 1
var _speed := 0
var _risk := {}
var _task := -1
var _task_out := {}
var _old_tasks: Array[int] = []
var _seen := 0                  # storms already told in the log

var _hero: Label
var _sub: Label
var _go: Button
var _fast: Button
var _policy_buttons := {}
var _odds: Label
var _log: VBoxContainer
var _card: VBoxContainer
var _stars: Stars
var _why: Label


func setup(site: Dictionary) -> void:
	_site = site
	add_theme_constant_override("separation", 0)
	view = LifetimeView.new()
	view.size_flags_vertical = Control.SIZE_EXPAND_FILL
	add_child(view)
	add_child(_panel())


## Opens with the design as built (or as drawn, with its cost estimate, when not built yet).
## stones: the M50 each grading is delivered at (Supply.plan's stones): the life is lived on
## the stones really placed.
func open(sec: Section, build_cost: float, built: bool, stones := {}) -> void:
	_sec = sec.duplicate_section()
	_sec.stones = stones.duplicate()
	_build_cost = build_cost
	_built = built
	_start()


func close() -> void:
	playing = false


func _start() -> void:
	life = Lifetime.new(_site, _sec, _policy, _seed)
	life.run()
	view.engineer = engineer
	view.show_life(life)
	playing = false
	_seen = 0
	score = {}
	_clear_log()
	_card.visible = false
	_risk = {}
	if _task >= 0:
		_old_tasks.append(_task)   # finishes on its own; its answer is no longer wanted
	var out := {}
	_task_out = out
	var site := _site
	var sec := _sec
	var policy := _policy
	_task = WorkerThreadPool.add_task(func() -> void:
		out.merge(Lifetime.risk(site, sec, policy)))
	refresh()


func _panel() -> Control:
	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", Palette.panel_box(Palette.PANEL, 20))
	var cols := HBoxContainer.new()
	cols.add_theme_constant_override("separation", 40)
	panel.add_child(cols)

	var left := BuildPage.col(cols, 380)
	_hero = BuildPage.label("", 22)
	_hero.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	left.add_child(_hero)
	_sub = BuildPage.muted()
	left.add_child(_sub)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	_go = Palette.primary(BuildPage.button("Play the years", _toggle))
	_go.tooltip_text = "Key Space"
	_go.custom_minimum_size = Vector2(150, 40)
	row.add_child(_go)
	_fast = BuildPage.button("Faster", func() -> void:
		_speed = 1 - _speed
		refresh())
	_fast.custom_minimum_size.y = 40
	row.add_child(_fast)
	var again := BuildPage.button("Another life", func() -> void:
		_seed += 1
		_start())
	again.tooltip_text = "The same breakwater through another 50 years of weather"
	again.custom_minimum_size.y = 40
	row.add_child(again)
	left.add_child(row)

	var mid := BuildPage.col(cols, 400)
	mid.add_theme_constant_override("separation", 6)
	mid.add_child(BuildPage.label("Repair the armour", 17))
	var group := ButtonGroup.new()
	for p: String in Lifetime.POLICIES:
		var b := Button.new()
		b.text = POLICY_WORDS[p]
		b.toggle_mode = true
		b.button_group = group
		b.button_pressed = p == _policy
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		b.pressed.connect(func() -> void:
			_policy = p
			_start())
		mid.add_child(b)
		_policy_buttons[p] = b
	_odds = BuildPage.muted()
	mid.add_child(_odds)

	var right := BuildPage.col(cols, 0)
	right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_card = VBoxContainer.new()
	_card.add_theme_constant_override("separation", 6)
	_card.visible = false
	right.add_child(_card)
	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 12)
	_stars = Stars.new(28)
	head.add_child(_stars)
	head.add_child(BuildPage.label("Safe, within budget, nothing oversized", 17))
	_card.add_child(head)
	_why = BuildPage.muted()
	_card.add_child(_why)
	right.add_child(BuildPage.label("What happened", 17))
	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.custom_minimum_size.y = 110
	right.add_child(scroll)
	_log = VBoxContainer.new()
	_log.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_log.add_theme_constant_override("separation", 4)
	scroll.add_child(_log)
	return panel


## Quitting while the risk is still being weighed: wait for it, or the game crashes on exit.
func _exit_tree() -> void:
	for t: int in _old_tasks + ([_task] if _task >= 0 else []):
		WorkerThreadPool.wait_for_task_completion(t)
	_old_tasks.clear()
	_task = -1


func _toggle() -> void:
	if life.storms.is_empty() and view.now >= life.years:
		return
	if view.now >= life.years:
		view.now = 0.0
		_seen = 0
		_clear_log()
	playing = not playing
	refresh()


func _process(delta: float) -> void:
	for t: int in _old_tasks.duplicate():
		if WorkerThreadPool.is_task_completed(t):
			WorkerThreadPool.wait_for_task_completion(t)
			_old_tasks.erase(t)
	if _task >= 0 and WorkerThreadPool.is_task_completed(_task):
		WorkerThreadPool.wait_for_task_completion(_task)
		_task = -1
		_risk = _task_out
		score = life.score(_build_cost, _risk)
		score.built = _built
		refresh()
		scored.emit(score)
	if not playing or life == null:
		return
	view.now = minf(view.now + delta * SPEEDS[_speed], float(life.years))
	view.queue_redraw()
	_tell()
	if view.now >= life.years:
		playing = false
		refresh()
	else:
		_hero_now()


## Adds the storms worth telling that have now happened to the log.
func _tell() -> void:
	while _seen < life.storms.size() and life.storms[_seen].t <= view.now:
		var s: Dictionary = life.storms[_seen]
		_seen += 1
		var design: Dictionary = Site.worst(_site)
		var words := ""
		var state := Checks.GOOD
		if s.failed:
			words = "Breached: mended at once for %s." % Checks.money(s.cost)
			state = Checks.BAD
		elif s.repair:
			words = "Armour repaired: %s of stone, %s." % [Desk._tonnes(s.tonnes), Checks.money(s.cost)]
			if s.slip:
				words = "The sea dug the sand %.1f m deep at the toe and the armour's foot slipped in. " % s.scour + words
		elif s.slip:
			words = "The sea dug the sand %.1f m deep at the toe: the armour's foot slipped into the hole." % s.scour
			state = Checks.WARN
		elif s.over:
			words = "Water poured over the crest."
			state = Checks.WARN
		elif s.hs >= float(design.hs) * 0.8:
			words = "A big storm; the armour held."
		if words == "":
			continue
		var h := HBoxContainer.new()
		h.add_theme_constant_override("separation", 8)
		var icon := StatusIcon.new(state, 18)
		icon.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
		h.add_child(icon)
		var l := BuildPage.muted()
		l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		l.text = "Year %d: waves %.1f m (%s). %s" % [int(s.t) + 1, s.hs, _every(s.hs), words]
		if engineer:
			l.text += " Sd trunk %.1f, head %.1f; q %s l/s per m at level %+.1f m." % [s.sd, s.sd_head, Checks._num(s.q * 1000.0), s.level]
		h.add_child(l)
		for c in _log.get_children():
			if c.has_meta("empty"):
				c.free()
		_log.add_child(h)
		_log.move_child(h, 0)


## An empty log says what will appear in it.
func _clear_log() -> void:
	for c in _log.get_children():
		c.free()
	var l := BuildPage.muted()
	l.text = "Play the years: the storms that matter, and every repair, are told here."
	l.set_meta("empty", true)
	_log.add_child(l)


func _every(hs: float) -> String:
	var t := life.every(hs)
	if t < 2.0:
		return "a yearly storm"
	return "once in %d years" % int(round(t))


func _hero_now() -> void:
	var lv := life._levels
	var d := 0.0
	var dh := 0.0
	for i in _seen:
		var s: Dictionary = life.storms[i]
		d = 0.0 if s.repair else s.sd
		dh = 0.0 if s.repair else s.sd_head
	var worst := maxf(d, dh)
	_hero.text = "Year %d of %d: %s" % [int(view.now) + 1 if view.now < life.years else life.years, life.years,
		"as good as new" if worst < lv.start else ("some stones gone" if worst < lv.intermediate else "repair due")]


func refresh() -> void:
	if life == null:
		return
	for p: String in _policy_buttons:
		_policy_buttons[p].set_pressed_no_signal(p == _policy)
	_go.text = "Pause" if playing else ("Play again" if view.now >= life.years else "Play the years")
	for c in _log.get_children():
		if c.has_meta("empty"):
			c.text = "A quiet life so far: no big storm, no repair, no water over the crest." if view.now > 0.0 \
				else "Play the years: the storms that matter, and every repair, are told here."
	_fast.text = "Slower" if _speed == 1 else "Faster"
	var t100 := Site.worst(_site)
	_odds.text = "The %s storm comes at least once in %d years with a chance of %.0f %% (Table 2.4)." % [
		t100.name, life.years, Lifetime.chance(float(t100.every), life.years) * 100.0]
	if _risk.is_empty():
		_odds.text += " Weighing 60 lives of weather..."
	else:
		_odds.text += " Over 60 lives this breakwater breaks in %.0f %% of them and needs %s of repairs on average." % [
			_risk.breach * 100.0, Checks.money(_risk.repairs)]
	if view.now >= life.years:
		_hero.text = "%d years on" % life.years
		_sub.text = "This life: %d storms, %d repair%s (%s), %d breach%s, water over the crest %d time%s." % [
			life.storms.size(), life.storms.filter(func(s: Dictionary) -> bool: return s.repair).size(),
			"" if life.storms.filter(func(s: Dictionary) -> bool: return s.repair).size() == 1 else "s",
			Checks.money(life.repairs), life.failures, "" if life.failures == 1 else "es",
			life.overtopped, "" if life.overtopped == 1 else "s"]
	else:
		if not playing and view.now == 0.0:
			_hero.text = "%d years of storms ahead" % life.years
		_sub.text = ("Built for %s." if _built else "Not built yet: the cost is the design's estimate (%s).") % Checks.money(_build_cost)
		var g := _sec.armour_g()
		if _sec.stones.has(g.get("id", "")) and g.has("m50min"):
			var m := float(_sec.stones[g.id])
			_sub.text += " Armour stones as delivered weigh %s (M50), the design counts on %s%s." % [
				QuarryView._mass(m), QuarryView._mass(float(g.m50min)),
				": lighter, so they move sooner" if m < float(g.m50min) * 0.999 else ""]
	if not score.is_empty():
		_card.visible = true
		_stars.earned = [score.safe, score.cheap, score.elegant]
		_why.text = "\n".join(score.why)
		if not _built:
			_why.text += "\nBuild it to keep the stars."
