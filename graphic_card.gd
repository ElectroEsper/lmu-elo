class_name GraphicCard
extends Control
## One broadcast / social-media image, built at its exact pixel size (rendered by graphics_view.gd
## in a SubViewport and saved as PNG). Kinds: "forecast", "standings", "ranks", "driver", "track",
## "story", "cars"...
## set_spec() takes everything the image shows, already gathered:
##   {"kind", "size": Vector2i, "title", "subtitle", "brand": {"name", "accent": Color, "logo": Texture2D|null},
##    "background": Texture2D|null (a race photo, shown under a purple tint), "tint": 0..1,
##    ...kind data (see the _build_* functions)}
## Layout scales with the width (1080 = 1x) and adapts to portrait (post, story) or landscape (stream).

# The images' colours: Settings > Look > Graphics (brand_background ...); defaults are the league's
# near-black purple, like the league site. Set from spec["brand"] in set_spec().
var BG := Color("120d1d")
var PANEL := Color("221a36")
var PANEL_2 := Color("2e2547")   # a raised panel: the panel colour a little lighter
var TEXT := Color("f4f2f8")
var MUTED := Color("a39bbd")
var HEAD := Color("8c60dc")   # section headings
const RAIN_BLUE := Color("5aa9e6")
const RAIN_MIN_SWING := 0.02   # win-chance swing (dry runs vs rain runs) worth showing
const PODIUM := [Color("eac45a"), Color("c3cad4"), Color("c98a5a")]
const FONT_NAMES := ["Segoe UI", "Inter", "Roboto", "Noto Sans", "DejaVu Sans", "sans-serif"]
const TITLE_FONTS := ["Bahnschrift", "Segoe UI", "Inter", "Roboto", "DejaVu Sans", "sans-serif"]

var spec := {}
var s := 1.0          # scale: image width / 1080 (portrait) or height / 1080 (landscape)
var landscape := false
var overlay := {}     # a stream overlay: {"place", "width", "text" (%), "solid" (%), "title"}; {} = an ordinary image
var accent := Color("cdfe02")
var primary := Color("512f89")
var secondary := Color.WHITE
var third := Color("5aa9e6")   # the third class on split track grades
var photo := false    # a background photo is shown: panels become see-through
var _fonts := {}


func set_spec(new_spec: Dictionary) -> void:
	spec = new_spec
	_fonts.clear()   # the title font can change between images (Settings > Graphics)
	for c in get_children():
		remove_child(c)
		c.queue_free()
	var size_px: Vector2i = spec["size"]
	custom_minimum_size = Vector2(size_px)
	size = Vector2(size_px)
	landscape = size_px.x > size_px.y
	s = (size_px.y if landscape else size_px.x) / 1080.0
	overlay = spec.get("overlay", {})
	if not overlay.is_empty() and str(overlay.get("place", "full")) != "full":
		s *= clampf(float(overlay.get("text", 100)) / 100.0, 0.5, 1.6)
	accent = spec.get("accent", spec.get("brand", {}).get("accent", accent))
	primary = spec.get("brand", {}).get("primary", primary)
	secondary = spec.get("brand", {}).get("secondary", secondary)
	third = spec.get("brand", {}).get("third", third)
	var b: Dictionary = spec.get("brand", {})
	BG = b.get("background", Color("120d1d"))
	PANEL = b.get("panel", Color("221a36"))
	PANEL_2 = Color("2e2547") if PANEL == Color("221a36") else PANEL.lerp(Color.WHITE, 0.05)
	TEXT = b.get("text", Color("f4f2f8"))
	MUTED = b.get("muted", Color("a39bbd"))
	HEAD = b.get("heading", Color("8c60dc"))
	photo = spec.get("background", null) is Texture2D
	_build()


# ---------- frame ----------
func _build() -> void:
	# league purple fading into the dark background (as on the site), a faint accent glow, and
	# an accent stripe on the left
	if not overlay.is_empty() and str(overlay.get("place", "full")) != "full":
		_build_overlay()
		return
	if not overlay.is_empty():   # the whole frame, see-through round the edges
		var pane := Panel.new()
		pane.add_theme_stylebox_override("panel", _overlay_box())
		pane.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT, Control.PRESET_MODE_MINSIZE, int(26 * s))
		add_child(pane)
	elif photo:
		# a race photo filling the image (cropped, never stretched), under the league purple like
		# the broadcast graphics, darker towards the bottom where the tables are
		var pic := TextureRect.new()
		pic.texture = spec["background"]
		pic.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		pic.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
		pic.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		add_child(pic)
		var tint := ColorRect.new()
		tint.color = Color(primary.darkened(0.2), clampf(float(spec.get("tint", 0.7)), 0.0, 1.0))
		tint.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		add_child(tint)
		var shade := TextureRect.new()
		shade.texture = _vertical_gradient(Color(BG, 0.0), Color(BG, 0.55))
		shade.stretch_mode = TextureRect.STRETCH_SCALE
		shade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		add_child(shade)
	else:
		var bg := TextureRect.new()
		bg.texture = _vertical_gradient(primary.darkened(0.25), BG)
		bg.stretch_mode = TextureRect.STRETCH_SCALE
		bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		add_child(bg)
	var glow := TextureRect.new()
	glow.texture = _glow_texture()
	glow.stretch_mode = TextureRect.STRETCH_SCALE
	glow.size = Vector2(size.x * 0.9, size.y * 0.5)
	glow.position = Vector2(size.x * 0.35, -size.y * 0.15)
	glow.modulate = Color(accent, 0.10)
	if overlay.is_empty():
		add_child(glow)
	var stripe := ColorRect.new()
	stripe.color = accent
	stripe.size = Vector2(14 * s, size.y)
	if overlay.is_empty():
		add_child(stripe)

	var margin := MarginContainer.new()
	margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	for side in ["left", "right"]:
		margin.add_theme_constant_override("margin_" + side, int(70 * s))
	margin.add_theme_constant_override("margin_top", int(60 * s))
	margin.add_theme_constant_override("margin_bottom", int(44 * s))
	add_child(margin)
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", int(22 * s))
	margin.add_child(col)
	col.add_child(_header())
	var body := VBoxContainer.new()
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.add_theme_constant_override("separation", int(18 * s))
	col.add_child(body)
	if str(spec.get("footer", "")) != "":   # Graphics > Customise: a line at the bottom
		col.add_child(_wrap(_label(str(spec["footer"]), 22, MUTED, "regular")))
	match str(spec["kind"]):
		"forecast":
			_build_forecast(body)
		"standings":
			_build_standings(body)
		"season":
			if int(spec.get("page", 0)) == 1:
				_build_season_needs(body)
			else:
				_build_season(body)
		"recap":
			_build_recap(body)
		"ranks":
			_build_ranks(body)
		"driver":
			_build_driver(body)
		"track":
			_build_track(body)
		"season_recap":
			_build_season_recap(body)
		"story":
			_build_story(body)
		"cars":
			_build_cars(body)
		"custom":
			_build_custom(body)
		"result", "grid", "h2h", "rounds":
			_build_race_kind(body)
	content = margin


# ---------- stream overlays ----------
# Where an overlay can sit: id -> [name, across (0 left, 1 middle, 2 right), down (0 top, 1 middle, 2 bottom)].
const PLACES := {"top_left": ["Top left", 0, 0], "top": ["Top, middle", 1, 0], "top_right": ["Top right", 2, 0], "left": ["Left", 0, 1],
	"center": ["Middle", 1, 1], "right": ["Right", 2, 1], "bottom_left": ["Bottom left", 0, 2], "bottom": ["Bottom, middle", 1, 2],
	"bottom_right": ["Bottom right", 2, 2], "battle": ["Above the battle box", 1, 2], "full": ["Whole screen", 1, 1]}
const EDGE := 40            # kept free at the screen's edge, in pixels
# Broadcast Control's own overlay on a 1920 x 1080 stream, measured on the broadcaster's screenshots.
const TOWER := Rect2(10, 10, 400, 990)
const BATTLE := Rect2(512, 888, 1072, 152)


func _overlay_box() -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(BG, clampf(float(overlay.get("solid", 92)) / 100.0, 0.2, 1.0))
	sb.set_corner_radius_all(int(12 * s))
	sb.border_width_left = int(8 * s)
	sb.border_color = accent
	return sb


# The width blocks have, in pixels at 1x.
func full_width() -> float:
	if not overlay.is_empty() and str(overlay.get("place", "full")) != "full":
		return (float(overlay.get("width", 620)) - 8.0 * s) / s - 48.0
	return size.x / s - 140.0


# A panel as wide as asked and as tall as its blocks, at its place; the rest stays see-through.
func _build_overlay() -> void:
	var place: Array = PLACES.get(str(overlay["place"]), PLACES["top_right"])
	var area := MarginContainer.new()
	area.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	for side in ["left", "right", "top", "bottom"]:
		area.add_theme_constant_override("margin_" + side, EDGE)
	if str(overlay["place"]) == "battle":   # centred on the battle box, just above it
		area.add_theme_constant_override("margin_bottom", int(size.y - BATTLE.position.y) + 14)
		var off := int(BATTLE.get_center().x * 2 - size.x)
		area.add_theme_constant_override("margin_left", maxi(off, 0))
		area.add_theme_constant_override("margin_right", maxi(-off, 0))
	add_child(area)
	var p := PanelContainer.new()
	var sb := _overlay_box()
	sb.content_margin_left = 24 * s + 8 * s
	sb.content_margin_right = 24 * s
	sb.content_margin_top = 16 * s
	sb.content_margin_bottom = 18 * s
	p.add_theme_stylebox_override("panel", sb)
	p.custom_minimum_size = Vector2(float(overlay.get("width", 620)), 0)
	p.size_flags_horizontal = [Control.SIZE_SHRINK_BEGIN, Control.SIZE_SHRINK_CENTER, Control.SIZE_SHRINK_END][place[1]]
	p.size_flags_vertical = [Control.SIZE_SHRINK_BEGIN, Control.SIZE_SHRINK_CENTER, Control.SIZE_SHRINK_END][place[2]]
	area.add_child(p)
	var body := VBoxContainer.new()
	body.add_theme_constant_override("separation", int(12 * s))
	p.add_child(body)
	if bool(overlay.get("title", true)):
		var head := VBoxContainer.new()
		head.add_theme_constant_override("separation", 0)
		head.add_child(_fit(_label(str(spec["title"]).to_upper(), 34, TEXT, "title")))
		if str(spec.get("subtitle", "")) != "":
			head.add_child(_fit(_label(str(spec["subtitle"]), 20, MUTED, "regular")))
		body.add_child(head)
	_build_custom(body)
	content = area


var content: Control        # everything on the image, for its real height
var block_nodes := {}       # custom graphics: block number -> what it was drawn in (clicks in the preview)


# How far the content runs over the bottom, in pixels at 1x (0 = it fits). Known a frame after drawing.
func overflow() -> int:
	return maxi(ceili((content.get_combined_minimum_size().y - size.y) / s), 0) if content != null else 0


# The height left under the titles (and over the footer), in pixels at 1x.
func body_height() -> float:
	var used := 60.0 + 44.0 + 22.0
	var logo = spec.get("brand", {}).get("logo", null)
	var wide: bool = logo is Texture2D and float(logo.get_width()) / maxf(float(logo.get_height()), 1.0) >= 1.6
	var line := func(kind: String, px: float) -> float: return _font(kind).get_height(int(px * s)) / s
	var texts := 0.0
	if str(spec.get("brand", {}).get("name", "")) != "" or wide:
		texts += maxf(line.call("bold", 26), (96.0 if landscape else 84.0) if wide else 0.0) + 4.0
	var title := str(spec["title"]).to_upper()
	var tsize := 72 if landscape else (74 if title.length() <= 26 else (54 if title.length() > 34 else 62))
	var room := size.x - 140 * s - (152 * s if logo is Texture2D and not wide else 0.0)
	var lines := 1 if _font("title").get_string_size(title, HORIZONTAL_ALIGNMENT_LEFT, -1, int(tsize * s)).x <= room else 2
	texts += line.call("title", tsize) * lines
	if str(spec.get("subtitle", "")) != "":
		texts += line.call("regular", 30) + 4.0
	used += maxf(texts, 124.0 if logo is Texture2D and not wide else 0.0)
	if str(spec.get("footer", "")) != "":
		used += line.call("regular", 22) * (str(spec["footer"]).count("\n") + 1) + 22.0
	return size.y / s - used


