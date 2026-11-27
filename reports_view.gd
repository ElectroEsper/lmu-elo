class_name ReportsView
extends VBoxContainer
## The Reports screen: pick a report, optionally an event or two drivers, and read the tables.
## Needs the autoloads "Elo" and "Reports", plus table_view.gd, sort_table.gd and rating_chart.gd.

signal notice(text: String)

const REPORTS := [
	{"name": "Biggest movers", "kind": "event", "fn": "movers"},
	{"name": "Upsets", "kind": "event", "fn": "upsets"},
	{"name": "Event detail", "kind": "event", "fn": "event_detail"},
	{"name": "Rating history", "kind": "all", "fn": "rating_history"},
	{"name": "Race vs quali", "kind": "all", "fn": "race_vs_quali"},
	{"name": "Consistency", "kind": "all", "fn": "consistency", "season": true},
	{"name": "Grid vs finish", "kind": "all", "fn": "grid_vs_finish", "season": true},
	{"name": "Rookies", "kind": "all", "fn": "rookies"},
	{"name": "Standings", "kind": "all", "fn": "standings", "season": true},
	{"name": "Season recap", "kind": "all", "fn": "season_recap", "season": true},
	{"name": "Ranks", "kind": "all", "fn": "ranks"},
	{"name": "Forecast record", "kind": "all", "fn": "forecast_record"},
	{"name": "Wet weather", "kind": "all", "fn": "wet_weather"},
	{"name": "Car balance", "kind": "all", "fn": "car_balance", "season": true},
	{"name": "Licence points", "kind": "all", "fn": "licence_points"},
	{"name": "Head to head", "kind": "pair", "fn": "head_to_head"},
]

# the list on the left, grouped: [group, [report names]]
const GROUPS := [["RACE", ["Biggest movers", "Upsets", "Event detail"]],
	["SEASON", ["Standings", "Season recap", "Rookies", "Forecast record", "Licence points"]],
	["DRIVERS", ["Rating history", "Race vs quali", "Consistency", "Grid vs finish", "Ranks", "Wet weather", "Head to head"]],
	["CARS", ["Car balance"]]]

var report_picker := OptionButton.new()   # the report shown (kept in step with the list; not shown)
var report_list := ItemList.new()
var event_picker := OptionButton.new()
var pair_box := HFlowContainer.new()
var board_picker := OptionButton.new()
var driver_a := OptionButton.new()
var driver_b := OptionButton.new()
var season_pick := OptionButton.new()   # season filter for the season-aware reports
var out_tabs := TabContainer.new()

var shown: Array = []     # tables currently displayed
var _boards: Array = []   # class/session pairs for the head-to-head picker


func _ready() -> void:
	var cols := HBoxContainer.new()
	cols.size_flags_vertical = Control.SIZE_EXPAND_FILL
	cols.add_theme_constant_override("separation", 14)
	add_child(cols)
	report_list.custom_minimum_size = Vector2(190, 0)
	report_list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	cols.add_child(report_list)
	var right := VBoxContainer.new()
	right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	cols.add_child(right)
	var bar := HFlowContainer.new()
	right.add_child(bar)
	for r in REPORTS:
		report_picker.add_item(r["name"])
	report_picker.item_selected.connect(_on_param_changed)
	report_picker.visible = false
	bar.add_child(report_picker)
	for g in GROUPS:
		var h := report_list.add_item(g[0])
		report_list.set_item_selectable(h, false)
		report_list.set_item_disabled(h, true)
		for nm in g[1]:
			var i := report_list.add_item("   " + nm)
			for k in REPORTS.size():
				if REPORTS[k]["name"] == nm:
					report_list.set_item_metadata(i, k)
	report_list.item_selected.connect(func(i: int):
		var k = report_list.get_item_metadata(i)
		if k != null:
			report_picker.select(int(k))
			_run())
	_sync_list()
	event_picker.item_selected.connect(_on_param_changed)
	bar.add_child(event_picker)
	season_pick.item_selected.connect(_on_param_changed)
	bar.add_child(season_pick)
	var export_btn := Button.new()
	export_btn.text = "Export report to Excel"
	export_btn.pressed.connect(_export)
	bar.add_child(export_btn)

	board_picker.item_selected.connect(_on_board_changed)
	pair_box.add_child(board_picker)
	driver_a.item_selected.connect(_on_param_changed)
	pair_box.add_child(driver_a)
	driver_b.item_selected.connect(_on_param_changed)
	pair_box.add_child(driver_b)
	right.add_child(pair_box)

	out_tabs.size_flags_vertical = Control.SIZE_EXPAND_FILL
	right.add_child(out_tabs)


# The list shows the report picked (also when it was picked another way).
func _sync_list() -> void:
	for i in report_list.item_count:
		if report_list.get_item_metadata(i) != null and int(report_list.get_item_metadata(i)) == report_picker.selected:
			report_list.select(i)


