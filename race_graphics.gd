class_name RaceGraphics
extends RefCounted
## The data behind the race and rivalry graphics (Graphics screen) and the matching blocks of custom
## graphics: a race's full result, a starting grid, two drivers head to head, a season's winners
## round by round, a driver's numbers, race pace, the next race. Names are as people read them
## (Elo.pretty); "id" keeps the stored name. Drawn by graphic_parts.gd.

# What can be shown, per graphic: id -> name in the lists (Customise > data, and block editors).
const RESULT_ITEMS := {"gap": "Gap to the winner", "grid": "Grid place", "gain": "Places won or lost", "best": "Best lap", "pts": "Points",
	"inc": "Incidents", "stops": "Pit stops", "pens": "Penalties", "elo": "Rating change", "rating": "Rating after the race", "laps": "Laps", "led": "Laps led",
	"pace": "Race pace (typical clean lap)", "car": "Car"}
const RESULT_DEFAULT := ["gap", "grid", "best", "pts"]
const GRID_ITEMS := {"gap": "Gap to pole", "time": "Qualifying time", "rating": "Qualifying rating", "champ": "Championship place", "car": "Car"}
const GRID_DEFAULT := ["gap"]
const H2H_ITEMS := {"points": "Championship points", "wins": "Wins", "pod": "Podiums", "poles": "Poles", "avg": "Average finish",
	"race": "Ahead in the race", "quali": "Ahead in qualifying", "best": "Best finish", "gained": "Places won or lost", "led": "Laps led", "inc": "Incidents per race",
	"clean": "Clean races", "dnfs": "Retirements", "rating": "Race rating", "qrating": "Qualifying rating"}
const H2H_DEFAULT := ["points", "wins", "pod", "poles", "avg", "race", "quali"]
const ROUNDS_ITEMS := {"date": "Date, under the track", "pole": "Pole, under the winner", "fastest": "Fastest lap, under the winner", "margin": "Winning margin, beside the winner"}
const ROUNDS_DEFAULT := ["date"]
const STAT_ITEMS := {"races": "Races", "wins": "Wins", "pod": "Podiums", "race_rating": "Race rating", "quali_rating": "Quali rating", "class": "Class",
	"poles": "Poles", "best": "Best finish", "avg": "Average finish", "gained": "Places gained a race", "winrate": "Win rate", "podrate": "Podium rate",
	"clean": "Clean races", "inc": "Incidents per race", "dnfs": "Retirements", "laps": "Laps", "led": "Laps led"}
const STAT_DEFAULT := ["races", "wins", "pod", "race_rating", "quali_rating", "class"]
const MIN_CLEAN := 5   # clean laps for a race pace (as the season story)


# ---------- finding events ----------
static func event(file: String) -> Dictionary:
	for h in Elo.history:
		if str(h["file"]) == file:
			return h
	return {}


static func has_session(ev: Dictionary, sess: String) -> bool:
	return (ev.get("changes", []) as Array).any(func(c): return c["sess"] == sess)


# Events holding a session ("race" / "quali"), newest first; season and series "" = any.
static func events(sess: String, season := "", series := "") -> Array:
	var out := []
	for i in range(Elo.history.size() - 1, -1, -1):
		var h: Dictionary = Elo.history[i]
		if (season == "" or Elo.season_of(h) == season) and (series == "" or Elo.series_of(h) == series) and has_session(h, sess):
			out.append(h)
	return out


# "Season 6 · Enduro · Monza" (a one-off by its name)
static func event_label(h: Dictionary) -> String:
	var what := Elo.series_of(h)
	if Elo.is_oneoff(str(h["file"])) and Elo.event_name(str(h["file"])) != "":
		what = Elo.event_name(str(h["file"]))
	return "%s · %s · %s" % [Elo.season_of(h), what, str(h.get("course", h["file"]))]


