class_name CustomGraphic
extends RefCounted
## Custom graphics (Graphics > + New custom graphic): a title and a stack of blocks, kept in the
## league settings ("custom_graphics": [{"id", "name", "blocks": [...]}]). Their title, subtitle
## and footer are the Customise texts of the kind "custom:<id>".
## Blocks:
##   {"type": "table", "report": fn, "table": title, "columns": [headers] ([] = all), "sort": header
##    ("" = as the report), "desc": bool, "rows": n, "bar": header ("" = none)}
##   {"type": "tiles", "tiles": [{"report", "table", "column", "label", "low": bool}]}: the best
##    (or lowest) value of a column, with the name on that row under it
##   {"type": "text", "text", "style": "normal" / "note" / "heading"}
##   {"type": "podium", "report", "table", "column", "low": bool}: the top three of a column
##   {"type": "chart", "champ": championship key, "top": n}: points after every round, top n drivers
##   {"type": "map", "course"}: a track's map (from its telemetry) with its length
##   {"type": "image", "path", "height": px at 1080}: a photo or logo file
##   {"type": "result", "columns", "rows" (0 = all)}, {"type": "pace", "rows"}, {"type": "highlights",
##    "columns"}, {"type": "grid", "columns"}: about one race ("race": file, "" = the graphic's)
##   {"type": "standings", "columns", "rows"}, {"type": "h2h", "a", "b", "columns", "by_round"},
##   {"type": "driver_rounds", "driver"}, {"type": "driver", "driver", "columns", "grades": bool}
##   {"type": "rounds", "columns", "tiles": bool}, {"type": "next"}: about a championship or series
## Every block: "width" ("full" / "wide" two thirds / "half" / "third"), "heading".
## The whole graphic: "champ" (championship key), "race" (file, "" = the latest one). A block without
## its own uses these. Drivers: a stored name, "@1" "@2" "@3" (championship place) or "@win" (race winner).
## Data comes from the Reports tables that need no event or driver picked (ReportsView.REPORTS of
## kind "all"), for the season picked ("" = all seasons, for the reports that filter by season).

static var _cache := {}   # "fn|season" -> tables, while history and settings stay the same
static var _cache_key := ""


static func all() -> Array:
	var v = LeagueSettings.get_value("custom_graphics")
	return v if v is Array else []


static func find(id: String) -> Dictionary:
	for g in all():
		if str(g.get("id", "")) == id:
			return g
	return {}


# An id no other custom graphic has.
static func new_id() -> String:
	var n := int(Time.get_unix_time_from_system())
	while not find(str(n)).is_empty():
		n += 1
	return str(n)


# Reports a block can use: [{"name", "fn", "season": bool}]
static func sources() -> Array:
	return ReportsView.REPORTS.filter(func(r): return r["kind"] == "all")


static func source(fn: String) -> Dictionary:
	for r in sources():
		if r["fn"] == fn:
			return r
	return {}


# The tables a report gives for a season (cached).
static func tables(fn: String, season: String) -> Array:
	var key := "%d|%d|%d|%d" % [Elo.revision, Elo.penalty_rev, Profiles.revision, LeagueSettings.revision]
	if key != _cache_key:
		_cache.clear()
		_cache_key = key
	var r := source(fn)
	if r.is_empty():
		return []
	var s := season if r.get("season", false) else ""
	var ck := fn + "|" + s
	if not _cache.has(ck):
		var keep: String = Reports.season
		Reports.season = s
		var t = Reports.call(fn)
		Reports.season = keep
		_cache[ck] = t if t is Array else []
	return _cache[ck]


static func table(fn: String, title: String, season: String) -> Dictionary:
	var ts := tables(fn, season)
	for t in ts:
		if str(t["title"]) == title:
			return t
	return ts[0] if not ts.is_empty() else {}


