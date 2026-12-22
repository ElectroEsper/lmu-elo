class_name GraphicCustomise
extends VBoxContainer
## Graphics > Customise: the texts, sections, columns and presets of one kind of graphic.
## Kept per kind in the league settings ("graphic_custom": {kind: {"title", "subtitle",
## "footer", "hide": [section ids]}}), so every image of that kind uses them, batch saves included.
## Tags in the texts are filled from the image: {title} and {subtitle} are the automatic texts.

signal changed            # something was edited: draw the image again
signal notice(text: String)
signal convert            # "Turn into a custom graphic"

const SAVE_AFTER := 0.8   # seconds without a change before an edit is written

var kind := ""                          # the kind of graphic shown ("standings", "custom:<id>"...)
var title_edit := LineEdit.new()        # title template ("" = automatic)
var subtitle_edit := LineEdit.new()
var footer_edit := LineEdit.new()       # a line at the bottom of the image
var tag_flow := HFlowContainer.new()    # the tags: click to insert into the last text field used
var section_box := VBoxContainer.new()  # a tick per section the graphic can hide
var table_box := VBoxContainer.new()    # standings: columns, rows shown, highlight
var col_list := VBoxContainer.new()
var col_add := OptionButton.new()
var rows_row := HBoxContainer.new()
var rows_spin := SpinBox.new()
var list_label := Label.new()
var convert_btn := Button.new()
var hl_pick := OptionButton.new()
var rain_box := HBoxContainer.new()     # event predictions: how the rain shows on the numbers
var rain_pick := OptionButton.new()
var preset_pick := OptionButton.new()   # saved setups of this kind of graphic
var _cols: Array = []                   # the columns as shown in the list
var _last_text: LineEdit = null
var _loading := false
var _timer := Timer.new()


# Sections each kind can hide: [id, label, what hiding sets in the spec].
const SECTIONS := {
	"forecast": [["pole", "Qualifying (pole) strip", {"no_pole": true}], ["avg", "Average finish column", {"no_avg": true}]],
	"standings": [["note", "Note under the table", {"rounds_note": ""}]],   # columns: the Table columns list
	"teams": [["note", "Note under the table", {"rounds_note": ""}]],
	"season": [["still", "Still to race", {"rounds_left": []}], ["watch", "Also watch", {"watch": []}], ["alive", "Who can still win note", {"alive_note": ""}]],
	"team_season": [["still", "Still to race", {"rounds_left": []}], ["watch", "Also watch", {"watch": []}], ["alive", "Who can still win note", {"alive_note": ""}]],
	"story": [["headline", "Headline", {"headline": ""}], ["tiles", "Number tiles", {"tiles": []}], ["pace", "Race pace chart", {"no_pace": true}],
		["beats", "Highlights", {"beats": []}]],
	"cars": [["headline", "Headline", {"headline": ""}], ["tiles", "Number tiles", {"tiles": []}], ["beats", "Notes", {"beats": []}]],
	"track": [["map", "Track map", {"map": {}}], ["grades", "Track grades", {"grades": []}], ["watch", "Drivers to watch", {"watch": []}],
		["winners", "Past winners", {"winners": []}], ["notes", "Your notes", {"notes": ""}]],
	"driver": [["grades", "Grades", {"grades": []}], ["notes", "Strong / weak / wet notes", {"strong": [], "weak": [], "wet": ""}]],
	"ranks": [["note", "Note under the ranks", {"rounds_note": ""}]],
	"recap": [["pole", "Pole line", {"no_line_pole": true}], ["champ", "Championship line", {"no_line_champ": true}], ["fc", "Forecast line", {"no_line_forecast": true}]],
	"h2h": [["rounds", "Round by round", {"no_rounds": true}]],
	"rounds": [["tiles", "Number tiles", {"no_tiles": true}]],
}
# What each kind lets you pick, and in which order: "title" over the list, id -> name, the usual ones.
static func items(k: String) -> Dictionary:
	match k:
		"standings", "teams":
			return {"title": "Table columns (between the name and the points)", "names": COL_NAMES, "default": STANDINGS_DEFAULT_COLS, "table": true}
		"result":
			return {"title": "Columns", "names": RaceGraphics.RESULT_ITEMS, "default": RaceGraphics.RESULT_DEFAULT, "table": true}
		"grid":
			return {"title": "Beside each name", "names": RaceGraphics.GRID_ITEMS, "default": RaceGraphics.GRID_DEFAULT}
		"h2h":
			return {"title": "Compared", "names": RaceGraphics.H2H_ITEMS, "default": RaceGraphics.H2H_DEFAULT}
		"rounds":
			return {"title": "Extra details", "names": RaceGraphics.ROUNDS_ITEMS, "default": RaceGraphics.ROUNDS_DEFAULT}
		"driver":
			return {"title": "Number tiles", "names": RaceGraphics.STAT_ITEMS, "default": RaceGraphics.STAT_DEFAULT}
		"story":
			var names := {"auto": "Automatic (the season's strongest facts)"}
			names.merge(RaceGraphics.STAT_ITEMS)
			return {"title": "Number tiles", "names": names, "default": ["auto"]}
		"ranks":
			return {"title": "Beside each name", "names": {"rating": "Rating", "races": "Races", "wins": "Wins", "last": "Last finish"}, "default": []}
		"recap":
			var names := {}
			for id in GraphicCard.HIGHLIGHTS:
				names[id] = GraphicCard.HIGHLIGHTS[id][0]
			return {"title": "Highlights", "names": names, "default": names.keys()}
	return {}


