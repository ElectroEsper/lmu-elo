class_name LeagueSettings
extends RefCounted
## League settings that can be changed in the app (Settings screen), kept in
## league_settings.json in the data folder. Anything missing from the file falls back to DEFAULTS, so new
## settings added later never break an older file. Read with LeagueSettings.get_value("key").

static func _path() -> String:
	return AppPaths.file("league_settings.json")

const DEFAULTS := {
	# Driver ranks, lowest first. A driver gets the highest rank whose "min" their rating reaches.
	"ranks": [
		{"name": "Bronze", "min": 0, "color": "#c98a5a"},
		{"name": "Silver", "min": 1395, "color": "#c3cad4"},
		{"name": "Gold", "min": 1580, "color": "#eac45a"},
		{"name": "Platinum", "min": 1750, "color": "#8edfee"},
	],
	"unranked_name": "Unranked",   # shown until a driver's rating has settled
	"rank_basis": "average",       # "average" of race and quali rating, or "race" / "quali" only
	"rank_settle_duels": 120,      # duels (race + quali together) before a driver gets a rank
	"rank_buffer": 30,             # promoted on reaching a rank's minimum, demoted only this far below it
	"rank_inactive_days": 180,     # no race in the class for this long (before the latest event): "inactive"; 0 = never
	# standings points for P1, P2, ... (OOFS Racing: 50, 47, 44, 41, 38, 35, then one less per place)
	"points": [50, 47, 44, 41, 38, 35, 34, 33, 32, 31, 30, 29, 28, 27, 26, 25, 24, 23, 22, 21,
		20, 19, 18, 17, 16, 15, 14, 13, 12, 11, 10, 9, 8, 7, 6, 5, 4, 3, 2, 1],
	"grade_min_sessions": 3,       # sessions a driver needs before getting driver grades
	# Names shown on screen for classes (the data keeps the game's own class name, so specs
	# that really differ, like ELMS-spec and WEC-spec LMP2, stay separate)
	"class_labels": {"LMP2_ELMS": "LMP2+"},
	"rating_model": 2,             # rating scale the rank limits above are written for (Elo.RATING_MODEL)
	# A driver's first rating in a class starts from this share (%) of their rating's distance from
	# 1500 in their main other class (0 = from 1500, as before 1.1.9). Takes effect on new ratings,
	# and on every rating with Data > Recompute all. See Elo._entry.
	"class_seed": 50,
	# Season championships: each series (from the file name, "s5-sc3" = Sprint) is scored on its
	# own, and each driver's worst rounds are dropped (a missed round counts as 0 and is dropped first).
	"drop_rounds": 1,
	"drop_after": 2,   # dropped rounds only count once this many rounds of the season are done

	# Success ballast (OOFS rules): kg added (or taken off) for a class finish of P1, P2, ...; the
	# last entry is for that place or lower and for a DNF. Never below 0 kg; ballast_caps: most a
	# car of the class carries (0 = no cap). See success_ballast.gd.
	"ballast": {"GT3": [15, 10, 5, 0, -5, -10, -15], "Hyper": [10, 5, 2, 0, -2, -5, -10],
		"LMP3": [10, 5, 2, 0, -2, -5, -10]},
	"ballast_caps": {"GT3": 45, "Hyper": 30, "LMP3": 30},
	"series_names": {"sc": "Sprint", "mc": "Enduro"},   # code in the file name -> name shown (Settings > Series)
	# Race rules per series, from a season on (a later row for the same series takes over from its
	# season): fuel / virtual-energy use and tyre wear multipliers set on the server, whether
	# routine pit stops are part of the race, and stops the rules make compulsory.
	# Used to put past races on the same x1 footing and for the pit-stop forecast.
	# Graphics (Graphics screen): league name and colour on every image, and an optional logo file
	"brand_name": "",
	"brand_accent": "#cdfe02",      # league accent (images not tied to one series)
	"brand_primary": "#512f89",     # main league colour: background glow, panels
	"brand_secondary": "#ffffff",   # second colour: e.g. the second class on split track grades
	"brand_third": "#5aa9e6",       # third colour: the third class on split track grades
	# the images' own colours (Settings > Look > Graphics); the defaults are the league's dark purple
	"brand_background": "#120d1d",
	"brand_panel": "#221a36",
	"brand_heading": "#8c60dc",
	"brand_text": "#f4f2f8",
	"brand_muted": "#a39bbd",
	"brand_logo": "",
	# Graphics > Customise, per kind of graphic: {"title", "subtitle", "footer" (templates with
	# {tags}), "hide": [section ids]}; a kind left out is drawn as it always was
	"graphic_custom": {},
	# Graphics > Customise > Preset: named setups per kind, {kind: {name: same as graphic_custom}}
	"graphic_presets": {},
	# One-off events (series code "x", file "s7-x1-r.xml"): not part of any championship. Their
	# names ({file base "s7-x1": name}) and the classes the next one runs, fastest first (Predict,
	# the track card); [] = the classes of the latest one-off.
	"event_names": {},
	"oneoff_classes": [],
	# Event predictions, "If it rains": "colour" (numbers turn green ▲ / red ▼) or "delta" (a small (±n) beside them)
	"forecast_rain_style": "colour",
	# custom graphics (custom_graphic.gd) and the Image list's order ([] = grouped as shipped)
	"custom_graphics": [],
	"graphic_order": [],
	"brand_title_font": "",         # optional font file for titles (TTF / OTF / WOFF2)
	"series_colors": {"mc": "#cdfe02", "sc": "#f4901e"},   # accent of each series' images
	# rounds in a season, per series (season scenarios: points still to play for)
	"season_rounds": {"sc": 6, "mc": 6},
	# Championship rules, one set per series from a season on (Settings > Rules; see
	# league_rules.gd). [] = made from the settings above (points, drops, ballast, race rules,
	# rounds), as before 1.2.0; once saved, those older keys are no longer read.
	"rule_sets": [],
	# Penalty types (Settings > Penalties & licence): the Penalties screen's type list and its
	# right-click menu. type: "time" (s) / "places" / "dsq" / "none"; lp = licence points.
	"penalty_types": [
		{"name": "5 s time penalty", "type": "time", "value": 5, "lp": 0},
		{"name": "10 s time penalty", "type": "time", "value": 10, "lp": 0},
		{"name": "30 s time penalty", "type": "time", "value": 30, "lp": 0},
		{"name": "Drop 1 place", "type": "places", "value": 1, "lp": 0},
		{"name": "Drop 3 places", "type": "places", "value": 3, "lp": 0},
		{"name": "Disqualify", "type": "dsq", "value": 0, "lp": 0},
	],
	# Licence points (see licence.gd): collected from 0 or lost from "start"; kept for the whole
	# league or per series; expire after n races / n days / at the season end / never; thresholds
	# {"at", "name", "action": warning / quali_ban / race_ban}. Never change any result.
	"licence": {"enabled": false, "mode": "collect", "start": 12, "scope": "league", "expire": "races", "n": 6,
		"thresholds": [{"at": 6, "name": "Warning", "action": "warning"}, {"at": 9, "name": "Qualifying ban", "action": "quali_ban"},
			{"at": 12, "name": "Race ban", "action": "race_ban"}], "ban_clears": true},
	# rounds still to come: {"series", "season", "round", "course", "weather": dry/mixed/wet, "rain": 0-1}
	"calendar": [],
	# team championships: {"season", "series" (code), "cls", "name", "drivers": [two stored names]}
	"teams": [],
	# Telemetry file names (Settings > Telemetry file names): bits of a name that mean a class, and
	# bits that mean a track ({code: track name}); see telemetry_names.gd
	"telemetry_class_tags": {"GT3": ["LMGT3"], "Hyper": ["HY", "HYP", "HYPER", "HYPERCAR", "LMH", "LMDH"],
		"LMP3": ["P3"], "LMP2": ["P2"], "LMP2_ELMS": ["P2E", "ELMS"]},
	"telemetry_track_codes": {},
	"race_rules": [
		{"series": "sc", "from": 1, "fuel": 1.0, "tyre": 1.0, "pits": false, "min_stops": 0},
		{"series": "mc", "from": 1, "fuel": 2.0, "tyre": 2.0, "pits": true, "min_stops": 0},
		{"series": "mc", "from": 4, "fuel": 2.0, "tyre": 1.0, "pits": true, "min_stops": 0},
	],
}