# A cell as a number for sorting and bars: "+2.3", "-0.5%", "1,234", "6 kg" -> float; null if none.
static func num(v) -> Variant:
	if v is int or v is float:
		return float(v)
	var clock := str(v).strip_edges().split(":")   # a lap or race time, "1:23.456" or "1:02:03": seconds
	if clock.size() in [2, 3] and Array(clock).all(func(p): return p.is_valid_float()):
		var secs := 0.0
		for p in clock:
			secs = secs * 60.0 + p.to_float()
		return secs
	var t := str(v).strip_edges().replace(",", "").replace("%", "").replace("+", "").replace("−", "-")
	var cut := t.find(" ")
	if cut > 0:
		t = t.left(cut)
	if t.is_valid_float():
		return t.to_float()
	return null


static func _cell(v) -> String:
	if v is float:
		return ("%.2f" % v).rstrip("0").rstrip(".")
	return str(v)


# The spec the card draws: {"kind": "custom", "title", "subtitle", "blocks": [drawn blocks]}
static func spec(g: Dictionary, season: String) -> Dictionary:
	var ctx := context(g, season)
	var out := {"kind": "custom", "title": str(g.get("name", "Custom graphic")), "subtitle": _subtitle(g, ctx, season),
		"blocks": [], "empty": false, "tags": ctx["tags"]}
	for raw in g.get("blocks", []):
		var b := _with_champ(raw, ctx)
		match str(b.get("type", "")):
			"table":
				out["blocks"].append(_table_block(b, season))
			"tiles":
				var tiles := []
				for t in b.get("tiles", []):
					tiles.append(_tile(t, season))
				out["blocks"].append({"type": "tiles", "tiles": tiles})
			"text":
				out["blocks"].append({"type": "text", "text": str(b.get("text", "")), "style": str(b.get("style", "normal"))})
			"podium":
				out["blocks"].append(_podium(b, season))
			"chart":
				out["blocks"].append(_chart(b, season))
			"map":
				var prof := {}
				for p in TrackStore.list():
					if str(p["course"]) == str(b.get("course", "")) and not (p.get("map", {}).get("pts", []) as Array).is_empty():
						prof = p
				if prof.is_empty():
					out["blocks"].append({"type": "text", "text": "No telemetry map for this track yet.", "style": "note"})
				else:
					out["blocks"].append({"type": "map", "profile": prof, "course": str(b["course"]),
						"length": float(prof.get("lap", {}).get("length_m", 0.0)) / 1000.0})
			"image":
				out["blocks"].append({"type": "image", "path": str(b.get("path", "")), "height": int(b.get("height", 300))})
			_:
				out["blocks"].append(_data_block(b, ctx))
		out["blocks"][-1]["width"] = str(b.get("width", "full"))
		out["blocks"][-1]["heading"] = str(b.get("heading", ""))
	if out["blocks"].is_empty():
		out["blocks"].append({"type": "text", "text": "Add a block on the left: a table from Reports, number tiles or text.", "style": "note"})
	return out


# "Enduro · Round 6 · Monza" for a race picked, "Enduro GT3 · Season 6" for a championship, else the season.
static func _subtitle(g: Dictionary, ctx: Dictionary, season: String) -> String:
	if str(g.get("race", "")) != "" and not ctx["race"].is_empty():
		return RaceGraphics.subtitle(ctx["race"])
	if ctx["champ"] != "":
		return "%s · %s" % [LeagueSettings.label(ctx["champ"]), ctx["season"]]
	return season if season != "" else "All seasons"


# What the graphic is about: {"season", "champ", "series", "cls", "race" (event or {}), "tags"}.
static func context(g: Dictionary, season: String) -> Dictionary:
	var champ := str(g.get("champ", ""))
	var s := season
	if s == "":   # all seasons: championship blocks take the latest one
		for x in Elo.seasons():
			if not Reports.season_points(str(x)).is_empty():
				s = str(x)
	var ch: Dictionary = Reports.season_points(s).get(champ, {})
	var out := {"season": s, "champ": champ, "series": str(ch.get("series", "")), "cls": str(ch.get("cls", ""))}
	var file := str(g.get("race", ""))
	var race := RaceGraphics.event(file) if file != "" else {}
	if race.is_empty():
		var evs := RaceGraphics.events("race", s, out["series"])
		race = evs[0] if not evs.is_empty() else {}
	out["race"] = race
	out["tags"] = {"season": season, "series": out["series"], "class": LeagueSettings.label(out["cls"]) if out["cls"] != "" else "",
		"rounds": str(int(ch["rounds"])) if not ch.is_empty() else "", "track": str(race.get("course", "")),
		"round": str(RaceGraphics.round_no(race)) if not race.is_empty() and RaceGraphics.round_no(race) > 0 else "",
		"leader": Elo.pretty(who("@1", out)) if champ != "" else ""}
	return out


