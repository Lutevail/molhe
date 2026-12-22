class_name Palette
## Colour tokens (the only place colours are defined) and the shared UI theme.

const BG := Color("10171e")
const PANEL := Color("16202a")
const RAISED := Color("1f2b37")
const LINE := Color("2b3946")
const TEXT := Color("dbe4ec")
const MUTED := Color("8796a4")
const ACCENT := Color("4fb3d9")
const GOOD := Color("6cc48a")
const WARN := Color("e0a83a")
const BAD := Color("e05a4f")
# The section, drawn on squared paper.
const PAPER := Color("1b232b")
const GRID := Color("232d37")
const GRID_MAJOR := Color("2c3844")
const SEA := Color("2a6f95")
const SEA_DEEP := Color("173b52")
const SURFACE := Color("8fd3ef")
const FOAM := Color("e8f6fc")
const BED := Color("4a4234")
const BED_LINE := Color("8a7a5c")
const ARMOUR := Color("8d939a")
const ARMOUR_LINE := Color("c9ced3")
const UNDER := Color("6e747b")
const UNDER_LINE := Color("a5abb1")
const TOE := Color("7d8389")
const REAR := Color("848a91")   # lighter harbour-side armour, between armour and underlayer
const CORE := Color("4b4f55")
const CORE_SPECK := Color("62676e")
const SAND := Color("8a7650")
const SAND_SPECK := Color("a8916a")
const DIM := Color("b8c4cf")      # dimension lines and level labels
const GRIP := Color("5aa0ff")
const LOAD_LOW := Color("3b6f8f")    # cross-section heatmap: little wave load
const LOAD_HIGH := Color("e05a4f")   # most wave load
const CONCRETE := Color("a8a49a")
const CONCRETE_LINE := Color("d8d4ca")
# Quarry piles, heaviest first; the last one is quarry run.
const PILES := [Color("c9b46a"), Color("6cc48a"), Color("a98be0"), Color("e08a5a"), Color("8796a4")]
# The building site from above.
const LAND := Color("5d5540")
const ROAD := Color("b9b2a0")
const MACHINE := Color("e0a83a")
const HULL := Color("d8dee4")
const HULL_DARK := Color("6d7a86")
# Harbour map: wave heights 0, 0.5, 1, 2 and 4 m, calm and dark to rough and bright.
const HEIGHTS := [Color("17324f"), Color("2a6f95"), Color("5fae9e"), Color("e0b45a"), Color("d8503f")]
const CURVE := Color("4fb3d9")
# Drawing sheets: ink on paper, as printed.
const SHEET := Color("f3f0e8")
const INK := Color("1d2228")
const INK_SOFT := Color("6b7480")
const INK_WATER := Color("2f6f9a")
const INK_RED := Color("b23a30")
# The engineer's whiteboard: marker on a white board in an aluminium frame.
const BOARD := Color("f4f6f4")
const BOARD_SMUDGE := Color("e7ebea")   # the ghost of old writing wiped off
const BOARD_FRAME := Color("9aa3ab")
const BOARD_FRAME_DARK := Color("6f7880")
const MARKER := Color("23272c")
const MARKER_BLUE := Color("1f4f9a")
const MARKER_FADED := Color("6d7680")
const MARKER_GREEN := Color("2c7a4b")
const MARKER_AMBER := Color("b0700f")
const MARKER_RED := Color("b8322a")


## Makes b the screen's main action.
static func primary(b: Button) -> Button:
	b.theme_type_variation = "PrimaryButton"
	return b


## Colour of pile i out of n (quarry run, the last, always grey).
static func pile_color(i: int, n: int) -> Color:
	return PILES[-1] if i == n - 1 else PILES[i % (PILES.size() - 1)]


static func state_color(state: int) -> Color:
	return [GOOD, WARN, BAD][state]


## The same states in marker, dark enough to read on the white board.
static func marker_color(state: int) -> Color:
	return [MARKER_GREEN, MARKER_AMBER, MARKER_RED][state]


## Flat buttons and fields; nothing under 14.
static func theme() -> Theme:
	var t := Theme.new()
	t.default_font_size = 14
	t.set_color("font_color", "Label", TEXT)
	for state in ["normal", "hover", "pressed", "disabled", "focus"]:
		var sb := StyleBoxFlat.new()
		sb.bg_color = {normal = RAISED, hover = LINE, pressed = Color("2f6f8f"),
			disabled = Color(RAISED, 0.45), focus = RAISED}[state]
		sb.set_corner_radius_all(4)
		sb.content_margin_left = 10
		sb.content_margin_right = 10
		sb.content_margin_top = 6
		sb.content_margin_bottom = 6
		if state == "focus":
			sb.draw_center = false
		for type in ["Button", "OptionButton"]:
			t.set_stylebox(state, type, sb)
	# The one main action on a screen: filled with the accent.
	t.set_type_variation("PrimaryButton", "Button")
	for state in ["normal", "hover", "pressed", "disabled", "focus"]:
		var sb := StyleBoxFlat.new()
		sb.bg_color = {normal = Color("2f7fa6"), hover = Color("3a93bf"), pressed = Color("276b8c"),
			disabled = Color(RAISED, 0.45), focus = Color("2f7fa6")}[state]
		sb.set_corner_radius_all(4)
		sb.content_margin_left = 14
		sb.content_margin_right = 14
		sb.content_margin_top = 6
		sb.content_margin_bottom = 6
		t.set_stylebox(state, "PrimaryButton", sb)
	t.set_color("font_color", "PrimaryButton", Color.WHITE)
	t.set_color("font_hover_color", "PrimaryButton", Color.WHITE)
	t.set_color("font_pressed_color", "PrimaryButton", Color.WHITE)
	t.set_color("font_focus_color", "PrimaryButton", Color.WHITE)
	t.set_color("font_disabled_color", "PrimaryButton", MUTED)
	for type in ["Button", "OptionButton", "CheckButton"]:
		t.set_color("font_color", type, TEXT)
		t.set_color("font_hover_color", type, TEXT)
		t.set_color("font_pressed_color", type, TEXT)
		t.set_color("font_disabled_color", type, MUTED)
		t.set_font_size("font_size", type, 14)
	var pop := StyleBoxFlat.new()
	pop.bg_color = PANEL
	pop.border_color = LINE
	pop.set_border_width_all(1)
	pop.set_corner_radius_all(4)
	pop.set_content_margin_all(6)
	t.set_stylebox("panel", "PopupMenu", pop)
	var pick := StyleBoxFlat.new()
	pick.bg_color = Color("2f6f8f")
	pick.set_corner_radius_all(3)
	t.set_stylebox("hover", "PopupMenu", pick)
	t.set_color("font_color", "PopupMenu", TEXT)
	t.set_color("font_hover_color", "PopupMenu", TEXT)
	t.set_font_size("font_size", "PopupMenu", 14)
	var tip := StyleBoxFlat.new()
	tip.bg_color = RAISED
	tip.set_corner_radius_all(4)
	tip.set_content_margin_all(8)
	t.set_stylebox("panel", "TooltipPanel", tip)
	t.set_color("font_color", "TooltipLabel", TEXT)
	return t


static func panel_box(color := PANEL, margin := 16) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = color
	sb.set_corner_radius_all(6)
	sb.set_content_margin_all(margin)
	return sb