# Called whenever the Reports screen is opened or the data changed
func refresh() -> void:
	event_picker.clear()
	for i in range(Elo.history.size() - 1, -1, -1):   # newest first
		event_picker.add_item(Elo.history[i]["file"], i)
	if event_picker.item_count > 0:
		event_picker.select(0)
	_boards = Elo.boards()
	board_picker.clear()
	for b in _boards:
		board_picker.add_item(LeagueSettings.label("%s %s" % [b[0], b[1]]))
	if board_picker.item_count > 0:
		board_picker.select(0)
	_fill_drivers()
	# seasons, newest first; the latest season is preselected the first time
	var keep_season := season_pick.get_item_text(season_pick.selected) if season_pick.selected >= 0 else ""
	season_pick.clear()
	var seasons := Elo.seasons()
	seasons.reverse()
	for s in seasons:
		season_pick.add_item(s)
	season_pick.add_item("All seasons")
	season_pick.select(0)
	for i in season_pick.item_count:
		if season_pick.get_item_text(i) == keep_season:
			season_pick.select(i)
	_run()


func _fill_drivers() -> void:
	driver_a.clear()
	driver_b.clear()
	if board_picker.selected < 0:
		return
	var b: Array = _boards[board_picker.selected]
	for r in Elo.leaderboard(b[0], b[1]):
		# shown tidied; the stored name rides along as metadata
		driver_a.add_item(Elo.pretty(r["name"]))
		driver_a.set_item_metadata(driver_a.item_count - 1, r["name"])
		driver_b.add_item(Elo.pretty(r["name"]))
		driver_b.set_item_metadata(driver_b.item_count - 1, r["name"])
	if driver_b.item_count > 1:
		driver_b.select(1)


func _on_param_changed(_index: int) -> void:
	_run()


func _on_board_changed(_index: int) -> void:
	_fill_drivers()
	_run()


func _clear(container: Node) -> void:
	for c in container.get_children():
		container.remove_child(c)
		c.queue_free()


func _message(text: String) -> void:
	shown = []
	_clear(out_tabs)
	var l := Label.new()
	l.text = text
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.custom_minimum_size = Vector2(480, 0)
	out_tabs.add_child(l)
	out_tabs.set_tab_title(0, "Info")


func _run() -> void:
	if report_picker.selected < 0:
		return
	var rep: Dictionary = REPORTS[report_picker.selected]
	event_picker.visible = rep["kind"] == "event"
	pair_box.visible = rep["kind"] == "pair"
	season_pick.visible = rep.get("season", false)
	Reports.season = ""
	if season_pick.visible and season_pick.selected >= 0 and season_pick.get_item_text(season_pick.selected) != "All seasons":
		Reports.season = season_pick.get_item_text(season_pick.selected)

	var tables: Array = []
	match rep["kind"]:
		"event":
			if event_picker.item_count == 0:
				_message("No history yet. Confirm a result file, or press Recompute all to build it from the saved events.")
				return
			tables = Reports.call(rep["fn"], event_picker.get_selected_id())
		"pair":
			if board_picker.selected < 0 or driver_a.item_count < 2:
				_message("Head to head needs at least two rated drivers in a class.")
				return
			var b: Array = _boards[board_picker.selected]
			tables = Reports.head_to_head(b[0], b[1],
				str(driver_a.get_item_metadata(driver_a.selected)),
				str(driver_b.get_item_metadata(driver_b.selected)))
		_:
			tables = Reports.call(rep["fn"])

	if tables.is_empty():
		_message("Nothing to show yet. Confirm a result file, or press Recompute all.")
		return
	shown = tables
	_clear(out_tabs)
	for t in tables:
		out_tabs.add_child(TableView.build(t))
		out_tabs.set_tab_title(out_tabs.get_tab_count() - 1, LeagueSettings.label(t["title"]))


# ---------- Excel export of the report on screen ----------
func _export() -> void:
	if shown.is_empty():
		notice.emit("Nothing to export in this report.")
		return
	var sheets := []
	for t in shown:
		sheets.append({"name": LeagueSettings.label(t["title"]), "headers": t["headers"], "rows": t["rows"]})
	var report_name: String = REPORTS[report_picker.selected]["name"]
	if Reports.season != "":
		report_name += " " + Reports.season
	var dir := AppPaths.exports()
	var stamp := Time.get_datetime_string_from_system().replace(":", "-")
	var path := "%s/lmu_%s_%s.xlsx" % [dir, report_name.to_lower().replace(" ", "_"), stamp]
	var err := Elo.write_xlsx(path, sheets)
	if err == OK:
		notice.emit("Exported: " + path)
		OS.shell_open(dir)
	else:
		notice.emit("Export failed (error %d)" % err)