# A block of an older kind (tables, tiles, podium, chart) with nothing picked follows the graphic's championship.
static func _with_champ(raw: Dictionary, ctx: Dictionary) -> Dictionary:
	if ctx["champ"] == "":
		return raw
	var b := raw.duplicate(true)
	if str(b["type"]) == "chart" and str(b.get("champ", "")) == "":
		b["champ"] = ctx["champ"]
	for t in (b.get("tiles", []) if str(b["type"]) == "tiles" else [b]):
		if t is Dictionary and t.has("report") and str(t.get("table", "")) == "":
			t["table"] = champ_table(str(t["report"]), ctx)
	return b


# The table of a report that is about the graphic's championship, or its class ("" = none).
static func champ_table(fn: String, ctx: Dictionary) -> String:
	var titles := tables(fn, ctx["season"]).map(func(t): return str(t["title"]))
	for want in [ctx["champ"], ctx["cls"]]:
		if want != "" and titles.has(want):
			return want
	for t in titles:
		if ctx["cls"] != "" and t.contains(ctx["cls"]):
			return t
	return ""


# A driver as a block names one: "@1".."@3" = that place in the championship, "@win" = the race's winner.
static func who(ref: String, ctx: Dictionary) -> String:
	if ref == "" or ref.begins_with("@"):
		if ref == "@win":
			for x in RaceGraphics.result(str(ctx["race"].get("file", "")), ctx["cls"]):
				return str(x["rows"][0]["id"])
			return ""
		var names := RaceGraphics.standing_names(ctx["season"], ctx["champ"])
		var i := maxi(int(ref.trim_prefix("@")), 1) - 1
		return str(names[i]) if i < names.size() else ""
	return ref


static func _nothing(why: String) -> Dictionary:
	return {"type": "text", "text": why, "style": "note"}