static func same_meeting(a: Dictionary, b: Dictionary) -> bool:
	return Elo.season_of(a) == Elo.season_of(b) and Elo.series_of(a) == Elo.series_of(b) and str(a.get("course", "")) == str(b.get("course", "")) \
		and absi(int(a.get("time", 0)) - int(b.get("time", 0))) < 4 * 86400


# The qualifying session that belongs to a race ({} without one).
static func quali_of(race: Dictionary) -> Dictionary:
	if has_session(race, "quali"):
		return race
	for h in Elo.history:
		if has_session(h, "quali") and not has_session(h, "race") and same_meeting(h, race):
			return h
	return {}


static func race_of(quali: Dictionary) -> Dictionary:
	if has_session(quali, "race"):
		return quali
	for h in Elo.history:
		if has_session(h, "race") and not has_session(h, "quali") and same_meeting(h, quali):
			return h
	return {}


# Which round of its series and season this is (0 for a one-off). A qualifying file whose race is
# not in yet is the round after the last one raced.
static func round_no(ev: Dictionary) -> int:
	if Elo.is_oneoff(str(ev["file"])):
		return 0
	var race := race_of(ev)
	var n := 0
	for h in Elo.history:
		if has_session(h, "race") and Elo.season_of(h) == Elo.season_of(ev) and Elo.series_of(h) == Elo.series_of(ev):
			n += 1
			if not race.is_empty() and str(h["file"]) == str(race["file"]):
				return n
	return n + 1


static func subtitle(ev: Dictionary) -> String:
	if Elo.is_oneoff(str(ev["file"])):
		var nm := Elo.event_name(str(ev["file"]))
		return "%s · %s" % [nm if nm != "" else "One-off event", ev.get("course", "")]
	return "%s · Round %d · %s" % [Elo.series_of(ev), round_no(ev), ev.get("course", "")]


static func classes_of(ev: Dictionary, sess: String) -> Array:
	var seen := {}
	for c in ev.get("changes", []):
		if c["sess"] == sess:
			seen[str(c["cls"])] = true
	var out := seen.keys()
	out.sort_custom(func(a, b): return Predict.class_rank(a) < Predict.class_rank(b))
	return out


static func _tags(ev: Dictionary, cls: String) -> Dictionary:
	return {"season": Elo.season_of(ev), "series": Elo.series_of(ev), "round": str(round_no(ev)) if round_no(ev) > 0 else "", "track": str(ev.get("course", "")),
		"class": LeagueSettings.label(cls) if cls != "" else ""}


static func _lap_rows(file: String) -> Dictionary:
	for day in Profiles.days:
		if str(day.get("race_file", "")) == file:
			return day.get("race", {}).get("drivers", {})
	return {}


# ---------- a race's full result ----------
# [{"cls", "label", "rows": [{"pos", "id", "name", "dnf", ...a value per RESULT_ITEMS}]}], only "" = every class
static func result(file: String, only := "") -> Array:
	var ev := event(file)
	if ev.is_empty():
		return []
	var champs: Dictionary = Reports.season_points(Elo.season_of(ev)) if not Elo.is_oneoff(file) else {}
	var rnd := round_no(ev)
	var laps := _lap_rows(file)
	var out := []
	for cls in classes_of(ev, "race"):
		if only != "" and cls != only:
			continue
		var st: Dictionary = ev.get("stats", {}).get("race", {}).get(cls, {})
		var list: Array = (ev["changes"] as Array).filter(func(c): return c["sess"] == "race" and str(c["cls"]) == cls)
		list.sort_custom(func(a, b): return int(a["pos"]) < int(b["pos"]))
		var win: Dictionary = st.get(list[0]["driver"], {})
		var fastest := INF
		for d in st:
			if float(st[d].get("best", 0.0)) > 0.0:
				fastest = minf(fastest, float(st[d]["best"]))
		var drivers: Dictionary = champs.get(("%s %s" % [Elo.series_of(ev), cls]).strip_edges(), {}).get("drivers", {})
		var rows := []
		for c in list:
			var d := str(c["driver"])
			var x: Dictionary = st.get(d, {})
			var lr: Dictionary = laps.get(d, {})
			var by: Array = drivers.get(d, {}).get("by_round", [])
			var grid := int(x.get("grid", 0))
			var status := str(x.get("status", ""))
			var r := {"pos": int(c["pos"]), "id": d, "name": Elo.pretty(d), "dnf": Elo.retired(status), "grid": grid,
				"gap": _gap(x, win, int(c["pos"]), status), "gain": grid - int(c["pos"]) if grid > 0 else null,
				"best": float(x.get("best", 0.0)), "fastest": float(x.get("best", 0.0)) == fastest,
				"pts": int(by[rnd - 1]["pts"]) if rnd > 0 and by.size() >= rnd else null,
				"inc": x.get("inc"), "stops": x.get("pits"), "pens": x.get("pens"), "laps": x.get("laps"), "led": x.get("led"),
				"elo": float(c["after"]) - float(c["before"]), "rating": roundi(float(c["after"])),
				"pace": float(lr.get("pace", 0.0)) if int(lr.get("clean_n", 0)) >= MIN_CLEAN else 0.0, "car": str(lr.get("car", "")).replace(" LMGT3", "")}
			rows.append(r)
		out.append({"cls": cls, "label": LeagueSettings.label(cls), "rows": rows})
	return out


