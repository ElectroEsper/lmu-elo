class_name GraphicParts
extends RefCounted
## Draws the race and rivalry pieces of an image (data: race_graphics.gd) with the look of its
## GraphicCard: colours, fonts, scale. The same pieces make the built-in graphics (Race result,
## Starting grid, Head to head, Round by round) and the blocks of custom graphics, so each takes the
## room it has: `w` (width) and `h` (height), in pixels at 1x (a post is 1080 wide).

const UP := Color("5cd68a")
const DOWN := Color("ef6b6b")
const GAP := 14.0     # between columns
const PAD := 18.0     # a row's inset

# Result columns: id -> [heading, width at 26 px type]
const COLS := {"gap": ["GAP", 104], "grid": ["GRID", 104], "gain": ["+/−", 66], "best": ["BEST LAP", 124], "pts": ["PTS", 56], "inc": ["INC", 52],
	"stops": ["STOPS", 74], "pens": ["PEN", 56], "elo": ["ELO", 64], "rating": ["RATING", 88], "laps": ["LAPS", 66], "led": ["LED", 56],
	"pace": ["PACE", 124], "car": ["CAR", 230],
	"wins": ["WINS", 72], "pod": ["POD", 58], "drop": ["DROP", 72], "kg": ["KG", 62], "team": ["TEAM", 170], "poles": ["POLES", 80], "p2": ["2ND", 56],
	"p3": ["3RD", 56], "races": ["RACES", 84], "dnfs": ["DNF", 58], "avg": ["AVG", 68], "last3": ["LAST 3", 150], "points": ["PTS", 62]}

var c: GraphicCard
var s := 1.0


func _init(card: GraphicCard) -> void:
	c = card
	s = card.s


# ---------- helpers ----------
func _vbox(sep: float) -> VBoxContainer:
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", int(sep * s))
	return v


func _hbox(sep: float) -> HBoxContainer:
	var b := HBoxContainer.new()
	b.add_theme_constant_override("separation", int(sep * s))
	return b


func _wide(x: Control, ratio := 1.0) -> Control:
	x.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	x.size_flags_stretch_ratio = ratio
	return x


# A row of an exact height (the usual panels grow with their text).
func _row(h: float, place := 0, lit := 0) -> Array:   # [panel, its row]
	var on := place >= 1 and place <= lit
	var tint: Color = GraphicCard.PODIUM[place - 1] if on else c.PANEL
	var p := c._panel(Color(tint, 0.18) if on else c.PANEL, tint if on else Color(0, 0, 0, 0))
	var sb: StyleBoxFlat = p.get_theme_stylebox("panel")
	sb.content_margin_top = 0
	sb.content_margin_bottom = 0
	sb.content_margin_left = PAD * s
	sb.content_margin_right = PAD * s
	p.custom_minimum_size = Vector2(0, h * s)
	var r := _hbox(GAP)
	p.add_child(r)
	return [p, r]


func heading(text: String, px := 30.0) -> Label:
	return c._label(text.to_upper(), px, c.HEAD.lightened(0.15), "title")


static func short_name(nm: String) -> String:
	var parts := nm.split(" ", false)
	return nm if parts.size() < 2 or parts[0].length() < 2 else parts[0].left(1) + ". " + " ".join(parts.slice(1))


# How many of each class's rows fit when `n` are asked for (0 = all): every class gives up its last ones evenly.
static func _fit_rows(sizes: Array, want: int, room: int) -> Array:
	var out := sizes.map(func(n): return mini(int(n), want) if want > 0 else int(n))
	while out.reduce(func(a, b): return a + b, 0) > room and out.max() > 1:
		out[out.find(out.max())] -= 1
	return out


