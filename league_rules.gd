class_name LeagueRules
extends RefCounted
## Championship rules (Settings > Rules): one rule set per series, from a season on. When a
## league's rules change, a new rule set starts from that season, so past seasons keep the rules
## they were raced under. A rule set with series "" covers every series without one of its own.
##
## A rule set: {
##   "name", "series" (code, "" = any), "from" (season number),
##   "points": [P1, P2, ...] (class finish), "class_points": {class: [..]} (overrides by class),
##   "quali_points": [P1, P2, ...] (class qualifying; [] = none),
##   "bonus": {"pole", "fastest", "led", "most_led", "finish"} (points each),
##   "round_x": {"<round>": factor} (e.g. {"6": 2.0} = double points in round 6),
##   "min_laps": laps needed to score, "min_pct": % of the class winner's laps needed (0 = off),
##   "dnf_scores": a retirement scores its classified place (false = 0 points),
##   "drop_rounds", "drop_after" (drops count once more than this many rounds are done),
##   "tie": countback order after points: "wins", "p2".."p10", "poles", "last" (best latest
##          result), "dnfs" (fewer), "races" (more),
##   "team_best": drivers of a team counted per round (0 = all, after their own drops),
##   "ballast": {"mode": "added" | "last" | "standing", "reset": "season" | "never",
##          "dnf": "last" | "none" | "classified", "carry_class": bool,
##          "classes": {class: {"table": [P1, P2, ..., last = that place or lower], "min", "max"}}},
##   "race": {"fuel", "tyre", "pits", "min_stops"} (server multipliers and pit rules),
##   "rounds": rounds in a season }
## No saved rule sets yet: they come from the settings used before 1.2.0 (points, dropped
## rounds, success ballast, race rules, rounds per season), so nothing changes on update.

const TIE_FIELDS := {"wins": "Wins", "p2": "2nd places", "p3": "3rd places", "p4": "4th places", "p5": "5th places",
	"p6": "6th places", "poles": "Poles", "last": "Best latest result", "dnfs": "Fewer retirements", "races": "More races"}

const OOFS_POINTS := [50, 47, 44, 41, 38, 35, 34, 33, 32, 31, 30, 29, 28, 27, 26, 25, 24, 23, 22, 21,
	20, 19, 18, 17, 16, 15, 14, 13, 12, 11, 10, 9, 8, 7, 6, 5, 4, 3, 2, 1]

# Starting points for a new rule set: every value stays editable.
const PRESETS := {
	"OOFS Racing": {"points": OOFS_POINTS, "quali_points": [], "bonus": {}, "drop_rounds": 1, "drop_after": 2,
		"tie": ["wins", "p2", "p3", "poles"], "dnf_scores": true, "min_laps": 1,
		"ballast": {"mode": "added", "reset": "season", "dnf": "last", "carry_class": true,
			"classes": {"GT3": {"table": [15, 10, 5, 0, -5, -10, -15], "min": 0, "max": 45},
				"Hyper": {"table": [10, 5, 2, 0, -2, -5, -10], "min": 0, "max": 30},
				"LMP3": {"table": [10, 5, 2, 0, -2, -5, -10], "min": 0, "max": 30}}}},
	"F1-style (25-18-15...)": {"points": [25, 18, 15, 12, 10, 8, 6, 4, 2, 1], "quali_points": [], "bonus": {"fastest": 1},
		"drop_rounds": 0, "drop_after": 0, "tie": ["wins", "p2", "p3", "p4", "p5", "p6"], "dnf_scores": true, "min_laps": 1,
		"ballast": {"mode": "added", "reset": "season", "dnf": "last", "carry_class": true, "classes": {}}},
	"IMSA-style (350-320-300...)": {"points": [350, 320, 300, 280, 260, 250, 240, 230, 220, 210, 200, 190, 180, 170, 160, 150,
		140, 130, 120, 110, 100, 90, 80, 70, 60, 50, 40, 30, 20, 10], "quali_points": [35, 32, 30, 28, 26, 25, 24, 23, 22, 21, 20],
		"bonus": {}, "drop_rounds": 0, "drop_after": 0, "tie": ["wins", "p2", "p3", "poles"], "dnf_scores": true, "min_laps": 1,
		"ballast": {"mode": "added", "reset": "season", "dnf": "last", "carry_class": true, "classes": {}}},
	"Endurance (points x2 in the final)": {"points": [25, 18, 15, 12, 10, 8, 6, 4, 2, 1], "quali_points": [], "bonus": {"pole": 1},
		"round_x_final": 2.0, "drop_rounds": 0, "drop_after": 0, "tie": ["wins", "p2", "p3", "poles"], "dnf_scores": true,
		"min_laps": 1, "min_pct": 70,
		"ballast": {"mode": "added", "reset": "season", "dnf": "last", "carry_class": true, "classes": {}}},
	"Blank": {"points": [10, 8, 6, 5, 4, 3, 2, 1], "quali_points": [], "bonus": {}, "drop_rounds": 0, "drop_after": 0,
		"tie": ["wins", "p2", "p3"], "dnf_scores": true, "min_laps": 1,
		"ballast": {"mode": "added", "reset": "season", "dnf": "last", "carry_class": true, "classes": {}}},
}