# ---------- race result, starting grid, head to head, round by round (graphic_parts.gd) ----------
func _build_race_kind(body: VBoxContainer) -> void:
	if bool(spec.get("empty", false)):
		return
	var parts := GraphicParts.new(self)
	var w := size.x / s - 140.0
	var h := body_height() - 6.0
	var cols: Array = spec.get("columns", [])
	match str(spec["kind"]):
		"result":
			var classes: Array = spec["classes"]
			body.add_child(parts.result(classes, cols, w, h, int(spec.get("rows_shown", 0)),
				{"top3": 3, "leader": 1, "none": 0}.get(str(spec.get("highlight", "top3")), 3), classes.size() > 1))
		"grid":
			body.add_child(parts.grid(spec["classes"], cols, w, h, (spec["classes"] as Array).size() > 1))
		"h2h":
			body.add_child(parts.duel(spec["duel"], cols, w, h, not bool(spec.get("no_rounds", false))))
		"rounds":
			body.add_child(parts.rounds(spec, cols, w, h, not bool(spec.get("no_tiles", false))))


func _header() -> Control:
	var logo = spec.get("brand", {}).get("logo", null)
	var aspect := 1.0
	if logo is Texture2D:
		aspect = float(logo.get_width()) / maxf(float(logo.get_height()), 1.0)
	var wide: bool = logo is Texture2D and aspect >= 1.6
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", int(28 * s))
	if logo is Texture2D and not wide:   # a square badge sits left of the titles
		var tr := _logo_rect(logo, Vector2(124, 124))
		row.add_child(tr)
	var texts := VBoxContainer.new()
	texts.add_theme_constant_override("separation", int(4 * s))
	texts.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	texts.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_child(texts)
	# header texts never widen the image: long titles wrap, the rest ends in "..."
	var league := str(spec.get("brand", {}).get("name", ""))
	var top := HBoxContainer.new()   # league name, and a wide wordmark on the right
	top.add_child(_fit(_label(league.to_upper(), 26, accent, "bold", 4)))
	if wide:
		var h := 84.0 if not landscape else 96.0
		top.add_child(_logo_rect(logo, Vector2(minf(h * aspect, 420.0), h)))
	if league != "" or wide:
		texts.add_child(top)
	var tsize := 74 if not landscape else 72
	var tlen := str(spec["title"]).length()
	if tlen > 26 and not landscape:   # long names (tracks) get smaller type, not a cut-off line
		tsize = 54 if tlen > 34 else 62
	var title := _label(str(spec["title"]).to_upper(), tsize, TEXT, "title")
	title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	title.custom_minimum_size = Vector2(1, 0)
	title.max_lines_visible = 2
	texts.add_child(title)
	if str(spec.get("subtitle", "")) != "":
		texts.add_child(_fit(_label(str(spec["subtitle"]), 30, MUTED, "regular")))
	return row


func _logo_rect(logo: Texture2D, box: Vector2) -> TextureRect:
	var tr := TextureRect.new()
	tr.texture = logo
	tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	tr.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	tr.custom_minimum_size = box * s
	tr.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	return tr


func _fit(l: Label) -> Label:
	l.clip_text = true
	l.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	return l


# ---------- forecast ----------
# spec["classes"] = [{"cls", "rows": [{"name", "win", "podium", "exp_pos", "grid"?}]}], expected finishing order
func _build_forecast(body: VBoxContainer) -> void:
	var classes: Array = spec.get("classes", [])
	var n_cls := maxi(classes.size(), 1)
	var per := 10 if n_cls == 1 else (5 if not landscape else 6)
	if str(spec["size"]) == str(Vector2i(1080, 1920)):
		per = 16 if n_cls == 1 else 10
	if landscape and n_cls == 1:
		per = 8
	if n_cls > 1:   # several classes: the top 5 of each, on every size
		per = 5
	if n_cls >= 3 and not landscape and str(spec["size"]) != str(Vector2i(1080, 1920)):
		per = 3   # three classes on a post: no room for 5 each
	# Event predictions: qualifying (predicted pole) on top, then the race
	if _pole_strip(body, classes):
		body.add_child(_label("RACE" + _wx_tag(), 24, MUTED, "bold", 3))
	elif _wx_tag() != "":
		body.add_child(_label("RACE" + _wx_tag(), 24, MUTED, "bold", 3))
	var holder: BoxContainer = HBoxContainer.new() if landscape and n_cls > 1 else VBoxContainer.new()
	holder.add_theme_constant_override("separation", int(30 * s))
	holder.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.add_child(holder)
	for c in classes:
		var block := VBoxContainer.new()
		block.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		block.add_theme_constant_override("separation", int(8 * s))
		holder.add_child(block)
		var h := HBoxContainer.new()
		var cl := _label(LeagueSettings.label(str(c["cls"])).to_upper(), 36, HEAD.lightened(0.15), "title")
		cl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		h.add_child(cl)
		h.add_theme_constant_override("separation", int(20 * s))   # as _forecast_row
		if not bool(spec.get("no_avg", false)):
			h.add_child(_rain_head(_label("AVG", 24, MUTED, "bold", 2, _fc_w(90), HORIZONTAL_ALIGNMENT_RIGHT)))
		h.add_child(_rain_head(_label("WIN", 24, MUTED, "bold", 2, _fc_w(150))))
		h.add_child(_rain_head(_label("PODIUM", 24, MUTED, "bold", 2, _fc_w(130), HORIZONTAL_ALIGNMENT_RIGHT)))
		block.add_child(_head_row(h))
		var rows: Array = c["rows"]
		var top_win := 0.0
		for r in rows:
			top_win = maxf(top_win, float(r["win"]))
		for i in mini(per, rows.size()):
			var r: Dictionary = rows[i]
			block.add_child(_forecast_row(i, r, top_win))


# Top strip: each class's pole. Before quali, the driver most likely on pole and the chance;
# after quali, the driver who took it. Race-only forecasts have no quali, so no strip.
func _pole_strip(body: VBoxContainer, classes: Array) -> bool:
	if bool(spec.get("no_pole", false)):   # hidden in Graphics > Customise
		return false
	var mode := int(spec.get("mode", -1))
	var entries := []   # [class, driver, text under it]
	for c in classes:
		if mode == Predict.Mode.RACE_ONLY:
			break   # no quali: no pole
		var best := {}
		for r in c["rows"]:
			if int(r.get("grid", 0)) == 1:
				best = {"name": r["name"], "note": "on pole"}
				break
			if mode != Predict.Mode.ACTUAL_GRID and float(r.get("pole", 0.0)) > float(best.get("p", 0.0)):
				best = {"name": r["name"], "p": float(r["pole"]), "note": "%d%% chance" % roundi(100.0 * float(r["pole"]))}
		if not best.is_empty():
			entries.append([c["cls"], best["name"], best["note"]])
	if entries.is_empty():
		return false
	body.add_child(_label("QUALIFYING" + _wx_tag(), 24, MUTED, "bold", 3))
	var bottom := HBoxContainer.new()
	bottom.add_theme_constant_override("separation", int(16 * s))
	body.add_child(bottom)
	var known := mode == Predict.Mode.ACTUAL_GRID
	if not entries.is_empty():
		var panel := _panel(Color(accent, 0.14), accent)
		panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var box := VBoxContainer.new()
		box.add_theme_constant_override("separation", int(6 * s))
		panel.add_child(box)
		box.add_child(_label("POLE POSITION" if known else "PREDICTED POLE", 24, accent, "bold", 2))
		var row: Container = HBoxContainer.new() if landscape else VBoxContainer.new()   # portrait: one class per line
		row.add_theme_constant_override("separation", int((36 if landscape else 4) * s))
		box.add_child(row)
		for e in entries:
			var item := HBoxContainer.new()
			item.add_theme_constant_override("separation", int(14 * s))
			item.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			item.add_child(_label(LeagueSettings.label(str(e[0])).to_upper(), 28, HEAD.lightened(0.25), "title", 0, 0.0 if landscape else 110))
			item.add_child(_fit(_label(str(e[1]), 32, TEXT, "bold")))
			item.add_child(_label(str(e[2]), 24, MUTED, "regular"))
			row.add_child(item)
		bottom.add_child(panel)
	return true


# Weather after a section label: "  ·  MIXED WEATHER" (nothing when dry).
func _wx_tag() -> String:
	match str(spec.get("weather", "dry")):
		"mixed":
			return "  ·  MIXED WEATHER"
		"wet":
			return "  ·  WET"
	return ""


# Width of a forecast column (90 AVG, 150 WIN, 130 PODIUM): narrower beside the (±n) slots, more so
# with two classes side by side, so the names keep their room.
func _fc_w(full: int) -> float:
	if not _delta_style():
		return full
	if landscape and (spec.get("classes", []) as Array).size() > 1:
		return {90: 62, 150: 96, 130: 112}[full]
	return 120 if full == 150 else full


func _forecast_row(i: int, r: Dictionary, top_win: float) -> Control:
	var tint: Color = PODIUM[i] if i < 3 else PANEL
	var panel := _panel(Color(tint, 0.18) if i < 3 else PANEL, tint if i < 3 else Color(0, 0, 0, 0))
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", int(20 * s))
	panel.add_child(row)
	row.add_child(_label("P%d" % (i + 1), 34, tint if i < 3 else MUTED, "title", 0, 76))
	var nm := str(r["name"])
	if _delta_style():   # the (±n) slots take room: "Dakota Botello" -> "D. Botello"
		var parts := nm.split(" ", false)
		if parts.size() > 1 and parts[0].length() > 1:   # ("P Thomas" is short already)
			nm = parts[0].left(1) + ". " + " ".join(parts.slice(1))
	var who := _label(nm, 34, TEXT, "bold")
	who.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	who.clip_text = true
	who.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	row.add_child(who)
	# average finish over every simulated race: the order is by it, so a driver with a high win
	# chance but more bad days (retirements, traffic) can sit below one who finishes well every time
	if not bool(spec.get("no_avg", false)):
		var ep := float(r.get("exp_pos", 0.0))
		var avg_cell := _label(("%.1f" % ep) if ep > 0.0 else "-", 30, TEXT, "bold", 0, _fc_w(90), HORIZONTAL_ALIGNMENT_RIGHT)
		row.add_child(_with_rain(avg_cell, r, "pos"))
	# win chance: a bar scaled to the favourite, with the number on it
	var bar_box := Control.new()
	var bw := _fc_w(150)
	var bh := 40.0
	bar_box.custom_minimum_size = Vector2(bw, bh) * s
	var bar := ColorRect.new()
	bar.color = Color(accent, 0.85)
	bar.size = Vector2(bw * s * clampf(float(r["win"]) / maxf(top_win, 0.01), 0.04, 1.0), bh * s)
	bar_box.add_child(bar)
	# the number sits on the bar: dark on a light accent (lime), light on a dark one
	var on_bar := BG if accent.get_luminance() > 0.55 and float(r["win"]) / maxf(top_win, 0.01) > 0.35 else TEXT
	var pct := _label("%d%%" % roundi(100.0 * float(r["win"])), 28, on_bar, "bold")
	var wway := _rain_way(r, "win") if str(spec.get("rain_style", "colour")) != "delta" else 0
	if wway != 0:   # rain: the number itself, with a small arrow (dark on a light bar, as on_bar)
		pct.text = ("▲ " if wway > 0 else "▼ ") + pct.text
		if on_bar != BG:
			pct.add_theme_color_override("font_color", Color("5cd68a") if wway > 0 else Color("ef6b6b"))
	pct.position = Vector2(10 * s, 0)
	pct.size = Vector2(140 * s, bh * s)
	pct.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	bar_box.add_child(pct)
	row.add_child(_with_rain(bar_box, r, "win") if _delta_style() else bar_box)
	row.add_child(_with_rain(_label("%d%%" % roundi(100.0 * float(r["podium"])), 30, MUTED, "bold", 0, _fc_w(130), HORIZONTAL_ALIGNMENT_RIGHT), r, "pod"))
	return panel


const RAIN_MIN_POS := 0.3   # average-finish swing (places) worth showing

# "(−2)": by how much the number moves if it rains (the rain runs against all of them), small,
# green when that is better for the driver, red when worse.
func _rain_delta(r: Dictionary, what: String, way: int) -> Label:
	var wet := float(r.get(what + "_rain", 0.0))
	var all := float(r.get("exp_pos" if what == "pos" else ("win" if what == "win" else "podium"), 0.0))
	var d := wet - all
	if (absf(d) < 0.05) if what == "pos" else (roundi(100.0 * d) == 0):
		return _label("", 16, MUTED, "bold")   # would read (+0)
	var txt := ("%+.1f" % d) if what == "pos" else ("%+d" % roundi(100.0 * d))
	txt = txt.replace("-", "−")
	var l := _label("(%s)" % txt, 16, Color("5cd68a") if way > 0 else Color("ef6b6b"), "bold")
	l.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	return l


# Headings stay as they are: the rain shows on the numbers themselves (_with_rain).
func _rain_head(l: Control) -> Control:
	if not _delta_style():
		return l
	var box := HBoxContainer.new()   # as _with_rain: the heading, then the (±n) slot
	box.add_theme_constant_override("separation", int(4 * s))
	box.add_child(l)
	box.add_child(_label("", 16, MUTED, "bold", 0, DELTA_W))
	return box


