class_name RulesView
extends HBoxContainer
## Settings > Rules: the championship rule sets (league_rules.gd). A list on the left (one rule
## set per series, from a season on), the selected one's editor on the right: points, bonus points,
## who scores, dropped rounds, tie-break, teams, success ballast and race rules. Edits stay in a
## working copy until the Settings screen's Save button (values()).

signal notice(text: String)

var sets: Array = []          # working copies of the rule sets
var current := -1             # the one in the editor
var _loading := false         # true while the editor is being filled (no write-back)

var list := ItemList.new()
var preset_pick := OptionButton.new()
var editor := VBoxContainer.new()
var applies_note := Label.new()
# applies to
var series_pick := OptionButton.new()
var from_spin := SpinBox.new()
var name_edit := LineEdit.new()
# points
var points_edit := LineEdit.new()
var class_points_rows := VBoxContainer.new()
var quali_edit := LineEdit.new()
var round_x_edit := LineEdit.new()
var bonus_spins := {}         # "pole" / "fastest" / "led" / "most_led" / "finish" -> SpinBox
# who scores
var min_laps_spin := SpinBox.new()
var min_pct_spin := SpinBox.new()
var dnf_check := CheckBox.new()
# drops, tie, teams
var drop_spin := SpinBox.new()
var drop_from_spin := SpinBox.new()
var tie_list := ItemList.new()
var tie_add := OptionButton.new()
var team_spin := SpinBox.new()
# ballast
var mode_pick := OptionButton.new()
var reset_pick := OptionButton.new()
var bdnf_pick := OptionButton.new()
var carry_check := CheckBox.new()
var ballast_rows := VBoxContainer.new()
var ballast_note := Label.new()
# race
var fuel_spin := SpinBox.new()
var tyre_spin := SpinBox.new()
var pits_check := CheckBox.new()
var stops_spin := SpinBox.new()
var rounds_spin := SpinBox.new()

const MODES := [["added", "Last result, added up"], ["last", "Last result only (replaced each race)"], ["standing", "Championship position"]]
const RESETS := [["season", "Each season"], ["never", "Never (carries into the next season)"]]
const BDNF := [["last", "Counts as the table's last line"], ["classified", "Counts as its classified place"], ["none", "Changes nothing"]]


