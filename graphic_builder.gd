class_name GraphicBuilder
extends VBoxContainer
## Graphics > a custom graphic (★): its name and its blocks, one editor card per block
## (see custom_graphic.gd for what each block holds). Edits show in the preview straight away and
## are written once typing stops, or when another graphic is opened.

signal changed                 # draw the image again
signal name_changed                 # the name in the Image list
signal added(id: String)       # an imported graphic: show it
signal removed(id: String)
signal duplicated(id: String)
signal overlay_changed         # it became a stream overlay, or stopped being one
signal notice(text: String)

const SAVE_AFTER := 0.8
const NEW_BLOCKS := [
	["Table", {"type": "table", "report": "standings", "table": "", "columns": [], "sort": "", "desc": true, "rows": 10, "bar": ""}],
	["Tiles", {"type": "tiles", "tiles": [{"report": "standings", "table": "", "column": "", "label": "", "low": false}]}],
	["Text", {"type": "text", "text": "", "style": "note"}],
	["Podium", {"type": "podium", "report": "standings", "table": "", "column": "Points", "low": false}],
	["Points chart", {"type": "chart", "champ": "", "top": 5}],
	["Track map", {"type": "map", "course": ""}],
	["Picture", {"type": "image", "path": "", "height": 300}],
	["Standings", {"type": "standings", "rows": 5}],
	["Race result", {"type": "result", "rows": 10}],
	["Starting grid", {"type": "grid"}],
	["Race highlights", {"type": "highlights", "rows": 5}],
	["Race pace", {"type": "pace", "rows": 5}],
	["Head to head", {"type": "h2h", "a": "@1", "b": "@2", "by_round": true}],
	["Driver numbers", {"type": "driver", "driver": "@1", "grades": false}],
	["Driver, round by round", {"type": "driver_rounds", "driver": "@1"}],
	["Season round by round", {"type": "rounds", "tiles": true}],
	["Next race", {"type": "next"}],
]
# Starting points for a new graphic: name -> its blocks (they follow the championship picked).
const TEMPLATES := {
	"Blank": [{"type": "table", "report": "standings", "table": "", "columns": [], "sort": "", "desc": true, "rows": 10, "bar": ""}],
	"Title fight": [{"type": "standings", "rows": 5, "columns": ["wins", "pod"], "width": "half", "heading": "Standings"},
		{"type": "chart", "champ": "", "top": 5, "width": "half", "heading": "Points by round"},
		{"type": "h2h", "a": "@1", "b": "@2", "columns": ["wins", "pod", "avg", "race", "quali"], "by_round": false, "heading": "The top two"}],
	"Driver spotlight": [{"type": "driver", "driver": "@1", "grades": true, "columns": ["races", "wins", "pod", "poles", "avg", "race_rating"]},
		{"type": "driver_rounds", "driver": "@1", "heading": "Round by round"}],
	"Race night": [{"type": "result", "rows": 8, "columns": ["gap", "gain", "pts"], "heading": "Result"},
		{"type": "highlights", "rows": 4, "width": "half", "heading": "Highlights"}, {"type": "pace", "rows": 5, "width": "half", "heading": "Race pace"}],
	"Next up": [{"type": "next"}, {"type": "standings", "rows": 5, "columns": ["gap", "wins", "pod"], "heading": "Standings"}],
}
# Starting points for a stream overlay: name -> its settings and blocks.
const OVERLAYS := {
	"Top five": [{"place": "top_right", "width": 560}, [{"type": "standings", "rows": 5, "columns": ["gap"]}]],
	"Title rivals": [{"place": "battle", "width": 1072}, [{"type": "h2h", "a": "@1", "b": "@2", "columns": ["points", "avg", "race"], "by_round": false}]],
	"Race result": [{"place": "center", "width": 860}, [{"type": "result", "rows": 8, "columns": ["gap", "gain", "pts"]}]],
	"Race pace": [{"place": "top_right", "width": 560}, [{"type": "pace", "rows": 5}]],
	"Next race": [{"place": "top_right", "width": 560, "title": false}, [{"type": "next"}]],
	"Season so far": [{"place": "center", "width": 1080}, [{"type": "rounds", "tiles": false}]],
}
const WIDTHS := [["full", "Full width"], ["wide", "Two thirds"], ["half", "Half"], ["third", "One third"]]
# Blocks about a race, a championship or a driver: which of the pickers they get.
const RACE_BLOCKS := ["result", "grid", "highlights", "pace"]
const CHAMP_BLOCKS := ["result", "grid", "highlights", "pace", "standings", "h2h", "driver", "driver_rounds", "rounds", "next"]
# What can be picked in a block: type -> [names, usual ones]
static func picks(type: String) -> Array:
	match type:
		"result":
			return [RaceGraphics.RESULT_ITEMS, RaceGraphics.RESULT_DEFAULT]
		"grid":
			return [RaceGraphics.GRID_ITEMS, RaceGraphics.GRID_DEFAULT]
		"h2h":
			return [RaceGraphics.H2H_ITEMS, RaceGraphics.H2H_DEFAULT]
		"rounds":
			return [RaceGraphics.ROUNDS_ITEMS, RaceGraphics.ROUNDS_DEFAULT]
		"driver":
			return [RaceGraphics.STAT_ITEMS, ["races", "wins", "pod", "poles", "avg", "race_rating"]]
		"highlights":
			var names := {}
			for id in GraphicCard.HIGHLIGHTS:
				names[id] = GraphicCard.HIGHLIGHTS[id][0]
			return [names, names.keys()]
		"standings":
			return [{"gap": "Gap", "wins": "Wins", "pod": "Podiums", "poles": "Poles", "races": "Races", "dnfs": "Retirements", "avg": "Points per race",
				"drop": "Dropped", "kg": "Ballast", "rating": "Rating", "last3": "Last 3 results", "team": "Team"}, ["gap", "wins", "pod"]]
	return []