# "If it rains" (Mixed weather): the number itself turns green with a small ▲ when the driver does
# better in the runs that saw rain, red with a ▼ when worse; unchanged when the rain hardly moves
# it. what: "win" / "pod" (chances, higher is better) or "pos" (average finish, lower is better).
func _rain_way(r: Dictionary, what: String) -> int:
	if not bool(spec.get("rain_swing", false)):
		return 0
	var wet := float(r.get(what + "_rain", -1.0))
	var dry := float(r.get(what + "_dry", -1.0))
	if wet < 0.0 or dry < 0.0 or absf(dry - wet) < (RAIN_MIN_POS if what == "pos" else RAIN_MIN_SWING):
		return 0
	if r.has("rain_sure"):   # only swings beyond the simulation's own chance
		if not (r["rain_sure"] as Array).has(what):
			return 0
	elif absf(dry - wet) < 2.0 * RAIN_MIN_SWING:   # forecasts saved before 1.3.5: only the clear ones
		return 0
	var better := (dry - wet) if what == "pos" else (wet - dry)
	return 1 if better > 0.0 else -1


func _delta_style() -> bool:
	return bool(spec.get("rain_swing", false)) and str(spec.get("rain_style", "colour")) == "delta"


const DELTA_W := 52   # the (±n) slot beside a number: always there, so every column lines up


func _with_rain(cell: Control, r: Dictionary, what: String) -> Control:
	var way := _rain_way(r, what)
	if _delta_style():   # a small (±n) in a fixed slot beside the number (empty when rain hardly moves it)
		var box := HBoxContainer.new()
		box.add_theme_constant_override("separation", int(4 * s))
		box.add_child(cell)
		var d: Label = _rain_delta(r, what, way) if way != 0 else _label("", 16, MUTED, "bold")
		d.custom_minimum_size = Vector2(DELTA_W * s, 0)
		d.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
		box.add_child(d)
		return box
	if way == 0:
		return cell
	if not cell is Label:
		return cell
	var l := cell as Label
	l.text = ("▲ " if way > 0 else "▼ ") + l.text
	l.add_theme_color_override("font_color", Color("5cd68a") if way > 0 else Color("ef6b6b"))
	return l


# ---------- race recap ----------
# All classes: one column per class (stream) or stacked (post / story), compact. One class: a big
# podium, the highlights as tiles, and the storylines in an accent panel.
# Highlights a recap can show: id -> [name in the lists, the tags it covers]
const HIGHLIGHTS := {"clean": ["Clean race", ["CLEAN RACE"]], "cleancharge": ["Clean charger", ["CLEAN CHARGER"]], "charge": ["Hard charger", ["HARD CHARGER"]],
	"surprise": ["Biggest surprise", ["BIGGEST SURPRISE"]], "first": ["First win, podium or personal best", ["FIRST WIN", "FIRST PODIUM", "PERSONAL BEST"]],
	"record": ["Lap record", ["LAP RECORD", "RACE LAP RECORD"]], "lead": ["Fight for the lead", ["LEAD BATTLE", "LIGHTS TO FLAG"]],
	"strategy": ["Strategy", ["STRATEGY"]], "fastest": ["Fastest lap", ["FASTEST LAP"]], "mover": ["Rating mover", ["RATING MOVER"]]}


# The highlights picked, in the order picked (null = all, in their usual order).
static func pick_highlights(list: Array, ids: Variant) -> Array:
	if ids == null:
		return list
	var out := []
	for id in ids:
		for h in list:
			if (HIGHLIGHTS.get(id, ["", []])[1] as Array).has(str(h["tag"])):
				out.append(h)
	return out


func _build_recap(body: VBoxContainer) -> void:
	var blocks: Array = spec.get("blocks", [])
	var one := bool(spec.get("per_class", false))
	var holder: BoxContainer = HBoxContainer.new() if landscape and blocks.size() > 1 else VBoxContainer.new()
	holder.add_theme_constant_override("separation", int((36 if landscape else 22) * s))
	holder.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.add_child(holder)
	for b in blocks:
		var col := VBoxContainer.new()
		col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		col.add_theme_constant_override("separation", int((12 if one else 8) * s))
		holder.add_child(col)
		if not one:
			col.add_child(_label(str(b["cls"]).to_upper(), 36, HEAD.lightened(0.15), "title"))
		# podium
		for p in b["podium"]:
			var i: int = int(p["pos"]) - 1
			var tint: Color = PODIUM[i]
			var panel := _panel(Color(tint, 0.18), tint)
			var row := HBoxContainer.new()
			row.add_theme_constant_override("separation", int(14 * s))
			panel.add_child(row)
			row.add_child(_label("P%d" % int(p["pos"]), 40 if one else 32, tint, "title", 0, 70 if one else 56))
			row.add_child(_fit(_label(str(p["name"]), 40 if one else 32, TEXT, "bold")))
			if str(p["note"]) != "":
				row.add_child(_label(str(p["note"]), 24 if one else 22, MUTED, "regular", 0, 0.0, HORIZONTAL_ALIGNMENT_RIGHT))
			col.add_child(panel)
		# highlights: tiles for one class, short lines for all classes
		var hl: Array = pick_highlights(b["highlights"], spec.get("columns", null))
		if one and not hl.is_empty():
			col.add_child(_label("HIGHLIGHTS", 24, MUTED, "bold", 3))
			var grid := GridContainer.new()
			grid.columns = 2 if not landscape else mini(hl.size(), 4)
			grid.add_theme_constant_override("h_separation", int(14 * s))
			grid.add_theme_constant_override("v_separation", int(14 * s))
			col.add_child(grid)
			for h in hl:
				var tp := _panel(PANEL, Color(0, 0, 0, 0))
				tp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
				var tb := VBoxContainer.new()
				tb.add_theme_constant_override("separation", int(2 * s))
				tp.add_child(tb)
				tb.add_child(_label(str(h["tag"]), 20, accent, "bold", 2))
				tb.add_child(_fit(_label(str(h["name"]), 30, TEXT, "bold")))
				tb.add_child(_label(str(h["text"]), 24, MUTED, "regular"))
				grid.add_child(tp)
		else:
			# in order of priority: clean racing first; three classes on a portrait image: room for 2
			var n_hl := 6 if landscape else (2 if blocks.size() >= 3 and str(spec["size"]) != str(Vector2i(1080, 1920)) else 4)
			if spec.has("columns"):   # picked by hand: all of them
				n_hl = hl.size()
			for h in hl.slice(0, n_hl):
				var hr := HBoxContainer.new()
				hr.add_theme_constant_override("separation", int(12 * s))
				hr.add_child(_label(str(h["tag"]), 20, accent, "bold", 2, 214))
				hr.add_child(_fit(_label("%s  ·  %s" % [h["name"], h["text"]], 24, TEXT, "regular")))
				col.add_child(hr)
		# storylines: pole, championship, forecast
		var lines: Array = (b["lines"] as Array).filter(func(ln):
			var what := "pole" if str(ln).begins_with("Pole:") else ("forecast" if str(ln).begins_with("Forecast") else "champ")
			return not bool(spec.get("no_line_" + what, false)))
		if not lines.is_empty():
			if one:
				var lp := _panel(Color(accent, 0.12), accent)
				var lb := VBoxContainer.new()
				lb.add_theme_constant_override("separation", int(6 * s))
				lp.add_child(lb)
				for ln in lines:
					lb.add_child(_wrap(_label(str(ln), 28, TEXT, "regular")))
				col.add_child(lp)
			else:
				for ln in lines.slice(0, 1 if blocks.size() >= 3 and not landscape else lines.size()):
					col.add_child(_wrap(_label(str(ln), 22, MUTED, "regular")))


# ---------- season scenarios, page 2: what each of the top 3 needs ----------
func _build_season_needs(body: VBoxContainer) -> void:
	var rl: Array = spec.get("rounds_left", [])
	if not rl.is_empty():
		var parts := PackedStringArray(rl.map(func(r): return "%s %s" % [r["round"], r["course"]]))
		body.add_child(_wrap(_label("Still to race: " + "  ·  ".join(parts), 24, MUTED, "regular")))
	var holder: BoxContainer = HBoxContainer.new() if landscape else VBoxContainer.new()
	holder.add_theme_constant_override("separation", int((24 if landscape else 16) * s))
	holder.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.add_child(holder)
	for n in spec.get("needs", []):
		var i: int = int(n["place"]) - 1
		var tint: Color = PODIUM[clampi(i, 0, 2)]
		var panel := _panel(Color(tint, 0.12), tint)
		panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		if landscape:   # three equal columns: nothing in them may ask for more than a third
			panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
			panel.custom_minimum_size = Vector2(0, 0)
			panel.size_flags_stretch_ratio = 1.0
			panel.clip_contents = true
		var col := VBoxContainer.new()
		col.add_theme_constant_override("separation", int(8 * s))
		panel.add_child(col)
		var head := HBoxContainer.new()
		head.add_theme_constant_override("separation", int(12 * s))
		head.add_child(_label("P%d" % (i + 1), 36, tint, "title", 0, 64))
		head.add_child(_fit(_label(str(n["name"]), 36, TEXT, "bold")))
		col.add_child(head)
		col.add_child(_wrap(_label("%d points  ·  %s  ·  can reach %d" % [n["points"], n.get("status", ""), n["max"]], 22, MUTED, "regular")))
		for ln in n["lines"]:
			var row := HBoxContainer.new()
			row.add_theme_constant_override("separation", int(10 * s))
			var dot := _label("•", 26, accent if bool(n["alive"]) else MUTED, "bold", 0, 18)
			dot.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
			row.add_child(dot)
			var t := _wrap(_label(str(ln), 26 if landscape else 25, TEXT if bool(n["alive"]) else MUTED, "regular"))
			t.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			row.add_child(t)
			col.add_child(row)
		holder.add_child(panel)


# ---------- season recap ----------
# One championship's season over four pages: 0 champion (and the top 10), 1 the championship
# timeline, 2 the season in numbers, 3 the awards.
func _build_season_recap(body: VBoxContainer) -> void:
	match int(spec.get("page", 0)):
		0:
			_recap_champion(body)
		1:
			_recap_timeline(body)
		2:
			_recap_tiles(body, "THE SEASON IN NUMBERS", (spec.get("numbers", []) as Array).map(func(n): return [n["label"], n["value"], n["who"]]), 4 if landscape else 2, 56)
		3:
			var aw: Array = spec.get("awards", [])
			_recap_tiles(body, "AWARDS", aw.map(func(a): return [a["tag"], a["name"], a["text"]]),
				(4 if aw.size() > 6 else 3) if landscape else (2 if aw.size() > 5 else 1), 40 if aw.size() > 5 else 52)


# Points round by round for the top 5, the turning point, who led after each round.
func _recap_timeline(body: VBoxContainer) -> void:
	var tl: Dictionary = spec.get("timeline", {})
	body.add_child(_label("CHAMPIONSHIP TIMELINE", 24, MUTED, "bold", 3))
	var colors := [PODIUM[0], PODIUM[1], PODIUM[2], accent, HEAD.lightened(0.25), Color("5aa9e6"), Color("e0709a"), Color("7fd6a8")]
	var chart := TimelineChart.new()
	chart.size_flags_vertical = Control.SIZE_EXPAND_FILL
	chart.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	chart.custom_minimum_size = Vector2(0, (520 if landscape else 600) * s)
	var ls := []
	for i in (tl.get("lines", []) as Array).size():
		var l: Dictionary = tl["lines"][i]
		ls.append({"name": str(l["name"]), "points": l["points"], "color": colors[i % colors.size()]})
	chart.lines = ls
	chart.rounds = tl.get("rounds", [])
	chart.mark = int(spec.get("turning", {}).get("round", 0)) - 1
	chart.font = _font("regular")
	chart.bold = _font("bold")
	chart.px = s
	chart.text_color = TEXT
	chart.muted = MUTED
	chart.mark_color = accent
	if "panel" in chart:
		chart.panel = PANEL
	body.add_child(chart)
	var turn: Dictionary = spec.get("turning", {})
	if not turn.is_empty():
		var tp := _panel(Color(accent, 0.12), accent)
		var tb := VBoxContainer.new()
		tb.add_theme_constant_override("separation", int(2 * s))
		tp.add_child(tb)
		tb.add_child(_label("TURNING POINT", 22, accent, "bold", 2))
		tb.add_child(_wrap(_label(str(turn["text"]), 28, TEXT, "bold")))
		body.add_child(tp)
	var leaders: Array = tl.get("leaders", [])
	if not leaders.is_empty():
		var parts := []
		var i := 0
		while i < leaders.size():   # runs of the same leader: "R1-R3 Kach"
			var j := i
			while j + 1 < leaders.size() and leaders[j + 1] == leaders[i]:
				j += 1
			parts.append(("R%d" % (i + 1) if i == j else "R%d-%d" % [i + 1, j + 1]) + " " + str(leaders[i]))
			i = j + 1
		body.add_child(_wrap(_label("Leader: " + "  ·  ".join(PackedStringArray(parts)), 24, MUTED, "regular")))