static func _gap(x: Dictionary, win: Dictionary, pos: int, status: String) -> String:
	if status == "DQ" or status.to_lower().begins_with("disq"):
		return "DQ"
	if Elo.retired(status):
		return "DNF"
	if pos == 1 or x.is_empty() or win.is_empty():
		return ""
	var dl := int(win.get("laps", 0)) - int(x.get("laps", 0))
	if dl > 0:
		return "+%d lap%s" % [dl, "" if dl == 1 else "s"]
	var dt := float(x.get("time", 0.0)) - float(win.get("time", 0.0))
	return "+%.1f" % dt if float(x.get("time", 0.0)) > 0.0 and dt > 0.0 else ("pen." if dt < 0.0 else "")   # crossed the line sooner: placed by a penalty


static func result_spec(file: String, only := "") -> Dictionary:
	var ev := event(file)
	var classes := result(file, only)
	if classes.is_empty():
		return {"kind": "result", "title": "Race result", "subtitle": "No race imported yet.", "empty": true}
	return _coloured({"kind": "result", "title": "Race result" if only == "" else "%s race result" % LeagueSettings.label(only), "subtitle": subtitle(ev),
		"classes": classes, "columns": RESULT_DEFAULT, "tags": _tags(ev, only), "empty": false}, ev)


static func _coloured(sp: Dictionary, ev: Dictionary) -> Dictionary:
	var code := LeagueSettings.series_code(Elo.series_of(ev))
	if code != "" and not Elo.is_oneoff(str(ev["file"])):
		sp["accent"] = LeagueSettings.series_color(code)
	return sp