var season_now: Callable      # -> the season picked on the screen ("" = all)
var courses: Callable         # -> the tracks known
var graphic: Dictionary = {}  # the graphic being edited (a copy; {} = none open)
var selected := -1            # the block last clicked or added: outlined in the preview, not in saved images
var name_edit := LineEdit.new()
var scope_box := VBoxContainer.new()   # what the whole graphic is about: championship and race
var block_box := VBoxContainer.new()
var too_tall := Label.new()
var _timer := Timer.new()
var _tpl_dialog := FileDialog.new()   # export / import a custom graphic as a .json file
var _img_dialog := FileDialog.new()   # an image block's file
var _img_block: Dictionary = {}       # the block the image file is for


func _init() -> void:
	add_child(Ui.label("CUSTOM GRAPHIC", "SectionLabel"))
	name_edit.placeholder_text = "Name in the Image list"
	name_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	name_edit.text_changed.connect(func(t):
		graphic["name"] = t
		_edited(false))
	name_edit.text_submitted.connect(func(_t): _name_done())
	name_edit.focus_exited.connect(_name_done)
	add_child(Ui.row([name_edit, Ui.btn("Duplicate", _duplicate), Ui.btn("Delete", _delete)]))
	add_child(Ui.muted("The title is the name unless set under Customise."))
	add_child(scope_box)
	add_child(Ui.label("BLOCKS", "SectionLabel"))
	var hint := Ui.muted("Click a block here or in the picture to edit it.")
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	add_child(hint)
	add_child(block_box)
	too_tall.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	too_tall.add_theme_color_override("font_color", Color("eac45a"))
	too_tall.visible = false
	add_child(too_tall)
	add_child(Ui.label("ADD A BLOCK", "SectionLabel"))
	var adds := HFlowContainer.new()
	for n in NEW_BLOCKS:
		adds.add_child(Ui.btn(n[0], func(): _add_block((n[1] as Dictionary).duplicate(true))))
	add_child(adds)
	add_child(Ui.row([Ui.btn("Export template...", _pick_export), Ui.btn("Import template...", pick_import)]))
	add_child(HSeparator.new())
	for d in [_tpl_dialog, _img_dialog]:
		d.access = FileDialog.ACCESS_FILESYSTEM
		d.use_native_dialog = true
		add_child(d)
	_tpl_dialog.filters = PackedStringArray(["*.json ; Grid Ledger graphic"])
	_tpl_dialog.file_selected.connect(_template_file)
	_img_dialog.file_mode = FileDialog.FILE_MODE_OPEN_FILE
	_img_dialog.filters = PackedStringArray(["*.png, *.jpg, *.jpeg, *.webp ; Images"])
	_img_dialog.file_selected.connect(_image_file)
	_timer.one_shot = true
	_timer.wait_time = SAVE_AFTER
	_timer.timeout.connect(_save)
	add_child(_timer)
	visible = false