static var _cache_rev := -1
static var _cache: Array = []


# Every rule set, with missing values filled in (saved ones, or the ones made from the settings
# used before 1.2.0).
static func all() -> Array:
	if _cache_rev == LeagueSettings.revision:
		return _cache
	var saved = LeagueSettings.get_value("rule_sets")
	var raw: Array = saved if saved is Array and not (saved as Array).is_empty() else from_legacy()
	_cache = []
	for rs in raw:
		if rs is Dictionary:
			_cache.append(normalized(rs))
	_cache_rev = LeagueSettings.revision
	return _cache


# The rule set a series ran under in a season (season 0 = the latest rule set of the series).
# series: the code ("mc"), or the name shown ("Enduro"). Falls back to the "any series" set,
# then to the defaults.
static func for_series(series: String, season: int) -> Dictionary:
	var code := series
	var named := LeagueSettings.series_code(series)
	if named != "":
		code = named
	for wanted in [code, ""]:
		var best := {}
		for rs in all():
			if str(rs["series"]) != wanted:
				continue
			if season > 0 and int(rs["from"]) > season:
				continue
			if best.is_empty() or int(rs["from"]) >= int(best["from"]):
				best = rs
		if not best.is_empty():
			return best
		if wanted == "":
			break
	# no rule set for this series (or none asked for): the league's latest rules, marked as a
	# fallback (race rules are series-specific, so LeagueSettings.rules_for gives x1 then)
	var latest := {}
	for rs in all():
		if (season <= 0 or int(rs["from"]) <= season) and (latest.is_empty() or int(rs["from"]) > int(latest["from"])):
			latest = rs
	if latest.is_empty() and not all().is_empty():
		latest = all()[0]
	if latest.is_empty():
		return normalized({})
	var out: Dictionary = latest.duplicate()
	out["_fallback"] = true
	return out


# The rule set of a season by its name ("Season 6") and a series name or code.
static func for_season(season_name: String, series: String) -> Dictionary:
	return for_series(series, season_number(season_name))


static func season_number(season_name: String) -> int:
	var rx := RegEx.create_from_string("(\\d+)")
	var m := rx.search(season_name)
	return int(m.get_string(1)) if m != null else 0