func _recap_champion(body: VBoxContainer) -> void:
	var rows: Array = spec.get("standings", [])
	if rows.is_empty():
		return
	var final := bool(spec.get("final", false))
	var main: BoxContainer = HBoxContainer.new() if landscape else VBoxContainer.new()
	main.add_theme_constant_override("separation", int((40 if landscape else 18) * s))
	main.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.add_child(main)
	var left := VBoxContainer.new()
	left.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	left.size_flags_stretch_ratio = 1.3
	left.add_theme_constant_override("separation", int(12 * s))
	main.add_child(left)
	left.add_child(_label("CHAMPION" if final else "LEADING THE WAY", 24, MUTED, "bold", 3))
	# the champion
	var c: Dictionary = rows[0]
	var gold: Color = PODIUM[0]
	var cp := _panel(Color(gold, 0.20), gold)
	var cb := VBoxContainer.new()
	cb.add_theme_constant_override("separation", int(4 * s))
	cp.add_child(cb)
	cb.add_child(_fit(_label(str(c["name"]), 64, TEXT, "title")))
	cb.add_child(_label("%d points  ·  %d win%s  ·  %d podium%s" % [c["points"], c["wins"], "" if int(c["wins"]) == 1 else "s",
		c["pod"], "" if int(c["pod"]) == 1 else "s"], 28, gold, "bold"))
	for k in ["margin_line", "decided_line"]:
		if str(spec.get(k, "")) != "":
			cb.add_child(_wrap(_label(str(spec[k]), 24, TEXT, "regular")))
	left.add_child(cp)
	# second and third
	for i in range(1, mini(3, rows.size())):
		var tint: Color = PODIUM[i]
		var panel := _panel(Color(tint, 0.15), tint)
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", int(14 * s))
		panel.add_child(row)
		row.add_child(_label("P%d" % (i + 1), 34, tint, "title", 0, 64))
		row.add_child(_fit(_label(str(rows[i]["name"]), 34, TEXT, "bold")))
		row.add_child(_label("%d pts" % int(rows[i]["points"]), 28, TEXT, "bold", 0, 0.0, HORIZONTAL_ALIGNMENT_RIGHT))
		left.add_child(panel)
	if str(spec.get("team_line", "")) != "":
		var tp := _panel(Color(accent, 0.12), accent)
		tp.add_child(_wrap(_label(str(spec["team_line"]), 26, TEXT, "bold")))
		left.add_child(tp)
	# the rest of the top 10
	var rest := rows.slice(3, 10)
	if rest.is_empty():
		return
	var right := VBoxContainer.new()
	right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right.add_theme_constant_override("separation", int(6 * s))
	main.add_child(right)
	right.add_child(_label("P4-P%d" % (3 + rest.size()), 24, MUTED, "bold", 3))
	for i in rest.size():
		var pr := _panel(PANEL, Color(0, 0, 0, 0))
		var h := HBoxContainer.new()
		h.add_theme_constant_override("separation", int(14 * s))
		pr.add_child(h)
		h.add_child(_label(str(i + 4), 26, MUTED, "title", 0, 44))
		h.add_child(_fit(_label(str(rest[i]["name"]), 26 if landscape else 24, TEXT, "bold")))
		h.add_child(_label("%d" % int(rest[i]["points"]), 26, TEXT, "bold", 0, 0.0, HORIZONTAL_ALIGNMENT_RIGHT))
		right.add_child(pr)


# Tiles: [small label, big value, line under it], in a grid.
func _recap_tiles(body: VBoxContainer, heading: String, tiles: Array, columns: int, big: float) -> void:
	body.add_child(_label(heading, 24, MUTED, "bold", 3))
	if tiles.is_empty():
		body.add_child(_label("Nothing to show yet.", 28, MUTED, "regular"))
		return
	var grid := GridContainer.new()
	grid.columns = columns
	grid.add_theme_constant_override("h_separation", int(16 * s))
	grid.add_theme_constant_override("v_separation", int(16 * s))
	grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	body.add_child(grid)
	for t in tiles:
		var tp := _panel(PANEL, Color(0, 0, 0, 0))
		tp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var tb := VBoxContainer.new()
		tb.add_theme_constant_override("separation", int(4 * s))
		tp.add_child(tb)
		tb.add_child(_label(str(t[0]), 22, accent, "bold", 2))
		tb.add_child(_fit(_label(str(t[1]), big, TEXT, "title")))
		tb.add_child(_wrap(_label(str(t[2]), 24, MUTED, "regular")))
		grid.add_child(tp)


# ---------- season story ----------
# One driver's season (SeasonStory): the headline, five numbers, round by round, race pace against
# the grid, three beats. Stream size: the charts on the left, the beats on the right.
const STORY_UP := Color("5fd38d")
const STORY_DOWN := Color("ef6a6a")


var _only_raced := false   # set while the compact story's charts are made


# The tiles picked under Customise; "auto" fills up (to five) with the season's strongest facts.
func _story_tiles() -> Array:
	var auto: Array = spec.get("tiles", [])
	var pool: Dictionary = spec.get("stat_pool", {})
	if not spec.has("columns") or pool.is_empty() or auto.is_empty():
		return auto
	var out := []
	for k in spec["columns"]:
		if k == "auto":
			for t in auto:
				var said := out.any(func(x): return str(x["label"]).to_lower() == str(t["label"]).to_lower())
				if not said and out.size() < maxi(5, (spec["columns"] as Array).size()):
					out.append(t)
		elif pool.has(k):
			out.append({"value": pool[k]["value"], "label": str(pool[k]["label"]).to_lower(), "line": ""})
	return out


func _build_story(body: VBoxContainer) -> void:
	if bool(spec.get("empty", false)):
		return
	body.add_child(_wrap(_label(str(spec.get("headline", "")), 32, TEXT, "bold")))
	var tiles := HBoxContainer.new()
	tiles.add_theme_constant_override("separation", int(12 * s))
	body.add_child(tiles)
	for t in _story_tiles():
		var tp := _panel(PANEL, Color(0, 0, 0, 0))
		tp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var tb := VBoxContainer.new()
		tb.add_theme_constant_override("separation", 0)
		tp.add_child(tb)
		tb.add_child(_label(str(t["value"]), 44, STORY_UP if bool(t.get("good", false)) else TEXT, "title"))
		tb.add_child(_fit(_label(str(t["label"]), 19, MUTED, "regular")))
		tb.add_child(_wrap(_label(str(t["line"]), 17, MUTED, "regular")))
		tiles.add_child(tp)
	if bool(spec.get("combined", false)):   # every championship of the season: a card for each
		var cards := HBoxContainer.new()
		cards.add_theme_constant_override("separation", int(12 * s))
		body.add_child(cards)
		for c in spec.get("cards", []):
			var cp := _panel(PANEL, Color(0, 0, 0, 0))
			cp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			var row := HBoxContainer.new()
			row.add_theme_constant_override("separation", int(12 * s))
			cp.add_child(row)
			var stripe := ColorRect.new()
			stripe.color = c["color"]
			stripe.custom_minimum_size = Vector2(6 * s, 0)
			row.add_child(stripe)
			var cb := VBoxContainer.new()
			cb.add_theme_constant_override("separation", 0)
			cb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			row.add_child(cb)
			cb.add_child(_fit(_label(str(c["label"]).to_upper(), 19, c["color"], "bold", 2)))
			cb.add_child(_label("P%d  ·  %d pts" % [c["place"], c["points"]], 34, TEXT, "title"))
			cb.add_child(_wrap(_label(str(c["line"]), 18, MUTED, "regular")))
			cards.add_child(cp)
	# how much there is to draw: races raced, races with a pace
	var combined := bool(spec.get("combined", false))
	var raced := 0
	var paced := 0
	if combined:
		for c in spec.get("columns", []):
			for e in c["entries"]:
				raced += 1 if e["raced"] else 0
				paced += 1 if e.has("pace") else 0
	else:
		for r in spec.get("rounds", []):
			raced += 1 if r["raced"] else 0
			paced += 1 if r.has("pace") else 0
	# a season of one or two races: only the rounds raced, the beats beside the chart
	var compact := raced < 3
	var side := landscape or compact
	var main: BoxContainer = HBoxContainer.new() if side else VBoxContainer.new()
	main.add_theme_constant_override("separation", int(16 * s))
	main.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.add_child(main)
	var charts := VBoxContainer.new()
	charts.add_theme_constant_override("separation", int(14 * s))
	charts.size_flags_vertical = Control.SIZE_EXPAND_FILL
	charts.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	charts.size_flags_stretch_ratio = 1.9
	main.add_child(charts)
	var tall := size.y > size.x * 1.5
	_only_raced = compact
	if combined:
		charts.add_child(_story_chart("multi", "WEEKEND BY WEEKEND" if bool(spec.get("aligned", false)) else "RACE BY RACE",
			"colour: series  ·  hollow: grid", 1.8 if tall else 1.25))
	else:
		charts.add_child(_story_chart("rounds", "ROUND BY ROUND", "hollow: grid  ·  solid: finish", 1.8 if tall else 1.25))
	if paced >= 3 and not bool(spec.get("no_pace", false)):   # fewer race paces than that make a near-empty chart
		charts.add_child(_story_chart("multipace" if combined else "pace", "RACE PACE VS THE GRID", "faster than the class's middle driver", 1.0))
	_only_raced = false
	var beats: BoxContainer = VBoxContainer.new() if side else HBoxContainer.new()
	beats.add_theme_constant_override("separation", int(12 * s))
	beats.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	main.add_child(beats)
	var heads := {"high": ["▲ HIGH POINT", STORY_UP], "low": ["▼ TOUGHEST DAY", STORY_DOWN], "award": ["★ AWARD", accent], "note": ["● ALSO", HEAD.lightened(0.3)]}
	for b in spec.get("beats", []):
		var bp := _panel(PANEL, Color(0, 0, 0, 0))
		bp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		bp.size_flags_vertical = Control.SIZE_EXPAND_FILL if landscape else Control.SIZE_FILL
		var bb := VBoxContainer.new()
		bb.add_theme_constant_override("separation", int(4 * s))
		bp.add_child(bb)
		var h: Array = heads.get(str(b["kind"]), heads["note"])
		bb.add_child(_label(str(h[0]), 18, h[1], "bold", 2))
		bb.add_child(_wrap(_label(str(b["title"]), 24, TEXT, "bold")))
		bb.add_child(_wrap(_label(str(b["text"]), 20, MUTED, "regular")))
		beats.add_child(bp)


func _story_chart(mode: String, title: String, key: String, weight: float) -> Control:
	var p := _panel(PANEL, Color(0, 0, 0, 0))
	p.size_flags_vertical = Control.SIZE_EXPAND_FILL
	p.size_flags_stretch_ratio = weight
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", int(6 * s))
	p.add_child(v)
	var head := HBoxContainer.new()
	head.add_child(_fit(_label(title, 20, accent, "bold", 2)))
	head.add_child(_label(key, 17, MUTED, "regular", 0, 0.0, HORIZONTAL_ALIGNMENT_RIGHT))
	v.add_child(head)
	var c := StoryChart.new()
	c.mode = mode
	c.rows = spec.get("rounds", [])
	c.columns = spec.get("columns", [])
	if _only_raced:   # compact story: the rounds raced only
		c.rows = c.rows.filter(func(r): return r["raced"])
		c.columns = c.columns.filter(func(col): return (col["entries"] as Array).any(func(e): return e["raced"]))
	c.rating = spec.get("rating", [])
	c.font = _font("regular")
	c.bold = _font("bold")
	c.px = s
	c.text_color = TEXT
	c.muted = MUTED
	c.accent = accent
	c.up = STORY_UP
	c.down = STORY_DOWN
	c.rain = RAIN_BLUE
	c.panel = PANEL
	c.size_flags_vertical = Control.SIZE_EXPAND_FILL
	c.custom_minimum_size = Vector2(0, (190 if mode in ["rounds", "multi"] else (120 if mode == "rating" else 150)) * s)
	v.add_child(c)
	return p