static func _data_block(b: Dictionary, g_ctx: Dictionary) -> Dictionary:
	var ctx := g_ctx
	if str(b.get("champ", "")) != "" or str(b.get("race", "")) != "":   # the block's own championship or race
		ctx = context({"champ": b["champ"] if str(b.get("champ", "")) != "" else g_ctx["champ"],
			"race": b["race"] if str(b.get("race", "")) != "" else ("" if str(b.get("champ", "")) != "" else str(g_ctx["race"].get("file", "")))}, g_ctx["season"])
	var file := str(ctx["race"].get("file", ""))
	var cols = b.get("columns", null)
	match str(b.get("type", "")):
		"result":
			var classes := RaceGraphics.result(file, ctx["cls"])
			if classes.is_empty():
				return _nothing("Race result: no race of this championship yet.")
			return {"type": "result", "classes": classes, "columns": cols if cols != null else RaceGraphics.RESULT_DEFAULT, "rows": int(b.get("rows", 10))}
		"grid":
			var classes := RaceGraphics.grid(file, ctx["cls"])
			if classes.is_empty():
				return _nothing("Starting grid: no qualifying of this championship yet.")
			return {"type": "grid", "classes": classes, "columns": cols if cols != null else RaceGraphics.GRID_DEFAULT}
		"pace":
			var classes := RaceGraphics.pace(file, ctx["cls"])
			return {"type": "pace", "classes": classes, "rows": int(b.get("rows", 5))} if not classes.is_empty() else _nothing("Race pace: no lap data for this race.")
		"highlights":
			var list := []
			for x in RaceRecap.build(file).get("classes", []):
				if ctx["cls"] == "" or str(x["cls"]) == ctx["cls"]:
					for h in GraphicCard.pick_highlights(x["highlights"], cols):
						list.append({"tag": h["tag"], "name": Elo.pretty(str(h["name"])), "text": h["text"]})
			return {"type": "highlights", "list": list.slice(0, int(b.get("rows", 5)))} if not list.is_empty() else _nothing("Highlights: no race yet.")
		"rounds":
			var series: String = ctx["series"] if ctx["series"] != "" else Elo.series_of(ctx["race"]) if not ctx["race"].is_empty() else ""
			var d := RaceGraphics.rounds(ctx["season"], series)
			if (d["classes"] as Array).is_empty():
				return _nothing("Season round by round: no races yet.")
			return {"type": "rounds", "data": d, "columns": cols if cols != null else RaceGraphics.ROUNDS_DEFAULT, "tiles": bool(b.get("tiles", true))}
		"next":
			return {"type": "next", "race": RaceGraphics.next_race(ctx["season"], ctx["series"] if ctx["series"] != "" else Elo.series_of(ctx["race"]), ctx["cls"])}
	if ctx["champ"] == "":
		return _nothing("%s: pick a championship under Whole graphic." % NAMES.get(str(b.get("type", "")), "Block"))
	var key: String = ctx["champ"]
	match str(b.get("type", "")):
		"standings":
			var ch: Dictionary = Reports.season_points(ctx["season"]).get(key, {})
			var rows := []
			var names := RaceGraphics.standing_names(ctx["season"], key)
			var team_of := {}
			for t in LeagueSettings.get_value("teams"):
				if "Season %s" % str(int(t.get("season", 0))) == ctx["season"] and str(t.get("cls", "")) == ctx["cls"]:
					for d in t.get("drivers", []):
						team_of[str(d)] = str(t.get("name", ""))
			for i in mini(int(b.get("rows", 10)), names.size()):
				rows.append(_standing_row(i, names[i], ch["drivers"][names[i]], int(ch["drivers"][names[0]]["points"]), ctx["cls"], team_of))
			return {"type": "standings", "rows": rows, "columns": cols if cols != null else ["gap", "wins", "pod"]} if not rows.is_empty() else _nothing("Standings: no races yet.")
		"h2h":
			var d := RaceGraphics.h2h(ctx["season"], key, who(str(b.get("a", "@1")), ctx), who(str(b.get("b", "@2")), ctx))
			return {"type": "h2h", "duel": d, "columns": cols if cols != null else RaceGraphics.H2H_DEFAULT, "by_round": bool(b.get("by_round", true))} if not d.is_empty() \
				else _nothing("Head to head: pick two drivers of this championship.")
		"driver_rounds":
			var d := RaceGraphics.driver_rounds(ctx["season"], key, who(str(b.get("driver", "@1")), ctx))
			return {"type": "driver_rounds", "rounds": d} if not d.is_empty() else _nothing("Round by round: no races yet.")
		"driver":
			var nm := who(str(b.get("driver", "@1")), ctx)
			if nm == "":
				return _nothing("Driver numbers: no driver.")
			var st := RaceGraphics.stats(nm, ctx["cls"], ctx["season"], ctx["series"])
			var tiles := []
			for k in (cols if cols != null else ["races", "wins", "pod", "poles", "avg", "race_rating"]):
				if st.has(k):
					tiles.append(st[k])
			var grades := DriverGrades.driver(nm, ctx["cls"]).filter(func(x): return int(x["grade"]) > 0) if bool(b.get("grades", false)) else []
			return {"type": "driver", "tiles": tiles, "grades": grades, "grade_class": ctx["cls"]}
	return _nothing("Unknown block (made with a newer version?)")


const NAMES := {"table": "Table from a report", "tiles": "Number tiles", "text": "Text", "podium": "Podium", "chart": "Points chart", "map": "Track map", "image": "Picture",
	"result": "Race result", "grid": "Starting grid", "highlights": "Race highlights", "pace": "Race pace", "standings": "Standings", "h2h": "Head to head",
	"driver_rounds": "Driver, round by round", "driver": "Driver numbers", "rounds": "Season round by round", "next": "Next race"}