# ---------- race result ----------
# classes: RaceGraphics.result(); cols: RESULT_ITEMS ids; rows 0 = as many as fit; lit: places coloured
func result(classes: Array, cols: Array, w: float, h: float, rows := 0, lit := 3, headed := true) -> Control:
	var side := w > 1300 and classes.size() > 1
	var holder: BoxContainer = _hbox(28) if side else _vbox(8)
	var n := classes.size()
	var cw := (w - 28 * (n - 1)) / n if side else w
	var fixed := (46.0 if headed else 0.0) + 32.0
	var room_h := (h - (fixed if side else fixed * n)) if h > 0 else 1e6
	var sizes := classes.map(func(x): return (x["rows"] as Array).size())
	var shown: Array
	if side:
		shown = sizes.map(func(k): return _fit_rows([k], rows, int(room_h / 32.0))[0])
	else:
		shown = _fit_rows(sizes, rows, int(room_h / 32.0))
	var most: int = shown.max() if side else shown.reduce(func(a, b): return a + b, 0)
	var row_h := clampf(room_h / maxf(most, 1) - 4.0, 28.0, 68.0) if h > 0 else 44.0
	for i in n:
		var v := _vbox(4)
		_wide(v)
		if headed:
			v.add_child(heading(str(classes[i]["label"]), 28))
		_result_table(v, (classes[i]["rows"] as Array).slice(0, shown[i]), cols, cw, row_h, lit)
		var left := int(sizes[i]) - int(shown[i])
		if left > 0 and rows == 0:
			v.add_child(c._label("+ %d more" % left, 20, c.MUTED, "regular"))
		holder.add_child(v)
	return holder


# Championship standings (CustomGraphic, block "standings").
func standings(rows: Array, cols: Array, w: float, h: float) -> Control:
	var v := _vbox(4)
	_result_table(v, rows, cols + ["points"], w, clampf((h - 32.0) / maxf(rows.size(), 1) - 4.0, 34.0, 60.0) if h > 0 else 46.0, 3)
	return v


func _result_table(into: VBoxContainer, rows: Array, cols: Array, w: float, row_h: float, lit: int) -> void:
	cols = cols.filter(func(k): return COLS.has(k) and rows.any(func(r): return _has(r, k)))
	# type size from the row height, then smaller until the names keep their room
	var fs := clampf(row_h * 0.56, 15.0, 32.0)
	var name_w := 0.0
	var short := false
	while true:
		var used := 2 * PAD + fs * 2.1 + GAP
		for k in cols:
			used += COLS[k][1] * fs / 26.0 + GAP
		name_w = w - used
		if name_w >= fs * 9.0 or fs <= 14.0:
			break
		if name_w >= fs * 6.5:
			short = true   # "G. Paret" before smaller type
			break
		fs -= 1.0
	short = short or name_w < fs * 9.0
	var head := _hbox(GAP)
	head.add_child(c._label("", fs * 0.7, c.MUTED, "bold", 0, fs * 2.1))
	head.add_child(_wide(c._label("DRIVER", fs * 0.7, c.MUTED, "bold")))
	for k in cols:
		head.add_child(c._label(COLS[k][0], fs * 0.7, c.MUTED, "bold", 0, COLS[k][1] * fs / 26.0, HORIZONTAL_ALIGNMENT_RIGHT))
	var m := MarginContainer.new()   # inset as the rows, so headings sit over their numbers
	m.add_theme_constant_override("margin_left", int(PAD * s))
	m.add_theme_constant_override("margin_right", int(PAD * s))
	m.add_child(head)
	into.add_child(m)
	for r in rows:
		var pr := _row(row_h, int(r["pos"]), lit)
		var on := int(r["pos"]) <= lit
		pr[1].add_child(c._label("P%d" % r["pos"], fs, GraphicCard.PODIUM[int(r["pos"]) - 1] if on and int(r["pos"]) <= 3 else c.MUTED, "title", 0, fs * 2.1))
		pr[1].add_child(c._fit(c._label(short_name(r["name"]) if short else str(r["name"]), fs, c.TEXT, "bold")))
		for k in cols:
			pr[1].add_child(_cell(r, k, fs, COLS[k][1] * fs / 26.0, cols))
		into.add_child(pr[0])


static func _has(r: Dictionary, k: String) -> bool:
	if r.has("cells"):
		return str(r["cells"].get(k, "")) != ""
	if k in ["best", "pace"]:
		return float(r[k]) > 0.0
	if k in ["gap", "car"]:
		return str(r[k]) != ""
	return r.get(k) != null


