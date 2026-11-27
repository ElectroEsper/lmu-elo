extends Node
## Report builders. Register as an autoload named "Reports"
## (Project Settings > Globals > Autoload), after "Elo".
##
## Every report returns an Array of tables:
##   {"title": String, "note": String, "headers": Array, "rows": Array of Array,
##    "chart": {"series": [...], "x_max": float}}      # "chart" is optional
## Row cells are ints, floats or strings.

# League points for race finishing positions (P1, P2, ...). Edit to suit your series.
const CHART_TOP_N := 6   # drivers drawn on each rating-history chart

var chart_colors := [
	Color(0.31, 0.76, 0.97), Color(1.0, 0.72, 0.30), Color(0.51, 0.78, 0.52),
	Color(0.90, 0.45, 0.45), Color(0.73, 0.41, 0.78), Color(1.0, 0.95, 0.46),
]


# ---------- Helpers ----------
# Season shown by the season-aware reports (Standings, Consistency, Grid vs finish); "" = all.
var season := ""


func _in_season(ev: Dictionary) -> bool:
	return season == "" or Elo.season_of(ev) == season


func _season_note() -> String:
	return ("%s only. " % season) if season != "" else "All seasons together. "


# Columns that hold a driver name: shown tidied (Elo.pretty), the stored name stays as it is.
const NAME_COLS := ["Driver", "Finished ahead", "Beat", "Ahead"]


func _table(title: String, headers: Array, rows: Array, note := "") -> Dictionary:
	var cols := []
	for i in headers.size():
		if str(headers[i]) in NAME_COLS:
			cols.append(i)
	if not cols.is_empty():
		for r in rows:
			for i in cols:
				if i < r.size() and r[i] is String and r[i] != "":
					r[i] = Elo.pretty(r[i])
	return {"title": title, "note": note, "headers": headers, "rows": rows}


# True when a result's FinishStatus means the driver retired or was disqualified. Older LMU
# files leave many finishers as "None", so only an explicit DNF / DQ counts as not finishing.
func _retired(status: Variant) -> bool:
	var t := str(status).strip_edges().to_lower()
	return t.begins_with("dnf") or t == "dq" or t.begins_with("disq")


func _lap(t: float) -> String:
	if t <= 0.0:
		return "-"
	var m := int(t / 60.0)
	return "%d:%06.3f" % [m, t - m * 60.0]


# Class/session pairs rated in one event
func _event_boards(event_index: int) -> Array:
	var seen := {}
	for c in Elo.history[event_index]["changes"]:
		seen[c["cls"] + "|" + c["sess"]] = [c["cls"], c["sess"]]
	var out: Array = seen.values()
	out.sort_custom(func(a, b): return (a[0] + a[1]) < (b[0] + b[1]))
	return out


# Rating changes of one event for one class/session, in finishing order
func _event_rows(event_index: int, cls: String, sess: String) -> Array:
	var rows := []
	for c in Elo.history[event_index]["changes"]:
		if c["cls"] == cls and c["sess"] == sess:
			rows.append(c)
	rows.sort_custom(func(a, b): return a["pos"] < b["pos"])
	return rows


# Stored stats of one event for one class/session: {driver: {...}} (empty if none)
func _stats_for(ev: Dictionary, sess: String, cls: String) -> Dictionary:
	var all: Dictionary = ev.get("stats", {})
	var by_class: Dictionary = all.get(sess, {})
	return by_class.get(cls, {})


func _rating_of(driver_name: String, cls: String, sess: String) -> int:
	var e: Dictionary = Elo.ratings.get("%s|%s|%s" % [driver_name, cls, sess], {})
	return roundi(e.get("r", Elo.START))


# ---------- 1. Biggest movers (per event) ----------
func movers(event_index: int) -> Array:
	var tables := []
	for board in _event_boards(event_index):
		var rows := []
		var gain_name := ""
		var gain := -1.0e9
		var drop_name := ""
		var drop := 1.0e9
		for c in _event_rows(event_index, board[0], board[1]):
			var delta: float = c["after"] - c["before"]
			rows.append([int(c["pos"]), c["driver"], roundi(c["before"]), roundi(c["after"]), roundi(delta)])
			if delta > gain:
				gain = delta
				gain_name = c["driver"]
			if delta < drop:
				drop = delta
				drop_name = c["driver"]
		rows.sort_custom(func(r1, r2): return r1[4] > r2[4])
		var note := ""
		if not rows.is_empty():
			note = "Biggest gain: %s %+d.  Biggest drop: %s %+d." % [
				Elo.pretty(gain_name), roundi(gain), Elo.pretty(drop_name), roundi(drop)]
		tables.append(_table("%s %s" % [board[0], board[1]],
			["Pos", "Driver", "Before", "After", "Change"], rows, note))
	return tables


# ---------- 2. Upsets (per event) ----------
# A duel is an upset when the driver who finished ahead had under 50% pre-event win chance.
func upsets(event_index: int) -> Array:
	var found := []
	for board in _event_boards(event_index):
		var rs := _event_rows(event_index, board[0], board[1])
		for i in rs.size():
			for j in range(i + 1, rs.size()):
				var ahead: Dictionary = rs[i]
				var behind: Dictionary = rs[j]
				var chance := 1.0 / (1.0 + pow(10.0, (behind["before"] - ahead["before"]) / 400.0))
				if chance < 0.5:
					found.append([
						ahead["driver"], behind["driver"], "%s %s" % [board[0], board[1]],
						roundi(ahead["before"]), roundi(behind["before"]),
						snappedf(chance * 100.0, 0.1)])
	found.sort_custom(func(r1, r2): return r1[5] < r2[5])
	var top := found.slice(0, mini(10, found.size()))
	var note := "Top 10 duels by how unlikely the result was, using ratings before the event."
	if found.is_empty():
		note = "No upsets in this event: everyone finished roughly as rated."
	return [_table("Upsets",
		["Finished ahead", "Beat", "Session", "Winner rating", "Loser rating", "Win chance %"],
		top, note)]


# ---------- 3. Event detail (per event) ----------
# Race: grid, places gained, gap, pace vs class best, pit stops, laps led, contacts, penalties.
# Quali: best lap and pace gap to pole.
func event_detail(event_index: int) -> Array:
	var ev: Dictionary = Elo.history[event_index]
	var tables := []
	for board in _event_boards(event_index):
		var rs := _event_rows(event_index, board[0], board[1])
		var st := _stats_for(ev, board[1], board[0])
		var title := "%s %s" % [board[0], board[1]]
		if board[1] == "race":
			tables.append(_race_detail(title, rs, st))
		else:
			tables.append(_quali_detail(title, rs, st))
	return tables


func _gap(s: Dictionary, win: Dictionary) -> String:
	if win.is_empty():
		return ""
	var behind := int(win["laps"]) - int(s["laps"])
	if behind > 0:
		return "+%d lap%s" % [behind, "" if behind == 1 else "s"]
	if s["time"] <= 0.0 or win["time"] <= 0.0:
		return ""
	return "%+.3f" % (s["time"] - win["time"])


func _race_detail(title: String, rs: Array, st: Dictionary) -> Dictionary:
	var headers := ["Pos", "Driver", "Grid", "+/-", "Laps", "Gap", "Best lap", "Pace %",
		"Pits", "Led", "Contacts", "Env", "Pens", "Status"]
	var rows := []
	var win: Dictionary = {}
	if not rs.is_empty():
		win = st.get(rs[0]["driver"], {})
	var class_best := 0.0
	for driver_name in st:
		var b: float = st[driver_name]["best"]
		if b > 0.0 and (class_best == 0.0 or b < class_best):
			class_best = b
	for c in rs:
		var pos := int(c["pos"])
		var s: Dictionary = st.get(c["driver"], {})
		if s.is_empty():
			rows.append([pos, c["driver"], "", "", "", "", "", "", "", "", "", "", "", ""])
			continue
		var finished: bool = not _retired(s["status"])
		var pace: Variant = ""
		if s["best"] > 0.0 and class_best > 0.0:
			pace = snappedf((s["best"] / class_best - 1.0) * 100.0, 0.01)
		rows.append([
			pos, c["driver"], int(s["grid"]), int(s["grid"]) - pos, int(s["laps"]),
			"" if pos == 1 else _gap(s, win), _lap(s["best"]), pace,
			int(s["pits"]), int(s["led"]), int(s["inc"]), int(s["env"]), int(s["pens"]),
			"" if finished else s["status"]])
	var note := "+/- = places gained from the grid. Laps led and Pace % are within the class. " \
		+ "Contacts = car-to-car incidents, Env = hits with objects, Pens = in-race penalties."
	if st.is_empty():
		note = "No stats stored for this event. Drop its XML file on the Review screen to attach them."
	return _table(title, headers, rows, note)


func _quali_detail(title: String, rs: Array, st: Dictionary) -> Dictionary:
	var headers := ["Pos", "Driver", "Best lap", "Gap (s)", "Pace %"]
	var rows := []
	var pole := 0.0
	if not rs.is_empty():
		var ps: Dictionary = st.get(rs[0]["driver"], {})
		pole = ps.get("best", 0.0)
	for c in rs:
		var pos := int(c["pos"])
		var s: Dictionary = st.get(c["driver"], {})
		var gap: Variant = ""
		var pace: Variant = ""
		if not s.is_empty() and s["best"] > 0.0 and pole > 0.0:
			gap = snappedf(s["best"] - pole, 0.001)
			pace = snappedf((s["best"] / pole - 1.0) * 100.0, 0.01)
		rows.append([pos, c["driver"], _lap(s.get("best", 0.0)), gap, pace])
	var note := "Pace % is the gap to pole in percent."
	if st.is_empty():
		note = "No stats stored for this event. Drop its XML file on the Review screen to attach them."
	return _table(title, headers, rows, note)


