extends Node

## Lap-time Monte Carlo for races and qualifying.
## Register as an autoload named "Predict", AFTER "Elo", "Profiles" (and remove the old v1 one).
##
## For every simulated race each driver gets a total race time:
##   N laps x lap time x (1 + race pace + track-fit adjustment + that day's form)    drivers' own pace, in %
##   + grid place x seconds-per-place                                                  track position
##   + lap-to-lap scatter (their consistency, summed over N laps)
##   + expected track-limit cost, plus a small chance of a track-limit penalty
##   + contacts: lost time now, plus damage that slows every lap that follows
##   + pit stops: stops needed for the race distance (from the track's fuel use and the driver's
##     own fuel use) x the track's typical pit-lane loss
## Pace (race and quali) can also be adjusted by the driver's own history at this track and by
## their track tendencies applied to this track's characteristics (driver_track_fit.gd).
## Each of those three upgrades has a strength setting, off by default: test_upgrades() replays
## past races with each on and off and keeps only the ones that make the forecasts better.
## The finishing order is the order of total times. Qualifying works the same way on quali pace.
## Defaults were calibrated on the first 19 events (see the model-assumptions panel in the view).

enum Mode { ACTUAL_GRID, PREDICTED_QUALI, RACE_ONLY }

const DEFAULTS := {
	"sig_form": 0.5,   # day-to-day form noise, % of lap time, constant over the race
	# seconds lost per grid place (track position, and on the real grid what the order says about
	# pace on the day). Retuned on 91 races (1.0.21): 1.2 -> 3.5, Brier 0.2194 -> 0.2147 with the
	# real grid (log-loss 1.453 -> 1.291); 2.5 about level, 5 and 7 worse.
	"g_grid": 3.5,
	"c0": 1.0,         # seconds lost per contact straight away
	"dmg": 0.15,       # % of lap time lost on every following lap, per contact (damage adds up)
	"tl_cost": 0.04,   # seconds per track-limit event (expected value of the penalties they cause)
	"tl_pen": 0.0016,  # chance that a track-limit event turns into a penalty (only when tl_learned is 0)
	# 1 = each driver's own track-limit penalties per lap, learned from the game's decisions in
	# the result files (pulled towards the class), instead of every event x tl_pen. Backtest
	# (autumn 2026, 89 races): level with the fixed rate (Brier 0.2314 -> 0.2321 predicted quali,
	# 0.2178 -> 0.2174 actual grid); kept as it follows each driver.
	# Off since 1.0.25: penalties are so rare that a driver's own rate rests on one or two events.
	# Replaying 91 races, the same chance per track-limit event for everyone scored slightly better
	# (Brier 0.2271 -> 0.2267 predicted quali, 0.2105 -> 0.2096 real grid).
	"tl_learned": 0.0,
	"pen_s": 20.0,     # seconds lost per penalty when no drive-through has been measured yet (the league's: about 20 s)
	# strength of driver-trait x track-trait effects (tyre wear, top speed, fuel use; 0 = off). Off
	# since 1.0.24: the effect sizes (B_WEAR, B_TOP, B_FUEL) were set by hand, never learned, and
	# replaying 91 races every strength was worse than none (Brier predicted quali / real grid:
	# off 0.2271 / 0.2105, half 0.2279 / 0.2120, full 0.2294 / 0.2136, double 0.2326 / 0.2180),
	# in every class.
	"fit": 0.0,
	"lap_noise": 1.0,  # multiplier on the drivers' lap-time scatter
	"sq": 0.8,         # quali noise, % of lap time
	# strength of the driver's own history at this track (0 = off, 1 = full). On since 1.0.21: Test
	# upgrades with current form kept it (0.2236 -> 0.2231) and dropped track tendencies (0.2257) and
	# traffic (0.2232); both together with form 0.2211.
	"p_track": 1.0,
	"p_tend": 0.0,     # strength of the driver's track tendencies (0 = off, 1 = full)
	# How tendencies are applied when that upgrade is on. Reviewed 1.0.22 on 91 races (Brier, predicted
	# quali / real grid; off: 0.2294 / 0.2136): as built 0.2324 / 0.2148, confident only 0.2308,
	# capped 0.2316, new tracks only 0.2314, all three 0.2296 / 0.2137, all three at half strength
	# 0.2294 / 0.2136. No version beats leaving them off; these three make it harmless.
	"tend_sure": 1.0,  # 1 = only tendencies the profile calls confident ("quicker" / "slower"), not early signs
	"tend_cap": 1.5,   # > 0: a track counts at most this many standard deviations from average (no stretching past it)
	"tend_new": 1.0,   # 1 = tendencies only at tracks the driver has no history at (own history covers the others)
	"pits": 0.0,       # no longer used: pit stops follow the race rules (kept so old settings files load)
	"traffic": 0.0,    # strength of multiclass traffic (0 = off, 1 = as measured)
	# Current form (Profiles.form): 1 = FORM_SHARE of the driver's last-5-races gap to their own
	# average carried into the forecast. An upgrade, on: backtest on 91 races (1.0.19), Brier
	# 0.2357 -> 0.2329 predicted quali, 0.2216 -> 0.2198 actual grid, log-loss better in both.
	"p_form": 1.0,
	# 1 = track-limit warnings and contacts vary from race to race (how many, how costly), with the
	# same averages as before. Backtest on 89 races (autumn 2026): no measurable change in accuracy
	# (Brier 0.2258 -> 0.2255, log-loss within seed noise), kept because it is closer to reality.
	"rand_inc": 1.0,
	# 1 = the driver's own track history counts older visits less (half weight per year).
	# Backtest, 89 races (autumn 2026): Brier 0.2284 -> 0.2282, log-loss 1.556 -> 1.550.
	"age_track": 1.0,
	# 1 = each driver can retire, at their own rate (finishing record pulled towards the class, see
	# dnf_rate). Backtest with aged history: Brier 0.2282 -> 0.2271 (podium / top-10 calls better),
	# log-loss 1.550 -> 1.566 (winners given a little less). Kept: Brier is the main measure.
	# Heavier incident costs (contact 4 or 8 s, damage 0.40%/lap) were all worse: kept at 1 s, 0.15%.
	"dnf": 1.0,
	# 1 = the success ballast a driver carries into the race slows them (ballast_effect). An upgrade
	# (Test upgrades keeps it only if it helps). Backtest on the 30 races run with ballast (autumn
	# 2026): worse, Brier 0.2179 -> 0.2219 (predicted quali), 0.2071 -> 0.2092 (actual grid): the
	# drivers carrying the most kept beating what the slower pace says (ballast follows form).
	# Measured within each season and series (1.0.19) the effect is real (0.015%/kg) but the
	# backtest is still worse (34 races with ballast: 0.2269 -> 0.2343 predicted quali,
	# 0.2147 -> 0.2198 actual grid): off by default; Test upgrades switches it on if it helps.
	"ballast": 0.0,
	"ballast_hist": 1.0,   # past pace taken without the ballast carried that day (neutral in the backtest)
	# Costly laps (mistakes: spins, offs, big lock-ups; Fingerprint v14): each driver makes them at
	# their own rate (pulled towards the class over Profiles.K_COSTLY laps), each losing a random
	# amount around the class's average (about 14.5 s). Race pace and consistency come from the clean
	# laps, so without this the forecast never has anyone make a big mistake. 0 = off, 1 = as measured.
	# An upgrade, on since 1.0.36. Backtest on 91 races (Brier, real grid / predicted quali): off
	# 0.2108 / 0.2254, on 0.2067 / 0.2250, 1.5x 0.2064 / 0.2248; the same on two more seeds (off
	# 0.2093 / 0.2265, on 0.2062 / 0.2248). Clearest in GT3 (61 races: 0.2265 -> 0.2220 real grid);
	# Hypercar (12) and LMP3 (7) too few races to tell. Kept at 1 (1.5 not clearly better).
	"costly": 1.0,
}
const K_TRACK := 2.0   # sessions at a track before the driver's own history there gets half weight
const PIT_SD := 3.0    # seconds of scatter per pit stop
# Pit stops are not an upgrade any more: they follow the race rules (Settings > Race rules, or the
# Predict screen), and the backtest replays every past race under its own rules.
const UPGRADES := [["p_track", "Own history at the track"], ["p_tend", "Track tendencies"],
	["traffic", "Traffic (multiclass)"], ["ballast", "Success ballast"], ["p_form", "Current form"],
	["costly", "Costly laps (mistakes)"]]
# Share of a driver's current form (Profiles.form: last 5 races vs their average) carried into the
# next race. Backtest, 91 races: 20% / 50% / 100% of it scored 0.2343 / 0.2329 / 0.2331 Brier
# (predicted quali; 0.2357 without), the same order with the real grid: half of it is kept.
const FORM_SHARE := 0.5
# The telemetry laps are very competitive. Over 66 dry league races the top five's typical clean
# race lap was this much slower (the winner's best lap was about 2% slower); other classes: x1.03.
const TEL_RACE_RATIO := {"Hyper": 1.045, "GT3": 1.03, "LMP3": 1.03}
const TEL_RACE_RATIO_DEFAULT := 1.03
const TEL_CHECK := 0.05   # telemetry and league race pace this far apart: the forecast asks to check
# ---------- Weather (fitted on the league's own races, autumn 2026) ----------
# plan["weather"]: "dry", "mixed" or "wet"; plan["rain"]: chance of rain per stage for "mixed".
# Fully wet races kept the dry order (results vs ratings: 0.50 in both) at a slower pace; the
# chaos comes from conditions CHANGING: 5 mixed races had 0.7 more stops per driver, twice the
# retirements and a looser order. Backtests never use weather (past races are replayed dry).
const WET_SLOW := 0.11      # wet laps vs dry race laps (wet races: +14% over telemetry, dry: +3%)
# LMU's custom weather runs in 5 stages, each with its own chance of rain. Conditions mostly carry
# on from one stage to the next: each mixed league race changed exactly once, between 35% and 70%
# of the race (dry to wet or wet to dry).
const WX_STAGES := 5
const WX_PERSIST := 0.75    # chance a stage keeps the previous stage's conditions
# Each change: everyone needs other tyres (about one stop) and the timing is a lottery. In the
# clearest mixed race the switch spread the field by 45-85 s over ~10 laps (2-7 s before it).
const WX_SWITCH_SD := 0.5   # scatter per driver per change, x the pit loss
const WX_DNF_PER_CHANGE := 0.5   # retirements +50% per change (doubled in 5 mixed races; few, so held back)
const WX_DEFAULT_RAIN := 0.5
const DEFAULT_PIT_LOSS := 60.0   # s per stop when neither the track nor the class has a measured one
# Multiclass traffic. Encounters per lap with another class (passing it, or being passed by it)
# = cars of that class x |1 - own lap time / their lap time|: checked on the league's races, this
# matches the passes counted lap by lap from the sector times (correlation 0.93, within 1% on
# average). Each encounter costs a random amount of time; these are its typical size, in % of the
# lap time, measured as the extra lap-to-lap scatter on laps with encounters (autumn 2026). No
# driver was found to be reliably better or worse in traffic, so it is the same for everyone:
# traffic makes multiclass races less predictable, it does not favour anyone.
const TRAFFIC_PASS := 0.35     # lapping a slower car
const TRAFFIC_PASSED := 0.10   # being lapped by a faster one
const SERIES_RACES := 6        # recent races of a series used for its length and its other classes
const B_WEAR := 0.1    # % pace per (tyre-wear z of driver x tyre-wear z of track): hard-on-tyres drivers lose at tyre-killer tracks
const B_TOP := -0.1    # high-top-speed drivers gain at top-speed tracks
const B_FUEL := 0.1    # thirsty drivers lose at fuel-hungry tracks
const ELO_TO_PACE := -0.009  # fallback when a driver has no lap data: % pace per Elo point above 1500
							 # (was -0.03 before the rating model change spread ratings ~3.4x wider)
