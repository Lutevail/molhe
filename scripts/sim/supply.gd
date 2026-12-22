class_name Supply
## Where every tonne comes from and what the whole job costs: the own quarry's blasts make
## what they make; the rest is bought at market price; what is left over is sold cheaply;
## concrete units are cast. All prices are game values.

const DRILL := 15.0         # euro per m of hole drilled
const EXPLOSIVE := 1.5      # euro per kg
const HANDLING := 3.0       # euro per tonne blasted: loading, hauling, sorting
## Placing own stone, euro per tonne (market prices already include it).
const PLACE := {armour = 10.0, rear = 8.0, under = 6.0, toe = 6.0, core = 3.0}
const SELL_SHARE := 0.3     # sorted surplus sells for this share of the market price
const SELL_SPARE := 8.0     # euro per tonne for unsorted spare sizes and oversize
const SELL_FINES := 2.0     # euro per tonne for fines (aggregate)


## The roundhead's armour beyond what the trunk's tonnage already counts: {id: t}. With its own
## grading, the head's share of the trunk armour moves to that grading.
static func head_tonnes(site: Dictionary, sec: Section) -> Dictionary:
	var length := float(site.length)
	var trunk_t: float = sec.tonnes().armour
	var at_head := trunk_t * minf(Section.HEAD_LEN, length)
	var g := sec.head_g()
	var whole := at_head * Roundhead.area_factor(site, sec) * Gradings.density(g) / Gradings.density(sec.armour_g())
	if sec.head == "":
		return {sec.armour: whole - at_head}
	return {sec.armour: -at_head, sec.head: whole}


## The plan for a section on a site with a quarry plan qp (Quarry.DEFAULT keys).
## Returns {demand, made, short, surplus: {id: t}, blast, blasted, spare, fines,
## cost: {blasting, handling, placing, bought, concrete, wall, sold}, total}.
static func plan(site: Dictionary, sec: Section, plan_in: Dictionary) -> Dictionary:
	var qp := Quarry.DEFAULT.duplicate()
	qp.merge(plan_in, true)
	var length: float = site.length
	var t := sec.tonnes()
	var ids := sec.layer_ids()
	var demand := {}
	for layer: String in ids:
		var id: String = ids[layer]
		if id != "" and t[layer] > 0.0:
			demand[id] = demand.get(id, 0.0) + t[layer] * length
	var head := head_tonnes(site, sec)
	for id: String in head:
		demand[id] = demand.get(id, 0.0) + head[id]

	var rock: Dictionary = site.get("quarry", {})
	var blasts := int(qp.get("blasts", 0)) if not rock.is_empty() else 0
	var b := Quarry.blast(rock, qp) if not rock.is_empty() else {}
	var made := {}
	var blasted := 0.0
	var spare := 0.0
	var fines := 0.0
	var pile_m50 := {}   # M50 of the stones each own pile gets, kg
	if blasts > 0 and b.ok:
		blasted = b.tonnes * blasts
		var pl := Quarry.piles(sec, b, String(qp.get("sort", "standard")))
		for p: Dictionary in pl:
			if p.hi > p.lo:
				pile_m50[p.id] = Quarry.pile_m50(b.m50, b.n_rrm, p.lo, p.hi)
		var f := Quarry.split(b.m50, b.n_rrm, pl)
		for k: String in f:
			if k == "spare":
				spare = f[k] * blasted
			elif k == "fines":
				fines = f[k] * blasted
			else:
				made[k] = f[k] * blasted

	var cost := {blasting = 0.0, handling = 0.0, placing = 0.0, bought = 0.0, concrete = 0.0, sold = 0.0,
		wall = sec.wall_volume() * length * CrownWall.PRICE}   # the crown wall, cast on site
	if blasted > 0.0:
		var holes := float(blasts * Quarry.HOLES_PER_BLAST)
		cost.blasting = holes * ((float(qp.bench) + Quarry.SUBDRILL) * DRILL + float(b.charge_kg) * EXPLOSIVE)
		cost.handling = blasted * HANDLING
	var short := {}
	var surplus := {}
	var stones := {}
	var shipped := float(site.get("price_factor", 1.0))   # stone brought in from far away
	for id: String in demand:
		var g := Gradings.find(id)
		var need: float = demand[id]
		var price := float(g.get("price", 0)) * (1.0 if Gradings.is_unit(g) else shipped)
		if Gradings.is_unit(g):
			cost.concrete += need * price
			continue
		var own := minf(made.get(id, 0.0), need)
		stones[id] = delivered(g, own, need - own, float(pile_m50.get(id, 0.0)))
		if need - own > 1e-6:
			short[id] = need - own
		cost.bought += (need - own) * price
		# Placing own stone, by the layers that use it.
		for layer: String in ids:
			if ids[layer] == id:
				cost.placing += own / need * t[layer] * length * PLACE[layer]
		if head.has(id) and sec.head != "":
			cost.placing += own / need * head[id] * PLACE.armour
	for id: String in made:
		var left: float = made[id] - minf(made[id], demand.get(id, 0.0))
		if left > 1e-6:
			surplus[id] = left
			cost.sold += left * float(Gradings.find(id).get("price", 0)) * SELL_SHARE
	cost.sold += spare * SELL_SPARE + fines * SELL_FINES
	var total: float = cost.blasting + cost.handling + cost.placing + cost.bought + cost.concrete + cost.wall - cost.sold
	return {demand = demand, made = made, short = short, surplus = surplus, blast = b,
		blasted = blasted, spare = spare, fines = fines, cost = cost, total = total, blasts = blasts,
		stones = stones, pile_m50 = pile_m50}


## The M50 a grading's stones have on the breakwater, kg: own tonnes at the own pile's M50 and
## bought tonnes at the middle of the standard's M50 range (a supplier delivers to the standard),
## mixed by weight on a log scale (game reading: stone masses spread log-normally).
static func delivered(g: Dictionary, own: float, bought: float, own_m50: float) -> float:
	var buy := (float(g.m50min) + float(g.m50max)) / 2.0 if g.has("m50min") else float(g.get("m50", 0.0))
	if own <= 0.0 or own_m50 <= 0.0:
		return buy
	if bought <= 0.0:
		return own_m50
	return exp((own * log(own_m50) + bought * log(buy)) / (own + bought))