# Kinds that can be copied into the block builder (GraphicsView._to_blocks).
const CONVERTIBLE := ["result", "grid", "h2h", "rounds", "standings", "recap", "driver", "ranks", "story"]
const RAIN_STYLES := [["colour", "Number in green ▲ / red ▼"], ["delta", "Small (±n) beside it"]]
const TAGS := ["title", "subtitle", "league", "date", "season", "season_n", "series", "class", "round", "rounds", "track", "leader", "gap",
	"dropped_note", "choice"]


func _init() -> void:
	add_theme_constant_override("separation", 10)
	var h := Label.new()
	h.text = "CUSTOMISE"
	h.theme_type_variation = "SectionLabel"
	add_child(h)
	for pair in [["Title", title_edit, "automatic"], ["Subtitle", subtitle_edit, "automatic"], ["Footer", footer_edit, "none"]]:
		add_child(Ui.muted(pair[0]))
		var e: LineEdit = pair[1]
		e.placeholder_text = pair[2]
		e.tooltip_text = "Tags in braces are filled in from the image, e.g. {series} {class} standings.\nEmpty: the automatic text. Kept for this kind of graphic."
		e.text_changed.connect(func(_t): _changed())
		e.focus_entered.connect(func(): _last_text = e)
		add_child(e)
	tag_flow.add_theme_constant_override("h_separation", 4)
	tag_flow.add_theme_constant_override("v_separation", 4)
	for t in TAGS:
		var b := Button.new()
		b.text = "{%s}" % t
		b.flat = true
		b.add_theme_font_size_override("font_size", 12)
		b.add_theme_color_override("font_color", Color("d4ff3a"))
		b.tooltip_text = _tag_help(t)
		b.focus_mode = Control.FOCUS_NONE
		b.pressed.connect(func():
			var e: LineEdit = _last_text if _last_text != null else title_edit
			if e.text == "" and e != footer_edit:
				e.text = "{%s}" % ("title" if e == title_edit else "subtitle")
			if e.has_focus():
				e.insert_text_at_caret("{%s}" % t)
			else:
				e.text = e.text + ("" if e.text.ends_with(" ") or e.text == "" else " ") + "{%s}" % t
			_changed())
		tag_flow.add_child(b)
	add_child(tag_flow)
	add_child(section_box)
	# standings: the table's columns
	list_label.theme_type_variation = "Muted"
	table_box.add_child(list_label)
	table_box.add_child(col_list)
	col_add.item_selected.connect(func(i):
		if i > 0:
			_cols.append(str(col_add.get_item_metadata(i)))
			_fill_cols()
			_changed())
	table_box.add_child(col_add)
	var rr := rows_row
	rr.add_child(Ui.muted("Rows"))
	rows_spin.min_value = 0
	rows_spin.max_value = 30
	rows_spin.tooltip_text = "Rows on the image (0 = automatic for the size). The stream size's pages keep 10 a page."
	rows_spin.value_changed.connect(func(_v): _changed())
	rr.add_child(rows_spin)
	rr.add_child(Ui.muted("Highlight"))
	for x in ["Top 3", "Leader", "None"]:
		hl_pick.add_item(x)
	hl_pick.item_selected.connect(func(_i): _changed())
	rr.add_child(hl_pick)
	table_box.add_child(rr)
	add_child(table_box)
	# event predictions with mixed weather: the number itself in colour, or a small (±n) beside it
	rain_box.add_child(Ui.muted("If it rains"))
	for x in RAIN_STYLES:
		rain_pick.add_item(x[1])
	rain_pick.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	rain_pick.clip_text = true
	rain_pick.tooltip_text = "Mixed-weather forecasts: how a driver's better or worse chances in the rain show on the numbers."
	rain_pick.item_selected.connect(func(i):
		LeagueSettings.save_keys({"forecast_rain_style": RAIN_STYLES[i][0]})
		changed.emit())
	rain_box.add_child(rain_pick)
	add_child(rain_box)
	# presets: named setups of this kind of graphic
	var pr := HBoxContainer.new()
	pr.add_child(Ui.muted("Preset"))
	preset_pick.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	preset_pick.clip_text = true
	preset_pick.item_selected.connect(func(i):
		if i > 0:
			_apply_preset(preset_pick.get_item_text(i)))
	pr.add_child(preset_pick)
	add_child(pr)
	var pb := HBoxContainer.new()
	var pname := LineEdit.new()
	pname.placeholder_text = "Preset name"
	pname.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	pb.add_child(pname)
	pb.add_child(Ui.btn("Save", func():
		var n := pname.text.strip_edges()
		if n == "" and preset_pick.selected > 0:
			n = preset_pick.get_item_text(preset_pick.selected)
		if n != "":
			_save_preset(n)
			pname.text = ""))
	pb.add_child(Ui.btn("Delete", func():
		if preset_pick.selected > 0:
			var n := preset_pick.get_item_text(preset_pick.selected)
			Ui.confirm(self, "Delete the preset?", "\"%s\" is deleted. The graphic itself stays as it looks now." % n, "Delete", func(): _save_preset(n, true), true)))
	add_child(pb)
	var reset := Ui.btn("Back to automatic", func():
		_loading = true
		title_edit.text = ""
		subtitle_edit.text = ""
		footer_edit.text = ""
		for c in section_box.get_children():
			if c is CheckBox:
				c.button_pressed = true
		_cols = (items(kind).get("default", []) as Array).duplicate()
		_fill_cols()
		rows_spin.value = 0
		hl_pick.select(0)
		_loading = false
		_changed())
	reset.tooltip_text = "This kind of graphic: automatic texts, every section shown."
	add_child(reset)
	convert_btn.text = "Turn into a custom graphic"
	convert_btn.tooltip_text = "Copies this graphic into the block builder, where everything on it can be changed. This one stays as it is."
	convert_btn.pressed.connect(func(): convert.emit())
	add_child(convert_btn)
	_timer.one_shot = true
	_timer.wait_time = SAVE_AFTER
	_timer.timeout.connect(_save)
	add_child(_timer)