# ---------- a starting grid ----------
# From qualifying; once the race is in, in the order it really started (grid penalties included).
static func grid(file: String, only := "") -> Array:
	var ev := event(file)
	if ev.is_empty():
		return []
	var race := race_of(ev)
	var q := ev if has_session(ev, "quali") else quali_of(ev)
	var season := Elo.season_of(ev)
	var champs: Dictionary = Reports.season_points(season) if not Elo.is_oneoff(file) else {}
	var laps := _lap_rows(str(race.get("file", "")))
	var out := []
	for cls in classes_of(q if not q.is_empty() else race, "quali" if not q.is_empty() else "race"):
		if only != "" and cls != only:
			continue
		var qs: Dictionary = q.get("stats", {}).get("quali", {}).get(cls, {})
		var rows := []
		for c in q.get("changes", []):
			if c["sess"] == "quali" and str(c["cls"]) == cls:
				rows.append({"pos": int(c["pos"]), "id": str(c["driver"]), "time": float(qs.get(c["driver"], {}).get("best", 0.0)), "rating": roundi(float(c["after"]))})
		var rs: Dictionary = race.get("stats", {}).get("race", {}).get(cls, {})
		var starters := rs.keys().filter(func(d): return int(rs[d].get("grid", 0)) > 0)
		if not starters.is_empty() and starters.size() == rs.size():
			var by := {}
			for r in rows:
				by[r["id"]] = r
			rows = starters.map(func(d):
				return {"pos": int(rs[d]["grid"]), "id": str(d), "time": float(by.get(d, {}).get("time", 0.0)), "rating": by.get(d, {}).get("rating")})
		rows.sort_custom(func(a, b): return int(a["pos"]) < int(b["pos"]))
		var pole := INF
		for r in rows:
			if float(r["time"]) > 0.0:
				pole = minf(pole, float(r["time"]))
		var places := places_before(champs.get(("%s %s" % [Elo.series_of(ev), cls]).strip_edges(), {}), round_no(ev))
		for i in rows.size():
			var r: Dictionary = rows[i]
			r["pos"] = i + 1
			r["name"] = Elo.pretty(str(r["id"]))
			r["gap"] = "" if float(r["time"]) <= 0.0 else (LapRecords.lap_text(float(r["time"])) if i == 0 else "%+.3f" % (float(r["time"]) - pole))
			r["champ"] = places.get(r["id"], 0)
			r["car"] = str(laps.get(r["id"], {}).get("car", "")).replace(" LMGT3", "")
		if not rows.is_empty():
			out.append({"cls": cls, "label": LeagueSettings.label(cls), "rows": rows})
	return out


# Championship places going into a round (after the rounds before it, nothing dropped yet).
static func places_before(ch: Dictionary, rnd: int) -> Dictionary:
	if ch.is_empty() or rnd < 2:
		return {}
	var tot := {}
	for d in ch["drivers"]:
		var t := 0
		for x in (ch["drivers"][d]["by_round"] as Array).slice(0, rnd - 1):
			t += int(x["pts"])
		if t > 0:
			tot[d] = t
	var names := tot.keys()
	names.sort_custom(func(a, b): return tot[a] > tot[b])
	var out := {}
	for i in names.size():
		out[names[i]] = i + 1
	return out


static func grid_spec(file: String, only := "") -> Dictionary:
	var ev := event(file)
	var classes := grid(file, only)
	if classes.is_empty():
		return {"kind": "grid", "title": "Starting grid", "subtitle": "No qualifying imported yet.", "empty": true}
	return _coloured({"kind": "grid", "title": "Starting grid" if only == "" else "%s starting grid" % LeagueSettings.label(only), "subtitle": subtitle(ev),
		"classes": classes, "columns": GRID_DEFAULT, "tags": _tags(ev, only), "empty": false}, ev)


# ---------- a championship's drivers ----------
static func standing_names(season: String, key: String) -> Array:
	var ch: Dictionary = Reports.season_points(season).get(key, {})
	if ch.is_empty():
		return []
	var rows := []
	for d in ch["drivers"]:
		var e: Dictionary = (ch["drivers"][d] as Dictionary).duplicate()
		e["name"] = d
		rows.append(e)
	rows.sort_custom(func(a, b): return Reports.standing_ahead(a, b, ch["rules"]["tie"]))
	return rows.map(func(r): return str(r["name"]))


# Every race a driver ran (cls / season / series "" = any), oldest first.
static func races_of(driver: String, cls := "", season := "", series := "") -> Array:
	var out := []
	for h in Elo.history:
		if (season != "" and Elo.season_of(h) != season) or (series != "" and Elo.series_of(h) != series):
			continue
		for c in h["changes"]:
			if c["sess"] == "race" and Elo.resolve(str(c["driver"])) == driver and (cls == "" or str(c["cls"]) == cls):
				var x: Dictionary = h.get("stats", {}).get("race", {}).get(c["cls"], {}).get(c["driver"], {})
				out.append({"file": h["file"], "course": str(h.get("course", "")), "cls": str(c["cls"]), "pos": int(c["pos"]), "st": x, "dnf": Elo.retired(x.get("status", ""))})
	return out