# ---------- 4. Rating history (chart per class/session) ----------
func rating_history() -> Array:
	var tables := []
	var n_events := Elo.history.size()
	var full := Elo.full_events()   # history entry -> full-event number (quali + race share one)
	var n_full: int = (full.back() + 1) if not full.is_empty() else 0
	for board in Elo.boards():
		var pts := {}           # driver -> [[event index, rating after], ...]
		var first_before := {}  # driver -> rating before their first event
		for i in n_events:
			for c in Elo.history[i]["changes"]:
				if c["cls"] == board[0] and c["sess"] == board[1]:
					var d: String = c["driver"]
					if not pts.has(d):
						pts[d] = []
						first_before[d] = c["before"]
					pts[d].append([full[i], c["after"]])
		var names := pts.keys()
		names.sort_custom(func(n1, n2): return pts[n1].back()[1] > pts[n2].back()[1])

		var series := []
		for k in mini(CHART_TOP_N, names.size()):
			series.append({
				"name": Elo.pretty(str(names[k])),
				"color": chart_colors[k % chart_colors.size()],
				"points": pts[names[k]],
			})
		var rows := []
		for d in names:
			var latest: float = pts[d].back()[1]
			var peak := -1.0e9
			for pt in pts[d]:
				peak = maxf(peak, pt[1])
			rows.append([d, roundi(first_before[d]), roundi(latest),
				roundi(latest - first_before[d]), roundi(peak), pts[d].size()])
		var t := _table("%s %s" % [board[0], board[1]],
			["Driver", "Start", "Now", "Change", "Peak", "Events"], rows,
			"Chart: top %d drivers by current rating. Horizontal axis = event number; the qualifying and race of the same event share one step." % CHART_TOP_N)
		t["chart"] = {"series": series, "x_max": float(maxi(n_full - 1, 1))}
		tables.append(t)
	return tables


# ---------- 5. Race vs quali ----------
func race_vs_quali() -> Array:
	var by_class := {}   # class -> driver -> {"race": r, "quali": r}
	for k in Elo.ratings:
		var parts: PackedStringArray = k.rsplit("|", true, 2)
		if not by_class.has(parts[1]):
			by_class[parts[1]] = {}
		if not by_class[parts[1]].has(parts[0]):
			by_class[parts[1]][parts[0]] = {}
		by_class[parts[1]][parts[0]][parts[2]] = Elo.ratings[k]["r"]
	var tables := []
	var classes := by_class.keys()
	classes.sort()
	for cls in classes:
		var rows := []
		for driver_name in by_class[cls]:
			var e: Dictionary = by_class[cls][driver_name]
			if e.has("race") and e.has("quali"):
				rows.append([driver_name, roundi(e["race"]), roundi(e["quali"]),
					roundi(e["race"] - e["quali"])])
		rows.sort_custom(func(r1, r2): return r1[3] > r2[3])
		tables.append(_table(str(cls), ["Driver", "Race", "Quali", "Race - Quali"], rows,
			"Positive: better racer than qualifier. Negative: stronger over one lap."))
	return tables


# ---------- 6. Consistency (race) ----------
func consistency() -> Array:
	var data := {}   # class -> driver -> {"pos": [...], "dnf": int}
	var missing := 0
	for ev in Elo.history:
		if not _in_season(ev):
			continue
		var has_stats: bool = not ev.get("stats", {}).is_empty()
		if not has_stats:
			missing += 1
		for c in ev["changes"]:
			if c["sess"] != "race":
				continue
			var cls: String = c["cls"]
			var d: String = c["driver"]
			if not data.has(cls):
				data[cls] = {}
			if not data[cls].has(d):
				data[cls][d] = {"pos": [], "dnf": 0}
			data[cls][d]["pos"].append(int(c["pos"]))
			var s: Dictionary = _stats_for(ev, "race", cls).get(d, {})
			if not s.is_empty() and _retired(s["status"]):
				data[cls][d]["dnf"] += 1
	var tables := []
	var classes := data.keys()
	classes.sort()
	for cls in classes:
		var rows := []
		for d in data[cls]:
			var ps: Array = data[cls][d]["pos"]
			var n := ps.size()
			var total := 0.0
			for p in ps:
				total += p
			var mean := total / n
			var sq := 0.0
			for p in ps:
				sq += (p - mean) * (p - mean)
			var wins := 0
			var podiums := 0
			for p in ps:
				if p == 1:
					wins += 1
				if p <= 3:
					podiums += 1
			var dnfs: int = data[cls][d]["dnf"]
			rows.append([d, n, wins, podiums, snappedf(mean, 0.1), snappedf(sqrt(sq / n), 0.1),
				ps.min(), ps.max(), dnfs, snappedf(100.0 * dnfs / n, 0.1)])
		rows.sort_custom(func(r1, r2): return r1[4] < r2[4])
		var note := "Std dev = how much finishing positions vary (lower = more consistent)."
		if missing > 0:
			note += " %d event(s) have no stats, so DNFs there are not counted." % missing
		tables.append(_table(str(cls),
			["Driver", "Races", "Wins", "Podiums", "Avg finish", "Std dev", "Best", "Worst", "DNFs", "DNF %"],
			rows, _season_note() + note))
	return tables


# ---------- 7. Grid vs finish (race) ----------
func grid_vs_finish() -> Array:
	var data := {}   # class -> driver -> {"grid": [...], "pos": [...]}
	var skipped := 0
	for ev in Elo.history:
		if not _in_season(ev):
			continue
		for c in ev["changes"]:
			if c["sess"] != "race":
				continue
			var cls: String = c["cls"]
			var d: String = c["driver"]
			var s: Dictionary = _stats_for(ev, "race", cls).get(d, {})
			if s.is_empty() or int(s["grid"]) <= 0:
				skipped += 1
				continue
			if not data.has(cls):
				data[cls] = {}
			if not data[cls].has(d):
				data[cls][d] = {"grid": [], "pos": []}
			data[cls][d]["grid"].append(int(s["grid"]))
			data[cls][d]["pos"].append(int(c["pos"]))
	var tables := []
	var classes := data.keys()
	classes.sort()
	for cls in classes:
		var rows := []
		for d in data[cls]:
			var gs: Array = data[cls][d]["grid"]
			var ps: Array = data[cls][d]["pos"]
			var n := gs.size()
			var gain_total := 0.0
			var grid_total := 0.0
			var pos_total := 0.0
			var best_gain := -1000
			var worst_gain := 1000
			for i in n:
				var g: int = gs[i] - ps[i]
				gain_total += g
				grid_total += gs[i]
				pos_total += ps[i]
				best_gain = maxi(best_gain, g)
				worst_gain = mini(worst_gain, g)
			rows.append([d, n, snappedf(grid_total / n, 0.1), snappedf(pos_total / n, 0.1),
				snappedf(gain_total / n, 0.1), best_gain, worst_gain])
		rows.sort_custom(func(r1, r2): return r1[4] > r2[4])
		var note := "Places gained = grid position minus finishing position (positive = moved forward)."
		if skipped > 0:
			note += " %d result(s) skipped because the event has no stats." % skipped
		tables.append(_table(str(cls),
			["Driver", "Races", "Avg grid", "Avg finish", "Avg gained", "Best", "Worst"],
			rows, _season_note() + note))
	return tables


# ---------- 8. Rookies ----------
func rookies() -> Array:
	var tables := []
	for board in Elo.boards():
		var first := {}   # driver -> {"event": file, "before": rating}
		for ev in Elo.history:
			for c in ev["changes"]:
				if c["cls"] == board[0] and c["sess"] == board[1] and not first.has(c["driver"]):
					first[c["driver"]] = {"event": ev["file"], "before": c["before"]}
		var rows := []
		for r in Elo.leaderboard(board[0], board[1]):
			if r["d"] < Elo.SETTLED_DUELS:
				var f: Dictionary = first.get(r["name"], {})
				rows.append([r["name"], roundi(r["r"]), int(r["d"]),
					roundi(r["r"] - float(f.get("before", Elo.START))), f.get("event", "")])
		rows.sort_custom(func(r1, r2): return r1[3] > r2[3])
		var note := "Drivers whose rating is still settling (fewer than %d duels). Their ratings are provisional." % int(Elo.SETTLED_DUELS)
		if rows.is_empty():
			note = "Nobody is still settling in this class."
		tables.append(_table("%s %s" % [board[0], board[1]],
			["Driver", "Rating", "Duels", "Change since debut", "First event"], rows, note))
	return tables


# ---------- 9. Championship standings (race points) ----------
# ---------- Ranks (ranks.gd, Settings) ----------
func ranks() -> Array:
	var data := Ranks.all()
	var settle := int(LeagueSettings.get_value("rank_settle_duels"))
	var classes := data.keys()
	classes.sort()
	var tables := []
	for cls in classes:
		var rows := []
		for d in data[cls]:
			var rk := Ranks.of(d, cls)
			rows.append([0, d, rk["label"], roundi(rk["rating"]), rk["duels"], rk["since"] if rk["since"] != "" else "-", rk["color"],
				-1 if rk["inactive"] else rk["tier"]])
		# active ranked drivers first, best rank and rating first; inactive ones after them
		rows.sort_custom(func(a, b):
			if a[7] != b[7]:
				return a[7] > b[7]
			return a[3] > b[3])
		var colours := []
		for i in rows.size():
			rows[i][0] = i + 1
			colours.append(rows[i][6])
			rows[i] = rows[i].slice(0, 6)
		var basis: String = {"average": "average of race and quali rating", "race": "race rating", "quali": "quali rating"}.get(
			str(LeagueSettings.get_value("rank_basis")), "rating")
		var t := _table(str(cls), ["Pos", "Driver", "Rank", "Rating", "Duels", "Rank since"], rows,
			"Rating = %s. A driver is ranked after %d duels in the class, moves up on reaching a rank's minimum and only drops %d points below it. At risk = rating already below the rank's minimum, kept only by the drop-down margin. Inactive = no race in the class for %d days before the latest event; they keep their rank and are listed after the active drivers. Names, limits and colours: Settings." % [
				basis, settle, int(LeagueSettings.get_value("rank_buffer")), int(LeagueSettings.get_value("rank_inactive_days"))])
		t["cell_colors"] = {2: colours}
		tables.append(t)
	return tables