static func _tag_help(t: String) -> String:
	return {"title": "The automatic title", "subtitle": "The automatic subtitle", "league": "League name (Settings > Look)",
		"date": "Today's date", "season": "The season shown, e.g. Season 6", "series": "The series shown", "class": "The class shown",
		"round": "The round number (race recap)", "track": "The track", "leader": "The championship leader",
		"choice": "What is picked in the list above (forecast, championship, driver, track...)",
		"season_n": "The season's number only, e.g. 6", "rounds": "Rounds raced so far (standings)",
		"gap": "The leader's margin over 2nd, in points (standings)", "dropped_note": "The note under the standings, e.g. After 6 rounds · worst 1 result dropped"}.get(t, "")


func _saved() -> Dictionary:
	var all = LeagueSettings.get_value("graphic_custom")
	return all.get(kind, {}) if all is Dictionary else {}


# Shows another kind of graphic; an edit still waiting to be written is written first, under the
# kind it was made for.
func open(k: String) -> void:
	flush()
	kind = k
	_load()


# Writes an edit that is still waiting (switching graphic, leaving the screen, closing the app).
func flush() -> void:
	if not _timer.is_stopped():
		_timer.stop()
		_save()


func _load() -> void:
	_loading = true
	var c := _saved()
	title_edit.text = str(c.get("title", ""))
	subtitle_edit.text = str(c.get("subtitle", ""))
	footer_edit.text = str(c.get("footer", ""))
	Ui.clear(section_box)
	var secs: Array = SECTIONS.get(kind, [])
	if not secs.is_empty():
		section_box.add_child(Ui.muted("Sections shown"))
	var hide_ids: Array = c.get("hide", [])
	for sec in secs:
		var cb := Ui.tick(str(sec[1]), not hide_ids.has(sec[0]), func(_on): _changed())
		cb.set_meta("id", sec[0])
		section_box.add_child(cb)
	var it := items(kind)
	table_box.visible = not it.is_empty()
	list_label.text = str(it.get("title", ""))
	rows_row.visible = bool(it.get("table", false))
	convert_btn.visible = kind in CONVERTIBLE
	_cols = (c.get("columns", it.get("default", [])) as Array).duplicate()
	_fill_cols()
	rows_spin.value = int(c.get("rows", 0))
	hl_pick.select(["top3", "leader", "none"].find(str(c.get("highlight", "top3"))))
	rain_box.visible = kind == "forecast"
	rain_pick.select(1 if str(LeagueSettings.get_value("forecast_rain_style")) == "delta" else 0)
	_fill_presets()
	_loading = false


