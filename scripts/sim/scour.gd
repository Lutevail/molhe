class_name Scour
## Scour of a sandy bed in front of the breakwater (Rock Manual section 5.2.2.9, toe width in
## section 6.1): waves reflected off the slope stir the sand at its foot and dig a hole there.
## The toe berm is the defence: laid wide on the bed it works as a falling apron, its stones
## rolling into the hole and lining it. Deeper than the apron can line, the hole undermines the
## armour's foot and the slope slips. On a rock bed nothing happens.
##
## The hole: Eq 5.191 puts the deepest scour at about the highest unbroken wave the depth holds
## (for steep, reflecting walls), and the manual adds that scour goes with the reflection
## coefficient; so here hole = Cr Hmax, with Cr from Postma (Eq 5.73). Waves that hardly reach
## the bed (deep water, kh large) stir less: a share 1/sinh(kh), at most 1 (the bed's orbital
## velocity against shallow water's). The hole grows towards that depth over a storm with a time
## scale of HOURS. The cover: the manual asks an apron at least three times as wide as the hole
## is deep (revetments, section 6.1), so a toe covers a hole up to a third of its width on the
## bed. These are game readings of rules of thumb, not a morphodynamic model.

const HMAX := 1.8     # Hmax/Hs, about 1000 waves of a Rayleigh sea (section 4.2.4)
const BREAK := 0.78   # the highest wave a flat bed's depth holds, H/h (sites now use break_at)


## The highest wave the depth h holds on the site's bed, H/h: Goda's breaker index (Eq 4.102)
## with the bottom slope and the peak period's deep-water length.
static func break_at(site: Dictionary, h: float, tm: float) -> float:
	return Waves.breaker_index(h, Overtopping.foreshore(site), Waves.TP_PER_TM * tm)
const WIDTH := 3.0    # apron width per m of hole depth (section 6.1)
const HOURS := 4.0    # hours for a hole to get two thirds of its way (game value)
const APRON := [0.0, 40.0, 1.0]   # extra toe width on the bed the player can lay: least, most, step


static func on_sand(site: Dictionary) -> bool:
	return String(site.get("bed", "rock")) == "sand"


## What the slope sends back (Postma, Eq 5.73), in the storm's own steepness.
static func reflection(s: Section, hs: float, tm: float) -> float:
	var steep := Stability.steepness(hs, tm)
	return clampf(0.081 * pow(s.permeability(), -0.14) * pow(s.cot, -0.78) * pow(steep, -0.44), 0.05, 0.9)


## The hole a storm digs at the toe: {depth, eq, hmax, cr, kh, reach, h}. level: the still
## water during the storm (the design water level when left out).
static func hole(site: Dictionary, s: Section, storm: Dictionary, level := NAN) -> Dictionary:
	if is_nan(level):
		level = float(site.water_level)
	var h := maxf(level - s.seabed, 0.5)
	var hs := float(storm.hs)
	var tm := float(storm.tm)
	var brk := break_at(site, h, tm)
	var hmax := minf(HMAX * hs, brk * h)
	var cr := reflection(s, hs, tm)
	var kh := Waves.wavenumber(TAU / tm, h) * h
	var reach := minf(1.0, 1.0 / sinh(kh))
	var eq := cr * hmax * reach
	var depth := eq * (1.0 - exp(-float(storm.get("hours", 6.0)) / HOURS))
	return {depth = depth, eq = eq, hmax = hmax, brk = brk, cr = cr, kh = kh, reach = reach, h = h}


## The toe's width on the bed, seaward of the armour's foot, m.
static func toe_width(s: Section) -> float:
	var t := s.toe_outline()
	return -t[0].x if not t.is_empty() else 0.0


## The deepest hole the toe can line, m.
static func covered(s: Section) -> float:
	return toe_width(s) / WIDTH


## Extra toe width (Section.apron, in APRON steps) to line the design storm's hole.
static func apron_for(site: Dictionary, s: Section) -> float:
	var need: float = float(hole(site, s, Site.worst(site)).depth) * WIDTH - (toe_width(s) - s.apron)
	return clampf(ceilf(maxf(need, 0.0) / APRON[2]) * APRON[2], APRON[0], APRON[1])


## Armour damage when the hole undermines the foot by u m: the slope's foot slips down into it,
## a wedge u high and u cot long (game reading), as Sd = area / Dn50^2 (Eq 5.129).
static func slip(s: Section, u: float) -> float:
	if u <= 0.0:
		return 0.0
	var dn := s.armour_dn()
	return u * u * s.cot / 2.0 / (dn * dn)