static func normalized(rs: Dictionary) -> Dictionary:
	var out := {"name": "", "series": "", "from": 1, "points": OOFS_POINTS.duplicate(), "class_points": {},
		"quali_points": [], "bonus": {}, "round_x": {}, "min_laps": 1, "min_pct": 0, "dnf_scores": true,
		"drop_rounds": 0, "drop_after": 0, "tie": ["wins", "p2", "p3", "poles"], "team_best": 0,
		"ballast": {}, "race": {}, "rounds": 6}
	for k in rs:
		out[k] = rs[k]
	var b: Dictionary = {"mode": "added", "reset": "season", "dnf": "last", "carry_class": true, "classes": {}}
	for k in out["ballast"]:
		b[k] = out["ballast"][k]
	out["ballast"] = b
	var r: Dictionary = {"fuel": 1.0, "tyre": 1.0, "pits": false, "min_stops": 0}
	for k in out["race"]:
		r[k] = out["race"][k]
	out["race"] = r
	for k in ["pole", "fastest", "led", "most_led", "finish"]:
		out["bonus"][k] = int(out["bonus"].get(k, 0))
	out["points"] = (out["points"] as Array).map(func(p): return int(p))
	out["quali_points"] = (out["quali_points"] as Array).map(func(p): return int(p))
	out["from"] = maxi(int(out["from"]), 1)
	return out


# A new rule set from a preset, for a series and a first season.
static func from_preset(preset: String, series: String, from: int) -> Dictionary:
	var p: Dictionary = PRESETS.get(preset, PRESETS["Blank"]).duplicate(true)
	var rs := normalized(p)
	if p.has("round_x_final"):
		rs["round_x"] = {str(int(rs["rounds"])): float(p["round_x_final"])}
		rs.erase("round_x_final")
	rs["series"] = series
	rs["from"] = from
	rs["name"] = "%s, %s" % [LeagueSettings.series_name(series) if series != "" else "Every series", preset]
	return rs


# The rule sets made from the settings used before 1.2.0: one per series and race-rules row.
static func from_legacy() -> Array:
	var codes := {}
	for c in LeagueSettings.get_value("series_names"):
		codes[str(c)] = true
	for c in LeagueSettings.get_value("season_rounds"):
		codes[str(c)] = true
	var rules_rows := []
	for r in LeagueSettings.get_value("race_rules"):
		if r is Dictionary:
			rules_rows.append(r)
			codes[str(r.get("series", ""))] = true
	var classes := {}
	var caps: Dictionary = LeagueSettings.get_value("ballast_caps")
	var tables: Dictionary = LeagueSettings.get_value("ballast")
	for cls in tables:
		classes[str(cls)] = {"table": (tables[cls] as Array).map(func(v): return int(v)), "min": 0, "max": int(caps.get(cls, 0))}
	var base := {"points": (LeagueSettings.get_value("points") as Array).map(func(p): return int(p)),
		"drop_rounds": int(LeagueSettings.get_value("drop_rounds")), "drop_after": int(LeagueSettings.get_value("drop_after")),
		"tie": ["wins", "p2", "p3", "poles"], "dnf_scores": true, "min_laps": 1,
		"ballast": {"mode": "added", "reset": "season", "dnf": "last", "carry_class": true, "classes": classes}}
	var out := []
	var keys := codes.keys()
	keys.sort()
	for code in keys:
		if str(code) == "":
			continue
		var rows := rules_rows.filter(func(r): return str(r.get("series", "")) == str(code))
		rows.sort_custom(func(a, b): return int(a.get("from", 1)) < int(b.get("from", 1)))
		if rows.is_empty():
			rows = [{"from": 1}]
		for r in rows:
			var rs: Dictionary = base.duplicate(true)
			rs["series"] = str(code)
			rs["from"] = int(r.get("from", 1))
			rs["race"] = {"fuel": float(r.get("fuel", 1.0)), "tyre": float(r.get("tyre", 1.0)),
				"pits": bool(r.get("pits", false)), "min_stops": int(r.get("min_stops", 0))}
			rs["rounds"] = int(LeagueSettings.get_value("season_rounds").get(code, 6))
			rs["name"] = LeagueSettings.series_name(str(code)) + ("" if int(rs["from"]) <= 1 else " from Season %d" % int(rs["from"]))
			out.append(rs)
	if out.is_empty():
		var rs: Dictionary = base.duplicate(true)
		rs["name"] = "Every series"
		out.append(rs)
	return out


