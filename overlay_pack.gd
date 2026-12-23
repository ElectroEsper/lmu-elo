class_name OverlayPack
extends RefCounted
## Publishes the stream overlays (custom graphics marked "Stream overlay") as a folder for OBS:
## Documents/Grid Ledger/Overlays with overlay.html, control.html (overlay_pages.gd), data.js and a
## see-through picture per overlay. Works from the disk of the streaming PC, or uploaded as it is to
## any web host. data.js also holds each championship's drivers, so the control page can fill
## in its live cards (rivalry, standings, "if it ends like this"...) without coming back here.
## Only what is already public in the league goes in: names, results, points, ratings, ranks.
## Penalties, licence points and notes stay out.


static func overlays() -> Array:
	return CustomGraphic.all().filter(func(g): return g.get("overlay") is Dictionary and bool(g["overlay"].get("publish", true)))


# view: the Graphics screen, which draws the pictures. Returns {"count", "dir", "error"}.
static func publish(view: GraphicsView, shell: Node = null) -> Dictionary:
	var dir := AppPaths.overlays()
	DirAccess.make_dir_recursive_absolute(dir.path_join("img"))
	var list := overlays()
	var out := []
	var keep := {}
	for i in list.size():
		var g: Dictionary = list[i]
		if shell != null:
			shell.progress(i, list.size(), "Publishing overlay %d of %d: %s" % [i + 1, list.size(), g.get("name", "")])
		var img: Image = await view.render_overlay(g)
		var file := "%s.png" % str(g["id"]).validate_filename()
		if img == null or img.save_png(dir.path_join("img").path_join(file)) != OK:
			return {"count": 0, "dir": dir, "error": "Could not write %s in %s." % [file, dir]}
		keep[file] = true
		out.append({"id": str(g["id"]), "name": str(g.get("name", "")), "file": "img/" + file, "place": str(g["overlay"].get("place", "")), "side": side(str(g["overlay"].get("place", "")))})
	for f in DirAccess.get_files_at(dir.path_join("img")):   # overlays taken out since
		if f.ends_with(".png") and not keep.has(f):
			DirAccess.remove_absolute(dir.path_join("img").path_join(f))
	var data := {"stamp": int(Time.get_unix_time_from_system()), "published": Time.get_datetime_string_from_system(false, true).left(16),
		"name": str(LeagueSettings.get_value("brand_name")), "colors": colors(), "overlays": out, "champs": championships(), "relay": OverlayRelay.public_part()}
	# "<" is written as an escape, so nothing in a name can end the script it sits in
	var js := "window.GL = %s;\n" % JSON.stringify(data).replace("<", "\\u003c")
	for x in [["data.js", js], ["overlay.html", OverlayPages.overlay()], ["control.html", OverlayPages.control()]]:
		if AppPaths.write_text(dir.path_join(x[0]), x[1]) != OK:
			return {"count": 0, "dir": dir, "error": "Could not write %s in %s." % [x[0], dir]}
	return {"count": out.size(), "dir": dir, "error": ""}


# Which edge an overlay slides in from.
static func side(place: String) -> String:
	var p: Array = GraphicCard.PLACES.get(place, ["", 1, 2])
	return "left" if p[1] == 0 else ("right" if p[1] == 2 else ("top" if p[2] == 0 else "bottom"))


static func colors() -> Dictionary:
	var hex := func(k: String) -> String: return "#" + Color.from_string(str(LeagueSettings.get_value(k)), Color.from_string(str(LeagueSettings.DEFAULTS[k]), Color.WHITE)).to_html(false)
	var accent: String = hex.call("brand_accent")
	return {"accent": accent, "bg": hex.call("brand_background"), "panel": hex.call("brand_panel"), "head": "#" + Color(hex.call("brand_heading")).lightened(0.15).to_html(false),
		"text": hex.call("brand_text"), "muted": hex.call("brand_muted"), "ink": "#111111" if Color(accent).get_luminance() > 0.5 else "#ffffff"}


# Every championship of the latest season with results: its drivers in order, their places per round.
static func championships() -> Array:
	var season := ""
	for s in Elo.seasons():
		if not Reports.season_points(str(s)).is_empty():
			season = str(s)
	var champs: Dictionary = Reports.season_points(season) if season != "" else {}
	var keys := champs.keys()
	keys.sort()
	var out := []
	for key in keys:
		var ch: Dictionary = champs[key]
		var cls := str(ch["cls"])
		var evs := []
		for h in Elo.history:
			if Elo.season_of(h) == season and Elo.series_of(h) == str(ch["series"]) and (h["changes"] as Array).any(func(c): return c["sess"] == "race" and str(c["cls"]) == cls):
				evs.append(h)
		var places := {"race": {}, "quali": {}}   # session -> driver -> a place per round
		for i in evs.size():
			for sess in ["race", "quali"]:
				var ev: Dictionary = evs[i] if sess == "race" else RaceGraphics.quali_of(evs[i])
				for c in ev.get("changes", []):
					if c["sess"] == sess and str(c["cls"]) == cls:
						if not places[sess].has(c["driver"]):
							var row := []
							row.resize(evs.size())
							row.fill(0)
							places[sess][c["driver"]] = row
						places[sess][c["driver"]][i] = int(c["pos"])
		var none := []
		none.resize(evs.size())
		none.fill(0)
		var drivers := []
		var names := RaceGraphics.standing_names(season, key)
		for i in names.size():
			var e: Dictionary = ch["drivers"][names[i]]
			var rk := Ranks.of(names[i], cls)
			# the id comes from the name shown, so it stays the same person when the order changes
			drivers.append({"id": Elo.pretty(names[i]).sha256_text().left(10), "name": Elo.pretty(names[i]), "place": i + 1, "points": int(e["points"]), "wins": int(e["wins"]), "pod": int(e["pod"]), "poles": int(e["poles"]),
				"rating": RaceGraphics.rating_of(names[i], cls, "race"), "rank": str(rk["name"]) if int(rk["tier"]) >= 0 else "",
				"races": places["race"].get(names[i], none), "quali": places["quali"].get(names[i], none), "pts": (e["by_round"] as Array).map(func(r): return int(r["pts"]))})
		# what "if it ends like this" needs: points per place, dropped rounds, countback
		var rs: Dictionary = ch["rules"]
		var table := range(1, 61).map(func(p): return LeagueRules.finish_points(rs, cls, p))
		var factor := {}
		for r in range(1, evs.size() + 2):
			if LeagueRules.round_factor(rs, r) != 1.0:
				factor[str(r)] = LeagueRules.round_factor(rs, r)
		var extra: bool = (rs["bonus"] as Dictionary).values().any(func(v): return int(v) != 0) or not (rs["quali_points"] as Array).is_empty()
		out.append({"table": table, "factor": factor, "extra": extra, "drop": maxi(int(rs["drop_rounds"]), 0), "drop_after": maxi(int(rs["drop_after"]), 0), "tie": rs["tie"], "total": int(rs["rounds"]), "key": key, "label": LeagueSettings.label(key), "season": season, "rounds": evs.map(func(h): return SeasonStory.short(str(h.get("course", "")))), "drivers": drivers})
	return out