static func quali_wins(driver: String, cls := "", season := "", series := "") -> int:
	var n := 0
	for h in Elo.history:
		if (season == "" or Elo.season_of(h) == season) and (series == "" or Elo.series_of(h) == series):
			for c in h["changes"]:
				if c["sess"] == "quali" and int(c["pos"]) == 1 and Elo.resolve(str(c["driver"])) == driver and (cls == "" or str(c["cls"]) == cls):
					n += 1
	return n


static func rating_of(driver: String, cls: String, sess: String) -> int:
	return roundi(float(Elo.ratings.get("%s|%s|%s" % [driver, cls, sess], {"r": Elo.START})["r"]))


# A driver's numbers: {stat id: {"value", "label"}} for every STAT_ITEMS.
static func stats(driver: String, cls := "", season := "", series := "") -> Dictionary:
	var rs := races_of(driver, cls, season, series)
	var n := rs.size()
	var sum := {"wins": 0, "pod": 0, "pos": 0, "gained": 0, "gn": 0, "clean": 0, "inc": 0, "dnfs": 0, "laps": 0, "led": 0, "known": 0}
	var best := 999
	for r in rs:
		var x: Dictionary = r["st"]
		sum["wins"] += 1 if int(r["pos"]) == 1 else 0
		sum["pod"] += 1 if int(r["pos"]) <= 3 else 0
		sum["pos"] += int(r["pos"])
		best = mini(best, int(r["pos"]))
		sum["dnfs"] += 1 if r["dnf"] else 0
		if int(x.get("grid", 0)) > 0:
			sum["gained"] += int(x["grid"]) - int(r["pos"])
			sum["gn"] += 1
		if x.has("inc"):
			sum["known"] += 1
			sum["inc"] += int(x["inc"])
			sum["clean"] += 1 if int(x["inc"]) == 0 else 0
		sum["laps"] += int(x.get("laps", 0))
		sum["led"] += int(x.get("led", 0))
	var per := func(a: int, b: int, f: String) -> String: return f % (float(a) / b) if b > 0 else "-"
	return {"races": {"value": n, "label": "%s races" % LeagueSettings.label(cls) if cls != "" else "Races"}, "wins": {"value": sum["wins"], "label": "Wins"},
		"pod": {"value": sum["pod"], "label": "Podiums"}, "race_rating": {"value": rating_of(driver, cls, "race"), "label": "Race rating"},
		"quali_rating": {"value": rating_of(driver, cls, "quali"), "label": "Quali rating"}, "class": {"value": LeagueSettings.label(cls), "label": "Class"},
		"poles": {"value": quali_wins(driver, cls, season, series), "label": "Poles"}, "best": {"value": "P%d" % best if n > 0 else "-", "label": "Best finish"},
		"avg": {"value": per.call(sum["pos"], n, "%.1f"), "label": "Avg finish"}, "gained": {"value": per.call(sum["gained"], sum["gn"], "%+.1f"), "label": "Places a race"},
		"winrate": {"value": "%d%%" % roundi(100.0 * sum["wins"] / maxi(n, 1)), "label": "Win rate"}, "podrate": {"value": "%d%%" % roundi(100.0 * sum["pod"] / maxi(n, 1)), "label": "Podium rate"},
		"clean": {"value": "%d of %d" % [sum["clean"], sum["known"]], "label": "Clean races"}, "inc": {"value": per.call(sum["inc"], sum["known"], "%.1f"), "label": "Incidents a race"},
		"dnfs": {"value": sum["dnfs"], "label": "Retirements"}, "laps": {"value": sum["laps"], "label": "Laps"}, "led": {"value": sum["led"], "label": "Laps led"}}