# ---------- Forecast record (forecasts saved on the Predict screen) ----------
func forecast_record() -> Array:
	var all := Predict.list_forecasts()
	if all.is_empty():
		return [_table("Forecast record", [], [], "No forecasts saved yet. On the Predict screen, run a forecast and press \"Save for the record\" before the race; it is scored here once the race's results are imported.")]
	var rows := []
	var colours := []
	var waiting := []
	var by_class := {}   # class -> [scores]
	# one forecast per race, class and kind (before quali / after quali / race only): the newest
	# made before the race counts (an earlier save for the same race was replaced, 1.1.10)
	var newest := {}
	var scored := {}
	for fc in all:   # oldest first
		var s0 := Predict.score_forecast(fc)
		scored[fc["file"]] = s0
		if not s0.is_empty():
			newest["%s|%s|%d" % [s0["event"], fc["class"], int(fc.get("mode", 0))]] = fc["file"]
	var superseded := 0
	for fc in all:
		var s: Dictionary = scored[fc["file"]]
		if not s.is_empty() and newest["%s|%s|%d" % [s["event"], fc["class"], int(fc.get("mode", 0))]] != fc["file"]:
			superseded += 1
			continue
		var made := Time.get_date_string_from_unix_time(int(fc["made_at"]))
		var mode: String = ["after quali", "before quali", "race only"][clampi(int(fc.get("mode", 0)), 0, 2)]
		if s.is_empty():
			waiting.append("%s %s (%s)" % [made, LeagueSettings.label(str(fc["class"])), str(fc.get("course", ""))])
			continue
		if not by_class.has(fc["class"]):
			by_class[fc["class"]] = []
		by_class[fc["class"]].append(s)
		var where := str(s["course"])
		if str(fc.get("course", "")) != "" and str(fc["course"]) != str(s["course"]):
			where += " (forecast for %s)" % fc["course"]
		rows.append([made, str(s["event"]).get_basename(), fc["class"], where, mode,
			"%s (%.0f%%, %s)" % [Elo.pretty(str(s["winner"])), 100.0 * float(s["winner_chance"]), _ord_pick(int(s["winner_rank"]))],
			"yes" if s["fav_won"] else "no (%s)" % Elo.pretty(str(s["fav"])), "%d / 3" % int(s["podium_hits"]),
			snappedf(float(s["pos_error"]), 0.1)])
		colours.append(UiTheme.driver_grade_color(5) if s["fav_won"] else null)
	var summary := []
	var totals := {"n": 0, "fav": 0, "hits": 0, "err": 0.0, "chance": 0.0}
	for cls in by_class:
		var n: int = by_class[cls].size()
		var fav := 0
		var hits := 0
		var err := 0.0
		var chance := 0.0
		for s in by_class[cls]:
			fav += 1 if s["fav_won"] else 0
			hits += int(s["podium_hits"])
			err += float(s["pos_error"])
			chance += float(s["winner_chance"])
		summary.append([cls, n, "%d of %d" % [fav, n], "%.1f / 3" % (float(hits) / n), snappedf(err / n, 0.1), "%.0f%%" % (100.0 * chance / n)])
		totals["n"] += n
		totals["fav"] += fav
		totals["hits"] += hits
		totals["err"] += err
		totals["chance"] += chance
	if by_class.size() > 1:
		var n2: int = totals["n"]
		summary.append(["All", n2, "%d of %d" % [totals["fav"], n2], "%.1f / 3" % (float(totals["hits"]) / n2),
			snappedf(totals["err"] / n2, 0.1), "%.0f%%" % (100.0 * totals["chance"] / n2)])
	var tables := []
	var note := "Each saved forecast is judged on the first race of its class imported within %d days after it was made. Favourite = the driver forecast to finish first. Podium = how many of the forecast top three finished on the podium. Position error = how far, on average, each driver finished from their expected place. Winner's chance = what the forecast gave the driver who won (a good forecast gives winners a fair chance, not always the top one)." % Predict.MATCH_DAYS
	if not waiting.is_empty():
		note += " Waiting for results: " + ", ".join(PackedStringArray(waiting)) + "."
	note += " Only the newest forecast for a race counts (per class, and per kind: before quali, after quali, race only)."
	if superseded > 0:
		note += " %d earlier save%s for the same race%s not counted." % [superseded, "" if superseded == 1 else "s", " is" if superseded == 1 else "s are"]
	if not summary.is_empty():
		tables.append(_table("Summary", ["Class", "Forecasts", "Favourite won", "Podium hits", "Position error", "Winner's chance"], summary, note))
		var t := _table("Forecasts", ["Made", "Race", "Class", "Track", "Forecast", "Winner (chance, forecast place)", "Favourite won", "Podium", "Position error"], rows,
			"Newest last. Green = the favourite won.")
		t["cell_colors"] = {6: colours}
		tables.append(t)
	else:
		tables.append(_table("Forecast record", [], [], note))
	return tables


func _ord_pick(n: int) -> String:
	return "forecast %s" % ordinal(n)


# ---------- Wet weather (wet_weather.gd) ----------
func wet_weather() -> Array:
	var tables := []
	var inf := WetWeather.info()
	for cls in WetWeather.classes():
		var all := WetWeather.all(cls)
		var rows := []
		for d in all:
			var e: Dictionary = all[d]
			rows.append([d, e["verdict"], "%+.2f%%" % float(e["effect"]), "%.2f%%" % float(e["se"]),
				"%+.2f%%" % float(e["raw"]), int(e["n_wet"]), int(e["n_dry"]), e])
		if rows.is_empty():
			continue
		# drivers with an estimate first (quickest in the wet to slowest), then those with too few wet sessions
		rows.sort_custom(func(a, b):
			var ea := int(a[7]["n_wet"]) >= WetWeather.MIN_WET
			var eb := int(b[7]["n_wet"]) >= WetWeather.MIN_WET
			if ea != eb:
				return ea
			return float(a[7]["effect"]) < float(b[7]["effect"]))
		var colours := []
		var tips := []
		for i in rows.size():
			var e: Dictionary = rows[i][7]
			colours.append(wet_colour(e))
			tips.append("Wet sessions:\n" + "\n".join(PackedStringArray(e["wet_sessions"])))
			rows[i] = rows[i].slice(0, 7)
		var t := _table(str(cls), ["Driver", "In the wet", "Estimate", "Uncertainty", "Raw gap", "Wet sessions", "Dry sessions"], rows,
			("Pace in wet sessions (at least half the laps on wet tyres) against the driver's own dry pace, race and quali together. Negative = quicker in the wet than usual. "
			+ "Raw gap = the plain difference; Estimate = the same pulled towards 0 until enough wet sessions back it up (true wet-weather differences between drivers in this league are about ±%.1f%% of lap time, so a 2%% raw gap from three races is mostly read as luck). "
			+ "Needs %d wet sessions and %d dry ones of the same kind. Hover the wet sessions for the list.") % [float(inf["tau"]), WetWeather.MIN_WET, WetWeather.MIN_DRY])
		t["cell_colors"] = {1: colours}
		t["cell_tips"] = {5: tips}
		tables.append(t)
	if tables.is_empty():
		tables.append(_table("Wet weather", [], [], "No wet sessions yet (sessions with at least half the laps on wet tyres)."))
	return tables


# Colour for a wet-weather verdict: green = quicker in the wet, red = slower, none = no call.
func wet_colour(e: Dictionary) -> Variant:
	var v := str(e.get("verdict", ""))
	if not v.contains("in the wet"):
		return null
	var quick := float(e["effect"]) < 0.0
	if v.begins_with("early sign"):
		return UiTheme.driver_grade_color(4 if quick else 2)
	return UiTheme.driver_grade_color(5 if quick else 1)


# Season recap (season_recap.gd), one table per championship: champion (or leader), the season
# in numbers, the awards. "All seasons" shows the latest season.
func season_recap() -> Array:
	var for_season := season
	if for_season == "":
		var all := Elo.seasons()
		if all.is_empty():
			return []
		for_season = str(all.back())
	var tables := []
	var keys := season_points(for_season).keys()
	keys.sort()
	for k in keys:
		var sr := SeasonRecap.build(for_season, str(k))
		if sr.is_empty():
			continue
		var rows := []
		var st: Array = sr["standings"]
		var final := bool(sr["final"])
		for i in mini(3, st.size()):
			rows.append(["Champion" if i == 0 and final else ("Leader" if i == 0 else "P%d" % (i + 1)), "%d points" % st[i]["points"],
				"%d wins, %d podiums" % [st[i]["wins"], st[i]["pod"]], Elo.pretty(str(st[i]["name"]))])
		var dec: Dictionary = sr["decided"]
		if not dec.is_empty():
			rows.append(["Title settled", "R%d" % dec["round"], "%d round%s to spare" % [dec["left"], "" if int(dec["left"]) == 1 else "s"],
				str(sr["rounds"][int(dec["round"]) - 1])])
		if not (sr["team"] as Dictionary).is_empty():
			rows.append(["Team champions" if final else "Leading team", "%d points" % sr["team"]["points"], " & ".join(PackedStringArray(
				(sr["team"]["members"] as Array).map(func(m): return Elo.pretty(str(m))))), sr["team"]["name"]])
		if not (sr.get("turning", {}) as Dictionary).is_empty():
			rows.append(["Turning point", "R%d" % sr["turning"]["round"], sr["turning"]["text"], ""])
		for n in sr["numbers"]:
			rows.append([str(n["label"]).capitalize(), n["value"], "", n["who"]])
		for a in sr["awards"]:
			rows.append([str(a["tag"]).capitalize(), "", a["text"], Elo.pretty(str(a["name"]))])
		tables.append(_table("%s recap" % k, ["Item", "Value", "Detail", "Who"], rows,
			"%s, %s. %s Awards need half the rounds raced; one award per driver where possible (the cleanest driver always gets theirs)." % [
				for_season, k, "Final." if final else "Season so far: %d of %d rounds." % [sr["done"], sr["total"]]]))
	return tables


