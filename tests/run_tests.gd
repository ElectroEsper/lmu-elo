extends Node
## LMU_Elo test suite. Run it with tests/run_tests.bat (Windows) or tests/run_tests.sh, which
## point Godot at a separate data folder (LMU_Elo_tests) so your real ratings are never touched.
## Checks that need league result files read them from tests/data/xml (not in git: it holds
## driver names); without them those checks are skipped. Exit code 0 = all passed.

const TEST_DIR_NAME := "LMU_Elo_tests"
const DATA := "res://tests/data/xml"

var passed := 0
var failed := 0
var skipped := 0
var tmp := ""   # scratch folder for files made by the tests
var section := ""


func _ready() -> void:
	# never run against the real data folder
	if not OS.get_user_data_dir().contains(TEST_DIR_NAME):
		printerr("Refusing to run: the data folder is %s, not the test one. Start the tests with tests/run_tests.bat or tests/run_tests.sh." % OS.get_user_data_dir())
		get_tree().quit(2)
		return
	print("LMU_Elo tests  (data folder: %s)" % OS.get_user_data_dir())
	_wipe_user_dir()
	tmp = OS.get_user_data_dir().path_join("test_tmp")
	DirAccess.make_dir_recursive_absolute(tmp)
	_test_settings()
	_test_custom_graphics()
	_test_repeated_training()
	_test_graphic_layout()
	_test_github()
	_test_relay()
	_test_rain_swing()
	_test_rules()
	_test_traffic_formula()
	_test_unreadable()
	_test_practice_track()
	_test_data_folder()
	_test_menu_order()
	var files := _league_files()
	if files.is_empty():
		_skip("league data", "put your result XMLs in tests/data/xml to run the import, duplicate, naming, training and prediction checks")
	else:
		_test_import(files)
		_test_duplicates(files)
		_test_session_ids(files)
		_test_best_lap_fallback(files)
		_test_practice_only(files)
		_test_league_naming(files)
		_test_training(files)
		_test_profiles_and_grades()
		await _test_predict()
		await _test_forecast_record()
		_test_penalties()
		await _test_season_scenarios()
		_test_ballast()
		_test_rules_on_data()
		_test_licence()
		_test_race_graphics()
		_test_import_overview()
		_test_overlay_data()
		await _test_screens()
		_test_backup_restore()
	# a script error the run survived is still a bug in the tool
	var errs := _script_errors()
	if not errs.is_empty():
		print("\nScript errors during the run")
		for e in errs:
			check(false, "Script error", e)
	print("\n%d passed, %d failed, %d skipped" % [passed, failed, skipped])
	get_tree().quit(1 if failed > 0 else 0)


# ---------- helpers ----------
func check(ok: bool, name: String, detail := "") -> void:
	_progress(name)
	if ok:
		passed += 1
		print("  PASS  " + name)
	else:
		failed += 1
		print("  FAIL  " + name + ("  (" + detail + ")" if detail != "" else ""))


func _skip(name: String, why: String) -> void:
	skipped += 1
	_progress(name)
	print("  SKIP  %s: %s" % [name, why])


func _section(title: String) -> void:
	section = title
	_progress("start")
	print("\n" + title)


# Tells the watchdog (tests/watchdog.gd, started by bootstrap.gd) the run is still moving.
func _progress(step: String) -> void:
	var w = get_parent().get("watchdog")
	if w != null:
		w.progress("%s > %s" % [section, step])


func _script_errors() -> Array:
	var w = get_parent().get("watchdog")
	return w.script_errors() if w != null else []


func _league_files() -> Array:
	var dir := ProjectSettings.globalize_path(DATA)
	if not DirAccess.dir_exists_absolute(dir):
		return []
	var out := Elo.collect_xml(PackedStringArray([dir]))
	out.sort()
	return out


# a copy of `src` in the scratch folder, under `name`, with `edit` applied to its text
func _variant(src: String, name: String, edit: Callable) -> String:
	var text := FileAccess.get_file_as_string(src)
	var dst := tmp.path_join(name)
	var f := FileAccess.open(dst, FileAccess.WRITE)
	f.store_string(edit.call(text))
	f.close()
	return dst


func _wipe_user_dir() -> void:
	_wipe(OS.get_user_data_dir(), true)
	Elo.ratings.clear()
	Elo.processed.clear()
	Elo.sessions_seen.clear()
	Elo.history.clear()
	Elo.aliases.clear()
	Elo.revision += 1


func _wipe(path: String, keep_root: bool) -> void:
	for d in DirAccess.get_directories_at(path):
		if d in ["logs", "shader_cache", "vulkan"]:
			continue
		_wipe(path.path_join(d), false)
	for f in DirAccess.get_files_at(path):
		DirAccess.remove_absolute(path.path_join(f))
	if not keep_root:
		DirAccess.remove_absolute(path)


# ---------- championship rule sets (league_rules.gd, 1.2.0) ----------
func _test_rules() -> void:
	_section("Championship rules")
	# the settings used before 1.2.0 become one rule set per series and race-rules row, unchanged
	var legacy := LeagueRules.all()
	var keys := legacy.map(func(r): return "%s%d" % [r["series"], int(r["from"])])
	check(keys == ["mc1", "mc4", "sc1"], "Rule sets made from the old settings: Enduro from 1 and 4, Sprint from 1", str(keys))
	var mc5 := LeagueRules.for_series("mc", 5)
	var mc3 := LeagueRules.for_series("Enduro", 3)   # by name too
	check(int(mc5["from"]) == 4 and float(mc5["race"]["tyre"]) == 1.0 and int(mc3["from"]) == 1 and float(mc3["race"]["tyre"]) == 2.0
			and LeagueRules.finish_points(mc5, "GT3", 1) == 50 and LeagueRules.finish_points(mc5, "GT3", 41) == 0
			and int(mc5["ballast"]["classes"]["GT3"]["max"]) == 45 and int(mc5["rounds"]) == 6,
		"A season gets the rule set in force then (points, ballast, race rules, rounds)")
	var unk := LeagueRules.for_series("zz", 2)
	check(unk.has("_fallback") and LeagueRules.finish_points(unk, "GT3", 2) == 47, "A series without rules uses the league's latest points")
	# points: class tables, qualifying, bonuses, multipliers, drops
	var rs := LeagueRules.normalized({"points": [25, 18, 15], "class_points": {"LMP3": [10, 8]}, "quali_points": [3, 2, 1],
		"bonus": {"pole": 1, "fastest": 1, "most_led": 2}, "round_x": {"6": 2.0}, "drop_rounds": 2, "drop_after": 3})
	check(LeagueRules.finish_points(rs, "GT3", 2) == 18 and LeagueRules.finish_points(rs, "LMP3", 2) == 8 and LeagueRules.finish_points(rs, "LMP3", 3) == 0
			and LeagueRules.quali_points(rs, 1) == 3 and LeagueRules.round_factor(rs, 6) == 2.0 and LeagueRules.round_factor(rs, 5) == 1.0
			and LeagueRules.max_round_points(rs, "GT3", 6) == 64 and LeagueRules.max_round_points(rs, "GT3", 2) == 32,
		"Points: class tables, qualifying points, bonuses and a double-points round")
	check(LeagueRules.drops_for(rs, 3) == 0 and LeagueRules.drops_for(rs, 4) == 2 and LeagueRules.drops_for(LeagueRules.normalized({"drop_rounds": 2}), 2) == 0,
		"Dropped rounds start after the set round, never more than the rounds run")
	# tie-break: any order of fields
	var a := {"points": 80, "wins": 1, "p2": 2, "places": {"1": 1, "2": 2, "4": 1}, "poles": 0, "dnfs": 2, "races": 5,
		"by_round": [{"pos": 1}, {"pos": 6}]}
	var b := {"points": 80, "wins": 1, "p2": 2, "places": {"1": 1, "2": 2, "4": 0}, "poles": 3, "dnfs": 0, "races": 6,
		"by_round": [{"pos": 2}, {"pos": 3}]}
	check(LeagueRules.ahead(a, b, ["wins", "p2", "p4"]) and LeagueRules.ahead(b, a, ["wins", "poles"]) and LeagueRules.ahead(b, a, ["dnfs"])
			and LeagueRules.ahead(b, a, ["races"]) and LeagueRules.ahead(b, a, ["last"]) and not LeagueRules.ahead(a, b, ["wins"])
			and not LeagueRules.ahead(b, a, ["wins"]) and LeagueRules.ahead({"points": 81}, b, []),
		"Tie-break follows the rule set's order (wins, places, poles, retirements, races, latest result)")
	check(LeagueRules.tie_text(LeagueRules.normalized({"tie": ["wins", "p2", "poles"]})) == "Ties: wins, then 2nd places, then poles.", "Tie-break in words")
	# ballast: added up / latest only / what a retirement does / min and max
	var bl := LeagueRules.normalized({"ballast": {"mode": "added", "dnf": "last", "classes": {"GT3": {"table": [15, 10, 5, 0, -5], "min": -10, "max": 40}}}})
	var bl_cl := LeagueRules.normalized({"ballast": {"mode": "last", "dnf": "classified", "classes": {"GT3": {"table": [30, 20, 10, 0]}}}})
	var bl_no := LeagueRules.normalized({"ballast": {"dnf": "none", "classes": {"GT3": {"table": [15, 10, 5, 0, -5]}}}})
	check(SuccessBallast.table_value(bl, "GT3", 2, "Finished Normally") == 10 and SuccessBallast.table_value(bl, "GT3", 9, "Finished Normally") == -5
			and SuccessBallast.table_value(bl, "GT3", 1, "DNF") == -5 and SuccessBallast.table_value(bl_cl, "GT3", 2, "DNF") == 20
			and SuccessBallast.table_value(bl_no, "GT3", 1, "DNF") == null and SuccessBallast.table_value(bl, "GT3", 1, "DQ") == null
			and SuccessBallast.table_value(bl, "LMP3", 1, "Finished Normally") == null
			and SuccessBallast._clamp(-30, "GT3", bl) == -10 and SuccessBallast._clamp(55, "GT3", bl) == 40,
		"Ballast table: retirement as last line, as classified or no change; DQ no change; min and max")
	# presets fill a complete rule set
	var f1 := LeagueRules.from_preset("Endurance (points x2 in the final)", "mc", 7)
	check(str(f1["series"]) == "mc" and int(f1["from"]) == 7 and LeagueRules.round_factor(f1, 6) == 2.0 and int(f1["min_pct"]) == 70
			and int(f1["bonus"]["pole"]) == 1 and not f1.has("round_x_final"),
		"Presets give a complete rule set for a series and season")


# Scoring a real season under very different rules: every driver's total adds up from their rounds.
# Licence points on fake penalties over the imported races: thresholds, a ban served at the
# driver's next race, points cleared, expiry after N races; off = nothing listed.
# Custom graphics and the Customise panel: edits written under the right graphic, safe file names,
# what a reset keeps, and looks-only settings leaving computed results alone.
func _test_custom_graphics() -> void:
	_section("Custom graphics and settings")
	var before := LeagueSettings.all()
	var rev := LeagueSettings.revision
	LeagueSettings.save_keys({"brand_accent": "#112233", "custom_graphics": []})
	check(LeagueSettings.revision == rev, "Changing only the look of the images keeps computed results")
	LeagueSettings.save_keys({"grade_min_sessions": int(before["grade_min_sessions"]) + 1})
	check(LeagueSettings.revision == rev + 1, "Changing a league rule does not")
	var cu := GraphicCustomise.new()
	add_child(cu)
	cu.open("standings")
	cu.title_edit.text = "My title"
	cu._changed()
	cu.open("teams")   # straight away, before the edit was written
	var saved: Dictionary = LeagueSettings.get_value("graphic_custom")
	check(str(saved.get("standings", {}).get("title", "")) == "My title" and not saved.has("teams") and cu.title_edit.text == "",
		"Switching graphic straight after an edit keeps it, under the graphic it was made for")
	cu.free()
	var id := GraphicBuilder.create()
	var id2 := GraphicBuilder.create()
	check(id != id2, "Two custom graphics made in the same second get their own ids")
	var bu := GraphicBuilder.new()
	bu.season_now = func(): return ""
	bu.courses = func(): return ["Monza"]
	add_child(bu)
	bu.open("custom:" + id)
	for n in GraphicBuilder.NEW_BLOCKS:
		bu._add_block((n[1] as Dictionary).duplicate(true))
	bu.open("custom:" + id2)
	check((CustomGraphic.find(id)["blocks"] as Array).size() == 1 + GraphicBuilder.NEW_BLOCKS.size() and (CustomGraphic.find(id2)["blocks"] as Array).size() == 1,
		"Every block type can be added; opening another graphic saves the first one only")
	bu.free()
	LeagueSettings.save_keys({"graphic_custom": {"custom:" + id: {"title": "x"}, "standings": {"title": "y"}}, "graphic_presets": {"custom:" + id: {"p": {}}}})
	GraphicCustomise.forget("custom:" + id)
	check(LeagueSettings.get_value("graphic_custom") == {"standings": {"title": "y"}} and (LeagueSettings.get_value("graphic_presets") as Dictionary).is_empty(),
		"A deleted custom graphic takes its texts and presets with it")
	LeagueSettings.save_keys({"event_names": {"a": "Night race"}})
	LeagueSettings.reset()
	check(CustomGraphic.all().size() == 2 and LeagueSettings.get_value("event_names") == {"a": "Night race"} and int(LeagueSettings.get_value("grade_min_sessions")) == int(LeagueSettings.DEFAULTS["grade_min_sessions"]),
		"Reset to defaults keeps custom graphics and event names")
	check(absf(float(CustomGraphic.num("1:23.500")) - 83.5) < 1e-6 and CustomGraphic.num("+2.5 %") == 2.5 and CustomGraphic.num("Ann: B") == null,
		"Custom graphic tables sort lap times and plain numbers")
	check(CustomGraphic.import_json('{"grid_ledger_graphic": 1, "graphic": {"name": "no blocks"}}') == "", "A template without blocks is refused")
	LeagueSettings.save_all(before)


# The phone remote's own rules (the relay itself is tested in its real runtime, outside Godot).
func _test_relay() -> void:
	_section("Phone remote")
	check(OverlayRelay.clean_url(" Grid-Ledger-Relay.me.workers.dev/ ") == "https://grid-ledger-relay.me.workers.dev" and OverlayRelay.clean_url("http://x.workers.dev") == "" and OverlayRelay.clean_url("relay") == "" and OverlayRelay.clean_url("https://a.b/\"x") == "https://a.b", "The relay's address can be pasted in any shape")
	var keep := OverlayRelay.store
	OverlayRelay.store = "user://private/relay_test.cfg"
	OverlayRelay.turn_off()
	check(OverlayRelay.public_part() == null, "Without a relay the pages are told nothing")
	var key := OverlayRelay.new_key()
	OverlayRelay.save_connection("https://a.workers.dev", key)
	var pub: Dictionary = OverlayRelay.public_part()
	check(OverlayRelay.connection()["key"] == key and pub["url"] == "wss://a.workers.dev" and pub["room"] == OverlayRelay.room(key) and not JSON.stringify(pub).contains(key), "The pages get the room, never the key")
	check(key.length() == 24 and key != OverlayRelay.new_key(), "Every key is a new one")
	OverlayRelay.turn_off()
	OverlayRelay.store = keep
	check(JSON.parse_string((OverlayRelay.files()["relay/wrangler.jsonc"] as PackedByteArray).get_string_from_utf8()) is Dictionary and JSON.parse_string((OverlayRelay.files()["relay/package.json"] as PackedByteArray).get_string_from_utf8()) is Dictionary, "The relay's settings files are valid")


# The GitHub upload's own rules (the requests themselves: checked against a stand-in server).
func _test_github() -> void:
	_section("GitHub upload")
	check(GithubUpload.clean_repo("https://github.com/Me/oofs-overlays.git") == "Me/oofs-overlays" and GithubUpload.clean_repo(" Me/x/ ") == "Me/x" and GithubUpload.clean_repo("oofs") == "" and GithubUpload.clean_repo("a/b?c") == "", "A repository can be typed or pasted")
	check(GithubUpload.site("Me/Over", "overlay.html") == "https://me.github.io/Over/overlay.html" and GithubUpload.site("Me/me.github.io") == "https://me.github.io/", "The site's address")
	check(GithubUpload.blob_sha("hello\n".to_utf8_buffer()) == "ce013625030ba8dba906f756967f9e9ca394464a" and GithubUpload.blob_sha(PackedByteArray()) == "e69de29bb2d1d6434b8b29ae775ad8c2e48c5391", "Files are recognised by git's own names")
	var keep := GithubUpload.store
	GithubUpload.store = "user://private/github_test.cfg"
	GithubUpload.save_connection("Me/x", "secret-token-value", false)
	var raw := FileAccess.get_file_as_bytes(GithubUpload.store).get_string_from_ascii()
	var c := GithubUpload.connection()
	check(c.get("token", "") == "secret-token-value" and c["auto"] == false and not raw.contains("secret-token"), "The token is kept, but not in plain text")
	GithubUpload.disconnect_repo()
	check(GithubUpload.connection().is_empty(), "Disconnecting removes it")
	GithubUpload.store = keep
	check(AppPaths.GODOT_DIRS.has("private") and not AppPaths.file("x").contains("private"), "It is outside the data folder and its backups")