# ---------- car balance ----------
# spec: CarBalance.graphic() — "headline", "tiles", "cars", "scale", "thin", "beats".
func _build_cars(body: VBoxContainer) -> void:
	if bool(spec.get("empty", false)):
		return
	body.add_child(_wrap(_label(str(spec.get("headline", "")), 32, TEXT, "bold")))
	var tiles := HBoxContainer.new()
	tiles.add_theme_constant_override("separation", int(12 * s))
	body.add_child(tiles)
	for t in spec.get("tiles", []):
		var tp := _panel(PANEL, Color(0, 0, 0, 0))
		tp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var tb := VBoxContainer.new()
		tb.add_theme_constant_override("separation", 0)
		tp.add_child(tb)
		var tone: Color = {"up": STORY_UP, "down": STORY_DOWN}.get(str(t.get("tone", "")), TEXT)
		tb.add_child(_label(str(t["value"]), 44, tone if str(t["value"]) != "0" else TEXT, "title"))
		tb.add_child(_fit(_label(str(t["label"]), 19, MUTED, "regular")))
		tb.add_child(_wrap(_label(str(t["line"]), 17, MUTED, "regular")))
		tiles.add_child(tp)
	var main: BoxContainer = HBoxContainer.new() if landscape else VBoxContainer.new()
	main.add_theme_constant_override("separation", int(14 * s))
	main.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.add_child(main)
	var n_cars: int = spec.get("cars", []).size()
	var p := _panel(PANEL, Color(0, 0, 0, 0))
	p.size_flags_vertical = Control.SIZE_EXPAND_FILL if n_cars >= 8 or landscape else Control.SIZE_FILL   # a few cars: no stretched rows
	p.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	p.size_flags_stretch_ratio = 2.2
	main.add_child(p)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", int(6 * s))
	p.add_child(v)
	var head := HBoxContainer.new()
	head.add_child(_fit(_label("RACE PACE BY CAR", 20, accent, "bold", 2)))
	head.add_child(_label("hollow: as raced  ·  solid: the car itself", 17, MUTED, "regular", 0, 0.0, HORIZONTAL_ALIGNMENT_RIGHT))
	v.add_child(head)
	var key := HBoxContainer.new()
	key.add_theme_constant_override("separation", int(18 * s))
	for k in [["● quicker car", STORY_UP], ["● about level", TEXT], ["● slower car", STORY_DOWN]]:
		key.add_child(_label(str(k[0]), 17, k[1], "regular"))
	v.add_child(key)
	var c := CarBalanceChart.new()
	c.cars = spec.get("cars", [])
	c.span = float(spec.get("scale", 0.6))
	c.thin = int(spec.get("thin", 5))
	c.font = _font("regular")
	c.bold = _font("bold")
	c.px = s
	c.text_color = TEXT
	c.muted = MUTED
	c.up = STORY_UP
	c.down = STORY_DOWN
	c.panel = PANEL
	c.size_flags_vertical = Control.SIZE_EXPAND_FILL
	c.custom_minimum_size = Vector2(0, (30 + (38 if n_cars >= 8 else 64) * c.cars.size()) * s)
	v.add_child(c)
	var notes: Array = spec.get("beats", []).duplicate()
	if n_cars < 8 and not landscape:   # room to spare: how to read the chart
		notes.append({"kind": "how", "head": "HOW TO READ IT", "title": "Car or drivers?",
			"text": "Solid dot: the car itself, each driver's own level taken out (from the drivers who raced more than one car). Hollow ring: the car as raced. The line between them: what its drivers added or took away."})
	var stacked := landscape or notes.size() > 3
	var beats: BoxContainer = VBoxContainer.new() if stacked else HBoxContainer.new()
	beats.add_theme_constant_override("separation", int(12 * s))
	beats.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	main.add_child(beats)
	var heads := {"up": ["▲ ", STORY_UP], "down": ["▼ ", STORY_DOWN], "note": ["● ", accent], "how": ["", HEAD.lightened(0.3)]}
	for b in notes:
		var bp := _panel(PANEL, Color(0, 0, 0, 0))
		bp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var bb := VBoxContainer.new()
		bb.add_theme_constant_override("separation", int(4 * s))
		bp.add_child(bb)
		var h: Array = heads.get(str(b["kind"]), heads["note"])
		bb.add_child(_wrap(_label(str(h[0]) + str(b["head"]), 18, h[1], "bold", 2)))
		bb.add_child(_wrap(_label(str(b["title"]), 24, TEXT, "bold")))
		bb.add_child(_wrap(_label(str(b["text"]), 20, MUTED, "regular")))
		beats.add_child(bp)


# ---------- season scenarios ----------
# Title fight: the rounds still to come, the contenders with their points, best possible total and
# title chance, what settles it at the next round, and a few things to watch. Stream size: two columns.
func _build_season(body: VBoxContainer) -> void:
	var main: BoxContainer = HBoxContainer.new() if landscape else VBoxContainer.new()
	main.add_theme_constant_override("separation", int((40 if landscape else 22) * s))
	main.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.add_child(main)
	var left_col := VBoxContainer.new()
	left_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	left_col.size_flags_stretch_ratio = 1.4
	left_col.add_theme_constant_override("separation", int(10 * s))
	var right_col := VBoxContainer.new()
	right_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right_col.add_theme_constant_override("separation", int(14 * s))
	# portrait: rounds left on top, then the table, then what settles it and what to watch;
	# landscape: the table on the left, everything else on the right
	var top_col := right_col
	if not landscape:
		top_col = VBoxContainer.new()
		top_col.add_theme_constant_override("separation", int(10 * s))
		main.add_child(top_col)
	main.add_child(left_col)
	main.add_child(right_col)
	var rl: Array = spec.get("rounds_left", [])
	if not rl.is_empty():
		top_col.add_child(_label("STILL TO RACE", 24, MUTED, "bold", 3))
		var rp := _panel(PANEL, Color(0, 0, 0, 0))
		var rbox := VBoxContainer.new()
		rbox.add_theme_constant_override("separation", int(4 * s))
		rp.add_child(rbox)
		for rd in rl:
			var h := HBoxContainer.new()
			h.add_theme_constant_override("separation", int(14 * s))
			h.add_child(_label(str(rd["round"]), 28, accent, "title", 0, 56))
			h.add_child(_fit(_label(str(rd["course"]), 28, TEXT, "bold")))
			var wx := str(rd["weather"])
			h.add_child(_label(wx, 24, RAIN_BLUE if wx != "Dry" else MUTED, "bold", 1, 0.0, HORIZONTAL_ALIGNMENT_RIGHT))
			rbox.add_child(h)
		top_col.add_child(rp)
	# contenders
	left_col.add_child(_label("TITLE CHANCES", 24, MUTED, "bold", 3))
	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", int(14 * s))
	var dl := _label("TEAM" if bool(spec.get("team_mode", false)) else "DRIVER", 22, MUTED, "bold", 2)
	dl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(_label("", 22, MUTED, "bold", 0, 40))
	head.add_child(dl)
	head.add_child(_label("POINTS", 22, MUTED, "bold", 2, 100, HORIZONTAL_ALIGNMENT_RIGHT))
	head.add_child(_label("MAX", 22, MUTED, "bold", 2, 80, HORIZONTAL_ALIGNMENT_RIGHT))
	head.add_child(_label("TITLE", 22, MUTED, "bold", 2, 200, HORIZONTAL_ALIGNMENT_LEFT))   # the bar starts at the column's left
	left_col.add_child(_head_row(head))
	var rows: Array = spec.get("rows", [])
	var top := 0.0
	for r in rows:
		top = maxf(top, float(r["title"]))
	for i in rows.size():
		var r: Dictionary = rows[i]
		var tint: Color = PODIUM[i] if i < 3 else PANEL
		var panel := _panel(Color(tint, 0.18) if i < 3 else PANEL, tint if i < 3 else Color(0, 0, 0, 0))
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", int(14 * s))
		panel.add_child(row)
		row.add_child(_label(str(i + 1), 32, tint if i < 3 else MUTED, "title", 0, 40))
		row.add_child(_fit(_label(str(r["name"]), 32, TEXT, "bold")))
		row.add_child(_label(str(int(r["points"])), 32, TEXT, "title", 0, 100, HORIZONTAL_ALIGNMENT_RIGHT))
		row.add_child(_label(str(int(r["max"])), 26, MUTED, "regular", 0, 80, HORIZONTAL_ALIGNMENT_RIGHT))
		var t := float(r["title"])
		var cell := HBoxContainer.new()
		cell.custom_minimum_size = Vector2(200 * s, 0)
		cell.add_theme_constant_override("separation", int(8 * s))
		var bar := ColorRect.new()
		bar.color = accent
		bar.custom_minimum_size = Vector2(maxf(4.0, 110.0 * s * (t / maxf(top, 0.01))), 30 * s)
		bar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		cell.add_child(bar)
		var pct := "<1%" if t > 0.0 and t < 0.005 else ("%d%%" % roundi(100.0 * t))
		cell.add_child(_label(pct, 28, TEXT, "bold"))
		row.add_child(cell)
		left_col.add_child(panel)
	if str(spec.get("alive_note", "")) != "":
		left_col.add_child(_label(str(spec["alive_note"]), 22, MUTED, "regular"))
	# what settles it
	var cp := _panel(Color(accent, 0.14), accent)
	cp.add_child(_wrap(_label(str(spec.get("clinch", "")), 30, TEXT, "bold")))
	right_col.add_child(cp)
	# things to watch
	var watch: Array = spec.get("watch", [])
	if not watch.is_empty():
		right_col.add_child(_label("ALSO WATCH", 24, MUTED, "bold", 3))
		for w in watch:   # bullet in its own column, so wrapped lines stay indented
			var line := HBoxContainer.new()
			line.add_theme_constant_override("separation", int(10 * s))
			var dot := _label("•", 26, accent, "bold", 0, 18)
			dot.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
			line.add_child(dot)
			line.add_child(_wrap(_label(str(w), 26, TEXT, "regular")))
			right_col.add_child(line)


func _wrap(l: Label) -> Label:
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	return l


# ---------- standings ----------
# spec["rows"] = [{"name", "points", "wins", "pod", "races", "dropped"}], best first; spec["rounds_note"]
# Standings columns between the driver and the points: [header, short header, width, tight width].
# Graphics > Customise can pick and order them (spec["columns"]); the default is gap, wins, podiums,
# then dropped and ballast when the championship has them.
const STANDING_COLS := {"gap": ["GAP", "GAP", 70, 58], "wins": ["WINS", "WIN", 84, 66], "pod": ["PODIUMS", "POD", 124, 70],
	"drop": ["DROPPED", "DROP", 124, 78], "kg": ["BALLAST", "BALLAST", 124, 110], "poles": ["POLES", "POL", 90, 66],
	"p2": ["2NDS", "2ND", 84, 62], "p3": ["3RDS", "3RD", 84, 62], "races": ["RACES", "RAC", 90, 66], "dnfs": ["DNFS", "DNF", 84, 62],
	"avg": ["AVG", "AVG", 90, 72], "last3": ["LAST 3", "LAST 3", 190, 150], "rating": ["RATING", "ELO", 110, 84],
	"team": ["TEAM", "TEAM", 170, 130]}