# ---------- head to head ----------
# {"a", "b": {"id", "name", "place"}, "rows": {item id: [value a, value b, better: 1 = a, -1 = b, 0 level, share a, share b]},
#  "rounds": [{"course", "a", "b"} places, 0 = did not race]}
static func h2h(season: String, key: String, a: String, b: String) -> Dictionary:
	var ch: Dictionary = Reports.season_points(season).get(key, {})
	if ch.is_empty() or not ch["drivers"].has(a) or not ch["drivers"].has(b) or a == b:
		return {}
	var cls := str(ch["cls"])
	var series := str(ch["series"])
	var order := standing_names(season, key)
	var ea: Dictionary = ch["drivers"][a]
	var eb: Dictionary = ch["drivers"][b]
	var wins := {"race": [0, 0], "quali": [0, 0]}
	var courses := []
	for h in Elo.history:
		if Elo.season_of(h) != season or Elo.series_of(h) != series:
			continue
		for sess in ["race", "quali"]:
			var p := {}
			for c in h["changes"]:
				if c["sess"] == sess and str(c["cls"]) == cls and str(c["driver"]) in [a, b]:
					p[str(c["driver"])] = int(c["pos"])
			if p.has(a) and p.has(b):
				wins[sess][0 if p[a] < p[b] else 1] += 1
			if sess == "race" and (h["changes"] as Array).any(func(c): return c["sess"] == "race" and str(c["cls"]) == cls):
				courses.append({"course": SeasonStory.short(str(h.get("course", ""))), "a": p.get(a, 0), "b": p.get(b, 0)})
	var nums := {}
	for pair in [[a, ea], [b, eb]]:
		var rs := races_of(pair[0], cls, season, series)
		var st := stats(pair[0], cls, season, series)
		var known := rs.filter(func(r): return r["st"].has("inc"))
		var n := maxf(rs.size(), 1)
		nums[pair[0]] = {"points": pair[1]["points"], "wins": pair[1]["wins"], "pod": pair[1]["pod"], "poles": pair[1]["poles"], "dnfs": pair[1]["dnfs"],
			"avg": rs.reduce(func(t, r): return t + int(r["pos"]), 0) / n, "best": rs.reduce(func(t, r): return mini(t, int(r["pos"])), 999),
			"gained": rs.reduce(func(t, r): return t + (int(r["st"]["grid"]) - int(r["pos"]) if int(r["st"].get("grid", 0)) > 0 else 0), 0),
			"led": st["led"]["value"], "inc": known.reduce(func(t, r): return t + int(r["st"]["inc"]), 0) / maxf(known.size(), 1),
			"clean": known.filter(func(r): return int(r["st"]["inc"]) == 0).size(), "rating": rating_of(pair[0], cls, "race"), "qrating": rating_of(pair[0], cls, "quali")}
	nums[a].merge({"race": wins["race"][0], "quali": wins["quali"][0]})
	nums[b].merge({"race": wins["race"][1], "quali": wins["quali"][1]})
	var rows := {}
	for id in H2H_ITEMS:
		var x := float(nums[a][id])
		var y := float(nums[b][id])
		var low: bool = id in ["avg", "best", "inc", "dnfs"]
		var better := 0 if absf(x - y) < 0.05 else (1 if (x < y) == low else -1)
		# bar lengths: the better one full; lower-is-better turned round; ratings from 1000 so they differ visibly
		var sx := x
		var sy := y
		if low:
			sx = y + 0.5 if id in ["dnfs", "inc"] else 1.0 / maxf(x, 0.01)
			sy = x + 0.5 if id in ["dnfs", "inc"] else 1.0 / maxf(y, 0.01)
		elif id in ["rating", "qrating"]:
			sx = maxf(x - 1000.0, 1.0)
			sy = maxf(y - 1000.0, 1.0)
		var top := maxf(maxf(sx, sy), 1e-6)
		rows[id] = [_num(id, x), _num(id, y), better, clampf(sx / top, 0.0, 1.0), clampf(sy / top, 0.0, 1.0)]
	return {"a": {"id": a, "name": Elo.pretty(a), "place": order.find(a) + 1}, "b": {"id": b, "name": Elo.pretty(b), "place": order.find(b) + 1},
		"rows": rows, "rounds": courses}


