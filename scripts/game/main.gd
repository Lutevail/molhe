extends Control
## The game: the menu of sites, and the desk for the one picked. Renders and tests that name a
## page, a site or a design go straight to the desk.

var menu: Menu
var desk: Desk


func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	var args := OS.get_cmdline_user_args()
	var site_id := ""
	for a in args:
		if a.begins_with("site="):
			site_id = a.get_slice("=", 1)
	for a in args:
		if site_id == "" and (a.begins_with("page=") or a == "design=good"):
			site_id = "brando"
	if site_id != "":
		# A render or a test: it starts from nothing and keeps the player's own save untouched.
		Save.path_override = ProjectSettings.globalize_path("user://molhe_render_save.json")
		DirAccess.remove_absolute(Save.path_override)
	Save.load_all()
	if site_id != "":
		_open(site_id)
	else:
		_menu()


func _menu() -> void:
	if is_instance_valid(desk):
		desk.queue_free()
		desk = null
	menu = Menu.new()
	menu.set_anchors_preset(Control.PRESET_FULL_RECT)
	menu.picked.connect(_open)
	add_child(menu)


func _open(id: String) -> void:
	if is_instance_valid(menu):
		menu.queue_free()
		menu = null
	desk = Desk.new()
	desk.site_id = id
	desk.set_anchors_preset(Control.PRESET_FULL_RECT)
	desk.leave.connect(_menu)
	add_child(desk)