func _build_standings(body: VBoxContainer) -> void:
	var rows: Array = spec.get("rows", [])
	var per := 10
	if str(spec["size"]) == str(Vector2i(1080, 1920)):
		per = 15
	if landscape:
		per = 8
	var first := 0   # paged (stream size: the whole field, 10 a page): this page's first place
	if int(spec.get("per_page", 0)) > 0:
		per = int(spec["per_page"])
		first = int(spec.get("page", 0)) * per
	elif int(spec.get("rows_shown", 0)) > 0:   # Graphics > Customise
		per = int(spec["rows_shown"])
	var show_dropped := bool(spec.get("show_dropped", false))
	var show_ballast := bool(spec.get("show_ballast", false)) and not bool(spec.get("team_mode", false))
	var cols: Array = spec.get("columns", ["gap", "wins", "pod", "drop", "kg"])
	var team := bool(spec.get("team_mode", false))
	cols = cols.filter(func(c): return STANDING_COLS.has(c) and (c != "drop" or show_dropped) and (c != "kg" or show_ballast) and (not c in ["last3", "rating", "team"] or not team))
	var hl := str(spec.get("highlight", "top3"))   # top3 / leader / none
	var lit := 3 if hl == "top3" else (1 if hl == "leader" else 0)
	# column widths; portrait images with many columns get short headers so names keep their room
	var tight := not landscape and cols.size() >= 5
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", int(14 * s))   # as the rows below
	var spacer := _label("", 22, MUTED, "bold", 0, 40)
	h.add_child(spacer)
	var dl := _label("TEAM" if bool(spec.get("team_mode", false)) else "DRIVER", 24, MUTED, "bold", 2)
	dl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	h.add_child(dl)
	for c in cols:
		var d: Array = STANDING_COLS[c]
		h.add_child(_label(d[1] if tight else d[0], 22, MUTED, "bold", 2, d[3] if tight else d[2], HORIZONTAL_ALIGNMENT_RIGHT))
	var w_pts := 90 if tight else 120
	h.add_child(_label("POINTS" if not tight else "PTS", 22, MUTED, "bold", 2, w_pts - 20, HORIZONTAL_ALIGNMENT_RIGHT))
	body.add_child(_head_row(h))
	var leader := float(rows[0]["points"]) if not rows.is_empty() else 0.0
	var list := VBoxContainer.new()
	list.add_theme_constant_override("separation", int((6 if per > 8 and landscape else 10) * s))
	body.add_child(list)
	for i in range(first, mini(first + per, rows.size())):
		var r: Dictionary = rows[i]
		var on := i < lit
		var tint: Color = PODIUM[i] if on else PANEL
		var panel := _panel(Color(tint, 0.18) if on else PANEL, tint if on else Color(0, 0, 0, 0))
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", int(14 * s))
		panel.add_child(row)
		row.add_child(_label(str(i + 1), 34, tint if on else MUTED, "title", 0, 40))
		if r.has("members"):   # team standings: the team, then its drivers in small type
			# landscape: drivers beside the team name; portrait (narrow): on a line below it
			var cell: BoxContainer = HBoxContainer.new() if landscape else VBoxContainer.new()
			cell.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			cell.add_theme_constant_override("separation", int((16 if landscape else -2) * s))
			cell.add_child(_fit(_label(str(r["name"]), 34, TEXT, "bold")) if not landscape else _label(str(r["name"]), 34, TEXT, "bold"))
			var mem := _fit(_label(str(r["members"] if landscape else r.get("members_short", r["members"])), 22 if not landscape else 24, MUTED, "regular"))
			mem.size_flags_vertical = Control.SIZE_SHRINK_CENTER
			cell.add_child(mem)
			row.add_child(cell)
		else:
			var who := _fit(_label(str(r["name"]), 34, TEXT, "bold"))
			row.add_child(who)
		for c in cols:
			var d: Array = STANDING_COLS[c]
			var w: int = d[3] if tight else d[2]
			match c:
				"gap":
					row.add_child(_label("-%d" % roundi(leader - float(r["points"])) if i > 0 else "", 24, MUTED, "regular", 0, w, HORIZONTAL_ALIGNMENT_RIGHT))
				"drop":   # points the dropped round(s) took off the total ("-" when nothing scored was dropped)
					var dp := int(r.get("dropped", 0))
					row.add_child(_label("-%d" % dp if dp > 0 else "-", 26, MUTED, "regular", 0, w, HORIZONTAL_ALIGNMENT_RIGHT))
				"kg":
					var kg := int(r.get("ballast", 0))
					row.add_child(_label("%d kg" % kg if kg > 0 else "-", 26, TEXT if kg > 0 else MUTED, "bold" if kg > 0 else "regular",
						0, w, HORIZONTAL_ALIGNMENT_RIGHT))
				"avg":
					var n := int(r.get("races", 0))
					row.add_child(_label("%.1f" % (float(r["points"]) / n) if n > 0 else "-", 26, MUTED, "regular", 0, w, HORIZONTAL_ALIGNMENT_RIGHT))
				"team":
					row.add_child(_fit(_label(str(r.get("team", "")) if str(r.get("team", "")) != "" else "-", 22, MUTED, "regular", 0, w, HORIZONTAL_ALIGNMENT_RIGHT)))
				"rating":
					var rt := int(r.get("rating", 0))
					row.add_child(_label(str(rt) if rt > 0 else "-", 26, MUTED, "regular", 0, w, HORIZONTAL_ALIGNMENT_RIGHT))
				"last3":
					var bits := PackedStringArray()
					for b in (r.get("by_round", []) as Array).slice(-3):
						bits.append("P%d" % int(b.get("pos", 0)) if int(b.get("pos", 0)) > 0 else "-")
					row.add_child(_label("  ".join(bits) if not bits.is_empty() else "-", 22, MUTED, "regular", 0, w, HORIZONTAL_ALIGNMENT_RIGHT))
				_:
					row.add_child(_label(str(int(r.get(c, 0))), 30, TEXT, "bold", 0, w, HORIZONTAL_ALIGNMENT_RIGHT))
		row.add_child(_label(str(int(r["points"])), 36, accent if i == 0 else TEXT, "title", 0, w_pts - 20, HORIZONTAL_ALIGNMENT_RIGHT))
		list.add_child(panel)
	if str(spec.get("rounds_note", "")) != "":
		body.add_child(_label(str(spec["rounds_note"]), 24, MUTED, "regular"))


# ---------- custom graphics (custom_graphic.gd): a stack of blocks ----------
# Blocks of a full, half or third width: the ones that fit side by side share a row.
const BLOCK_SHARE := {"half": 0.5, "third": 1.0 / 3.0, "wide": 2.0 / 3.0}


static func block_rows(blocks: Array) -> Array:   # -> rows of block numbers
	var rows := []
	var used := 1.0
	for i in blocks.size():
		var w := float(BLOCK_SHARE.get(str(blocks[i].get("width", "full")), 1.0))
		if rows.is_empty() or used + w > 1.001:
			rows.append([])
			used = 0.0
		rows[-1].append(i)
		used += w
	return rows


func _build_custom(body: VBoxContainer) -> void:
	var blocks: Array = spec.get("blocks", [])
	block_nodes = {}
	var full := full_width()
	for r in block_rows(blocks):
		var line: Container = body
		var sided: bool = r.size() > 1 or str(blocks[r[0]].get("width", "full")) != "full"
		if sided:
			line = HBoxContainer.new()
			line.add_theme_constant_override("separation", int(24 * s))
			body.add_child(line)
		var used := 0.0
		for i in r:
			var b: Dictionary = blocks[i]
			var share := float(BLOCK_SHARE.get(str(b.get("width", "full")), 1.0))
			used += share
			var cell := _custom_cell(b)
			block_nodes[i] = cell[0]
			var w := full * share - (24.0 * (1.0 - share) if sided else 0.0)
			if sided:
				cell[0].size_flags_horizontal = Control.SIZE_EXPAND_FILL
				cell[0].size_flags_stretch_ratio = share
				cell[0].custom_minimum_size.x = 1
			if cell[0].size_flags_vertical & Control.SIZE_EXPAND:
				line.size_flags_vertical = Control.SIZE_EXPAND_FILL
			line.add_child(cell[0])
			_custom_block(cell[1], b, w, body_height() - 6.0 if blocks.size() == 1 and (overlay.is_empty() or str(overlay.get("place", "full")) == "full") else 0.0)
		if used < 0.99:   # an unfinished row keeps its blocks at their own width
			var rest := Control.new()
			rest.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			rest.size_flags_stretch_ratio = 1.0 - used
			line.add_child(rest)


# What one block is drawn in: [outer, where its content goes]; the one being edited gets an accent outline (preview only).
func _custom_cell(b: Dictionary) -> Array:
	var into := VBoxContainer.new()
	into.add_theme_constant_override("separation", int(18 * s))
	var tall := str(b["type"]) in ["chart", "map"]
	if tall:
		into.size_flags_vertical = Control.SIZE_EXPAND_FILL
	if not bool(b.get("selected", false)):
		return [into, into]
	var frame := PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0, 0, 0, 0)
	sb.border_color = Color(accent, 0.9)
	sb.set_border_width_all(int(3 * s))
	sb.set_corner_radius_all(int(8 * s))
	sb.set_expand_margin_all(8 * s)   # drawn around the block, which stays exactly where it is
	frame.add_theme_stylebox_override("panel", sb)
	if tall:
		frame.size_flags_vertical = Control.SIZE_EXPAND_FILL
	frame.add_child(into)
	return [frame, into]


func _custom_block(into: VBoxContainer, b: Dictionary, w: float, h: float) -> void:
	var parts := GraphicParts.new(self)
	if str(b.get("heading", "")) != "":
		into.add_child(_fit(parts.heading(str(b["heading"]), 30)))
		h = maxf(h - 56.0, 0.0)
	match str(b["type"]):
		"result":
			into.add_child(parts.result(b["classes"], b["columns"], w, h, int(b["rows"]), 3, (b["classes"] as Array).size() > 1))
		"grid":
			into.add_child(parts.grid(b["classes"], b["columns"], w, h, (b["classes"] as Array).size() > 1))
		"h2h":
			into.add_child(parts.duel(b["duel"], b["columns"], w, h, bool(b.get("by_round", true))))
		"rounds":
			into.add_child(parts.rounds(b["data"], b["columns"], w, h, bool(b.get("tiles", true))))
		"standings":
			into.add_child(parts.standings(b["rows"], b["columns"], w, h))
		"driver_rounds":
			into.add_child(parts.driver_rounds(b["rounds"], w))
		"driver":
			into.add_child(parts.tiles(b["tiles"], clampi(int(w / 210.0), 2, 6)))
			if not (b["grades"] as Array).is_empty():
				into.add_child(_grades_panel(b["grades"], str(b["grade_class"])))
		"pace":
			into.add_child(parts.pace(b["classes"], int(b["rows"]), w))
		"next":
			into.add_child(parts.next_race(b["race"], w))
		"highlights":
			into.add_child(parts.highlights(b["list"], w))
		"text":
			match str(b.get("style", "normal")):
				"heading":
					into.add_child(_label(str(b["text"]).to_upper(), 24, MUTED, "bold", 3))
				"note":
					into.add_child(_wrap(_label(str(b["text"]), 22, MUTED, "regular")))
				_:
					into.add_child(_wrap(_label(str(b["text"]), 30, TEXT, "bold")))
		"tiles":
			var row := HBoxContainer.new()
			row.add_theme_constant_override("separation", int(12 * s))
			into.add_child(row)
			for t in b["tiles"]:
				var tp := _panel(PANEL, Color(0, 0, 0, 0))
				tp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
				var tb := VBoxContainer.new()
				tb.add_theme_constant_override("separation", 0)
				tp.add_child(tb)
				tb.add_child(_fit(_label(str(t["value"]), 44, accent, "title")))
				tb.add_child(_fit(_label(str(t["label"]), 19, MUTED, "regular")))
				if str(t["line"]) != "":
					tb.add_child(_fit(_label(str(t["line"]), 19, TEXT, "bold")))
				row.add_child(tp)
		"table":
			_custom_table(into, b, w)
		"podium":
			var label := str(b.get("label", "")).to_upper()
			if label != "":
				into.add_child(_label(label, 24, MUTED, "bold", 3))
			var row := HBoxContainer.new()
			row.add_theme_constant_override("separation", int(12 * s))
			row.alignment = BoxContainer.ALIGNMENT_CENTER
			into.add_child(row)
			var places: Array = b["places"]
			for k in [1, 0, 2]:   # 2nd, 1st, 3rd: the winner in the middle, standing tallest
				if k >= places.size():
					continue
				var col := PODIUM[k] as Color
				var pp := _panel(Color(col, 0.18), col)
				pp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
				pp.size_flags_vertical = Control.SIZE_SHRINK_END
				var pb := VBoxContainer.new()
				pb.alignment = BoxContainer.ALIGNMENT_END
				pb.custom_minimum_size = Vector2(0, [200, 160, 130][k] * s)
				pb.add_theme_constant_override("separation", 0)
				pp.add_child(pb)
				pb.add_child(_label(["1ST", "2ND", "3RD"][k], 22, col, "bold", 2, 0.0, HORIZONTAL_ALIGNMENT_CENTER))
				pb.add_child(_fit(_label(str(places[k]["name"]), 30, TEXT, "bold", 0, 0.0, HORIZONTAL_ALIGNMENT_CENTER)))
				pb.add_child(_label(str(places[k]["value"]), 40, col, "title", 0, 0.0, HORIZONTAL_ALIGNMENT_CENTER))
				row.add_child(pp)
		"chart":
			var cp := _panel(PANEL, Color(0, 0, 0, 0))
			cp.size_flags_vertical = Control.SIZE_EXPAND_FILL
			var chart := TimelineChart.new()
			var colors := [PODIUM[0], PODIUM[1], PODIUM[2], accent, HEAD.lightened(0.25), Color("5aa9e6"), Color("e0709a"), Color("7fd6a8")]
			var ls := []
			for i in (b["lines"] as Array).size():
				var l: Dictionary = b["lines"][i]
				ls.append({"name": l["name"], "points": l["points"], "color": colors[i % colors.size()]})
			chart.lines = ls
			chart.rounds = b["rounds"]
			chart.font = _font("regular")
			chart.bold = _font("bold")
			chart.px = s
			chart.text_color = TEXT
			chart.muted = MUTED
			chart.mark_color = accent
			chart.custom_minimum_size = Vector2(0, 260 * s)
			cp.add_child(chart)
			into.add_child(cp)
		"map":
			var mp := _panel(PANEL, Color(0, 0, 0, 0))
			mp.size_flags_vertical = Control.SIZE_EXPAND_FILL
			var mv := VBoxContainer.new()
			mp.add_child(mv)
			var m := BrandMap.new()
			m.profile = b["profile"]
			m.accent = accent
			m.dark = BG
			m.scale_px = s
			m.size_flags_vertical = Control.SIZE_EXPAND_FILL
			m.custom_minimum_size = Vector2(0, 160 * s)
			mv.add_child(m)
			if float(b.get("length", 0.0)) > 0.0:
				mv.add_child(_label("%s  ·  %.2f km" % [str(b["course"]), float(b["length"])], 24, MUTED, "regular", 0, 0.0, HORIZONTAL_ALIGNMENT_CENTER))
			into.add_child(mp)
		"image":
			var path := str(b.get("path", ""))
			var img := Image.load_from_file(path) if path != "" and FileAccess.file_exists(path) else null
			if img == null:
				into.add_child(_label("Image: choose a file", 22, MUTED, "regular"))
			else:
				var tr := TextureRect.new()
				tr.texture = ImageTexture.create_from_image(img)
				tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
				tr.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
				tr.custom_minimum_size = Vector2(0, int(b.get("height", 300)) * s)
				into.add_child(tr)