static func _num(id: String, v: float) -> String:
	match id:
		"avg", "inc":
			return "%.1f" % v
		"best":
			return "P%d" % int(v)
		"gained":
			return "%+d" % int(v)
	return str(roundi(v))


static func h2h_spec(season: String, key: String, a: String, b: String) -> Dictionary:
	var d := h2h(season, key, a, b)
	if d.is_empty():
		return {"kind": "h2h", "title": "Head to head", "subtitle": "Pick two drivers of the championship.", "empty": true}
	var ch: Dictionary = Reports.season_points(season)[key]
	var sp := {"kind": "h2h", "title": "Head to head", "subtitle": "%s · %s" % [LeagueSettings.label(key), season], "duel": d, "columns": H2H_DEFAULT, "empty": false,
		"tags": {"season": season, "series": str(ch["series"]), "class": LeagueSettings.label(str(ch["cls"])), "rounds": str(int(ch["rounds"]))}}
	var code := LeagueSettings.series_code(str(ch["series"]))
	if code != "":
		sp["accent"] = LeagueSettings.series_color(code)
	return sp


# ---------- a season round by round ----------
# {"classes": [cls], "rounds": [{"n", "course", "date", "wins": {cls: {"name", "pole", "fastest", "margin"}}}], "tiles": [...]};
# rounds still to come are listed from the calendar, with no winners.
static func rounds(season: String, series: String) -> Dictionary:
	var evs := events("race", season, series)
	evs.reverse()
	var seen := {}
	var list := []
	for h in evs:
		var row := {"n": list.size() + 1, "course": str(h.get("course", "")), "date": _date(int(h.get("time", 0))), "wins": {}}
		for x in result(str(h["file"])):
			seen[x["cls"]] = true
			var w: Dictionary = x["rows"][0]
			var e := {"name": w["name"], "pole": "", "fastest": "", "margin": ""}
			for r in x["rows"]:
				if int(r["grid"]) == 1:
					e["pole"] = r["name"]
				if r["fastest"]:
					e["fastest"] = r["name"]
			if (x["rows"] as Array).size() > 1:
				e["margin"] = x["rows"][1]["gap"] if str(x["rows"][1]["gap"]).begins_with("+") else ""
			row["wins"][x["cls"]] = e
		list.append(row)
	var classes := seen.keys()
	classes.sort_custom(func(a, b): return Predict.class_rank(a) < Predict.class_rank(b))
	var tiles := []
	for cls in classes:
		var count := {}
		for r in list:
			var w := str(r["wins"].get(cls, {}).get("name", ""))
			if w != "":
				count[w] = int(count.get(w, 0)) + 1
		var top := ""
		for w in count:
			if top == "" or count[w] > count[top]:
				top = w
		var level := count.keys().filter(func(w): return count[w] == count[top]).size()
		if top != "" and count[top] > 1 and level == 1:
			tiles.append({"cls": cls, "value": str(count[top]), "name": top, "line": "most wins, %s" % LeagueSettings.label(cls)})
		tiles.append({"cls": cls, "value": str(count.size()), "name": "different winner%s" % ("" if count.size() == 1 else "s"), "line": "%s, in %d round%s" % [LeagueSettings.label(cls), list.size(), "" if list.size() == 1 else "s"]})
	var code := LeagueSettings.series_code(series)
	for c in LeagueSettings.calendar_for(code, LeagueRules.season_number(season)):
		if int(c["round"]) > list.size():
			list.append({"n": int(c["round"]), "course": str(c["course"]) if str(c["course"]) != "" else "To be announced", "date": "to come", "wins": {}})
	return {"classes": classes, "rounds": list, "tiles": tiles}


static func _date(t: int) -> String:
	if t <= 0:
		return ""
	var d := Time.get_datetime_dict_from_unix_time(t)
	return "%d %s" % [d["day"], ["January", "February", "March", "April", "May", "June", "July", "August", "September", "October", "November", "December"][int(d["month"]) - 1]]


