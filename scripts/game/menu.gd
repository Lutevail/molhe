class_name Menu
extends Control
## The first screen: the five sites in order, each with what makes it hard, the stars won so
## far, and whether it is open yet.

signal picked(site_id: String)

const HARD := {
	cala = "Small waves; people on the crest want it almost dry.",
	brando = "The Rock Manual's own example storm, a road on the crest, a quay to keep calm.",
	rasa = "Shallow water: waves break on the beach first (Eqs 5.139/5.140).",
	alta = "Stone from the mainland costs nearly twice as much.",
	fundo = "Deep water and Atlantic swell: a long, tall breakwater.",
}

var cards := {}   # site id -> its Start button


func _ready() -> void:
	theme = Palette.theme()
	var bg := ColorRect.new()
	bg.color = Palette.BG
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(bg)
	var margin := MarginContainer.new()
	margin.set_anchors_preset(Control.PRESET_FULL_RECT)
	for side in ["left", "right", "top", "bottom"]:
		margin.add_theme_constant_override("margin_" + side, 48)
	add_child(margin)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 16)
	margin.add_child(v)
	var title := BuildPage.label("Molhe", 32)
	v.add_child(title)
	var sub := BuildPage.muted()
	sub.text = "Lay out a harbour, design a rubble-mound breakwater with the Rock Manual's formulas, build it through the weather, and watch it face fifty years of storms."
	sub.add_theme_font_size_override("font_size", 17)
	v.add_child(sub)
	v.add_child(_gap(16))
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 16)
	row.size_flags_vertical = Control.SIZE_EXPAND_FILL
	v.add_child(row)
	var sites := Site.all()
	for i in sites.size():
		row.add_child(_card(i, sites[i]))
	var foot := HBoxContainer.new()
	foot.add_theme_constant_override("separation", 12)
	v.add_child(foot)
	var how := BuildPage.muted()
	how.text = "Each site opens once the one before it is built and has lived its years. Stars: safe over many lives, within budget, nothing oversized."
	how.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	foot.add_child(how)
	var ab := BuildPage.button("About", _about)
	ab.custom_minimum_size = Vector2(110, 40)
	foot.add_child(ab)


func _about() -> void:
	var dim := ColorRect.new()
	dim.color = Color(Palette.BG, 0.7)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(dim)
	var p := PanelContainer.new()
	p.add_theme_stylebox_override("panel", Palette.panel_box(Palette.PANEL, 28))
	p.custom_minimum_size.x = 560
	p.set_anchors_preset(Control.PRESET_CENTER)
	p.grow_horizontal = Control.GROW_DIRECTION_BOTH
	p.grow_vertical = Control.GROW_DIRECTION_BOTH
	dim.add_child(p)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 10)
	p.add_child(v)
	v.add_child(BuildPage.label("About Molhe", 17))
	for l: String in Desk.ABOUT:
		v.add_child(BuildPage.muted_text(l))
	var close := BuildPage.button("Close", dim.queue_free)
	close.size_flags_horizontal = Control.SIZE_SHRINK_END
	v.add_child(close)


func _gap(px: int) -> Control:
	var c := Control.new()
	c.custom_minimum_size.y = px
	return c


func _card(i: int, s: Dictionary) -> Control:
	var open := Save.is_open(i) or "unlock" in OS.get_cmdline_user_args()
	var p := PanelContainer.new()
	p.add_theme_stylebox_override("panel", Palette.panel_box(Palette.RAISED if open else Palette.PANEL, 20))
	p.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 8)
	p.add_child(v)
	var num := BuildPage.label("%d" % (i + 1), 17)
	num.add_theme_color_override("font_color", Palette.ACCENT if open else Palette.MUTED)
	v.add_child(num)
	var name_ := BuildPage.label(s.name, 22)
	if not open:
		name_.add_theme_color_override("font_color", Palette.MUTED)
	v.add_child(name_)
	var st := Site.worst(s)
	var facts := BuildPage.muted()
	facts.text = "%.0f m deep, waves %.1f m, budget %s" % [Site.depth(s), st.hs, Checks.money(float(s.budget))]
	v.add_child(facts)
	var story := BuildPage.label(String(HARD.get(s.id, s.story)))
	story.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	story.size_flags_vertical = Control.SIZE_EXPAND_FILL
	if not open:
		story.add_theme_color_override("font_color", Palette.MUTED)
	v.add_child(story)
	var stars := Stars.new(24)
	stars.earned = Save.stars(s.id)
	v.add_child(stars)
	var saved: Dictionary = Save.site(s.id)
	var b := Palette.primary(BuildPage.button("Continue" if saved.has("design") else "Start", func() -> void: picked.emit(s.id)))
	b.custom_minimum_size.y = 44
	b.disabled = not open
	if not open:
		b.text = "Opens after %s" % Site.all()[i - 1].name
	v.add_child(b)
	cards[s.id] = b
	return p