func _cell(r: Dictionary, k: String, fs: float, cw: float, cols: Array) -> Control:
	var col := c.TEXT
	var kind := "regular"
	var txt := "-"
	if r.has("cells"):   # ready as text (standings)
		var last: bool = k == cols[-1]
		return c._label(str(r["cells"].get(k, "-")), fs * 0.94, c.TEXT if last else c.MUTED, "bold" if last else "regular", 0, cw, HORIZONTAL_ALIGNMENT_RIGHT)
	match k:
		"gap":
			txt = str(r["gap"])
			col = c.MUTED
		"car":
			txt = str(r["car"]) if str(r["car"]) != "" else "-"
			col = c.MUTED
		"best", "pace":
			txt = LapRecords.lap_text(float(r[k])) if float(r[k]) > 0.0 else "-"
			if k == "best" and bool(r["fastest"]):   # the class's fastest lap
				col = c.accent
				kind = "bold"
		"gain", "elo":
			if r.get(k) != null:
				var v := roundi(float(r[k]))
				txt = "=" if v == 0 else ((("▲%d" if v > 0 else "▼%d") % absi(v)) if k == "gain" else "%+d" % v)
				col = c.MUTED if v == 0 else (UP if v > 0 else DOWN)
		"grid":
			if int(r["grid"]) > 0:
				var g := c._label("P%d" % int(r["grid"]), fs * 0.94, c.TEXT, "regular", 0, cw if cols.has("gain") else cw * 0.5, HORIZONTAL_ALIGNMENT_RIGHT)
				if cols.has("gain"):
					return g
				var box := _hbox(0)   # places won or lost beside it, unless they have their own column
				box.custom_minimum_size = Vector2(cw * s, 0)
				box.add_child(g)
				var move := _cell(r, "gain", fs, cw * 0.5, cols) as Label
				box.add_child(move)
				return box
		"pts":
			txt = str(int(r["pts"])) if r.get("pts") != null else "-"
			kind = "bold"
		_:
			if r.get(k) != null:
				txt = str(int(r[k]))
	var l := c._label(txt, fs * 0.94, col, kind, 0, cw, HORIZONTAL_ALIGNMENT_RIGHT)
	if k == "car":
		l.clip_text = true
		l.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	return l


# ---------- starting grid ----------
# Two by two, the right-hand side half a slot back, as on track.
func grid(classes: Array, cols: Array, w: float, h: float, headed := true) -> Control:
	var side := w > 1300 and classes.size() > 1
	var holder: BoxContainer = _hbox(36) if side else _vbox(16)
	var n := classes.size()
	var cw := (w - 36 * (n - 1)) / n if side else w
	var lines := classes.map(func(x): 
		var k: int = (x["rows"] as Array).size()   # an even field ends half a slot lower, on the right
		return ceilf(k / 2.0) + (0.5 if k % 2 == 0 else 0.0))
	var total: float = lines.max() if side else lines.reduce(func(a, b): return a + b, 0.0)
	var fixed := 46.0 if headed else 0.0
	var room := h - (fixed if side else (fixed + 16.0) * n)
	var slot := clampf(room / maxf(total, 1.0), 30.0, 128.0) if h > 0 else 58.0
	var gap := clampf(slot * 0.16, 4.0, 14.0)
	for x in classes:
		var v := _vbox(4)
		_wide(v)
		if headed:
			v.add_child(heading(str(x["label"]), 28))
		var both := _hbox(20)
		v.add_child(both)
		for k in 2:
			var col := _vbox(gap)
			_wide(col)
			both.add_child(col)
			if k == 1:   # half a slot back
				var back := Control.new()
				back.custom_minimum_size = Vector2(0, (slot * 0.5 - gap) * s)
				col.add_child(back)
			for i in range(k, (x["rows"] as Array).size(), 2):
				col.add_child(_slot(x["rows"][i], cols, slot - gap, (cw - 20) / 2.0))
		holder.add_child(v)
	return holder