func standings() -> Array:
	if season == "":
		return _standings_all_time()
	var tables := []
	var champs := season_points(season)
	var keys := champs.keys()
	keys.sort()
	for k in keys:
		var ch: Dictionary = champs[k]
		var rs: Dictionary = ch["rules"]
		var rows := []
		for d in ch["drivers"]:
			var e: Dictionary = ch["drivers"][d]
			rows.append([0, d, e["points"], e["dropped"], e["total"], e["wins"], e["pod"], e["races"],
				e["ballast"] if int(e["ballast"]) >= 0 else ""])
		rows.sort_custom(func(r1, r2): return standing_ahead(ch["drivers"][r1[1]], ch["drivers"][r2[1]], rs["tie"]))
		for i in rows.size():
			rows[i][0] = i + 1
		var drops := maxi(int(rs["drop_rounds"]), 0)
		var n_drop := LeagueRules.drops_for(rs, int(ch["rounds"]))
		var drop_txt := "No dropped rounds." if drops == 0 else (
			("Worst %d round%s of %d dropped (a missed round counts as 0 and goes first). Dropped = points not counted; Total = before dropping." % [n_drop, "" if n_drop == 1 else "s", ch["rounds"]]) if n_drop > 0 else
			("No rounds dropped yet: drops count once %d rounds are done (%d of the season so far)." % [int(rs["drop_after"]) + 1, ch["rounds"]]))
		if drops > 0 and ch["rounds"] <= drops:
			drop_txt = "Only %d round%s so far: nothing is dropped until there are more rounds than drops." % [ch["rounds"], "" if ch["rounds"] == 1 else "s"]
		tables.append(_table(str(k), ["Pos", "Driver", "Points", "Dropped", "Total", "Wins", "Podiums", "Races", "Ballast kg"], rows,
			"%s %s championship, rule set \"%s\" (Settings > Rules). %s %s %s Ballast kg: success ballast carried into the next race." % [
				season, ch["series"] if ch["series"] != "" else ch["cls"], rs["name"], drop_txt, rules_summary(rs, str(ch["cls"])), LeagueRules.tie_text(rs)]))
	return tables


# A rule set's scoring in one line: "Points for P1 onwards: 50-47-44... Pole +1. Round 6 x2."
static func rules_summary(rs: Dictionary, cls: String) -> String:
	var table: Array = LeagueRules._for_class(rs["class_points"], cls, rs["points"])
	var txt := "Points for P1 onwards: %s." % "-".join(PackedStringArray(table.map(func(p): return str(p))))
	var extra := PackedStringArray()
	if not (rs["quali_points"] as Array).is_empty():
		extra.append("qualifying %s" % "-".join(PackedStringArray((rs["quali_points"] as Array).map(func(p): return str(p)))))
	for pair in [["pole", "pole"], ["fastest", "fastest lap"], ["led", "leading a lap"], ["most_led", "most laps led"], ["finish", "finishing"]]:
		if int(rs["bonus"][pair[0]]) != 0:
			extra.append("%s %+d" % [pair[1], int(rs["bonus"][pair[0]])])
	for r in rs["round_x"]:
		if float(rs["round_x"][r]) != 1.0:
			extra.append("round %s x%s" % [r, String.num(float(rs["round_x"][r]))])
	if not extra.is_empty():
		txt += " Also: " + ", ".join(extra) + "."
	if not bool(rs["dnf_scores"]):
		txt += " A retirement scores nothing."
	if int(rs["min_pct"]) > 0:
		txt += " Scoring needs %d%% of the winner's laps." % int(rs["min_pct"])
	return txt


# Season championships: {"<series> <class>": {"series", "cls", "rounds", "rules" (its rule set,
#   Settings > Rules), "drivers": {name: {"points" (after dropping), "dropped", "total", "wins",
#   "pod", "p2", "p3", "places": {"1": n, "2": n...}, "poles", "dnfs", "races", "by_round",
#   "ballast"}}}}
# Each series is its own championship, scored under the rule set it ran under that season: points
# per class finish (with bonus points, qualifying points and a round's multiplier), who scores, and
# dropped rounds. A round is a race event of that series and class in the season; a driver's missed
# rounds count as 0, and their worst rounds are dropped once the rules say so.
func season_points(for_season: String) -> Dictionary:
	var champs := {}
	var quali_pts := {}   # champ key -> {driver: points}, waiting for that championship's next race
	for ev in Elo.history:
		if Elo.season_of(ev) != for_season:
			continue
		var series := Elo.series_of(ev)
		var rs := LeagueRules.for_season(for_season, series)
		var round_seen := {}
		for c in ev["changes"]:   # qualifying first: poles (a tie-break), pole bonus, qualifying points
			if c["sess"] != "quali":
				continue
			var kq := ("%s %s" % [series, c["cls"]]).strip_edges()
			if not champs.has(kq):
				champs[kq] = {"series": series, "cls": c["cls"], "rounds": 0, "results": {}, "poles": {}, "rules": rs}
			var qp := LeagueRules.quali_points(rs, int(c["pos"]))
			if int(c["pos"]) == 1:
				champs[kq]["poles"][str(c["driver"])] = int(champs[kq]["poles"].get(str(c["driver"]), 0)) + 1
				qp += int(rs["bonus"]["pole"])
			if qp > 0:
				if not quali_pts.has(kq):
					quali_pts[kq] = {}
				quali_pts[kq][str(c["driver"])] = qp
		var race_stats: Dictionary = ev.get("stats", {}).get("race", {})
		var class_info := {}   # class -> {"laps": winner's laps, "fastest": driver, "most_led": laps}
		for cls in race_stats:
			var info := {"laps": 0, "fastest": "", "best": INF, "most_led": 0}
			for d in race_stats[cls]:
				var st: Dictionary = race_stats[cls][d]
				if str(st.get("status", "")) == "DQ":
					continue
				info["laps"] = maxi(int(info["laps"]), int(st.get("laps", 0)))
				info["most_led"] = maxi(int(info["most_led"]), int(st.get("led", 0)))
				if float(st.get("best", 0.0)) > 0.0 and float(st["best"]) < float(info["best"]):
					info["best"] = float(st["best"])
					info["fastest"] = str(d)
			class_info[cls] = info
		for c in ev["changes"]:
			if c["sess"] != "race":
				continue
			var k := ("%s %s" % [series, c["cls"]]).strip_edges()
			if not champs.has(k):
				champs[k] = {"series": series, "cls": c["cls"], "rounds": 0, "results": {}, "poles": {}, "rules": rs}
			var ch: Dictionary = champs[k]
			ch["rules"] = rs
			if not round_seen.has(k):
				round_seen[k] = true
				ch["rounds"] += 1
			var d: String = c["driver"]
			if not ch["results"].has(d):
				ch["results"][d] = []
			var p := int(c["pos"])
			var st: Dictionary = race_stats.get(c["cls"], {}).get(d, {})
			var info: Dictionary = class_info.get(c["cls"], {})
			var status := str(st.get("status", ""))
			var retired := Elo._retired_status(status)
			# disqualified after the race (Penalties page): classified last but scores nothing, like a
			# no-start (zero-lap drivers and DQs in the result file never reach the results at all)
			var dq := status == "DQ"
			var laps := int(st.get("laps", 0)) if st.has("laps") else int(info.get("laps", 0))
			var scores := not dq and laps >= int(rs["min_laps"]) and (not retired or bool(rs["dnf_scores"])) \
				and (int(rs["min_pct"]) <= 0 or laps * 100 >= int(rs["min_pct"]) * int(info.get("laps", 0)))
			var pts := LeagueRules.finish_points(rs, str(c["cls"]), p) if scores else 0
			if not dq:
				var bonus: Dictionary = rs["bonus"]
				if str(info.get("fastest", "")) == d:
					pts += int(bonus["fastest"])
				if int(st.get("led", 0)) > 0:
					pts += int(bonus["led"])
					if int(st["led"]) == int(info.get("most_led", 0)):
						pts += int(bonus["most_led"])
				if not retired and status.to_lower().begins_with("finished"):
					pts += int(bonus["finish"])
				pts += int(quali_pts.get(k, {}).get(d, 0))
			pts = int(round(pts * LeagueRules.round_factor(rs, int(ch["rounds"]))))
			ch["results"][d].append({"pts": pts, "pos": p, "round": int(ch["rounds"]) - 1, "dnf": retired or dq})
		for k in round_seen:   # qualifying points go to that championship's race only
			quali_pts.erase(k)
	for k in champs:
		var ch: Dictionary = champs[k]
		var rs: Dictionary = ch["rules"]
		var sb := SuccessBallast.season(for_season, str(ch["series"]))
		var has_ballast := not LeagueRules.ballast_class(rs, str(ch["cls"])).is_empty()
		var drivers := {}
		for d in ch["results"]:
			var res: Array = ch["results"][d]
			var pts := []
			var places := {}
			var dnfs := 0
			for r in res:
				pts.append(r["pts"])
				places[str(r["pos"])] = int(places.get(str(r["pos"]), 0)) + 1
				dnfs += 1 if r["dnf"] else 0
			while pts.size() < ch["rounds"]:
				pts.append(0)   # missed rounds
			pts.sort()
			var total := 0
			for p in pts:
				total += p
			var dropped := 0
			var n_drop := LeagueRules.drops_for(rs, int(ch["rounds"]))   # none in the first rounds of a season
			if n_drop > 0:
				for i in mini(n_drop, pts.size()):
					dropped += pts[i]
			# per round, in order: points and place (0 = did not race)
			var by_round := []
			for i in ch["rounds"]:
				by_round.append({"pts": 0, "pos": 0})
			for r in res:
				by_round[int(r["round"])] = {"pts": r["pts"], "pos": r["pos"]}
			drivers[d] = {"points": total - dropped, "dropped": dropped, "total": total,
				"wins": int(places.get("1", 0)), "pod": int(places.get("1", 0)) + int(places.get("2", 0)) + int(places.get("3", 0)),
				"p2": int(places.get("2", 0)), "p3": int(places.get("3", 0)), "places": places, "dnfs": dnfs,
				"poles": int(ch["poles"].get(d, 0)), "races": res.size(), "by_round": by_round,
				"ballast": int(sb.get(d, {}).get("kg", 0)) if has_ballast else -1}   # kg into the next race; -1 = class has none
		ch["drivers"] = drivers
		ch.erase("results")
		ch.erase("poles")
	# a championship of qualifying only (no race yet) is not one
	for k in champs.keys():
		if int(champs[k]["rounds"]) == 0:
			champs.erase(k)
	return champs