# Opens the custom graphic of a kind ("custom:<id>"), or closes the builder for any other kind.
func open(kind: String) -> void:
	flush()
	selected = -1
	visible = kind.begins_with("custom:")
	graphic = CustomGraphic.find(kind.substr(7)).duplicate(true) if visible else {}
	name_edit.text = str(graphic.get("name", ""))
	too_tall.visible = false
	_fill_scope()
	_fill_blocks()


# Writes an edit that is still waiting.
func flush() -> void:
	if not _timer.is_stopped():
		_timer.stop()
		_save()


# A new graphic from a template; returns its id. champ: the championship its blocks are about.
static func create(template := "Blank", champ := "") -> String:
	return add({"name": "New graphic" if template == "Blank" else template, "blocks": (TEMPLATES[template] as Array).duplicate(true), "champ": champ if template != "Blank" else ""})


static func create_overlay(template: String, champ: String) -> String:
	var t: Array = OVERLAYS[template]
	return add({"name": template, "champ": champ, "blocks": (t[1] as Array).duplicate(true), "overlay": (t[0] as Dictionary).duplicate()})


static func add(g: Dictionary) -> String:
	g["id"] = CustomGraphic.new_id()
	LeagueSettings.save_keys({"custom_graphics": CustomGraphic.all() + [g]})
	return g["id"]


func _duplicate() -> void:
	if graphic.is_empty():
		return
	flush()
	var g := graphic.duplicate(true)
	g["name"] = "%s (copy)" % str(g.get("name", ""))
	var old := "custom:" + str(graphic["id"])
	var id := add(g)
	var texts = LeagueSettings.get_value("graphic_custom")
	if texts is Dictionary and texts.has(old):   # its Customise texts too
		var all: Dictionary = texts.duplicate(true)
		all["custom:" + id] = all[old].duplicate(true)
		LeagueSettings.save_keys({"graphic_custom": all})
	duplicated.emit(id)


func _name_done() -> void:
	if not graphic.is_empty():
		flush()
		name_changed.emit()


func _edited(refill := true) -> void:
	if graphic.is_empty():
		return
	if refill:
		_fill_blocks()
	changed.emit()
	_timer.start()


func _save() -> void:
	if graphic.is_empty():
		return
	LeagueSettings.save_keys({"custom_graphics": CustomGraphic.all().map(func(g):
		return graphic.duplicate(true) if str(g["id"]) == str(graphic["id"]) else g)})


func _delete() -> void:
	if graphic.is_empty():
		return
	var id := str(graphic["id"])
	Ui.confirm(self, "Delete this graphic?", "\"%s\" is deleted with its texts and presets. Images already saved stay. Export it first to keep a copy." % str(graphic.get("name", "")), "Delete", func():
		_timer.stop()
		graphic = {}
		LeagueSettings.save_keys({"custom_graphics": CustomGraphic.all().filter(func(g): return str(g["id"]) != id)})
		GraphicCustomise.forget("custom:" + id)
		removed.emit(id), true)


# ---------- files ----------
func pick_import() -> void:
	_tpl_dialog.file_mode = FileDialog.FILE_MODE_OPEN_FILE
	_tpl_dialog.popup_centered_ratio(0.6)


func _pick_export() -> void:
	if graphic.is_empty():
		return
	flush()
	_tpl_dialog.file_mode = FileDialog.FILE_MODE_SAVE_FILE
	_tpl_dialog.current_file = str(graphic.get("name", "graphic")).validate_filename() + ".json"
	_tpl_dialog.popup_centered_ratio(0.6)


func _template_file(path: String) -> void:
	if _tpl_dialog.file_mode == FileDialog.FILE_MODE_SAVE_FILE:
		var err := AppPaths.write_text(path, CustomGraphic.export_json(graphic))
		notice.emit(("Saved the template %s." if err == OK else "Could not write %s.") % path.get_file())
		return
	var id := CustomGraphic.import_json(FileAccess.get_file_as_string(path))
	if id == "":
		notice.emit("%s is not a Grid Ledger graphic template." % path.get_file())
		return
	added.emit(id)
	notice.emit("Imported the graphic \"%s\"." % str(CustomGraphic.find(id).get("name", "")))