func _slot(r: Dictionary, cols: Array, h: float, w: float) -> Control:
	var pole := int(r["pos"]) == 1
	var p := c._panel(Color(c.accent, 0.16) if pole else c.PANEL, Color(0, 0, 0, 0))
	var sb: StyleBoxFlat = p.get_theme_stylebox("panel")
	sb.border_width_top = maxi(int(4 * s), 1)
	sb.border_color = c.accent if pole else c.HEAD
	sb.content_margin_top = 0
	sb.content_margin_bottom = 0
	sb.content_margin_left = 14 * s
	sb.content_margin_right = 14 * s
	p.custom_minimum_size = Vector2(0, h * s)
	var fs := clampf(h * 0.40, 14.0, 30.0)
	var bits := PackedStringArray()
	for k in cols:
		var t := _slot_text(r, k)
		if t != "":
			bits.append(t)
	var two := bits.size() > 1 and h >= 52.0   # two figures or more: on a line under the name
	var info := " · ".join(bits)
	var room := w - 28 - fs * 1.7 - 12 - (0.0 if two else info.length() * fs * 0.52)
	var nm := str(r["name"])
	if nm.length() * fs * 0.60 > room:
		nm = short_name(nm)
	var row := _hbox(10)
	p.add_child(row)
	row.add_child(c._label(str(r["pos"]), fs * 1.1, c.accent if pole else c.MUTED, "title", 0, fs * 1.7))
	var who := c._fit(c._label(nm, fs, c.TEXT, "bold"))
	var tail := c._label(info, fs * (0.72 if two else 0.84), c.accent if pole else c.MUTED, "regular")
	if two:
		var v := _vbox(-2)
		_wide(v)
		v.alignment = BoxContainer.ALIGNMENT_CENTER
		v.add_child(who)
		v.add_child(c._fit(tail))
		row.add_child(v)
	else:
		row.add_child(who)
		row.add_child(tail)
	return p


static func _slot_text(r: Dictionary, k: String) -> String:
	match k:
		"gap":
			return str(r["gap"]) if str(r["gap"]) != "" else "no time"
		"time":
			return LapRecords.lap_text(float(r["time"])) if float(r["time"]) > 0.0 else "no time"
		"rating":
			return str(int(r["rating"])) if r.get("rating") != null else ""
		"champ":
			return "P%d in points" % int(r["champ"]) if int(r["champ"]) > 0 else ""
		"car":
			return str(r["car"])
	return ""