# Standings order: more points; level on points, a rule set's countback (LeagueRules.ahead).
# tie: the rule set's "tie" order (the default is the OOFS one: wins, 2nds, 3rds, poles).
static func standing_ahead(a: Dictionary, b: Dictionary, tie: Array = ["wins", "p2", "p3", "poles"]) -> bool:
	return LeagueRules.ahead(a, b, tie)


# Team championships of a season, from Settings > Teams: {"<series> <class>": {"series", "cls",
# "rounds", "teams": {team: {"points", "dropped", "wins", "pod", "drivers": [{"name", "points"}]}}}}.
# A team scores the sum of its drivers' championship points, each after their own dropped rounds;
# or, when its rule set says so ("team_best"), the best N drivers' points each round, then drops.
func team_points(for_season: String) -> Dictionary:
	var champs := season_points(for_season)
	var season_n := int(for_season.trim_prefix("Season "))
	var out := {}
	for t in LeagueSettings.get_value("teams"):
		if not (t is Dictionary) or int(t.get("season", 0)) != season_n:
			continue
		var key := ("%s %s" % [LeagueSettings.series_name(str(t.get("series", ""))), str(t.get("cls", ""))]).strip_edges()
		var ch: Dictionary = champs.get(key, {})
		var rs: Dictionary = ch.get("rules", LeagueRules.for_season(for_season, LeagueSettings.series_name(str(t.get("series", "")))))
		if not out.has(key):
			out[key] = {"series": ch.get("series", ""), "cls": t.get("cls", ""), "rounds": int(ch.get("rounds", 0)), "teams": {}, "rules": rs}
		var e := {"points": 0, "dropped": 0, "wins": 0, "pod": 0, "p2": 0, "p3": 0, "poles": 0, "dnfs": 0, "races": 0,
			"places": {}, "drivers": []}
		var members := []
		for d in t.get("drivers", []):
			if str(d) == "":
				continue
			var de: Dictionary = ch.get("drivers", {}).get(str(d), {})
			members.append(de)
			e["points"] += int(de.get("points", 0))
			e["dropped"] += int(de.get("dropped", 0))
			for f in ["wins", "pod", "p2", "p3", "poles", "dnfs", "races"]:
				e[f] += int(de.get(f, 0))
			for pl in de.get("places", {}):
				e["places"][pl] = int(e["places"].get(pl, 0)) + int(de["places"][pl])
			e["drivers"].append({"name": str(d), "points": int(de.get("points", 0))})
		var best_n := int(rs["team_best"])
		if best_n > 0:   # each round, the best N of the team's drivers count; then the rule set's drops
			var per_round := []
			for i in int(ch.get("rounds", 0)):
				var pts := members.map(func(de): return int(de.get("by_round", [])[i]["pts"]) if i < (de.get("by_round", []) as Array).size() else 0)
				pts.sort()
				pts.reverse()
				var sum := 0
				for j in mini(best_n, pts.size()):
					sum += int(pts[j])
				per_round.append(sum)
			var total := 0
			for v in per_round:
				total += int(v)
			per_round.sort()
			var dropped := 0
			for i in mini(LeagueRules.drops_for(rs, int(ch.get("rounds", 0))), per_round.size()):
				dropped += int(per_round[i])
			e["points"] = total - dropped
			e["dropped"] = dropped
		out[key]["teams"][str(t.get("name", "Team"))] = e
	return out


# All seasons together: plain sum, no dropped rounds (those belong to a single season).
func _standings_all_time() -> Array:
	var data := {}   # class -> driver -> {"pts", "wins", "pod", "n"}
	for ev in Elo.history:
		var rs := LeagueRules.for_season(Elo.season_of(ev), Elo.series_of(ev))   # the points of its own rules
		for c in ev["changes"]:
			if c["sess"] != "race":
				continue
			var cls: String = c["cls"]
			var d: String = c["driver"]
			if not data.has(cls):
				data[cls] = {}
			if not data[cls].has(d):
				data[cls][d] = {"pts": 0, "wins": 0, "pod": 0, "n": 0}
			var e: Dictionary = data[cls][d]
			var p := int(c["pos"])
			e["n"] += 1
			e["pts"] += LeagueRules.finish_points(rs, cls, p)
			if p == 1:
				e["wins"] += 1
			if p <= 3:
				e["pod"] += 1
	var tables := []
	var classes := data.keys()
	classes.sort()
	for cls in classes:
		var rows := []
		for d in data[cls]:
			var e: Dictionary = data[cls][d]
			rows.append([0, d, e["pts"], e["wins"], e["pod"], e["n"]])
		rows.sort_custom(func(r1, r2):
			if r1[2] != r2[2]:
				return r1[2] > r2[2]
			return r1[3] > r2[3])
		for i in rows.size():
			rows[i][0] = i + 1
		tables.append(_table(str(cls), ["Pos", "Driver", "Points", "Wins", "Podiums", "Races"], rows,
			"All seasons and series together, every race counted at the finishing points of its own rules (no dropped rounds, bonus points or multipliers). Pick a season for the championship standings."))
	return tables


# ---------- 10. Head to head ----------
func head_to_head(cls: String, sess: String, a: String, b: String) -> Array:
	if a == "" or b == "" or a == b:
		return [_table("Head to head", ["Event", "A", "B", "Ahead"], [], "Pick two different drivers.")]
	var pa_name := Elo.pretty(a)
	var pb_name := Elo.pretty(b)
	var rows := []
	var a_wins := 0
	var b_wins := 0
	for ev in Elo.history:
		var pa := 0
		var pb := 0
		for c in ev["changes"]:
			if c["cls"] == cls and c["sess"] == sess:
				if c["driver"] == a:
					pa = int(c["pos"])
				elif c["driver"] == b:
					pb = int(c["pos"])
		if pa > 0 and pb > 0:
			var ahead := a if pa < pb else b
			if pa < pb:
				a_wins += 1
			else:
				b_wins += 1
			rows.append([ev["file"], pa, pb, ahead])
	var note := "%s %d - %d %s over %d shared %s sessions.  Ratings now: %s %d, %s %d." % [
		pa_name, a_wins, b_wins, pb_name, rows.size(), sess,
		pa_name, _rating_of(a, cls, sess), pb_name, _rating_of(b, cls, sess)]
	if rows.is_empty():
		note = "These two have not been rated in the same %s %s session yet." % [cls, sess]
	return [_table("%s vs %s" % [pa_name, pb_name], ["Event", "%s pos" % pa_name, "%s pos" % pb_name, "Ahead"], rows, note)]


# ---------- 11. Driver profile ----------
# Every rated session of one driver, in date order, with that session's stored stats.
func _driver_rows(driver_name: String) -> Array:
	var out := []
	for i in Elo.history.size():
		var ev: Dictionary = Elo.history[i]
		for c in ev["changes"]:
			if c["driver"] == driver_name:
				out.append({
					"idx": i, "event": ev["file"], "cls": c["cls"], "sess": c["sess"],
					"pos": int(c["pos"]), "of": int(c["of"]),
					"before": c["before"], "after": c["after"],
					"stats": _stats_for(ev, c["sess"], c["cls"]).get(driver_name, {}),
				})
	return out


func _int_or_blank(s: Dictionary, key: String) -> Variant:
	if s.is_empty():
		return ""
	return int(s.get(key, 0))


