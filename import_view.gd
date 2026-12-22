class_name ImportView
extends VBoxContainer
## "Import" screen. Files dropped anywhere on the window (or chosen here) go through four steps:
##   1. home: where to drop, what can go in, the latest imports
##   2. overview: every file read and listed with what it is and what will happen to it; league
##      results get their season, series and round here (suggested), before anything is stored
##   3. review: one league result at a time (order, similar names) - every one, or only those with
##      a question, as ticked on the overview
##   4. summary: what was done, what was left out and why, and where to go next
## The main screen (review_screen.gd) hands the dropped .xml files to start_files(); telemetry
## dropped with them waits and is imported afterwards, when their tracks are known.

var shell: Node   # the main screen: status bar, progress, background work, show_view, data_changed

const INCOMING := "user://incoming"
const KINDS := [["league", "League result"], ["training", "Training data"], ["skip", "Leave out"]]
const STATE_TEXT := {"unreadable": "Cannot be read", "practice": "Practice or warm-up only", "empty": "No qualifying or race result in it", "known": "Already imported"}

var items: Array = []          # one per file: {"path", "name", "draft", "state": "new" / STATE_TEXT key, "kind", "why", "ln": league name parts}
var queue: Array = []          # league items still to rate
var draft := {}                # the result on the review step
var telemetry: Array = []      # .csv paths waiting for the results dropped with them
var log := {}                  # what the batch did, for the summary

var steps := {}                # "home" / "overview" / "review" / "summary" -> its page
var step := "home"
var check_each := CheckBox.new()
var file_dialog := FileDialog.new()
var folder_dialog := FileDialog.new()
# overview
var over_title := Label.new()
var over_rows := VBoxContainer.new()
var over_error := Label.new()
var go_btn := Button.new()
# review
var rev_title := Label.new()
var rev_sub := Label.new()
var questions := VBoxContainer.new()
var grid_check := CheckBox.new()
var tabs := TabContainer.new()
var confirm_btn := Button.new()
var rest_btn := Button.new()
var undo_btn := Button.new()
var _orders_before := {}       # the order as read, for "Undo my changes"
var _merged: Array = []        # names answered with "Yes, it is ..." on this result


func _ready() -> void:
	for k in ["home", "overview", "review", "summary"]:
		var page := VBoxContainer.new()
		page.size_flags_vertical = Control.SIZE_EXPAND_FILL
		page.add_theme_constant_override("separation", 12)
		add_child(page)
		steps[k] = page
	for d in [file_dialog, folder_dialog]:
		d.access = FileDialog.ACCESS_FILESYSTEM
		d.use_native_dialog = true
		add_child(d)
	file_dialog.file_mode = FileDialog.FILE_MODE_OPEN_FILES
	file_dialog.filters = PackedStringArray(["*.xml, *.csv ; Results and telemetry"])
	file_dialog.files_selected.connect(func(p: PackedStringArray): shell._on_files_dropped(p))
	folder_dialog.file_mode = FileDialog.FILE_MODE_OPEN_DIR
	folder_dialog.dir_selected.connect(func(p: String): shell._on_files_dropped(PackedStringArray([p])))
	_build_overview()
	_build_review()
	_go("home")


func refresh() -> void:
	if step == "home":
		_fill_home()


func _go(k: String) -> void:
	step = k
	for x in steps:
		steps[x].visible = x == k
	if k == "home":
		_fill_home()


# ---------- 1. home ----------
func _fill_home() -> void:
	var page: VBoxContainer = steps["home"]
	Ui.clear(page)
	var zone := Ui.card(page, "")
	zone.alignment = BoxContainer.ALIGNMENT_CENTER
	zone.custom_minimum_size = Vector2(0, 170)
	var big := Ui.label("Drop files anywhere on this window", "HeaderMedium")
	big.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	zone.add_child(big)
	var sm := Ui.muted("Result files, telemetry or whole folders. You see what everything is before anything is saved.")
	sm.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	zone.add_child(sm)
	var pick := Ui.btn("Choose files...", func(): file_dialog.popup_centered_ratio(0.6))
	pick.theme_type_variation = "AccentButton"
	var row := Ui.row([pick, Ui.btn("Choose a folder...", func(): folder_dialog.popup_centered_ratio(0.6))], 8)
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	zone.add_child(row)
	var kinds := HBoxContainer.new()
	kinds.add_theme_constant_override("separation", 12)
	page.add_child(kinds)
	for x in [["LEAGUE RESULTS (.XML)", "Your league's qualifying and race files. Rated: they feed ratings, standings, driver grades and forecasts."],
			["TRAINING DATA (.XML)", "Any other online or practice race. Only its lap data is used, for tracks and cars. No driver is rated or stored."],
			["TELEMETRY (.CSV)", "MoTeC exports. They give a track its map, corners and lap profile."]]:
		var c := Ui.card(kinds, x[0])
		(c.get_parent() as Control).size_flags_horizontal = Control.SIZE_EXPAND_FILL
		c.add_child(Ui.note(x[1]))
	if Elo.history.is_empty():
		return
	var last := Ui.card(page, "LATEST LEAGUE RESULTS")
	(last.get_parent() as Control).size_flags_vertical = Control.SIZE_EXPAND_FILL
	var t := SortTable.new()
	t.size_flags_vertical = Control.SIZE_EXPAND_FILL
	last.add_child(t)
	var rows := []
	for i in range(Elo.history.size() - 1, maxi(Elo.history.size() - 13, -1), -1):
		var h: Dictionary = Elo.history[i]
		rows.append([Time.get_date_string_from_unix_time(int(h.get("time", 0))) if int(h.get("time", 0)) > 0 else "", Elo.event_title(str(h["file"])), str(h.get("course", "")), _field(h["changes"])])
	t.set_table(["Date", "Event", "Track", "Drivers"], rows)