# Success ballast slows a car by about k % of its lap per kg. k is learned from the league's races
# (the result files record each car's ballast): within each driver, laps with more ballast vs
# laps with less, pulled towards the rule of thumb (0.1 s per 10 kg on a 100 s lap) by how
# uncertain the league's own figure still is.
const BALLAST_PRIOR := 0.01      # % lap time per kg
const BALLAST_PRIOR_SD := 0.005
const BALLAST_MAX_GAP := 5.0     # % off the class median: a race this far off (spin, damage) is left out
var _ballast_fit := {}
var _ballast_fit_rev := -1

const N_SIMS := 4000
const SWING_SE := 2.5   # a rain swing is real from this many standard errors (three figures a driver are tested)
# Settings retuned on the backtest; a settings file saved before takes these defaults once.
# 1: 1.0.21 (91 races): grid cost, race-day noise, upgrades, penalty size (now measured).
# 2: 1.0.24: driver-trait x track-trait fit off.
# 3: 1.0.25: one penalty chance per track-limit event for everyone.
const TUNING := 3
const RETUNED := ["g_grid", "sig_form", "sq", "p_track", "p_tend", "traffic", "p_form", "ballast", "pen_s", "fit", "tl_learned", "tl_pen"]
const BACKTEST_SIMS := 300
const STRENGTHS := [0.5, 1.5]    # extra strengths tried for a kept upgrade (1.0 is the first test)
const UPGRADE_MARGIN := 0.0005   # an upgrade must lower the backtest error by more than this to be kept
var SETTINGS_PATH: String:
	get: return AppPaths.file("predict.json")

var params := DEFAULTS.duplicate()
var rng := RandomNumberGenerator.new()
var pit_rng := RandomNumberGenerator.new()   # separate, so pit stops do not shift the other random draws
var wx_rng := RandomNumberGenerator.new()    # weather draws: separate too, so a dry forecast is unchanged
var last_backtest := {}


func _ready() -> void:
	rng.randomize()
	pit_rng.randomize()
	wx_rng.randomize()
	_load_settings()


# ---------- Inputs ----------

# One dict per driver with everything the simulation needs.
# before = "" uses all data plus current Elo as a fallback (live forecast);
# before = a date replays history without peeking (backtest, no Elo).
# course: the track being forecast (for the track-history and tendency terms; "" = none).
# A driver with little history in a class: their pace in another class as the starting point their
# few races here are pulled towards (instead of the class average), at XCLASS_PACE of it. Used when
# there is no Elo prior for the class (the backtest; a driver new to the class), which since 1.1.9
# is seeded the same way (Elo._entry). Measured (1.1.9): pace in one class vs the first races in
# another, slope 0.44 (47 cases); backtest on 96 races, predicted quali Brier 0.2276 -> 0.2265 and
# winner log-loss 1.578 -> 1.547, real grid 0.2095 -> 0.2094 and 1.241 -> 1.228.
const XCLASS_PACE := 0.45
const XCLASS_MAX_RACES := 8   # races in the class below which the other class still informs
const XCLASS_MIN_OTHER := 3   # races needed in the other class


# Race pace (% vs class median, without success ballast, shrunk) in the other class where the
# driver has the most races (at least XCLASS_MIN_OTHER); NAN when none.
func cross_class_pace(nm: String, cls: String, before := "") -> float:
	var best_n := 0
	var best_p := NAN
	for c2 in Profiles.classes():
		if c2 == cls:
			continue
		var s2 = Profiles.raw_stats(nm, c2, before)
		if int(s2["n_r"]) >= XCLASS_MIN_OTHER and int(s2["n_r"]) > best_n:
			best_n = int(s2["n_r"])
			best_p = Profiles.shrunk(s2["pace"], s2["n_r"], Profiles.k_speed, 0.0)
	return best_p


func driver_inputs(names: Array, cls: String, before := "", course := "") -> Array:
	var cm = Profiles.class_means(cls, before)
	var sd = Profiles.trait_sd(cls, before)
	# shared by every driver: the tracks' characteristics and the class noise
	var values := TrackGrades.collect(cls)
	var class_sig := {
		"race": DriverTrackFit.class_noise(cls, "r", "pace_rel", "wet_r", before),
		"quali": DriverTrackFit.class_noise(cls, "q", "rel", "wet_q", before),
	}
	var out := []
	for nm in names:
		var s = Profiles.raw_stats(nm, cls, before)
		var fit := _track_terms(nm, cls, before, course, values, class_sig)
		var prior_r := 0.0
		var prior_q := 0.0
		var has_elo := false
		if before == "":
			var kr := "%s|%s|race" % [nm, cls]
			var kq := "%s|%s|quali" % [nm, cls]
			if Elo.ratings.has(kr) and Elo.ratings[kr]["d"] > 0:
				prior_r = ELO_TO_PACE * (float(Elo.ratings[kr]["r"]) - Elo.START)
				prior_q = prior_r
				has_elo = true
			if Elo.ratings.has(kq) and Elo.ratings[kq]["d"] > 0:
				prior_q = ELO_TO_PACE * (float(Elo.ratings[kq]["r"]) - Elo.START)
		if not has_elo and s["n_r"] < XCLASS_MAX_RACES:
			var xp := cross_class_pace(nm, cls, before)
			if not is_nan(xp):
				prior_r = XCLASS_PACE * xp
				if s["n_q"] < XCLASS_MAX_RACES:
					prior_q = prior_r
		out.append({
			"name": nm,
			"wet": float(WetWeather.of(nm, cls).get("effect", 0.0)),   # % lap time in the wet, < 0 = quicker
			"n_r": s["n_r"],
			"known": s["n_r"] > 0 or s["n_q"] > 0 or has_elo,
			"pace": Profiles.shrunk(s["pace"], s["n_r"], Profiles.k_speed, prior_r),
			"qpace": Profiles.shrunk(s["qpace"], s["n_q"], Profiles.k_speed, prior_q),
			"wear_z": Profiles.shrunk(s["wear"], s["n_wear"], Profiles.K_PACE, 0.0) / sd["wear"],
			"top_z": Profiles.shrunk(s["top"], s["n_top"], Profiles.K_PACE, 0.0) / sd["top"],
			"fuel_z": Profiles.shrunk(s["fuel"], s["n_fuel"], Profiles.K_PACE, 0.0) / sd["fuel"],
			"tl": Profiles.shrunk(s["tl"], s["n_r"], Profiles.K_RATE, cm["tl"]),
			"tlp": Profiles.shrunk(s["tlp"], s["n_r"], Profiles.K_RATE, cm["tlp"]),   # track-limit penalties per lap
			"con": Profiles.shrunk(s["con"], s["n_r"], Profiles.K_RATE, cm["con"]),
			"cons": Profiles.shrunk(s["cons"], s["n_r"], Profiles.K_CONS, cm["cons"]),
			# costly laps per lap and what one costs in this class (seconds)
			"costly": Profiles.shrunk(float(s["costly"]) / maxf(s["costly_n"], 1), s["costly_n"], Profiles.K_COSTLY, float(cm["costly"])),
			"costly_cost": float(cm["costly_cost"]),
			"fuel_rel": Profiles.shrunk(s["fuel"], s["n_fuel"], Profiles.K_PACE, 0.0),
			"track_gap_r": fit["gap_r"],
			"track_gap_q": fit["gap_q"],
			"tend": fit["tend"],
			"dnf": dnf_rate(nm, cls, before),
			"form": float(Profiles.form(nm, cls, before).get("value", 0.0)),   # % pace, < 0 = on form
			"ballast": 0.0,   # kg; set by forecast() (and the backtest: what the car carried)
		})
	return out


## % lap time per kg of success ballast (see ballast_effect); 0 when switched off in the params.
func ballast_k() -> float:
	return float(ballast_effect()["k"]) * float(params.get("ballast", 1.0))


## The same, for taking ballast out of past races: always on ("ballast_hist"). Backtest on the 30
## races run with ballast (autumn 2026): no change (Brier 0.2179 -> 0.2183 / 0.2071 -> 0.2068).
func ballast_k_history() -> float:
	return float(ballast_effect()["k"]) * float(params.get("ballast_hist", 1.0))


