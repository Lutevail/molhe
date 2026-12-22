class_name Section
extends RefCounted
## A rubble-mound breakwater cross-section: what the player chooses, and what follows from it
## (shape, layer thicknesses, areas, permeability, cost). x runs from the sea (left) to the
## harbour (right), y is the level in m above chart datum. Nothing here draws.

const KT := 0.91          # layer thickness coefficient, double standard layer (Table 3.9)
const POROSITY := 0.32    # layer porosity nv for the same (Table 3.9)
const REAR_COT := 1.5     # rear slope, not attacked by waves
const TOE_FRONT_COT := 1.5

var seabed := -14.0       # m CD
var crest := 8.0          # armour crest level, m CD
var crest_width := 6.0    # m
var cot := 2.0            # front slope 1:cot
var armour := "HMA3000-6000"
var under := "HMA300-1000"   # "" = armour straight on the core
var core := "quarry_run"
var toe := "HMA1000-3000"    # "" = no toe berm
var toe_top := -10.0      # m CD
var rear := ""            # harbour-side armour below the crest; "" = the same as the front
var head := ""            # roundhead armour; "" = the same as the trunk
var head_shape := "round"  # Roundhead.SHAPES
var head_cot := 0.0       # side slope of the head, 1:head_cot; 0 = as the trunk
var wall := 0.0           # crown wall: its top above the armour crest, m; 0 = no wall
var wall_width := 5.0     # m, its base, standing at the harbour side of the crest
var apron := 0.0          # m of toe berm laid wider on the bed against scour (Scour)
## M50 of each rock grading as delivered (Supply.plan's stones), kg; empty = the standard's
## lowest M50 (design checks). Set only on a copy for the breakwater's life, never the player's.
var stones := {}

## The last HEAD_LEN m of the breakwater is the roundhead; going round it needs HEAD_AREA
## times the trunk's armour per m (both game values: a half cone of the trunk's slope, Fig 6.15).
const HEAD_LEN := 30.0
const HEAD_AREA := 1.6

## Everything the player chooses.
const FIELDS := ["seabed", "crest", "crest_width", "cot", "armour", "under", "core", "toe",
	"toe_top", "rear", "head", "wall", "wall_width", "head_shape", "head_cot", "apron"]


func duplicate_section() -> Section:
	var s := Section.new()
	copy_from(self, s)
	s.stones = stones.duplicate()
	return s


static func copy_from(from: Section, to: Section) -> void:
	for k: String in FIELDS:
		to.set(k, from.get(k))


func height() -> float:
	return crest - seabed


# ---------------------------------------------------------------- crown wall

const RHO_CONCRETE := 2400.0   # kg/m3, plain mass concrete
const WALL_STEPS := [0.0, 4.0, 0.5]        # height above the armour crest: least, most, step (game limits)
const WALL_WIDTHS := [3.0, 12.0, 0.5]      # base width (game limits)


func has_wall() -> bool:
	return wall > 0.0


## Highest point of the section: the wall's top, or the armour crest. Overtopping is reckoned
## from here (the freeboard Rc of the crown wall, section 5.1.1.3).
func top() -> float:
	return crest + wall if has_wall() else crest


## The wall is cast in place on the underlayer (section 5.2.2.12), so its base lies one armour
## layer below the armour crest; that much of its face is covered by the armour (dc,prot).
func wall_base() -> float:
	return crest - armour_t()


## Armour crest left in front of the wall (Pedersen's berm width), m.
func wall_berm() -> float:
	return maxf(crest_width - wall_width, 0.0)


## The wall's corners [sea-side foot, sea-side top, harbour-side top, harbour-side foot] in the
## section's x and level; empty without a wall. A plain block: no slab or key (game shape).
func wall_outline() -> PackedVector2Array:
	var o := outline()
	if not has_wall() or o.is_empty():
		return PackedVector2Array()
	var x1 := o[2].x
	var x0 := x1 - minf(wall_width, crest_width)
	return PackedVector2Array([Vector2(x0, wall_base()), Vector2(x0, top()), Vector2(x1, top()), Vector2(x1, wall_base())])


## Concrete per m of breakwater, m3.
func wall_volume() -> float:
	return minf(wall_width, crest_width) * (top() - wall_base()) if has_wall() else 0.0


## Dn50 of a material: as delivered when stones says, else Gradings.dn50.
func dn_of(g: Dictionary) -> float:
	if stones.has(g.get("id", "")) and not Gradings.is_unit(g):
		return Stability.dn50(float(stones[g.id]), Gradings.density(g))
	return Gradings.dn50(g)


func armour_dn() -> float:
	return dn_of(Gradings.find(armour))


func under_dn() -> float:
	return dn_of(Gradings.find(under)) if under != "" else 0.0


func toe_dn() -> float:
	return dn_of(Gradings.find(toe)) if toe != "" else 0.0


func armour_g() -> Dictionary:
	return Gradings.find(armour)


func head_g() -> Dictionary:
	return Gradings.find(head) if head != "" else armour_g()


## Concrete units instead of rock.
func concrete() -> bool:
	return Gradings.is_unit(armour_g())


## Layer thickness t = n kt Dn (Eq 3.25): two layers of rock, or the units' own n and kt.
func armour_t() -> float:
	var g := armour_g()
	return float(g.get("layers", 2)) * float(g.get("kt", KT)) * armour_dn()


func armour_porosity() -> float:
	return float(armour_g().get("nv", POROSITY))


## The harbour-side slope below the crest: its own lighter armour, or the front's.
func rear_g() -> Dictionary:
	return Gradings.find(rear) if rear != "" else armour_g()


func rear_dn() -> float:
	return dn_of(rear_g())