# The panel as it stands (not yet saved: the save waits until typing stops), so the preview
# follows every change straight away.
func live() -> Dictionary:
	if _loading:
		return _saved()
	var e := _entry_now()
	return {} if _is_default(e) else e


func _changed() -> void:
	if _loading:
		return
	changed.emit()
	_timer.start()


func _save() -> void:
	_store(_entry_now())


func _store(entry: Dictionary) -> void:
	var all = LeagueSettings.get_value("graphic_custom")
	var out: Dictionary = all.duplicate(true) if all is Dictionary else {}
	if _is_default(entry):
		out.erase(kind)
	else:
		out[kind] = entry
	if out != all:
		LeagueSettings.save_keys({"graphic_custom": out})


# The image's texts and sections as customised for its kind.
func apply(sp: Dictionary, choice := "") -> Dictionary:
	return _apply_entry(sp, choice, kind, live())


# The same for a kind that is not on screen (publishing overlays): as saved.
func apply_saved(sp: Dictionary, k: String) -> Dictionary:
	var all = LeagueSettings.get_value("graphic_custom")
	return _apply_entry(sp, "", k, all.get(k, {}) if all is Dictionary else {})


func _apply_entry(sp: Dictionary, choice: String, k_: String, c: Dictionary) -> Dictionary:
	if c.is_empty():
		return _default_footer(sp)
	var out := sp.duplicate()
	for sec in SECTIONS.get(k_, []):
		if (c.get("hide", []) as Array).has(sec[0]):
			out.merge(sec[2], true)
	if bool(out.get("empty", false)):
		return out   # "No results yet" and the like stay as they are
	if c.has("columns"):
		out["columns"] = c["columns"]
	if int(c.get("rows", 0)) > 0:
		out["rows_shown"] = int(c["rows"])
	if c.has("highlight"):
		out["highlight"] = c["highlight"]
	var tags := _tags(sp, choice)
	for k in ["title", "subtitle", "footer"]:
		var t := str(c.get(k, ""))
		if t != "":
			out[k] = _fill(t, tags)
	return _default_footer(out)


