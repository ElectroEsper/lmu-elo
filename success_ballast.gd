class_name SuccessBallast
extends RefCounted
## Success ballast: each race finish changes the weight a car carries in the next race, under the
## rule set of the series and season (Settings > Rules, league_rules.gd): kg per class finish, a
## minimum and a maximum per class, the mode (added up / latest result / championship place),
## when it starts again, what a retirement does, and whether it follows a driver into another class.
## The OOFS rules (the default): GT3 +15/+10/+5/0/-5/-10/-15, Hyper and LMP3 +10/+5/+2/0/-2/-5/-10,
## added up, 0 to 45 kg (GT3) or 30 kg; a retirement counts as the last line; a disqualification,
## a no-start or a missed race changes nothing; one ballast per driver, season and series, which
## follows the driver into another class (s6 Sprint R4: a GT3 driver's 5 kg carried into LMP3).
## The result files record the ballast each car carried (<PenaltyMass>); season 6 replays to it
## exactly once the penalties are applied.

static var _cache := {}
static var _cache_key := ""


# The rule set to use when none is given: the first with ballast tables (Settings > Rules).
static func _any_rules() -> Dictionary:
	for rs in LeagueRules.all():
		if not (rs["ballast"]["classes"] as Dictionary).is_empty():
			return rs
	return LeagueRules.for_series("", 0)


## The table's kg for a class finish (added up, or carried, depending on the rule set's mode).
## `status` is the result file's finish status: a DQ changes nothing; a retirement counts as the
## table's last line, as its classified place, or changes nothing ("dnf" in the rule set).
## Returns null when nothing changes.
static func table_value(rs: Dictionary, cls: String, pos: int, status: String) -> Variant:
	var table := table_for(cls, rs)
	if table.is_empty() or pos <= 0:
		return null
	var st := status.to_upper()
	if st.begins_with("DQ") or st.contains("DISQ"):
		return null
	if Elo._retired_status(status):
		match str(rs["ballast"]["dnf"]):
			"none":
				return null
			"classified":
				pass
			_:
				return int(table[table.size() - 1])
	return int(table[mini(pos, table.size()) - 1])


## Kg change for a class finish under a rule set (default: the league's), as in "added" mode.
static func delta(cls: String, pos: int, status: String, rs := {}) -> int:
	var v = table_value(rs if not rs.is_empty() else _any_rules(), cls, pos, status)
	return 0 if v == null else int(v)


## The kg table for a class (empty when the class has no ballast).
static func table_for(cls: String, rs := {}) -> Array:
	return LeagueRules.ballast_class(rs if not rs.is_empty() else _any_rules(), cls).get("table", [])


## Most a car of the class carries (0 = no cap).
static func cap(cls: String, rs := {}) -> int:
	return int(LeagueRules.ballast_class(rs if not rs.is_empty() else _any_rules(), cls).get("max", 0))


static func _clamp(kg: int, cls: String, rs := {}) -> int:
	var c := LeagueRules.ballast_class(rs if not rs.is_empty() else _any_rules(), cls)
	kg = maxi(kg, int(c.get("min", 0)))
	return mini(kg, int(c["max"])) if int(c.get("max", 0)) > 0 else kg


