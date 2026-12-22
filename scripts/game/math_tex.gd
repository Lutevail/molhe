class_name MathTeX
extends RefCounted
## A small TeX-style maths typesetter for the whiteboard: formulas look as LaTeX sets them,
## in Cambria Math (Windows' maths font; letters in italic, numbers and names upright).
## Understands: x^{..} and x_{..}, \frac{a}{b}, \sqrt{x}, \left( .. \right), \text{..}, Greek
## (\alpha, \Delta ...), \times \cdot \le \ge \to \approx \minus \deg, upright function names
## (\exp \min \max \ln \sin \cos \tan \log), spaces \, \; \quad. Anything else is set as it is.
## parse() gives a tree of plain dictionaries, layout() a box {w, asc, desc, ops} measured from
## its baseline, draw() puts a box on a canvas item.

const SIZES := [17, 14, 12]   # text, fraction parts, scripts (the game's type scale)
const GREEK := {alpha = "α", beta = "β", gamma = "γ", delta = "δ", Delta = "Δ", xi = "ξ",
	rho = "ρ", pi = "π", mu = "μ", theta = "θ", sigma = "σ", eta = "η", lambda = "λ", phi = "φ",
	omega = "ω", nu = "ν", tau = "τ"}
const SYMBOLS := {times = "×", cdot = "·", le = "≤", ge = "≥", to = "→", approx = "≈",
	minus = "−", deg = "°", infty = "∞", lt = "<", gt = ">", propto = "∝", ldots = "…"}
const FUNCS := ["exp", "min", "max", "ln", "sin", "cos", "tan", "cot", "log", "sinh", "tanh"]
const REL := "=≤≥→≈<>∝"
const BIN := "+−×·"
const SPACES := {",": 0.17, ";": 0.28, " ": 0.25, "quad": 1.0}

static var _up: SystemFont
static var _it: SystemFont


static func upright() -> Font:
	if _up == null:
		_up = SystemFont.new()
		_up.font_names = PackedStringArray(["Cambria Math", "Cambria", "Times New Roman"])
	return _up


static func italic() -> Font:
	if _it == null:
		_it = SystemFont.new()
		_it.font_names = PackedStringArray(["Cambria", "Cambria Math", "Times New Roman"])
		_it.font_italic = true
	return _it


# ---------------------------------------------------------------- parsing

## The tree of a formula, and "" or what was wrong with it.
static func parse(src: String) -> Dictionary:
	var st := {src = src, i = 0, error = ""}
	var row := _row(st, "")
	if st.i < src.length() and st.error == "":
		st.error = "unexpected '%s' at %d" % [src[st.i], st.i]
	return {row = row, error = st.error}


static func _row(st: Dictionary, stop: String) -> Array:
	var out := []
	var src: String = st.src
	while st.i < src.length():
		var c := src[st.i]
		if stop == "}" and c == "}":
			st.i += 1
			return out
		if stop == "right" and src.substr(st.i, 6) == "\\right":
			return out
		if c == "}":
			st.error = "a } with no {"
			return out
		if c == "^" or c == "_":
			st.i += 1
			var arg := _arg(st)
			if out.is_empty():
				out.append({t = "sym", s = "", cls = "ord"})
			var last: Dictionary = out[-1]
			if last.t != "script":
				last = {t = "script", base = last, sup = null, sub = null}
				out[-1] = last
			last["sup" if c == "^" else "sub"] = arg
			continue
		var n := _atom(st)
		if not n.is_empty():
			out.append(n)
	if stop == "}":
		st.error = "a { with no }"
	elif stop == "right":
		st.error = "\\left with no \\right"
	return out


## One argument of ^, _, \frac or \sqrt: a {group} or a single atom.
static func _arg(st: Dictionary) -> Array:
	var src: String = st.src
	while st.i < src.length() and src[st.i] == " ":
		st.i += 1
	if st.i >= src.length():
		st.error = "a missing argument"
		return []
	if src[st.i] == "{":
		st.i += 1
		return _row(st, "}")
	var n := _atom(st)
	return [] if n.is_empty() else [n]


static func _atom(st: Dictionary) -> Dictionary:
	var src: String = st.src
	var c := src[st.i]
	if c == " ":
		st.i += 1
		return {}
	if c == "{":
		st.i += 1
		return {t = "group", body = _row(st, "}")}
	if c == "\\":
		return _command(st)
	if c.is_valid_int() or c == ".":
		var j: int = st.i
		while j < src.length() and (src[j].is_valid_int() or (src[j] == "." and j + 1 < src.length() and src[j + 1].is_valid_int())):
			j += 1
		var s := src.substr(st.i, maxi(j - st.i, 1))
		st.i += s.length()
		return {t = "sym", s = s, cls = "ord"}
	st.i += 1
	if (c >= "a" and c <= "z") or (c >= "A" and c <= "Z"):
		return {t = "sym", s = c, cls = "ord", italic = true}
	if c == "-":
		c = "−"
	elif c == "*":
		c = "×"
	return {t = "sym", s = c, cls = _class(c)}