# Rating model 2 spreads ratings about 3.4x wider around 1500 than model 1. Settings saved for
# model 1 get their rank limits and buffer stretched by this once, so ranks keep their meaning.
const MODEL1_TO_2 := 3.43

static var revision := 0      # goes up on every save, so caches know the settings changed
static var _data = null       # loaded lazily


static func get_value(key: String) -> Variant:
	_ensure()
	return _data.get(key, DEFAULTS.get(key))


static func all() -> Dictionary:
	_ensure()
	var out := DEFAULTS.duplicate(true)
	out.merge(_data, true)
	return out


# Replaces the settings with `values` (missing keys keep their defaults) and saves them.
static func save_all(values: Dictionary) -> Error:
	var before := all()
	_data = values.duplicate(true)
	var after := all()
	for k in after:   # only the looks of the images changed: nothing computed from results is out of date
		if not k in LOOK_KEYS and after[k] != before.get(k):
			revision += 1
			break
	return AppPaths.write_text(_path(), JSON.stringify(_data, "\t"))


# Changes some settings and saves.
static func save_keys(changes: Dictionary) -> Error:
	var values := all()
	values.merge(changes.duplicate(true), true)
	return save_all(values)


# Settings that only change how images look: saving them does not throw away computed results.
const LOOK_KEYS := ["graphic_custom", "graphic_presets", "graphic_order", "custom_graphics", "forecast_rain_style",
	"brand_name", "brand_accent", "brand_primary", "brand_secondary", "brand_third", "brand_background", "brand_panel",
	"brand_heading", "brand_text", "brand_muted", "brand_logo", "brand_title_font"]
