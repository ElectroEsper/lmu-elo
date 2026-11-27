class_name Licence
extends RefCounted
## Penalty types and licence points (Settings > Penalties & licence). A league names its own
## penalty types, each with a race penalty (time, places, disqualification or none) and licence
## points. Points are kept per driver for the whole league or per series, expire after N races the
## driver started, after N days, at the season's end or never, and thresholds the league names
## (warning, qualifying ban, race ban) are crossed as they add up. Bans are for the driver's next
## race in the same scope; a race ban can clear the points once served.
## Licence points never change ratings, standings or results: they are read from the penalties
## (Elo.penalty_ledger) and the races in Elo.history, nothing else.

const ACTIONS := [["warning", "Warning"], ["quali_ban", "Qualifying ban"], ["race_ban", "Race ban"]]
const EFFECTS := [["time", "Time penalty"], ["places", "Drop positions"], ["dsq", "Disqualify"], ["none", "No race penalty"]]
const EXPIRES := [["races", "After N races the driver started"], ["days", "After N days"], ["season", "At the end of the season"], ["never", "Never"]]

# The named list from Settings > Penalties & licence > Load a preset list
const PRESET_TYPES := [
	{"name": "Track limits (repeated)", "type": "time", "value": 5, "lp": 1},
	{"name": "Avoidable contact", "type": "time", "value": 5, "lp": 2},
	{"name": "Causing a collision", "type": "time", "value": 10, "lp": 3},
	{"name": "Unsafe rejoin", "type": "time", "value": 10, "lp": 3},
	{"name": "Ignoring blue flags", "type": "places", "value": 1, "lp": 1},
	{"name": "Overtaking under yellow", "type": "places", "value": 1, "lp": 2},
	{"name": "Not serving a penalty", "type": "dsq", "value": 0, "lp": 5},
	{"name": "Warning only", "type": "none", "value": 0, "lp": 1},
]

static var _cache := {}
static var _cache_key := ""


# ---------- settings ----------
static func types() -> Array:
	var out := []
	for t in LeagueSettings.get_value("penalty_types"):
		if t is Dictionary and str(t.get("name", "")).strip_edges() != "":
			var ty := str(t.get("type", "time"))
			if ty not in ["time", "places", "dsq", "none"]:
				ty = "time"
			out.append({"name": str(t["name"]).strip_edges(), "type": ty,
				"value": 0 if ty in ["dsq", "none"] else maxi(int(t.get("value", 1)), 1), "lp": maxi(int(t.get("lp", 0)), 0)})
	return out


static func type_named(n: String) -> Dictionary:
	for t in types():
		if t["name"] == n:
			return t
	return {}


static func cfg() -> Dictionary:
	var c: Dictionary = LeagueSettings.DEFAULTS["licence"].duplicate(true)
	var saved = LeagueSettings.get_value("licence")
	if saved is Dictionary:
		c.merge(saved, true)
	c["enabled"] = bool(c["enabled"])
	c["mode"] = "lose" if str(c["mode"]) == "lose" else "collect"
	c["start"] = maxi(int(c["start"]), 1)
	c["scope"] = "series" if str(c["scope"]) == "series" else "league"
	if str(c["expire"]) not in ["races", "days", "season", "never"]:
		c["expire"] = "never"
	c["n"] = maxi(int(c["n"]), 1)
	var th := []
	for t in c["thresholds"]:
		if t is Dictionary:
			var act := str(t.get("action", "warning"))
			th.append({"at": int(t.get("at", 0)), "name": str(t.get("name", "")).strip_edges(),
				"action": act if act in ["warning", "quali_ban", "race_ban"] else "warning"})
	# in reaching order: collected points going up, or points left going down
	th.sort_custom(func(a, b): return a["at"] < b["at"] if c["mode"] == "collect" else a["at"] > b["at"])
	for t in th:
		if t["name"] == "":
			t["name"] = action_name(t["action"])
	c["thresholds"] = th
	c["ban_clears"] = bool(c["ban_clears"])
	return c


static func on() -> bool:
	return bool(cfg()["enabled"])


static func action_name(a: String) -> String:
	for x in ACTIONS:
		if x[0] == a:
			return x[1]
	return a


# Points as the league shows them: collected (0 up) or left (start down).
static func shown(c: Dictionary, pts: int) -> int:
	return pts if c["mode"] == "collect" else int(c["start"]) - pts


static func reached(c: Dictionary, t: Dictionary, pts: int) -> bool:
	return pts >= int(t["at"]) if c["mode"] == "collect" else int(c["start"]) - pts <= int(t["at"])


# A penalty's licence points ("lp"), 0 for one applied before licence points existed.
static func lp(p: Dictionary) -> int:
	return maxi(int(p.get("lp", 0)), 0)