func _ready() -> void:
	add_theme_constant_override("separation", 14)
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	# the list
	var left := VBoxContainer.new()
	left.custom_minimum_size = Vector2(280, 0)
	left.add_theme_constant_override("separation", 12)
	add_child(left)
	var lc := _card(left, "RULE SETS")
	list.custom_minimum_size = Vector2(0, 220)
	list.item_selected.connect(_select)
	lc.add_child(list)
	var lb := HFlowContainer.new()
	lb.add_child(Ui.btn("Duplicate", _duplicate))
	lb.add_child(Ui.btn("Delete", _delete))
	lc.add_child(lb)
	lc.add_child(_note("Each series follows a rule set from a season on. When the rules change, add one from that season (Duplicate, then change \"From season\"): past seasons keep the rules they were raced under. A rule set for \"Every series\" covers series without one of their own."))
	var pc := _card(left, "NEW RULE SET")
	for p in LeagueRules.PRESETS:
		preset_pick.add_item(str(p))
	pc.add_child(preset_pick)
	var nb := Ui.btn("Add from this preset", _add_from_preset)
	nb.theme_type_variation = "AccentButton"
	pc.add_child(nb)
	pc.add_child(_note("For the series and first season below it in the editor; every value stays editable."))

	# the editor
	var sc := ScrollContainer.new()
	sc.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sc.size_flags_vertical = Control.SIZE_EXPAND_FILL
	sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	add_child(sc)
	editor.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	editor.add_theme_constant_override("separation", 12)
	sc.add_child(editor)

	var ap := _card(editor, "APPLIES TO")
	var apr := HFlowContainer.new()
	apr.add_theme_constant_override("h_separation", 10)
	ap.add_child(apr)
	apr.add_child(Ui.muted("Series"))
	series_pick.custom_minimum_size = Vector2(180, 0)
	apr.add_child(series_pick)
	apr.add_child(Ui.muted("From season"))
	from_spin.min_value = 1
	from_spin.max_value = 99
	apr.add_child(from_spin)
	apr.add_child(Ui.muted("Name"))
	name_edit.custom_minimum_size = Vector2(260, 0)
	apr.add_child(name_edit)
	applies_note.theme_type_variation = "Muted"
	ap.add_child(applies_note)
	from_spin.value_changed.connect(func(_v): _commit())
	series_pick.item_selected.connect(func(_i): _commit())
	name_edit.text_changed.connect(func(_t): _commit())

	var cols := HBoxContainer.new()
	cols.add_theme_constant_override("separation", 12)
	editor.add_child(cols)
	var c1 := VBoxContainer.new()
	var c2 := VBoxContainer.new()
	for c in [c1, c2]:
		c.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		c.add_theme_constant_override("separation", 12)
		cols.add_child(c)

	# points
	var po := _card(c1, "POINTS")
	var pf := _form(po)
	points_edit.custom_minimum_size = Vector2(360, 0)
	_row(pf, "Points for P1, P2, P3...", points_edit, "Class finish. Separated by commas; places after the last number score nothing.")
	po.add_child(Ui.muted("Different points for a class (optional): class, then its points"))
	po.add_child(class_points_rows)
	var acp := Ui.btn("Add a class table", func(): _add_class_points_row("", []))
	acp.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	po.add_child(acp)
	var pf2 := _form(po)
	quali_edit.placeholder_text = "none"
	quali_edit.custom_minimum_size = Vector2(220, 0)
	round_x_edit.custom_minimum_size = Vector2(220, 0)
	_row(pf2, "Qualifying points", quali_edit, "Points for P1, P2... in qualifying (class), added to that round's race. Empty = none.")
	round_x_edit.placeholder_text = "e.g. 6=2"
	_row(pf2, "Points multiplier", round_x_edit, "Rounds that score more (or less): round=factor, separated by commas. \"6=2\" = double points in round 6. Bonus and qualifying points of that round are multiplied too.")

	var bo := _card(c1, "BONUS POINTS")
	var bf := _form(bo)
	for b in [["pole", "Pole position"], ["fastest", "Fastest race lap (class)"], ["led", "Led at least one lap"], ["most_led", "Most laps led (class)"], ["finish", "Finishing the race"]]:
		var s := SpinBox.new()
		s.min_value = -50
		s.max_value = 500
		bonus_spins[b[0]] = s
		_row(bf, b[1], s, "")
	bo.add_child(_note("A disqualified driver gets no bonus. Pole points go to that round's race (only if the driver starts it)."))

	var ws := _card(c1, "WHO SCORES")
	var wf := _form(ws)
	min_laps_spin.min_value = 0
	min_laps_spin.max_value = 999
	_row(wf, "Laps needed", min_laps_spin, "A driver needs at least this many laps to score.")
	min_pct_spin.max_value = 100
	min_pct_spin.suffix = "%"
	_row(wf, "Or share of the winner's laps", min_pct_spin, "0 = off. E.g. 75: a driver needs 75% of the class winner's laps to score.")
	dnf_check.text = "A retirement scores its classified place"
	ws.add_child(dnf_check)
	ws.add_child(_note("A no-start or a disqualification scores 0 (a disqualified round can still be dropped)."))

	# drops, tie-break, teams
	var dr := _card(c2, "DROPPED ROUNDS")
	var df := _form(dr)
	drop_spin.max_value = 10
	_row(df, "Worst rounds dropped", drop_spin, "Each driver's worst rounds of a season are not counted. A missed round counts as 0, so it goes first.")
	drop_from_spin.min_value = 1
	drop_from_spin.max_value = 21
	_row(df, "Dropping starts at round", drop_from_spin, "No round is dropped before this round of the season.")

	var tb := _card(c2, "TIE-BREAK")
	tb.add_child(_note("Level on points: the first of these that differs decides. Select one and move it."))
	tie_list.custom_minimum_size = Vector2(0, 130)
	tb.add_child(tie_list)
	var tr := HFlowContainer.new()
	tr.add_child(Ui.btn("Up", func(): _move_tie(-1)))
	tr.add_child(Ui.btn("Down", func(): _move_tie(1)))
	tr.add_child(Ui.btn("Remove", func():
		var sel := tie_list.get_selected_items()
		if not sel.is_empty():
			tie_list.remove_item(sel[0])))
	for f in LeagueRules.TIE_FIELDS:
		tie_add.add_item(str(LeagueRules.TIE_FIELDS[f]))
		tie_add.set_item_metadata(tie_add.item_count - 1, f)
	tr.add_child(tie_add)
	tr.add_child(Ui.btn("Add", func():
		var f := str(tie_add.get_item_metadata(tie_add.selected))
		for i in tie_list.item_count:
			if str(tie_list.get_item_metadata(i)) == f:
				return
		tie_list.add_item(str(LeagueRules.TIE_FIELDS[f]))
		tie_list.set_item_metadata(tie_list.item_count - 1, f)))
	tb.add_child(tr)

	var tm := _card(c2, "TEAMS")
	var tf := _form(tm)
	team_spin.max_value = 10
	_row(tf, "Drivers counted per round", team_spin, "0 = every driver of the team, each after their own dropped rounds. 1, 2...: only the best that many drivers count each round, then the rule set's dropped rounds.")

	var bl := _card(c2, "SUCCESS BALLAST")
	var blf := _form(bl)
	for m in MODES:
		mode_pick.add_item(m[1])
	_row(blf, "Ballast follows", mode_pick, "Added up: each result's kg is added to what the car carries. Last result only: the car carries the kg of its latest result. Championship position: the car carries the kg of its place in the class championship so far.")
	for r in RESETS:
		reset_pick.add_item(r[1])
	_row(blf, "Starts again", reset_pick, "")
	for d in BDNF:
		bdnf_pick.add_item(d[1])
	_row(blf, "A retirement", bdnf_pick, "A disqualification, a no-start or a missed race always changes nothing.")
	carry_check.text = "Carried over when a driver changes class"
	bl.add_child(carry_check)
	var bh := HBoxContainer.new()
	for hd in [["Class", 110], ["Kg for P1, P2... (last = that place or lower)", 300], ["Min kg", 90], ["Max kg", 90]]:
		var hl := Label.new()
		hl.text = hd[0]
		hl.theme_type_variation = "TableHeader"
		hl.custom_minimum_size = Vector2(hd[1], 0)
		bh.add_child(hl)
	bl.add_child(bh)
	bl.add_child(ballast_rows)
	var ab := Ui.btn("Add a class", func(): _add_ballast_row("", [], 0, 0))
	ab.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	bl.add_child(ab)
	ballast_note.theme_type_variation = "Muted"
	ballast_note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	bl.add_child(ballast_note)

	var ra := _card(c2, "RACE")
	var raf := _form(ra)
	for s in [fuel_spin, tyre_spin]:
		s.min_value = 0.1
		s.max_value = 10
		s.step = 0.1
		s.prefix = "x"
	_row(raf, "Fuel / energy use", fuel_spin, "The server's multiplier. Past races are scaled back to x1 with the rule they ran under, and the Predict screen starts from the latest.")
	_row(raf, "Tyre wear", tyre_spin, "")
	pits_check.text = "Routine pit stops are part of the race"
	ra.add_child(pits_check)
	var raf2 := _form(ra)
	stops_spin.max_value = 10
	_row(raf2, "Compulsory stops", stops_spin, "")
	rounds_spin.min_value = 1
	rounds_spin.max_value = 40
	_row(raf2, "Rounds per season", rounds_spin, "Used for points still to play for, title chances and when ballast starts again.")


