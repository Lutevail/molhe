extends SceneTree
## Saves the three drawing sheets at full size (2480 x 1754, A3 at 150 dpi) to look at them
## closely. Needs a window (not --headless):
##   godot --path . -s tools/sheets.gd -- out=<folder> [site=brando] [sec.<field>=<value>] [bend=30] [angle=-10] [length=375]


func _init() -> void:
	_go.call_deferred()


func _go() -> void:
	var out := ProjectSettings.globalize_path("user://sheets")
	var site_id := "brando"
	for a in OS.get_cmdline_user_args():
		if a.begins_with("out="):
			out = a.get_slice("=", 1)
		elif a.begins_with("site="):
			site_id = a.get_slice("=", 1)
	var site: Dictionary = Site.find(site_id).duplicate(true)
	var sec: Section
	if site_id == "brando":
		sec = Examples.good()
	else:
		sec = Finder.design(site)
	site.merge(Examples.LAYOUTS.get(site_id, {}), true)
	for a in OS.get_cmdline_user_args():
		var k := a.get_slice("=", 0)
		var v := a.get_slice("=", 1)
		if k.begins_with("sec."):
			var f := k.trim_prefix("sec.")
			sec.set(f, float(v) if sec.get(f) is float else v)
		elif k in ["bend", "angle", "length"]:
			site[k] = float(v)
	var sheet := DrawingSheet.new()
	sheet.size = Vector2(1240, 877)   # its own window copy; the saved one is drawn full size
	root.add_child(sheet)
	sheet.show_design(site, sec)
	for s: String in DrawingSheet.SHEETS:
		sheet.sheet = s
		print(await sheet.save_png(out))
	quit()