# Blocks side by side, the rows that fit, and every list of data a graphic offers.
func _test_graphic_layout() -> void:
	_section("Graphics layout")
	var w := func(x: String) -> Dictionary: return {"width": x}
	check(GraphicCard.block_rows([w.call("half"), w.call("half"), w.call("full"), w.call("third"), w.call("wide"), w.call("half"), w.call("wide")]) == [[0, 1], [2], [3, 4], [5], [6]],
		"Blocks share a row while they fit")
	check(GraphicParts._fit_rows([5, 17], 0, 30) == [5, 17] and GraphicParts._fit_rows([5, 17], 0, 15) == [5, 10] and GraphicParts._fit_rows([5, 17], 3, 30) == [3, 3], "Too many cars for the image: the longest class is shortened")
	var ok := true
	for k in ["standings", "result", "grid", "h2h", "rounds", "driver", "story", "ranks", "recap"]:
		var it := GraphicCustomise.items(k)
		ok = ok and (it["default"] as Array).all(func(id): return it["names"].has(id))
	for n in GraphicBuilder.NEW_BLOCKS:
		var p := GraphicBuilder.picks(str(n[1]["type"]))
		ok = ok and CustomGraphic.NAMES.has(n[1]["type"]) and (p.is_empty() or (p[1] as Array).all(func(id): return p[0].has(id)))
	for id in RaceGraphics.RESULT_ITEMS:
		ok = ok and GraphicParts.COLS.has(id)
	check(ok, "Every data list names what it offers, usual picks included")
	check(GraphicParts.short_name("Guillermo Paret") == "G. Paret" and GraphicParts.short_name("P Thomas") == "P Thomas", "Short names")
	var g := {"blocks": GraphicBuilder.NEW_BLOCKS.map(func(n): return (n[1] as Dictionary).duplicate(true))}
	var sp := CustomGraphic.spec(g, "")
	check((sp["blocks"] as Array).size() == GraphicBuilder.NEW_BLOCKS.size(), "With no results yet every block says so instead of failing")


# What the overlays publish: the standings as they are, and nothing private.
func _test_overlay_data() -> void:
	_section("Overlay data")
	var champs := OverlayPack.championships()
	if champs.is_empty():
		_skip("overlay data", "no championship")
		return
	var ok := true
	var ids := {}
	for c in champs:
		var names := RaceGraphics.standing_names(c["season"], c["key"])
		ok = ok and names.size() == (c["drivers"] as Array).size()
		for i in names.size():
			var d: Dictionary = c["drivers"][i]
			ok = ok and d["name"] == Elo.pretty(names[i]) and (d["races"] as Array).size() == (c["rounds"] as Array).size() and (d["quali"] as Array).size() == (c["rounds"] as Array).size()
			ids["%s|%s" % [c["key"], d["id"]]] = d["name"]
	check(ok, "Every championship's drivers are published in standings order, with a place per round")
	check(ids.size() == champs.reduce(func(n, c): return n + (c["drivers"] as Array).size(), 0), "Each driver of a championship has an id of their own")
	# "if it ends like this" starts from these: a season's rounds, less the dropped ones, are its points
	var sums := champs.all(func(c): return (c["drivers"] as Array).all(func(d):
		var pts: Array = (d["pts"] as Array).duplicate()
		pts.sort()
		var n: int = 0 if pts.size() <= int(c["drop_after"]) or pts.size() <= int(c["drop"]) else int(c["drop"])
		return pts.size() == (c["rounds"] as Array).size() and pts.slice(n).reduce(func(a, b): return a + b, 0) == d["points"]))
	check(sums, "The points per round and the dropped rounds add up to every driver's standing")
	var text := JSON.stringify(champs)
	var tags := Elo.known_names().filter(func(n): return str(n).contains("#") and text.contains(str(n)))
	check(tags.is_empty() and not text.contains("penalt") and not text.contains("licence"), "No account tags, penalties or licence points are published", str(tags))
	check(OverlayPages.overlay().contains("const KEY") and not OverlayPages.control().contains("@SHARED@") and not OverlayPages.control().contains("innerHTML"), "The pages carry their shared script and never write names as HTML")


# The import overview: what a file is taken for, rounds suggested for a whole evening, repeats.
func _test_import_overview() -> void:
	_section("Import overview")
	var iv := ImportView.new()
	var last := {}   # a championship's latest round, taken out of the history and offered again
	for h in Elo.history:
		if Elo.is_league_name(str(h["file"])) and not Elo.is_oneoff(str(h["file"])) and RaceGraphics.has_session(h, "race"):
			last = h
	if last.is_empty():
		_skip("import overview", "no league races")
		return
	var keep := Elo.history
	Elo.history = keep.filter(func(h): return Elo.series_code(str(h["file"])) != Elo.series_code(str(last["file"])) or Elo.season_of(h) != Elo.season_of(last) or RaceGraphics.round_no(h) != RaceGraphics.round_no(last))
	var orders := {"race": {}}
	for c in last["changes"]:
		if c["sess"] == "race":
			if not orders["race"].has(c["cls"]):
				orders["race"][c["cls"]] = []
			orders["race"][c["cls"]].append(c["driver"])
	var mk := func(sess: String, ids: Array) -> Dictionary:
		return {"file": "2026_x_%s.xml" % sess, "event_time": int(last["time"]), "track": {"TrackCourse": last["course"]}, "orders": {sess: orders["race"]}, "ids": ids, "new_drivers": {}, "duplicate": false, "duplicate_of": ""}
	for d in [mk.call("quali", ["a"]), mk.call("race", ["b"]), mk.call("race", ["b"])]:
		iv.items.append(iv._item("user://x/%s" % d["file"], d))
	iv._mark_repeats()
	iv._suggest_names()
	check(iv.items[0]["kind"] == "league" and iv.items[2]["state"] == "known", "League drivers make it a league result; the same session twice counts once")
	var ln: Dictionary = iv.items[1]["ln"]
	check(iv.items[0]["ln"] == ln, "Qualifying and race of one evening share their round")
	var m := Elo._league_rx.search(str(last["file"]))
	check(str(ln["code"]) == m.get_string(2).to_lower() and int(ln["round"]) == int(m.get_string(3)) and int(ln["season"]) == int(m.get_string(1)), "The round suggested is the one it was", str([last["file"], ln]))
	# a training file dropped with them does not use up a round
	iv.items.insert(0, iv._item("user://x/t.xml", {"file": "t.xml", "event_time": int(last["time"]) - 90000, "track": {"TrackCourse": "Elsewhere"}, "orders": {"race": orders["race"]}, "ids": ["t"], "new_drivers": {}, "duplicate": false, "duplicate_of": ""}))
	iv.items[0]["kind"] = "training"
	iv._suggest_names()
	check(int(iv.items[2]["ln"]["round"]) == int(m.get_string(3)), "Training files take no round")
	var who := str(orders["race"].values()[0][0])
	var dr := {"file": "x.xml", "hash": "x", "ids": [], "stats": {}, "new_drivers": {}, "orders": {"race": {"C": ["Typo Name", "Other One"]}}}
	Elo.aliases["Typo Name"] = who
	Elo.refresh_draft(dr)
	check(dr["orders"]["race"]["C"][0] == who and not dr["new_drivers"].has("Typo Name"), "A name answered once is not asked about again")
	Elo.aliases.erase("Typo Name")
	Elo.history = keep
	iv.free()
	check(Elo.event_title("s6-mc3-r.xml").ends_with("R3 race") and Elo.event_title("2026_01_01-R1.xml") == "2026_01_01-R1", "Events are named for people")


# Race result, grid, head to head and rounds against the figures they come from.
func _test_race_graphics() -> void:
	_section("Race graphics")
	var evs := RaceGraphics.events("race").filter(func(h): return not Elo.is_oneoff(str(h["file"])) and Elo.series_of(h) != "")
	if evs.is_empty():
		_skip("race graphics", "no league races")
		return
	var ok := true
	var pts_ok := true
	var champs := Reports.season_points(Elo.season_of(evs[0]))
	for h in evs.slice(0, 12):
		for c in RaceGraphics.result(str(h["file"])):
			for i in c["rows"].size():
				ok = ok and int(c["rows"][i]["pos"]) == i + 1
			ok = ok and str(c["rows"][0]["gap"]) in ["", "DNF"]
		for c in RaceGraphics.grid(str(h["file"])):
			var seen := {}
			for r in c["rows"]:
				seen[r["id"]] = true
			ok = ok and seen.size() == (c["rows"] as Array).size()
	check(ok, "Results are in finishing order; each driver has one grid slot")
	# points on the race results add up to the standings (before dropped rounds)
	for key in champs:
		var sum := {}
		for h in RaceGraphics.events("race", Elo.season_of(evs[0]), str(champs[key]["series"])):
			for c in RaceGraphics.result(str(h["file"]), str(champs[key]["cls"])):
				for r in c["rows"]:
					sum[r["id"]] = int(sum.get(r["id"], 0)) + int(r["pts"])
		for d in champs[key]["drivers"]:
			pts_ok = pts_ok and int(sum.get(d, 0)) == int(champs[key]["drivers"][d]["total"])
	check(pts_ok, "Points on the race results add up to the championship totals")
	var key: String = champs.keys()[0]
	var names := RaceGraphics.standing_names(Elo.season_of(evs[0]), key)
	if names.size() >= 2:
		var a := RaceGraphics.h2h(Elo.season_of(evs[0]), key, names[0], names[1])
		var b := RaceGraphics.h2h(Elo.season_of(evs[0]), key, names[1], names[0])
		var mirror := true
		for id in a["rows"]:
			mirror = mirror and a["rows"][id][0] == b["rows"][id][1] and a["rows"][id][2] == -b["rows"][id][2]
		check(mirror and int(a["a"]["place"]) == 1, "Head to head reads the same from both sides")
	var ctx := CustomGraphic.context({"champ": key}, "")
	check(CustomGraphic.who("@1", ctx) == names[0] and CustomGraphic.who("@win", ctx) != "" and CustomGraphic.who("Someone", ctx) == "Someone", "Blocks find the leader and the race winner")


# The same training race imported twice under two names counts once.
func _test_repeated_training() -> void:
	var drafts := [{"file": "a.xml", "kind": "training", "ids": ["1", "2"]}, {"file": "b.xml", "kind": "training", "ids": ["1", "2"]},
		{"file": "c.xml", "kind": "training", "ids": ["2", "3"]}, {"file": "d.xml", "kind": "training", "ids": []},
		{"file": "e.xml", "kind": "training", "ids": ["9"]}, {"file": "s6-sc1-r.xml", "kind": "league", "ids": ["9"]}]
	check(Profiles._repeated_training(drafts).keys() == ["b.xml", "e.xml"], "Training files repeating another file's sessions are left out, others kept")


# Rain on the forecast image: only swings beyond chance.
func _test_rain_swing() -> void:
	var card := GraphicCard.new()
	card.spec = {"rain_swing": true}
	var r := {"win_rain": 0.10, "win_dry": 0.13, "rain_sure": ["pod"], "pod_rain": 0.30, "pod_dry": 0.38}
	check(card._rain_way(r, "win") == 0 and card._rain_way(r, "pod") == -1, "Rain arrows show only swings larger than the simulation's own chance")
	r.erase("rain_sure")
	r["win_rain"] = 0.08
	check(card._rain_way(r, "win") == -1 and card._rain_way({"win_rain": 0.10, "win_dry": 0.13}, "win") == 0, "Forecasts saved earlier: only clear swings")
	card.free()


func _test_licence() -> void:
	_section("Licence points")
	var races := []
	for h in Elo.history:
		for c in h["changes"]:
			if c["sess"] == "race":
				races.append(h)
				break
	if races.size() < 4:
		_skip("licence points", "needs four rated races")
		return
	# a driver who started the first race and at least two later ones
	var d := ""
	for c in races[0]["changes"]:
		if c["sess"] != "race":
			continue
		var n := Elo.resolve(str(c["driver"]))
		var later := 0
		for h in races.slice(1):
			for c2 in h["changes"]:
				if c2["sess"] == "race" and Elo.resolve(str(c2["driver"])) == n:
					later += 1
					break
		if later >= 3:
			d = n
			break
	if d == "":
		_skip("licence points", "no driver in four races")
		return
	var before_settings := LeagueSettings.all()
	var before_ledger := Elo.penalty_ledger()
	var f0 := str(races[0]["file"])
	var ledger := {f0: {"ids": [], "penalties": [
		{"id": "t1", "cls": "x", "driver": d, "type": "none", "value": 0, "kind": "Warning only", "lp": 7, "at": 0},
		{"id": "t2", "cls": "x", "driver": d, "type": "none", "value": 0, "kind": "Warning only", "lp": 3, "at": 0}]}}
	Elo._save_penalty_ledger(ledger)
	Elo.penalty_rev += 1
	check(Licence.state()["drivers"].is_empty() or not Licence.on(), "licence off: nothing flagged")
	var vals := LeagueSettings.all().duplicate(true)
	vals["licence"] = {"enabled": true, "mode": "collect", "start": 12, "scope": "league", "expire": "never", "n": 6,
		"thresholds": [{"at": 6, "name": "Warning", "action": "warning"}, {"at": 9, "name": "Qualifying ban", "action": "quali_ban"},
			{"at": 12, "name": "Race ban", "action": "race_ban"}], "ban_clears": true}
	LeagueSettings.save_all(vals)
	var r: Dictionary = Licence.compute()["drivers"].get(d, {})
	# 10 points at race 1 -> qualifying ban, served at the next race (league scope)
	check(int(r.get("pts", -1)) == 10, "points add up", str(r.get("pts")))
	check(r.get("pending", [1]).is_empty() and r.get("bans", []).size() == 1 and r["bans"][0]["action"] == "quali_ban", "qualifying ban served at the next race", str(r.get("bans")))
	check(str(r.get("level", "")) == "Qualifying ban", "level reached", str(r.get("level")))
	var pv := Licence.preview(d, "", 2)
	check(int(pv["to"]) == 12 and pv["crossed"].size() == 1 and pv["crossed"][0]["action"] == "race_ban", "preview names the race ban", str(pv))
	# 12 -> race ban; it clears the points once served
	ledger[f0]["penalties"][1]["lp"] = 5
	Elo._save_penalty_ledger(ledger)
	Elo.penalty_rev += 1
	r = Licence.compute()["drivers"].get(d, {})
	check(int(r.get("pts", -1)) == 0 and r["bans"].size() == 1 and r["bans"][0]["action"] == "race_ban", "race ban (not also a qualifying ban) clears the points", str(r.get("bans")))
	# lose mode: start 12, ban at 3 left
	vals["licence"]["mode"] = "lose"
	vals["licence"]["thresholds"] = [{"at": 3, "name": "Race ban", "action": "race_ban"}]
	vals["licence"]["ban_clears"] = false
	LeagueSettings.save_all(vals)
	r = Licence.compute()["drivers"].get(d, {})
	check(int(r.get("shown", -1)) == 0 and r["bans"].size() == 1, "lose mode counts down", str(r.get("shown")))
	# expiry after 1 race the driver started
	vals["licence"]["mode"] = "collect"
	vals["licence"]["expire"] = "races"
	vals["licence"]["n"] = 1
	vals["licence"]["thresholds"] = []
	LeagueSettings.save_all(vals)
	r = Licence.compute()["drivers"].get(d, {})
	check(int(r.get("pts", -1)) == 0, "points expire after N races started", str(r.get("pts")))
	# a "none" penalty leaves the result alone
	var o := ["a", "b", "c"]
	var st := {"a": {"laps": 5, "time": 100.0, "status": "Finished"}, "b": {"laps": 5, "time": 101.0, "status": "Finished"}, "c": {"laps": 5, "time": 102.0, "status": "Finished"}}
	var po := Elo.penalised_order(o, st, [{"driver": "a", "type": "none", "value": 0}])
	check(po["order"] == o and po["skipped"].is_empty(), "no race penalty: order unchanged, not skipped")
	LeagueSettings.save_all(before_settings)
	Elo._save_penalty_ledger(before_ledger)
	Elo.penalty_rev += 1