# ---------- in and out ----------

func load_sets() -> void:
	sets = []
	for rs in LeagueRules.all():
		sets.append((rs as Dictionary).duplicate(true))
	_fill_series()
	_fill_list(0 if not sets.is_empty() else -1)
	var fit: Dictionary = Predict.ballast_effect()
	ballast_note.text = "Forecast: %s" % fit["text"]


# The rule sets to save (the editor's changes included).
func values() -> Array:
	_commit()
	var out := []
	for rs in sets:
		out.append(rs.duplicate(true))
	out.sort_custom(func(a, b):
		if str(a["series"]) != str(b["series"]):
			return str(a["series"]) < str(b["series"])
		return int(a["from"]) < int(b["from"]))
	return out


func _fill_series() -> void:
	series_pick.clear()
	series_pick.add_item("Every series")
	series_pick.set_item_metadata(0, "")
	var names: Dictionary = LeagueSettings.get_value("series_names")
	for code in names:
		series_pick.add_item("%s (%s)" % [names[code], code])
		series_pick.set_item_metadata(series_pick.item_count - 1, str(code))


# "Enduro · Seasons 1–3", "Enduro · from Season 4": the seasons a rule set covers.
func _list_text(rs: Dictionary) -> String:
	var series := LeagueSettings.series_name(str(rs["series"])) if str(rs["series"]) != "" else "Every series"
	var later := 0
	for o in sets:
		if o != rs and str(o["series"]) == str(rs["series"]) and int(o["from"]) > int(rs["from"]):
			later = int(o["from"]) if later == 0 else mini(later, int(o["from"]))
	if later > int(rs["from"]) + 1:
		return "%s · Seasons %d–%d" % [series, int(rs["from"]), later - 1]
	if later == int(rs["from"]) + 1:
		return "%s · Season %d" % [series, int(rs["from"])]
	return "%s · from Season %d" % [series, int(rs["from"])]