## The ballast effect learned from the league's races: {"k" (% per kg, used), "k_data", "se"
## (the league's own figure and its uncertainty; se < 0 = no data), "n" (driver-races), "races",
## "text"}. Recomputed when the lap data changes.
func ballast_effect() -> Dictionary:
	if _ballast_fit_rev == Profiles.revision and not _ballast_fit.is_empty():
		return _ballast_fit
	_ballast_fit_rev = Profiles.revision
	_ballast_fit = {"k": BALLAST_PRIOR, "k_data": 0.0, "se": -1.0, "n": 0, "races": 0, "text": ""}   # no recursion while fitting
	# per driver and class: [kg, pace %] in dry races where ballast was in use
	var by_driver := {}
	var races := 0
	for day in Profiles.days:
		var race: Dictionary = day["race"]
		if race.is_empty() or day.get("training", false) or float(race.get("wet", 0.0)) > 0.0:
			continue
		var drivers: Dictionary = race.get("drivers", {})
		var used := false
		for nm in drivers:
			if float(drivers[nm].get("mass", 0.0)) > 0.0:
				used = true
				break
		if not used:
			continue
		races += 1
		for nm in drivers:
			var r: Dictionary = drivers[nm]
			if absf(float(r.get("pace_rel", 0.0))) > BALLAST_MAX_GAP:
				continue
			# compared within the same season and series: ballast goes to drivers on form, so
			# against their whole career the extra weight looks free (0.000%/kg vs 0.011%/kg)
			var key := "%s|%s|%s|%s" % [r["cls"], nm, _period(day), str(day.get("series", ""))]
			if not by_driver.has(key):
				by_driver[key] = []
			by_driver[key].append([float(r.get("mass", 0.0)), float(r.get("pace_rel", 0.0))])
	# within each driver: deviations from their own averages
	var sxx := 0.0
	var sxy := 0.0
	var n := 0
	var groups := 0
	var dev := []
	for key in by_driver:
		var pts: Array = by_driver[key]
		if pts.size() < 2:
			continue
		var mx := 0.0
		var my := 0.0
		for p in pts:
			mx += p[0]
			my += p[1]
		mx /= pts.size()
		my /= pts.size()
		for p in pts:
			sxx += (p[0] - mx) * (p[0] - mx)
			sxy += (p[0] - mx) * (p[1] - my)
			dev.append([p[0] - mx, p[1] - my])
		n += pts.size()
		groups += 1
	var fit := {"k": BALLAST_PRIOR, "k_data": 0.0, "se": -1.0, "n": n, "races": races}
	if sxx > 0.0 and n - groups > 2:
		var k_data := sxy / sxx
		var ss := 0.0
		for d in dev:
			ss += pow(d[1] - k_data * d[0], 2)
		var se := sqrt(ss / (n - groups - 1) / sxx)
		var w_data := 1.0 / (se * se)
		var w_prior := 1.0 / (BALLAST_PRIOR_SD * BALLAST_PRIOR_SD)
		fit["k_data"] = k_data
		fit["se"] = se
		fit["k"] = maxf((k_data * w_data + BALLAST_PRIOR * w_prior) / (w_data + w_prior), 0.0)
	var per10 := func(k: float) -> String: return String.num(k * 10.0, 2)   # s per 10 kg on a 100 s lap
	if float(fit["se"]) < 0.0:
		fit["text"] = "10 kg of ballast = %s s on a 100 s lap (rule of thumb: no race with ballast in the lap data yet; Re-read archived XML brings it in)." % per10.call(BALLAST_PRIOR)
	else:
		fit["text"] = "10 kg of ballast = %s s on a 100 s lap. The league's own races (%d with ballast) say %s s, give or take %s, so it is pulled towards the %s s rule of thumb; it firms up as more races come in." % [
			per10.call(fit["k"]), races, per10.call(fit["k_data"]), per10.call(fit["se"]), per10.call(BALLAST_PRIOR)]
	_ballast_fit = fit
	return fit


## A day's season ("s6"), or its month for files whose name carries no season ("2025_11").
static func _period(day: Dictionary) -> String:
	var s := int(day.get("season", 0))
	return "s%d" % s if s > 0 else str(day.get("date", "")).left(7)


# Chance that a driver retires (DNF or disqualification), from their finishing record in the
# class up to `before`, pulled towards the class rate with few races (K_DNF races of class rate).
const K_DNF := 6.0
var _dnf_cache := {}   # "cls|before|revision" -> {"rate": class rate, "drivers": {name: [races, retired]}}


func dnf_rate(nm: String, cls: String, before := "") -> float:
	var ck := "%s|%s|%d" % [cls, before, Elo.revision]
	if not _dnf_cache.has(ck):
		var drivers := {}
		var n := 0
		var r := 0
		for ev in Elo.history:
			# only races before the forecast (dates compared in one format: 2026-10-29)
			if before != "" and Time.get_date_string_from_unix_time(int(ev.get("time", 0))) >= before.replace("_", "-").left(10):
				continue
			var stats: Dictionary = Reports._stats_for(ev, "race", cls)
			if stats.is_empty():
				continue
			for c in ev["changes"]:
				if c["sess"] != "race" or c["cls"] != cls:
					continue
				var d := Elo.resolve(str(c["driver"]))
				var s: Dictionary = stats.get(str(c["driver"]), {})
				if s.is_empty():
					continue
				var rr: Array = drivers.get(d, [0, 0])
				rr[0] += 1
				n += 1
				if Elo.retired(str(s.get("status", ""))):
					rr[1] += 1
					r += 1
				drivers[d] = rr
		_dnf_cache[ck] = {"rate": float(r) / maxf(n, 1), "drivers": drivers}
	var e: Dictionary = _dnf_cache[ck]
	var rr: Array = e["drivers"].get(nm, [0, 0])
	return (float(rr[1]) + K_DNF * float(e["rate"])) / (float(rr[0]) + K_DNF)


# The driver's own history at this course (gap to their own average, pulled towards 0 with
# few visits) and their track tendencies applied to this course's characteristics. Only
# tendencies the profile actually reports (early sign or stronger, not "goes with ...") and only
# telemetry characteristics count: those are fixed, so a backtest cannot peek at later results.
# All in % of lap time, negative = quicker.
func _track_terms(nm: String, cls: String, before: String, course: String, values: Dictionary,
		class_sig: Dictionary) -> Dictionary:
	var out := {"gap_r": 0.0, "gap_q": 0.0, "tend": 0.0}
	if course == "":
		return out
	var f := DriverTrackFit.fit(nm, cls, before, values, class_sig, true)
	for t in f["tracks"]:
		if t["course"] != course:
			continue
		if float(params.get("age_track", 0.0)) > 0.0 and t.has("race_aged"):
			# older visits count less: an aged mean, with the summed weights as the number of visits
			if t["race_aged"] != null:
				out["gap_r"] = float(t["race_aged"]) * float(t["race_aged_n"]) / (float(t["race_aged_n"]) + K_TRACK)
			if t["quali_aged"] != null:
				out["gap_q"] = float(t["quali_aged"]) * float(t["quali_aged_n"]) / (float(t["quali_aged_n"]) + K_TRACK)
			continue
		if t["race_y"] != null:
			out["gap_r"] = float(t["race_y"]) * t["races"] / (t["races"] + K_TRACK)
		if t["quali_y"] != null:
			out["gap_q"] = float(t["quali_y"]) * t["quali"] / (t["quali"] + K_TRACK)
	var has_history: bool = out["gap_r"] != 0.0 or out["gap_q"] != 0.0
	if values.has(course) and not (float(params.get("tend_new", 0.0)) > 0.0 and has_history):
		for t in f["tendencies"]:
			var verdict := str(t.get("verdict", ""))
			if t.get("src", "") != "tel" or not t.has("effect") or not t.has("sd"):
				continue
			if not (verdict == "quicker" or verdict == "slower" or verdict.begins_with("early sign")):
				continue
			if float(params.get("tend_sure", 0.0)) > 0.0 and not (verdict == "quicker" or verdict == "slower"):
				continue
			if not values[course].has(t["key"]) or float(t["sd"]) <= 0.0:
				continue
			var z := (float(values[course][t["key"]]) - float(t["mean"])) / float(t["sd"])
			if float(params.get("tend_cap", 0.0)) > 0.0:
				z = clampf(z, -float(params["tend_cap"]), float(params["tend_cap"]))
			out["tend"] += float(t["effect"]) * z
	return out


# ---------- Simulation ----------

func _poisson(lam: float) -> int:
	if lam <= 0.0:
		return 0
	if lam > 30.0:
		return maxi(0, roundi(lam + sqrt(lam) * rng.randfn()))
	var limit := exp(-lam)
	var k := 0
	var p := rng.randf()
	while p > limit:
		k += 1
		p *= rng.randf()
	return k


# Time lost to n_mean expected encounters (Poisson), each an exponential loss of mean s seconds;
# for many encounters the sum is drawn from its normal approximation.
func _traffic_loss(n_mean: float, s: float) -> float:
	if n_mean <= 0.0 or s <= 0.0:
		return 0.0
	var n := _poisson(n_mean)
	if n == 0:
		return 0.0
	if n > 20:
		return maxf(0.0, n * s + sqrt(n) * s * rng.randfn())
	var t := 0.0
	for k in n:
		t += -s * log(maxf(rng.randf(), 1e-9))
	return t


# Encounters per lap for one class: {"pass", "passed", "text"}. others = {class: {"n": cars,
# "ratio": their lap time / ours}}.
func traffic_rates(others: Dictionary) -> Dictionary:
	var out := {"pass": 0.0, "passed": 0.0, "text": ""}
	var parts := PackedStringArray()
	for c in others:
		var n := float(others[c]["n"])
		var ratio := float(others[c]["ratio"])
		if n <= 0.0 or ratio <= 0.0:
			continue
		var rate := n * absf(1.0 - 1.0 / ratio)
		if ratio > 1.0:
			out["pass"] += rate     # they are slower: we lap them
		else:
			out["passed"] += rate   # they are quicker: they lap us
		parts.append("%d %s (%s, about %.1f per lap)" % [roundi(n), LeagueSettings.label(str(c)), "lapping them" if ratio > 1.0 else "being lapped", rate])
	out["text"] = ", ".join(parts)
	return out