# Returns tables: Overview, Ratings, Race record, Quali record, Results, Rating history.
# Tables without rows are left out.
func driver_profile(driver_name: String) -> Array:
	var rows := _driver_rows(driver_name)
	if rows.is_empty():
		return [_table("Profile", ["Stat", "Value"], [], "No results found for this driver.")]
	var tables := _profile_grades(driver_name, rows)
	tables.append_array(_profile_form(driver_name, rows))
	tables.append_array([
		_profile_overview(driver_name, rows),
		_profile_seasons(rows),
		_profile_ratings(driver_name, rows),
		_profile_race(rows),
		_profile_quali(rows),
	])
	tables.append_array(_profile_track_fit(driver_name, rows))
	tables.append(_profile_results(rows))
	tables.append(_profile_chart(rows))
	var out := []
	for t in tables:
		if not t["rows"].is_empty():
			out.append(t)
	return out


# ---------- Licence points (Settings > Penalties & licence; licence.gd) ----------
## Every driver with licence points: points now, the threshold reached, what comes next, bans
## served, and every penalty with points. Never changes any result.
func licence_points() -> Array:
	if not Licence.on():
		return [_table("Licence points", ["Note"], [["Licence points are off. Turn them on in Settings > Penalties & licence."]])]
	var c: Dictionary = Licence.cfg()
	var per_series: bool = c["scope"] == "series"
	var rows := []
	for r in Licence.report_rows():
		var row := [r["driver"]]
		if per_series:
			row.append(LeagueSettings.series_name(str(r["series"])))
		row.append_array([r["shown"], r["total"], r["level"] if r["level"] != "" else "-", r["next"], r["served"]])
		rows.append(row)
	var heads := ["Driver"] + (["Series"] if per_series else []) + [("Points left" if c["mode"] == "lose" else "Points"), "Points ever given", "Reached", "Next", "Bans served"]
	var exp: String = {"races": "after %d races the driver started" % int(c["n"]), "days": "after %d days" % int(c["n"]),
		"season": "at the end of the season", "never": "never"}[c["expire"]]
	var ths := PackedStringArray()
	for t in c["thresholds"]:
		ths.append("%s at %d" % [t["name"], int(t["at"])])
	var out := [_table("Licence points", heads, rows, "Points %s, kept %s; they expire %s. Thresholds: %s.%s Licence points never change ratings, standings or results." % [
		"lost from %d" % int(c["start"]) if c["mode"] == "lose" else "collected from 0", "per series" if per_series else "for the whole league", exp,
		", ".join(ths) if not ths.is_empty() else "none", " A race ban clears the points once served." if c["ban_clears"] else ""])]
	var prow := []
	var ledger := Elo.penalty_ledger()
	for h in Elo.history:
		var file := str(h["file"])
		for p in ledger.get(file, {}).get("penalties", []):
			if Licence.lp(p) > 0:
				prow.append([file.get_basename(), Time.get_date_string_from_unix_time(int(h.get("time", 0))), str(p["driver"]),
					LeagueSettings.label(str(p["cls"])), str(p.get("kind", "")), Licence.lp(p), str(p.get("reason", ""))])
	prow.reverse()
	out.append(_table("Penalties with licence points", ["Race", "Date", "Driver", "Class", "Type", "Points", "Reason"], prow))
	return out


# ---------- Car balance: each car's race pace with its drivers' own level taken out ----------

const BALANCE_MIN_TRACK := 3   # entries of a car at a track before it is listed there

## Per class: every car's race pace against the class median, as raced (its drivers included) and
## with the drivers' own level taken out (each race = car + driver + luck, solved together, as for
## the fuel and tyre grades), so the admins can tell a strong car from a car with strong drivers.
## Season filter applies. A second table per class: where a car ran clearly above or below its own
## level, track by track (a small effect, about 0.2% in GT3, and only partly repeating).
func car_balance() -> Array:
	var tables := []
	for cls in Profiles.classes():
		var b := CarBalance.compute(str(cls), season)
		if b["cars"].size() < 2:
			continue
		var rows := []
		for c in b["cars"]:
			rows.append([c["name"], c["n"], c["drivers"], "%+.2f%%" % c["raw"], "%+.2f%%" % c["eff"], "%+.2f%%" % c["drv"], c["word"]])
		tables.append(_table("Car balance (%s)" % LeagueSettings.label(str(cls)),
			["Car", "Entries", "Drivers", "As raced", "Car itself", "Its drivers", "Reading"], rows,
			_season_note() + "League races only. Race pace against the average entry of the class, in percent, negative = quicker, without success ballast. As raced = the car's average with whoever drove it. Car itself = the same with each driver's own level taken out (worked out from every driver who raced more than one car, and every car with more than one driver); Its drivers = the difference, how much of the car's showing came from its drivers. Cars with few entries are pulled towards level. Reading: quicker / slower car = at least twice its uncertainty away from level."))
		var trows := []
		for t in CarBalance.by_track(str(cls), season, b, BALANCE_MIN_TRACK):
			trows.append([t["course"], t["name"], t["n"], "%+.2f%%" % t["d"], "stronger here" if float(t["d"]) < 0.0 else "weaker here"])
		if not trows.is_empty():
			tables.append(_table("Car by track (%s)" % LeagueSettings.label(str(cls)),
				["Track", "Car", "Entries here", "Vs its usual level", "Reading"], trows,
				_season_note() + "Tracks where a car ran clearly above or below its own usual level, drivers taken out (at least %d entries there, and at least twice the uncertainty). Track-specific car effects in the league are small (about 0.2%% in GT3) and only partly repeat from one visit to the next: read these as what happened, not as a rule." % BALANCE_MIN_TRACK))
	return tables


# ---------- Current form: the last races against the driver's own average (Profiles.form) ----------

func _profile_form(driver_name: String, rows: Array) -> Array:
	var classes := {}
	for r in rows:
		classes[r["cls"]] = true
	var cls_list := classes.keys()
	cls_list.sort()
	var frows := []
	for cls in cls_list:
		var f := Profiles.form(Elo.resolve(driver_name), str(cls))
		if f.is_empty():
			continue
		var v := float(f["value"])
		var word := "about usual"
		if v <= -0.15:
			word = "quicker than usual"
		elif v >= 0.15:
			word = "slower than usual"
		frows.append([cls, "%+.2f%%" % v, word, "%+.2f%%" % float(f["recent"]), "%+.2f%%" % float(f["career"]), int(f["n"])])
	if frows.is_empty():
		return []
	return [_table("Current form", ["Class", "Form", "Reading", "Last %d races" % Profiles.FORM_RACES, "All races", "Races"], frows,
		"Race pace over the last %d races against the driver's own average, both against the class median and without success ballast (negative = quicker). Shown from %d races in a class. The forecast carries half of it into the next race: the rest is usually luck." % [Profiles.FORM_RACES, Profiles.FORM_MIN])]


# ---------- Grades: 1 to 5 against the class, at a glance (driver_grades.gd) ----------

func _profile_grades(driver_name: String, rows: Array) -> Array:
	var classes := {}
	for r in rows:
		classes[r["cls"]] = true
	var cls_list := classes.keys()
	cls_list.sort()
	# one table for all classes; classes where nothing is graded yet are left out
	var per_class := []
	for cls in cls_list:
		var gs := DriverGrades.driver(driver_name, cls)
		var any := false
		for g in gs:
			if g["grade"] > 0:
				any = true
		if any:
			per_class.append([cls, gs])
	if per_class.is_empty():
		return []
	var multi := per_class.size() > 1
	var grows := []
	var tips := []
	for pc in per_class:
		for g in pc[1]:
			var place := "-"
			if g["rank"] > 0:
				place = "%s of %d" % [DriverGrades.ordinal(g["rank"]), g["of"]]
			elif g["of"] > 0:
				place = "needs %d sessions" % DriverGrades.min_sessions()
			var grade := "%d / 5" % g["grade"] if g["grade"] > 0 else "-"
			var row := [g["name"], grade, place, g["value"]]
			if multi:
				row.push_front(pc[0])
			grows.append(row)
			tips.append(g["tip"])
	var headers := ["Characteristic", "Grade", "Place in class", "Value"]
	if multi:
		headers.push_front("Class")
	var t := _table("Grades", headers, grows,
		"How this driver compares with the other drivers of the class: 5 = best fifth, 1 = bottom fifth (Finishing uses a fixed scale). Only drivers with %d+ sessions are graded, and few-race drivers are pulled toward the field, so early grades are cautious. Hover a characteristic for what it measures." % DriverGrades.min_sessions())
	t["grade_col"] = 2 if multi else 1
	t["cell_tips"] = {(1 if multi else 0): tips}
	return [t]


# ---------- Track fit: pace vs the character of the track (driver_track_fit.gd) ----------