func _image_file(path: String) -> void:
	_img_block["path"] = SettingsView.keep_logo(path)   # a copy in the data folder, as the league logo
	_edited()


# ---------- what the graphic is about ----------
# The season the pickers list: the one shown, or the latest with results for "All seasons".
func _season() -> String:
	return CustomGraphic.context(graphic, season_now.call())["season"]


func _champ_items(none: String) -> Array:
	var keys: Array = Reports.season_points(_season()).keys()
	keys.sort()
	return [["", none]] + keys.map(func(k): return [str(k), LeagueSettings.label(str(k))])


func _race_items(none: String) -> Array:
	var series: String = CustomGraphic.context(graphic, season_now.call())["series"]
	return [["", none]] + RaceGraphics.events("race", _season(), series).map(func(h): return [str(h["file"]), RaceGraphics.event_label(h)])


func _fill_scope() -> void:
	Ui.clear(scope_box)
	if graphic.is_empty():
		return
	_fill_overlay()
	scope_box.add_child(Ui.label("WHOLE GRAPHIC", "SectionLabel"))
	for x in [["champ", "Championship", _champ_items("None (every block picks its own)")], ["race", "Race", _race_items("The latest one")]]:
		scope_box.add_child(Ui.muted(x[1]))
		var p := Ui.pick(x[2], str(graphic.get(x[0], "")), func(v):
			graphic[x[0]] = v
			if x[0] == "champ":
				graphic["race"] = ""
				_fill_scope.call_deferred()
			_edited())
		p.clip_text = true
		p.tooltip_text = "The season is the one picked above. A block follows these unless it has its own."
		scope_box.add_child(p)


# Stream overlay: where it sits and how it looks. Any custom graphic can be one.
func _fill_overlay() -> void:
	var on := graphic.has("overlay")
	scope_box.add_child(Ui.tick("Stream overlay", on, func(x):
		if x:
			graphic["overlay"] = {"place": "top_right", "width": 620}
		else:
			graphic.erase("overlay")
		_fill_scope.call_deferred()
		overlay_changed.emit()
		_edited(), "See-through, 1920 x 1080, for OBS. The Overlays screen publishes it with the others."))
	if not on:
		return
	var o: Dictionary = graphic["overlay"]
	var put := func(v: Variant, k: String):
		o[k] = v
		_edited(false)
	var places := GraphicCard.PLACES.keys().map(func(k): return [k, GraphicCard.PLACES[k][0]])
	scope_box.add_child(Ui.row([Ui.muted("Place"), Ui.pick(places, str(o.get("place", "top_right")), put.bind("place"))]))
	scope_box.add_child(Ui.row([Ui.muted("Width"), Ui.spin(320, 1840, float(o.get("width", 620)), put.bind("width"), "px", 10),
		Ui.muted("Text"), Ui.spin(50, 160, float(o.get("text", 100)), put.bind("text"), "%", 5)]))
	scope_box.add_child(Ui.row([Ui.muted("Background"), Ui.spin(20, 100, float(o.get("solid", 92)), put.bind("solid"), "%", 5),
		Ui.tick("Title", bool(o.get("title", true)), put.bind("title"))]))


# The season above changed: the pickers list that season's championships and races.
func season_changed() -> void:
	_fill_scope()
	_fill_blocks()


# Another block to edit (clicked here or in the picture); -1 closes them all.
func select(i: int) -> void:
	if i == selected or i >= (graphic.get("blocks", []) as Array).size():
		return
	selected = i
	_fill_blocks.call_deferred()
	changed.emit()


# How far the content runs over the bottom of the image (0 = fits).
func show_overflow(px: int) -> void:
	too_tall.visible = px > 4 and not graphic.is_empty()
	too_tall.text = "Too tall for this size: about %d px run off the bottom. Fewer rows, side-by-side blocks or a taller size fix it." % px


# ---------- the blocks ----------
func _add_block(b: Dictionary) -> void:
	if graphic.is_empty():
		return
	graphic["blocks"] = (graphic.get("blocks", []) as Array) + [b]
	selected = (graphic["blocks"] as Array).size() - 1
	_edited()