# ---------- what the rules give ----------

# Points for a class finish (no bonus, no multiplier).
static func finish_points(rs: Dictionary, cls: String, pos: int) -> int:
	var table: Array = _for_class(rs["class_points"], cls, rs["points"])
	return int(table[pos - 1]) if pos >= 1 and pos <= table.size() else 0


static func quali_points(rs: Dictionary, pos: int) -> int:
	var table: Array = rs["quali_points"]
	return int(table[pos - 1]) if pos >= 1 and pos <= table.size() else 0


# Points factor of a round (1-based).
static func round_factor(rs: Dictionary, round_n: int) -> float:
	return float(rs["round_x"].get(str(round_n), 1.0))


# Most points a driver can take from one round: the best finish, every bonus, pole.
static func max_round_points(rs: Dictionary, cls: String, round_n: int) -> int:
	var best := finish_points(rs, cls, 1) + quali_points(rs, 1)
	for k in rs["bonus"]:
		best += int(rs["bonus"][k])
	return int(round(best * round_factor(rs, round_n)))


# Dropped rounds in force once a championship has run `rounds` rounds: none until more than
# "drop_after" rounds are done (and never more than the rounds run).
static func drops_for(rs: Dictionary, rounds: int) -> int:
	var drops := maxi(int(rs["drop_rounds"]), 0)
	if rounds <= maxi(int(rs["drop_after"]), 0) or rounds <= drops:
		return 0
	return drops


# The countback after points, in words ("more wins, then more 2nd places...").
static func tie_text(rs: Dictionary) -> String:
	var parts := PackedStringArray()
	for f in rs["tie"]:
		parts.append(str(TIE_FIELDS.get(f, f)).to_lower())
	return "Ties: " + (", then ".join(parts) if not parts.is_empty() else "shared") + "."


# Standings order under a rule set's countback: more points; level on points, the "tie" fields in
# order. a, b: entries from season_points / team_points (or rows carrying the same keys).
static func ahead(a: Dictionary, b: Dictionary, tie: Array) -> bool:
	if int(a.get("points", 0)) != int(b.get("points", 0)):
		return int(a.get("points", 0)) > int(b.get("points", 0))
	for f in tie:
		var va := _tie_value(a, str(f))
		var vb := _tie_value(b, str(f))
		if va != vb:
			return va > vb
	return false


# Bigger is better for every field.
static func _tie_value(e: Dictionary, f: String) -> int:
	match f:
		"wins":
			return int(e.get("wins", 0))
		"poles":
			return int(e.get("poles", 0))
		"dnfs":
			return -int(e.get("dnfs", 0))
		"races":
			return int(e.get("races", 0))
		"last":   # the latest round raced: a better place counts
			var rounds: Array = e.get("by_round", [])
			for i in range(rounds.size() - 1, -1, -1):
				if int(rounds[i].get("pos", 0)) > 0:
					return 1000 - int(rounds[i]["pos"])
			return 0
	if f.begins_with("p") and f.substr(1).is_valid_int():
		var n := int(f.substr(1))
		if e.has(f):
			return int(e[f])
		return int(e.get("places", {}).get(str(n), 0))
	return 0


static func _for_class(by_class: Dictionary, cls: String, none: Variant) -> Variant:
	if by_class.has(cls):
		return by_class[cls]
	for k in by_class:   # "GT3" also covers e.g. "LMGT3"
		if str(k) != "" and cls.to_upper().contains(str(k).to_upper()):
			return by_class[k]
	return none


# A class's ballast: {"table", "min", "max"} ({} = no ballast in that class).
static func ballast_class(rs: Dictionary, cls: String) -> Dictionary:
	return _for_class(rs["ballast"]["classes"], cls, {})