# Things made in the app rather than settings: "Reset to defaults" keeps them.
const KEEP_ON_RESET := ["graphic_custom", "graphic_presets", "graphic_order", "custom_graphics", "event_names", "oneoff_classes"]


static func reset() -> Error:
	var now := all()
	var out := DEFAULTS.duplicate(true)
	for k in KEEP_ON_RESET:
		out[k] = now[k]
	return save_all(out)


static func _ensure() -> void:
	if _data != null:
		return
	_data = {}
	if FileAccess.file_exists(_path()):
		var loaded = JSON.parse_string(FileAccess.get_file_as_string(_path()))
		if loaded is Dictionary:
			_data = loaded
			if int(_data.get("rating_model", 1)) < 2:
				_convert_from_model1()
	revision += 1


# Model 1 default limits -> the new defaults, which keep the same share of drivers in each rank
# (GT3, autumn 2026: 7 Platinum, 12 Gold, 46 Silver, 13 Bronze among active ranked drivers).
const MODEL1_DEFAULTS := {1475: 1395, 1520: 1580, 1575: 1750}


static func _convert_from_model1() -> void:
	if _data.has("ranks"):
		for r in _data["ranks"]:
			if r is Dictionary and float(r.get("min", 0)) > 0.0:
				var old := int(r["min"])
				if MODEL1_DEFAULTS.has(old):
					r["min"] = MODEL1_DEFAULTS[old]
				else:   # a limit the league set itself: stretched like the ratings
					r["min"] = int(snappedf(1500.0 + (float(old) - 1500.0) * MODEL1_TO_2, 5.0))
	if _data.has("rank_buffer"):
		var b := int(_data["rank_buffer"])
		_data["rank_buffer"] = 30 if b == 15 else int(snappedf(float(b) * MODEL1_TO_2, 5.0))
	_data["rating_model"] = 2
	AppPaths.write_text(_path(), JSON.stringify(_data, "\t"))


# ---------- Ranks, as the rest of the tool needs them ----------

# [{"name", "min": float, "color": Color}], sorted lowest first
static func ranks() -> Array:
	var out := []
	for r in get_value("ranks"):
		if r is Dictionary and str(r.get("name", "")).strip_edges() != "":
			out.append({"name": str(r["name"]), "min": float(r.get("min", 0)),
				"color": Color.from_string(str(r.get("color", "#ffffff")), Color.WHITE)})
	out.sort_custom(func(a, b): return a["min"] < b["min"])
	return out