static func _standing_row(i: int, id: String, e: Dictionary, top: int, cls: String, team_of: Dictionary) -> Dictionary:
	var last := PackedStringArray()
	for x in (e["by_round"] as Array).slice(-3):
		last.append("P%d" % int(x["pos"]) if int(x["pos"]) > 0 else "-")
	var rt := RaceGraphics.rating_of(id, cls, "race")
	return {"pos": i + 1, "name": Elo.pretty(id), "cells": {"points": int(e["points"]), "gap": "-%d" % (top - int(e["points"])) if i > 0 else "", "wins": e["wins"], "pod": e["pod"],
		"poles": e["poles"], "p2": e["p2"], "p3": e["p3"], "races": e["races"], "dnfs": e["dnfs"], "avg": "%.1f" % (float(e["points"]) / maxi(int(e["races"]), 1)),
		"drop": "-%d" % int(e["dropped"]) if int(e["dropped"]) > 0 else "-", "kg": int(e["ballast"]) if int(e["ballast"]) > 0 else "-", "rating": rt, "last3": "  ".join(last), "team": team_of.get(id, "-")}}


static func _table_block(b: Dictionary, season: String) -> Dictionary:
	var t := table(str(b.get("report", "")), str(b.get("table", "")), season)
	if t.is_empty():
		return {"type": "text", "text": "Nothing in this report yet.", "style": "note"}
	var heads: Array = t["headers"]
	var want: Array = b.get("columns", [])
	var idx := []
	for i in heads.size():
		if want.is_empty() or want.has(str(heads[i])):
			idx.append(i)
	if not want.is_empty():   # in the order picked
		idx.sort_custom(func(a, c): return want.find(str(heads[a])) < want.find(str(heads[c])))
	var rows: Array = (t["rows"] as Array).duplicate()
	var si := heads.find(str(b.get("sort", "")))
	if si >= 0:
		var desc := bool(b.get("desc", true))
		rows.sort_custom(func(x, y):
			var a = num(x[si]) if si < x.size() else null
			var c = num(y[si]) if si < y.size() else null
			if a == null and c == null:
				return str(x[si]) < str(y[si]) if not desc else str(x[si]) > str(y[si])
			if a == null:
				return false
			if c == null:
				return true
			return a > c if desc else a < c)
	var n := int(b.get("rows", 10))
	if n > 0:
		rows = rows.slice(0, n)
	var bi := heads.find(str(b.get("bar", "")))
	var top := 0.0
	if bi >= 0:
		for r in rows:
			var v = num(r[bi]) if bi < r.size() else null
			if v != null:
				top = maxf(top, absf(v))
	var out_rows := []
	for r in rows:
		var cells := []
		var bar := -1.0
		for i in idx:
			cells.append(_cell(r[i]) if i < r.size() else "")
		if bi >= 0 and top > 0.0:
			var v = num(r[bi]) if bi < r.size() else null
			bar = maxf(float(v), 0.0) / top if v != null else 0.0
		out_rows.append({"cells": cells, "bar": bar})
	return {"type": "table", "headers": idx.map(func(i): return str(heads[i])), "rows": out_rows,
		"bar_col": idx.find(bi), "note": str(t.get("note", "")) if bool(b.get("note", false)) else ""}


static func _tile(t: Dictionary, season: String) -> Dictionary:
	var tb := table(str(t.get("report", "")), str(t.get("table", "")), season)
	var label := str(t.get("label", ""))
	if tb.is_empty():
		return {"value": "-", "label": label, "line": ""}
	var heads: Array = tb["headers"]
	var ci := heads.find(str(t.get("column", "")))
	if label == "" and ci >= 0:
		label = str(heads[ci])
	if ci < 0:   # no column: how many rows
		return {"value": str((tb["rows"] as Array).size()), "label": label if label != "" else str(tb["title"]), "line": ""}
	var best: Array = []
	var bv = null
	for r in tb["rows"]:
		var v = num(r[ci]) if ci < r.size() else null
		if v != null and (bv == null or (v < bv if bool(t.get("low", false)) else v > bv)):
			bv = v
			best = r
	if best.is_empty():
		return {"value": "-", "label": label, "line": ""}
	var who := ""   # the row's first text cell: usually the driver
	for k in best.size():
		if k != ci and num(best[k]) == null and str(best[k]) != "":
			who = str(best[k])
			break
	return {"value": _cell(best[ci]), "label": label, "line": who}