func _fill_blocks() -> void:
	Ui.clear(block_box)
	var blocks: Array = graphic.get("blocks", [])
	for i in blocks.size():
		block_box.add_child(_block_card(i, blocks[i]))


# A block's card: heading, up / down / remove, then the editor for its type.
func _block_card(i: int, b: Dictionary) -> Control:
	var blocks: Array = graphic["blocks"]
	var panel := PanelContainer.new()
	panel.theme_type_variation = "Card"
	if i == selected:   # the block open for editing: outlined as in the picture
		var sb := StyleBoxFlat.new()
		sb.bg_color = UiTheme.SURFACE
		sb.border_color = UiTheme.ACCENT
		sb.set_border_width_all(1)
		sb.set_corner_radius_all(UiTheme.RADIUS)
		sb.set_content_margin_all(12)
		panel.add_theme_stylebox_override("panel", sb)
	panel.mouse_filter = Control.MOUSE_FILTER_PASS
	panel.gui_input.connect(func(ev):
		if ev is InputEventMouseButton and ev.pressed and ev.button_index == MOUSE_BUTTON_LEFT:
			select(i))
	var v := VBoxContainer.new()
	panel.add_child(v)
	var head := Ui.label("%d · %s" % [i + 1, str(CustomGraphic.NAMES.get(str(b["type"]), b["type"])).to_upper()], "SectionLabel")
	head.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.clip_text = true
	var move := func(step: int):
		var j := i + step
		if j >= 0 and j < blocks.size():
			blocks[i] = blocks[j]
			blocks[j] = b
			if selected == i:   # the outline follows the block
				selected = j
			elif selected == j:
				selected = i
			_edited()
	v.add_child(Ui.row([head, Ui.icon_btn("↑", move.bind(-1), "Move up"), Ui.icon_btn("↓", move.bind(1), "Move down"),
		Ui.icon_btn("×", func():
			blocks.remove_at(i)
			selected = -1
			_edited(), "Remove")]))
	if i != selected:   # closed: what it holds, in a line
		var sum := Ui.muted(_summary(b))
		sum.clip_text = true
		sum.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		sum.mouse_filter = Control.MOUSE_FILTER_PASS
		v.add_child(sum)
		return panel
	v.add_child(Ui.row([Ui.muted("Width"), Ui.pick(WIDTHS, str(b.get("width", "full")), _put.bind(b, "width"))]))
	var title := LineEdit.new()
	title.text = str(b.get("heading", ""))
	title.placeholder_text = "Heading over the block (none)"
	title.text_changed.connect(_put.bind(b, "heading"))
	v.add_child(title)
	if str(b["type"]) in CHAMP_BLOCKS:
		_edit_data(v, b)
	match str(b["type"]):
		"text":
			_edit_text(v, b)
		"table":
			_edit_table(v, b)
		"podium":
			_source_pickers(v, b)
			_column_picker(v, b)
		"chart":
			_edit_chart(v, b)
		"map":
			var items: Array = [["", "Pick a track"]] + courses.call().map(func(c): return [str(c), str(c)])
			var p := Ui.pick(items, str(b.get("course", "")), _put.bind(b, "course"))
			p.clip_text = true
			v.add_child(p)
		"image":
			_edit_image(v, b)
		"tiles":
			_edit_tiles(v, b)
	return panel


func _summary(b: Dictionary) -> String:
	var out := PackedStringArray()
	if str(b.get("width", "full")) != "full":
		out.append({"half": "Half width", "third": "One third", "wide": "Two thirds"}[b["width"]])
	for k in ["heading", "text", "table", "course"]:
		if str(b.get(k, "")) != "":
			out.append(str(b[k]))
	if b.has("report"):
		out.append(str(CustomGraphic.source(str(b["report"])).get("name", "")))
	for k in ["driver", "a", "b"]:
		if b.has(k):
			out.append(_driver_name(str(b[k])))
	if str(b.get("path", "")) != "":
		out.append(str(b["path"]).get_file())
	return " · ".join(out) if not out.is_empty() else "Click to edit"


const PLACES := {"@1": "Championship leader", "@2": "2nd in the championship", "@3": "3rd in the championship", "@win": "Winner of the race"}


static func _driver_name(ref: String) -> String:
	return str(PLACES.get(ref, Elo.pretty(ref)))