static func _class(c: String) -> String:
	if REL.contains(c):
		return "rel"
	if BIN.contains(c):
		return "bin"
	if c in [",", ";"]:
		return "punct"
	return "ord"


static func _command(st: Dictionary) -> Dictionary:
	var src: String = st.src
	st.i += 1
	var j: int = st.i
	while j < src.length() and ((src[j] >= "a" and src[j] <= "z") or (src[j] >= "A" and src[j] <= "Z")):
		j += 1
	if j == st.i:   # \, \; \  \{ \} \%
		var c := src[st.i] if st.i < src.length() else ""
		st.i += 1
		if SPACES.has(c):
			return {t = "space", em = SPACES[c]}
		return {t = "sym", s = c, cls = "ord"}
	var name := src.substr(st.i, j - st.i)
	st.i = j
	match name:
		"frac":
			var a := _arg(st)
			return {t = "frac", num = a, den = _arg(st)}
		"sqrt":
			return {t = "sqrt", body = _arg(st)}
		"text", "mathrm":
			if st.i >= src.length() or src[st.i] != "{":
				st.error = "\\%s needs {" % name
				return {}
			var k := src.find("}", st.i)
			if k < 0:
				st.error = "a { with no }"
				return {}
			var s := src.substr(st.i + 1, k - st.i - 1)
			st.i = k + 1
			return {t = "sym", s = s, cls = "ord"}
		"left":
			var l := src[st.i] if st.i < src.length() else "("
			st.i += 1
			var body := _row(st, "right")
			st.i += 6   # \right
			var r := src[st.i] if st.i < src.length() else ")"
			st.i += 1
			return {t = "fence", body = body, l = l, r = r}
		"quad":
			return {t = "space", em = SPACES.quad}
	if GREEK.has(name):
		var g: String = GREEK[name]
		return {t = "sym", s = g, cls = "ord", italic = g == g.to_lower()}
	if SYMBOLS.has(name):
		var s: String = SYMBOLS[name]
		return {t = "sym", s = s, cls = _class(s)}
	if name in FUNCS:
		return {t = "sym", s = name, cls = "op"}
	st.error = "unknown \\%s" % name
	return {t = "sym", s = "\\" + name, cls = "ord"}


## A long formula in pieces that may go on separate lines: cut before each = that is outside
## every {group} and \left..\right, so "a = b = c" gives "a", "= b", "= c".
static func split_rel(src: String) -> PackedStringArray:
	var out := PackedStringArray()
	var depth := 0
	var start := 0
	var i := 0
	while i < src.length():
		var c := src[i]
		if c == "{":
			depth += 1
		elif c == "}":
			depth -= 1
		elif c == "\\":
			if src.substr(i, 5) == "\\left":
				depth += 1
			elif src.substr(i, 6) == "\\right":
				depth -= 1
			i += 2   # skip the escaped character (\{ \} \%) or a command's first letter
			continue
		elif c == "=" and depth == 0 and i > start:
			out.append(src.substr(start, i - start).strip_edges())
			start = i
		i += 1
	out.append(src.substr(start).strip_edges())
	return out


# ---------------------------------------------------------------- layout

## Box of a formula at the base size (level 0 = 17 px).
static func layout(src: String, level := 0) -> Dictionary:
	return _layout_row(parse(src).row, level)


static func _fs(level: int) -> int:
	return SIZES[mini(level, SIZES.size() - 1)]


static func _layout_row(row: Array, level: int) -> Dictionary:
	var fs := _fs(level)
	var box := {w = 0.0, asc = fs * 0.7, desc = fs * 0.2, ops = []}
	var prev := ""   # class of the atom before
	for n: Dictionary in row:
		var cls: String = n.get("cls", "ord")
		if n.t == "script":
			cls = n.base.get("cls", "ord")
		if cls == "bin" and (prev == "" or prev in ["bin", "rel", "open", "punct"]):
			cls = "ord"   # a sign: −1, not a − b
		var gap := 0.0
		if prev != "":
			if cls == "rel" or prev == "rel":
				gap = 0.28
			elif cls == "bin" or prev == "bin":
				gap = 0.22
			elif prev == "punct":
				gap = 0.17
			elif cls == "op" or prev == "op":
				gap = 0.12
		if level > 0:
			gap *= 0.6
		box.w += gap * fs
		var b := _layout_node(n, level)
		_place(box, b, box.w, 0.0)
		box.w += b.w
		box.asc = maxf(box.asc, b.asc)
		box.desc = maxf(box.desc, b.desc)
		prev = cls
		if n.t == "sym" and String(n.s) in ["(", "["]:
			prev = "open"
	return box


