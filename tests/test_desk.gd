extends SceneTree
## Headless: godot --headless --path . -s tests/test_desk.gd
## The real desk: every grip dragged with mouse events changes its value, the steppers and
## pickers change the section, and a storm test plays to the end and reports.

var fails := 0


func check(name: String, ok: bool, detail := "") -> void:
	if not ok:
		fails += 1
		print("FAIL ", name, " ", detail)


func _init() -> void:
	_run.call_deferred()


func _run() -> void:
	root.size = Vector2i(1600, 900)
	var desk: Desk = load("res://desk.tscn").instantiate()
	root.add_child(desk)
	for i in 3:
		await process_frame
	var view := desk.view
	view._fit(true)
	check("brief open", is_instance_valid(desk._overlay))
	var o: Control = desk._overlay
	check("brief on screen", Rect2(Vector2.ZERO, desk.size).encloses(Rect2(o.position, o.size)),
		"%s %s" % [o.position, o.size])
	desk._close_overlay()

	var sec := desk.sec
	for k: String in ["crest", "width", "slope", "toe"]:
		var before := [sec.crest, sec.crest_width, sec.cot, sec.toe_top]
		var p: Vector2 = view.w2s(view._grip_points()[k])
		var delta: Vector2 = {crest = Vector2(0, -40), width = Vector2(40, 0),
			slope = Vector2(-40, 0), toe = Vector2(0, -30)}[k]
		_mouse(view, p)
		check("hover " + k, view._hover == k, view._hover)
		_press(view, p, true)
		_mouse(view, p + delta)
		_press(view, p + delta, false)
		check("drag " + k, before != [sec.crest, sec.crest_width, sec.cot, sec.toe_top], str(before))
	check("crest up", sec.crest > 8.0, str(sec.crest))
	check("gentler", sec.cot > 2.0, str(sec.cot))

	# Pickers: the heavier armour clears the armour check of the 1 in 25 years storm.
	desk._good_design()
	desk._changed()
	check("good design ready", desk._hero.text == "Ready to build", desk._hero.text)
	(desk._options.armour as OptionButton).item_selected.emit(3)   # Heavy 1-3 t
	check("light armour fails", desk._hero.text.begins_with("The armour fails"), desk._hero.text)
	desk._good_design()
	desk._changed()
	check("design step done", desk._tabs.design.state == Checks.GOOD, str(desk._tabs.design.state))
	check("next step offered", desk._next.visible and desk._next.text.contains("Quarry"), desk._next.text)

	# Undo and redo: a change made long enough after the last one is its own step.
	desk._last_at = -10000
	var cot_was := desk.sec.cot
	desk.sec.cot += 0.5
	desk._changed()
	desk.undo()
	check("undo", is_equal_approx(desk.sec.cot, cot_was), str(desk.sec.cot))
	desk.redo()
	check("redo", is_equal_approx(desk.sec.cot, cot_was + 0.5), str(desk.sec.cot))
	desk.undo()

	# Keys: 3 opens the quarry, 2 comes back.
	for k: Key in [KEY_3, KEY_2]:
		var e := InputEventKey.new()
		e.keycode = k
		e.pressed = true
		desk._unhandled_input(e)
		check("key %s" % OS.get_keycode_string(k), desk.page == Desk.PAGES[k - KEY_1], desk.page)

	# Quarry page: the chart shows, blasting lowers the cost, a storm sends you back to the design.
	desk._set_page("quarry")
	check("quarry page", desk.qview.visible and not view.visible and desk._quarry_box.visible)
	var before_cost: String = desk._hero_sub.text
	var plus_blast: Button = (desk._rows.q_blasts as Label).get_parent().get_child(3)
	for i in 10:
		plus_blast.pressed.emit()
	check("ten blasts", int(desk.qp.blasts) == 10, str(desk.qp.blasts))
	check("blasting changes the cost", desk._hero_sub.text != before_cost, desk._hero_sub.text)
	check("piles listed", desk._piles.get_child_count() >= 3)
	desk._set_page("design")
	check("design page", view.visible and not desk.qview.visible)

	# Storm: plays to the end, then back to the design.
	var done := [false]
	view.storm_done.connect(func(_r: Dictionary) -> void: done[0] = true)
	desk._test_storm(0)
	var t := 0
	while not done[0] and t < 3000:
		view._process(1.0 / 30.0)
		t += 1
		if t % 30 == 0:
			await process_frame
	check("storm ends", done[0])
	# The sea keeps running after the report, and no more stones go.
	var moved := view.storm_moved()
	var swash_t: float = view.swash.t
	for i in 300:
		view._process(1.0 / 30.0)
	check("the sea runs on after the report", view.swash != null and view.swash.t > swash_t + 5.0
		and view.swash.h.size() > 0 and not is_nan(view.swash.h[0]), str(view.swash.t - swash_t))
	check("no more stones after the report", view.storm_moved() == moved)
	# Only the sea side loses stones: the harbour side's outer row is all still there.
	var front_x: float = sec.outline()[1].x
	var rear_before := (Rocks.armour_rows(sec, "front" if sec.rear != "" else "", sec.armour_g(),
		sec.armour_t(), sec.toe_outline(), 11)[0]
		as Array).filter(func(s: PackedVector2Array) -> bool: return Rocks.centre(s).x > front_x).size()
	var rear_after := view._rocks.armour_out.filter(func(s: PackedVector2Array) -> bool: return Rocks.centre(s).x > front_x).size()
	check("harbour side untouched", rear_after == rear_before, "%d of %d" % [rear_after, rear_before])
	var rear_stones: Array = view._rocks.rear_out
	check("lighter harbour-side stones drawn on the harbour side", sec.rear != "" and rear_stones.size() > 0
		and rear_stones.all(func(s: PackedVector2Array) -> bool: return Rocks.centre(s).x > front_x),
		"%s, %d" % [sec.rear, rear_stones.size()])
	check("stones lost", view._rocks.lost.size() + view._rocks.falling.size() > 0)
	await process_frame
	var labels := desk._storm_box.find_children("*", "Label", true, false)
	check("storm report", labels.size() >= 3)
	check("controls locked in a storm", (desk._options.armour as OptionButton).disabled)
	var back: Button = desk._storm_box.find_children("*", "Button", true, false)[-1]
	back.pressed.emit()
	check("controls back", not (desk._options.armour as OptionButton).disabled)
	check("view designing", view.storm.is_empty())

	# Harbour page: the map gets solved, dragging the head changes the layout, checks follow.
	desk._set_page("harbour")
	var hp := desk.harbour
	var waited := 0
	while hp.result == null and waited < 2000:
		await process_frame
		waited += 1
	check("harbour solved", hp.result != null and hp._hero.text.begins_with("Quay calm"), hp._hero.text)
	check("good layout keeps the quay calm", hp.result != null and hp.result.rough_days() <= 20.0)
	var hv := hp.view
	hv._fit()
	var grip: Vector2 = hv.w2s(hv._head_at())
	_mouse(hv, grip)
	check("hover head", hv._hot)
	_press(hv, grip, true)
	_mouse(hv, hv.w2s(Vector2(250, -40)))
	_press(hv, hv.w2s(Vector2(250, -40)), false)
	check("head dragged", float(desk.site.length) == 250.0 and float(desk.site.angle) == 10.0,
		"%s %s" % [desk.site.length, desk.site.angle])
	check("old answer dropped", hp.result == null)
	waited = 0
	while hp.result == null and waited < 2000:
		await process_frame
		waited += 1
	check("short and open is rough", desk._hero.text == "The quay is too rough", desk._hero.text)
	hp.set_layout(Examples.LAYOUT.length, Examples.LAYOUT.angle)

	# Build page: hire, start, days go by, a coming storm stops the clock, and it gets finished.
	desk._set_page("build")
	var bp := desk.builder
	check("build page", bp.visible and not desk._panel.visible and not view.visible)
	check("nothing hired, can't start", bp._go.disabled)
	for id: String in ["trucks", "hopper", "side", "crane350", "barge", "barge"]:
		(bp._fleet[id].plus as Button).pressed.emit()
	check("hired", int(bp.build.fleet.barge) == 2 and not bp._go.disabled)
	check("every layer has plant", bp.build.stuck().is_empty(), str(bp.build.stuck()))
	bp._go.pressed.emit()
	check("running", bp.playing and bp.build.started)
	var stops := 0
	var crest := sec.crest
	for i in 1000:
		if bp.build.finished():
			break
		if not bp.playing:
			stops += 1
			bp._go.pressed.emit()
		bp.one_day()
	check("built", bp.build.finished() and not bp.playing, "%d days" % bp.build.day)
	bp.refresh()
	check("report", bp._hero.text.begins_with("Built in") and bp._again.visible, bp._hero.text)
	sec.crest += 1.0      # a later design change must not touch the job under way
	desk._set_page("design")
	desk._set_page("build")
	check("built as drawn", bp.build.sec.crest == crest and bp.build.finished())

	# Lifetime page: the built breakwater lives its years; the score is weighed on many lives.
	var scores := []
	desk.lifer.scored.connect(func(s: Dictionary) -> void: scores.append(s))
	desk._set_page("lifetime")
	var lp := desk.lifer
	check("lifetime page", lp.visible and not bp.visible and lp._built and lp._sec.crest == crest)
	check("built cost", absf(lp._build_cost - bp.build.final_cost()) < 1.0)
	waited = 0
	while scores.is_empty() and waited < 600:
		await process_frame
		waited += 1
	check("scored", scores.size() == 1 and scores[0].built, str(scores))
	check("stars shown", lp._card.visible)
	lp._go.pressed.emit()
	check("playing", lp.playing)
	for i in 200:
		lp._process(0.2)
	check("life over", not lp.playing and lp.view.now >= lp.life.years and lp._hero.text.ends_with("years on"), lp._hero.text)
	(lp._policy_buttons.never as Button).pressed.emit()
	check("new plan, new life", lp._policy == "never" and lp.view.now == 0.0 and not lp._card.visible)

	# Drawings: the sheets of the design as it stands.
	desk._set_page("drawings")
	check("drawings page", desk.drawings.visible and desk.drawings.sheet.sec == sec)
	for s: String in DrawingSheet.SHEETS:
		desk.drawings.show_sheet(s)
		await process_frame
	check("scale picked", DrawingSheet.pick_scale(Vector2(120, 30), Vector2(300, 140)) == 500)

	# Whiteboard: only in the Engineer view; written for the design as it stands; no "Next".
	desk._eng.button_pressed = false
	check("whiteboard hidden", not desk._tabs.whiteboard.visible)
	desk._eng.button_pressed = true
	check("whiteboard offered", desk._tabs.whiteboard.visible)
	desk._set_page("whiteboard")
	await process_frame
	check("whiteboard page", desk.board.visible and not desk.view.visible and not desk._next.visible)
	check("whiteboard boards", desk.board.board_count() == Workings.boards(desk.site, sec).size(),
		str(desk.board.board_count()))
	check("whiteboard laid out", desk.board.canvas.custom_minimum_size.y > desk.board.size.y * 0.5)
	desk._eng.button_pressed = false
	check("engineer off leaves the whiteboard", desk.page == "design")

	# Folding the controls away gives the drawing the room; the verdict stays.
	await process_frame
	var tall := desk.view.size.y
	desk._fold.pressed.emit()
	await process_frame
	await process_frame
	check("folded: controls gone, verdict kept", not desk._design_box.visible and not desk._checks_col.visible
		and desk._hero.is_visible_in_tree() and desk._fold.text == "Show the controls")
	check("folded: a bigger drawing", desk.view.size.y > tall + 150.0, "%.0f -> %.0f" % [tall, desk.view.size.y])
	desk._set_page("quarry")
	check("folded on the quarry page too", not desk._quarry_box.visible and not desk._piles_col.visible)
	desk._set_page("design")
	desk._fold.pressed.emit()
	check("unfolded", desk._design_box.visible and desk._checks_col.visible and desk._storm_box.visible)

	desk._set_page("build")
	bp._again.pressed.emit()
	check("build again follows the design", not bp.build.started and bp.build.sec.crest == crest + 1.0)
	print("built with %d stops for storms" % stops)

	print("ALL PASS" if fails == 0 else "%d FAILED" % fails)
	quit(fails)


func _mouse(view: Control, p: Vector2) -> void:
	var e := InputEventMouseMotion.new()
	e.position = p
	view._gui_input(e)


func _press(view: Control, p: Vector2, down: bool) -> void:
	var e := InputEventMouseButton.new()
	e.position = p
	e.button_index = MOUSE_BUTTON_LEFT
	e.pressed = down
	view._gui_input(e)