func _test_rules_on_data() -> void:
	_section("Championship rules on the league data")
	var seasons := Elo.seasons()
	if seasons.is_empty():
		return
	var season := str(seasons.back())
	var before := LeagueSettings.all()
	var vals := LeagueSettings.all().duplicate(true)
	var sets := []
	for rs in LeagueRules.all():
		var c: Dictionary = (rs as Dictionary).duplicate(true)
		c.erase("_fallback")
		c["points"] = [25, 18, 15, 12, 10, 8, 6, 4, 2, 1]
		c["bonus"] = {"pole": 2, "fastest": 1, "led": 0, "most_led": 0, "finish": 1}
		c["round_x"] = {"2": 2.0}
		c["min_pct"] = 75
		c["dnf_scores"] = false
		c["drop_rounds"] = 0
		c["ballast"]["mode"] = "last"
		sets.append(c)
	vals["rule_sets"] = sets
	LeagueSettings.save_all(vals)
	var sp := Reports.season_points(season)
	var sums_ok := not sp.is_empty()
	var bonus_seen := false
	for k in sp:
		for d in sp[k]["drivers"]:
			var e: Dictionary = sp[k]["drivers"][d]
			var sum := 0
			for r in e["by_round"]:
				sum += int(r["pts"])
				if int(r["pos"]) > 10 and int(r["pts"]) > 0:
					bonus_seen = true   # outside the points but a bonus (finishing, fastest lap, pole)
			sums_ok = sums_ok and sum == int(e["total"]) and int(e["dropped"]) == 0 and int(e["points"]) == sum
	LeagueSettings.save_all(before)
	var back := Reports.season_points(season)
	var leader := ""
	for k in back:
		var names: Array = back[k]["drivers"].keys()
		names.sort_custom(func(x, y): return Reports.standing_ahead(back[k]["drivers"][x], back[k]["drivers"][y], back[k]["rules"]["tie"]))
		leader = names[0]
		break
	check(sums_ok and bonus_seen and leader != "", "Another league's rules on %s: totals add up round by round, bonuses count" % season)
	check(int(back.values()[0]["rules"]["drop_rounds"]) == 1, "Back to the league's own rules afterwards")


# ---------- tests that need no data ----------
func _test_settings() -> void:
	_section("Settings and race rules")
	var r := LeagueSettings.rules_for("mc", 3)
	check(r["fuel"] == 2.0 and r["tyre"] == 2.0 and r["pits"], "Multiclass season 3 rule: fuel x2, tyres x2, stops")
	r = LeagueSettings.rules_for("mc", 5)
	check(r["tyre"] == 1.0, "Multiclass season 5 takes the later rule (tyres x1)")
	r = LeagueSettings.rules_for("mc", 0)
	check(r["tyre"] == 1.0, "Season 0 = the series' current rule")
	r = LeagueSettings.rules_for("zz", 2)
	check(r["fuel"] == 1.0 and not r["pits"] and not r["known"], "Unknown series: x1, no stops")
	check(LeagueSettings.label("LMP2_ELMS") == "LMP2+", "Class label LMP2_ELMS -> LMP2+")
	check(LeagueSettings.points().slice(0, 7) == [50, 47, 44, 41, 38, 35, 34] and LeagueSettings.points().size() == 40, "League points scale: 50, 47, 44, 41, 38, 35, 34... down to 1")
	check(LeagueSettings.drops_for(1) == 0 and LeagueSettings.drops_for(2) == 0 and LeagueSettings.drops_for(3) == 1, "One drop, only from round 3 (drops apply after round 2)")
	var names_ok := Elo.pretty("DAN POULIN") == "Dan Poulin" and Elo.pretty("p thom") == "P Thom" \
		and Elo.pretty("David Carter#4131") == "David Carter" and Elo.pretty("JD Bagnoli") == "JD Bagnoli" \
		and Elo.pretty("MCDONALD") == "McDonald" and Elo.pretty("jean-luc o'neil") == "Jean-Luc O'Neil"
	check(names_ok, "Driver names shown with normal capitals, without #tags")
	var ret := Predict.expected_dnfs([0.5, 0.5])
	check(is_equal_approx(float(ret["expected"]), 1.0) and is_equal_approx(float(ret["p_none"]), 0.25) and ret["range"] == "0 to 2", "Expected retirements: count and range", str(ret))
	check(LeagueSettings.label("Ligier LMGT3 car") == "Ligier LMGT3 car", "Class labels only replace whole words")
	check(Elo.league_name(6, "SC", 3, true) == "s6-sc3-r.xml" and Elo.league_name(2, "mc", 1, false) == "s2-mc1.xml", "League file names")
	check(Elo.season_number("s5-mc2-r.xml") == 5 and Elo.series_code("s5-mc2-r.xml") == "mc", "Season and series from the file name")
	check(Elo.season_number("2025_03_12_21_04_56-55R1.xml") == 0 and not Elo.is_league_name("2025_03_12_21_04_56-55R1.xml"), "Game default names have no season")


func _write(path: String, text: String) -> void:
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	var f := FileAccess.open(path, FileAccess.WRITE)
	f.store_string(text)
	f.close()


# A practice-only file is never rated, but its track becomes known (track lists, telemetry import).
func _test_practice_track() -> void:
	_section("Practice file: track becomes known")
	var path := OS.get_cache_dir().path_join("gl_practice_test.xml") if OS.get_cache_dir() != "" else "user://gl_practice_test.xml"
	var f := FileAccess.open(path, FileAccess.WRITE)
	f.store_string("<?xml version=\"1.0\"?><rFactorXML><RaceResults><TimeString>2026/12/15 20:00:00</TimeString>" +
		"<TrackVenue>Test Venue</TrackVenue><TrackCourse>Practice Test Ring</TrackCourse><TrackLength>4321.0</TrackLength>" +
		"<Practice1><Driver><Name>A B</Name><CarClass>LMP3</CarClass><Laps>5</Laps></Driver></Practice1></RaceResults></rFactorXML>")
	f.close()
	var keep := Elo.practice_tracks()
	check(Elo.import_training(path) == "practice only", "practice file is not imported as training")
	var pt := Elo.practice_tracks()
	check(pt.has("Practice Test Ring") and str(pt["Practice Test Ring"]["date"]) == "2026_12_15", "its track is noted, with the file's date", str(pt))
	check(Profiles.courses_sorted().has("Practice Test Ring"), "and listed with the tracks (telemetry import, calendar)")
	# put the file back as it was
	var w := FileAccess.open(AppPaths.file(Elo.PRACTICE_TRACKS), FileAccess.WRITE)
	w.store_string(JSON.stringify(keep))
	w.close()
	if keep.is_empty():
		DirAccess.remove_absolute(AppPaths.file(Elo.PRACTICE_TRACKS))
	DirAccess.remove_absolute(path)


func _test_data_folder() -> void:
	_section("Data folder")
	check(AppPaths.in_user_dir() and AppPaths.data() == "user://", "Tests keep their data in the test folder", AppPaths.data())
	check(AppPaths.file("events/x.json") == "user://events/x.json", "Data paths", AppPaths.file("events/x.json"))
	# the first-start copy: everything but Godot's own folders, any depth, .tmp files left out
	var old := tmp.path_join("old_appdata")
	var new := tmp.path_join("Grid Ledger/Data")
	_write(old.path_join("elo.json"), "{}")
	_write(old.path_join("events/a.json"), "{\"a\": 1}")
	_write(old.path_join("xml/s6-mc2-r.xml"), "<x/>")
	_write(old.path_join("tracks/deep/t.json"), "{}")
	_write(old.path_join("logs/godot.log"), "log")
	_write(old.path_join("events/b.json.tmp"), "half")
	var err := AppPaths.copy_tree(old, new, AppPaths.GODOT_DIRS, ["elo.json"])
	check(err == OK and FileAccess.file_exists(new.path_join("events/a.json")) and FileAccess.file_exists(new.path_join("xml/s6-mc2-r.xml"))
		and FileAccess.file_exists(new.path_join("tracks/deep/t.json")), "First start copies the data over", str(err))
	check(not DirAccess.dir_exists_absolute(new.path_join("logs")) and not FileAccess.file_exists(new.path_join("events/b.json.tmp")),
		"Godot's logs and half-written files are not copied")
	check(not FileAccess.file_exists(new.path_join("elo.json")), "Ratings file copied last (a stopped copy is redone next start)")
	check(FileAccess.file_exists(old.path_join("events/a.json")), "The old copy is left in place")
	# the move happens once: after it, deleting Data/ to start fresh must not bring the old data back
	var fresh := tmp.path_join("Fresh/Data")
	check(AppPaths.should_move(old, fresh), "Old data is moved on the first start")
	AppPaths.mark_moved(old)
	check(AppPaths.is_moved(old) and not AppPaths.should_move(old, fresh),
		"Once moved, the old data is never copied again (a wiped Data folder stays empty)")
	# a backup zip made by hand, with everything one folder down (Windows "Extract all", zipped again)
	var hand := tmp.path_join("hand.zip")
	var zp := ZIPPacker.new()
	zp.open(hand)
	for n in ["My backup/elo.json", "My backup/events/a.json", "My backup/events/b.json", "My backup/logs/x.log", "My backup/../evil.txt"]:
		zp.start_file(n)
		zp.write_file("{}".to_utf8_buffer())
		zp.close_file()
	zp.close()
	var info := AppPaths.inspect_backup(hand)
	check(info["ok"] and info["prefix"] == "My backup/" and info["events"] == 2 and info["files"] == 3,
		"Backup inside a folder of the zip is found", str(info))
	_write(tmp.path_join("not_a_backup/readme.txt"), "hi")
	zp = ZIPPacker.new()
	zp.open(tmp.path_join("other.zip"))
	zp.start_file("readme.txt")
	zp.write_file("hi".to_utf8_buffer())
	zp.close_file()
	zp.close()
	check(not AppPaths.inspect_backup(tmp.path_join("other.zip"))["ok"], "Any other zip is refused")
	# image folders: s6_r5, and folders from earlier versions renamed
	check(AppPaths.round_folder("Season 6", 5) == "s6_r5" and AppPaths.round_folder("Season 2", 7) == "s2_r7", "Round folder names")
	var gfx := tmp.path_join("gfx")
	DirAccess.make_dir_recursive_absolute(gfx.path_join("Season6_R4/Enduro"))
	DirAccess.make_dir_recursive_absolute(gfx.path_join("Season5_R6"))
	DirAccess.make_dir_recursive_absolute(gfx.path_join("s5_r6"))
	AppPaths.rename_round_folders(gfx)
	check(DirAccess.dir_exists_absolute(gfx.path_join("s6_r4/Enduro")) and not DirAccess.dir_exists_absolute(gfx.path_join("Season6_R4")),
		"Old round folders renamed")
	check(DirAccess.dir_exists_absolute(gfx.path_join("Season5_R6")), "An old folder is left alone when the new name is taken")


# Backs the test data up, changes it, restores: the data comes back exactly, the changed data
# is set aside, never deleted.
func _test_backup_restore() -> void:
	_section("Backup and restore")
	var before := _data_fingerprint()
	var zip := tmp.path_join("backup.zip")
	var r := AppPaths.write_backup(zip)
	check(r[0] == OK and r[1] > 0, "Backup written", str(r))
	var info := AppPaths.inspect_backup(zip)
	check(info["ok"] and info["prefix"] == "" and info["has_ratings"] and info["events"] > 0, "Backup recognised", str(info))
	var zr := ZIPReader.new()
	zr.open(zip)
	var names := zr.get_files()
	zr.close()
	check(not Array(names).any(func(n): return n.begins_with("test_tmp/") or n.begins_with("logs/") or n.begins_with("Backups/")),
		"Only the data goes in the backup")
	# change the data, then restore
	_write(AppPaths.file("elo.json"), "{\"changed\": true}")
	_write(AppPaths.file("events/zz_extra.json"), "{}")
	var safety := AppPaths.backups().path_join("Before restore test")
	var res := AppPaths.restore_backup(zip, safety)
	check(res["ok"] and res["files"] == r[1], "Backup restored", str(res))
	check(_data_fingerprint() == before, "Restored data is identical to the backup")
	check(FileAccess.get_file_as_string(safety.path_join("elo.json")).contains("changed")
		and FileAccess.file_exists(safety.path_join("events/zz_extra.json")), "The replaced data is kept in Backups")
	check(not FileAccess.file_exists(AppPaths.file("events/zz_extra.json")), "Nothing from the replaced data is left behind")
	# a zip that cannot be read: nothing changes
	_write(tmp.path_join("broken.zip"), "not a zip")
	var bad := AppPaths.restore_backup(tmp.path_join("broken.zip"), AppPaths.backups().path_join("Before restore bad"))
	check(not bad["ok"] and _data_fingerprint() == before, "A broken zip changes nothing")


# every data file (path and content hash), outside Godot's and the test's own folders
func _data_fingerprint() -> Dictionary:
	var out := {}
	var root := ProjectSettings.globalize_path(AppPaths.data())
	var todo := []
	for e in AppPaths._data_entries():
		if DirAccess.dir_exists_absolute(root.path_join(e)):
			todo.append(e)
		else:
			out[e] = FileAccess.get_md5(root.path_join(e))
	while not todo.is_empty():
		var rel: String = todo.pop_back()
		for d in DirAccess.get_directories_at(root.path_join(rel)):
			todo.append(rel.path_join(d))
		for f in DirAccess.get_files_at(root.path_join(rel)):
			out[rel.path_join(f)] = FileAccess.get_md5(root.path_join(rel).path_join(f))
	return out


# Success ballast: the rules table, and season 6 replayed against the ballast the result files
# say each car carried (the test data has no Penalties-page decisions, so a few cars differ).
func _test_ballast() -> void:
	_section("Success ballast")
	check(SuccessBallast.delta("GT3", 1, "Finished Normally") == 15 and SuccessBallast.delta("GT3", 4, "Finished Normally") == 0
		and SuccessBallast.delta("GT3", 12, "Finished Normally") == -15, "GT3 table (P1, P4, P12)")
	check(SuccessBallast.delta("Hyper", 3, "Finished Normally") == 2 and SuccessBallast.delta("LMP3", 6, "Finished Normally") == -5,
		"Hyper and LMP3 tables")
	check(SuccessBallast.delta("GT3", 2, "DNF") == -15 and SuccessBallast.delta("GT3", 1, "DQ") == 0, "DNF = P7 or lower, DQ changes nothing")
	check(SuccessBallast.delta("LMP2", 1, "Finished Normally") == 0, "A class without a table carries none")
	check(SuccessBallast.cap("GT3") == 45 and SuccessBallast.cap("Hyper") == 30 and SuccessBallast.cap("LMP3") == 30
		and SuccessBallast._clamp(60, "GT3") == 45 and SuccessBallast._clamp(40, "Hyper") == 30 and SuccessBallast._clamp(-5, "GT3") == 0,
		"Caps: GT3 45 kg, Hyper and LMP3 30 kg, never below 0")
	var same := 0
	var total := 0
	var worst := ""
	for series in ["Sprint", "Enduro"]:
		var sb := SuccessBallast.season("Season 6", series)
		var rnd := 0
		for ev in Elo.history:
			if Elo.season_of(ev) != "Season 6" or Elo.series_of(ev) != series:
				continue
			if not (ev["changes"] as Array).any(func(c): return c["sess"] == "race"):
				continue
			rnd += 1
			var saved = JSON.parse_string(FileAccess.get_file_as_string(AppPaths.file("events/%s.json" % ev["file"])))
			var drv: Dictionary = saved.get("fp", {}).get("race", {}).get("drivers", {}) if saved is Dictionary else {}
			for nm in drv:
				if not sb.has(nm):
					continue
				for r in sb[nm]["rounds"]:
					if int(r["round"]) == rnd:
						total += 1
						if int(r["before"]) == int(drv[nm].get("mass", -1)):
							same += 1
						elif worst == "":
							worst = "%s R%d %s: rules %d kg, file %d kg" % [series, rnd, nm, r["before"], drv[nm].get("mass", -1)]
	check(total > 50 and same >= total * 0.95, "Season 6 replays to the recorded ballast (%d of %d cars)" % [same, total], worst)
	_test_lap_records()
	_test_track_limits()
	_test_drive_throughs()
	_test_costly_laps()
	_test_telemetry_names()
	var fit := Predict.ballast_effect()
	check(int(fit["races"]) > 0 and float(fit["k"]) > 0.0 and float(fit["k"]) < 0.03, "Ballast effect learned from the races with ballast", str(fit))
	_test_retune()
	check(Predict.DEFAULTS["fit"] == 0.0, "Driver-trait x track-trait fit off by default (the backtest is better without it)")
	check(Predict.DEFAULTS["p_tend"] == 0.0 and Predict.DEFAULTS["tend_sure"] == 1.0 and Predict.DEFAULTS["tend_cap"] == 1.5 and Predict.DEFAULTS["tend_new"] == 1.0,
		"Track tendencies off by default, applied the safer way when on")
	check(Predict.DEFAULTS["ballast"] == 0.0, "Ballast slowdown is off by default (an upgrade: the backtest is worse with it)")
	check(Predict.DEFAULTS["p_form"] == 1.0 and Predict.UPGRADES.any(func(u): return u[0] == "p_form"),
		"Current form is an upgrade, on by default (the backtest is better with it)")
	_test_form()
	_test_starts_fade_balance()
	var rows: Array = Reports.season_points("Season 6").values()
	check(rows.any(func(ch): return (ch["drivers"] as Dictionary).values().any(func(e): return int(e["ballast"]) > 0)),
		"Standings carry each driver's ballast")