# Event predictions with no footer of the league's own: one line on how the forecast is made.
func _default_footer(sp: Dictionary) -> Dictionary:
	if str(sp.get("kind", "")) != "forecast" or bool(sp.get("empty", false)) or str(sp.get("footer", "")) != "":
		return sp
	var out := sp.duplicate()
	var rainy := bool(sp.get("rain_swing", false))
	var order := "Order: average finish (AVG)" if not bool(sp.get("no_avg", false)) else "Order: average finish"
	var how := order + " · WIN: share of those races won"
	if rainy:   # shorter, so the rain part fits on the same line
		how = order + (" · WIN: races won · (±n) change if it rains" if str(sp.get("rain_style", "")) == "delta" else " · WIN: races won · ▲▼ better / worse if it rains")
	out["footer"] = "%s simulated races from league ratings and race pace (telemetry and past results).\n%s" % [_thousands(Predict.N_SIMS), how]
	return out


static func _thousands(n: int) -> String:
	var t := str(n)
	var o := ""
	while t.length() > 3:
		o = "," + t.right(3) + o
		t = t.left(t.length() - 3)
	return t + o


func _fill(t: String, tags: Dictionary) -> String:
	var out := t
	for k in tags:
		out = out.replace("{%s}" % k, str(tags[k]))
	return out.strip_edges()


# Tag values for one image: from the spec ("tags" set by some kinds) and what is picked.
func _tags(sp: Dictionary, choice: String) -> Dictionary:
	var t := {"title": str(sp.get("title", "")), "subtitle": str(sp.get("subtitle", "")),
		"league": str(LeagueSettings.get_value("brand_name")), "date": Time.get_date_string_from_system(),
		"choice": choice,
		"season": "", "series": "", "class": "", "round": "", "rounds": "", "track": "", "leader": "", "gap": "",
		"dropped_note": str(sp.get("rounds_note", ""))}
	t.merge(sp.get("tags", {}), true)
	var rows: Array = sp.get("rows", [])
	if t["leader"] == "" and not rows.is_empty() and rows[0] is Dictionary:
		t["leader"] = str(rows[0].get("name", ""))
	if rows.size() > 1 and rows[0] is Dictionary and rows[0].has("points"):   # leader's margin over 2nd
		t["gap"] = str(roundi(float(rows[0]["points"]) - float(rows[1]["points"])))
	var digits := ""
	for ch in str(t["season"]):
		if ch >= "0" and ch <= "9":
			digits += ch
	t["season_n"] = digits
	return t


const STANDINGS_DEFAULT_COLS := ["gap", "wins", "pod", "drop", "kg"]
const COL_NAMES := {"gap": "Gap", "wins": "Wins", "pod": "Podiums", "drop": "Dropped (when rounds drop)", "kg": "Ballast (when the class carries it)",
	"rating": "Rating (class, now)", "team": "Team", "poles": "Poles", "p2": "2nd places", "p3": "3rd places", "races": "Races", "dnfs": "Retirements", "avg": "Points per race", "last3": "Last 3 results"}


func _entry_now() -> Dictionary:
	var hide_ids := []
	for ch in section_box.get_children():
		if ch is CheckBox and not ch.button_pressed:
			hide_ids.append(str(ch.get_meta("id")))
	var e := {"title": title_edit.text.strip_edges(), "subtitle": subtitle_edit.text.strip_edges(),
		"footer": footer_edit.text.strip_edges(), "hide": hide_ids}
	var it := items(kind)
	if not it.is_empty() and _cols != it["default"]:
		e["columns"] = _cols.duplicate()
	if bool(it.get("table", false)):
		if rows_spin.value > 0:
			e["rows"] = int(rows_spin.value)
		if hl_pick.selected > 0:
			e["highlight"] = ["top3", "leader", "none"][hl_pick.selected]
	return e