func _custom_table(body: VBoxContainer, b: Dictionary, full := 0.0) -> void:
	var heads: Array = b["headers"]
	var rows: Array = b["rows"]
	var bar_col := int(b.get("bar_col", -1))
	if heads.is_empty():
		return
	var n := heads.size()
	# the first column takes the room left; the rest share a fixed width each
	var all := full_width()
	var narrow := (full > 0.0 and full < all - 1.0) or all < 700.0   # a half or third of the width: smaller type, short names
	if full <= 0.0:
		full = all
	var w_other := clampf(full * 0.55 / maxf(n - 1, 1), 48.0 if narrow else 70.0, 170.0)
	var w_bar := 200.0 if not narrow else 150.0
	var fs := 30 if rows.size() <= 10 and not narrow else 24
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", int(14 * s))
	var first := 1 if n > 1 and str(heads[0]).to_lower() in ["pos", "place", "#"] else 0   # the name: after a place column
	for i in n:
		if i < first:
			h.add_child(_label("", 20, MUTED, "bold", 0, 56))
			continue
		var l := _label(str(heads[i]).to_upper(), 20, MUTED, "bold", 2, 0.0 if i == first else (w_bar if i == bar_col else w_other),
			HORIZONTAL_ALIGNMENT_LEFT if i == first else HORIZONTAL_ALIGNMENT_RIGHT)
		if i == first:
			l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		h.add_child(l)
	body.add_child(_head_row(h))
	var list := VBoxContainer.new()
	list.add_theme_constant_override("separation", int(8 * s))
	body.add_child(list)
	for r in rows:
		var panel := _panel(PANEL, Color(0, 0, 0, 0))
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", int(14 * s))
		panel.add_child(row)
		var cells: Array = r["cells"]
		for i in n:
			var txt := str(cells[i]) if i < cells.size() else ""
			if i < first:
				row.add_child(_label(txt, fs, MUTED, "title", 0, 56))
			elif i == first:
				var who := _fit(_label(GraphicParts.short_name(txt) if narrow else txt, fs + 2, TEXT, "bold"))
				who.size_flags_horizontal = Control.SIZE_EXPAND_FILL
				row.add_child(who)
			elif i == bar_col:
				var cell := HBoxContainer.new()
				cell.custom_minimum_size = Vector2(w_bar * s, 0)
				cell.alignment = BoxContainer.ALIGNMENT_END
				cell.add_theme_constant_override("separation", int(8 * s))
				var bar := ColorRect.new()
				bar.color = accent
				bar.custom_minimum_size = Vector2(maxf(float(r["bar"]), 0.0) * (w_bar - 90) * s, 12 * s)
				bar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
				cell.add_child(bar)
				cell.add_child(_label(txt, fs - 4, TEXT, "bold", 0, 80, HORIZONTAL_ALIGNMENT_RIGHT))
				row.add_child(cell)
			else:
				row.add_child(_label(txt, fs - 4, TEXT if i == n - 1 else MUTED, "bold" if i == n - 1 else "regular", 0, w_other, HORIZONTAL_ALIGNMENT_RIGHT))
		list.add_child(panel)
	if str(b.get("note", "")) != "":
		body.add_child(_wrap(_label(str(b["note"]), 20, MUTED, "regular")))


# ---------- ranks ----------
# spec["tiers"] = [{"name", "color": Color, "drivers": [names, best first]}], highest rank first
func _build_ranks(body: VBoxContainer) -> void:
	var tiers: Array = spec.get("tiers", [])
	var grid := GridContainer.new()
	grid.columns = maxi(tiers.size(), 1) if landscape else 2   # no ranked drivers yet: no tiers
	grid.add_theme_constant_override("h_separation", int(24 * s))
	grid.add_theme_constant_override("v_separation", int(24 * s))
	grid.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.add_child(grid)
	var max_names := 8 if not landscape else 11
	if str(spec["size"]) == str(Vector2i(1080, 1920)):
		max_names = 14
	for t in tiers:
		var col: Color = t["color"]
		var panel := _panel(Color(col, 0.12), col)
		panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
		var box := VBoxContainer.new()
		box.add_theme_constant_override("separation", int(6 * s))
		panel.add_child(box)
		var head := HBoxContainer.new()
		var tl := _label(str(t["name"]).to_upper(), 44, col, "title")
		tl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		head.add_child(tl)
		head.add_child(_label(str(t["drivers"].size()), 44, TEXT, "title"))
		box.add_child(head)
		var names: Array = t["drivers"]
		for i in mini(max_names, names.size()):
			var l := _label(str(names[i]), 30, TEXT, "regular")
			l.clip_text = true
			l.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
			var bits := PackedStringArray()
			for k in spec.get("columns", []):
				var v := str((t.get("info", [])[i] as Dictionary).get(k, "")) if i < (t.get("info", []) as Array).size() else ""
				if v != "":
					bits.append(v)
			if bits.is_empty():
				box.add_child(l)
			else:   # figures picked under Customise, beside the name
				var line := HBoxContainer.new()
				l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
				line.add_child(l)
				line.add_child(_label(" · ".join(bits), 22, MUTED, "regular"))
				box.add_child(line)
		if names.size() > max_names:
			box.add_child(_label("+ %d more" % (names.size() - max_names), 26, MUTED, "regular"))
		grid.add_child(panel)
	if str(spec.get("rounds_note", "")) != "":
		body.add_child(_label(str(spec["rounds_note"]), 24, MUTED, "regular"))


# ---------- driver card ----------
# spec: "name", "ranks": [{"cls", "name", "color"}], "stats": [[label, value]], "grades": [{"name", "grade"}],
# "strong": [courses], "weak": [courses], "wet": String
func _build_driver(body: VBoxContainer) -> void:
	var top := HBoxContainer.new()
	top.add_theme_constant_override("separation", int(16 * s))
	for rk in spec.get("ranks", []):
		var col: Color = rk["color"]
		var badge := _panel(Color(col, 0.2), col)
		badge.add_child(_label("%s  %s" % [LeagueSettings.label(str(rk["cls"])), str(rk["name"]).to_upper()], 30, col, "title"))
		top.add_child(badge)
	body.add_child(top)
	var cols: BoxContainer = HBoxContainer.new() if landscape else VBoxContainer.new()
	cols.add_theme_constant_override("separation", int(26 * s))
	cols.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.add_child(cols)
	# key numbers
	var stats := GridContainer.new()
	stats.columns = 3
	stats.add_theme_constant_override("h_separation", int(16 * s))
	stats.add_theme_constant_override("v_separation", int(16 * s))
	stats.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	for st in _picked_stats():
		var p := _panel(PANEL, Color(0, 0, 0, 0))
		p.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var v := VBoxContainer.new()
		v.add_theme_constant_override("separation", 0)
		v.add_child(_label(str(st[1]), 52, TEXT, "title"))
		v.add_child(_label(str(st[0]).to_upper(), 22, MUTED, "bold", 2))
		p.add_child(v)
		stats.add_child(p)
	cols.add_child(stats)
	cols.add_child(_grades_panel(spec.get("grades", []), str(spec.get("grade_class", ""))))
	var notes := PackedStringArray()
	if not spec.get("strong", []).is_empty():
		notes.append("Strong at: " + ", ".join(PackedStringArray(spec["strong"])))
	if not spec.get("weak", []).is_empty():
		notes.append("Weaker at: " + ", ".join(PackedStringArray(spec["weak"])))
	if str(spec.get("wet", "")) != "":
		notes.append("In the wet: " + str(spec["wet"]))
	for n in notes:
		var l := _label(n, 28, TEXT, "regular")
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		body.add_child(l)


# The number tiles: the usual six, or the ones picked under Customise.
func _picked_stats() -> Array:
	var pool: Dictionary = spec.get("stat_pool", {})
	if not spec.has("columns") or pool.is_empty():
		return spec.get("stats", [])
	return (spec["columns"] as Array).filter(func(k): return pool.has(k)).map(func(k): return [pool[k]["label"], pool[k]["value"]])


# Driver grades: five pips each, coloured like the app's.
func _grades_panel(grades: Array, cls: String) -> Control:
	var gp := _panel(PANEL, Color(0, 0, 0, 0))
	gp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var gbox := VBoxContainer.new()
	gbox.add_theme_constant_override("separation", int(8 * s))
	gp.add_child(gbox)
	gbox.add_child(_label("GRADES  %s" % LeagueSettings.label(cls), 26, HEAD.lightened(0.15), "bold", 2))
	for g in grades:
		var row := HBoxContainer.new()
		var gl := _label(str(g["name"]), 30, TEXT, "regular")
		gl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(gl)
		var grade := int(g["grade"])
		for k in 5:
			var pip := ColorRect.new()
			pip.custom_minimum_size = Vector2(34, 18) * s
			pip.size_flags_vertical = Control.SIZE_SHRINK_CENTER
			pip.color = UiTheme.driver_grade_color(grade) if k < grade else PANEL_2
			row.add_child(pip)
		gbox.add_child(row)
	return gp