# ---------- head to head ----------
func duel(d: Dictionary, items: Array, w: float, h: float, by_round := true) -> Control:
	var tall := w < 1300 and (h > 800 or (h <= 0 and c.overlay.is_empty()))   # names on two lines
	var v := _vbox(10)
	var big := clampf(w / 19.0, 24.0, 52.0)
	var top := _hbox(10)
	for k in ["a", "b"]:
		var al := HORIZONTAL_ALIGNMENT_LEFT if k == "a" else HORIZONTAL_ALIGNMENT_RIGHT
		var side := _vbox(-4)
		_wide(side)
		side.add_child(c._label("P%d" % int(d[k]["place"]), big * 0.5, c.HEAD.lightened(0.15), "title", 0, 0.0, al))
		var parts := str(d[k]["name"]).split(" ", false, 1)
		for t in (parts if tall and parts.size() > 1 else PackedStringArray([str(d[k]["name"])])):
			var l := c._fit(c._label(t, big, c.TEXT, "title", 0, 0.0, al))
			side.add_child(l)
		top.add_child(side)
		if k == "a":
			top.add_child(c._label("VS", big * 0.8, c.MUTED, "title", 0, big * 2.0, HORIZONTAL_ALIGNMENT_CENTER))
	v.add_child(top)
	var ids := items.filter(func(i): return d["rows"].has(i))
	var room := h - (big * (3.3 if tall else 1.9) + 20) - (176.0 if by_round else 0.0)
	var each := clampf((room / maxf(ids.size(), 1) - 12.0) / 0.88, 40.0, 116.0) if h > 0 else 58.0
	for id in ids:
		var r: Array = d["rows"][id]
		var item := _vbox(2)
		var line := _hbox(10)
		var fs := each * 0.52
		line.add_child(c._label(str(r[0]), fs, c.accent if int(r[2]) > 0 else c.TEXT, "title", 0, w * 0.2))
		line.add_child(_wide(c._label(str(RaceGraphics.H2H_ITEMS[id]), fs * 0.66, c.MUTED, "regular", 0, 0.0, HORIZONTAL_ALIGNMENT_CENTER)))
		line.add_child(c._label(str(r[1]), fs, c.accent if int(r[2]) < 0 else c.TEXT, "title", 0, w * 0.2, HORIZONTAL_ALIGNMENT_RIGHT))
		item.add_child(line)
		var bars := _hbox(4)
		for k in 2:   # each side grows from the middle
			var better := int(r[2]) == (1 if k == 0 else -1)
			var track := ColorRect.new()
			track.color = c.PANEL
			track.custom_minimum_size = Vector2(0, maxf(each * 0.17, 6.0) * s)
			_wide(track)
			var bar := ColorRect.new()
			bar.color = c.accent if better else c.HEAD.darkened(0.15)
			bar.set_anchors_preset(Control.PRESET_FULL_RECT)
			var share := float(r[3 + k])
			bar.anchor_left = 1.0 - share if k == 0 else 0.0
			bar.anchor_right = 1.0 if k == 0 else share
			track.add_child(bar)
			bars.add_child(track)
		item.add_child(bars)
		v.add_child(item)
	if by_round and not (d["rounds"] as Array).is_empty():
		v.add_child(heading("Round by round", 26))
		var row := _hbox(8)
		var n: int = d["rounds"].size()
		for r in d["rounds"]:
			var both := int(r["a"]) > 0 and int(r["b"]) > 0
			row.add_child(_tile([[_place(r["a"]), c.accent if both and int(r["a"]) < int(r["b"]) else c.TEXT], [_place(r["b"]), c.accent if both and int(r["b"]) < int(r["a"]) else c.TEXT]],
				str(r["course"]), w / n))
		v.add_child(row)
	return v


static func _place(p: Variant) -> String:
	return "P%d" % int(p) if int(p) > 0 else "-"


# A small tile: a few bold lines and a caption, sized to its width.
func _tile(lines: Array, caption: String, w: float) -> Control:
	var p := c._panel(c.PANEL, Color(0, 0, 0, 0))
	var sb: StyleBoxFlat = p.get_theme_stylebox("panel")
	sb.content_margin_left = 4 * s
	sb.content_margin_right = 4 * s
	_wide(p)
	var v := _vbox(-2)
	p.add_child(v)
	for l in lines:
		v.add_child(c._label(str(l[0]), clampf(w * 0.2, 16.0, 32.0), l[1], "title", 0, 0.0, HORIZONTAL_ALIGNMENT_CENTER))
	var cap := c._fit(c._label(caption, clampf(w * 0.115, 10.0, 18.0), c.MUTED, "regular", 0, 0.0, HORIZONTAL_ALIGNMENT_CENTER))
	v.add_child(cap)
	return p


# A driver's place each round (RaceGraphics.driver_rounds).
func driver_rounds(rounds: Array, w: float) -> Control:
	var row := _hbox(8)
	for r in rounds:
		var txt := "DNF" if r["dnf"] else _place(r["pos"])
		row.add_child(_tile([[txt, DOWN if r["dnf"] else (GraphicCard.PODIUM[int(r["pos"]) - 1] if int(r["pos"]) in [1, 2, 3] else c.TEXT)]], str(r["course"]), w / rounds.size()))
	return row