# "17 GT3, 5 Hyper" from rated changes
static func _field(changes: Array) -> String:
	var n := {}
	for c in changes:
		if not n.has(c["cls"]):
			n[c["cls"]] = {}
		n[c["cls"]][c["driver"]] = true
	return _count_text(n)


static func _count_text(n: Dictionary) -> String:
	var keys := n.keys()
	keys.sort_custom(func(a, b): return Predict.class_rank(str(a)) < Predict.class_rank(str(b)))
	return ", ".join(PackedStringArray(keys.map(func(c): return "%d %s" % [(n[c] as Dictionary).size(), LeagueSettings.label(str(c))])))


# ---------- reading the files ----------
# One file, several files or whole folders (expanded by the main screen), and telemetry to import after them.
func start_files(paths: Array, csv: Array = []) -> void:
	shell.show_view("review")
	telemetry = csv
	paths.sort_custom(func(a, b): return str(a).get_file() < str(b).get_file())
	# Copied in right away: files dragged straight out of a .zip (or from a cloud folder) can be
	# temporary copies that are gone a moment later.
	var staged := _stage(paths)
	items = []
	for i in staged["paths"].size():
		var path: String = staged["paths"][i]
		shell.progress(i, staged["paths"].size(), "Reading %s (%d of %d)..." % [path.get_file(), i + 1, staged["paths"].size()])
		var d: Dictionary = await shell.in_background(func(): return Elo.build_draft(path))
		items.append(_item(path, d))
	for n in staged["unreadable"]:
		items.append({"path": "", "name": n, "draft": {}, "state": "unreadable", "kind": "skip", "why": "", "ln": {}})
	shell.progress_done()
	_mark_repeats()
	items.sort_custom(func(a, b): return _time(a) < _time(b) if _time(a) != _time(b) else str(a["name"]) < str(b["name"]))
	_suggest_names()
	var usable := items.filter(func(it): return it["state"] == "new")   # what needs an answer first
	items = usable + items.filter(func(it): return it["state"] != "new")
	shell.set_status("Read %d file%s. Check the list, then import." % [items.size(), "" if items.size() == 1 else "s"])
	_fill_overview()
	_go("overview")


static func _time(it: Dictionary) -> int:
	return int(it.get("time", 0))


func _item(path: String, d: Dictionary) -> Dictionary:
	var it := {"path": path, "name": path.get_file(), "draft": d, "state": "new", "kind": "skip", "why": "", "ln": {}, "time": Elo.event_time(d) if not d.get("unreadable", false) else 0}
	if d.get("unreadable", false):
		it["state"] = "unreadable"
	elif not Elo.has_sessions(d):
		it["state"] = "practice" if d.get("practice_only", false) else "empty"
	elif d["duplicate"]:
		it["state"] = "known"
	else:
		var s := _looks_like(d)
		it["kind"] = s[0]
		it["why"] = s[1]
	return it


# League or training? By the file name, else by how many of its drivers have raced in the league.
static func _looks_like(d: Dictionary) -> Array:
	if Elo.is_league_name(str(d["file"])):
		return ["league", "Named like a league result."]
	var known := {}
	for n in Elo.known_names():
		known[str(n)] = true
	if known.is_empty():
		return ["league", "Your first results: choose Training data for races outside your league."]
	var all := {}
	var ours := 0
	for sess in d["orders"]:
		for cls in d["orders"][sess]:
			for n in d["orders"][sess][cls]:
				if not all.has(n):
					all[n] = true
					ours += 1 if known.has(Elo.resolve(str(n))) else 0
	var why := "%d of its %d drivers have raced in your league." % [ours, all.size()]
	return ["league" if ours * 2 >= all.size() else "training", why]


# Two files of the same drop holding the same sessions: the second one is left out.
func _mark_repeats() -> void:
	var seen := {}
	for it in items:
		if it["state"] != "new":
			continue
		var ids: Array = it["draft"].get("ids", [])
		if not ids.is_empty() and ids.all(func(id): return seen.has(id)):
			it["state"] = "known"
			it["kind"] = "skip"
			it["draft"]["duplicate_of"] = seen[ids[0]]
			continue
		for id in ids:
			seen[id] = it["name"]