# Blocks about a race, championship or driver: their pickers, what they show, how many rows.
func _edit_data(v: VBoxContainer, b: Dictionary) -> void:
	var type := str(b["type"])
	var add := func(label: String, p: Control):
		p.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		if p is OptionButton:
			p.clip_text = true
		v.add_child(Ui.row([Ui.muted(label), p]))
	add.call("Of", Ui.pick(_champ_items("The graphic's championship"), str(b.get("champ", "")), func(x):
		b["champ"] = x
		_edited()))
	if type in RACE_BLOCKS:
		add.call("Race", Ui.pick(_race_items("The graphic's race"), str(b.get("race", "")), _put.bind(b, "race")))
	for k in ["driver", "a", "b"]:
		if b.has(k):
			add.call({"driver": "Driver", "a": "Left", "b": "Right"}[k], Ui.pick(_driver_items(b), str(b[k]), _put.bind(b, k)))
	if b.has("rows"):
		v.add_child(Ui.row([Ui.muted("Rows"), Ui.spin(0 if type == "result" else 1, 40, int(b["rows"]), _put_int.bind(b, "rows"))] + ([Ui.muted("0 = everyone")] if type == "result" else [])))
	for x in [["tiles", "rounds", "Number tiles"], ["by_round", "h2h", "Round by round"], ["grades", "driver", "Driver grades"]]:
		if type == x[1]:
			v.add_child(Ui.tick(x[2], bool(b.get(x[0], x[0] != "grades")), _put.bind(b, x[0])))
	var p := picks(type)
	if p.is_empty():
		return
	v.add_child(Ui.muted("Shown (in the order ticked)"))
	var flow := HFlowContainer.new()
	for id in p[0]:
		flow.add_child(Ui.tick(str(p[0][id]), (b.get("columns", p[1]) as Array).has(id), func(on):
			var cols: Array = (b.get("columns", p[1]) as Array).duplicate()
			cols.erase(id)
			if on:
				cols.append(id)
			_put(cols, b, "columns")))
	v.add_child(flow)


func _driver_items(b: Dictionary) -> Array:
	var out := PLACES.keys().map(func(k): return [k, PLACES[k]])
	var ctx := CustomGraphic.context({"champ": b["champ"] if str(b.get("champ", "")) != "" else graphic.get("champ", "")}, season_now.call())
	var names := RaceGraphics.standing_names(ctx["season"], ctx["champ"])
	for k in ["driver", "a", "b"]:   # one picked in another championship stays in the list
		if b.has(k) and not str(b[k]).begins_with("@") and not names.has(b[k]):
			names.append(str(b[k]))
	return out + names.map(func(n): return [n, Elo.pretty(n)])


# One value of a block changed: the card stays as it is, the preview follows.
func _put(value: Variant, b: Dictionary, key: String) -> void:
	b[key] = value
	_edited(false)


func _put_int(value: float, b: Dictionary, key: String) -> void:
	_put(int(value), b, key)


func _heads(b: Dictionary) -> Array:
	return CustomGraphic.table(str(b.get("report", "")), str(b.get("table", "")), season_now.call()).get("headers", [])


# [["", none], [header, header], ...] for a drop-down
func _head_items(b: Dictionary, none: String) -> Array:
	return ([["", none]] if none != "" else []) + _heads(b).map(func(h): return [str(h), str(h)])


func _edit_text(v: VBoxContainer, b: Dictionary) -> void:
	var e := LineEdit.new()
	e.text = str(b.get("text", ""))
	e.placeholder_text = "Text"
	e.text_changed.connect(_put.bind(b, "text"))
	v.add_child(e)
	v.add_child(Ui.pick([["normal", "Bold line"], ["heading", "Small heading"], ["note", "Small note"]], str(b.get("style", "note")), _put.bind(b, "style")))