static func _layout_node(n: Dictionary, level: int) -> Dictionary:
	var fs := _fs(level)
	var rule := maxf(1.2, fs / 14.0)
	var axis := fs * 0.26   # the maths axis: fraction bars and the middle of brackets
	match n.t:
		"group":
			return _layout_row(n.body, level)
		"space":
			return {w = float(n.em) * fs, asc = 0.0, desc = 0.0, ops = []}
		"sym":
			var f := italic() if n.get("italic", false) else upright()
			var s: String = n.s
			var w := f.get_string_size(s, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
			if n.get("italic", false):
				w += fs * 0.04   # italic correction
			return {w = w, asc = f.get_ascent(fs) * 0.78, desc = f.get_descent(fs) * 0.6,
				ops = [{k = "t", p = Vector2.ZERO, s = s, f = f, fs = fs}]}
		"frac":
			var lv := mini(level + 1, SIZES.size() - 1)
			var a := _layout_row(n.num, lv)
			var b := _layout_row(n.den, lv)
			var gap := fs * 0.14
			var w := maxf(a.w, b.w) + fs * 0.3
			var box := {w = w, ops = []}
			var up: float = axis + rule / 2.0 + gap + a.desc
			var down: float = -axis + rule / 2.0 + gap + b.asc
			_place(box, a, (w - a.w) / 2.0, -up)
			_place(box, b, (w - b.w) / 2.0, down)
			box.ops.append({k = "l", pts = PackedVector2Array([Vector2(fs * 0.08, -axis), Vector2(w - fs * 0.08, -axis)]), w = rule})
			box.asc = up + a.asc
			box.desc = down + b.desc
			return box
		"sqrt":
			var b := _layout_row(n.body, level)
			var gap := fs * 0.12
			var top: float = -(b.asc + gap + rule / 2.0)
			var bot: float = b.desc
			var rw := fs * 0.62
			var box := {w = rw + b.w + fs * 0.12, asc = b.asc + gap + rule, desc = b.desc + rule, ops = []}
			box.ops.append({k = "l", w = rule, pts = PackedVector2Array([
				Vector2(fs * 0.04, lerpf(top, bot, 0.6)), Vector2(rw * 0.28, lerpf(top, bot, 0.5)),
				Vector2(rw * 0.55, bot), Vector2(rw, top), Vector2(box.w, top)])})
			_place(box, b, rw + fs * 0.06, 0.0)
			return box
		"script":
			var base := _layout_node(n.base, level)
			var box := {w = base.w, asc = base.asc, desc = base.desc, ops = []}
			_place(box, base, 0.0, 0.0)
			var lv := SIZES.size() - 1
			var tall: bool = n.base.t in ["frac", "fence", "sqrt"]
			var sw := 0.0
			if n.sup != null:
				var s := _layout_row(n.sup, lv)
				var u := maxf(fs * 0.42, base.asc - s.asc * 0.5) if tall else fs * 0.42
				_place(box, s, base.w + fs * 0.03, -u)
				box.asc = maxf(box.asc, u + s.asc)
				sw = s.w
			if n.sub != null:
				var s := _layout_row(n.sub, lv)
				var v := maxf(fs * 0.2, base.desc * 0.8) if tall else fs * 0.2
				_place(box, s, base.w + fs * (0.0 if n.base.get("italic", false) else 0.03), v)
				box.desc = maxf(box.desc, v + s.desc)
				sw = maxf(sw, s.w)
			box.w = base.w + sw + fs * 0.05
			return box
		"fence":
			var b := _layout_row(n.body, level)
			var half := maxf(maxf(b.asc - axis, b.desc + axis), fs * 0.5) + fs * 0.06
			var pw := fs * 0.34
			var box := {w = 2.0 * pw + b.w + fs * 0.08, asc = axis + half, desc = half - axis, ops = []}
			box.ops.append({k = "l", w = rule, pts = _paren(Vector2(pw * 0.15, 0), pw * 0.7, -axis, half, false)})
			box.ops.append({k = "l", w = rule, pts = _paren(Vector2(box.w - pw * 0.15, 0), pw * 0.7, -axis, half, true)})
			_place(box, b, pw + fs * 0.04, 0.0)
			return box
	return {w = 0.0, asc = 0.0, desc = 0.0, ops = []}


## A round bracket as a curve: its middle at x = at.x (the outer side), its tips depth inwards.
static func _paren(at: Vector2, depth: float, mid: float, half: float, right: bool) -> PackedVector2Array:
	var pts := PackedVector2Array()
	for k in 17:
		var t := k / 8.0 - 1.0
		pts.append(Vector2(at.x + depth * t * t * (-1.0 if right else 1.0), mid + t * half))
	return pts


static func _place(into: Dictionary, b: Dictionary, dx: float, dy: float) -> void:
	for op: Dictionary in b.ops:
		var o := op.duplicate()
		if o.k == "t":
			o.p = op.p + Vector2(dx, dy)
		else:
			var pts := PackedVector2Array()
			for p in op.pts:
				pts.append(p + Vector2(dx, dy))
			o.pts = pts
		into.ops.append(o)


## Draws a box with its baseline's left end at pos.
static func draw(ci: CanvasItem, box: Dictionary, pos: Vector2, col: Color) -> void:
	for op: Dictionary in box.ops:
		if op.k == "t":
			ci.draw_string(op.f, pos + op.p, op.s, HORIZONTAL_ALIGNMENT_LEFT, -1, op.fs, col)
		else:
			var pts := PackedVector2Array()
			for p in op.pts:
				pts.append(pos + p)
			ci.draw_polyline(pts, col, op.w, true)