# Season, series and round for the league files named another way, following each other in time:
# the qualifying and the race of one evening share a round, the next evening is the next round.
func _suggest_names() -> void:
	var used := {}   # "season|code" -> highest round given in this batch
	var before := {}
	for it in items:
		if it["state"] != "new" or Elo.is_league_name(str(it["draft"]["file"])):
			continue
		var d: Dictionary = it["draft"]
		var ln: Dictionary = Elo.suggest_league_name(d)
		var here := "%s|%s" % [Elo.event_date(d), d.get("track", {}).get("TrackCourse", "")]
		var race: bool = d["orders"].has("race")
		if before.get("here", "") == here and not (race and before["race"]):   # quali, then its race
			for k in ["season", "code", "round"]:
				ln[k] = before["ln"][k]
		else:
			var key := "%d|%s" % [ln["season"], ln["code"]]
			if used.has(key) and int(ln["round"]) <= int(used[key]):
				ln["round"] = int(used[key]) + 1
			if it["kind"] == "league":   # training files take no round
				used[key] = maxi(int(used.get(key, 0)), int(ln["round"]))
		it["ln"] = ln
		if it["kind"] == "league":
			before = {"here": here, "race": race, "ln": ln}


# Copies dropped result files into user://incoming (cleared first). Returns {"paths": copies,
# "unreadable": [file names that could not be read]}. Same-named files from different folders
# each get their own subfolder, so none overwrites another.
func _stage(paths: Array) -> Dictionary:
	if DirAccess.dir_exists_absolute(INCOMING):
		_clear_dir(INCOMING)
	DirAccess.make_dir_recursive_absolute(INCOMING)
	var out := []
	var bad := []
	var used := {}
	for src in paths:
		var fname: String = str(src).get_file()
		var dir := INCOMING
		var n := 2
		while used.has(dir + "/" + fname):
			dir = "%s/%d" % [INCOMING, n]
			n += 1
		DirAccess.make_dir_recursive_absolute(dir)
		var dst := dir + "/" + fname
		if not FileAccess.file_exists(str(src)) or DirAccess.copy_absolute(str(src), dst) != OK:
			bad.append(fname)
			continue
		used[dst] = true
		out.append(dst)
	return {"paths": out, "unreadable": bad}


func _clear_dir(path: String) -> void:
	for sub in DirAccess.get_directories_at(path):
		_clear_dir(path + "/" + sub)
		DirAccess.remove_absolute(path + "/" + sub)
	for f in DirAccess.get_files_at(path):
		DirAccess.remove_absolute(path + "/" + f)


# ---------- 2. overview ----------
func _build_overview() -> void:
	var page: VBoxContainer = steps["overview"]
	over_title.theme_type_variation = "HeaderMedium"
	page.add_child(over_title)
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	over_rows.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	over_rows.add_theme_constant_override("separation", 8)
	scroll.add_child(over_rows)
	page.add_child(scroll)
	over_error.add_theme_color_override("font_color", Color("eac45a"))
	over_error.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	page.add_child(over_error)
	check_each.text = "Show me every league result before it is rated"
	check_each.tooltip_text = "On: each one opens so you can check the order and the names.\nOff: only the ones with a question open (a new name that looks like someone you already have)."
	check_each.button_pressed = _pref(true)
	check_each.toggled.connect(func(on): _pref(on, true))
	page.add_child(check_each)
	go_btn.theme_type_variation = "AccentButton"
	go_btn.pressed.connect(_run)
	page.add_child(Ui.row([go_btn, Ui.btn("Cancel", _cancel)], 8))


static func _pref(on: bool, write := false) -> bool:
	var cfg := ConfigFile.new()
	cfg.load(AppPaths.file("ui.cfg"))
	if write:
		cfg.set_value("import", "check_each", on)
		cfg.save(AppPaths.file("ui.cfg"))
		return on
	return bool(cfg.get_value("import", "check_each", on))


func _cancel() -> void:
	items.clear()
	telemetry.clear()
	shell.set_status("Import cancelled. Nothing was saved.")
	_go("home")


func _fill_overview() -> void:
	Ui.clear(over_rows)
	var fresh := items.filter(func(it): return it["state"] == "new")
	if fresh.size() > 1:   # many files: the whole lot in one click
		over_rows.add_child(Ui.row([Ui.muted("Set all to")] + KINDS.map(func(k):
			var b := Ui.btn(k[1], func():
				for it in fresh:
					it["kind"] = k[0]
				_suggest_names()
				_fill_overview())
			b.theme_type_variation = "SmallButton"
			return b), 6))
	for it in items:
		over_rows.add_child(_overview_card(it))
	_check_overview()