# For a track where the class has no race yet: energy range and tyre life from the class's use per
# km at its other tracks (x1, median), scaled to this track's length. Marks the track "estimated".
func fill_pit_data(track: Dictionary, cls: String, course: String, before := "") -> void:
	if track.has("tank_laps") and track.has("tyre_laps"):
		return
	var length := 0.0
	var energy := []
	var wear := []
	var limit := {"fuel": 0, "virtual energy": 0}
	for day in Profiles.days:
		if str(day["course"]) == course and float(day["track"].get("length", 0.0)) > 0.0:
			length = float(day["track"]["length"])
		if day["race"].is_empty() or (before != "" and str(day["date"]) >= before):
			continue
		var c: Dictionary = day["race"].get("classes", {}).get(cls, {})
		var f := float(c.get("fuel_km", 0.0))
		var v := float(c.get("ve_km", 0.0))
		if maxf(f, v) > 0.0:
			energy.append(maxf(f, v))
			limit["virtual energy" if v > f else "fuel"] += 1
		if float(c.get("wear_km", 0.0)) > 0.0:
			wear.append(float(c["wear_km"]))
	if length <= 0.0:
		return
	if not track.has("tank_laps") and not energy.is_empty():
		energy.sort()
		track["tank_laps"] = 100.0 / (float(energy[energy.size() / 2]) * length / 1000.0)
		track["energy_limit"] = "virtual energy" if limit["virtual energy"] > limit["fuel"] else "fuel"
		track["pit_estimated"] = true
	if not track.has("tyre_laps") and not wear.is_empty():
		wear.sort()
		track["tyre_laps"] = Profiles.TYRE_USABLE / (float(wear[wear.size() / 2]) * length / 1000.0)
		track["pit_estimated"] = true


# Typical pit-stop loss of a class over all its races (before a date, for backtests), for tracks
# without a measured one.
func class_pit_loss(cls: String, before := "") -> float:
	var xs := []
	for day in Profiles.days:
		if day["race"].is_empty() or (before != "" and str(day["date"]) >= before):
			continue
		var c: Dictionary = day["race"].get("classes", {}).get(cls, {})
		if float(c.get("pit_loss", 0.0)) > 0.0:
			xs.append(float(c["pit_loss"]))
	if xs.is_empty():
		return DEFAULT_PIT_LOSS
	xs.sort()
	return xs[xs.size() / 2]


func _plan_note(track: Dictionary, plan: Dictionary) -> String:
	var parts := PackedStringArray()
	if float(track.get("tank_laps", 0.0)) > 0.0:
		parts.append("%s lasts about %.0f laps at x%.1f" % [str(track.get("energy_limit", "fuel")).capitalize(),
			float(track["tank_laps"]) / maxf(float(plan.get("fuel", 1.0)), 0.01), float(plan.get("fuel", 1.0))])
	else:
		parts.append("no fuel data for this track yet")
	if float(track.get("tyre_laps", 0.0)) > 0.0:
		parts.append("tyres about %.0f laps at x%.1f" % [float(track["tyre_laps"]) / maxf(float(plan.get("tyre", 1.0)), 0.01), float(plan.get("tyre", 1.0))])
	if int(plan.get("min_stops", 0)) > 0:
		parts.append("at least %d stop%s by the rules" % [int(plan["min_stops"]), "" if int(plan["min_stops"]) == 1 else "s"])
	return "Pit stops expected: %s; about %.0f s lost per stop." % ["; ".join(parts), float(track.get("pit_loss", 0.0))]


# Typical lap time of class `other` divided by that of `cls` (> 1: the other class is slower).
# From the series' own races if the two classes met there; else from every race where they met;
# else from both classes' laps at this track (race laps, or quali laps scaled to race pace);
# else from both classes' average speed over all their races. 0 if nothing is known.
func class_ratio(cls: String, other: String, course: String, ctx := {}) -> float:
	if ctx.get("others", {}).has(other):
		return float(ctx["others"][other]["ratio"])
	var met := _met_ratio(cls, other)
	if met > 0.0:
		return met
	# through a class both have raced with (LMP3 -> GT3 -> Hyper)
	var classes := {}
	for day in Profiles.days:
		if not day["race"].is_empty():
			for c in day["race"].get("classes", {}):
				classes[c] = true
	var chain := []
	for x in classes:
		if x == cls or x == other:
			continue
		var a := _met_ratio(cls, x)
		var b := _met_ratio(x, other)
		if a > 0.0 and b > 0.0:
			chain.append(a * b)
	if not chain.is_empty():
		return _avg(chain)
	if course != "":
		var a := Profiles.track_info(course, cls)
		var b := Profiles.track_info(course, other)
		if a["ref_s"] != Profiles.DEFAULT_LAP_S and b["ref_s"] != Profiles.DEFAULT_LAP_S and float(a["ref_s"]) > 0.0:
			return float(b["ref_s"]) / float(a["ref_s"])
	# average speed (km/h) of each class over all its races: slower class = higher lap time
	var kmh := {cls: [], other: []}
	for day in Profiles.days:
		var cs: Dictionary = day["race"].get("classes", {}) if not day["race"].is_empty() else {}
		for c in [cls, other]:
			if cs.has(c) and float(cs[c].get("kmh", 0.0)) > 0.0:
				kmh[c].append(float(cs[c]["kmh"]))
	if kmh[cls].is_empty() or kmh[other].is_empty():
		return 0.0
	return _avg(kmh[cls]) / _avg(kmh[other])


# Median lap-time ratio other / cls over the races where both classes ran, 0 if they never met.
func _met_ratio(cls: String, other: String) -> float:
	var ratios := []
	for day in Profiles.days:
		var cs: Dictionary = day["race"].get("classes", {}) if not day["race"].is_empty() else {}
		if cs.has(cls) and cs.has(other) and float(cs[cls].get("ref_s", 0.0)) > 0.0 and float(cs[other].get("ref_s", 0.0)) > 0.0:
			ratios.append(float(cs[other]["ref_s"]) / float(cs[cls]["ref_s"]))
	if ratios.is_empty():
		return 0.0
	ratios.sort()
	return ratios[ratios.size() / 2]


# Race lap of a class at a track from its saved telemetry lap (x its TEL_RACE_RATIO), 0 if there is none.
func telemetry_race_lap(course: String, cls: String) -> float:
	for p in TrackStore.list():
		if str(p["course"]) == course and str(p["class"]) == cls:
			var t := float(p.get("lap", {}).get("time_s", 0.0))
			if t > 0.0:
				return t * tel_ratio(cls)
	return 0.0


func tel_ratio(cls: String) -> float:
	return float(TEL_RACE_RATIO.get(cls, TEL_RACE_RATIO_DEFAULT))


func _avg(a: Array) -> float:
	var s := 0.0
	for x in a:
		s += float(x)
	return s / maxf(a.size(), 1)


# The classes that regularly race in a series (in at least half of its last SERIES_RACES races),
# fastest first. code "" = the series of the latest race.
# Fixed speed order for a one-off's classes before it has run (quickest first); others after.
const CLASS_ORDER := ["Hyper", "LMP2", "LMP2_ELMS", "LMP3", "GTE", "GT3"]


static func class_rank(c: String) -> int:
	var i := CLASS_ORDER.find(c)
	return i if i >= 0 else CLASS_ORDER.size()


func series_classes(code: String) -> Array:
	if code == LeagueSettings.ONEOFF:   # one-off: the classes set for it (Predict), fastest first
		var set_cls: Array = (LeagueSettings.get_value("oneoff_classes") as Array).duplicate()
		if not set_cls.is_empty():
			set_cls.sort_custom(func(a, b): return class_rank(str(a)) < class_rank(str(b)))
			return set_cls
	var seen := {}    # class -> [lap time / quickest class's lap time, per race]
	var races := 0
	for i in range(Profiles.days.size() - 1, -1, -1):
		var day: Dictionary = Profiles.days[i]
		if day.get("training", false) or day["race"].is_empty():
			continue
		if code == "":
			code = str(day.get("series", ""))
		if str(day.get("series", "")) != code:
			continue
		races += 1
		var cs: Dictionary = day["race"].get("classes", {})
		var quickest := INF
		for c in cs:
			if float(cs[c].get("ref_s", 0.0)) > 0.0:
				quickest = minf(quickest, float(cs[c]["ref_s"]))
		for c in cs:
			if not seen.has(c):
				seen[c] = []
			seen[c].append(float(cs[c].get("ref_s", 0.0)) / quickest if quickest < INF and float(cs[c].get("ref_s", 0.0)) > 0.0 else 9.0)
		if races >= SERIES_RACES:
			break
	var out := []
	for c in seen:
		if seen[c].size() * 2 >= races:
			out.append(c)
	out.sort_custom(func(a, b): return _avg(seen[a]) < _avg(seen[b]))
	return out


# What a series looks like for one class, from its last SERIES_RACES races with that class:
# {"races", "minutes" (typical length, 0 = unknown), "others": {class: {"n", "ratio"}}}.
# code "" = any series (the latest races of the class, whatever their series).
func series_context(code: String, cls: String, before := "") -> Dictionary:
	var mins := []
	var others := {}   # class -> {"n": [], "ratio": []}
	var races := 0
	if code == "":
		# any series: follow the series of the class's latest race (mixing series would put
		# classes on track together that never meet)
		for i in range(Profiles.days.size() - 1, -1, -1):
			var d: Dictionary = Profiles.days[i]
			if not d.get("training", false) and not d["race"].is_empty() and d["race"].get("classes", {}).has(cls) \
					and (before == "" or str(d["date"]) < before):
				code = str(d.get("series", ""))
				break
	for i in range(Profiles.days.size() - 1, -1, -1):
		var day: Dictionary = Profiles.days[i]
		if day.get("training", false) or day["race"].is_empty() or not day["race"].get("classes", {}).has(cls):
			continue
		if code != "" and str(day.get("series", "")) != code:
			continue
		if before != "" and str(day["date"]) >= before:
			continue
		races += 1
		var cs: Dictionary = day["race"]["classes"]
		if int(day["race"].get("minutes", 0)) > 0:
			mins.append(int(day["race"]["minutes"]))
		var ref := float(cs[cls].get("ref_s", 0.0))
		for c in cs:
			if c == cls or ref <= 0.0 or float(cs[c].get("ref_s", 0.0)) <= 0.0:
				continue
			if not others.has(c):
				others[c] = {"n": [], "ratio": []}
			others[c]["n"].append(float(cs[c].get("n", 0)))
			others[c]["ratio"].append(float(cs[c]["ref_s"]) / ref)
		if races >= SERIES_RACES:
			break
	var out := {"races": races, "minutes": 0, "others": {}, "series": code}
	if not mins.is_empty():
		mins.sort()
		out["minutes"] = mins[mins.size() / 2]
	for c in others:
		# a class that ran in under half of these races is not a regular part of the series
		if others[c]["n"].size() * 2 < races:
			continue
		var r: Array = others[c]["ratio"]
		r.sort()
		var n_sum := 0.0
		for x in others[c]["n"]:
			n_sum += x
		out["others"][c] = {"n": n_sum / others[c]["n"].size(), "ratio": r[r.size() / 2]}
	return out