func _profile_track_fit(driver_name: String, rows: Array) -> Array:
	var classes := {}
	for r in rows:
		classes[r["cls"]] = true
	var cls_list := classes.keys()
	cls_list.sort()
	var summaries := []
	var tracks := []
	var tendencies := []
	for cls in cls_list:
		var f := DriverTrackFit.fit(driver_name, cls)
		if f["tracks"].is_empty():
			continue
		summaries.append([cls, _track_fit_summary(f, "")])
		var trows := []
		for t in f["tracks"]:
			trows.append([t["course"], t["races"], _vs_own(t["race_y"]), t["quali"], _vs_own(t["quali_y"]),
				t["flag"] if t["flag"] != "" else "-", t["standout"] if t["standout"] != "" else "-"])
		tracks.append([cls, _table("Tracks",
			["Track", "Races", "Race pace", "Qualis", "Quali pace", "Stands out", "Track's stand-out grades"], trows,
			"Pace at each track compared with this driver's OWN average (league races only, best first). A fast driver is not quicker everywhere by this measure: it shows where they are stronger or weaker than usual. Stands out = race and quali together are at least %.0f times their uncertainty away from the driver's average, and still clearly so without the single most extreme session (so one wrecked race cannot decide it); other gaps are within normal variation. Stand-out grades are the track's 4s, 5s and 1s for the class (see Profiles > Layout > Grades)." %
				DriverTrackFit.STANDOUT)])
		# only confident tendencies are shown: early signs are wrong too often (about 1 driver in 5
		# with no real tendency gets one per characteristic, and replaying past races they made the
		# forecast worse); they stay in the data (DriverTrackFit) for later seasons to confirm
		var drows := []
		var hidden := 0
		for t in f["tendencies"]:
			var v := str(t.get("verdict", ""))
			if v == "quicker" or v == "slower":
				drows.append([t["name"], _tendency(t), _session_fx(t["race"]), _session_fx(t["quali"])])
			elif v.begins_with("early sign"):
				hidden += 1
		if drows.is_empty() and not f["tendencies"].is_empty():
			drows.append(["-", "No clear tendency yet", "-", "-"])
		tendencies.append([cls, _table("Track tendencies", ["Characteristic", "Tendency", "Race", "Quali"], drows,
			"Is the driver quicker or slower than their own average at tracks that score high on each characteristic? Effect = pace change at a track one step above the class average (about a grade 4), negative = quicker. Tendency combines race and quali. Only confident tendencies are listed (usually about two seasons of data)%s. Estimates are pulled towards zero; race-to-race noise is this driver's own scatter blended with the class figure (see Track fit, Session-to-session scatter). Needs %d sessions at %d different tracks." % [
				"; %d early sign%s not shown until more races confirm %s" % [hidden, "" if hidden == 1 else "s", "it" if hidden == 1 else "them"] if hidden > 0 else "",
				DriverTrackFit.MIN_RACES, DriverTrackFit.MIN_TRACKS])])
	var out := []
	for group in [summaries, tracks, tendencies]:
		if not group.is_empty():
			out.append(_by_class(group))
	return out


# One table from the same table made for several classes: a Class column in front when there is
# more than one class, so a multi-class driver gets one tab per subject instead of one per class.
func _by_class(group: Array) -> Dictionary:
	var first: Dictionary = group[0][1]
	if group.size() == 1:
		return first
	var rows := []
	for g in group:
		for r in g[1]["rows"]:
			var row: Array = r.duplicate()
			row.push_front(g[0])
			rows.append(row)
	var headers: Array = first["headers"].duplicate()
	headers.push_front("Class")
	return _table(first["title"], headers, rows, first["note"])


# Headline for the driver's track fit: does the track matter for them, and where do they stand out?
func _track_fit_summary(f: Dictionary, suffix: String) -> Dictionary:
	var c: Dictionary = f["consistency"]
	var rows := []
	var verdict: String = c["verdict"]
	match verdict:
		"track-dependent":
			verdict += ": clearly stronger at some tracks than others"
		"early sign: track-dependent":
			verdict += ": a hint that the track matters, not yet clear"
		"all-rounder":
			verdict += ": performs at the same level wherever they race"
	rows.append(["Verdict", verdict])
	if c.has("r"):
		rows.append(["Race and quali agree track by track", "%+.2f over %d tracks (1 = same pattern in both, 0 = no relation)" % [float(c["r"]), int(c["pairs"])]])
	else:
		rows.append(["Race and quali agree track by track", "needs a race and a quali at %d tracks (%d so far)" % [DriverTrackFit.MIN_PAIRS, int(c["pairs"])]])
	rows.append(["Strong spots", ", ".join(PackedStringArray(c["strong"])) if not c["strong"].is_empty() else "none beyond normal variation"])
	rows.append(["Weak spots", ", ".join(PackedStringArray(c["weak"])) if not c["weak"].is_empty() else "none beyond normal variation"])
	if not c.get("lean_strong", []).is_empty():
		rows.append(["Leaning strong (not certain yet)", ", ".join(PackedStringArray(c["lean_strong"]))])
	if not c.get("lean_weak", []).is_empty():
		rows.append(["Leaning weak (not certain yet)", ", ".join(PackedStringArray(c["lean_weak"]))])
	var wl: Dictionary = f.get("wet_left_out", {})
	if int(wl.get("race", 0)) + int(wl.get("quali", 0)) > 0:
		rows.append(["Wet sessions left out", "%d race(s), %d quali(s): track fit compares dry running" % [int(wl.get("race", 0)), int(wl.get("quali", 0))]])
	rows.append(["Session-to-session scatter", "race %.2f%%, quali %.2f%% (class: %.2f%%, %.2f%%)" % [
		float(f["noise"]["race"]), float(f["noise"]["quali"]), float(f["class_noise"]["race"]), float(f["class_noise"]["quali"])]])
	return _table("Track fit" + suffix, ["Stat", "Value"], rows,
		"Race and quali are separate sessions with separate luck. If a driver really is better at some tracks, both show the same pattern track by track; if the gaps are luck, they don't. 'All-rounder' means the track-to-track differences look like ordinary variation. A lower scatter than the class means a more consistent driver, which makes small differences easier to trust.")


func _vs_own(y) -> String:
	if y == null:
		return "-"
	var v := float(y)
	if absf(v) < 0.005:
		return "average"
	return "%.2f%% %s" % [absf(v), "quicker" if v < 0.0 else "slower"]


# Combined verdict and effect
func _tendency(t: Dictionary) -> String:
	if not t.has("effect"):
		return str(t["verdict"])
	return "%s: %+.2f%% (±%.2f), %d sessions at %d tracks" % [t["verdict"], float(t["effect"]), float(t["se"]),
		int(t["n"]), int(t["tracks"])]


# One session's effect, or why there is none
func _session_fx(e: Dictionary) -> String:
	if e.is_empty():
		return "-"
	if not e.has("effect"):
		return "not enough data (%d)" % int(e.get("n", 0))
	return "%+.2f%% (±%.2f)" % [float(e["effect"]), float(e["se"])]


func _profile_overview(driver_name: String, rows: Array) -> Dictionary:
	var full := Elo.full_events()
	var events := {}   # full events (qualifying + race of the same event count once)
	var classes := {}
	var laps := 0
	var led := 0
	for r in rows:
		events[full[r["idx"]]] = true
		classes[r["cls"]] = true
		if r["sess"] == "race" and not r["stats"].is_empty():
			laps += int(r["stats"]["laps"])
			led += int(r["stats"]["led"])
	var cls_list := classes.keys()
	cls_list.sort()
	var akas := []
	for alias in Elo.aliases:
		if Elo.aliases[alias] == driver_name:
			akas.append(alias)
	var duels := 0
	for k in Elo.ratings:
		if k.rsplit("|", true, 2)[0] == driver_name:
			duels += int(Elo.ratings[k]["d"])
	var out := []
	var colours := []
	for cls in cls_list:
		var rk := Ranks.of(driver_name, cls)
		var since := " (since %s)" % rk["since"] if rk["since"] != "" else ""
		if rk["tier"] < 0:
			since = " (%d of %d duels to settle)" % [rk["duels"], int(LeagueSettings.get_value("rank_settle_duels"))]
		if rk["at_risk"]:
			since += " - at risk: %d below the %s limit, drops at %d below" % [roundi(rk["below_by"]), rk["name"], int(LeagueSettings.get_value("rank_buffer"))]
		if rk["inactive"]:
			since = " (inactive: last raced %s)" % Time.get_date_string_from_unix_time(int(rk["last"]))
		out.append(["Rank" + (" (%s)" % cls if cls_list.size() > 1 else ""), rk["name"] + since])
		colours.append(rk["color"])
	out.append_array([
		["Events", events.size()],
		["Sessions rated", rows.size()],
		["Classes", ", ".join(PackedStringArray(cls_list))],
		["First event", rows[0]["event"]],
		["Latest event", rows[rows.size() - 1]["event"]],
		["Race laps completed", laps],
		["Race laps led", led],
		["Duels fought (all ratings)", duels],
		["Also known as", ", ".join(PackedStringArray(akas)) if not akas.is_empty() else "-"],
	])
	for cls in cls_list:
		var wet := WetWeather.of(driver_name, cls)
		var txt := WetWeather.verdict(wet)
		if not wet.is_empty() and int(wet["n_wet"]) >= WetWeather.MIN_WET:
			txt += " (%d wet sessions, raw gap %+.1f%%)" % [int(wet["n_wet"]), float(wet["raw"])]
		out.append(["Wet weather" + (" (%s)" % cls if cls_list.size() > 1 else ""), txt])
		while colours.size() < out.size() - 1:
			colours.append(null)
		colours.append(wet_colour(wet))
	var t := _table("Overview", ["Stat", "Value"], out,
		"Rank comes from the rating in each class (names and limits in Settings). Laps figures only count events that have stored stats.")
	t["cell_colors"] = {1: colours}
	return t


