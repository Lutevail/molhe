class_name BuildStretch
extends Node2D
## One stretch of the breakwater from above, in metres: x along it, y across (the section's x,
## so the sea is up). Each layer covers as much of the length as is finished. Redrawn only
## when that changes. All stones go to the graphics card in one call.

const LEAST := 1.7      # m: smaller stones are drawn this big, or they vanish
const BANDS := ["core_low", "core_high", "under_low", "armour_low", "toe", "under_high", "rear", "armour_high", "wall"]

var _build: Build
var _i := 0
var _seen := []


func setup(b: Build, i: int) -> void:
	_build = b
	_i = i
	_seen = []
	refresh()


func refresh() -> void:
	var now := BANDS.map(func(t: String) -> float: return _build.done[t][_i])
	if now != _seen:
		_seen = now
		queue_redraw()


## Strips of the plan a task fills: [y0, y1, level at y0, level at y1].
static func strips(b: Build, task: String) -> Array:
	var sec := b.sec
	var bed := sec.seabed
	var o := b.outer_outline()
	var u := b.under_outline()
	var c := b.core_outline()
	if c.is_empty():
		return []
	# A slope from the bed to the split, on the sea side and the harbour side.
	var low := func(shape: PackedVector2Array, rear: bool) -> Array:
		var out := [[shape[0].x, Build.front_at(shape, b.split), bed, b.split]]
		if rear:
			out.append([Build.rear_at(shape, b.split), shape[3].x, b.split, bed])
		return out
	# From the split up over the crest and down again to level y_end.
	var high := func(shape: PackedVector2Array, y_end: float) -> Array:
		return [[Build.front_at(shape, b.split), shape[1].x, b.split, shape[1].y],
			[shape[1].x, shape[2].x, shape[1].y, shape[1].y],
			[shape[2].x, Build.rear_at(shape, y_end), shape[1].y, y_end]]
	match task:
		"core_low":
			return [[c[0].x, Build.front_at(c, b.split), bed, b.split],
				[Build.front_at(c, b.split), Build.rear_at(c, b.split), b.split, b.split],
				[Build.rear_at(c, b.split), c[3].x, b.split, bed]]
		"core_high": return high.call(c, b.split)
		"under_low": return low.call(u, true)
		"under_high": return high.call(u, b.split)
		"armour_low": return low.call(o, sec.rear == "")
		"armour_high": return high.call(o, sec.rear_top() if sec.rear != "" else b.split)
		"rear": return [[Build.rear_at(o, sec.rear_top()), o[3].x, sec.rear_top(), bed]] if sec.rear != "" else []
		"wall":
			var w := sec.wall_outline()
			return [[w[0].x, w[3].x, w[1].y, w[1].y]] if w.size() > 0 else []
	var t := sec.toe_outline()
	return [[t[0].x, t[1].x, bed, sec.toe_top], [t[1].x, Build.front_at(o, sec.toe_top), sec.toe_top, sec.toe_top]] \
		if t.size() > 0 else []


func _colour(task: String) -> Color:
	var sec := _build.sec
	if task.begins_with("core"):
		return Palette.CORE_SPECK if Gradings.find(sec.core).get("permeable", true) else Palette.SAND
	if task.begins_with("under"):
		return Palette.UNDER_LINE
	if task == "toe":
		return Palette.TOE
	if task == "rear":
		return Palette.REAR
	return Palette.CONCRETE if sec.concrete() else Palette.ARMOUR_LINE


## Lit from the sea side, dimmed by the water over it.
func _shade(col: Color, level: float, slope: float) -> Color:
	var swl: float = _build.site.water_level
	var lit := col.lightened(0.12) if slope > 0.0 else (col.darkened(0.18) if slope < 0.0 else col)
	if level >= swl:
		return lit
	return lit.lerp(Palette.SEA_DEEP, clampf(0.35 + 0.45 * (swl - level) / Site.depth(_build.site), 0.0, 0.8))


func _draw() -> void:
	var pts := PackedVector2Array()
	var cols := PackedColorArray()
	var idx := PackedInt32Array()
	var length := _build.stretch
	for task: String in BANDS:
		var f: float = _build.done[task][_i]
		if f <= Build.EPS or _build.qty[task] <= 0.0:
			continue
		if task == "wall":    # cast concrete: a smooth band
			for s: Array in strips(_build, task):
				var x1w := length * f
				var at := pts.size()
				for v: Vector2 in [Vector2(0, s[0]), Vector2(x1w, s[0]), Vector2(x1w, s[1]), Vector2(0, s[1])]:
					pts.append(v)
					cols.append(Palette.CONCRETE)
				idx.append_array([at, at + 1, at + 2, at, at + 2, at + 3])
			continue
		var g := _build.material(task)
		var dn := maxf(Gradings.dn50(g) if Gradings.m50(g) > 0.0 else 0.2, LEAST)
		var rng := RandomNumberGenerator.new()
		rng.seed = hash([task, _i])
		var base := _colour(task)
		var x1 := length * f
		for s: Array in strips(_build, task):
			var y0: float = s[0]
			var y1: float = s[1]
			if y1 - y0 < 0.05:
				continue
			var slope := signf(float(s[3]) - float(s[2]))
			# The bed of the layer, darker, then its stones.
			var at := pts.size()
			for v: Vector2 in [Vector2(0, y0), Vector2(x1, y0), Vector2(x1, y1), Vector2(0, y1)]:
				pts.append(v)
				cols.append(_shade(base.darkened(0.4), s[2] if v.y == y0 else s[3], slope))
			idx.append_array([at, at + 1, at + 2, at, at + 2, at + 3])
			var row := 0
			var y := y0 + dn * 0.5
			while y < y1:
				var x := dn * (0.5 if row % 2 == 0 else 1.0)
				while x < length:
					# Drawn from the generator even when not built yet, so stones never jump.
					var c := Vector2(x + rng.randf_range(-0.15, 0.15) * dn, y + rng.randf_range(-0.15, 0.15) * dn)
					var turn := rng.randf() * TAU
					var tone := rng.randf_range(-0.10, 0.10)
					var r := dn * rng.randf_range(0.40, 0.52)
					if c.x < x1:
						var col := _shade(base.lightened(tone) if tone > 0.0 else base.darkened(-tone),
							lerpf(s[2], s[3], (y - y0) / (y1 - y0)), slope)
						at = pts.size()
						for q in 5:
							pts.append(c + Vector2.from_angle(turn + q * TAU / 5.0) * r * (1.0 if q % 2 == 0 else 0.86))
							cols.append(col)
						idx.append_array([at, at + 1, at + 2, at, at + 2, at + 3, at, at + 3, at + 4])
					x += dn
				y += dn * 0.9
				row += 1
	if pts.size() > 0:
		RenderingServer.canvas_item_add_triangle_array(get_canvas_item(), idx, pts, cols)