# inputs: driver_inputs(...) in GRID ORDER when mode is ACTUAL_GRID (pole first).
# Returns arrays (same order as inputs): pole, front, exp_grid, win, podium, top10, exp_pos.
func simulate(inputs: Array, track: Dictionary, mode: int, sims: int, prm: Dictionary = {}) -> Dictionary:
	var P := params if prm.is_empty() else prm
	var m := inputs.size()
	var t_ref: float = track["ref_s"]
	var plan: Dictionary = track.get("plan", {})
	var wx := str(plan.get("weather", "dry"))
	var rain := clampf(float(plan.get("rain", WX_DEFAULT_RAIN)), 0.0, 1.0)
	var exp_wet := 1.0 if wx == "wet" else (rain if wx == "mixed" else 0.0)   # expected wet share
	var laps := maxi(1, int(float(track["minutes"]) * 60.0 / (t_ref * (1.0 + WET_SLOW * exp_wet))) + 1)
	var base := []        # % pace incl. track-fit adjustment
	var qbase := []
	var lap_sd := []      # seconds, summed over the race
	var tl_cost := []     # expected seconds lost to track limits
	var tl_n := []        # expected track-limit warnings over the race
	var tl_pen := []      # penalty rate over the race
	var con_rate := []    # contacts over the race
	var dnf := []         # chance of retiring
	var costly_n := []    # expected costly laps over the race
	var costly_s := []    # seconds one costs on average
	var costly_on := float(P.get("costly", 0.0))
	var stops := []       # planned pit stops per driver
	# pit stops: track["plan"] = {"pits": expected?, "fuel": x, "tyre": x, "min_stops": n}
	var pit_loss := float(track.get("pit_loss", 0.0))
	var tank_laps := float(track.get("tank_laps", 0.0)) / maxf(float(plan.get("fuel", 1.0)), 0.01)
	var tyre_laps := float(track.get("tyre_laps", 0.0)) / maxf(float(plan.get("tyre", 1.0)), 0.01)
	# a penalty is a drive-through: what one costs at this track (Profiles.drive_through), else the setting
	var pen_s := float(track.get("pen_s", P["pen_s"]))
	var tr: Dictionary = track.get("traffic", {})
	var tr_on := float(P.get("traffic", 0.0))
	var n_pass := float(tr.get("pass", 0.0)) * laps     # expected encounters over the race
	var n_passed := float(tr.get("passed", 0.0)) * laps
	var s_pass := tr_on * TRAFFIC_PASS / 100.0 * t_ref       # seconds per encounter
	var s_passed := tr_on * TRAFFIC_PASSED / 100.0 * t_ref
	for d in inputs:
		var adj: float = P["fit"] * (B_WEAR * d["wear_z"] * track["wear_z"]
			+ B_TOP * d["top_z"] * track["top_z"] + B_FUEL * d["fuel_z"] * track["fuel_z"])
		var p_track := float(P.get("p_track", 0.0))
		var p_tend := float(P.get("p_tend", 0.0))
		var kg_slow := float(ballast_effect()["k"]) * float(P.get("ballast", 1.0)) * float(d.get("ballast", 0.0))
		var form := float(P.get("p_form", 0.0)) * FORM_SHARE * float(d.get("form", 0.0))
		base.append(d["pace"] + adj + p_track * float(d.get("track_gap_r", 0.0)) + p_tend * float(d.get("tend", 0.0)) + kg_slow + form)
		qbase.append(d["qpace"] + p_track * float(d.get("track_gap_q", 0.0)) + p_tend * float(d.get("tend", 0.0)) + kg_slow + form)
		var n_stops := 0
		if bool(plan.get("pits", false)) and pit_loss > 0.0:
			# Everyone gets the class's number of stops: drivers save fuel to make the strategy rather
			# than make an extra stop. Giving thirstier drivers their own (sometimes one more) stop made
			# the backtest worse (autumn 2026: log-loss 1.55 -> 1.66 on races with planned stops);
			# with the class count it improves slightly (Brier 0.2313 -> 0.2304).
			if tank_laps > 0.0:
				n_stops = maxi(n_stops, int(ceil(float(laps) / tank_laps)) - 1)
			if tyre_laps > 0.0:
				n_stops = maxi(n_stops, int(ceil(float(laps) / tyre_laps)) - 1)
			n_stops = maxi(n_stops, int(plan.get("min_stops", 0)))
		stops.append(n_stops)
		lap_sd.append(d["cons"] * P["lap_noise"] / 100.0 * t_ref * sqrt(laps))
		tl_cost.append(d["tl"] * laps * P["tl_cost"])
		tl_n.append(d["tl"] * laps)
		tl_pen.append((float(d.get("tlp", 0.0)) if float(P.get("tl_learned", 0.0)) > 0.0 else d["tl"] * P["tl_pen"]) * laps)
		con_rate.append(d["con"] * laps)
		dnf.append(float(d.get("dnf", 0.0)) if float(P.get("dnf", 0.0)) > 0.0 else 0.0)
		costly_n.append(costly_on * float(d.get("costly", 0.0)) * laps)
		costly_s.append(float(d.get("costly_cost", Profiles.COSTLY_COST)))
	var pole := []
	var front := []
	var egrid := []
	var win := []
	var pod := []
	var t10 := []
	var epos := []
	for i in m:
		pole.append(0)
		front.append(0)
		egrid.append(0)
		win.append(0)
		pod.append(0)
		t10.append(0)
		epos.append(0)
	# weather: one tyre change costs about a pit stop even in races without planned stops
	var wx_loss := float(track.get("wx_pit_loss", pit_loss if pit_loss > 0.0 else DEFAULT_PIT_LOSS))
	var win_rain := []
	win_rain.resize(m)
	win_rain.fill(0)
	var pod_rain := []   # as win_rain: podiums and summed places in the runs that saw rain
	pod_rain.resize(m)
	pod_rain.fill(0)
	var epos_rain := []
	epos_rain.resize(m)
	epos_rain.fill(0.0)
	var sq_rain := epos_rain.duplicate()   # summed squared places, for how sure the average is
	var sq_all := epos_rain.duplicate()
	var rain_sims := 0
	var change_total := 0
	var keep_orders := bool(plan.get("keep_orders", false))   # season scenarios: every run's finishing order
	var orders := []
	var tot := []
	tot.resize(m)
	var qs := []
	qs.resize(m)
	var gpos := []
	gpos.resize(m)
	var idx := range(m)
	var qidx := range(m)
	var by_total := func(a, b): return tot[a] < tot[b]
	var by_quali := func(a, b): return qs[a] < qs[b]
	for s in sims:
		# --- weather: wet share of the race, number of changes, wet quali ---
		var wet_share := 0.0
		var changes := 0
		var q_wet := false
		if wx == "wet":
			wet_share = 1.0
			q_wet = true
		elif wx == "mixed":
			q_wet = wx_rng.randf() < rain   # quali has its own weather, before the race
			var cur := wx_rng.randf() < rain
			var n_wet := 0
			for k in WX_STAGES:
				if k > 0 and wx_rng.randf() > WX_PERSIST:
					var nxt := wx_rng.randf() < rain
					if nxt != cur:
						changes += 1
					cur = nxt
				if cur:
					n_wet += 1
			wet_share = float(n_wet) / WX_STAGES
		if wet_share > 0.0:
			rain_sims += 1
		change_total += changes
		# --- grid ---
		if mode == Mode.ACTUAL_GRID:
			for i in m:
				gpos[i] = i + 1
		else:
			for i in m:
				qs[i] = qbase[i] + (float(inputs[i].get("wet", 0.0)) if q_wet else 0.0) + rng.randfn(0.0, P["sq"])
				if inputs[i].get("quali_ban", false):
					qs[i] += 1000.0   # licence points: a qualifying ban starts from the back
			qidx.sort_custom(by_quali)
			for k in m:
				gpos[qidx[k]] = k + 1
				if k == 0:
					pole[qidx[k]] += 1
				if k < 2:
					front[qidx[k]] += 1
			for i in m:
				egrid[i] += gpos[i]
		# --- race ---
		for i in m:
			var t: float = laps * t_ref * (1.0 + (base[i] + float(inputs[i].get("wet", 0.0)) * wet_share + rng.randfn(0.0, P["sig_form"])) / 100.0)
			if wet_share > 0.0:
				t *= 1.0 + WET_SLOW * wet_share
			for c in changes:   # tyre change, and whether its timing paid off
				t += wx_loss + wx_rng.randfn(0.0, WX_SWITCH_SD * wx_loss)
			if mode != Mode.RACE_ONLY:
				t += gpos[i] * P["g_grid"]
			t += rng.randfn() * lap_sd[i]
			var rand_inc := float(P.get("rand_inc", 0.0)) > 0.0
			if rand_inc:
				# a random number of warnings this race, each a random loss (mostly small, now and
				# then a bigger one); the same average as the fixed amount
				for w in _poisson(tl_n[i]):
					t += -float(P["tl_cost"]) * log(maxf(rng.randf(), 1e-9))
			else:
				t += tl_cost[i]
			t += _poisson(tl_pen[i]) * pen_s
			for c in _poisson(con_rate[i]):
				var hit: float = P["c0"]
				var severity := 1.0
				if rand_inc:   # from a tap to a spin, from cosmetic to real damage; same averages
					hit = -float(P["c0"]) * log(maxf(rng.randf(), 1e-9))
					severity = -log(maxf(rng.randf(), 1e-9))
				t += hit + t_ref * P["dmg"] / 100.0 * laps * (1.0 - rng.randf()) * severity
			for k in stops[i]:
				t += pit_loss + pit_rng.randfn(0.0, PIT_SD)
			if tr_on > 0.0:
				t += _traffic_loss(n_pass, s_pass) + _traffic_loss(n_passed, s_passed)
			if costly_on > 0.0:
				t += _traffic_loss(costly_n[i], costly_s[i])   # mistakes: a random count, each a random loss
			if dnf[i] > 0.0 and rng.randf() < dnf[i] * (1.0 + WX_DNF_PER_CHANGE * changes):
				t += 1.0e7 + rng.randf()   # retired: classified behind every finisher
			tot[i] = t
		idx.sort_custom(by_total)
		if keep_orders:
			var o := PackedInt32Array()
			for k in m:
				if tot[idx[k]] < 1.0e7:   # retired drivers score nothing
					o.append(idx[k])
			orders.append(o)
		for k in m:
			var who: int = idx[k]
			epos[who] += k + 1
			sq_all[who] += (k + 1) * (k + 1)
			if wet_share > 0.0:
				epos_rain[who] += k + 1
				sq_rain[who] += (k + 1) * (k + 1)
			if k == 0:
				win[who] += 1
				if wet_share > 0.0:
					win_rain[who] += 1
			if k < 3:
				pod[who] += 1
				if wet_share > 0.0:
					pod_rain[who] += 1
			if k < 10:
				t10[who] += 1
		if s % 500 == 499:
			await get_tree().process_frame
	var f := float(sims)
	var out := {"laps": laps, "stops": stops, "pole": [], "front": [], "exp_grid": [], "win": [], "podium": [], "top10": [], "exp_pos": []}
	if keep_orders:
		out["orders"] = orders
	if wx == "mixed":
		# win chances split by whether the run saw rain: the "if it rains" swing
		out["wx"] = {"rain_share": rain_sims / f, "changes": change_total / f, "win_rain": [], "win_dry": [],
			"pod_rain": [], "pod_dry": [], "pos_rain": [], "pos_dry": [], "sure": []}
		var nr := float(maxi(rain_sims, 1))
		var nd := float(maxi(sims - rain_sims, 1))
		for i in m:
			out["wx"]["win_rain"].append(win_rain[i] / nr)
			out["wx"]["win_dry"].append((win[i] - win_rain[i]) / nd)
			out["wx"]["pod_rain"].append(pod_rain[i] / nr)
			out["wx"]["pod_dry"].append((pod[i] - pod_rain[i]) / nd)
			out["wx"]["pos_rain"].append(epos_rain[i] / nr)
			out["wx"]["pos_dry"].append((epos[i] - epos_rain[i]) / nd)
			# which of the three swings are more than the simulation's own luck of the draw
			var x: Dictionary = out["wx"]
			var sure := []
			for what in ["win", "pod"]:
				var a: float = x[what + "_rain"][i]
				var b: float = x[what + "_dry"][i]
				if absf(a - b) > SWING_SE * sqrt(a * (1.0 - a) / nr + b * (1.0 - b) / nd):
					sure.append(what)
			var va := maxf(sq_rain[i] / nr - pow(x["pos_rain"][i], 2), 0.0)
			var vb := maxf((sq_all[i] - sq_rain[i]) / nd - pow(x["pos_dry"][i], 2), 0.0)
			if absf(x["pos_rain"][i] - x["pos_dry"][i]) > SWING_SE * sqrt(va / nr + vb / nd):
				sure.append("pos")
			x["sure"].append(sure)
	for i in m:
		out["pole"].append(pole[i] / f)
		out["front"].append(front[i] / f)
		out["exp_grid"].append(egrid[i] / f)
		out["win"].append(win[i] / f)
		out["podium"].append(pod[i] / f)
		out["top10"].append(t10[i] / f)
		out["exp_pos"].append(epos[i] / f)
	return out