static func rounds_spec(season: String, series: String) -> Dictionary:
	var d := rounds(season, series)
	if (d["classes"] as Array).is_empty():
		return {"kind": "rounds", "title": "Round by round", "subtitle": "No races yet.", "empty": true}
	var sp := {"kind": "rounds", "title": "Round by round", "subtitle": "%s · %s · winners%s" % [series, season, " per class" if (d["classes"] as Array).size() > 1 else ""],
		"columns": ROUNDS_DEFAULT, "tags": {"season": season, "series": series, "rounds": str(events("race", season, series).size())}, "empty": false}
	sp.merge(d)
	var code := LeagueSettings.series_code(series)
	if code != "":
		sp["accent"] = LeagueSettings.series_color(code)
	return sp


# ---------- smaller pieces, for custom graphics ----------
# A driver's finishing place each round of a championship: [{"course", "pos", "dnf"}]
static func driver_rounds(season: String, key: String, driver: String) -> Array:
	var ch: Dictionary = Reports.season_points(season).get(key, {})
	if ch.is_empty():
		return []
	var out := []
	for h in Elo.history:
		if Elo.season_of(h) != season or Elo.series_of(h) != str(ch["series"]):
			continue
		var ran := false
		var pos := 0
		for c in h["changes"]:
			if c["sess"] == "race" and str(c["cls"]) == str(ch["cls"]):
				ran = true
				if str(c["driver"]) == driver:
					pos = int(c["pos"])
		if ran:
			out.append({"course": SeasonStory.short(str(h.get("course", ""))), "pos": pos,
				"dnf": Elo.retired(h.get("stats", {}).get("race", {}).get(ch["cls"], {}).get(driver, {}).get("status", ""))})
	return out


# Typical clean race lap per driver, quickest first: [{"cls", "label", "rows": [{"name", "pace", "off": seconds}]}]
static func pace(file: String, only := "") -> Array:
	var out := []
	for x in result(file, only):
		var rows: Array = (x["rows"] as Array).filter(func(r): return float(r["pace"]) > 0.0)
		rows.sort_custom(func(a, b): return float(a["pace"]) < float(b["pace"]))
		if not rows.is_empty():
			out.append({"cls": x["cls"], "label": x["label"], "rows": rows.map(func(r):
				return {"name": r["name"], "pace": r["pace"], "off": float(r["pace"]) - float(rows[0]["pace"])})})
	return out


# The next round of a series: {"title", "lines", "profile"}; no calendar entry = to be announced.
static func next_race(season: String, series: String, cls := "") -> Dictionary:
	var code := LeagueSettings.series_code(series)
	var sn := LeagueRules.season_number(season)
	var total := LeagueSettings.season_rounds(code, sn)
	var done := events("race", season, series).size()
	if done >= total:
		return {"title": "Season complete", "lines": ["%d rounds raced" % done], "profile": {}}
	var course := ""
	var weather := ""
	for c in LeagueSettings.calendar_for(code, sn):
		if int(c["round"]) == done + 1:
			course = str(c["course"])
			weather = str(c.get("weather", ""))
	if course == "":
		return {"title": "Round %d of %d" % [done + 1, total], "lines": ["Track to be announced"], "profile": {}}
	var lines := ["%s · Round %d of %d" % [series, done + 1, total]]
	if weather in ["mixed", "wet"]:
		lines.append("Rain possible" if weather == "mixed" else "Rain expected")
	for h in events("race"):
		if str(h.get("course", "")) == course:
			for x in result(str(h["file"]), cls):
				lines.append("Last %s winner here: %s (%s)" % [x["label"], x["rows"][0]["name"], Elo.season_of(h)])
			break
	var prof := {}
	for p in TrackStore.list():
		if str(p["course"]) == course and not (p.get("map", {}).get("pts", []) as Array).is_empty():
			prof = p
	return {"title": course, "lines": lines, "profile": prof}