func _fill_list(select: int) -> void:
	list.clear()
	for rs in sets:
		list.add_item(_list_text(rs))
		list.set_item_tooltip(list.item_count - 1, str(rs["name"]) if str(rs["name"]) != "" else _list_text(rs))
	current = -1
	if select >= 0 and select < sets.size():
		list.select(select)
		_select(select)
	editor.visible = not sets.is_empty()


func _select(i: int) -> void:
	_commit()
	current = i
	_load_editor(sets[i])


func _add_from_preset() -> void:
	_commit()
	var series := ""
	var from := 1
	if current >= 0:
		series = str(sets[current]["series"])
		from = _latest_season() + 1
	var rs := LeagueRules.from_preset(preset_pick.get_item_text(preset_pick.selected), series, from)
	sets.append(rs)
	_fill_list(sets.size() - 1)
	notice.emit("Added \"%s\" from Season %d. Change the series and season above if needed, then Save." % [rs["name"], from])


func _duplicate() -> void:
	if current < 0:
		return
	_commit()
	var rs: Dictionary = sets[current].duplicate(true)
	rs["from"] = maxi(int(rs["from"]), _latest_season()) + 1
	rs["name"] = str(rs["name"]) + " (new)"
	sets.append(rs)
	_fill_list(sets.size() - 1)
	notice.emit("Copied to a rule set from Season %d: change what's different, then Save." % int(rs["from"]))


func _delete() -> void:
	if current < 0:
		return
	if sets.size() == 1:
		notice.emit("Keep at least one rule set.")
		return
	var gone := current
	Ui.confirm(self, "Delete this rule set?", "\"%s\" goes from the list. The seasons it covered follow the rule set before it, or the one for every series. It takes effect when you save the settings." % str(sets[current]["name"]),
		"Delete", func():
			sets.remove_at(gone)
			current = -1
			_fill_list(0), true)


func _latest_season() -> int:
	var n := 0
	for s in Elo.seasons():
		n = maxi(n, LeagueRules.season_number(str(s)))
	return maxi(n, 1)


# ---------- the editor ----------