func _overview_card(it: Dictionary) -> Control:
	var fresh: bool = it["state"] == "new"
	var d: Dictionary = it["draft"]
	var p := PanelContainer.new()
	p.theme_type_variation = "Card"
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 6)
	p.add_child(v)
	var line := HBoxContainer.new()
	line.add_theme_constant_override("separation", 14)
	v.add_child(line)
	var what := VBoxContainer.new()
	what.add_theme_constant_override("separation", 0)
	what.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	line.add_child(what)
	var course := str(d.get("track", {}).get("TrackCourse", ""))
	var title := Ui.label(course if course != "" else str(it["name"]))
	title.add_theme_font_size_override("font_size", 16)
	what.add_child(title)
	var bits := PackedStringArray()
	if _time(it) > 0:
		bits.append(Time.get_datetime_string_from_unix_time(_time(it), true).left(16))
	if fresh or it["state"] == "known":
		bits.append(_contents(d))
	if course != "":
		bits.append(str(it["name"]))
	var sub := Ui.muted("  ·  ".join(bits))
	sub.clip_text = true
	sub.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	what.add_child(sub)
	if not fresh:
		var txt: String = STATE_TEXT[it["state"]]
		if it["state"] == "known" and str(d.get("duplicate_of", "")) != "" and str(d["duplicate_of"]) != str(it["name"]):
			txt = "Same event as %s" % Elo.event_title(str(d["duplicate_of"]))
		elif it["state"] == "practice":
			txt += ": only its track is noted"
		elif it["state"] == "unreadable":
			p.tooltip_text = "Dragged straight out of a .zip? Extract it first and drop the files inside. In a cloud folder (OneDrive...)? Download it to the computer first."
			txt += " (hover for help)"
		line.add_child(Ui.muted(txt))
		p.modulate = Color(1, 1, 1, 0.6)
		return p
	var pick := Ui.pick(KINDS, it["kind"], func(k):
		it["kind"] = k
		_suggest_names()
		_fill_overview.call_deferred())
	pick.tooltip_text = it["why"]
	pick.custom_minimum_size = Vector2(150, 0)
	pick.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	line.add_child(pick)
	if it["kind"] == "league":
		if Elo.is_league_name(str(d["file"])):
			v.add_child(Ui.muted(Elo.event_title(str(d["file"]))))
		else:
			v.add_child(_name_row(it))
	elif it["kind"] == "training":
		v.add_child(Ui.muted("Lap data only. %s" % it["why"]))
	if d.get("replaces_training", "") != "" and it["kind"] == "league":
		v.add_child(Ui.note("Was imported as training data before. It becomes a league result and the training copy goes."))
	return p


static func _contents(d: Dictionary) -> String:
	var sess := PackedStringArray()
	if d.get("orders", {}).has("quali"):
		sess.append("Qualifying")
	if d.get("orders", {}).has("race"):
		sess.append("Race")
	var n := {}
	for s in d.get("orders", {}):
		for cls in d["orders"][s]:
			if not n.has(cls):
				n[cls] = {}
			for x in d["orders"][s][cls]:
				n[cls][x] = true
	return "%s, %s" % [" + ".join(sess), _count_text(n)]


# Season, series and round of a league file named another way (its season and championship come
# from this name). Suggested from the events around it.
func _name_row(it: Dictionary) -> Control:
	var ln: Dictionary = it["ln"]
	var row := HFlowContainer.new()
	row.add_theme_constant_override("h_separation", 8)
	var names: Dictionary = LeagueSettings.get_value("series_names")
	var codes := names.keys()
	if not codes.has(ln["code"]):
		codes.append(ln["code"])
	codes.erase(LeagueSettings.ONEOFF)
	var series := codes.map(func(c): return [str(c), str(names.get(c, str(c).to_upper()))]) + [[LeagueSettings.ONEOFF, "One-off event (no championship)"]]
	row.add_child(Ui.muted("Season"))
	row.add_child(Ui.spin(1, 99, int(ln["season"]), func(x):
		ln["season"] = int(x)
		_check_overview()))
	row.add_child(Ui.pick(series, str(ln["code"]), func(c):
		ln["code"] = c
		ln["round"] = Elo.next_round(int(ln["season"]), c)   # the next free one of that series
		_same_meeting(it)
		_fill_overview.call_deferred()))
	row.add_child(Ui.muted("Round"))
	row.add_child(Ui.spin(1, 99, int(ln["round"]), func(x):
		ln["round"] = int(x)
		_check_overview()))
	if str(ln["code"]) == LeagueSettings.ONEOFF:
		var e := LineEdit.new()
		e.placeholder_text = "Event name, e.g. Le Mans 24h Special"
		e.custom_minimum_size = Vector2(280, 0)
		e.text = str(ln.get("event_name", ""))
		e.text_changed.connect(func(t): ln["event_name"] = t)
		row.add_child(e)
	return row


# Another series picked for a qualifying file: its race (same day and track) follows, and back.
func _same_meeting(it: Dictionary) -> void:
	var here := "%s|%s" % [Elo.event_date(it["draft"]), it["draft"].get("track", {}).get("TrackCourse", "")]
	for x in items:
		if x != it and x["state"] == "new" and x["kind"] == "league" and not (x["ln"] as Dictionary).is_empty() \
				and "%s|%s" % [Elo.event_date(x["draft"]), x["draft"].get("track", {}).get("TrackCourse", "")] == here \
				and x["draft"]["orders"].has("race") != it["draft"]["orders"].has("race"):
			for k in ["season", "code", "round"]:
				x["ln"][k] = it["ln"][k]