static func _is_default(e: Dictionary) -> bool:
	return e["title"] == "" and e["subtitle"] == "" and e["footer"] == "" and (e["hide"] as Array).is_empty() \
		and not e.has("columns") and not e.has("rows") and not e.has("highlight")


# A row of the list, dragged onto another to take its place.
class DragRow extends HBoxContainer:
	signal moved(from: int, to: int)
	var index := 0

	func _get_drag_data(_at: Vector2) -> Variant:
		var l := Label.new()
		l.text = (get_child(0) as Label).text
		set_drag_preview(l)
		return {"pick_row": index}

	func _can_drop_data(_at: Vector2, data: Variant) -> bool:
		return data is Dictionary and data.has("pick_row")

	func _drop_data(_at: Vector2, data: Variant) -> void:
		if int(data["pick_row"]) != index:
			moved.emit(int(data["pick_row"]), index)


# The list of what is shown: one row each, in order; drag to reorder, × to remove.
func _fill_cols() -> void:
	Ui.clear(col_list)
	var names: Dictionary = items(kind).get("names", {})
	for i in _cols.size():
		var id := str(_cols[i])
		var row := DragRow.new()
		row.index = i
		row.moved.connect(func(from: int, to: int):
			var x = _cols[from]
			_cols.remove_at(from)
			_cols.insert(to, x)
			_fill_cols.call_deferred()
			_changed.call_deferred())
		var l := Ui.label("⠿  %s" % names.get(id, id))
		l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		l.clip_text = true
		l.tooltip_text = "Drag to reorder"
		l.mouse_filter = Control.MOUSE_FILTER_PASS
		row.add_child(l)
		row.add_child(Ui.icon_btn("×", func():
			_cols.remove_at(i)
			_fill_cols()
			_changed(), "Remove"))
		col_list.add_child(row)
	col_add.clear()
	col_add.add_item("+ Add")
	for id in names:
		if not _cols.has(id):
			col_add.add_item(names[id])
			col_add.set_item_metadata(col_add.item_count - 1, id)
	col_add.select(0)


# ---------- presets: named setups per kind of graphic ("graphic_presets": {kind: {name: entry}}) ----------
func _presets() -> Dictionary:
	var all = LeagueSettings.get_value("graphic_presets")
	return all.get(kind, {}) if all is Dictionary else {}


func _fill_presets() -> void:
	preset_pick.clear()
	var ps := _presets()
	preset_pick.add_item("(none saved)" if ps.is_empty() else "Pick a preset...")
	var names: Array = ps.keys()
	names.sort()
	for n in names:
		preset_pick.add_item(str(n))
	preset_pick.select(0)


func _apply_preset(n: String) -> void:
	var e: Dictionary = _presets().get(n, {})
	if e.is_empty():
		return
	_timer.stop()   # the preset replaces an edit still waiting to be written
	_store(e.duplicate(true))
	_load()
	_select_preset(n)
	changed.emit()
	notice.emit("Preset \"%s\" applied." % n)


func _select_preset(n: String) -> void:
	for i in preset_pick.item_count:
		if preset_pick.get_item_text(i) == n:
			preset_pick.select(i)


func _save_preset(n: String, delete := false) -> void:
	var saved = LeagueSettings.get_value("graphic_presets")
	var all: Dictionary = saved.duplicate(true) if saved is Dictionary else {}
	var mine: Dictionary = all.get(kind, {})
	if delete:
		mine.erase(n)
	else:
		mine[n] = _entry_now()
	all[kind] = mine
	LeagueSettings.save_keys({"graphic_presets": all})
	_fill_presets()
	if not delete:
		_select_preset(n)
	notice.emit(("Preset \"%s\" deleted." if delete else "Preset \"%s\" saved.") % n)


# A deleted custom graphic takes its texts and presets with it.
static func forget(k: String) -> void:
	var out := {}
	for key in ["graphic_custom", "graphic_presets"]:
		var all = LeagueSettings.get_value(key)
		if all is Dictionary and all.has(k):
			out[key] = all.duplicate(true)
			out[key].erase(k)
	if not out.is_empty():
		LeagueSettings.save_keys(out)