# ---------- the ledger of points ----------
# Every driver's licence as it stands after the latest race (or before the race with index
# `before_file` when given, for the Import check): {"drivers": {key: {...}}, "config": cfg()}.
# key = stored name (scope league) or "series|stored name" (scope series). Per driver:
# {"driver", "series", "pts" (collected, active), "shown", "level" (threshold name or ""),
#  "items": [{"file", "time", "lp", "kind", "left"}], "pending": [{"action", "name", "from"}],
#  "log": [{"file", "time", "what", "pts"}]}
static func state() -> Dictionary:
	var key := "%d|%d|%d" % [LeagueSettings.revision, Elo.history.size(), Elo.penalty_rev]
	if key == _cache_key:
		return _cache
	_cache = compute()
	_cache_key = key
	return _cache


static func compute(now := -1) -> Dictionary:
	var c := cfg()
	if now < 0:
		now = int(Time.get_unix_time_from_system())
	# races, oldest first
	var events := []
	for h in Elo.history:
		var starters := {}
		for ch in h["changes"]:
			if ch["sess"] == "race":
				starters[Elo.resolve(str(ch["driver"]))] = true
		if starters.is_empty():
			continue
		var file := str(h["file"])
		events.append({"file": file, "time": int(h.get("time", 0)), "series": Elo.series_code(file),
			"season": Elo.season_number(file), "starters": starters})
	events.sort_custom(func(a, b): return a["time"] < b["time"])
	var pens := {}   # file -> [penalty] with points
	var ledger := Elo.penalty_ledger()
	for file in ledger:
		var mine := []
		for p in ledger[file].get("penalties", []):
			if lp(p) > 0:
				mine.append(p)
		if not mine.is_empty():
			pens[file] = mine
	var groups := [""]
	if c["scope"] == "series":
		groups = []
		for e in events:
			if not groups.has(e["series"]):
				groups.append(e["series"])
	var drivers := {}
	for g in groups:
		var evs := events.filter(func(e): return c["scope"] == "league" or e["series"] == g)
		var st := {}   # driver -> record
		var rec := func(d: String) -> Dictionary:
			if not st.has(d):
				st[d] = {"driver": d, "series": g, "pts": 0, "items": [], "pending": [], "log": [], "bans": []}
			return st[d]
		var total := func(r: Dictionary) -> int:
			var s := 0
			for it in r["items"]:
				s += int(it["lp"])
			return s
		for e in evs:
			# bans from earlier races are served now (the driver's next race in the scope)
			for d in st:
				var r: Dictionary = st[d]
				if r["pending"].is_empty():
					continue
				for b in r["pending"]:
					r["bans"].append({"action": b["action"], "name": b["name"], "from": b["from"], "at": e["file"],
						"raced": e["starters"].has(d)})
					r["log"].append({"file": e["file"], "time": e["time"], "what": "%s served%s" % [b["name"],
						" (but raced)" if e["starters"].has(d) and b["action"] == "race_ban" else ""], "pts": total.call(r)})
					if b["action"] == "race_ban" and c["ban_clears"]:
						r["items"].clear()
						r["log"].append({"file": e["file"], "time": e["time"], "what": "points cleared", "pts": 0})
				r["pending"].clear()
			# days and season expiry
			for d in st:
				var r: Dictionary = st[d]
				var keep := []
				for it in r["items"]:
					var gone := false
					if c["expire"] == "days":
						gone = e["time"] - int(it["time"]) >= int(c["n"]) * 86400
					elif c["expire"] == "season":
						gone = int(e["season"]) > int(it["season"])
					if gone:
						r["log"].append({"file": e["file"], "time": e["time"], "what": "%d expired" % int(it["lp"]), "pts": -1})
					else:
						keep.append(it)
				r["items"] = keep
			# this race's penalties, then any threshold crossed
			var by_d := {}
			for p in pens.get(e["file"], []):
				var d := Elo.resolve(str(p["driver"]))
				if not by_d.has(d):
					by_d[d] = []
				by_d[d].append(p)
			for d in by_d:
				var r: Dictionary = rec.call(d)
				var before: int = total.call(r)
				for p in by_d[d]:
					r["items"].append({"file": e["file"], "time": e["time"], "season": e["season"], "lp": lp(p),
						"kind": str(p.get("kind", "")), "count": 0})
				var after: int = total.call(r)
				r["log"].append({"file": e["file"], "time": e["time"], "what": "+%d" % (after - before), "pts": after})
				var worst := {}
				for t in c["thresholds"]:
					if reached(c, t, after) and not reached(c, t, before):
						r["log"].append({"file": e["file"], "time": e["time"], "what": "reached " + t["name"], "pts": after})
						if t["action"] != "warning" and (worst.is_empty() or t["action"] == "race_ban"):
							worst = t
				if not worst.is_empty():
					r["pending"].append({"action": worst["action"], "name": worst["name"], "from": e["file"]})
			# "after N races the driver started": this race counts for points from earlier races
			if c["expire"] == "races":
				for d in st:
					if not e["starters"].has(d):
						continue
					var r: Dictionary = st[d]
					var keep := []
					for it in r["items"]:
						if it["file"] != e["file"]:
							it["count"] = int(it["count"]) + 1
						if int(it["count"]) >= int(c["n"]):
							r["log"].append({"file": e["file"], "time": e["time"], "what": "%d expired" % int(it["lp"]), "pts": -1})
						else:
							keep.append(it)
					r["items"] = keep
		# days expiry up to today
		for d in st:
			var r: Dictionary = st[d]
			if c["expire"] == "days":
				r["items"] = r["items"].filter(func(it): return now - int(it["time"]) < int(c["n"]) * 86400)
			r["pts"] = total.call(r)
			r["shown"] = shown(c, int(r["pts"]))
			r["level"] = ""
			for t in c["thresholds"]:
				if reached(c, t, int(r["pts"])):
					r["level"] = t["name"]
			for it in r["items"]:
				it["left"] = _left_text(c, it, now)
			drivers[(g + "|" + d) if c["scope"] == "series" else d] = r
	return {"drivers": drivers, "config": c}