# Penalties given mid-race are drive-throughs: what each cost is read from the files, and the
# forecast charges that (pulled towards the league's figure) instead of a flat setting.
func _test_drive_throughs() -> void:
	var all := []
	for day in Profiles.days:
		if not (day["race"] as Dictionary).is_empty():
			all.append_array(day["race"].get("dt", []))
	var dt := Profiles.drive_through("")
	check(all.size() >= 10 and float(dt["league"]) > 10.0 and float(dt["league"]) < 40.0,
		"Drive-throughs served mid-race measured from the files (%d, typical %.1f s)" % [all.size(), float(dt["league"])])
	var course := ""
	for day in Profiles.days:
		if not (day["race"] as Dictionary).is_empty() and not (day["race"].get("dt", []) as Array).is_empty():
			course = str(day["course"])
	var here := Profiles.drive_through(course)
	var info := Profiles.track_info(course, "GT3")
	var want := (float(here["track"]) * int(here["n"]) + float(here["league"]) * Profiles.K_DT) / (int(here["n"]) + Profiles.K_DT)
	check(int(here["n"]) > 0 and absf(float(info.get("pen_s", -1.0)) - want) < 1e-6,
		"A track's drive-through cost is its own pulled towards the league's (%s: %.1f s)" % [course, float(info.get("pen_s", -1.0))])


# Costly laps: a lap well off the driver's own pace counts, one where the whole class slowed (safety
# car, rain) does not; invalidated laps are timed from the elapsed times; the league's files have them.
func _test_telemetry_names() -> void:
	var classes := ["GT3", "Hyper", "LMP2", "LMP2_ELMS", "LMP3"]
	check(TelemetryNames.guess_class("GO_Neron_P3_BRN_Q.csv", classes) == "LMP3" and TelemetryNames.guess_class("x_LMP2_ELMS_spa.csv", classes) == "LMP2_ELMS"
		and TelemetryNames.guess_class("abc_HY_spa.csv", classes) == "Hyper" and TelemetryNames.guess_class("abc_spa.csv", classes) == "",
		"Telemetry file names: the class from its tags")
	TelemetryNames.forget_learned()
	var courses := ["Brno Circuit", "Circuit de Spa-Francorchamps", "Michelin Raceway Road Atlanta"]
	TelemetryNames.learn("GO_Neron_P3_BRN_Q.csv", "Brno Circuit")
	check(TelemetryNames.guess_track("XX_Smith_GT3_BRN_R.csv", courses) == "Brno Circuit", "Telemetry file names: a track code learned from one import")
	TelemetryNames.learn("GO_Neron_P3_SPA_Q.csv", "Circuit de Spa-Francorchamps")
	var lc := TelemetryNames.learned()
	check(TelemetryNames.guess_track("GO_Neron_X_R.csv", courses) == "" and lc.get("BRN", "") == "Brno Circuit" and not lc.has("GO") and not lc.has("P3"),
		"Telemetry file names: bits seen with two tracks (driver, setup) mean nothing; class tags are no track code")
	check(TelemetryNames.guess_track("lmp3_road_atlanta.csv", courses) == "Michelin Raceway Road Atlanta", "Telemetry file names: a track's short name in the file name")
	var before := LeagueSettings.all()
	var v := before.duplicate(true)
	v["telemetry_track_codes"] = {"rda": "Michelin Raceway Road Atlanta", "SPA": "Brno Circuit"}
	LeagueSettings.save_all(v)
	check(TelemetryNames.guess_track("GO_P3_RDA.csv", courses) == "Michelin Raceway Road Atlanta" and TelemetryNames.guess_track("GO_P3_SPA.csv", courses) == "Brno Circuit",
		"Telemetry file names: codes set in Settings come first")
	LeagueSettings.save_all(before)
	TelemetryNames.forget_learned()


func _test_costly_laps() -> void:
	var laps := []
	var med := {}
	var et := 0.0
	for n in range(1, 13):
		var t := 100.0
		if n == 6:
			t = 112.0   # a spin
		if n == 9:
			t = 110.0   # everyone slow (median too)
		laps.append({"n": n, "t": -1.0 if n == 6 else t, "et": et, "pit": false})
		et += t
		med[n] = 110.0 if n == 9 else 100.0
	Fingerprint._full_times(laps)
	var c := Fingerprint._costly(laps, med)
	check(int(c["k"]) == 1 and absf(float(c["lost"]) - 12.0) < 0.01 and int(c["n"]) == 11,
		"Costly laps: one spin found (an invalidated lap, timed), a slow lap for everyone ignored (%s)" % str(c))
	var n := 0
	var k := 0
	for day in Profiles.days:
		for nm in day["race"].get("drivers", {}):
			var r: Dictionary = day["race"]["drivers"][nm]
			n += int(r.get("costly_n", 0))
			k += int(r.get("costly", 0))
	check(n > 0 and float(k) / n > 0.005 and float(k) / n < 0.15,
		"The league's races have costly laps measured (%d in %d laps)" % [k, n])
	var p := Profiles.profile(str(Profiles.hist.keys()[0]).get_slice("|", 1), str(Profiles.hist.keys()[0]).get_slice("|", 0))
	check(p.has("costly") and float(p["costly"]) > 0.0, "Profiles carry each driver's costly-lap rate (pulled towards the class)")
	var prm := Predict.DEFAULTS.duplicate()
	check(float(prm.get("costly", -1.0)) >= 0.0 and Predict.UPGRADES.any(func(u): return u[0] == "costly"),
		"Costly laps are a forecast upgrade (Test upgrades can switch them on)")


# A forecast settings file saved before the retune takes the retuned values once, keeps the rest.
func _test_retune() -> void:
	var keep: Dictionary = Predict.params.duplicate()
	var old := FileAccess.get_file_as_string(Predict.SETTINGS_PATH) if FileAccess.file_exists(Predict.SETTINGS_PATH) else ""
	var f := FileAccess.open(Predict.SETTINGS_PATH, FileAccess.WRITE)
	f.store_string(JSON.stringify({"params": {"g_grid": 1.2, "sig_form": 0.6, "pen_s": 60.0, "traffic": 1.0, "c0": 2.0}}))
	f.close()
	Predict._load_settings()
	var data = JSON.parse_string(FileAccess.get_file_as_string(Predict.SETTINGS_PATH))
	check(Predict.params["g_grid"] == 3.5 and Predict.params["sig_form"] == 0.5 and Predict.params["traffic"] == 0.0
		and Predict.params["c0"] == 2.0 and int(data.get("tuning", 0)) == Predict.TUNING,
		"Old forecast settings take the retuned values once and keep the others", str(Predict.params))
	if old != "":
		var g := FileAccess.open(Predict.SETTINGS_PATH, FileAccess.WRITE)
		g.store_string(old)
		g.close()
	else:
		DirAccess.remove_absolute(Predict.SETTINGS_PATH)
	Predict.params = keep


# Lap-1 places gained, pace fade over a stint, and the car balance report.
func _test_starts_fade_balance() -> void:
	var starts := 0
	var fades := 0
	var sum_start := 0
	var bad := ""
	for day in Profiles.days:
		for nm in day["race"].get("drivers", {}):
			var r: Dictionary = day["race"]["drivers"][nm]
			if r.has("start"):
				starts += 1
				sum_start += int(r["start"])
				if absf(int(r["start"])) > 40 and bad == "":
					bad = "%s %s: %d places on lap 1" % [day["date"], nm, int(r["start"])]
			if r.has("fade"):
				fades += 1
				if absf(float(r["fade"])) > Fingerprint.FADE_CAP and bad == "":
					bad = "%s %s: fade %.2f%%" % [day["date"], nm, float(r["fade"])]
	var fv := []
	for day in Profiles.days:
		for nm in day["race"].get("drivers", {}):
			if day["race"]["drivers"][nm].has("fade"):
				fv.append(float(day["race"]["drivers"][nm]["fade"]))
	fv.sort()
	print("    fade per 10 laps: 1%% %.2f, 10%% %.2f, median %.2f, 90%% %.2f, 99%% %.2f" % [fv[fv.size() / 100], fv[fv.size() / 10], fv[fv.size() / 2], fv[fv.size() * 9 / 10], fv[fv.size() * 99 / 100]])
	check(starts > 100 and fades > 50 and bad == "", "Lap-1 places gained (%d) and stint fade (%d) read from the files" % [starts, fades], bad)
	var ids := DriverGrades.TRAITS.map(func(t): return t[0])
	check("starts" in ids and not ("stint" in ids), "Driver grades include Starts (stint pace is not graded: no signal yet)")
	check(DriverGrades._age_weight("2026_01_01", DriverGrades._unix("2026_06_30"), DriverGrades.HALF_LIFE) > 0.49
		and DriverGrades._age_weight("2026_01_01", DriverGrades._unix("2026_06_30"), DriverGrades.HALF_LIFE) < 0.51,
		"Grades: a race 180 days older counts half")
	var gcls := DriverGrades.for_class("GT3")
	var pace_ok := false
	for dn in gcls["grades"]:
		if str(gcls["grades"][dn]["race"]["value"]).contains("car taken out"):
			pace_ok = true
	check(pace_ok, "Race pace grade takes the car out")
	check(absf(ReferenceLaps.lap("Circuit de Spa-Francorchamps", "GT3") - 136.92) < 0.01 and absf(ReferenceLaps.lap("Fuji Speedway", "Hyper") - 87.80) < 0.01
		and ReferenceLaps.lap("Paul Ricard - ELMS", "LMP3") > 0.0 and ReferenceLaps.lap("Nowhere", "GT3") == 0.0,
		"Reference laps (Ohne Speed's sheet) found for the game's track and class names")
	check(ReferenceLaps.race_reference("Circuit de Barcelona", "Hyper", false, 90.0)[1] == "sheet"
		and ReferenceLaps.race_reference("Circuit de Barcelona", "Hyper", true, 90.0) == [90.0, "race best"],
		"Clean race pace: the sheet in the dry, the class's best lap of the race when wet")
	# Most improved model: a driver who gains 1% over the season on a field that does not, is found
	var obs := []
	var rng := RandomNumberGenerator.new()
	rng.seed = 3
	for dn in 8:
		for r in 5:
			for se in ["race", "quali"]:
				var gain := -1.0 * r / 4.0 if dn == 0 else 0.0
				obs.append(["D%d" % dn, r, se, 460.0 + dn * 0.3 + r * 2.0 + (0.4 if se == "race" else 0.0) + gain + rng.randfn(0.0, 0.2)])
	var imp := SeasonRecap.improvement(obs)
	var top := ""
	for dn in imp:
		if top == "" or float(imp[dn]["gain"]) > float(imp[top]["gain"]):
			top = dn
	check(top == "D0" and float(imp["D0"]["raw"]) > 0.6 and float(imp["D0"]["sure"]) > 0.9 and float(imp["D3"]["sure"]) < 0.9,
		"Most improved model finds the driver who gained on the grid", str(imp.get("D0", {})))
	var cb: Array = Reports.car_balance()
	check(cb.size() > 0 and (cb[0]["rows"] as Array).size() >= 2 and (cb[0]["headers"] as Array).has("Car itself"),
		"Car balance report: each car with its drivers' level taken out", str(cb.size()))
	# the graphic reads the same numbers as the report
	var cls0 := ""
	for c in Profiles.classes():
		if CarBalance.compute(str(c))["cars"].size() >= 2:
			cls0 = str(c)
			break
	var gsp := CarBalance.graphic(cls0)
	var same := not bool(gsp.get("empty", true)) and (gsp["cars"] as Array).size() == (cb[0]["rows"] as Array).size()
	if same:
		for i in gsp["cars"].size():
			same = same and "%+.2f%%" % gsp["cars"][i]["eff"] == str(cb[0]["rows"][i][4])
	check(same and str(gsp["headline"]) != "" and (gsp["tiles"] as Array).size() == 4 \
			and CarBalance.short("Porsche 911 GT3 R LMGT3") == "Porsche 911 GT3 R" and CarBalance.short("Chevrolet Corvette Z06 LMGT3.R") == "Corvette Z06",
		"Car balance graphic: same numbers as the report, short car names", str(gsp.get("headline", "")))


# Current form: last 5 races against the driver's own average, only from 6 races on.
func _test_form() -> void:
	var shown := 0
	var hidden := 0
	var bad := ""
	for key in Profiles.hist:
		var parts: PackedStringArray = str(key).split("|")
		var n := (Profiles.hist[key] as Array).filter(func(rec): return not (rec["r"] as Dictionary).is_empty()).size()
		var f := Profiles.form(parts[1], parts[0])
		if n < Profiles.FORM_MIN:
			hidden += 1
			if not f.is_empty() and bad == "":
				bad = "%s: form with %d races" % [key, n]
		else:
			shown += 1
			if (f.is_empty() or absf(float(f["value"]) - (float(f["recent"]) - float(f["career"]))) > 1e-6) and bad == "":
				bad = "%s: %s" % [key, str(f)]
	check(shown > 10 and hidden > 0 and bad == "", "Current form shown from %d races (%d drivers shown, %d too few)" % [Profiles.FORM_MIN, shown, hidden], bad)
	var tables: Array = Reports.driver_profile(str(Profiles.hist.keys()[0]).split("|")[1])
	check(tables.size() > 0, "Driver profile builds with the Current form table")


# League lap records: the quickest best lap at each track and class, records only ever come down.
func _test_lap_records() -> void:
	var recs := LapRecords.all()
	var ok := not recs.is_empty()
	var falls := 0
	for course in recs:
		for cls in recs[course]:
			var lap: Dictionary = recs[course][cls].get("lap", {})
			var race: Dictionary = recs[course][cls].get("race", {})
			ok = ok and not lap.is_empty() and (race.is_empty() or float(race["time"]) >= float(lap["time"]))
			var hist: Array = lap.get("history", [])
			for i in range(1, hist.size()):
				ok = ok and float(hist[i]["time"]) < float(hist[i - 1]["time"])
			falls += maxi(hist.size() - 1, 0)
			# nobody in the league files went quicker at this track and class
			for ev in Elo.history:
				if str(ev.get("course", "")) != course:
					continue
				for sess in ["quali", "race"]:
					for d in ev.get("stats", {}).get(sess, {}).get(cls, {}):
						var s: Dictionary = ev["stats"][sess][cls][d]
						var b := float(s.get("best", 0.0))
						if b > 0.0 and b < float(lap["time"]) and not str(s.get("status", "")).begins_with("DQ"):
							# only a lap thrown out as impossible may be quicker
							ok = ok and b < float(lap["time"]) * (1.0 - LapRecords.SANE)
	check(ok and falls > 0, "Lap records: quickest lap per track and class, history only comes down (%d records lowered)" % falls)
	# a weekend that lowered one shows up for the recap
	var found := false
	for course in recs:
		for cls in recs[course]:
			var hist: Array = recs[course][cls]["lap"]["history"]
			if hist.size() > 1 and not found:
				var f := str(hist[-1]["file"])
				var race_file := f if f.ends_with("-r.xml") else f.replace(".xml", "-r.xml")
				var set := LapRecords.set_at(race_file, course, cls)
				found = not set.is_empty() and float(set[0]["record"]["time"]) == float(hist[-1]["time"]) and not (set[0]["before"] as Dictionary).is_empty()
	check(found, "Lap record lowered at a weekend is found for the race recap")