# ---------- track ----------
# spec: "map": the telemetry profile (or {} without one), "facts": [[label, value]], "grades":
# [{"name", "grade"}], "watch": [names], "winners": [[season label, name]], "notes": String,
# "grade_class": class shown
func _build_track(body: VBoxContainer) -> void:
	var has_map: bool = not spec.get("map", {}).is_empty()
	# portrait: map with the numbers beside it, then grades, drivers and notes below.
	# landscape: the map on the left at full height, everything else in a column on the right.
	var main: BoxContainer = HBoxContainer.new()
	main.add_theme_constant_override("separation", int(24 * s))
	main.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.add_child(main)
	var side := VBoxContainer.new()     # landscape: the right column; portrait: below the map row
	side.add_theme_constant_override("separation", int(16 * s))
	if has_map:
		var map_panel := _panel(PANEL, Color(0, 0, 0, 0))
		map_panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		map_panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
		map_panel.size_flags_stretch_ratio = 1.15 if landscape else 1.0
		var m := BrandMap.new()
		m.profile = spec["map"]
		m.accent = accent
		m.dark = BG
		m.scale_px = s
		m.show_corners = bool(spec.get("corner_numbers", false))
		m.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		m.size_flags_vertical = Control.SIZE_EXPAND_FILL
		m.custom_minimum_size = Vector2(260, 260) * s
		map_panel.add_child(m)
		main.add_child(map_panel)
	var facts := GridContainer.new()
	facts.add_theme_constant_override("h_separation", int(12 * s))
	facts.add_theme_constant_override("v_separation", int(12 * s))
	facts.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	if landscape:
		facts.columns = 3
		side.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		main.add_child(side)
		side.add_child(facts)
	elif has_map:
		facts.columns = 1
		facts.size_flags_horizontal = Control.SIZE_FILL
		facts.custom_minimum_size = Vector2(240, 0) * s
		main.add_child(facts)
		main.size_flags_vertical = Control.SIZE_EXPAND_FILL
		body.add_child(side)
	else:
		facts.columns = 3
		main.add_child(facts)
		main.size_flags_vertical = Control.SIZE_FILL
		body.add_child(side)
	var fact_list: Array = spec.get("facts", [])
	for f in fact_list:
		var p := _panel(PANEL, Color(0, 0, 0, 0))
		p.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var v := VBoxContainer.new()
		v.add_theme_constant_override("separation", 0)
		v.add_child(_label(str(f[1]), 38, TEXT, "title"))
		v.add_child(_label(str(f[0]).to_upper(), 18, MUTED, "bold", 2))
		p.add_child(v)
		facts.add_child(p)

	# one row per class: race lap, laps, stops
	var crows: Array = spec.get("class_rows", [])
	if not crows.is_empty():
		var cp := _panel(PANEL, Color(0, 0, 0, 0))
		var cg := GridContainer.new()
		var ncol := 4 if spec.get("show_stops", true) else 3   # no stops column when the series has none
		cg.columns = ncol
		cg.add_theme_constant_override("h_separation", int(20 * s))
		cg.add_theme_constant_override("v_separation", int(2 * s))
		cp.add_child(cg)
		var heads := ["CLASS", "RACE LAP", "LAPS", "STOPS"]
		for k in ncol:
			var hl := _label(heads[k], 20, MUTED, "bold", 2, 0.0, HORIZONTAL_ALIGNMENT_LEFT if k == 0 else HORIZONTAL_ALIGNMENT_RIGHT)
			if k == 0:
				hl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			cg.add_child(hl)
		for r in crows:
			for k in ncol:
				var l := _label(str(r[k]), 32 if k > 0 else 30, HEAD.lightened(0.25) if k == 0 else TEXT, "title" if k > 0 else "bold", 0,
					0.0 if k == 0 else 110.0, HORIZONTAL_ALIGNMENT_LEFT if k == 0 else HORIZONTAL_ALIGNMENT_RIGHT)
				cg.add_child(l)
		side.add_child(cp)

	# grades in two columns: name and five pips in the series colour
	var grades: Array = spec.get("grades", [])
	if not grades.is_empty():
		var gp := _panel(PANEL, Color(0, 0, 0, 0))
		var gbox := VBoxContainer.new()
		gbox.add_theme_constant_override("separation", int(4 * s))
		gp.add_child(gbox)
		# with two classes every pip is split: top half the first (faster) class in the series
		# colour, bottom half the second in the secondary colour; a key in the heading
		var gcls: Array = spec.get("grade_classes", [])
		var split := gcls.size() >= 2
		var n_split := mini(gcls.size(), 3)   # two or three classes: each pip in halves or thirds
		var cols := [accent, secondary, third]
		var head := HBoxContainer.new()
		head.add_theme_constant_override("separation", int(14 * s))
		head.add_child(_label("TRACK GRADES" if split else "TRACK GRADES  %s" % LeagueSettings.label(str(spec.get("grade_class", ""))), 22, HEAD.lightened(0.15), "bold", 2))
		if split:
			for k in n_split:
				var key := ColorRect.new()
				key.color = cols[k]
				key.custom_minimum_size = Vector2(22, 7) * s
				key.size_flags_vertical = Control.SIZE_SHRINK_CENTER
				head.add_child(key)
				head.add_child(_label(str(gcls[k]), 22, cols[k], "bold"))
		gbox.add_child(head)
		var grid := GridContainer.new()
		grid.columns = 2
		grid.add_theme_constant_override("h_separation", int(34 * s))
		grid.add_theme_constant_override("v_separation", int(2 * s))
		gbox.add_child(grid)
		for g in grades:
			var row := HBoxContainer.new()
			row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			row.add_child(_fit(_label(str(g["name"]), 24, TEXT, "regular")))
			for k in 5:
				var hatch: Array = g.get("est_by_class", [false, false, false])
				if split:
					var by: Array = g.get("by_class", [g["grade"], 0])
					var pip2 := VBoxContainer.new()
					pip2.add_theme_constant_override("separation", int(2 * s))
					pip2.size_flags_vertical = Control.SIZE_SHRINK_CENTER
					var ph := 7.0 if n_split == 2 else 4.0
					for half in n_split:
						var on := half < by.size() and k < int(by[half])
						pip2.add_child(_pip(Vector2(22, ph) * s, cols[half] if on else PANEL_2, on and half < hatch.size() and bool(hatch[half])))
					row.add_child(pip2)
				else:
					var pip := _pip(Vector2(22, 14) * s, accent if k < int(g["grade"]) else PANEL_2, k < int(g["grade"]) and bool(hatch[0]))
					pip.size_flags_vertical = Control.SIZE_SHRINK_CENTER
					row.add_child(pip)
			grid.add_child(row)
		var any_hatch := false
		for g in grades:
			for h in g.get("est_by_class", []):
				any_hatch = any_hatch or bool(h)
		if any_hatch:
			var hk := HBoxContainer.new()
			hk.add_theme_constant_override("separation", int(8 * s))
			var sample := _pip(Vector2(22, 12) * s, MUTED, true)
			sample.size_flags_vertical = Control.SIZE_SHRINK_CENTER
			hk.add_child(sample)
			hk.add_child(_label("Hatched: from training races or estimated (no league race of that class here yet)", 18, MUTED, "regular"))
			gbox.add_child(hk)
		if str(spec.get("grade_note", "")) != "":
			var gn := _label(str(spec["grade_note"]), 18, MUTED, "regular")
			gn.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			gn.custom_minimum_size = Vector2(1, 0)
			gbox.add_child(gn)
		side.add_child(gp)

	# who to watch and who won here
	var watch: Array = spec.get("watch", [])
	var winners: Array = spec.get("winners", [])
	if not watch.is_empty() or not winners.is_empty():
		var bottom := HBoxContainer.new()
		bottom.add_theme_constant_override("separation", int(16 * s))
		side.add_child(bottom)
		for part in [[str(spec.get("watch_title", "DRIVERS TO WATCH")), watch], ["PAST WINNERS", winners]]:
			var items: Array = part[1]
			if items.is_empty():
				continue
			var p := _panel(PANEL, Color(0, 0, 0, 0))
			p.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			var v := VBoxContainer.new()
			v.add_theme_constant_override("separation", 0)
			p.add_child(v)
			v.add_child(_label(str(part[0]), 22, accent, "bold", 2))
			for it in items:
				if it is Array:   # [season and class, winner] or [class, driver]
					var r := HBoxContainer.new()
					r.add_theme_constant_override("separation", int(10 * s))
					r.add_child(_label(str(it[0]), 20, MUTED, "regular", 0, 110))
					r.add_child(_fit(_label(str(it[1]), 26, TEXT, "bold")))
					v.add_child(r)
				else:
					v.add_child(_fit(_label(str(it), 26, TEXT, "bold")))
			bottom.add_child(p)

	var notes := str(spec.get("notes", "")).strip_edges()
	if notes != "":
		var np := _panel(Color(accent, 0.14), accent)
		var nl := _label(notes, 26, TEXT, "bold")
		nl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		nl.custom_minimum_size = Vector2(1, 0)
		np.add_child(nl)
		side.add_child(np)


# The circuit as on the broadcast slides: a white line with a dark edge, corner numbers in small
# accent badges and the start/finish line, fitted into the box (north up, as in the profile).
class BrandMap extends Control:
	var dark := Color("120d1d")   # the image background (the outer card's BG)
	var profile := {}
	var accent := Color.WHITE
	var scale_px := 1.0
	var show_corners := false

	func _draw() -> void:
		var pts: Array = profile.get("map", {}).get("pts", [])
		if pts.size() < 2:
			return
		var lo := Vector2(INF, INF)
		var hi := Vector2(-INF, -INF)
		for p in pts:
			lo = Vector2(minf(lo.x, p[0]), minf(lo.y, p[1]))
			hi = Vector2(maxf(hi.x, p[0]), maxf(hi.y, p[1]))
		var margin := 30.0 * scale_px
		var avail := size - Vector2(margin, margin) * 2.0
		var k := minf(avail.x / maxf(hi.x - lo.x, 1.0), avail.y / maxf(hi.y - lo.y, 1.0))
		var origin := Vector2(margin, margin) + (avail - (hi - lo) * k) * 0.5
		var poly := PackedVector2Array()
		for p in pts:
			poly.append(origin + Vector2((p[0] - lo.x) * k, (hi.y - p[1]) * k))
		if poly[0].distance_to(poly[poly.size() - 1]) < 60.0 * scale_px:
			poly.append(poly[0])   # close the loop
		draw_polyline(poly, Color(0, 0, 0, 0.45), 16.0 * scale_px, true)
		draw_polyline(poly, Color.WHITE, 8.0 * scale_px, true)
		var step := int(profile["map"].get("step", 10))
		var font := ThemeDB.fallback_font
		var fs := int(20 * scale_px)
		var r := 15.0 * scale_px
		var centre := origin + (hi - lo) * k * 0.5
		var placed := []
		for c in (profile.get("corners", []) if show_corners else []):
			var at := clampi(int(int(c["apex"]) / float(step)), 0, poly.size() - 1)
			# badge pushed off the line, away from the middle of the track, so it does not hide it
			var out := (poly[at] - centre).normalized()
			var pos := poly[at] + out * 24.0 * scale_px
			# corners close together (a chicane): move the badge further out until it is clear
			for tries in 4:
				var clear := true
				for q in placed:
					if pos.distance_to(q) < r * 2.1:
						clear = false
				if clear:
					break
				pos += out * r * 1.6
			placed.append(pos)
			draw_circle(pos, r, accent)
			var txt := str(int(c["n"]))
			var w := font.get_string_size(txt, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
			draw_string(font, pos + Vector2(-w * 0.5, fs * 0.35), txt, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, dark)
		# start / finish: a short chequered bar across the line
		if poly.size() > 2:
			var d := (poly[1] - poly[0]).normalized()
			var n := Vector2(-d.y, d.x)
			for j in 4:
				var a := poly[0] + n * (-12.0 + j * 6.0) * scale_px
				draw_line(a, a + n * 6.0 * scale_px, Color.BLACK if j % 2 == 0 else Color.WHITE, 8.0 * scale_px)


# A grade pip: solid, or hatched (diagonal stripes on a dim fill) for an estimate.
func _pip(box: Vector2, color: Color, hatched: bool) -> Control:
	if not hatched:
		var r := ColorRect.new()
		r.custom_minimum_size = box
		r.color = color
		return r
	var h := Hatch.new()
	h.custom_minimum_size = box
	h.color = color
	h.line_w = maxf(1.5, 2.0 * s)
	return h


class Hatch extends Control:
	var color := Color.WHITE
	var line_w := 2.0

	func _draw() -> void:
		draw_rect(Rect2(Vector2.ZERO, size), Color(color, 0.22))
		var step := line_w * 2.6
		var x := -size.y
		while x < size.x:
			# a 45-degree stripe from (x, h) to (x + h, 0), clipped to the box
			var a := Vector2(x, size.y)
			var b := Vector2(x + size.y, 0.0)
			if a.x < 0.0:
				a = Vector2(0.0, size.y + a.x)
			if b.x > size.x:
				b = Vector2(size.x, size.y - (size.x - x))
			draw_line(a, b, color, line_w, true)
			x += step


# ---------- building blocks ----------
func _font(kind: String) -> Font:
	if _fonts.has(kind):
		return _fonts[kind]
	var custom = spec.get("brand", {}).get("title_font", null)
	if kind == "title" and custom is Font:
		_fonts[kind] = custom
		return custom
	var f := SystemFont.new()
	f.font_names = PackedStringArray(TITLE_FONTS if kind == "title" else FONT_NAMES)
	f.font_weight = {"title": 800, "bold": 650, "regular": 400}[kind]
	_fonts[kind] = f
	return f


func _label(text: String, size_px: float, color: Color, kind: String, spacing := 0, width := 0.0,
		align := HORIZONTAL_ALIGNMENT_LEFT) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_override("font", _font(kind))
	l.add_theme_font_size_override("font_size", int(size_px * s))
	l.add_theme_color_override("font_color", color)
	l.horizontal_alignment = align
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	if width > 0.0:
		l.custom_minimum_size = Vector2(width * s, 0)
	return l


# A table's header row, inset like the rows under it (a _panel's content margins), so every
# heading sits over its column.
func _head_row(h: Control) -> MarginContainer:
	var m := MarginContainer.new()
	m.add_theme_constant_override("margin_left", int(22 * s))
	m.add_theme_constant_override("margin_right", int(22 * s))
	m.add_theme_constant_override("margin_top", 0)
	m.add_theme_constant_override("margin_bottom", 0)
	m.add_child(h)
	return m


func _panel(fill: Color, edge: Color) -> PanelContainer:
	var p := PanelContainer.new()
	var sb := StyleBoxFlat.new()
	if photo:   # over a photo: the panel colour mixed in solid, then a little see-through
		var solid := PANEL.lerp(Color(fill, 1.0), fill.a) if fill.a < 1.0 else fill
		fill = Color(solid, 0.84)
	sb.bg_color = fill
	sb.set_corner_radius_all(int(10 * s))
	sb.content_margin_left = 22 * s
	sb.content_margin_right = 22 * s
	sb.content_margin_top = 8 * s
	sb.content_margin_bottom = 8 * s
	if edge.a > 0.0:
		sb.border_width_left = int(8 * s)
		sb.border_color = edge
	p.add_theme_stylebox_override("panel", sb)
	return p


func _vertical_gradient(top: Color, bottom: Color) -> Texture2D:
	var g := Gradient.new()
	g.set_color(0, top)
	g.set_color(1, bottom)
	g.add_point(0.55, bottom)
	var t := GradientTexture2D.new()
	t.gradient = g
	t.fill_from = Vector2(0, 0)
	t.fill_to = Vector2(0, 1)
	t.width = 8
	t.height = 256
	return t


func _glow_texture() -> Texture2D:
	var g := Gradient.new()
	g.set_color(0, Color(1, 1, 1, 1))
	g.set_color(1, Color(1, 1, 1, 0))
	var t := GradientTexture2D.new()
	t.gradient = g
	t.fill = GradientTexture2D.FILL_RADIAL
	t.fill_from = Vector2(0.5, 0.5)
	t.fill_to = Vector2(1.0, 0.5)
	t.width = 256
	t.height = 256
	return t