static func _file_name(it: Dictionary) -> String:
	if Elo.is_league_name(str(it["draft"]["file"])):
		return str(it["draft"]["file"])
	var ln: Dictionary = it["ln"]
	return Elo.league_name(int(ln["season"]), str(ln["code"]), int(ln["round"]), it["draft"]["orders"].has("race"))


# The button says what will happen; two results under one round stop it.
func _check_overview() -> void:
	var n := {"league": 0, "training": 0}
	var names := {}
	var clash := PackedStringArray()
	for it in items:
		if it["state"] != "new" or it["kind"] == "skip":
			continue
		n[it["kind"]] += 1
		if it["kind"] == "league":
			var f := _file_name(it)
			if names.has(f) or Elo.name_taken(f):
				clash.append(Elo.event_title(f))
			names[f] = true
	var parts := PackedStringArray()
	if n["league"] > 0:
		parts.append("%d league result%s" % [n["league"], "" if n["league"] == 1 else "s"])
	if n["training"] > 0:
		parts.append("%d training file%s" % [n["training"], "" if n["training"] == 1 else "s"])
	var useful := items.any(func(it): return it["state"] in ["known", "practice"])
	over_title.text = "%d file%s read" % [items.size(), "" if items.size() == 1 else "s"]
	over_error.visible = not clash.is_empty()
	over_error.text = "%s: another event already has this round. Change the round or the series." % ", ".join(clash)
	check_each.visible = n["league"] > 0
	go_btn.text = "Import " + " and ".join(parts) if not parts.is_empty() else ("Finish" if useful else "Nothing to import")
	go_btn.disabled = not clash.is_empty() or (parts.is_empty() and not useful)


# ---------- importing ----------
func _run() -> void:
	log = {"rated": [], "training": [], "known": [], "updated": 0, "practice": [], "empty": [], "unreadable": [], "left": [], "no_laps": [], "bans": [], "new": {}, "alike": {}, "late": false}
	var known := {}
	for n in Elo.known_names():
		known[str(n)] = true
	log["before"] = known
	queue = []
	for it in items:
		match it["state"]:
			"unreadable":
				log["unreadable"].append(it["name"])
			"empty":
				log["empty"].append(it["name"])
			"practice":
				Elo.note_practice_track(it["path"])   # its track becomes known (telemetry, calendar)
				log["practice"].append(it["name"])
			"known":
				# rated already: only its stats and lap data are completed if they are missing
				if Elo.event_lacks_stats(it["draft"]) and Elo.attach_stats(it["draft"]):
					log["updated"] += 1
				else:
					log["known"].append(it["name"])
			"new":
				if it["kind"] == "skip":
					log["left"].append(it["name"])
				elif it["kind"] == "league":
					queue.append(it)
	var training := items.filter(func(it): return it["state"] == "new" and it["kind"] == "training")
	for i in training.size():
		shell.progress(i, training.size(), "Training data: %d of %d..." % [i + 1, training.size()])
		var path: String = training[i]["path"]
		var verdict: String = await shell.in_background(func(): return Elo.import_training(path))
		log["training" if verdict == "added" else ("known" if verdict == "duplicate" else "no_laps")].append(training[i]["name"])
	log["league"] = queue.size()
	shell.progress_done()
	_next()


# The next league result: rated straight away, or shown first when it has a question or every one is wanted.
func _next() -> void:
	while not queue.is_empty():
		var it: Dictionary = queue.pop_front()
		var d: Dictionary = it["draft"]
		Elo.refresh_draft(d)   # names and copies may have changed with the results before it
		if d["duplicate"]:
			log["known"].append(it["name"])
			continue
		if not Elo.is_league_name(str(d["file"])):
			var err := Elo.rename_draft(d, _file_name(it))
			if err != "":
				log["left"].append("%s (%s)" % [it["name"], err])
				continue
			_save_event_name(it["ln"])
		draft = d
		if check_each.button_pressed or not (d["new_drivers"] as Dictionary).is_empty():
			_show_review()
			return
		shell.progress(int(log["league"]) - queue.size() - 1, int(log["league"]), "Rating %s..." % Elo.event_title(str(d["file"])))
		await get_tree().process_frame
		_rate()
	_finish()


func _rate() -> void:
	var latest := 0
	for h in Elo.history:
		latest = maxi(latest, int(h.get("time", 0)))
	var t := Elo.event_time(draft)
	if t > 0 and t < latest:
		log["late"] = true   # older than something rated already: ratings need recomputing in order
	for b in ban_notes(draft):
		log["bans"].append(b)
	for sess in draft["orders"]:
		for cls in draft["orders"][sess]:
			for n in draft["orders"][sess][cls]:
				var r := Elo.resolve(str(n))
				if not log["before"].has(r):
					log["new"][r] = true
	Elo.confirm_draft(draft)
	log["rated"].append(str(draft["file"]))
	draft = {}