static func _podium(b: Dictionary, season: String) -> Dictionary:
	var tb := table(str(b.get("report", "")), str(b.get("table", "")), season)
	var heads: Array = tb.get("headers", [])
	var ci := heads.find(str(b.get("column", "")))
	if tb.is_empty() or ci < 0:
		return {"type": "text", "text": "Podium: pick a report and a column.", "style": "note"}
	var rows: Array = (tb["rows"] as Array).filter(func(r): return ci < r.size() and num(r[ci]) != null)
	var low := bool(b.get("low", false))
	rows.sort_custom(func(x, y): return float(num(x[ci])) < float(num(y[ci])) if low else float(num(x[ci])) > float(num(y[ci])))
	var places := []
	for r in rows.slice(0, 3):
		var who := ""
		for k in r.size():
			if k != ci and num(r[k]) == null and str(r[k]) != "":
				who = str(r[k])
				break
		places.append({"name": who, "value": _cell(r[ci])})
	return {"type": "podium", "places": places, "label": str(b.get("label", "")) if str(b.get("label", "")) != "" else str(heads[ci])}


static func _chart(b: Dictionary, season: String) -> Dictionary:
	var key := str(b.get("champ", ""))
	if season == "" or key == "" or not Reports.season_points(season).has(key):
		return {"type": "text", "text": "Points chart: pick a season and a championship.", "style": "note"}
	# the season recap's timeline: points after every round, dropped rounds taken off as they apply
	var tl: Dictionary = SeasonRecap.build(season, key).get("timeline", {})
	var lines := []
	for l in (tl.get("lines", []) as Array).slice(0, clampi(int(b.get("top", 5)), 1, 8)):
		var nm := Elo.pretty(str(l["name"]))
		var parts := nm.split(" ", false)
		if nm.length() > 14 and parts.size() > 1:   # room at the end of the line: "P. Brazeau"
			nm = parts[0].left(1) + ". " + " ".join(parts.slice(1))
		lines.append({"name": nm, "points": l["points"]})
	if lines.is_empty():
		return {"type": "text", "text": "No results in this championship yet.", "style": "note"}
	return {"type": "chart", "lines": lines, "rounds": tl.get("rounds", [])}


# A custom graphic as a file to share: the graphic and its Customise texts.
static func export_json(g: Dictionary) -> String:
	var customs = LeagueSettings.get_value("graphic_custom")
	var texts = customs.get("custom:" + str(g["id"]), {}) if customs is Dictionary else {}
	return JSON.stringify({"grid_ledger_graphic": 1, "graphic": g, "texts": texts}, "\t")


# Adds a shared graphic under a new id; returns the new id, or "" when the file is not one.
static func import_json(text: String) -> String:
	var d = JSON.parse_string(text)
	if not d is Dictionary or not d.has("grid_ledger_graphic") or not d.get("graphic") is Dictionary:
		return ""
	var g: Dictionary = d["graphic"].duplicate(true)
	if not g.get("blocks") is Array:
		return ""
	g["id"] = new_id()
	var changes := {"custom_graphics": all() + [g]}
	if d.get("texts") is Dictionary and not (d["texts"] as Dictionary).is_empty():
		var c = LeagueSettings.get_value("graphic_custom")
		c = c.duplicate(true) if c is Dictionary else {}
		c["custom:" + g["id"]] = d["texts"]
		changes["graphic_custom"] = c
	LeagueSettings.save_keys(changes)
	return g["id"]