# ---------- Live forecast ----------

# names: grid order (pole first) for ACTUAL_GRID, any order otherwise.
# course "" = the most recent track in the data; minutes / lap_s of 0 = take them from the data.
# Returns {"rows": [...sorted by expected finish...], "track": {...}, "laps": int, "notes": [...]}
# field: the other classes in the race and their car counts ({class: cars}), as set on the Predict
# screen; empty = take them from the series' recent races.
# plan: pit stops for this race, {"pits": expected?, "fuel": x, "tyre": x, "min_stops": n}, as set on
# the Predict screen; empty = the series' current rules.
func forecast(names: Array, cls: String, mode: int, course := "", minutes := 0, lap_s := 0.0, series := "",
		field := {}, plan := {}) -> Dictionary:
	var notes := []
	if course == "":
		course = Profiles.latest_course()
	var track = Profiles.track_info(course, cls)
	# race lap: typed on the Predict screen, else the telemetry lap + 2%, else the league results
	var tel_lap := telemetry_race_lap(course, cls)
	if lap_s > 0.0:
		track["ref_s"] = lap_s
	elif tel_lap > 0.0:
		var league_lap := float(track["ref_s"])
		track["ref_s"] = tel_lap
		notes.append("Race lap %d:%04.1f: the telemetry lap + %s%%." % [int(tel_lap / 60.0), fmod(tel_lap, 60.0),
			String.num((tel_ratio(cls) - 1.0) * 100.0, 1)])
		# a big gap usually means wet league races here, or telemetry from another layout or car
		if track["known_race"] and league_lap > 0.0 and absf(tel_lap / league_lap - 1.0) > TEL_CHECK:
			if track.get("ref_wet", false):
				notes.append("League races here were all wet (%d:%04.1f, %+.0f%% vs telemetry): if this one is wet too, type a lap time." % [
					int(league_lap / 60.0), fmod(league_lap, 60.0), 100.0 * (league_lap / tel_lap - 1.0)])
			else:
				notes.append("Check the lap time: dry league races here ran %d:%04.1f (%+.0f%% vs telemetry). Type a lap time to override." % [
					int(league_lap / 60.0), fmod(league_lap, 60.0), 100.0 * (league_lap / tel_lap - 1.0)])
	var ctx := series_context(series, cls)
	var series_name := LeagueSettings.series_name(series)
	if minutes > 0:
		track["minutes"] = minutes
	elif int(ctx["minutes"]) > 0:
		track["minutes"] = int(ctx["minutes"])
		notes.append("%d min: the usual length of %s races with %s." % [ctx["minutes"],
			series_name if series_name != "" else "the latest", LeagueSettings.label(cls)])
	if series != "" and int(ctx["races"]) == 0:
		notes.append("No %s race with %s yet: series length and traffic unknown." % [series_name, LeagueSettings.label(cls)])
	var others: Dictionary = ctx["others"]
	if not field.is_empty() or field.has("_set"):
		others = {}
		for c in field:
			if str(c) == "_set" or int(field[c]) <= 0:
				continue
			var ratio := class_ratio(cls, str(c), course, ctx)
			if ratio <= 0.0:
				notes.append("No lap times to compare %s with %s yet: left out of the traffic." % [LeagueSettings.label(str(c)), LeagueSettings.label(cls)])
				continue
			others[c] = {"n": float(field[c]), "ratio": ratio}
	track["traffic"] = traffic_rates(others)
	if float(params.get("traffic", 0.0)) > 0.0:
		if str(track["traffic"]["text"]) != "":
			notes.append("Traffic: %s." % track["traffic"]["text"])
		else:
			notes.append("Traffic: none (no other class in %s)." % ("these races" if series == "" else series_name + " races"))
	if not Profiles.has_data():
		notes.append("No lap-data fingerprints saved yet: drivers are rated from Elo only. Drop your XML folder to backfill them.")
	elif not track["known_race"]:
		notes.append("No earlier race at this track: %s, and tyre / fuel track effects are off." % [
			"lap time from telemetry" if tel_lap > 0.0 and lap_s <= 0.0 else "lap time comes from quali (or a default)"])
	var dt := Profiles.drive_through(course)
	if int(dt["league_n"]) > 0:
		notes.append("Penalties are drive-throughs: about %d s each here (%s)." % [roundi(float(dt["s"])),
			"%d served at this track, %d s typical" % [dt["n"], roundi(float(dt["track"]))] if int(dt["n"]) > 0 else "the league's typical, none served here yet"])
	var inputs := driver_inputs(names, cls, "", course)
	# success ballast for the next race of the series
	var kg := SuccessBallast.current(series_name) if series_name != "" else {}
	var n_kg := 0
	for d in inputs:
		d["ballast"] = float(kg.get(d["name"], 0))
		n_kg += 1 if float(d["ballast"]) > 0.0 else 0
	# licence points: a qualifying ban starts from the back (only when the grid is predicted)
	var qbans := PackedStringArray()
	if Licence.on():
		for d in inputs:
			for b in Licence.pending(str(d["name"]), str(ctx.get("series", series))):
				if b["action"] == "quali_ban":
					d["quali_ban"] = true
					qbans.append(Elo.pretty(str(d["name"])))
				elif b["action"] == "race_ban":
					notes.append("%s has a %s (licence points) for this race." % [Elo.pretty(str(d["name"])), str(b["name"]).to_lower()])
	if not qbans.is_empty():
		notes.append("%s: %s (licence points), %s." % [", ".join(qbans), "qualifying ban" if qbans.size() == 1 else "qualifying bans",
			"put at the back of the grid" if mode != Mode.ACTUAL_GRID else "the grid as typed is used"])
	if n_kg > 0:
		if float(params.get("ballast", 0.0)) > 0.0:
			notes.append("Success ballast: %d driver%s carry some; 10 kg costs about %s s per 100 s of lap." % [
				n_kg, "" if n_kg == 1 else "s", String.num(ballast_k() * 10.0, 2)])
		else:
			notes.append("Success ballast: %d driver%s carry some, not applied (the Success ballast upgrade is off)." % [n_kg, "" if n_kg == 1 else "s"])
	var on := []
	for u in UPGRADES:
		if float(params.get(u[0], 0.0)) > 0.0:
			on.append(u[1].to_lower())
	if not on.is_empty():
		notes.append("Upgrades on: " + ", ".join(PackedStringArray(on)) + ".")
	if plan.is_empty():
		plan = LeagueSettings.rules_for(series if series != "" else str(ctx.get("series", "")), 0)
	track["plan"] = plan
	var wx := str(plan.get("weather", "dry"))
	if wx != "dry":
		track["wx_pit_loss"] = class_pit_loss(cls)
	if bool(plan.get("pits", false)):
		if not track.has("pit_loss"):
			track["pit_loss"] = class_pit_loss(cls)
		fill_pit_data(track, cls, course)
		notes.append(_plan_note(track, plan))
		if track.get("pit_estimated", false):
			notes.append("No %s race at this track yet: fuel / energy and tyre use estimated from the class's other tracks." % LeagueSettings.label(cls))
	else:
		notes.append("No planned pit stops (as set for this race).")
	var res := await simulate(inputs, track, mode, N_SIMS)
	if bool(plan.get("pits", false)):
		var counts := {}
		for n in res["stops"]:
			counts[n] = int(counts.get(n, 0)) + 1
		var parts := PackedStringArray()
		var ks := counts.keys()
		ks.sort()
		for k in ks:
			parts.append("%d driver%s %d stop%s" % [counts[k], "" if counts[k] == 1 else "s", k, "" if k == 1 else "s"])
		notes.append("Planned stops: " + ", ".join(parts) + ".")
	if wx == "wet":
		notes.append("Wet race: laps about %d%% slower, each driver's wet pace applied; quali wet too." % roundi(WET_SLOW * 100.0))
	elif wx == "mixed":
		notes.append("Mixed weather, %d%% chance of rain per stage: %d%% of the runs saw rain, %.1f changes of conditions on average (each one: a tyre change whose timing is a lottery, and more retirements)." % [
			roundi(100.0 * float(plan.get("rain", WX_DEFAULT_RAIN))), roundi(100.0 * float(res["wx"]["rain_share"])), float(res["wx"]["changes"])])
	var rows := []
	for i in inputs.size():
		var d: Dictionary = inputs[i]
		rows.append({
			"name": d["name"],
			"grid": i + 1 if mode == Mode.ACTUAL_GRID else 0,
			"pace": d["pace"], "qpace": d["qpace"], "n_r": d["n_r"], "known": d["known"],
			"pole": res["pole"][i], "front": res["front"][i], "exp_grid": res["exp_grid"][i],
			"win": res["win"][i], "podium": res["podium"][i], "top10": res["top10"][i],
			"exp_pos": res["exp_pos"][i],
			"stops": res["stops"][i],
			"track_gap": d["track_gap_r"], "tend": d["tend"],
			"wet": d["wet"],
			"ballast": d["ballast"],
			"form": d["form"],
			"win_rain": res["wx"]["win_rain"][i] if res.has("wx") else -1.0,
			"win_dry": res["wx"]["win_dry"][i] if res.has("wx") else -1.0,
			"pod_rain": res["wx"]["pod_rain"][i] if res.has("wx") else -1.0,
			"pod_dry": res["wx"]["pod_dry"][i] if res.has("wx") else -1.0,
			"pos_rain": res["wx"]["pos_rain"][i] if res.has("wx") else -1.0,
			"pos_dry": res["wx"]["pos_dry"][i] if res.has("wx") else -1.0,
			"rain_sure": res["wx"]["sure"][i] if res.has("wx") else [],
		})
	rows.sort_custom(func(a, b): return a["exp_pos"] < b["exp_pos"])
	var ret := expected_dnfs(inputs.map(func(d): return float(d.get("dnf", 0.0))) if float(params.get("dnf", 0.0)) > 0.0 else [])
	return {"rows": rows, "track": track, "laps": res["laps"], "notes": notes, "dnf": ret, "weather": wx,
		"orders": res.get("orders", []), "names": inputs.map(func(d): return d["name"]),
		"rain": float(plan.get("rain", WX_DEFAULT_RAIN)) if wx == "mixed" else (1.0 if wx == "wet" else 0.0)}