# ---------- Class names on screen ----------
static var _label_rx := {}   # class -> RegEx, for the current labels
static var _label_rev := -1


# The text with every class name replaced by its display name (whole words only, so "GT3" never
# touches "LMGT3" inside a car name). Used for everything shown on screen and in exports.
static func label(text: String) -> String:
	var labels: Dictionary = get_value("class_labels")
	if labels.is_empty():
		return text
	if _label_rev != revision:
		_label_rx.clear()
		_label_rev = revision
		for cls in labels:
			var rx := RegEx.new()
			rx.compile("(?<![A-Za-z0-9_])" + _escape(str(cls)) + "(?![A-Za-z0-9_])")
			_label_rx[cls] = rx
	for cls in labels:
		if text.contains(str(cls)) and str(labels[cls]).strip_edges() != "":
			text = _label_rx[cls].sub(text, str(labels[cls]), true)
	return text


static func _escape(s: String) -> String:
	var out := ""
	for ch in s:
		out += ("\\" + ch) if ch in "\\.^$|?*+()[]{}" else ch
	return out


# The name shown for a series code ("mc" -> "Enduro"); an unknown code in capitals; "" for "".
const ONEOFF := "x"   # series code of one-off events: no championship


static func series_name(code: String) -> String:
	if code == "":
		return ""
	if code.to_lower() == ONEOFF:
		return "One-off"
	return str(get_value("series_names").get(code, code.to_upper()))


# The code of a series from its shown name ("Enduro" -> "mc"); "" when no series has that name.
static func series_code(shown_name: String) -> String:
	if shown_name == "One-off":
		return ONEOFF
	var names: Dictionary = get_value("series_names")
	for c in names:
		if str(names[c]) == shown_name:
			return str(c)
	return ""


# Rounds in a season of a series (its rule set, Settings > Rules; season 0 = the latest).
static func season_rounds(series: String, season := 0) -> int:
	return int(LeagueRules.for_series(series, season)["rounds"])


# The calendar's rounds for a series and season, by round number.
static func calendar_for(series: String, season: int) -> Array:
	var out := []
	for c in get_value("calendar"):
		if c is Dictionary and str(c.get("series", "")) == series and int(c.get("season", 0)) == season:
			out.append(c)
	out.sort_custom(func(a, b): return int(a["round"]) < int(b["round"]))
	return out


# The rules a race of this series and season ran under: {"fuel", "tyre", "pits", "min_stops"}
# (the "race" part of its rule set, Settings > Rules). season 0 = the series' current rules.
static func rules_for(series: String, season: int) -> Dictionary:
	var rs := LeagueRules.for_series(series, season)
	if rs.has("_fallback"):   # a series without rules of its own: x1, no stops
		return {"fuel": 1.0, "tyre": 1.0, "pits": false, "min_stops": 0, "known": false}
	var r: Dictionary = rs["race"]
	return {"fuel": float(r["fuel"]), "tyre": float(r["tyre"]), "pits": bool(r["pits"]),
		"min_stops": int(r["min_stops"]), "known": true}


# The accent colour of a series' images (Settings > Graphics), or the league accent.
static func series_color(series: String) -> Color:
	var cols: Dictionary = get_value("series_colors")
	var fallback := Color.from_string(str(get_value("brand_accent")), Color("cdfe02"))
	return Color.from_string(str(cols.get(series, "")), fallback) if cols.has(series) else fallback


# Dropped rounds in force for a championship that has run `rounds` rounds (its rule set's).
static func drops_for(rounds: int, series := "", season := 0) -> int:
	return LeagueRules.drops_for(LeagueRules.for_series(series, season), rounds)


# Points for P1, P2... of a series' rule set (season 0 = the latest), for a class.
static func points(series := "", season := 0, cls := "") -> Array:
	var rs := LeagueRules.for_series(series, season)
	var out := []
	for p in LeagueRules._for_class(rs["class_points"], cls, rs["points"]):
		out.append(int(p))
	return out