# A one-off's name, kept by its league file name ("s7-x1": "Le Mans 24h Special").
func _save_event_name(ln: Dictionary) -> void:
	if str(ln.get("code", "")) != LeagueSettings.ONEOFF or str(ln.get("event_name", "")).strip_edges() == "":
		return
	var en: Dictionary = (LeagueSettings.get_value("event_names") as Dictionary).duplicate()
	en["s%d-%s%d" % [int(ln["season"]), LeagueSettings.ONEOFF, int(ln["round"])]] = str(ln["event_name"]).strip_edges()
	LeagueSettings.save_keys({"event_names": en})


# Licence points: drivers in this file with a ban waiting for their next race. A flag only:
# the file is rated as it is.
static func ban_notes(d: Dictionary) -> PackedStringArray:
	var out := PackedStringArray()
	if d.is_empty() or d.get("duplicate", false) or not Licence.on():
		return out
	var code := Elo.series_code(str(d.get("file", "")))
	var seen := {}
	for sess in d.get("orders", {}):
		for cls in d["orders"][sess]:
			for n in d["orders"][sess][cls]:
				var k := Elo.resolve(str(n))
				if seen.has(k):
					continue
				seen[k] = true
				for b in Licence.pending(k, code):
					out.append("⚑ %s has a %s (licence points, from %s) and is in this file." % [Elo.pretty(k), str(b["name"]).to_lower(), Elo.event_title(str(b["from"]))])
	return out


# ---------- 3. review ----------
func _build_review() -> void:
	var page: VBoxContainer = steps["review"]
	rev_title.theme_type_variation = "HeaderMedium"
	page.add_child(rev_title)
	rev_sub.theme_type_variation = "Muted"
	page.add_child(rev_sub)
	questions.add_theme_constant_override("separation", 8)
	page.add_child(questions)
	grid_check.text = "No qualifying in this file: rate the starting grid as qualifying"
	grid_check.tooltip_text = "For races whose qualifying file was lost. Leave it off when the qualifying is imported on its own."
	grid_check.toggled.connect(_use_grid)
	page.add_child(grid_check)
	tabs.size_flags_vertical = Control.SIZE_EXPAND_FILL
	page.add_child(tabs)
	confirm_btn.text = "Confirm and rate"
	confirm_btn.theme_type_variation = "AccentButton"
	confirm_btn.pressed.connect(func():
		_rate()
		_next())
	var skip := Ui.btn("Leave this one out", func():
		_forget_merges()
		log["left"].append(str(draft.get("original_file", draft["file"])))
		draft = {}
		_next())
	rest_btn.tooltip_text = "Rates this one and the rest. Stops again only for a name that looks like someone you already have."
	rest_btn.pressed.connect(func():
		check_each.set_pressed_no_signal(false)   # for this import only
		_rate()
		await _next()
		check_each.set_pressed_no_signal(_pref(true)))
	undo_btn.text = "Undo my changes"
	undo_btn.tooltip_text = "Back to the order in the file."
	undo_btn.pressed.connect(func():
		_forget_merges()
		draft["orders"] = _orders_before.duplicate(true)
		Elo.refresh_draft(draft)
		_fill_review())
	page.add_child(Ui.row([confirm_btn, rest_btn, undo_btn, skip], 8))


func _show_review() -> void:
	_merged.clear()
	shell.progress_done()
	_orders_before = draft["orders"].duplicate(true)
	var no_quali: bool = draft["orders"].has("race") and not draft["orders"].has("quali")
	var stats: Dictionary = draft.get("stats", {}).get("race", {})
	var has_grid: bool = stats.values().any(func(c): return c.values().any(func(x): return int(x.get("grid", 0)) > 0))
	# offered only when no qualifying of this event is here or on its way
	var q := str(draft["file"]).replace("-r.xml", ".xml")
	grid_check.visible = no_quali and has_grid and not Elo.name_taken(q) and not queue.any(func(it): return _file_name(it) == q)
	grid_check.set_pressed_no_signal(false)
	tabs.current_tab = 0 if tabs.get_tab_count() > 0 else -1
	shell.set_status("")
	_fill_review()
	_go("review")


# The answers of a result that is undone or left out do not stay behind.
func _forget_merges() -> void:
	for n in _merged:
		Elo.aliases.erase(n)
	_merged.clear()


func _use_grid(on: bool) -> void:
	if on:
		var g := {}
		var stats: Dictionary = draft["stats"]["race"]
		for cls in draft["orders"]["race"]:
			var names: Array = (draft["orders"]["race"][cls] as Array).filter(func(n): return int(stats.get(cls, {}).get(n, {}).get("grid", 0)) > 0)
			names.sort_custom(func(a, b): return int(stats[cls][a]["grid"]) < int(stats[cls][b]["grid"]))
			if not names.is_empty():
				g[cls] = names
		draft["orders"]["quali"] = g
	else:
		draft["orders"].erase("quali")
	_fill_review()