# How many drivers retire, from each one's retirement chance: the exact distribution of the count
# (each driver retires or not, independently). {"expected", "lo", "hi", "range", "p_none"}, the
# range holding 80% of the outcomes; {} without chances.
static func expected_dnfs(chances: Array) -> Dictionary:
	if chances.is_empty():
		return {}
	var dist := [1.0]   # dist[k] = chance that k drivers have retired so far
	var total := 0.0
	for p in chances:
		var q := clampf(float(p), 0.0, 1.0)
		total += q
		var nxt := []
		nxt.resize(dist.size() + 1)
		nxt.fill(0.0)
		for k in dist.size():
			nxt[k] += dist[k] * (1.0 - q)
			nxt[k + 1] += dist[k] * q
		dist = nxt
	var cum := 0.0
	var lo := -1
	var hi := 0
	for k in dist.size():
		cum += float(dist[k])
		if lo < 0 and cum > 0.1:
			lo = k
		if cum >= 0.9:
			hi = k
			break
	lo = maxi(lo, 0)
	return {"expected": total, "lo": lo, "hi": hi, "p_none": float(dist[0]),
		"range": ("%d" % lo) if lo == hi else "%d to %d" % [lo, hi]}


# ---------- Backtest ----------

# One record per past race with enough history: {"date", "cls", "course", "names" (in grid order), "pos"}
func backtest_races() -> Array:
	var races := []
	for day in Profiles.days:
		if day["race"].is_empty() or day.get("training", false):
			continue
		for cls in day["race"]["classes"]:
			var rows := []
			for nm in day["race"]["drivers"]:
				var r: Dictionary = day["race"]["drivers"][nm]
				if r["cls"] == cls and r["grid"] > 0 and r["pos"] > 0:
					rows.append({"name": nm, "grid": r["grid"], "pos": r["pos"], "mass": float(r.get("mass", 0.0))})
			if rows.size() < 8:
				continue
			var known := 0
			for r in rows:
				if Profiles.raw_stats(r["name"], cls, day["date"])["n_r"] > 0:
					known += 1
			if known < rows.size() * 0.5:
				continue
			rows.sort_custom(func(a, b): return a["grid"] < b["grid"])
			var names := []
			var pos := []
			var mass := []
			for r in rows:
				names.append(r["name"])
				pos.append(r["pos"])
				mass.append(r["mass"])
			var others := {}
			var cs: Dictionary = day["race"]["classes"]
			for c in cs:
				if c != cls and float(cs[c].get("ref_s", 0.0)) > 0.0 and float(cs[cls].get("ref_s", 0.0)) > 0.0:
					others[c] = {"n": float(cs[c].get("n", 0)), "ratio": float(cs[c]["ref_s"]) / float(cs[cls]["ref_s"])}
			races.append({"date": day["date"], "cls": cls, "course": day["course"], "names": names, "pos": pos, "mass": mass,
				"others": others, "series": str(day.get("series", "")), "rules": day.get("rules", {})})
	return races


# Scores one mode on the past races: podium + top-10 Brier (lower is better), winner log-loss.
# cache (optional): race index -> {"inputs", "track"}, filled on first use, so several variants
# of the assumptions can be scored without recomputing every driver's history.
func _score(races: Array, mode: int, sims: int, prm: Dictionary, cache := {}) -> Dictionary:
	var brier := 0.0
	var ll := 0.0
	for ri in races.size():
		var r: Dictionary = races[ri]
		if not cache.has(ri):
			cache[ri] = {
				"inputs": driver_inputs(r["names"], r["cls"], r["date"], r["course"]),
				"track": Profiles.track_info(r["course"], r["cls"], r["date"], r["date"]),
			}
			for i in r.get("mass", []).size():   # the ballast each car carried that day
				cache[ri]["inputs"][i]["ballast"] = r["mass"][i]
			cache[ri]["track"]["traffic"] = traffic_rates(r.get("others", {}))
			cache[ri]["track"]["plan"] = r.get("rules", {})
			if bool(r.get("rules", {}).get("pits", false)):
				if not cache[ri]["track"].has("pit_loss"):
					cache[ri]["track"]["pit_loss"] = class_pit_loss(r["cls"], r["date"])
				fill_pit_data(cache[ri]["track"], r["cls"], r["course"], r["date"])
		var inputs: Array = cache[ri]["inputs"]
		var track: Dictionary = cache[ri]["track"]
		var res := await simulate(inputs, track, mode, sims, prm)
		var m: int = inputs.size()
		var b := 0.0
		var winner := 0
		for i in m:
			var pos: int = r["pos"][i]
			b += pow(res["podium"][i] - (1.0 if pos <= 3 else 0.0), 2) / m
			b += pow(res["top10"][i] - (1.0 if pos <= 10 else 0.0), 2) / m
			if pos == 1:
				winner = i
		brier += b
		ll += -log(maxf(res["win"][winner], 1.0 / sims))
		await get_tree().process_frame
	return {"brier": brier / races.size(), "ll": ll / races.size()}


# Replays history in all three modes with the current assumptions.
# Use as: var s = await Predict.run_backtest()
func run_backtest() -> Dictionary:
	var races := backtest_races()
	var out := {"races": races.size(), "modes": {}}
	if races.size() < 4:
		out["note"] = "Need at least 4 past races with lap data. Drop your XML folder to backfill fingerprints."
		last_backtest = out
		return out
	# fixed random draws, so pressing Backtest twice gives the same numbers and settings compare fairly
	rng.seed = 20261028
	pit_rng.seed = 7
	out["modes"]["Actual grid"] = await _score(races, Mode.ACTUAL_GRID, BACKTEST_SIMS, {})
	out["modes"]["Predicted quali, then race"] = await _score(races, Mode.PREDICTED_QUALI, BACKTEST_SIMS, {})
	out["modes"]["Race only (no grid)"] = await _score(races, Mode.RACE_ONLY, BACKTEST_SIMS, {})
	rng.randomize()
	pit_rng.randomize()
	last_backtest = out
	return out