static func _left_text(c: Dictionary, it: Dictionary, now: int) -> String:
	match str(c["expire"]):
		"races":
			var k := int(c["n"]) - int(it["count"])
			return "expire after %s" % ("next race" if k == 1 else "%d more races" % k)
		"days":
			var days := int(c["n"]) - int((now - int(it["time"])) / 86400)
			return "expire in %d day%s" % [days, "" if days == 1 else "s"]
		"season":
			return "expire at the season's end"
	return "never expire"


# One driver's record ({} when they have no points); series = code, used with scope series.
static func of(driver: String, series := "") -> Dictionary:
	var s := state()
	var d := Elo.resolve(driver)
	if s["config"]["scope"] == "series":
		return s["drivers"].get(series + "|" + d, {})
	return s["drivers"].get(d, {})


# Bans waiting for the driver's next race: [{"action", "name", "from"}] (series: the race's
# series code, for scope series).
static func pending(driver: String, series := "") -> Array:
	if not on():
		return []
	return of(driver, series).get("pending", [])


# "2 to a race ban · 3 expire after next race": what comes next for a driver's record.
static func next_text(r: Dictionary) -> String:
	var c: Dictionary = state()["config"]
	var parts := PackedStringArray()
	for b in r.get("pending", []):
		parts.append("%s next race" % b["name"])
	for t in c["thresholds"]:
		if not reached(c, t, int(r.get("pts", 0))):
			var need := int(t["at"]) - int(r["pts"]) if c["mode"] == "collect" else int(r["pts"]) - (int(c["start"]) - int(t["at"]))
			parts.append("%d to %s" % [absi(need), t["name"].to_lower() if t["name"] == action_name(t["action"]) else t["name"]])
			break
	var soon := 0
	var soon_text := ""
	for it in r.get("items", []):
		var lt := str(it.get("left", ""))
		if soon_text == "" or lt == soon_text:
			soon_text = lt
			soon += int(it["lp"])
	if soon > 0 and c["expire"] != "never":
		parts.append("%d %s" % [soon, soon_text])
	return " · ".join(parts)


# Drivers with points or a pending ban, worst first: [record].
static func watch_list() -> Array:
	var out := []
	for k in state()["drivers"]:
		var r: Dictionary = state()["drivers"][k]
		if int(r["pts"]) > 0 or not r["pending"].is_empty():
			out.append(r)
	out.sort_custom(func(a, b):
		if a["pending"].size() != b["pending"].size():
			return a["pending"].size() > b["pending"].size()
		return int(a["pts"]) > int(b["pts"]))
	return out


# What adding `add` points for a driver would do, before applying: {"from", "to", "crossed": [names]}
# (shown values).
static func preview(driver: String, series: String, add: int) -> Dictionary:
	var c := cfg()
	var r := of(driver, series)
	var pts := int(r.get("pts", 0))
	var crossed := []
	for t in c["thresholds"]:
		if reached(c, t, pts + add) and not reached(c, t, pts):
			crossed.append(t)
	return {"from": shown(c, pts), "to": shown(c, pts + add), "crossed": crossed}


# Penalties applied before licence points (no "kind"): [{"file", "p"}], newest race first.
static func untyped() -> Array:
	var out := []
	var ledger := Elo.penalty_ledger()
	for i in range(Elo.history.size() - 1, -1, -1):
		var file := str(Elo.history[i]["file"])
		if not ledger.has(file):
			continue
		for p in ledger[file].get("penalties", []):
			if not p.has("kind"):
				out.append({"file": file, "p": p})
	return out


# Reports > Licence points: [row] for the table.
static func report_rows() -> Array:
	var rows := []
	var c: Dictionary = state()["config"]
	for k in state()["drivers"]:
		var r: Dictionary = state()["drivers"][k]
		var served := PackedStringArray()
		for b in r["bans"]:
			served.append("%s (%s)%s" % [b["name"], str(b["at"]).get_basename(), " - raced" if b["raced"] and b["action"] == "race_ban" else ""])
		rows.append({"driver": r["driver"], "series": r["series"], "pts": int(r["pts"]), "shown": int(r["shown"]),
			"level": r["level"], "next": next_text(r), "served": ", ".join(served),
			"total": r["log"].filter(func(x): return str(x["what"]).begins_with("+")).reduce(func(a, x): return a + int(str(x["what"]).substr(1)), 0)})
	rows.sort_custom(func(a, b): return a["pts"] > b["pts"] if a["pts"] != b["pts"] else a["total"] > b["total"])
	return rows