# ---------- a season round by round ----------
func rounds(d: Dictionary, items: Array, w: float, h: float, tiles := true) -> Control:
	var v := _vbox(6)
	var classes: Array = d["classes"]
	var list: Array = d["rounds"]
	var show_tiles: Array = (d["tiles"] as Array) if tiles else []
	if classes.size() > 1 and w < 1300:   # a narrow image: one tile a class, its top winner if there is one
		var first := {}
		for t in show_tiles:
			if not first.has(t["cls"]):
				first[t["cls"]] = t
		show_tiles = first.values()
	var room := h - 34.0 - (124.0 if not show_tiles.is_empty() else 0.0)
	var row_h := clampf(room / maxf(list.size(), 1) - 6.0, 34.0, 128.0) if h > 0 else 60.0
	var fs := clampf(minf(row_h * (0.36 if items.size() > 0 else 0.5), w / 34.0), 15.0, 32.0)
	var ww := w * (0.62 if classes.size() > 2 else (0.56 if classes.size() == 2 else 0.4)) / maxf(classes.size(), 1)
	var head := _hbox(GAP)
	head.add_child(c._label("", fs * 0.75, c.MUTED, "bold", 0, fs * 1.9))
	head.add_child(_wide(c._label("TRACK", fs * 0.75, c.MUTED, "bold")))
	for cls in classes:
		head.add_child(c._label(LeagueSettings.label(cls).to_upper(), fs * 0.75, c.MUTED, "bold", 0, ww))
	var m := MarginContainer.new()
	m.add_theme_constant_override("margin_left", int(PAD * s))
	m.add_theme_constant_override("margin_right", int(PAD * s))
	m.add_child(head)
	v.add_child(m)
	for r in list:
		var to_come: bool = (r["wins"] as Dictionary).is_empty()
		var pr := _row(row_h)
		pr[1].add_child(c._label("R%d" % int(r["n"]), fs, c.MUTED, "title", 0, fs * 1.9))
		var tv := _vbox(-2)
		_wide(tv)
		tv.alignment = BoxContainer.ALIGNMENT_CENTER
		tv.add_child(c._fit(c._label(SeasonStory.short(str(r["course"])) if w < 1300 else str(r["course"]), fs, c.MUTED if to_come else c.TEXT, "bold")))
		if items.has("date") and str(r["date"]) != "":
			tv.add_child(c._label(str(r["date"]), fs * 0.68, c.MUTED, "regular"))
		pr[1].add_child(tv)
		for cls in classes:
			var e: Dictionary = r["wins"].get(cls, {})
			var cell := _vbox(-2)
			cell.custom_minimum_size = Vector2(ww * s, 0)
			cell.alignment = BoxContainer.ALIGNMENT_CENTER
			var nm := str(e.get("name", "-"))
			if items.has("margin") and str(e.get("margin", "")) != "":
				nm = "%s  %s" % [short_name(nm), e["margin"]]
			elif nm.length() * fs * 0.58 > ww:
				nm = short_name(nm)
			cell.add_child(c._fit(c._label(nm, fs, c.MUTED if to_come else c.TEXT, "bold")))
			var bits := PackedStringArray()
			for k in ["pole", "fastest"]:
				if items.has(k) and str(e.get(k, "")) != "":
					bits.append("%s: %s" % [k.capitalize() if k == "pole" else "FL", short_name(str(e[k]))])
			if not bits.is_empty():
				cell.add_child(c._fit(c._label(" · ".join(bits), fs * 0.68, c.MUTED, "regular")))
			pr[1].add_child(cell)
		v.add_child(pr[0])
	if not show_tiles.is_empty():
		var row := _hbox(12)
		for t in show_tiles:
			var p := c._panel(c.PANEL, Color(0, 0, 0, 0))
			_wide(p)
			var pv := _vbox(-2)
			p.add_child(pv)
			var line := _hbox(12)
			line.add_child(c._label(str(t["value"]), 44, c.accent, "title"))
			line.add_child(c._fit(c._label(short_name(str(t["name"])) if w < 1300 and not str(t["name"]).begins_with("diff") else str(t["name"]), 24 if w >= 1300 else 19, c.TEXT, "bold")))
			pv.add_child(line)
			pv.add_child(c._fit(c._label(str(t["line"]), 18 if w >= 1300 else 16, c.MUTED, "regular")))
			row.add_child(p)
		v.add_child(row)
	return v