func rear_t() -> float:
	var g := rear_g()
	return float(g.get("layers", 2)) * float(g.get("kt", KT)) * rear_dn()


## The level where the rear armour starts: the front armour covers the crest and wraps down
## the harbour side to the bottom of its own layer.
func rear_top() -> float:
	return crest - armour_t()


func under_t() -> float:
	return 2.0 * KT * under_dn()


## Notional permeability P (Fig 5.39): 0.1 impermeable core, 0.4 underlayer on a permeable
## core, 0.5 armour straight on a permeable core.
func permeability() -> float:
	if not Gradings.find(core).get("permeable", true):
		return 0.1
	return 0.4 if under != "" else 0.5


## Roughness for overtopping: the units' own (Table 5.10), or rock on a permeable or
## impermeable core.
func roughness() -> float:
	if concrete():
		return float(armour_g().rough)
	return Overtopping.ROUGH_PERMEABLE if Gradings.find(core).get("permeable", true) \
		else Overtopping.ROUGH_IMPERMEABLE


## The outline shrunk inward by d on the front slope and the crest and by dr (d when left out)
## on the rear slope; the bed stays: the outer shape for d = 0, the top of the underlayer for
## the armour thicknesses, the core under both.
## Front toe, front crest, rear crest, rear toe. Empty when nothing is left inside.
func outline(d := 0.0, dr := -1.0) -> PackedVector2Array:
	if dr < 0.0:
		dr = d
	var h := height()
	var f := d * sqrt(1.0 + cot * cot)
	var r := dr * sqrt(1.0 + REAR_COT * REAR_COT)
	var top := h - d
	var x_rear := cot * h + crest_width + REAR_COT * h   # outer rear toe
	var a := Vector2(f, 0.0)
	var b := Vector2(cot * top + f, top)
	var c := Vector2(x_rear - REAR_COT * top - r, top)
	var e := Vector2(x_rear - r, 0.0)
	if top <= 0.0 or c.x <= b.x:
		return PackedVector2Array()
	return _to_levels(PackedVector2Array([a, b, c, e]))


## The outline(d, dr) as a line, all of it (part "") or split at rear_top(): "front" runs over
## the front slope and crest and down the rear to rear_top, "rear" from there to the bed.
func line(d: float, dr: float, part := "") -> PackedVector2Array:
	var o := outline(d, dr)
	if part == "" or o.is_empty():
		return o
	var c := o[2]
	var e := o[3]
	var y := rear_top()
	if c.y <= y:
		return PackedVector2Array([o[0], o[1], c]) if part == "front" else PackedVector2Array()
	var cut := c.lerp(e, (c.y - y) / (c.y - e.y))
	return PackedVector2Array([o[0], o[1], c, cut]) if part == "front" else PackedVector2Array([cut, e])


## The toe berm in front of the armour: up to toe_top, three stones wide on top (the usual
## minimum, section 6.1) and apron m more where the bed scours.
func toe_outline() -> PackedVector2Array:
	if toe == "" or toe_top <= seabed:
		return PackedVector2Array()
	var ht := toe_top - seabed
	var w := 3.0 * toe_dn() + apron
	return _to_levels(PackedVector2Array([
		Vector2(-w - TOE_FRONT_COT * ht, 0.0), Vector2(-w, ht), Vector2(cot * ht, ht), Vector2(0, 0)]))


func _to_levels(pts: PackedVector2Array) -> PackedVector2Array:
	for i in pts.size():
		pts[i].y += seabed
	return pts


static func area(pts: PackedVector2Array) -> float:
	var s := 0.0
	for i in pts.size():
		var p := pts[i]
		var q := pts[(i + 1) % pts.size()]
		s += p.x * q.y - q.x * p.y
	return absf(s) / 2.0


## Cross-section areas (m2 per m of breakwater) of each layer.
## The rear armour is the band of the rear slope below rear_top (0 when it is the front's).
func areas() -> Dictionary:
	var ta := armour_t()
	var tr := rear_t()
	var tu := under_t()
	var outer := area(outline(0.0))
	var below_armour := area(outline(ta, tr))
	var core_a := area(outline(ta + tu, tr + tu))
	var rear_a := 0.0
	if rear != "":
		rear_a = tr * sqrt(1.0 + REAR_COT * REAR_COT) * maxf(rear_top() - seabed, 0.0)
	return {armour = outer - below_armour - rear_a, rear = rear_a, under = below_armour - core_a,
		core = core_a, toe = area(toe_outline())}


## Tonnes per m of breakwater, by layer.
func tonnes() -> Dictionary:
	var a := areas()
	var rock := Stability.RHO_ROCK * (1.0 - POROSITY) / 1000.0
	var arm := Gradings.density(armour_g()) * (1.0 - armour_porosity()) / 1000.0
	var rg := rear_g()
	var back := Gradings.density(rg) * (1.0 - float(rg.get("nv", POROSITY))) / 1000.0
	var core_g := Gradings.find(core)
	return {armour = a.armour * arm, rear = a.rear * back, under = a.under * rock, toe = a.toe * rock,
		core = a.core * float(core_g.get("bulk", 1800)) / 1000.0}


## The material id each layer is made of ("" for a layer left out).
func layer_ids() -> Dictionary:
	return {armour = armour, rear = rear, under = under, toe = toe, core = core}


## Euro per m of breakwater with everything bought in at market price (no own quarry).
func cost_per_m() -> float:
	var t := tonnes()
	var ids := layer_ids()
	var c := 0.0
	for layer: String in ids:
		if ids[layer] != "":
			c += t[layer] * float(Gradings.find(ids[layer]).get("price", 0))
	return c