# One row per season, series and class: results, championship points (after dropped rounds) and
# position, and how the race rating moved.
func _profile_seasons(rows: Array) -> Dictionary:
	var acc := {}
	var order := []
	var name := ""
	for r in rows:
		var ev: Dictionary = Elo.history[r["idx"]]
		var s := Elo.season_of(ev)
		var series := Elo.series_of(ev)
		var k: String = "%s|%s|%s" % [s, series, r["cls"]]
		if not acc.has(k):
			acc[k] = {"season": s, "series": series, "cls": r["cls"], "races": 0, "wins": 0, "pod": 0, "pos": 0,
				"dnf": 0, "poles": 0, "r0": null, "r1": null}
			order.append(k)
		var a: Dictionary = acc[k]
		if r["sess"] == "race":
			a["races"] += 1
			a["pos"] += r["pos"]
			a["wins"] += 1 if r["pos"] == 1 else 0
			a["pod"] += 1 if r["pos"] <= 3 else 0
			if not r["stats"].is_empty() and _retired(r["stats"].get("status", "")):
				a["dnf"] += 1
			if a["r0"] == null:
				a["r0"] = r["before"]
			a["r1"] = r["after"]
		elif r["pos"] == 1:
			a["poles"] += 1
	if not rows.is_empty():
		name = _driver_name_of(rows[0])
	var champs := {}   # season -> season_points()
	var out := []
	for k in order:
		var a: Dictionary = acc[k]
		if not champs.has(a["season"]):
			champs[a["season"]] = season_points(a["season"])
		var ck := ("%s %s" % [a["series"], a["cls"]]).strip_edges()
		var ch: Dictionary = champs[a["season"]].get(ck, {})
		var pts := "-"
		var champ_pos := "-"
		if ch.has("drivers") and ch["drivers"].has(name):
			var me: Dictionary = ch["drivers"][name]
			pts = str(me["points"]) + (" (%d dropped)" % me["dropped"] if me["dropped"] > 0 else "")
			var better := 0
			for other in ch["drivers"].values():
				if other["points"] > me["points"] or (other["points"] == me["points"] and other["wins"] > me["wins"]):
					better += 1
			champ_pos = "%s of %d" % [ordinal(better + 1), ch["drivers"].size()]
		out.append([a["season"], a["series"] if a["series"] != "" else "-", a["cls"], a["races"], a["wins"], a["pod"], pts, champ_pos,
			snappedf(float(a["pos"]) / a["races"], 0.1) if a["races"] > 0 else "-", a["dnf"], a["poles"],
			("%+d" % roundi(a["r1"] - a["r0"])) if a["r0"] != null else "-"])
	return _table("Seasons", ["Season", "Series", "Class", "Races", "Wins", "Podiums", "Points", "Championship", "Avg finish", "DNFs", "Poles", "Race rating"], out,
		"Season by season and series, from the file names (s5-sc... = Season 5 Sprint). Points are championship points after the dropped round(s) (Settings). Race rating = change over the season's races.")


func _driver_name_of(r: Dictionary) -> String:
	for c in Elo.history[r["idx"]]["changes"]:
		if c["cls"] == r["cls"] and c["sess"] == r["sess"] and int(c["pos"]) == r["pos"]:
			return c["driver"]
	return ""


func ordinal(n: int) -> String:
	return DriverGrades.ordinal(n)


func _profile_ratings(driver_name: String, rows: Array) -> Dictionary:
	var out := []
	for board in Elo.boards():
		var key := "%s|%s|%s" % [driver_name, board[0], board[1]]
		if not Elo.ratings.has(key):
			continue
		var e: Dictionary = Elo.ratings[key]
		var lb := Elo.leaderboard(board[0], board[1])
		var rank := 0
		for i in lb.size():
			if lb[i]["name"] == driver_name:
				rank = i + 1
		var peak := -1.0e9
		var debut: float = Elo.START
		var seen := false
		for r in rows:
			if r["cls"] == board[0] and r["sess"] == board[1]:
				peak = maxf(peak, r["after"])
				if not seen:
					debut = r["before"]
					seen = true
		if peak < 0.0:
			peak = e["r"]
		out.append([board[0], board[1], roundi(e["r"]), rank, lb.size(), roundi(peak),
			roundi(e["r"] - debut), int(e["d"]),
			"settling" if e["d"] < Elo.SETTLED_DUELS else "settled"])
	return _table("Ratings",
		["Class", "Session", "Rating", "Place", "Of", "Peak", "Since debut", "Duels", "Status"],
		out, "Place is within the class and session.")


func _profile_race(rows: Array) -> Dictionary:
	var by_class := {}
	for r in rows:
		if r["sess"] == "race":
			if not by_class.has(r["cls"]):
				by_class[r["cls"]] = []
			by_class[r["cls"]].append(r)
	var out := []
	var classes := by_class.keys()
	classes.sort()
	for cls in classes:
		var rs: Array = by_class[cls]
		var n := rs.size()
		var total := 0.0
		var wins := 0
		var podiums := 0
		var points := 0
		var best := 1000
		var worst := 0
		for r in rs:
			var p: int = r["pos"]
			total += p
			if p == 1:
				wins += 1
			if p <= 3:
				podiums += 1
			var ev: Dictionary = Elo.history[int(r["idx"])]
			points += LeagueRules.finish_points(LeagueRules.for_season(Elo.season_of(ev), Elo.series_of(ev)), str(cls), p)
			best = mini(best, p)
			worst = maxi(worst, p)
		var mean := total / n
		var sq := 0.0
		for r in rs:
			sq += (r["pos"] - mean) * (r["pos"] - mean)

		# figures that need the stored stats
		var dnfs := 0
		var laps := 0
		var led := 0
		var pits := 0
		var inc := 0
		var env := 0
		var pens := 0
		var grid_total := 0.0
		var gain_total := 0.0
		var grid_n := 0
		var best_lap := 0.0
		for r in rs:
			var s: Dictionary = r["stats"]
			if s.is_empty():
				continue
			if _retired(s["status"]):
				dnfs += 1
			laps += int(s["laps"])
			led += int(s["led"])
			pits += int(s["pits"])
			inc += int(s["inc"])
			env += int(s["env"])
			pens += int(s["pens"])
			if int(s["grid"]) > 0:
				grid_total += int(s["grid"])
				gain_total += int(s["grid"]) - r["pos"]
				grid_n += 1
			if s["best"] > 0.0 and (best_lap == 0.0 or s["best"] < best_lap):
				best_lap = s["best"]
		var avg_grid: Variant = ""
		var avg_gain: Variant = ""
		if grid_n > 0:
			avg_grid = snappedf(grid_total / grid_n, 0.1)
			avg_gain = snappedf(gain_total / grid_n, 0.1)
		out.append([cls, n, wins, podiums, snappedf(mean, 0.1), snappedf(sqrt(sq / n), 0.1),
			best, worst, points, dnfs, laps, led, pits, inc, env, pens,
			avg_grid, avg_gain, _lap(best_lap)])
	return _table("Race record",
		["Class", "Races", "Wins", "Podiums", "Avg finish", "Std dev", "Best", "Worst", "Points",
			"DNFs", "Laps", "Led", "Pits", "Contacts", "Env", "Pens", "Avg grid", "Avg gained", "Best lap"],
		out, "Laps, laps led, pits, contacts, penalties, grid and best lap only count events with stored stats.")


func _profile_quali(rows: Array) -> Dictionary:
	var by_class := {}
	for r in rows:
		if r["sess"] == "quali":
			if not by_class.has(r["cls"]):
				by_class[r["cls"]] = []
			by_class[r["cls"]].append(r)
	var out := []
	var classes := by_class.keys()
	classes.sort()
	for cls in classes:
		var rs: Array = by_class[cls]
		var total := 0.0
		var poles := 0
		var top3 := 0
		var best := 1000
		var best_lap := 0.0
		for r in rs:
			var p: int = r["pos"]
			total += p
			if p == 1:
				poles += 1
			if p <= 3:
				top3 += 1
			best = mini(best, p)
			var s: Dictionary = r["stats"]
			if not s.is_empty() and s["best"] > 0.0 and (best_lap == 0.0 or s["best"] < best_lap):
				best_lap = s["best"]
		out.append([cls, rs.size(), poles, top3, snappedf(total / rs.size(), 0.1), best, _lap(best_lap)])
	return _table("Quali record",
		["Class", "Sessions", "Poles", "Top 3", "Avg pos", "Best pos", "Best lap"], out)


func _profile_results(rows: Array) -> Dictionary:
	var out := []
	for r in rows:
		var s: Dictionary = r["stats"]
		var is_race: bool = r["sess"] == "race"
		var status := ""
		if not s.is_empty() and _retired(s["status"]):
			status = s["status"]
		out.append([
			r["event"], r["cls"], r["sess"], r["pos"], r["of"],
			_int_or_blank(s, "grid") if is_race else "",
			_lap(s.get("best", 0.0)) if not s.is_empty() else "",
			_int_or_blank(s, "laps"),
			_int_or_blank(s, "pits") if is_race else "",
			_int_or_blank(s, "led") if is_race else "",
			roundi(r["after"]), roundi(r["after"] - r["before"]), status])
	return _table("Results",
		["Event", "Class", "Session", "Pos", "Of", "Grid", "Best lap", "Laps", "Pits", "Led",
			"Rating", "Change", "Status"],
		out, "One row per rated session, oldest first. Blank cells mean no stats were stored.")


func _profile_chart(rows: Array) -> Dictionary:
	var full := Elo.full_events()
	var by_board := {}   # "GT3 race" -> [[full event number, rating after], ...]
	for r in rows:
		var label := "%s %s" % [r["cls"], r["sess"]]
		if not by_board.has(label):
			by_board[label] = []
		by_board[label].append([full[r["idx"]], r["after"]])
	var labels := by_board.keys()
	labels.sort()
	var series := []
	var out := []
	for k in labels.size():
		var pts: Array = by_board[labels[k]]
		series.append({
			"name": labels[k],
			"color": chart_colors[k % chart_colors.size()],
			"points": pts,
		})
		var peak := -1.0e9
		for pt in pts:
			peak = maxf(peak, pt[1])
		out.append([labels[k], pts.size(), roundi(pts[0][1]), roundi(pts.back()[1]), roundi(peak)])
	var t := _table("Rating history", ["Rating", "Events", "After first", "Latest", "Peak"], out,
		"Horizontal axis = event number across all events; the qualifying and race of the same event share one step.")
	t["chart"] = {"series": series, "x_max": float(maxi((full.back() if not full.is_empty() else 0), 1))}
	return t