# Replays past races with each upgrade off and on (same random draws for every variant, so the
# comparison is fair), in both forecast modes, and switches on only the upgrades that make the
# forecasts better, then checks them together. Slow: a minute or more on a big archive.
# Returns {"races", "rows": [{"name", "brier", "ll"}], "on": [names kept], "note"?}
func test_upgrades() -> Dictionary:
	var races := backtest_races()
	var out := {"races": races.size(), "rows": [], "on": [], "strength": {}}
	if races.size() < 4:
		out["note"] = "Need at least 4 past races with lap data."
		return out
	var cache := {}
	var base := params.duplicate()
	for u in UPGRADES:
		base[u[0]] = 0.0
	var b0 := await _score_both(races, base, cache)
	out["rows"].append({"name": "Without upgrades", "brier": b0["brier"], "ll": b0["ll"]})
	var keep := base.duplicate()
	for u in UPGRADES:
		var prm := base.duplicate()
		prm[u[0]] = 1.0
		var sc := await _score_both(races, prm, cache)
		out["rows"].append({"name": "+ " + u[1], "brier": sc["brier"], "ll": sc["ll"]})
		if sc["brier"] < b0["brier"] - UPGRADE_MARGIN:
			keep[u[0]] = 1.0
			out["on"].append(u[1])
	# strength: each kept upgrade that has a strength (not the on/off pit stops) is also tried
	# at half and one-and-a-half, keeping whichever scores best
	for u in UPGRADES:
		if u[0] == "pits" or keep[u[0]] <= 0.0:
			continue
		var best_v := 1.0
		var best_b := INF
		for row in out["rows"]:
			if row["name"] == "+ " + u[1]:
				best_b = row["brier"]
		for v in STRENGTHS:
			var prm := base.duplicate()
			prm[u[0]] = v
			var sc := await _score_both(races, prm, cache)
			out["rows"].append({"name": "  %s at %.1f" % [u[1], v], "brier": sc["brier"], "ll": sc["ll"]})
			if sc["brier"] < best_b - UPGRADE_MARGIN:   # 1.0 stays unless another strength is clearly better
				best_b = sc["brier"]
				best_v = v
		keep[u[0]] = best_v
		out["strength"][u[1]] = best_v
	if out["on"].size() > 1:
		var together := await _score_both(races, keep, cache)
		out["rows"].append({"name": "Kept upgrades together", "brier": together["brier"], "ll": together["ll"]})
		if together["brier"] >= b0["brier"]:
			keep = base.duplicate()
			out["on"] = []
	for u in UPGRADES:
		params[u[0]] = keep[u[0]]
	save_settings()
	rng.randomize()
	pit_rng.randomize()
	return out


# Average of the actual-grid and predicted-quali scores, with fixed random draws
func _score_both(races: Array, prm: Dictionary, cache: Dictionary) -> Dictionary:
	rng.seed = 20261028
	pit_rng.seed = 7
	var a := await _score(races, Mode.ACTUAL_GRID, BACKTEST_SIMS, prm, cache)
	rng.seed = 20261029
	pit_rng.seed = 8
	var q := await _score(races, Mode.PREDICTED_QUALI, BACKTEST_SIMS, prm, cache)
	return {"brier": (a["brier"] + q["brier"]) / 2.0, "ll": (a["ll"] + q["ll"]) / 2.0}


# Tries a few race-day-noise levels (actual-grid mode) and keeps the best. Slow: a few tens of seconds.
func fit_noise() -> Dictionary:
	var races := backtest_races()
	var out := {"races": races.size(), "table": []}
	if races.size() < 4:
		out["note"] = "Need at least 4 past races with lap data."
		return out
	var best := INF
	var best_val := float(params["sig_form"])
	for v in [0.3, 0.4, 0.5, 0.6, 0.7]:
		var prm := params.duplicate()
		prm["sig_form"] = v
		var sc := await _score(races, Mode.ACTUAL_GRID, BACKTEST_SIMS, prm)
		out["table"].append({"sig_form": v, "brier": sc["brier"], "ll": sc["ll"]})
		if sc["brier"] < best:
			best = sc["brier"]
			best_val = v
	params["sig_form"] = best_val
	save_settings()
	out["best"] = best_val
	return out


# ---------- Settings ----------

func reset_params() -> void:
	params = DEFAULTS.duplicate()
	save_settings()


func save_settings() -> void:
	var f := FileAccess.open(SETTINGS_PATH, FileAccess.WRITE)
	f.store_string(JSON.stringify({"params": params, "tuning": TUNING}))
	f.close()


func _load_settings() -> void:
	if not FileAccess.file_exists(SETTINGS_PATH):
		return
	var data = JSON.parse_string(FileAccess.get_file_as_string(SETTINGS_PATH))
	if data is Dictionary and data.get("params") is Dictionary:
		for k in DEFAULTS:
			if data["params"].has(k):
				params[k] = float(data["params"][k])
		# settings saved before a retune: the retuned values replace them once
		if int(data.get("tuning", 0)) < TUNING:
			for k in RETUNED:
				params[k] = DEFAULTS[k]
			save_settings()


# ---------- Forecast record ----------
# Saved forecasts (Predict screen, "Save for the record") are scored against the first race of
# their class imported after they were made, so the league can see how good the forecasts are.
var FORECAST_DIR: String:
	get: return AppPaths.file("forecasts")
const MATCH_DAYS := 14   # a forecast is matched to a race of its class within this many days


# Saves one class's forecast. made_at: unix time (0 = now). Returns the file path.
func save_forecast(res: Dictionary, cls: String, series: String, mode: int, made_at := 0) -> String:
	DirAccess.make_dir_recursive_absolute(FORECAST_DIR)
	var t := made_at if made_at > 0 else int(Time.get_unix_time_from_system())
	var rows := []
	for r in res["rows"]:
		rows.append({"name": r["name"], "win": r["win"], "podium": r["podium"], "top10": r["top10"],
			"exp_pos": r["exp_pos"], "pole": r.get("pole", 0.0), "exp_grid": r.get("exp_grid", 0.0),
			"grid": r.get("grid", 0), "win_rain": r.get("win_rain", -1.0), "win_dry": r.get("win_dry", -1.0),
			"pod_rain": r.get("pod_rain", -1.0), "pod_dry": r.get("pod_dry", -1.0),
			"pos_rain": r.get("pos_rain", -1.0), "pos_dry": r.get("pos_dry", -1.0),
			"rain_sure": r.get("rain_sure", [])})
	var data := {"made_at": t, "class": cls, "series": series, "mode": mode, "dnf": res.get("dnf", {}),
		"weather": res.get("weather", "dry"), "rain": res.get("rain", 0.0),
		"course": str(res.get("track", {}).get("course", "")), "rows": rows}
	var path := "%s/%d_%s.json" % [FORECAST_DIR, t, cls.validate_filename()]
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		return ""
	f.store_string(JSON.stringify(data))
	f.close()
	return path


# Saved forecasts still waiting for their race (no result imported yet, made within MATCH_DAYS)
# for the same class, series, track and kind (after quali / before quali / race only) as a new one:
# the ones a new save for the same race replaces. course "" matches any track.
func pending_forecasts(cls: String, series: String, course: String, mode: int) -> Array:
	var now := int(Time.get_unix_time_from_system())
	return list_forecasts().filter(func(fc):
		return str(fc["class"]) == cls and str(fc.get("series", "")) == series and int(fc.get("mode", 0)) == mode \
			and (course == "" or str(fc.get("course", "")) in ["", course]) \
			and int(fc["made_at"]) > now - MATCH_DAYS * 86400 and forecast_result(fc).is_empty())


func delete_forecast(fc: Dictionary) -> void:
	DirAccess.remove_absolute("%s/%s" % [FORECAST_DIR, str(fc["file"])])


func list_forecasts() -> Array:
	var out := []
	if not DirAccess.dir_exists_absolute(FORECAST_DIR):
		return out
	for fn in DirAccess.get_files_at(FORECAST_DIR):
		if not fn.ends_with(".json"):
			continue
		var d = JSON.parse_string(FileAccess.get_file_as_string("%s/%s" % [FORECAST_DIR, fn]))
		if d is Dictionary and d.has("rows"):
			d["file"] = fn
			out.append(d)
	out.sort_custom(func(a, b): return int(a["made_at"]) < int(b["made_at"]))
	return out


# The result a forecast is judged on: {"event", "course", "time", "pos": {driver: class place}},
# or {} if that race has not been imported yet.
func forecast_result(fc: Dictionary) -> Dictionary:
	var made := int(fc["made_at"])
	var best := {}
	for h in Elo.history:
		var t := int(h.get("time", -1))
		if t < made or t > made + MATCH_DAYS * 86400:
			continue
		if fc.get("series", "") != "" and Elo.series_code(str(h["file"])) not in ["", str(fc["series"])]:
			continue
		var pos := {}
		for c in h["changes"]:
			if c["sess"] == "race" and c["cls"] == fc["class"]:
				pos[Elo.resolve(str(c["driver"]))] = int(c["pos"])
		if pos.is_empty():
			continue
		if best.is_empty() or t < int(best["time"]):
			best = {"event": h["file"], "course": h.get("course", ""), "time": t, "pos": pos}
	return best


# How a forecast did: {"winner", "winner_chance", "winner_rank", "fav", "fav_won", "podium_hits",
# "pos_error", "brier", "drivers"}, or {} if its race is not in yet.
func score_forecast(fc: Dictionary) -> Dictionary:
	var res := forecast_result(fc)
	if res.is_empty():
		return {}
	var pos: Dictionary = res["pos"]
	var rows: Array = fc["rows"].filter(func(r): return pos.has(Elo.resolve(str(r["name"]))))
	if rows.is_empty():
		return {}
	# the forecast's own order (expected finish) and the actual order, among drivers in both
	rows.sort_custom(func(a, b): return float(a["exp_pos"]) < float(b["exp_pos"]))
	var actual := rows.duplicate()
	actual.sort_custom(func(a, b): return pos[Elo.resolve(str(a["name"]))] < pos[Elo.resolve(str(b["name"]))])
	var winner: Dictionary = actual[0]
	var winner_rank := rows.find(winner) + 1
	var hits := 0
	for i in mini(3, rows.size()):
		if actual.slice(0, 3).has(rows[i]):
			hits += 1
	var err := 0.0
	var brier := 0.0
	for i in actual.size():
		var r: Dictionary = actual[i]
		err += absf(float(r["exp_pos"]) - float(i + 1))
		brier += pow(float(r["podium"]) - (1.0 if i < 3 else 0.0), 2.0)
	return {"event": res["event"], "course": res["course"], "winner": winner["name"],
		"winner_chance": float(winner["win"]), "winner_rank": winner_rank,
		"fav": rows[0]["name"], "fav_won": rows[0] == winner, "podium_hits": hits,
		"pos_error": err / actual.size(), "brier": brier / actual.size(), "drivers": actual.size()}