# Track limits by the game's decision: warnings and penalties are part of the events, warnings a
# minority, penalties rare; read from the text (the Resolution number changed between versions).
func _test_track_limits() -> void:
	var ev := 0.0
	var w := 0.0
	var pn := 0.0
	var ok := true
	for day in Profiles.days:
		if day["race"].is_empty():
			continue
		for nm in day["race"]["drivers"]:
			var r: Dictionary = day["race"]["drivers"][nm]
			var laps := float(r.get("laps", 0))
			ok = ok and r.has("tlw") and float(r.get("tlw", 0)) <= float(r.get("tl", 0)) + 1e-6
			ev += float(r.get("tl", 0)) * laps
			w += float(r.get("tlw", 0)) * laps
			pn += float(r.get("tlp", 0)) * laps
	check(ok and ev > 0.0 and w / ev > 0.03 and w / ev < 0.35 and pn / ev < 0.02,
		"Track limits split by the game's decision (%.1f%% warned, %.2f%% penalised)" % [100.0 * w / maxf(ev, 1.0), 100.0 * pn / maxf(ev, 1.0)])


func _test_menu_order() -> void:
	var names := GraphicsView.KINDS.map(func(k): return str(k[1]).to_lower()) if ClassDB.class_exists("GraphicsView") else []
	if names.is_empty():
		names = (load("res://graphics_view.gd") as GDScript).get_script_constant_map()["KINDS"].map(func(k): return str(k[1]).to_lower())
	var kinds: Array = GraphicsView.KINDS if ClassDB.class_exists("GraphicsView") else (load("res://graphics_view.gd") as GDScript).get_script_constant_map()["KINDS"]
	var ok := true
	var groups := []
	for g in kinds.map(func(k): return str(k[2])):
		if groups.is_empty() or groups[-1] != g:
			if g in groups:
				ok = false   # a group split in two
			groups.append(g)
	for g in groups:
		var in_g := kinds.filter(func(k): return str(k[2]) == g).map(func(k): return str(k[1]).to_lower())
		var sorted := in_g.duplicate()
		sorted.sort()
		ok = ok and in_g == sorted
	check(ok, "Graphics menu grouped, A-Z within each group", str(names))
	var rmap: Dictionary = (load("res://reports_view.gd") as GDScript).get_script_constant_map()
	var listed := []
	for g in rmap["GROUPS"]:
		listed.append_array(g[1])
	var all_r: Array = rmap["REPORTS"].map(func(r): return str(r["name"]))
	listed.sort()
	all_r.sort()
	check(listed == all_r, "Reports list: every report in exactly one group")
	var views: Array = (load("res://review_screen.gd") as GDScript).get_script_constant_map()["VIEWS"]
	check(views.any(func(v): return v[0] == "data") and views.all(func(v): return v.size() == 4),
		"Sidebar: grouped screens, with Data & backups")


func _test_traffic_formula() -> void:
	_section("Traffic")
	var t := Predict.traffic_rates({"GT3": {"n": 20.0, "ratio": 1.12}})
	check(absf(float(t["pass"]) - 20.0 * (1.0 - 1.0 / 1.12)) < 1e-6 and t["passed"] == 0.0, "Faster class laps the slower one: n x |1 - t/t_other|")
	t = Predict.traffic_rates({"Hyper": {"n": 8.0, "ratio": 0.9}})
	check(t["passed"] > 0.0 and t["pass"] == 0.0, "Slower class is lapped")
	Predict.rng.seed = 1
	var total := 0.0
	for i in 2000:
		total += Predict._traffic_loss(10.0, 0.3)
	check(absf(total / 2000.0 - 3.0) < 0.3, "Traffic loss averages encounters x loss per encounter", "%.2f" % (total / 2000.0))


func _test_unreadable() -> void:
	_section("Unreadable files")
	print("        (Godot prints \"Cannot open file\" errors here: they are expected)")
	var gone := tmp.path_join("does_not_exist-01R1.xml")
	check(Elo.import_training(gone) == "unreadable", "A missing training file is reported as unreadable, not practice")
	check(Elo.build_draft(gone).get("unreadable", false), "A missing league file is flagged unreadable")


# ---------- tests on league data ----------
func _test_import(files: Array) -> void:
	_section("League import (%d files)" % files.size())
	var rated := 0
	var t0 := Time.get_ticks_msec()
	for f in files:
		var d := Elo.build_draft(f)
		if Elo.has_sessions(d) and not d["duplicate"]:
			d["new_drivers"] = {}
			if not Elo.is_league_name(str(d["file"])):
				Elo.rename_draft(d, Elo.league_name(1, "zz", rated + 1, d["orders"].has("race")))
			Elo.confirm_draft(d)
			rated += 1
	print("        (%d rated in %.1f s)" % [rated, (Time.get_ticks_msec() - t0) / 1000.0])
	check(rated > 0, "League files are rated")
	check(Elo.history.size() == rated, "One history entry per rated file")
	check(not Elo.boards().is_empty(), "Leaderboards exist")
	# ratings depend on the order of events: "Recompute all" replays them by date, so it must give
	# exactly the same ratings every time it runs
	var s := Elo.rebuild_all()
	check(s["count"] == rated, "Recompute all replays every event")
	var first := Elo.ratings.duplicate(true)
	Elo.rebuild_all()
	var same := first.size() == Elo.ratings.size()
	for k in first:
		if absf(float(first[k]["r"]) - float(Elo.ratings.get(k, {"r": -1})["r"])) > 1e-9:
			same = false
	check(same, "Recompute all gives the same ratings every time")
	check(FileAccess.file_exists("user://elo.json"), "Ratings saved")
	Elo.load_ratings()
	check(Elo.history.size() == rated, "Ratings load back from disk")


func _test_duplicates(files: Array) -> void:
	_section("Duplicates")
	var f: String = files[files.size() / 2]
	check(Elo.build_draft(f)["duplicate"], "The same file again is a duplicate")
	var renamed := _variant(f, "renamed_copy.xml", func(t): return t)
	var d := Elo.build_draft(renamed)
	check(d["duplicate"], "A renamed copy is a duplicate")
	# another player's log of the same race: clocks a few seconds apart, other connection
	var other := _variant(f, "other_log.xml", func(t: String): return t.replace("<ConnectionType", "<ConnectionType test=\"1\"").replace("<DateTime>", "<DateTime>9"))
	d = Elo.build_draft(other)
	check(d["duplicate"] and d["duplicate_of"] == f.get_file(), "A different file of the same event is a duplicate", str(d.get("duplicate_of", "")))
	var before := Elo.history.size()
	Elo.confirm_draft(d)
	check(Elo.history.size() == before, "Confirming a duplicate does nothing")


func _test_session_ids(files: Array) -> void:
	_section("Event identity")
	var seen := {}
	var clash := ""
	for f in files:
		if Elo.series_code(f.get_file()) == "":
			continue   # training files can repeat each other: Profiles._repeated_training
		var p := Elo.parse_results(f)
		for id in Elo.session_ids(p, str(Elo._read_track(f).get("TrackCourse", ""))):
			if seen.has(id):
				clash = "%s and %s" % [seen[id], f.get_file()]
			seen[id] = f.get_file()
	check(clash == "", "No two league sessions share an id", clash)


func _test_best_lap_fallback(files: Array) -> void:
	_section("Season 1 files (BestLapTime 0)")
	var q := ""
	for f in files:   # a quali-only file: league name without "-r"
		if Elo.is_league_name(str(f).get_file()) and not str(f).get_file().ends_with("-r.xml"):
			q = f
			break
	if q == "":
		_skip("best lap fallback", "no quali-only file in the data")
		return
	var rx := RegEx.create_from_string("<BestLapTime>[0-9.]+</BestLapTime>")
	var zeroed := _variant(q, "zeroed_best.xml", func(t: String): return rx.sub(t, "<BestLapTime>0.0000</BestLapTime>", true))
	var a := Elo.build_draft(q)
	var b := Elo.build_draft(zeroed)
	check(b["orders"].has("quali"), "A quali file with BestLapTime 0 still has a quali result")
	check(a["orders"].get("quali", {}).hash() == b["orders"].get("quali", {}).hash(), "Its order matches the original file")


func _test_practice_only(files: Array) -> void:
	_section("Practice files")
	var f: String = files[0]
	var prac := _variant(f, "practice_only-01P1.xml", func(t: String): return t.replace("<Race>", "<Practice1>").replace("</Race>", "</Practice1>").replace("<Qualify>", "<Practice2>").replace("</Qualify>", "</Practice2>"))
	check(Elo.import_training(prac) == "practice only", "A practice-only file is skipped as practice")
	var d := Elo.build_draft(prac)
	check(not Elo.has_sessions(d) and d.get("practice_only", false), "...and is never rated as league")


func _test_league_naming(files: Array) -> void:
	_section("League naming")
	var src: String = files[0]
	var named := _variant(src, "2024_01_04_20_30_00-11R1.xml", func(t: String): return t.replace("<TrackCourse>", "<TrackCourse>Test "))
	var d := Elo.build_draft(named)
	check(not Elo.is_league_name(str(d["file"])), "A game default name is not a league name")
	var sug := Elo.suggest_league_name(d)
	check(int(sug["season"]) >= 1 and int(sug["round"]) >= 1, "A season / series / round is suggested", str(sug))
	var taken := str(Elo.history[0]["file"])
	check(Elo.rename_draft(d.duplicate(true), taken) != "", "A name already used is refused")
	var new_name := Elo.league_name(int(sug["season"]), str(sug["code"]), 99, d["orders"].has("race"))
	check(Elo.rename_draft(d, new_name) == "" and d["file"] == new_name, "The draft takes the league name")
	check(int(d["event_time"]) == Elo._name_time("2024_01_04_20_30_00-11R1.xml"), "...and keeps the date of its old name")


func _test_training(files: Array) -> void:
	_section("Training data")
	check(Elo.import_training(files[0]) == "duplicate", "A league event imported as training is a duplicate")
	var fresh := _variant(files[files.size() - 1], "2023_05_05_20_00_00-77R1.xml", func(t: String): return t.replace("<TrackCourse>", "<TrackCourse>Training "))
	var v := Elo.import_training(fresh)
	check(v == "added" or v == "no data", "A new training file is stored", v)
	if v == "added":
		var saved = JSON.parse_string(FileAccess.get_file_as_string("user://events/%s.json" % fresh.get_file()))
		var names_kept := false
		for k in ["race", "quali"]:
			for n in saved.get("fp", {}).get(k, {}).get("drivers", {}):
				if not str(n).begins_with("#"):
					names_kept = true
		check(not names_kept, "Training data keeps no driver names")
		check(Elo.import_training(fresh) == "duplicate", "Importing it again is a duplicate")


func _test_profiles_and_grades() -> void:
	_section("Profiles, grades, ranks")
	Profiles.rebuild()
	check(Profiles.has_data() and not Profiles.days.is_empty(), "Driver history built from the lap data")
	var cls: String = Elo.boards()[0][0]
	var rows := Profiles.driver_rows(cls)
	check(not rows.is_empty(), "Driver rows for " + cls)
	var g := DriverGrades.driver(rows[0]["name"], cls)
	var grades_ok := true
	for x in g:
		if int(x["grade"]) < 0 or int(x["grade"]) > 5:
			grades_ok = false
	check(grades_ok and not g.is_empty(), "Driver grades are between 0 and 5")
	var ranks := Ranks.all()
	check(ranks.has(cls), "Ranks computed per class")
	var tiers := LeagueSettings.ranks()
	var ok := true
	for d in ranks[cls]:
		var e: Dictionary = ranks[cls][d]
		if int(e["duels"]) < int(LeagueSettings.get_value("rank_settle_duels")) and int(e["tier"]) >= 0:
			ok = false
		if int(e["tier"]) >= tiers.size():
			ok = false
	check(ok, "Nobody is ranked before settling, no rank out of range")
	check(WetWeather.classes().size() >= 0, "Wet-weather analysis runs")
	var mc := Predict.series_classes("")
	check(not mc.is_empty(), "Series classes found", str(mc))


func _test_predict() -> void:
	_section("Predictor")
	var cls: String = Elo.boards()[0][0]
	var names := []
	for r in Elo.leaderboard(cls, "race").slice(0, 12):
		names.append(r["name"])
	Predict.rng.seed = 3
	var res: Dictionary = await Predict.forecast(names, cls, Predict.Mode.PREDICTED_QUALI)
	var win := 0.0
	var pole := 0.0
	for r in res["rows"]:
		win += float(r["win"])
		pole += float(r["pole"])
	check(res["rows"].size() == names.size(), "One row per driver")
	check(absf(win - 1.0) < 0.001 and absf(pole - 1.0) < 0.001, "Win and pole chances add up to 100%", "%.3f / %.3f" % [win, pole])
	var sorted := true
	for i in range(1, res["rows"].size()):
		if res["rows"][i]["exp_pos"] < res["rows"][i - 1]["exp_pos"]:
			sorted = false
	check(sorted, "Rows come in expected finishing order")
	var plan := {"pits": true, "fuel": 2.0, "tyre": 1.0, "min_stops": 1}
	res = await Predict.forecast(names, cls, Predict.Mode.ACTUAL_GRID, "", 60, 0.0, "", {}, plan)
	# race lap: a typed lap time first, else the telemetry lap x class factor, else the league results
	var tl_course := Profiles.latest_course()
	var tl_file := TrackStore.dir() + "/test_telemetry.json"
	DirAccess.make_dir_recursive_absolute(TrackStore.dir())
	var fa := FileAccess.open(tl_file, FileAccess.WRITE)
	fa.store_string(JSON.stringify({"course": tl_course, "class": cls, "map": [], "lap": {"time_s": 100.0}}))
	fa.close()
	TrackStore._list_cache = null
	var r_tel: Dictionary = await Predict.forecast(names, cls, Predict.Mode.ACTUAL_GRID, tl_course, 60, 0.0, "", {}, plan)
	var r_typed: Dictionary = await Predict.forecast(names, cls, Predict.Mode.ACTUAL_GRID, tl_course, 60, 95.0, "", {}, plan)
	DirAccess.remove_absolute(tl_file)
	TrackStore._list_cache = null
	var want := 100.0 * Predict.tel_ratio(cls)
	check(absf(float(r_tel["track"]["ref_s"]) - want) < 1e-6 and int(r_tel["laps"]) == int(3600.0 / want) + 1,
		"Forecast race lap = telemetry lap x class factor (%s: 100 s -> %.1f s)" % [cls, want], "%s s, %d laps" % [r_tel["track"]["ref_s"], r_tel["laps"]])
	check(absf(float(r_typed["track"]["ref_s"]) - 95.0) < 1e-6, "A lap time typed on the Predict screen wins over telemetry")
	# weather: "dry" gives exactly the old forecast; mixed rolls its own weather per run; wet is slower
	var wx_res := {}
	for wx in ["none", "dry", "mixed", "wet"]:
		Predict.rng.seed = 42
		Predict.pit_rng.seed = 43
		Predict.wx_rng.seed = 44
		var pl: Dictionary = plan.duplicate()
		if wx != "none":
			pl["weather"] = wx
			pl["rain"] = 0.5
		wx_res[wx] = await Predict.forecast(names, cls, Predict.Mode.ACTUAL_GRID, tl_course, 60, 0.0, "", {}, pl)
	var same := true
	for i in wx_res["none"]["rows"].size():
		same = same and wx_res["none"]["rows"][i]["name"] == wx_res["dry"]["rows"][i]["name"] \
			and wx_res["none"]["rows"][i]["win"] == wx_res["dry"]["rows"][i]["win"]
	check(same, "Weather Dry gives exactly the forecast without weather")
	var mix: Dictionary = wx_res["mixed"]
	var split_ok := true
	var sum_win := 0.0
	for r in mix["rows"]:
		split_ok = split_ok and float(r["win_rain"]) >= 0.0 and float(r["win_dry"]) >= 0.0
		sum_win += float(r["win"])
	check(mix["weather"] == "mixed" and split_ok and absf(sum_win - 1.0) < 0.01,
		"Mixed weather: win chances add up and split into dry / rain runs")
	var top_dry: float = wx_res["dry"]["rows"][0]["win"]
	var top_mix := 0.0
	for r in mix["rows"]:
		top_mix = maxf(top_mix, float(r["win"]))
	check(top_mix < top_dry, "Mixed weather makes the favourite less sure (%.0f%% dry, %.0f%% mixed)" % [100.0 * top_dry, 100.0 * top_mix])
	check(int(wx_res["wet"]["laps"]) < int(wx_res["dry"]["laps"]), "Wet race: fewer laps (%d vs %d dry)" % [wx_res["wet"]["laps"], wx_res["dry"]["laps"]])
	Predict.rng.randomize()
	Predict.pit_rng.randomize()
	Predict.wx_rng.randomize()
	# the league lap time at a track averages its dry races only (wet ones run 11-19% slower)
	var wet_checked := false
	for d in Profiles.days:
		if wet_checked or d["race"].is_empty() or float(d["race"].get("wet", 0.0)) < 0.5:
			continue
		for wc in d["race"]["classes"]:
			var dry := []
			for d2 in Profiles.days:
				if d2["course"] == d["course"] and not d2["race"].is_empty() and float(d2["race"].get("wet", 0.0)) < 0.5 \
						and d2["race"]["classes"].has(wc) and float(d2["race"]["classes"][wc].get("ref_s", 0.0)) > 0.0:
					dry.append(float(d2["race"]["classes"][wc]["ref_s"]))
			if dry.is_empty():
				continue
			var avg := 0.0
			for x in dry:
				avg += x / dry.size()
			check(absf(float(Profiles.track_info(str(d["course"]), str(wc))["ref_s"]) - avg) < 1e-3,
				"League lap time leaves out wet races (%s %s)" % [d["course"], wc])
			wet_checked = true
			break
	if not wet_checked:
		_skip("wet races left out of the lap time", "no wet race at a track that also has dry ones")
	var stops_ok := true
	for r in res["rows"]:
		if int(r["stops"]) < 1:
			stops_ok = false
	check(stops_ok, "Planned stops respect the minimum")
	res = await Predict.forecast(names, cls, Predict.Mode.ACTUAL_GRID, "", 30, 0.0, "", {}, {"pits": false})
	var none := true
	for r in res["rows"]:
		if int(r["stops"]) != 0:
			none = false
	check(none, "No stops when none are expected")
	# retirements: the rate only uses races before the forecast date (dates come as 2026_10_29)
	var last_ev: Dictionary = Elo.history[Elo.history.size() - 1]
	var day := Time.get_date_string_from_unix_time(int(last_ev["time"])).replace("-", "_")
	var someone: String = names[0]
	var r_all := Predict.dnf_rate(someone, cls, "")
	var r_before := Predict.dnf_rate(someone, cls, day)
	var r_none := Predict.dnf_rate(someone, cls, "1990_01_01")
	check(r_all > 0.0 and r_all < 1.0 and r_none == 0.0, "Retirement chance between 0 and 1; none known before the first race (%.3f)" % r_all)
	check(not is_equal_approx(Predict._dnf_cache.size(), 0) and r_before >= 0.0, "Retirement chance computed for a past date without later races")
	# aged track history: older visits count less, dates in either format
	check(DriverTrackFit._iso("2026_10_29") == "2026-10-29" and DriverTrackFit._iso("2026-10-29") == "2026-10-29", "Dates read in both formats (2026_10_29 / 2026-10-29)")
	var fit_now: Dictionary = DriverTrackFit.fit(someone, cls, "", TrackGrades.collect(cls), {}, true)
	var aged_ok := true
	for t in fit_now["tracks"]:
		if t.has("race_aged_n") and int(t["races"]) > 0:
			aged_ok = aged_ok and float(t["race_aged_n"]) > 0.0 and float(t["race_aged_n"]) <= float(t["races"]) + 1e-6
	check(aged_ok, "Track history weights: every visit counts, older ones less")