# ---------- pieces for custom graphics only ----------
# Typical clean lap, as the gap to the quickest: a bar each.
func pace(classes: Array, rows: int, w: float) -> Control:
	var v := _vbox(6)
	for x in classes:
		if classes.size() > 1:
			v.add_child(heading(str(x["label"]), 26))
		var list: Array = (x["rows"] as Array).slice(0, rows)
		var top := maxf(float(list[-1]["off"]), 0.001)
		for i in list.size():
			var r: Dictionary = list[i]
			var pr := _row(40)
			var nw := minf(w * 0.4, 330.0)
			pr[1].add_child(c._label(short_name(r["name"]) if w < 700 else str(r["name"]), 23, c.TEXT, "bold", 0, nw))
			var box := Control.new()
			_wide(box)
			var bar := ColorRect.new()
			bar.color = c.accent if i == 0 else c.HEAD
			bar.anchor_right = maxf(float(r["off"]) / top, 0.02)
			bar.anchor_top = 0.35
			bar.anchor_bottom = 0.65
			box.add_child(bar)
			pr[1].add_child(box)
			pr[1].add_child(c._label(LapRecords.lap_text(float(r["pace"])) if i == 0 else "+%.2f" % float(r["off"]), 21, c.accent if i == 0 else c.MUTED, "bold", 0, 104, HORIZONTAL_ALIGNMENT_RIGHT))
			v.add_child(pr[0])
	return v


func next_race(d: Dictionary, w: float) -> Control:
	var p := c._panel(Color(c.accent, 0.12), c.accent)
	var row: BoxContainer = _hbox(20) if w > 700 else _vbox(8)
	p.add_child(row)
	var v := _vbox(2)
	_wide(v)
	row.add_child(v)
	v.add_child(c._label("NEXT RACE", 20, c.accent, "bold", 2))
	v.add_child(c._wrap(c._label(str(d["title"]), clampf(w / 24.0, 26.0, 42.0), c.TEXT, "title")))
	for l in d["lines"]:
		v.add_child(c._wrap(c._label(str(l), 22, c.MUTED, "regular")))
	if not (d["profile"] as Dictionary).is_empty():
		var m := GraphicCard.BrandMap.new()
		m.profile = d["profile"]
		m.accent = c.accent
		m.dark = c.BG
		m.scale_px = s
		m.custom_minimum_size = Vector2(260, 200) * s
		row.add_child(m)
	return p


# Number tiles [{"value", "label", "line"?}], at most `most` a row, the rows as even as can be.
func tiles(list: Array, most: int) -> Control:
	var g := GridContainer.new()
	g.columns = maxi(ceili(list.size() / ceilf(list.size() / float(most))), 1)
	g.add_theme_constant_override("h_separation", int(12 * s))
	g.add_theme_constant_override("v_separation", int(12 * s))
	for t in list:
		var p := c._panel(c.PANEL, Color(0, 0, 0, 0))
		_wide(p)
		var v := _vbox(0)
		p.add_child(v)
		v.add_child(c._fit(c._label(str(t["value"]), 40, c.accent, "title")))
		v.add_child(c._fit(c._label(str(t["label"]), 19, c.MUTED, "regular")))
		if str(t.get("line", "")) != "":
			v.add_child(c._fit(c._label(str(t["line"]), 19, c.TEXT, "bold")))
		g.add_child(p)
	return g


# Race highlights: [{"tag", "name", "text"}]
func highlights(list: Array, w: float) -> Control:
	var v := _vbox(6)
	for x in list:
		var r := _hbox(12)
		if w > 700:
			r.add_child(c._label(str(x["tag"]), 20, c.accent, "bold", 2, 214))
			r.add_child(c._fit(c._label("%s  ·  %s" % [x["name"], x["text"]], 24, c.TEXT, "regular")))
			v.add_child(r)
		else:
			v.add_child(c._label(str(x["tag"]), 17, c.accent, "bold", 2))
			v.add_child(c._fit(c._label("%s · %s" % [x["name"], x["text"]], 20, c.TEXT, "regular")))
	return v