func _fill_review() -> void:
	var done := int(log["league"]) - queue.size()
	rev_title.text = "%s  ·  %s" % [Elo.event_title(str(draft["file"])), draft.get("track", {}).get("TrackCourse", "")]
	rev_sub.text = "%sSaved as %s. Check the finishing order and the names, then confirm." % ["Result %d of %d. " % [done, log["league"]] if int(log["league"]) > 1 else "", draft["file"]]
	rest_btn.text = "Confirm this and %d more" % queue.size()
	rest_btn.visible = not queue.is_empty()
	undo_btn.visible = draft["orders"] != _orders_before and not grid_check.button_pressed
	Ui.clear(questions)
	var asks: Dictionary = draft["new_drivers"]
	for n in asks:
		questions.add_child(_name_question(str(n), asks[n]))
	for t in ban_notes(draft):
		var l := Ui.label(t)
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		l.add_theme_color_override("font_color", Color("ef6a6a"))
		questions.add_child(l)
	if draft.get("replaces_training", "") != "":
		questions.add_child(Ui.note("This event was training data until now (%s). Confirming rates it and removes the training copy." % draft["replaces_training"]))
	for b in [confirm_btn, rest_btn]:
		b.disabled = not asks.is_empty()
		b.tooltip_text = "Answer the question%s above first." % ("" if asks.size() == 1 else "s") if not asks.is_empty() else ""
	var keep := tabs.current_tab
	Ui.clear(tabs)
	for sess in draft["orders"]:
		for cls in draft["orders"][sess]:
			var scroll := ScrollContainer.new()
			scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
			var list := VBoxContainer.new()
			list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			list.add_theme_constant_override("separation", 2)
			scroll.add_child(list)
			var order: Array = draft["orders"][sess][cls]
			for i in order.size():
				list.add_child(_row(order, i, draft.get("stats", {}).get(sess, {}).get(cls, {}), sess))
			tabs.add_child(scroll)
			tabs.set_tab_title(tabs.get_tab_count() - 1, "%s %s" % [LeagueSettings.label(str(cls)), {"quali": "qualifying"}.get(sess, sess)])
	tabs.current_tab = clampi(keep, 0, maxi(tabs.get_tab_count() - 1, 0))


# "Is 'J. Smith' someone you already have?"
func _name_question(n: String, like: Array) -> Control:
	var p := PanelContainer.new()
	p.theme_type_variation = "Card"
	var v := VBoxContainer.new()
	p.add_child(v)
	var ask := Ui.label("Is \"%s\" someone you already have?" % n)
	ask.add_theme_font_size_override("font_size", 16)
	v.add_child(ask)
	v.add_child(Ui.muted("The name is new and looks like %s. The same person keeps one rating and history." % (" or ".join(PackedStringArray(like)) if like.size() < 3 else "several drivers")))
	var row := HFlowContainer.new()
	for x in like:
		var races := RaceGraphics.races_of(str(x)).size()
		var b := Ui.btn("Yes, it is %s" % x, func():
			Elo.merge_driver(draft, n, str(x))
			_merged.append(n)
			_fill_review())
		b.tooltip_text = "%s: %d race%s so far. \"%s\" is remembered as another name for them." % [x, races, "" if races == 1 else "s", n]
		row.add_child(b)
	row.add_child(Ui.btn("No, a new driver", func():
		draft["new_drivers"].erase(n)
		log["alike"][n] = like
		_fill_review()))
	v.add_child(row)
	return p


# One place: name, laps and gap or time, and the ways to correct it.
func _row(order: Array, i: int, stats: Dictionary, sess: String) -> Control:
	var n := str(order[i])
	var x: Dictionary = stats.get(n, {})
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	var pos := Ui.muted("P%d" % (i + 1))
	pos.custom_minimum_size = Vector2(44, 0)
	pos.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	row.add_child(pos)
	var who := Ui.label(n)
	who.custom_minimum_size = Vector2(240, 0)
	who.clip_text = true
	who.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	row.add_child(who)
	var r := Elo.resolve(n)
	var note := "new driver" if not log["before"].has(r) and not log["new"].has(r) else ("rated as %s" % r if r != n else "")
	var bits := PackedStringArray()
	if sess == "race" and not x.is_empty():
		var win: Dictionary = stats.get(str(order[0]), {})
		var gap := RaceGraphics._gap(x, win, i + 1, str(x.get("status", "")))
		bits.append("%d laps" % int(x.get("laps", 0)))
		if gap != "":
			bits.append(gap)
	if float(x.get("best", 0.0)) > 0.0:
		bits.append(("best " if sess == "race" else "") + LapRecords.lap_text(float(x["best"])))
	if note != "":
		bits.append(note)
	var info := Ui.muted("  ·  ".join(bits))
	info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	info.clip_text = true
	row.add_child(info)
	var up := Ui.btn("↑", _move.bind(order, i, i - 1))
	var down := Ui.btn("↓", _move.bind(order, i, i + 1))
	var drop := Ui.btn("Remove", func():
		order.remove_at(i)
		_fill_review())
	up.disabled = i == 0
	down.disabled = i == order.size() - 1
	up.tooltip_text = "One place up"
	down.tooltip_text = "One place down"
	drop.tooltip_text = "Takes the driver out of this session (a guest, a test entry). Undo my changes brings them back."
	for b in [up, down, drop]:
		b.theme_type_variation = "SmallButton"
		b.focus_mode = Control.FOCUS_NONE
		row.add_child(b)
	return row