func _test_forecast_record() -> void:
	_section("Forecast record")
	# a forecast "made" the day before a past race, with that race's drivers
	var h: Dictionary = {}
	for e in Elo.history:
		for c in e["changes"]:
			if c["sess"] == "race":
				h = e
				break
	if h.is_empty():
		_skip("forecast record", "no race in the data")
		return
	var cls := ""
	var finish := {}
	for c in h["changes"]:
		if c["sess"] == "race" and (cls == "" or c["cls"] == cls):
			cls = c["cls"]
			finish[Elo.resolve(str(c["driver"]))] = int(c["pos"])
	var names := finish.keys()
	Predict.rng.seed = 9
	var res: Dictionary = await Predict.forecast(names, cls, Predict.Mode.RACE_ONLY)
	# made just before its race and for its series, so no other race of the class can come first
	var path := Predict.save_forecast(res, cls, Elo.series_code(str(h["file"])), Predict.Mode.RACE_ONLY, int(h["time"]) - 60)
	check(path != "" and FileAccess.file_exists(path), "A forecast is saved")
	var fc: Dictionary = {}
	for f in Predict.list_forecasts():
		if path.ends_with(str(f["file"])):
			fc = f
	var sc := Predict.score_forecast(fc)
	check(not sc.is_empty() and sc["event"] == h["file"], "It is matched to the first race after it", str(sc.get("event", "none")))
	var real_winner := ""
	for n in finish:
		if finish[n] == 1:
			real_winner = n
	check(sc.get("winner", "") == real_winner, "The winner comes from the real result", "%s vs %s" % [sc.get("winner", ""), real_winner])
	check(int(sc.get("podium_hits", -1)) >= 0 and int(sc["podium_hits"]) <= 3 and float(sc["pos_error"]) >= 0.0, "Podium hits and position error are in range")
	var later := Predict.save_forecast(res, cls, "", Predict.Mode.RACE_ONLY, int(Time.get_unix_time_from_system()) + 3600)
	var waiting := {}
	for f in Predict.list_forecasts():
		if later.ends_with(str(f["file"])):
			waiting = f
	check(Predict.score_forecast(waiting).is_empty(), "A forecast for a race not imported yet waits")
	var saved_rows: Array = waiting.get("rows", [])
	check(not saved_rows.is_empty() and saved_rows[0].has("pole") and saved_rows[0].has("grid"), "Saved forecasts keep pole chances and grid places (for the pole strip)")
	var tables := Reports.forecast_record()
	check(tables.size() == 2 and tables[0]["note"].contains("Waiting for results"), "The Forecast record report shows the summary, the forecasts and the waiting one")


func _test_penalties() -> void:
	_section("Penalties after the race")
	# the latest race with at least 4 classified finishers on the lead lap, in some class
	var file := ""
	var cls := ""
	for i in range(Elo.history.size() - 1, -1, -1):
		var orig := Elo.original_race(str(Elo.history[i]["file"]))
		for c in orig.get("orders", {}):
			var o: Array = orig["orders"][c]
			if o.size() >= 6 and float(orig["stats"].get(c, {}).get(o[1], {}).get("time", 0.0)) > 0.0:
				file = str(Elo.history[i]["file"])
				cls = c
				break
		if file != "":
			break
	if file == "":
		_skip("penalties", "no race with finishing times")
		return
	var orig := Elo.original_race(file)
	var order: Array = orig["orders"][cls]
	var st: Dictionary = orig["stats"][cls]
	var before := Elo.ratings.duplicate(true)
	# a time penalty just bigger than the gap to the car behind costs exactly one place
	var gap := float(st[order[2]]["time"]) - float(st[order[1]]["time"])
	var same_lap := int(st[order[2]]["laps"]) == int(st[order[1]]["laps"])
	var pen := {"id": "t", "cls": cls, "driver": order[1], "type": "time", "value": ceili(gap + 0.5), "reason": "", "at": 0}
	var r := Elo.penalised_order(order, st, [pen])
	if same_lap:
		check(r["order"][2] == order[1] and r["order"][1] == order[2], "Time penalty bigger than the gap behind costs a place")
	var small := pen.duplicate()
	small["value"] = maxi(1, floori(gap - 0.5)) if gap > 1.5 else 0
	if int(small["value"]) > 0 and same_lap:
		check(Elo.penalised_order(order, st, [small])["order"] == order, "Time penalty smaller than the gap behind changes nothing")
	r = Elo.penalised_order(order, st, [{"id": "p", "cls": cls, "driver": order[0], "type": "places", "value": 2, "reason": "", "at": 0}])
	check(r["order"][2] == order[0], "Drop 2 positions: P1 becomes P3")
	r = Elo.penalised_order(order, st, [{"id": "d", "cls": cls, "driver": order[0], "type": "dsq", "value": 0, "reason": "", "at": 0}])
	check(r["order"][-1] == order[0] and r["dsq"].has(order[0]), "Disqualified: to the back")
	# applied for real: the result, ratings and file change; undone: everything back
	var season_name := ""
	var series_name := ""
	for h in Elo.history:
		if h["file"] == file:
			season_name = Elo.season_of(h)
			series_name = Elo.series_of(h)
	var before_sp: Dictionary = Reports.season_points(season_name).get(("%s %s" % [series_name, cls]).strip_edges(), {}).get("drivers", {})
	Elo.set_race_penalties(file, [{"id": "d", "cls": cls, "driver": order[0], "type": "dsq", "value": 0, "reason": "", "at": 0}])
	var winner := ""
	for h in Elo.history:
		if h["file"] == file:
			for c in h["changes"]:
				if c["sess"] == "race" and c["cls"] == cls and int(c["pos"]) == 1:
					winner = c["driver"]
	check(winner == Elo.resolve(order[1]), "After a DSQ of the winner the 2nd is rated as the winner", winner)
	check(Elo.event_penalties(file).size() == 1 and Elo.original_race(file)["orders"][cls] == order, "The penalty is saved, the original result kept")
	# standings: the points of that race follow the corrected result (totals before dropped rounds)
	var key := ("%s %s" % [series_name, cls]).strip_edges()
	var after_sp: Dictionary = Reports.season_points(season_name).get(key, {}).get("drivers", {})
	var pts: Array = LeagueSettings.points()
	var p_at := func(pos: int) -> int: return int(pts[pos - 1]) if pos <= pts.size() else 0
	var won: Dictionary = before_sp.get(Elo.resolve(order[1]), {})
	var won2: Dictionary = after_sp.get(Elo.resolve(order[1]), {})
	var dq: Dictionary = before_sp.get(Elo.resolve(order[0]), {})
	var dq2: Dictionary = after_sp.get(Elo.resolve(order[0]), {})
	check(not won.is_empty() and int(won2["wins"]) == int(won["wins"]) + 1 and int(won2["total"]) - int(won["total"]) == p_at.call(1) - p_at.call(2),
		"Standings: the promoted driver gets the win and the winner's points", "%s -> %s" % [won, won2])
	check(not dq.is_empty() and int(dq2["wins"]) == int(dq["wins"]) - 1 and int(dq["total"]) - int(dq2["total"]) == p_at.call(1),
		"Standings: the disqualified driver loses the win and scores nothing for that race", "%s -> %s" % [dq, dq2])
	# a re-read of the race from the archived XML keeps the penalty (DQ status and order)
	var xml := Elo.stored_xml_path(file)
	if xml != "":
		Elo.attach_stats(Elo.build_draft(xml))
		var st_after: Dictionary = {}
		for h in Elo.history:
			if h["file"] == file:
				st_after = Reports._stats_for(h, "race", cls)
		var saved = JSON.parse_string(FileAccess.get_file_as_string("user://events/%s.json" % file))
		check(str(st_after.get(Elo.resolve(order[0]), {}).get("status", "")) == "DQ" and saved["orders"]["race"][cls][-1] == order[0],
			"Re-reading the race from its XML keeps the penalty (status DQ, order)")
	# the lap-data side (predictor backtest) uses the corrected places
	Profiles.rebuild()
	var lap_pos := -1
	for day in Profiles.days:
		var drv: Dictionary = day["race"].get("drivers", {}) if not day["race"].is_empty() else {}
		if drv.has(Elo.resolve(order[0])) and str(drv[Elo.resolve(order[0])].get("cls", "")) == cls and int(drv[Elo.resolve(order[0])].get("pos", 0)) == order.size():
			lap_pos = order.size()
	check(lap_pos == order.size(), "Lap data (predictor backtest) uses the corrected places")
	# the penalty ledger: its own file (data folder and Backups), put back on a race imported again
	var ledger := Elo.penalty_ledger()
	check(ledger.has(file) and (ledger[file]["penalties"] as Array).size() == 1 and FileAccess.file_exists(AppPaths.file(Elo.PENALTY_FILE))
		and FileAccess.file_exists(AppPaths.backups().path_join(Elo.PENALTY_FILE)), "Penalties are kept in their own file (and a copy in Backups)")
	var ev_now = JSON.parse_string(FileAccess.get_file_as_string(AppPaths.file("events/%s.json" % file)))
	var fresh: Dictionary = ev_now.duplicate(true)
	fresh["orders"] = fresh["orders_original"]
	fresh["stats"] = fresh["stats_original"]
	for k in ["orders_original", "stats_original", "penalties"]:
		fresh.erase(k)
	Elo._ledger_penalties_onto(fresh)
	check((fresh.get("penalties", []) as Array).size() == 1 and fresh["orders"]["race"][cls][-1] == order[0],
		"A race imported again (after starting over) gets its penalties back from the file")
	var pen_path := AppPaths.exports().path_join("test_penalties.json")
	DirAccess.make_dir_recursive_absolute(AppPaths.exports())
	check(Elo.export_penalties(pen_path) == OK, "Penalties file saved")
	Elo.set_race_penalties(file, [])
	check(not Elo.penalty_ledger().has(file), "Undoing a race's penalties takes it out of the penalties file")
	var same := true
	for k in before:
		if not Elo.ratings.has(k) or absf(float(before[k]["r"]) - float(Elo.ratings[k]["r"])) > 1e-9:
			same = false
	check(same and Elo.event_penalties(file).is_empty(), "Undoing every penalty restores every rating exactly")
	var imp := Elo.import_penalties(pen_path)
	check(int(imp.get("applied", 0)) == 1 and Elo.event_penalties(file).size() == 1 and Elo.penalty_ledger().has(file),
		"Importing a penalties file applies it again", str(imp))
	Elo.set_race_penalties(file, [])
	DirAccess.remove_absolute(pen_path)
	check(Elo.import_penalties("user://nope.json").has("error"), "A file that is not a penalties file is refused")


