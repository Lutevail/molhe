class_name DrawingsPage
extends VBoxContainer
## The Drawings page: the design as issued sheets (DrawingSheet), and saving them.

var sheet: DrawingSheet
var _buttons := {}
var _saved: Label


func setup() -> void:
	add_theme_constant_override("separation", 0)
	sheet = DrawingSheet.new()
	sheet.size_flags_vertical = Control.SIZE_EXPAND_FILL
	sheet.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(sheet)
	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", Palette.panel_box(Palette.PANEL, 14))
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 8)
	panel.add_child(h)
	var group := ButtonGroup.new()
	for i in DrawingSheet.SHEETS.size():
		var s: String = DrawingSheet.SHEETS[i]
		var b := Button.new()
		b.text = "%d  %s" % [i + 1, DrawingSheet.TITLES[s]]
		b.toggle_mode = true
		b.button_group = group
		b.button_pressed = s == sheet.sheet
		b.custom_minimum_size.y = 40
		b.pressed.connect(show_sheet.bind(s))
		h.add_child(b)
		_buttons[s] = b
	var save := BuildPage.button("Save as pictures", _save)
	save.custom_minimum_size.y = 40
	save.tooltip_text = "All the sheets, A3 at 150 dots per inch"
	h.add_child(save)
	_saved = BuildPage.muted()
	_saved.text = "Scroll to zoom in, drag to move."
	_saved.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	h.add_child(_saved)
	add_child(panel)


func open(site: Dictionary, sec: Section) -> void:
	sheet.show_design(site, sec)


func show_sheet(s: String) -> void:
	sheet.sheet = s
	sheet.zoom = 1.0
	sheet.pan = Vector2.ZERO
	for k: String in _buttons:
		_buttons[k].set_pressed_no_signal(k == s)
	sheet.queue_redraw()


## Next to the game's exe when it is exported, else in the user folder.
static func folder() -> String:
	if OS.has_feature("template"):
		return OS.get_executable_path().get_base_dir().path_join("drawings")
	return ProjectSettings.globalize_path("user://drawings")


func _save() -> void:
	var keep := sheet.sheet
	var paths := []
	for s: String in DrawingSheet.SHEETS:
		sheet.sheet = s
		var p: String = await sheet.save_png(folder())
		paths.append(p)
	sheet.sheet = keep
	sheet.queue_redraw()
	var ok := paths.filter(func(p: String) -> bool: return p.ends_with(".png"))
	_saved.text = "Saved %d sheets in %s" % [ok.size(), folder()] if ok.size() == paths.size() else paths[0]