func _load_editor(rs: Dictionary) -> void:
	_loading = true
	for i in series_pick.item_count:
		if str(series_pick.get_item_metadata(i)) == str(rs["series"]):
			series_pick.select(i)
	from_spin.value = int(rs["from"])
	name_edit.text = str(rs["name"])
	points_edit.text = _join(rs["points"])
	for c in class_points_rows.get_children():
		c.queue_free()
	for cls in rs["class_points"]:
		_add_class_points_row(str(cls), rs["class_points"][cls])
	quali_edit.text = _join(rs["quali_points"])
	var rx := PackedStringArray()
	for r in rs["round_x"]:
		rx.append("%s=%s" % [r, String.num(float(rs["round_x"][r]))])
	round_x_edit.text = ", ".join(rx)
	for k in bonus_spins:
		bonus_spins[k].value = int(rs["bonus"].get(k, 0))
	min_laps_spin.value = int(rs["min_laps"])
	min_pct_spin.value = int(rs["min_pct"])
	dnf_check.button_pressed = bool(rs["dnf_scores"])
	drop_spin.value = int(rs["drop_rounds"])
	drop_from_spin.value = int(rs["drop_after"]) + 1
	tie_list.clear()
	for f in rs["tie"]:
		tie_list.add_item(str(LeagueRules.TIE_FIELDS.get(f, f)))
		tie_list.set_item_metadata(tie_list.item_count - 1, str(f))
	team_spin.value = int(rs["team_best"])
	var b: Dictionary = rs["ballast"]
	mode_pick.select(_index(MODES, str(b["mode"])))
	reset_pick.select(_index(RESETS, str(b["reset"])))
	bdnf_pick.select(_index(BDNF, str(b["dnf"])))
	carry_check.button_pressed = bool(b["carry_class"])
	for c in ballast_rows.get_children():
		c.queue_free()
	for cls in b["classes"]:
		var bc: Dictionary = b["classes"][cls]
		_add_ballast_row(str(cls), bc.get("table", []), int(bc.get("min", 0)), int(bc.get("max", 0)))
	var r: Dictionary = rs["race"]
	fuel_spin.value = float(r["fuel"])
	tyre_spin.value = float(r["tyre"])
	pits_check.button_pressed = bool(r["pits"])
	stops_spin.value = int(r["min_stops"])
	rounds_spin.value = int(rs["rounds"])
	_applies_text(rs)
	_loading = false


func _applies_text(rs: Dictionary) -> void:
	var later := 0
	for o in sets:
		if o != rs and str(o["series"]) == str(rs["series"]) and int(o["from"]) > int(rs["from"]):
			later = int(o["from"]) if later == 0 else mini(later, int(o["from"]))
	var series := LeagueSettings.series_name(str(rs["series"])) if str(rs["series"]) != "" else "Every series without its own rules"
	applies_note.text = "%s, %s." % [series, ("Seasons %d to %d" % [int(rs["from"]), later - 1]) if later > 0 else ("Season %d onwards" % int(rs["from"]))]


# The editor's values into the selected rule set.
func _commit() -> void:
	if current < 0 or current >= sets.size() or _loading:
		return
	var rs: Dictionary = sets[current]
	rs["series"] = str(series_pick.get_item_metadata(maxi(series_pick.selected, 0)))
	rs["from"] = int(from_spin.value)
	rs["name"] = name_edit.text.strip_edges()
	rs["points"] = _ints(points_edit.text)
	var cp := {}
	for row in class_points_rows.get_children():
		if row.is_queued_for_deletion():
			continue
		var cls := (row.get_child(0) as LineEdit).text.strip_edges()
		var t := _ints((row.get_child(1) as LineEdit).text)
		if cls != "" and not t.is_empty():
			cp[cls] = t
	rs["class_points"] = cp
	rs["quali_points"] = _ints(quali_edit.text)
	var rx := {}
	for part in round_x_edit.text.split(",", false):
		var kv := part.split("=", false)
		if kv.size() == 2 and kv[0].strip_edges().is_valid_int() and kv[1].strip_edges().is_valid_float():
			rx[str(int(kv[0].strip_edges()))] = float(kv[1].strip_edges())
	rs["round_x"] = rx
	for k in bonus_spins:
		rs["bonus"][k] = int(bonus_spins[k].value)
	rs["min_laps"] = int(min_laps_spin.value)
	rs["min_pct"] = int(min_pct_spin.value)
	rs["dnf_scores"] = dnf_check.button_pressed
	rs["drop_rounds"] = int(drop_spin.value)
	rs["drop_after"] = int(drop_from_spin.value) - 1
	var tie := []
	for i in tie_list.item_count:
		tie.append(str(tie_list.get_item_metadata(i)))
	rs["tie"] = tie
	rs["team_best"] = int(team_spin.value)
	var classes := {}
	for row in ballast_rows.get_children():
		if row.is_queued_for_deletion():
			continue
		var cls := (row.get_child(0) as LineEdit).text.strip_edges()
		var t := _ints((row.get_child(1) as LineEdit).text)
		if cls != "" and not t.is_empty():
			classes[cls] = {"table": t, "min": int((row.get_child(2) as SpinBox).value), "max": int((row.get_child(3) as SpinBox).value)}
	rs["ballast"] = {"mode": MODES[maxi(mode_pick.selected, 0)][0], "reset": RESETS[maxi(reset_pick.selected, 0)][0],
		"dnf": BDNF[maxi(bdnf_pick.selected, 0)][0], "carry_class": carry_check.button_pressed, "classes": classes}
	rs["race"] = {"fuel": snappedf(fuel_spin.value, 0.01), "tyre": snappedf(tyre_spin.value, 0.01),
		"pits": pits_check.button_pressed, "min_stops": int(stops_spin.value)}
	rs["rounds"] = int(rounds_spin.value)
	# the list shows the new series / seasons / name
	for i in sets.size():
		list.set_item_text(i, _list_text(sets[i]))
		list.set_item_tooltip(i, str(sets[i]["name"]) if str(sets[i]["name"]) != "" else _list_text(sets[i]))
	_applies_text(rs)