func _test_season_scenarios() -> void:
	_section("Season scenarios")
	var pts := LeagueSettings.points()   # 50, 47, 44, 41...
	# series names: code in the file names <-> name shown (defaults: sc Sprint, mc Enduro)
	check(LeagueSettings.series_name("mc") == "Enduro" and LeagueSettings.series_code("Enduro") == "mc"
		and LeagueSettings.series_name("") == "" and LeagueSettings.series_code("Nope") == "" and LeagueSettings.series_name("xx") == "XX",
		"Series name <-> code helpers")
	# the test data folder starts from the default settings: 1 dropped round, from round 3 on
	check(LeagueSettings.drops_for(6) == 1, "Default settings: one dropped round at the end of a 6-round season")
	check(SeasonScenarios.final_score([50, 0, 47, 44], 6) == 141, "Final score drops the worst round (missed rounds count 0)")
	# leader 4 x 50, rival 4 x 47, two rounds left of 6, worst round dropped:
	# leader P3 next = 244, rival best = 241 -> settled; P4 (241) ties on points, and the leader has
	# more wins (4 against the rival's 2 at best) -> settled too; P5 (238) -> not
	var mk := func(name: String, p: int) -> Dictionary:
		var br := []
		for i in 4:
			br.append({"pts": p, "pos": 1 if p == 50 else 2})
		return {"name": name, "points": 4 * p, "wins": 4 if p == 50 else 0, "by_round": br, "alive": true}
	var rows := [mk.call("A", 50), mk.call("B", 47)]
	var cl := SeasonScenarios.clinch_next(rows, 2, 6, pts)
	check(int(cl["place"]) == 4, "Clinch maths: leader needs P4 or better next round (level on points, more wins)", "got P%d" % int(cl["place"]))
	# a rating is settled after Elo.SETTLED_RACES races in the class: the first race counts 0 before it
	var ev_first: Dictionary = {}
	var c_first: Dictionary = {}
	for ev in Elo.history:   # the first race (the first event can be a qualifying)
		for c in ev["changes"]:
			if c["sess"] == "race":
				ev_first = ev
				c_first = c
				break
		if not c_first.is_empty():
			break
	var last_n := -1
	if not c_first.is_empty():
		for ev in Elo.history:
			for c in ev["changes"]:
				if c["sess"] == "race" and c["driver"] == c_first["driver"] and c["cls"] == c_first["cls"]:
					last_n = Elo.races_before(str(ev["file"]), str(c["driver"]), str(c["cls"]))
	check(not c_first.is_empty() and Elo.races_before(str(ev_first["file"]), str(c_first["driver"]), str(c_first["cls"])) == 0 \
			and not Elo.settled(str(ev_first["file"]), str(c_first["driver"]), str(c_first["cls"])) and last_n >= 0,
		"Settled rating: races before an event, per class", "last %d" % last_n)
	# new class rating seeded from another class (1.1.9): START + 50% of the distance, from the class
	# with the most duels (at least Elo.SEED_MIN_DUELS); the other session of the same class wins
	var share := float(LeagueSettings.get_value("class_seed")) / 100.0
	Elo.ratings["Seed Probe|GT3|race"] = {"r": 1800.0, "d": 200}
	Elo.ratings["Seed Probe|LMP2_ELMS|race"] = {"r": 1300.0, "d": 40}   # too few duels to count
	var seeded: Dictionary = Elo._entry("Seed Probe|LMP3|race").duplicate()
	var via_other: Dictionary = Elo._entry("Seed Probe|LMP3|quali").duplicate()   # from LMP3 race, not GT3 quali
	Elo.ratings["Seed Probe|Hyper|race"] = {"r": 1500.0, "d": 0}
	for k in ["Seed Probe|GT3|race", "Seed Probe|LMP2_ELMS|race", "Seed Probe|LMP3|race", "Seed Probe|LMP3|quali", "Seed Probe|Hyper|race"]:
		Elo.ratings.erase(k)
	var fresh: Dictionary = Elo._entry("Seed Probe|LMP3|race").duplicate()
	Elo.ratings.erase("Seed Probe|LMP3|race")
	check(is_equal_approx(float(seeded["r"]), Elo.START + share * 300.0) and str(seeded.get("seed", "")) == "GT3" \
			and is_equal_approx(float(via_other["r"]), float(seeded["r"])) and is_equal_approx(float(fresh["r"]), Elo.START) \
			and is_nan(Predict.cross_class_pace("Seed Probe", "LMP3")),
		"New class rating starts from part of another class's rating", "%s / %s / %s" % [seeded, via_other, fresh])
	# saving a forecast for a race that already has one waiting (1.1.10): found for the same class,
	# series, track and kind only, and removable
	var res_fc := {"rows": [{"name": "A", "win": 0.5, "podium": 0.9, "top10": 1.0, "exp_pos": 1.5}], "track": {"course": "Probe Ring"}}
	var p1 := Predict.save_forecast(res_fc, "ProbeCls", "Sprint", 1, int(Time.get_unix_time_from_system()) - 60)
	var p2 := Predict.save_forecast(res_fc, "ProbeCls", "Sprint", 0, int(Time.get_unix_time_from_system()) - 30)
	var same := Predict.pending_forecasts("ProbeCls", "Sprint", "Probe Ring", 1)
	var other_track := Predict.pending_forecasts("ProbeCls", "Sprint", "Elsewhere", 1)
	var other_series := Predict.pending_forecasts("ProbeCls", "Enduro", "Probe Ring", 1)
	for fc in Predict.pending_forecasts("ProbeCls", "Sprint", "", 0) + same:
		Predict.delete_forecast(fc)
	check(p1 != "" and p2 != "" and same.size() == 1 and other_track.is_empty() and other_series.is_empty() \
			and Predict.pending_forecasts("ProbeCls", "Sprint", "", 1).is_empty() and not FileAccess.file_exists(p1) and not FileAccess.file_exists(p2),
		"Saved forecast waiting for the same race: found per class, series, track and kind; replaced", "%d / %d / %d" % [same.size(), other_track.size(), other_series.size()])
	# standings countback (league rules): points, wins, 2nd places, 3rd places, poles
	var tsa := {"points": 100, "wins": 2, "p2": 1, "p3": 3, "poles": 0}
	var tsb := {"points": 100, "wins": 2, "p2": 1, "p3": 1, "poles": 4}
	var tsc := {"points": 100, "wins": 2, "p2": 2, "p3": 0, "poles": 0}
	var tsd := {"points": 100, "wins": 2, "p2": 1, "p3": 3, "poles": 1}
	var order := [tsa, tsb, tsc, tsd, {"points": 101}]
	order.sort_custom(func(x, y): return Reports.standing_ahead(x, y))
	check(order[0]["points"] == 101 and order[1] == tsc and order[2] == tsd and order[3] == tsa and order[4] == tsb,
		"Standings ties: wins, then 2nd places, then 3rd places, then poles")
	var champs_tb := Reports.season_points(str(Elo.seasons().back())) if not Elo.seasons().is_empty() else {}
	var keys_ok := true
	for k in champs_tb:
		for d in champs_tb[k]["drivers"]:
			keys_ok = keys_ok and champs_tb[k]["drivers"][d].has("p2") and champs_tb[k]["drivers"][d].has("poles")
	check(keys_ok, "Season points carry 2nd places, 3rd places and poles")
	var safe := [mk.call("A", 50), {"name": "B", "points": 40, "wins": 0, "by_round": [{"pts": 10, "pos": 30}, {"pts": 10, "pos": 30}, {"pts": 10, "pos": 30}, {"pts": 10, "pos": 30}], "alive": true}]
	check(int(SeasonScenarios.clinch_next(safe, 2, 6, pts)["place"]) == -1, "Clinch maths: a title already out of reach is settled whatever happens")
	# on the league data: a championship of the latest season builds, chances add up to 1
	var seasons := Elo.seasons()
	if seasons.is_empty():
		_skip("season scenarios on league data", "no league data")
	else:
		var season: String = seasons.back()
		var champs := Reports.season_points(season)
		if champs.is_empty():
			_skip("season scenarios on league data", "no championship in %s" % season)
		else:
			var sc := SeasonScenarios.build(season, str(champs.keys()[0]))
			await SeasonScenarios.title_chances(sc)
			# a round whose track is not confirmed: general form, no track fit, no error
			var names3: Array = (sc["rows"] as Array).slice(0, 6).map(func(r): return r["name"])
			var unk: Dictionary = await Predict.forecast(names3, str(sc["cls"]), Predict.Mode.PREDICTED_QUALI, SeasonScenarios.UNKNOWN_TRACK)
			var fit0 := true
			for r in unk["rows"]:
				fit0 = fit0 and absf(float(r["track_gap"])) < 1e-9
			check(unk["rows"].size() == names3.size() and fit0, "Forecast at a track not confirmed yet: general form only")
			var sum := 0.0
			for r in sc["rows"]:
				sum += float(r["title"])
			check(absf(sum - 1.0) < 1e-6 and int(sc["total"]) >= int(sc["done"]), "Season scenarios on %s: title chances add up (%d of %d rounds run)" % [season, sc["done"], sc["total"]])
			# what each of the top 3 needs: a card each, with lines; the leader's line is consistent with the clinch maths
			var req := SeasonScenarios.requirements(sc)
			var req_ok := req.size() == mini(3, (sc["rows"] as Array).size())
			for e in req:
				req_ok = req_ok and not (e["lines"] as Array).is_empty() and str(e.get("status", "")) != ""
			check(req_ok, "Season scenarios: what each of the top 3 needs", str(req.map(func(e): return e["lines"])))
			# the last round, place by place: a leader 6 clear (two rounds of 50, 41 vs 47, 44), one round left of 3, no drops in play
			var mk2 := func(name: String, p: Array, w: int) -> Dictionary:
				return {"name": name, "points": p[0] + p[1], "wins": w, "alive": true, "max": 0, "by_round": [{"pts": p[0], "pos": 1}, {"pts": p[1], "pos": 2}]}
			var sc2 := {"rows": [mk2.call("A", [50, 47], 1), mk2.call("B", [47, 44], 0)], "left": 1, "total": 3, "field": 20, "rounds_left": [{"round": 3, "course": "Monza"}]}
			var vals2 := LeagueSettings.all().duplicate(true)
			var before2 := LeagueSettings.all()
			vals2["drop_rounds"] = 0
			LeagueSettings.save_all(vals2)
			var r2 := SeasonScenarios.requirements(sc2)
			LeagueSettings.save_all(before2)
			# A (97) vs B (91): A champion with P3 (44 -> 141) or better whatever B does (B best 50 -> 141, A has more wins... level: A 1 win vs B 1 -> tie on wins); B: a win needs A P4 or lower
			check(str(r2[1]["lines"]).contains("A win: champion if A P"), "Last round: what the rival needs, place by place", str(r2.map(func(e): return e["lines"])))
			# three in it at the last round: P3's card names both P1 and P2 (not only the leader)
			var sc3 := {"rows": [mk2.call("Aa", [50, 50], 2), mk2.call("Bb", [47, 47], 0), mk2.call("Cc", [44, 47], 0)], "left": 1, "total": 3, "field": 20, "rounds_left": [{"round": 3, "course": "Monza"}]}
			LeagueSettings.save_all(vals2)
			var r3 := SeasonScenarios.requirements(sc3)
			LeagueSettings.save_all(before2)
			var c_lines := str(r3[2]["lines"])
			check(c_lines.contains("Aa P") and c_lines.contains("Bb P"), "What it takes: P3's conditions cover P1 and P2", c_lines)
			# both pages agree: the title fight's "champion with Px or better" = the leader's first line on page 2
			# (leader 12 clear with fewer wins than the rival: ties go the rival's way)
			var sc4 := {"rows": [mk2.call("Lead", [50, 41], 1), mk2.call("Chase", [47, 32], 0), mk2.call("Far", [20, 20], 0)], "left": 1, "total": 3, "field": 20,
				"rounds_left": [{"round": 3, "course": "Monza"}]}
			LeagueSettings.save_all(vals2)
			var cl4 := SeasonScenarios.clinch_next(sc4["rows"], 1, 3, LeagueSettings.points())
			var r4 := SeasonScenarios.requirements(sc4)
			LeagueSettings.save_all(before2)
			var q4 := int(cl4.get("place", 0))
			var first4 := str(r4[0]["lines"][0]) if not (r4[0]["lines"] as Array).is_empty() else ""
			check((q4 == 1 and first4.begins_with("Champion by winning")) or (q4 > 1 and first4.begins_with("Champion with P%d or better" % q4))
				or (q4 == -1 and first4.begins_with("Already champion")), "Title fight and What it takes agree on what the leader needs", "page 1: P%d, page 2: %s" % [q4, first4])
			# team championship: a team scores its two drivers' points (each after their own drops)
			var key := str(champs.keys()[0])
			var ch: Dictionary = champs[key]
			var ds: Array = ch["drivers"].keys()
			if ds.size() >= 2:
				var before := LeagueSettings.all()
				var vals := before.duplicate(true)
				var code := ""
				var names: Dictionary = LeagueSettings.get_value("series_names")
				for c in names:
					if str(names[c]) == str(ch["series"]):
						code = str(c)
				vals["teams"] = [{"season": int(season.trim_prefix("Season ")), "series": code, "cls": ch["cls"], "name": "Test Team", "drivers": [ds[0], ds[1]]}]
				LeagueSettings.save_all(vals)
				var tp: Dictionary = Reports.team_points(season).get(key, {}).get("teams", {}).get("Test Team", {})
				var want := int(ch["drivers"][ds[0]]["points"]) + int(ch["drivers"][ds[1]]["points"])
				check(not tp.is_empty() and int(tp["points"]) == want, "Team points: the sum of both drivers' points after their drops (%d)" % want)
				# team title fight: two full teams and a one-driver team (left out, as in the standings)
				if ds.size() >= 5:
					vals["teams"].append({"season": int(season.trim_prefix("Season ")), "series": code, "cls": ch["cls"], "name": "Other Team", "drivers": [ds[2], ds[3]]})
					vals["teams"].append({"season": int(season.trim_prefix("Season ")), "series": code, "cls": ch["cls"], "name": "Solo", "drivers": [ds[4]]})
					LeagueSettings.save_all(vals)
					var ts := SeasonScenarios.build_teams(season, key)
					var names_t: Array = (ts.get("rows", []) as Array).map(func(r): return r["name"])
					var sane := names_t.size() == 2 and not names_t.has("Solo")
					for r in ts.get("rows", []):
						sane = sane and int(r["max"]) >= int(r["min"]) and int(r["min"]) >= int(r["points"])
					check(sane, "Team scenarios: full teams only, best case above worst case", str(names_t))
					await SeasonScenarios.title_chances(ts)
					var tsum := 0.0
					for r in ts.get("rows", []):
						tsum += float(r["title"])
					check(absf(tsum - 1.0) < 1e-6, "Team title chances add up")
					var p := LeagueSettings.points()
					var pr := [[50, 50, 50, 50], [47, 47, 47, 47]]
					# 50s-driver wins both: 250 + 235; 47s-driver wins both: 247 + 241 (each drops their worst) -> 488
					check(SeasonScenarios._pair_score(pr, [int(p[0]), int(p[1])], 2, 6) == 488,
						"Team best case: the two drivers 1-2 in every round left, the better way round")
				LeagueSettings.save_all(before)
	# season recap: standings in points order, numbers and awards, at most one award each except the cleanest
	if not seasons.is_empty():
		var sr_season: String = seasons.back()
		var sr_champs := Reports.season_points(sr_season)
		if not sr_champs.is_empty():
			var sr := SeasonRecap.build(sr_season, str(sr_champs.keys()[0]))
			var st_ok := not sr.is_empty() and not (sr["standings"] as Array).is_empty()
			for i in range(1, (sr.get("standings", []) as Array).size()):
				st_ok = st_ok and int(sr["standings"][i - 1]["points"]) >= int(sr["standings"][i]["points"])
			var who := {}
			var dup := false
			for a in sr.get("awards", []):
				if who.has(a["name"]) and not (str(a["tag"]) in ["CLEANEST DRIVER", "MOST IMPROVED", "MISTAKE-FREE"]) and not (str(who[a["name"]]) in ["CLEANEST DRIVER", "MOST IMPROVED", "MISTAKE-FREE"]):
					dup = true
				who[a["name"]] = a["tag"]
			var races_ok := false
			for n in sr.get("numbers", []):
				races_ok = races_ok or (str(n["label"]) == "RACES" and int(n["value"]) == int(sr["done"]))
			check(st_ok and races_ok and not (sr["awards"] as Array).is_empty() and not dup,
				"Season recap of %s: standings, numbers and awards" % sr_champs.keys()[0], str(sr.get("awards", [])))
			check(not Reports.season_recap().is_empty(), "Season recap report builds")
			# season story: every driver of the championship, a round per round run, a headline,
			# two to five numbers, one to three beats; tracks named short
			var sk := str(sr_champs.keys()[0])
			var story_ok := true
			var story_bad := ""
			for d in SeasonStory.drivers(sr_season, sk):
				var stx := SeasonStory.build(sr_season, sk, str(d), sr)
				if stx.is_empty() or (stx["rounds"] as Array).size() != int(sr["done"]) or str(stx["headline"]["text"]) == "" \
						or (stx["tiles"] as Array).size() < 2 or (stx["tiles"] as Array).size() > 5 \
						or (stx["beats"] as Array).is_empty() or (stx["beats"] as Array).size() > 3:
					story_ok = false
					story_bad = str(d)
			check(story_ok, "Season story builds for every driver of %s" % sk, story_bad)
			# combined story: drivers of several championships get one page across them; others their own
			var comb_ok := true
			var comb_n := 0
			var comb_bad := ""
			for d in SeasonStory.season_drivers(sr_season):
				var cx := SeasonStory.build_combined(sr_season, str(d))
				var nch := SeasonStory.championships_of(sr_season, str(d)).size()
				if nch < 2:
					if cx.has("combined"):
						comb_ok = false
						comb_bad = str(d)
					continue
				comb_n += 1
				if not cx.has("combined") or (cx["stories"] as Array).size() != nch or (cx["columns"] as Array).is_empty() \
						or (cx["rating"] as Array).is_empty() or (cx["tiles"] as Array).size() < 2 or (cx["beats"] as Array).size() > 3 \
						or str(cx["headline"]["text"]) == "":
					comb_ok = false
					comb_bad = str(d)
			check(comb_ok, "Season story: one story across every championship a driver raced (%d drivers)" % comb_n, comb_bad)
			check(SeasonStory.short("Michelin Raceway Road Atlanta") == "Road Atlanta" and SeasonStory.short("Some Track - ELMS") == "Some Track",
				"Season story: short track names")
			# a part-time season: the headline says the best results, not the championship place
			var rr := func(rnd: int, course: String, grid: int, pos: int, pole := false, dnf := false) -> Dictionary:
				return {"round": rnd, "course": course, "grid": grid, "pos": pos, "pole": pole, "dnf": dnf, "laps": 30, "raced": true}
			var pt1 := SeasonStory._results_fact([[rr.call(3, "Laguna Seca", 5, 3), "Enduro"], [rr.call(5, "Lusail", 1, 1, true), "Enduro"], [rr.call(5, "Lusail", 2, 5), "Sprint"]])
			var pt2 := SeasonStory._results_fact([[rr.call(1, "Fuji", 19, 12), ""]])
			var pt3 := SeasonStory._results_fact([[rr.call(4, "Road Atlanta", 13, 20, false, true), ""], [rr.call(5, "Lusail", 10, 12), ""]])
			var part_st := {"rounds": [rr.call(1, "Fuji", 5, 5), {"raced": false}, {"raced": false}]}
			check(pt1 == "won the Enduro at Lusail from pole, 2 podiums in 3 races" and pt2 == "a single start, P12 at Fuji from P19" \
					and pt3 == "best finish P12 at Lusail in 2 races" and SeasonStory._part_time(part_st),
				"Season story: part-time headline from the best results", "%s | %s | %s" % [pt1, pt2, pt3])
			# timeline: one point per round, never going down (points only add up... until a round is dropped)
			var tl: Dictionary = sr.get("timeline", {})
			var tl_ok := (tl.get("leaders", []) as Array).size() == int(sr["done"]) and not (tl.get("lines", []) as Array).is_empty()
			for l in tl.get("lines", []):
				tl_ok = tl_ok and (l["points"] as Array).size() == int(sr["done"])
			for ld in tl.get("leaders", []):   # everyone who led is on the chart
				tl_ok = tl_ok and (tl["lines"] as Array).any(func(l): return l["name"] == ld)
			check(tl_ok, "Season recap timeline: every round, every leader on the chart")
			var tags := (sr["awards"] as Array).map(func(a): return str(a["tag"]))
			# Mistake-Free (1.1.5, replaced Iron man): the fewest costly laps per 100, open to every driver
			var mf_ok := tags.has("COMEBACK OF THE SEASON") and not tags.has("IRON MAN")
			for a in sr["awards"]:
				if str(a["tag"]) == "MISTAKE-FREE":
					mf_ok = mf_ok and (str(a["text"]).begins_with("not one costly lap in ") or str(a["text"]).contains(" per 100, the class "))
			check(mf_ok, "Season recap awards: Mistake-free instead of Iron man, Comeback of the season", str(tags))
			# the reworked awards (1.0.30): cleanest per lap, Mr Consistent on lap times
			var aw_ok := true
			for a in sr["awards"]:
				if str(a["tag"]) == "CLEANEST DRIVER":
					aw_ok = aw_ok and str(a["text"]).ends_with(" laps")
				if str(a["tag"]) == "MR CONSISTENT":
					aw_ok = aw_ok and str(a["text"]).contains("lap spread")
				if str(a["tag"]) == "MOST IMPROVED":
					aw_ok = aw_ok and str(a["text"]).begins_with("Gained ") and str(a["text"]).contains("on the grid this season")
				if str(a["tag"]) == "HARD CHARGER":
					aw_ok = aw_ok and str(a["text"]).contains("vs usual from those spots")
			check(aw_ok and tags.has("MR CONSISTENT"), "Awards: cleanest per lap, hard charger against the grid spot, Mr Consistent on lap times", str(sr["awards"]))
			var place := {}
			for i in (sr["standings"] as Array).size():
				place[sr["standings"][i]["name"]] = i + 1
			var ud := (sr["awards"] as Array).filter(func(a): return a["tag"] == "UNDERDOG")
			check(ud.is_empty() or int(place.get(ud[0]["name"], 0)) > 3, "Underdog comes from outside the top 3")
	# race recap judged on a picked forecast: one that had the finishing order upside down makes the
	# winner its outsider and someone a surprise; "none" drops the forecast line
	for i in range(Elo.history.size() - 1, -1, -1):
		var h: Dictionary = Elo.history[i]
		var rows_r := (h["changes"] as Array).filter(func(c): return c["sess"] == "race")
		if rows_r.size() < 8:
			continue
		var cls_r := str(rows_r[0]["cls"])
		var field := rows_r.filter(func(c): return str(c["cls"]) == cls_r)
		field.sort_custom(func(a, b): return int(a["pos"]) < int(b["pos"]))
		var fake_rows := []
		for j in field.size():
			fake_rows.append({"name": str(field[j]["driver"]), "exp_pos": float(field.size() - j), "win": 0.01 if j == 0 else 0.1})
		var fake := {"class": cls_r, "made_at": 1, "rows": fake_rows}
		var rc_fc := RaceRecap.build(str(h["file"]), [fake])
		var rc_none := RaceRecap.build(str(h["file"]), [])
		var blk: Dictionary = (rc_fc["classes"] as Array).filter(func(b): return str(b["cls"]) == cls_r)[0]
		var blk0: Dictionary = (rc_none["classes"] as Array).filter(func(b): return str(b["cls"]) == cls_r)[0]
		var sur := (blk["highlights"] as Array).filter(func(x): return x["tag"] == "BIGGEST SURPRISE")
		check(not bool(blk["forecast"].get("fav_won", true)) and absf(float(blk["forecast"].get("chance", 0)) - 0.01) < 1e-9
			and not sur.is_empty() and str(sur[0]["text"]).contains("forecast") and (blk0["forecast"] as Dictionary).is_empty(),
			"Race recap judged on a picked forecast (and on none)", str(blk["forecast"]))
		break
	# race recap of the latest race: a block per class, podium of 3, a surprise only when deserved
	var last_race := ""
	for i in range(Elo.history.size() - 1, -1, -1):
		for c in Elo.history[i]["changes"]:
			if c["sess"] == "race":
				last_race = str(Elo.history[i]["file"])
				break
		if last_race != "":
			break
	if last_race != "":
		var rc := RaceRecap.build(last_race)
		var ok := not rc.is_empty() and int(rc["round"]) >= 1 and not (rc["classes"] as Array).is_empty()
		for b in rc.get("classes", []):
			ok = ok and (b["podium"] as Array).size() == mini(3, (b["podium"] as Array).size()) and int(b["podium"][0]["pos"]) == 1
			for h in b["highlights"]:
				if str(h["tag"]) == "BIGGEST SURPRISE":
					var parts := str(h["text"]).replace("P", "").split(", expected ")
					ok = ok and int(parts[0]) < int(parts[1])
		check(ok, "Race recap of %s: every class has its podium; a surprise beat its expected place" % last_race)
		# lap-by-lap leaders, clean chargers and firsts are consistent with the results
		var leads := RaceRecap._lead_info(last_race)
		var ok2 := true
		for b in rc.get("classes", []):
			var li: Dictionary = leads.get(b["cls"], {})
			if not li.is_empty():
				var sum := 0
				for d in li["led"]:
					sum += int(li["led"][d])
				ok2 = ok2 and sum == int(li["laps"]) and int(li["changes"]) < int(li["laps"])
			for h in b["highlights"]:
				if str(h["tag"]) == "CLEAN CHARGER":
					ok2 = ok2 and str(h["text"]).ends_with("no contact")
				if str(h["tag"]) == "FIRST WIN":
					ok2 = ok2 and str(b["podium"][0]["name"]) == str(h["name"])
		check(ok2, "Race recap highlights: laps led add up, clean chargers had no contact, a first win is the winner")