func _edit_table(v: VBoxContainer, b: Dictionary) -> void:
	_source_pickers(v, b)
	var heads := _heads(b)
	v.add_child(Ui.muted("Columns (none ticked = all; shown in the report's order)"))
	var flow := HFlowContainer.new()
	for h in heads:
		flow.add_child(Ui.tick(str(h), (b.get("columns", []) as Array).has(str(h)), func(on):
			var cols: Array = (b.get("columns", []) as Array).duplicate()
			cols.erase(str(h))
			if on:
				cols.append(str(h))
			cols.sort_custom(func(x, y): return heads.find(x) < heads.find(y))   # the report's own order
			_put(cols, b, "columns")))
	v.add_child(flow)
	v.add_child(Ui.row([Ui.muted("Sort"), Ui.pick(_head_items(b, "As the report"), str(b.get("sort", "")), _put.bind(b, "sort")),
		Ui.tick("highest first", bool(b.get("desc", true)), _put.bind(b, "desc"))]))
	v.add_child(Ui.row([Ui.muted("Rows"), Ui.spin(1, 30, int(b.get("rows", 10)), _put_int.bind(b, "rows")),
		Ui.muted("Bar on"), Ui.pick(_head_items(b, "none"), str(b.get("bar", "")), _put.bind(b, "bar"))]))
	v.add_child(Ui.tick("The report's note under the table", bool(b.get("note", false)), _put.bind(b, "note")))


func _edit_chart(v: VBoxContainer, b: Dictionary) -> void:
	var season: String = season_now.call()
	if season == "":
		v.add_child(Ui.muted("Pick a season above."))
	else:
		var keys: Array = Reports.season_points(season).keys()
		keys.sort()
		v.add_child(Ui.pick([["", "Pick a championship"]] + keys.map(func(k): return [str(k), LeagueSettings.label(str(k))]),
			str(b.get("champ", "")), _put.bind(b, "champ")))
	v.add_child(Ui.row([Ui.muted("Drivers"), Ui.spin(1, 8, int(b.get("top", 5)), _put_int.bind(b, "top"))]))


func _edit_image(v: VBoxContainer, b: Dictionary) -> void:
	var file := LineEdit.new()
	file.text = str(b.get("path", "")).get_file()
	file.placeholder_text = "no file"
	file.editable = false
	file.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	v.add_child(Ui.row([file, Ui.btn("Choose...", func():
		_img_block = b
		_img_dialog.popup_centered_ratio(0.6))]))
	v.add_child(Ui.row([Ui.muted("Height"), Ui.spin(60, 1000, int(b.get("height", 300)), _put_int.bind(b, "height"), "px", 10)]))


func _edit_tiles(v: VBoxContainer, b: Dictionary) -> void:
	var tiles: Array = b.get("tiles", [])
	for k in tiles.size():
		var t: Dictionary = tiles[k]
		var tl := Ui.muted("Tile %d" % (k + 1))
		tl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		v.add_child(Ui.row([tl, Ui.icon_btn("×", func():
			tiles.remove_at(k)
			_edited(), "Remove")]))
		_source_pickers(v, t)
		_column_picker(v, t, "Number of rows")
		var le := LineEdit.new()
		le.placeholder_text = "Label (empty = the column's name)"
		le.text = str(t.get("label", ""))
		le.text_changed.connect(_put.bind(t, "label"))
		v.add_child(le)
	if tiles.size() < 4:
		v.add_child(Ui.btn("+ tile", func():
			tiles.append({"report": "standings", "table": "", "column": "", "label": "", "low": false})
			_edited()))


# The report and table pickers of a table, podium or tile. Another table: its columns start over.
func _source_pickers(v: VBoxContainer, b: Dictionary) -> void:
	var start_over := func(value: Variant, key: String):
		b.merge({"columns": [], "sort": "", "bar": "", "column": ""}, true)
		if key == "report":
			b["table"] = ""
		b[key] = str(value)
		_edited()
	v.add_child(Ui.pick(CustomGraphic.sources().map(func(r): return [r["fn"], str(r["name"])]), str(b.get("report", "")), start_over.bind("report")))
	var ts := CustomGraphic.tables(str(b.get("report", "")), season_now.call())
	if ts.size() > 1:
		v.add_child(Ui.pick(ts.map(func(t): return [str(t["title"]), LeagueSettings.label(str(t["title"]))]), str(b.get("table", "")), start_over.bind("table")))


# The column a podium or tile ranks by, highest or lowest.
func _column_picker(v: VBoxContainer, b: Dictionary, none := "") -> void:
	var cp := Ui.pick(_head_items(b, none), str(b.get("column", "")), _put.bind(b, "column"))
	cp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	v.add_child(Ui.row([cp, Ui.tick("lowest", bool(b.get("low", false)), _put.bind(b, "low"), "Off: the highest value of the column. On: the lowest.")]))