func _add_class_points_row(cls: String, table: Array) -> void:
	var row := HBoxContainer.new()
	var c := LineEdit.new()
	c.text = cls
	c.placeholder_text = "class"
	c.custom_minimum_size = Vector2(90, 0)
	row.add_child(c)
	var t := LineEdit.new()
	t.text = _join(table)
	t.custom_minimum_size = Vector2(260, 0)
	t.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(t)
	row.add_child(Ui.btn("✕", func(): row.queue_free()))
	class_points_rows.add_child(row)


func _add_ballast_row(cls: String, table: Array, mn: int, mx: int) -> void:
	var row := HBoxContainer.new()
	var c := LineEdit.new()
	c.text = cls
	c.custom_minimum_size = Vector2(110, 0)
	row.add_child(c)
	var t := LineEdit.new()
	t.text = _join(table)
	t.custom_minimum_size = Vector2(300, 0)
	row.add_child(t)
	var a := SpinBox.new()
	a.min_value = -200
	a.max_value = 500
	a.value = mn
	a.custom_minimum_size = Vector2(90, 0)
	row.add_child(a)
	var b := SpinBox.new()
	b.max_value = 500
	b.value = mx
	b.custom_minimum_size = Vector2(90, 0)
	b.tooltip_text = "0 = no maximum"
	row.add_child(b)
	row.add_child(Ui.btn("✕", func(): row.queue_free()))
	ballast_rows.add_child(row)


func _move_tie(step: int) -> void:
	var sel := tie_list.get_selected_items()
	if sel.is_empty():
		return
	var i: int = sel[0]
	var j := i + step
	if j < 0 or j >= tie_list.item_count:
		return
	tie_list.move_item(i, j)
	tie_list.select(j)


# ---------- helpers ----------

static func _ints(text: String) -> Array:
	var out := []
	for part in text.split(",", false):
		if part.strip_edges().is_valid_int():
			out.append(int(part.strip_edges()))
	return out


static func _join(a: Array) -> String:
	return ", ".join(PackedStringArray(a.map(func(v): return str(v))))


static func _index(pairs: Array, key: String) -> int:
	for i in pairs.size():
		if pairs[i][0] == key:
			return i
	return 0


func _card(parent: Control, title: String) -> VBoxContainer:
	var p := PanelContainer.new()
	p.theme_type_variation = "Card"
	parent.add_child(p)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 8)
	p.add_child(v)
	var h := Label.new()
	h.text = title
	h.theme_type_variation = "SectionLabel"
	v.add_child(h)
	return v


func _form(parent: Control) -> GridContainer:
	var g := GridContainer.new()
	g.columns = 2
	g.add_theme_constant_override("h_separation", 12)
	parent.add_child(g)
	return g


func _row(form: GridContainer, text: String, field: Control, tip: String) -> void:
	var l := Ui.muted(text)
	l.custom_minimum_size = Vector2(210, 0)
	form.add_child(l)
	if field is SpinBox or field is OptionButton:
		field.custom_minimum_size = Vector2(maxf(field.custom_minimum_size.x, 130), 0)
	field.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	if tip != "":
		field.tooltip_text = tip
		l.tooltip_text = tip
		l.mouse_filter = Control.MOUSE_FILTER_PASS
	form.add_child(field)


func _note(text: String) -> Label:
	var l := Ui.muted(text)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	return l