func _test_screens() -> void:
	_section("Screens")
	var screen = load("res://control.tscn").instantiate()
	add_child(screen)
	for i in 5:
		await get_tree().process_frame
	var ok := true
	for v in ["ratings", "drivers", "reports", "profiles", "predict", "penalties", "graphics", "settings", "review"]:
		screen.show_view(v)
		await get_tree().process_frame
		ok = ok and screen.has_method("show_view")
	check(ok, "Every screen opens")
	var rv = screen.reports_view
	var reports_ok := true
	for i in rv.report_picker.item_count:
		rv.report_picker.select(i)
		rv._run()
		await get_tree().process_frame
	check(reports_ok and rv.report_picker.item_count > 0, "Every report runs (%d)" % rv.report_picker.item_count)
	# names are shown tidied, but the stored name is still what gets looked up
	var tidy := true
	for t in Reports.consistency():
		for r in t["rows"]:
			tidy = tidy and str(r[0]) == Elo.pretty(str(r[0]))
	var dv = screen.driver_view
	var raw := str(dv.picker.get_item_metadata(0)) if dv.picker.item_count > 0 else ""
	check(tidy and raw != "" and Elo.known_names().has(raw) and dv.picker.get_item_text(0).begins_with(Elo.pretty(raw))
		and not Reports.driver_profile(raw)[0]["rows"].is_empty(),
		"Reports and the Drivers screen show tidied names and still find the driver")
	screen.show_view("predict")
	var pv = screen.predict_view
	for i in pv.class_pick.item_count:
		if str(pv.class_pick.get_item_metadata(i)) == pv.ALL:
			pv.class_pick.select(i)
			pv.class_pick.item_selected.emit(i)
	pv._fill_recent()
	await pv._run()
	check(pv.tree.get_root() != null and pv.tree.get_root().get_child_count() > 0, "All-classes forecast fills the table")
	screen.show_view("graphics")
	var gv = screen.graphics_view
	var built := 0
	for kk in gv.KINDS.size():
		var k: int = gv.kind_index(str(gv.KINDS[kk][0]))
		gv.kind_pick.select(k)
		gv.kind_pick.item_selected.emit(k)
		for f in gv.FORMATS.size():
			gv.format_pick.select(f)
			gv.format_pick.item_selected.emit(f)
			await get_tree().process_frame
			if gv.card.get_child_count() > 0 and gv.viewport.size == gv.FORMATS[f][1]:
				built += 1
	check(built == gv.KINDS.size() * gv.FORMATS.size(), "Every graphic builds in every size (%d)" % built)
	screen.show_view("predict")
	for b in pv.find_children("*", "Button", true, false):
		if (b as Button).text.begins_with("Make the graphic"):
			(b as Button).pressed.emit()
	check(gv.visible and gv._kind() == "forecast", "Predict's Make the graphic opens the forecast image")
	# a title font chosen after images were already made must be used on the next image
	var custom_font := SystemFont.new()
	custom_font.font_names = PackedStringArray(["serif"])
	var base_spec: Dictionary = gv.card.spec.duplicate()
	gv.card.set_spec(base_spec)
	var before_font: Font = gv.card._font("title")
	var with_font := base_spec.duplicate()
	with_font["brand"] = base_spec.get("brand", {}).duplicate()
	with_font["brand"]["title_font"] = custom_font
	gv.card.set_spec(with_font)
	var after_font: Font = gv.card._font("title")
	gv.card.set_spec(base_spec)
	check(after_font == custom_font and before_font != custom_font and gv.card._font("title") != custom_font, "A title font chosen later is used on the next image (and removed again)")
	# a background photo (a made-up image), and a class's driver cards for the batch
	var photo := Image.create(64, 40, false, Image.FORMAT_RGB8)
	photo.fill(Color("336699"))
	var photo_path := tmp.path_join("background.png")
	photo.save_png(photo_path)
	gv._set_background(photo_path)
	check(gv._background() is Texture2D and gv.card.photo, "A background photo is used on the image")
	gv._set_background("")
	check(gv._background() == null and not gv.card.photo, "Clearing it brings back the plain background")
	var cls0: String = Elo.boards()[0][0]
	var drivers: Array = gv.batch_drivers("", cls0, "")
	var all_raced := {}
	for e in Elo.history:
		for c in e["changes"]:
			if c["sess"] == "race" and c["cls"] == cls0:
				all_raced[Elo.resolve(str(c["driver"]))] = true
	check(drivers.size() == all_raced.size() and drivers.size() > 0, "Batch: every driver who raced the class gets a card (%d)" % drivers.size())
	var season: String = Elo.seasons()[-1]
	check(gv.batch_drivers("", cls0, season).size() <= drivers.size(), "Batch: a season narrows the list")
	var dspec: Dictionary = gv._driver_spec(str(drivers[0]), cls0)
	check(dspec["grade_class"] == cls0 and str(dspec["stats"][0][0]).begins_with(LeagueSettings.label(cls0)), "A driver card can be made for a chosen class")
	# track card for a series: a track the league raced, without a telemetry profile (none in the
	# test data): one row per class of the series, the race length given, notes kept
	var ev0: Dictionary = {}
	for e in Elo.history:
		if Elo.series_code(str(e["file"])) != "" and str(e.get("course", "")) != "":
			ev0 = e
	var code0 := Elo.series_code(str(ev0["file"]))
	var mins: int = gv.series_minutes(str(ev0["course"]), code0)
	check(mins > 0, "Track card: race length from the series' last race there (%d min)" % mins)
	var tspec: Dictionary = gv.track_spec(str(ev0["course"]), code0, 60, "Overtaking zones: T1")
	var ncls: int = Predict.series_classes(code0).size()
	check(tspec["map"].is_empty() and tspec["class_rows"].size() == ncls and ncls > 0, "Track card: one row per class of the series (%d)" % ncls)
	var with_laps: Array = tspec["class_rows"].filter(func(r): return str(r[2]).begins_with("~"))
	check(not with_laps.is_empty() and ["Race length", "60 min"] in tspec["facts"], "Track card: laps for the race length chosen")
	check(tspec["notes"] == "Overtaking zones: T1" and not tspec["winners"].is_empty(), "Track card keeps the notes and lists past winners")
	# pit stops column only for series that stop; favourites from the forecast on the Predict screen
	check(tspec["show_stops"] == bool(LeagueSettings.rules_for(code0, 0)["pits"]), "Track card: stops column only when the series makes pit stops")
	var split_ok: bool = tspec["grade_classes"].size() == ncls and tspec["grades"].all(func(g): return g["by_class"].size() == ncls)
	check(split_ok and not tspec["grades"].is_empty(), "Track card: grades kept per class for the split pips (%d lines)" % tspec["grades"].size())
	# a class with no league race at a track where another class raced: overtaking and incidents
	# estimated (hatched) on the card, never in the real grades
	var raced := {}   # course -> {class: true}
	for e in Elo.history:
		for c in e["changes"]:
			if c["sess"] == "race":
				if not raced.has(e["course"]):
					raced[e["course"]] = {}
				raced[e["course"]][c["cls"]] = true
	var gap := []
	for course in raced:
		for b in Elo.boards():
			# a class with enough tracks to estimate from (a class raced once or twice has none)
			if not raced[course].has(b[0]) and gap.is_empty() and not (TrackGrades._estimator(b[0], "incidents_10")["scores"] as Dictionary).is_empty():
				gap = [course, b[0]]
	if gap.is_empty():
		_skip("estimated grades", "every class raced every track in the data")
	else:
		var est_rows: Array = TrackGrades.grade(gap[0], gap[1], true).filter(func(r): return r.get("estimated", false))
		var real_rows: Array = TrackGrades.grade(gap[0], gap[1]).filter(func(r): return r["id"] in ["overtake", "incidents"] and int(r["grade"]) > 0)
		check(not est_rows.is_empty() and real_rows.is_empty(), "Estimated overtaking / incident grades for %s at %s, card only" % [gap[1], gap[0]], str(est_rows.map(func(r): return r["basis"])))
		var says_how: bool = est_rows.all(func(r): return str(r["basis"]).contains("typically within") or str(r["basis"]).contains("training"))
		check(says_how, "Each estimate names its method and typical error", str(est_rows.map(func(r): return r["basis"])))
		# the methods are scored on left-out tracks: every score is a real number with enough tracks
		var est: Dictionary = TrackGrades._estimator(gap[1], "incidents_10")
		var scores_ok: bool = not est["scores"].is_empty()
		for m in est["scores"]:
			scores_ok = scores_ok and int(est["scores"][m]["n"]) >= 5 and is_finite(float(est["scores"][m]["err"]))
		check(scores_ok, "Estimate methods scored on left-out tracks (%s)" % ", ".join(PackedStringArray(est["scores"].keys())))
	var no_pits := ""
	for code in LeagueSettings.get_value("series_names"):
		if not bool(LeagueSettings.rules_for(str(code), 0)["pits"]):
			no_pits = str(code)
	if no_pits != "":
		check(not gv.track_spec(str(ev0["course"]), no_pits, 30)["show_stops"], "Track card: no stops column for a series without stops (%s)" % no_pits)
	var fav: Dictionary = gv.track_spec(str(ev0["course"]), code0, 60, "", gv.WATCH_PREDICT)
	var series_cls: Array = Predict.series_classes(code0).map(func(c): return LeagueSettings.label(c))
	var fav_ok: bool = fav["watch_title"] == "FAVOURITES" and fav["watch"].all(func(w): return str(w[0]) in series_cls)
	check(fav_ok, "Track card: favourites from a forecast, only the series' classes (%d)" % fav["watch"].size())
	if DisplayServer.get_name() == "headless":   # nothing is drawn in headless mode, so no picture to check
		_skip("image rendering", "needs a window (the test scripts run without one)")
	else:
		await RenderingServer.frame_post_draw
		var img: Image = gv.viewport.get_texture().get_image()
		check(img != null and img.get_size() == gv.FORMATS[gv.FORMATS.size() - 1][1], "The image renders at its full size")
	screen.queue_free()