## Every driver's ballast through a season of one series (the series name, as Reports uses it):
## {driver: {"kg": kg for the next race, "rounds": [{"round", "cls", "pos", "status", "before",
## "delta", "after"}]}}, plus "_rounds": races run. Each race under the rule set of its season:
##   - "added": the table's kg added up race after race;
##   - "last": the table's kg for the latest result only (replaced each race);
##   - "standing": the table's kg for the driver's place in the class championship so far (points
##     of the class finishes, more wins first on a tie);
## between the class's minimum and maximum. Ballast starts again each season, or never (then it
## carries over from the series' earlier seasons). It follows a driver into another class, or is
## kept per class. Cached until ratings or settings change.
static func season(season_name: String, series: String) -> Dictionary:
	var key := "%d|%d" % [Elo.revision, LeagueSettings.revision]
	if key != _cache_key:
		_cache.clear()
		_cache_key = key
	var ck := season_name + "|" + series
	if _cache.has(ck):
		return _cache[ck]
	var target_n := LeagueRules.season_number(season_name)
	var target_rs := LeagueRules.for_season(season_name, series)
	var carry_seasons := str(target_rs["ballast"]["reset"]) == "never"
	var kg := {}         # driver (or driver|class) -> kg
	var standing := {}   # class -> driver -> [points, wins], this season
	var standing_season := ""
	var out := {}
	var rnd := 0
	for ev in Elo.history:
		if Elo.series_of(ev) != series:
			continue
		var ev_season := Elo.season_of(ev)
		var in_target := ev_season == season_name
		if not in_target and not (carry_seasons and LeagueRules.season_number(ev_season) < target_n and LeagueRules.season_number(ev_season) > 0):
			continue
		var race := (ev["changes"] as Array).filter(func(c): return c["sess"] == "race")
		if race.is_empty():
			continue
		var rs := LeagueRules.for_season(ev_season, series)
		var b: Dictionary = rs["ballast"]
		if ev_season != standing_season:
			standing = {}
			standing_season = ev_season
		if in_target:
			rnd += 1
		var stats: Dictionary = ev.get("stats", {}).get("race", {})
		if str(b["mode"]) == "standing":   # the standings after this race, class by class
			for c in race:
				var st0 := str(stats.get(c["cls"], {}).get(c["driver"], {}).get("status", ""))
				if not standing.has(c["cls"]):
					standing[c["cls"]] = {}
				var e: Array = standing[c["cls"]].get(c["driver"], [0, 0])
				if st0 != "DQ":
					e[0] += LeagueRules.finish_points(rs, str(c["cls"]), int(c["pos"]))
					e[1] += 1 if int(c["pos"]) == 1 else 0
				standing[c["cls"]][c["driver"]] = e
		for c in race:
			var d: String = c["driver"]
			var cls := str(c["cls"])
			var dk := d if bool(b["carry_class"]) else d + "|" + cls
			var status := str(stats.get(cls, {}).get(d, {}).get("status", ""))
			var before := int(kg.get(dk, 0))
			var after := before
			var place := int(c["pos"])
			if str(b["mode"]) == "standing":
				var order: Array = standing.get(cls, {}).keys()
				var tbl: Dictionary = standing.get(cls, {})
				order.sort_custom(func(x, y): return tbl[x][0] > tbl[y][0] or (tbl[x][0] == tbl[y][0] and tbl[x][1] > tbl[y][1]))
				place = order.find(d) + 1
			var v = table_value(rs, cls, place, status if str(b["mode"]) != "standing" else "")
			if v != null:
				after = _clamp(int(v) if str(b["mode"]) != "added" else before + int(v), cls, rs)
			kg[dk] = after
			if in_target:
				if not out.has(d):
					out[d] = {"kg": 0, "rounds": []}
				out[d]["kg"] = after
				out[d]["rounds"].append({"round": rnd, "cls": cls, "pos": int(c["pos"]), "status": status,
					"before": before, "delta": after - before, "after": after})
	out["_rounds"] = rnd
	_cache[ck] = out
	return out


## Ballast each driver carries into the next race of a series, in the latest season it raced
## ({driver: kg}; drivers with no race this season are not in it: they carry 0).
static func current(series: String) -> Dictionary:
	var latest := ""
	for ev in Elo.history:
		if Elo.series_of(ev) == series:
			latest = Elo.season_of(ev)
	if latest == "":
		return {}
	var s := season(latest, series)
	var rs := LeagueRules.for_season(latest, series)
	if LeagueSettings.series_code(series) != "" and int(s["_rounds"]) >= int(rs["rounds"]) and str(rs["ballast"]["reset"]) != "never":
		return {}   # season complete: the next race opens a new season, everyone at 0
	var out := {}
	for d in s:
		if d != "_rounds":
			out[d] = int(s[d]["kg"])
	return out