func _move(order: Array, from: int, to: int) -> void:
	if to < 0 or to >= order.size():
		return
	order.insert(to, order.pop_at(from))
	_fill_review()


# ---------- 4. summary ----------
func _finish() -> void:
	shell.progress_done()
	items.clear()
	if not log["rated"].is_empty() or not log["training"].is_empty() or int(log["updated"]) > 0:
		shell.data_changed()
		if not log["rated"].is_empty() and not bool(log["late"]):
			shell.overlays_view.auto_publish()
	_fill_summary()
	_go("summary")
	if not telemetry.is_empty():   # dropped with the results: their tracks are known now
		var csv := telemetry
		telemetry = []
		shell.motec.start(csv)


func _fill_summary() -> void:
	var page: VBoxContainer = steps["summary"]
	Ui.clear(page)
	var rated: Array = log["rated"]
	var head := PackedStringArray()
	if not rated.is_empty():
		head.append("%d league result%s rated" % [rated.size(), "" if rated.size() == 1 else "s"])
	if not log["training"].is_empty():
		head.append("%d training file%s added" % [log["training"].size(), "" if log["training"].size() == 1 else "s"])
	if int(log["updated"]) > 0:
		head.append("%d older event%s completed with lap data" % [log["updated"], "" if int(log["updated"]) == 1 else "s"])
	var title := ", ".join(head) if not head.is_empty() else "Nothing new to import"
	page.add_child(Ui.label(title, "HeaderMedium"))
	shell.set_status(title + ".")
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	page.add_child(scroll)
	var v := VBoxContainer.new()
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	v.add_theme_constant_override("separation", 10)
	scroll.add_child(v)
	if bool(log["late"]):   # the one thing left to do comes first
		var c := Ui.card(v, "RATINGS NEED RECOMPUTING")
		c.add_child(Ui.note("A result was older than events already rated. Ratings follow the order of the races, so rebuild them once to put it in its place."))
		var b := Ui.btn("Recompute all now", func():
			shell._recompute()
			log["late"] = false
			_fill_summary())
		b.theme_type_variation = "AccentButton"
		b.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
		c.add_child(b)
	if not rated.is_empty():
		var c := Ui.card(v, "RATED")
		for f in rated:
			c.add_child(Ui.label("%s  ·  %s" % [Elo.event_title(f), RaceGraphics.event(f).get("course", "")]))
		var race := ""
		for f in rated:
			if RaceGraphics.has_session(RaceGraphics.event(f), "race"):
				race = f
		var row := HFlowContainer.new()
		if race != "":
			row.add_child(Ui.btn("Race result graphic", _open_graphic.bind("result", race)))
			row.add_child(Ui.btn("Race recap graphic", _open_graphic.bind("recap", race)))
			row.add_child(Ui.btn("Add a penalty", func(): shell.show_view("penalties")))
		else:
			row.add_child(Ui.btn("Starting grid graphic", _open_graphic.bind("grid", rated[-1])))
			row.add_child(Ui.btn("Forecast the race", func(): shell.show_view("predict")))
		c.add_child(row)
	if not log["bans"].is_empty():
		var c := Ui.card(v, "LICENCE BANS")
		for t in log["bans"]:
			c.add_child(Ui.note(t))
	if not log["new"].is_empty():
		var c := Ui.card(v, "NEW DRIVERS")
		c.add_child(Ui.note(", ".join(PackedStringArray(log["new"].keys().map(func(n): return Elo.pretty(str(n)))))))
		if not log["alike"].is_empty():
			c.add_child(Ui.note("Kept apart from similar names: %s. Changed your mind? Join them under Data & backups > Merge drivers." % ", ".join(PackedStringArray(log["alike"].keys()))))
	var out := []   # [why, files]
	for x in [["Already imported", "known"], ["Left out", "left"], ["Practice or warm-up only (their tracks are now known)", "practice"], ["No qualifying or race result", "empty"],
			["Too few laps to use", "no_laps"], ["Could not be read", "unreadable"]]:
		if not log[x[1]].is_empty():
			out.append([x[0], log[x[1]]])
	if not out.is_empty():
		var c := Ui.card(v, "NOT IMPORTED")
		for x in out:
			var names: Array = x[1]
			c.add_child(Ui.note("%s (%d): %s" % [x[0], names.size(), ", ".join(PackedStringArray(names.slice(0, 12))) + (" and %d more" % (names.size() - 12) if names.size() > 12 else "")]))
		if not log["unreadable"].is_empty():
			c.add_child(Ui.note("Files dragged straight out of a .zip have to be extracted first; files in a cloud folder have to be on the computer."))
	var done := Ui.btn("Done", func(): _go("home"))
	done.theme_type_variation = "AccentButton"
	page.add_child(Ui.row([done], 8))


func _open_graphic(kind: String, file: String) -> void:
	shell.show_view("graphics")
	shell.graphics_view.open_race(kind, file)
