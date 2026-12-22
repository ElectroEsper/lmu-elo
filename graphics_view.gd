class_name GraphicsView
extends HBoxContainer
## "Graphics" screen: images for social media and the stream (graphic_card.gd), previewed here and
## saved as PNG in Documents/Grid Ledger/Graphics. League name, colour and logo: Settings > Graphics.
## The background photo (it changes from race to race) is chosen here and remembered in
## ui.cfg in the data folder, not in the league settings. Driver cards can also be saved in one go for every
## driver of a class (in a series and season).

signal notice(text: String)

# the graphics as listed in the Image menu: grouped by when they are used, A-Z within a group
const KINDS := [["forecast", "Event predictions", "Race weekend"], ["recap", "Race recap", "Race weekend"],
	["result", "Race result", "Race weekend"], ["grid", "Starting grid", "Race weekend"],
	["standings", "Championship standings", "Season"], ["rounds", "Round by round", "Season"], ["season_recap", "Season recap", "Season"],
	["season", "Season scenarios", "Season"], ["team_season", "Team scenarios", "Season"], ["teams", "Team standings", "Season"],
	["driver", "Driver card", "Drivers"], ["ranks", "Driver ranks", "Drivers"], ["h2h", "Head to head", "Drivers"], ["story", "Season story", "Drivers"],
	["cars", "Car balance", "Tracks & cars"], ["track", "Track card", "Tracks & cars"]]
const FORMATS := [["Instagram post (1080 x 1350)", Vector2i(1080, 1350)], ["Instagram story (1080 x 1920)", Vector2i(1080, 1920)],
	["Stream (1920 x 1080)", Vector2i(1920, 1080)], ["Stream overlay (see-through)", Vector2i(1920, 1080)]]
const OVERLAY_FORMAT := 3   # drawn on nothing, for OBS (overlay_pack.gd)
var UI_CFG: String:
	get: return AppPaths.file("ui.cfg")

var shell: Node   # the main screen: the Predict screen's current forecast lives there

var kind_pick := OptionButton.new()
var format_pick := OptionButton.new()
var source_label := Label.new()
var source_pick := OptionButton.new()   # forecast / season / class / driver, depending on the kind
var champ_label := Label.new()
var champ_pick := OptionButton.new()
var fc_label := Label.new()
var vs_label := Label.new()
var vs_pick := OptionButton.new()       # head to head: the second driver
var fc_pick := OptionButton.new()       # race recap: the forecast its surprise and forecast line use    # standings: which championship of the season; driver card: which class
var builder := GraphicBuilder.new()      # a custom graphic's name and blocks
var customise := GraphicCustomise.new()  # texts, sections, columns and presets of the kind shown
var corners_check := CheckBox.new()     # track card: show the detected corner numbers on the map
var oneoff_ticks := HFlowContainer.new()  # track card, one-off event: the classes taking part
var rain_check := CheckBox.new()        # event predictions, mixed weather: mark what rain changes
var watch_label := Label.new()
var watch_pick := OptionButton.new()    # track card: drivers to watch from history or a forecast
var minutes_label := Label.new()
var minutes_spin := SpinBox.new()       # track card: race length
var notes_label := Label.new()
var notes_edit := TextEdit.new()        # track card: your own notes, kept per track
var save_btn := Button.new()
var info := Label.new()
var bg_path := LineEdit.new()           # shows the background photo's file name
var _bg_file := ""                      # its full path ("" = the plain league background)
var bg_dialog := FileDialog.new()
var tint_slider := HSlider.new()
var _bg_cache := {}                     # path -> Texture2D
var _logo_cache := {}      # logo path -> texture (null: unreadable)
var _logo_warned := false  # the missing-logo notice, once per session
var _font_cache := {}                   # path -> Font (or null when the file cannot be read)
var page_label := Label.new()
var _recap_cache := {}   # season recap, by season, championship and revisions
var page_pick := OptionButton.new()     # standings on the stream size: which page of 10 to preview
var batch_pages := CheckBox.new()
var page_ticks := HFlowContainer.new()   # season recap: a tick per page, the ones Save writes       # on: Save writes every page, each marked "page x of y"
const STREAM_PER_PAGE := 10
var story_btn := Button.new()           # season story: every driver of the championship at once
var _story_cache := {}                   # season story: the season recap it takes its awards from
var batch_box := VBoxContainer.new()    # driver cards for a whole class
var batch_series := OptionButton.new()
var batch_class := OptionButton.new()
var batch_season := OptionButton.new()
var batch_btn := Button.new()
var _batch_running := false
var viewport := SubViewport.new()
var card := GraphicCard.new()
var preview := TextureRect.new()
var backdrop := Backdrop.new()


# The preview's background for overlays: where the picture is, and where Broadcast Control draws.
class Backdrop extends Control:
	func _draw() -> void:
		var k := minf(size.x / 1920.0, size.y / 1080.0)
		var at := (size - Vector2(1920, 1080) * k) / 2.0
		draw_rect(Rect2(at, Vector2(1920, 1080) * k), Color("56635c"))
		draw_colored_polygon(PackedVector2Array([at + Vector2(700, 1080) * k, at + Vector2(1500, 1080) * k, at + Vector2(1180, 420) * k, at + Vector2(1060, 420) * k]), Color("6d7276"))
		draw_rect(Rect2(at, Vector2(1920, 420) * k), Color("8fa3b5"))
		var font := get_theme_default_font()
		for g in [[GraphicCard.TOWER, "Broadcast Control: tower"], [GraphicCard.BATTLE, "Broadcast Control: battle box"]]:
			var r := Rect2(at + g[0].position * k, g[0].size * k)
			draw_rect(r, Color(0, 0, 0, 0.35))
			draw_rect(r, Color(1, 1, 1, 0.7), false, 1.0)
			draw_string(font, r.position + Vector2(8, 20), g[1], HORIZONTAL_ALIGNMENT_LEFT, r.size.x - 12, 12, Color(1, 1, 1, 0.85))

	func _notification(what: int) -> void:
		if what == NOTIFICATION_RESIZED:
			queue_redraw()




func _ready() -> void:
	add_theme_constant_override("separation", 20)
	var left_scroll := ScrollContainer.new()
	left_scroll.custom_minimum_size = Vector2(330, 0)
	left_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	add_child(left_scroll)
	var left := VBoxContainer.new()
	left.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	left.add_theme_constant_override("separation", 10)
	left_scroll.add_child(left)
	_fill_kinds()
	kind_pick.select(kind_index("standings"))   # the first item would be a group title
	for f in FORMATS:
		format_pick.add_item(f[0])
	for pair in [["Image", kind_pick], ["Size", format_pick], [source_label, source_pick], [champ_label, champ_pick], [fc_label, fc_pick], [vs_label, vs_pick]]:
		var l: Label = pair[0] if pair[0] is Label else Ui.muted(str(pair[0]))
		l.theme_type_variation = "Muted"
		left.add_child(l)
		var c: Control = pair[1]
		c.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		if c is OptionButton:
			(c as OptionButton).clip_text = true
		left.add_child(c)
		if c == champ_pick:   # one-off track card: the classes taking part, under the series
			oneoff_ticks.add_theme_constant_override("h_separation", 10)
			left.add_child(oneoff_ticks)
		if c == kind_pick:
			left.add_child(Ui.row([_new_menu(), Ui.btn("Arrange list...", _arrange),
				Ui.btn("Import...", builder.pick_import)]))
	builder.season_now = _season_now
	builder.courses = _track_courses
	builder.changed.connect(_render)
	builder.name_changed.connect(_fill_kinds)
	builder.added.connect(func(id: String):
		_fill_kinds()
		open_kind("custom:" + id))
	builder.overlay_changed.connect(_match_format)
	builder.duplicated.connect(func(id: String):
		_fill_kinds()
		open_kind("custom:" + id))
	builder.removed.connect(func(_id):
		_fill_kinds()
		open_kind("standings"))
	left.add_child(builder)
	customise.open(_kind())
	customise.changed.connect(_render)
	customise.convert.connect(_convert)
	left.add_child(customise)
	for part in [builder, customise]:
		part.notice.connect(func(t: String): notice.emit(t))
	visibility_changed.connect(_flush_edits)
	minutes_label.text = "Race length"
	minutes_label.theme_type_variation = "Muted"
	left.add_child(minutes_label)
	minutes_spin.min_value = 5
	minutes_spin.max_value = 1440
	minutes_spin.step = 1
	minutes_spin.suffix = "min"
	minutes_spin.tooltip_text = "Sets the laps and pit stops on the card. Starts at the length of the series' last race here."
	minutes_spin.value_changed.connect(func(_v): _render())
	left.add_child(minutes_spin)
	corners_check.text = "Corner numbers on the map"
	corners_check.tooltip_text = "The numbers come from the telemetry (each braking corner), not the official turn numbers, and can be off on some tracks."
	corners_check.toggled.connect(func(on: bool):
		_save_ui("corner_numbers", on)
		_render())
	left.add_child(corners_check)
	rain_check.text = "Show what rain changes"
	rain_check.tooltip_text = "Mixed-weather forecasts: mark the numbers that get better or worse for a driver when it rains (how: Customise > If it rains)."
	rain_check.button_pressed = true
	rain_check.toggled.connect(func(on: bool):
		_save_ui("rain_strip", on)
		_render())
	left.add_child(rain_check)
	watch_label.text = "Drivers to watch"
	watch_label.theme_type_variation = "Muted"
	left.add_child(watch_label)
	watch_pick.clip_text = true
	watch_pick.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	watch_pick.tooltip_text = "Track history: drivers with this track as a strong spot. A forecast: its favourites, the two most likely winners of each class."
	watch_pick.item_selected.connect(func(_i): _render())
	left.add_child(watch_pick)
	notes_label.text = "Notes on the card (kept for this track)"
	notes_label.theme_type_variation = "Muted"
	left.add_child(notes_label)
	notes_edit.placeholder_text = "e.g. Overtaking zones: T1, T5, T11\nHard corners: T6, Corkscrew"
	notes_edit.custom_minimum_size = Vector2(0, 90)
	notes_edit.wrap_mode = TextEdit.LINE_WRAPPING_BOUNDARY
	notes_edit.text_changed.connect(func():
		if _kind() == "track" and source_pick.selected >= 0:
			_save_ui_section("track_notes", source_pick.get_item_text(source_pick.selected), notes_edit.text)
		_render())
	left.add_child(notes_edit)

	# background photo: usually a shot of this race's track or cars
	left.add_child(Ui.muted("Background photo"))
	var bg_row := HBoxContainer.new()
	bg_path.placeholder_text = "none (league colours)"
	bg_path.editable = false
	bg_path.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bg_path.tooltip_text = "A photo shown behind everything, under the league purple. Remembered until you change it."
	bg_row.add_child(bg_path)
	bg_row.add_child(Ui.btn("Choose...", func(): bg_dialog.popup_centered_ratio(0.6)))
	bg_row.add_child(Ui.btn("Clear", func(): _set_background("")))
	left.add_child(bg_row)
	var tint_row := HBoxContainer.new()
	tint_row.add_child(Ui.muted("Purple tint"))
	tint_slider.min_value = 0.3
	tint_slider.max_value = 0.95
	tint_slider.step = 0.05
	tint_slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	tint_slider.tooltip_text = "How strongly the photo is covered by the league purple: more tint, easier to read."
	tint_row.add_child(tint_slider)
	left.add_child(tint_row)
	bg_dialog.file_mode = FileDialog.FILE_MODE_OPEN_FILE
	bg_dialog.access = FileDialog.ACCESS_FILESYSTEM
	bg_dialog.filters = PackedStringArray(["*.png, *.jpg, *.jpeg, *.webp ; Images"])
	bg_dialog.use_native_dialog = true
	bg_dialog.file_selected.connect(func(p: String): _set_background(p))
	add_child(bg_dialog)
	var cfg := ConfigFile.new()
	cfg.load(UI_CFG)
	_show_bg_name(str(cfg.get_value("graphics", "background", "")))
	tint_slider.value = float(cfg.get_value("graphics", "tint", 0.7))
	corners_check.set_pressed_no_signal(bool(cfg.get_value("graphics", "corner_numbers", false)))
	rain_check.set_pressed_no_signal(bool(cfg.get_value("graphics", "rain_strip", true)))
	tint_slider.value_changed.connect(func(v: float):
		_save_ui("tint", v)
		_render())
	page_label.text = "Page"
	page_label.theme_type_variation = "Muted"
	left.add_child(page_label)
	page_pick.tooltip_text = "The stream size shows the whole field, 10 drivers a page. Save PNG saves every page."
	page_pick.item_selected.connect(func(_i): _render())
	left.add_child(page_pick)
	batch_pages.text = "Batch save"
	batch_pages.button_pressed = true
	batch_pages.tooltip_text = "On: Save PNG saves every page, each marked \"page x of y\".\nOff: it saves only the page shown, without the page mark."
	batch_pages.toggled.connect(func(_on): _render())
	left.add_child(batch_pages)
	# season recap and season scenarios: which pages Save writes (a tick per page, see _sync_page_ticks)
	page_ticks.add_theme_constant_override("h_separation", 10)
	left.add_child(page_ticks)
	save_btn.text = "Save PNG"
	save_btn.theme_type_variation = "AccentButton"
	save_btn.pressed.connect(_save)
	left.add_child(save_btn)
	story_btn.text = "Save every driver's story"
	story_btn.tooltip_text = "One image per driver of this championship, in the size chosen above, in one folder."
	story_btn.pressed.connect(_save_stories)
	left.add_child(story_btn)
	# all driver cards of a class at once
	batch_box.add_theme_constant_override("separation", 6)
	var bh := Label.new()
	bh.text = "ALL DRIVER CARDS OF A CLASS"
	bh.theme_type_variation = "SectionLabel"
	batch_box.add_child(HSeparator.new())
	batch_box.add_child(bh)
	for pair in [["Series", batch_series], ["Class", batch_class], ["Season", batch_season]]:
		batch_box.add_child(Ui.muted(str(pair[0])))
		var ob: OptionButton = pair[1]
		ob.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		ob.clip_text = true
		ob.item_selected.connect(func(_i): _update_batch_count())
		batch_box.add_child(ob)
	batch_btn.pressed.connect(_save_batch)
	batch_box.add_child(batch_btn)
	var bn := Ui.muted("Each driver who raced that class in the series and season gets a card (with their grades and ratings in that class), saved in one folder, in the size chosen above.")
	bn.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	batch_box.add_child(bn)
	left.add_child(batch_box)

	info.theme_type_variation = "Muted"
	info.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	info.text = "League name, colour and logo: Settings > Look."
	left.add_child(info)
	var open_dir := Button.new()
	open_dir.text = "Open Graphics folder"
	open_dir.tooltip_text = "Images are saved in " + _out_dir()
	open_dir.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	open_dir.pressed.connect(func():
		DirAccess.make_dir_recursive_absolute(_out_dir())
		OS.shell_open(_out_dir()))
	left.add_child(open_dir)

	kind_pick.item_selected.connect(func(_i):
		builder.open(_kind())
		customise.open(_kind())
		_match_format()
		_fill_sources()
		_render())
	format_pick.item_selected.connect(func(_i): _render())
	source_pick.item_selected.connect(func(_i):
		_fill_champs()
		if _kind().begins_with("custom:"):
			builder.season_changed()
		_render())
	champ_pick.item_selected.connect(func(_i):
		_fill_oneoff_ticks()
		if _kind() == "track":
			_default_minutes()
		if _kind() == "story":
			_fill_story_drivers()
		if _kind() == "h2h":
			_fill_duel()
		_render())
	fc_label.text = "Forecast to judge it on"
	fc_pick.tooltip_text = "The forecast the biggest surprise and the forecast line come from.\nAutomatic: the forecast saved for this race (surprise from the ratings).\nNone: the ratings only, no forecast line.\nA saved forecast: its expected places and favourite."
	fc_pick.item_selected.connect(func(_i): _render())
	vs_label.text = "Against"
	vs_pick.item_selected.connect(func(_i): _render())

	# the image is drawn off screen at full size; the preview shows it scaled to fit
	viewport.disable_3d = true
	viewport.transparent_bg = false
	viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	viewport.add_child(card)
	add_child(viewport)
	preview.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	preview.size_flags_vertical = Control.SIZE_EXPAND_FILL
	preview.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	preview.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	preview.texture = viewport.get_texture()
	preview.gui_input.connect(_preview_input)
	# behind a see-through image: a stand-in for the race picture, with Broadcast Control's boxes
	var stage := Control.new()
	stage.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	stage.size_flags_vertical = Control.SIZE_EXPAND_FILL
	add_child(stage)
	var mix := CanvasItemMaterial.new()   # a see-through viewport holds colours already multiplied by their alpha
	mix.blend_mode = CanvasItemMaterial.BLEND_MODE_PREMULT_ALPHA
	preview.material = mix
	for c in [backdrop, preview]:
		c.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		stage.add_child(c)


func refresh() -> void:
	_fill_sources()
	_render()


# ---------- pickers ----------
func _kind() -> String:
	if kind_pick.selected < 0 or kind_pick.get_item_metadata(kind_pick.selected) == null:
		return KINDS[0][0]
	return str(kind_pick.get_item_metadata(kind_pick.selected))


# The Image menu's entry for a kind of graphic (the menu has group titles between them).
func kind_index(kind: String) -> int:
	for i in kind_pick.item_count:
		if not kind_pick.is_item_separator(i) and str(kind_pick.get_item_metadata(i)) == kind:
			return i
	return -1


# Shows a kind of graphic (Predict's "Make the graphic").
func open_kind(kind: String) -> void:
	var i := kind_index(kind)
	if i >= 0:
		kind_pick.select(i)
		kind_pick.item_selected.emit(i)


# Shows a race's graphic ("result", "recap", "grid"), from the import summary.
func open_race(kind: String, file: String) -> void:
	open_kind(kind)
	for i in source_pick.item_count:
		if str(source_pick.get_item_metadata(i)) == file:
			source_pick.select(i)
			source_pick.item_selected.emit(i)
			return


func _fill_sources() -> void:
	var keep := source_pick.get_item_text(source_pick.selected) if source_pick.selected >= 0 else ""
	source_pick.clear()
	champ_label.visible = false
	champ_pick.visible = false
	fc_label.visible = _kind() in ["recap", "story", "h2h"]
	fc_pick.visible = _kind() in ["recap", "story", "h2h"]
	vs_label.visible = _kind() == "h2h"
	vs_pick.visible = _kind() == "h2h"
	story_btn.visible = _kind() == "story"
	fc_label.text = "Driver" if _kind() in ["story", "h2h"] else "Forecast to judge it on"
	if _kind() == "recap":
		_fill_recap_forecasts()
	if _kind().begins_with("custom:"):
		source_label.text = "Season"
		source_pick.add_item("All seasons")
		var seasons := Elo.seasons()
		for i in range(seasons.size() - 1, -1, -1):
			source_pick.add_item(str(seasons[i]))
		source_pick.select(1 if source_pick.item_count > 1 else 0)
		for i in source_pick.item_count:
			if source_pick.get_item_text(i) == keep:
				source_pick.select(i)
	match _kind():
		"forecast":
			source_label.text = "Forecast"
			source_pick.add_item("The forecast on the Predict screen")
			source_pick.set_item_metadata(0, -1)
			var groups := _saved_forecast_groups()
			for i in range(groups.size() - 1, -1, -1):   # newest first
				var g: Array = groups[i]
				var classes := PackedStringArray(g.map(func(fc): return LeagueSettings.label(str(fc["class"]))))
				source_pick.add_item("Saved %s: %s, %s" % [Time.get_datetime_string_from_unix_time(int(g[0]["made_at"])).replace("T", " ").left(16),
					", ".join(classes), str(g[0].get("course", ""))])
				source_pick.set_item_metadata(source_pick.item_count - 1, i)
		"standings", "season", "teams", "team_season", "season_recap", "story", "h2h", "rounds":
			source_label.text = "Season"
			for sea in _championship_seasons():
				source_pick.add_item(sea)
			champ_label.text = "Championship" if _kind() != "rounds" else "Series"
			champ_label.visible = true
			champ_pick.visible = true
		"recap", "result", "grid":
			source_label.text = "Race"
			for h in RaceGraphics.events("quali" if _kind() == "grid" else "race"):
				source_pick.add_item(RaceGraphics.event_label(h))
				source_pick.set_item_metadata(source_pick.item_count - 1, str(h["file"]))
			champ_label.text = "Classes"
			champ_label.visible = true
			champ_pick.visible = true
		"ranks":
			source_label.text = "Class"
			var classes := Ranks.all().keys()
			classes.sort()
			for c in classes:
				source_pick.add_item(LeagueSettings.label(str(c)))
				source_pick.set_item_metadata(source_pick.item_count - 1, c)
		"driver":
			source_label.text = "Driver"
			var names := Elo.known_names()
			names.sort_custom(func(a, b): return str(a).to_lower() < str(b).to_lower())
			for n in names:
				source_pick.add_item(str(n))
			champ_label.text = "Class"
			champ_label.visible = true
			champ_pick.visible = true
		"cars":
			source_label.text = "Class"
			for c in Profiles.classes():
				source_pick.add_item(LeagueSettings.label(str(c)))
				source_pick.set_item_metadata(source_pick.item_count - 1, c)
			champ_label.text = "Season"
			champ_label.visible = true
			champ_pick.visible = true
		"track":
			source_label.text = "Track"
			for c in _track_courses():
				source_pick.add_item(str(c))
			champ_label.text = "Series"
			champ_label.visible = true
			champ_pick.visible = true
	for i in source_pick.item_count:
		if source_pick.get_item_text(i) == keep:
			source_pick.select(i)
	_fill_champs()
	batch_box.visible = _kind() == "driver"
	notes_label.visible = _kind() == "track"
	minutes_label.visible = _kind() == "track"
	minutes_spin.visible = _kind() == "track"
	watch_label.visible = _kind() == "track"
	corners_check.visible = _kind() == "track"
	rain_check.visible = _kind() == "forecast"
	watch_pick.visible = _kind() == "track"
	notes_edit.visible = _kind() == "track"
	_fill_oneoff_ticks()
	_load_notes()
	if batch_box.visible:
		_fill_batch()


func _fill_champs() -> void:
	if _kind() == "driver":
		_fill_driver_classes()
		return
	if _kind() == "track":
		_fill_track_series()
		_load_notes()
		_default_minutes()
		_fill_watch()
		return
	if _kind() in ["recap", "result", "grid"]:
		_fill_recap_classes()
		return
	if _kind() == "cars":   # every season together first: a single season is thin
		var keep_s := champ_pick.get_item_text(champ_pick.selected) if champ_pick.selected >= 0 else ""
		champ_pick.clear()
		champ_pick.add_item("All seasons")
		champ_pick.set_item_metadata(0, "")
		var seasons := Elo.seasons()
		for i in range(seasons.size() - 1, -1, -1):
			champ_pick.add_item(str(seasons[i]))
			champ_pick.set_item_metadata(champ_pick.item_count - 1, str(seasons[i]))
		for i in champ_pick.item_count:
			if champ_pick.get_item_text(i) == keep_s:
				champ_pick.select(i)
		return
	if not _kind() in ["standings", "season", "teams", "team_season", "season_recap", "story", "h2h", "rounds"]:
		return
	var keep := champ_pick.get_item_text(champ_pick.selected) if champ_pick.selected >= 0 else ""
	champ_pick.clear()
	if source_pick.selected < 0:
		return
	var src := source_pick.get_item_text(source_pick.selected)
	var champs := Reports.team_points(src) if _kind() in ["teams", "team_season"] else Reports.season_points(src)
	var keys := champs.keys()
	if _kind() == "rounds":   # a series: every class of it on one image
		var seen := {}
		for k in keys:
			seen[str(champs[k]["series"])] = true
		keys = seen.keys()
	keys.sort()
	if _kind() == "story" and keys.size() > 1:   # one story across every championship a driver raced
		keys.push_front(SeasonStory.ALL)
	for k in keys:
		champ_pick.add_item("All championships" if k == SeasonStory.ALL else LeagueSettings.label(str(k)))
		champ_pick.set_item_metadata(champ_pick.item_count - 1, k)
		if LeagueSettings.label(str(k)) == keep:
			champ_pick.select(champ_pick.item_count - 1)
	if _kind() == "story":
		_fill_story_drivers()
	if _kind() == "h2h":
		_fill_duel()


# ---------- track card ----------
# Every track with a telemetry profile or a league result, alphabetical.
func _track_courses() -> Array:
	var seen := {}
	for p in TrackStore.list():
		seen[str(p["course"])] = true
	for ev in Elo.history:
		if str(ev.get("course", "")) != "":
			seen[str(ev["course"])] = true
	var out := seen.keys()
	out.sort_custom(func(a, b): return Profiles.sort_key(a) < Profiles.sort_key(b))
	return out


# Series: the ones that raced this track first (latest first), then the others.
func _fill_track_series() -> void:
	var keep := champ_pick.get_item_text(champ_pick.selected) if champ_pick.selected >= 0 else ""
	champ_pick.clear()
	if source_pick.selected < 0:
		return
	var course := source_pick.get_item_text(source_pick.selected)
	var order := []
	for i in range(Elo.history.size() - 1, -1, -1):
		var ev: Dictionary = Elo.history[i]
		var code := Elo.series_code(str(ev["file"]))
		if str(ev.get("course", "")) == course and code != "" and code not in order:
			order.append(code)
	var names: Dictionary = LeagueSettings.get_value("series_names")
	for code in names:
		if code not in order:
			order.append(code)
	if LeagueSettings.ONEOFF not in order:
		order.append(LeagueSettings.ONEOFF)
	for code in order:
		champ_pick.add_item("One-off event" if code == LeagueSettings.ONEOFF else str(names.get(code, str(code).to_upper())))
		champ_pick.set_item_metadata(champ_pick.item_count - 1, code)
		if champ_pick.get_item_text(champ_pick.item_count - 1) == keep:
			champ_pick.select(champ_pick.item_count - 1)


# Drivers to watch: track history, or a forecast (the Predict screen's, then saved ones, those for
# this track first).
const WATCH_HISTORY := -2
const WATCH_PREDICT := -1
var _watch_course := ""   # the track the watch choice was made for: a new track starts from history


func _fill_watch() -> void:
	var keep := watch_pick.get_item_text(watch_pick.selected) if watch_pick.selected >= 0 else ""
	var course_now := source_pick.get_item_text(source_pick.selected) if source_pick.selected >= 0 else ""
	if course_now != _watch_course:
		keep = ""
		_watch_course = course_now
	watch_pick.clear()
	watch_pick.add_item("Track history (strong spots)")
	watch_pick.set_item_metadata(0, WATCH_HISTORY)
	if shell != null and not shell.predict_view._last_results.is_empty():
		watch_pick.add_item("Forecast on the Predict screen")
		watch_pick.set_item_metadata(watch_pick.item_count - 1, WATCH_PREDICT)
	var course := source_pick.get_item_text(source_pick.selected) if source_pick.selected >= 0 else ""
	var groups := _saved_forecast_groups()
	var here := []
	var other := []
	for i in range(groups.size() - 1, -1, -1):   # newest first
		(here if str(groups[i][0].get("course", "")) == course else other).append(i)
	for i in here + other:
		var g: Array = groups[i]
		watch_pick.add_item("Saved forecast %s: %s, %s" % [Time.get_datetime_string_from_unix_time(int(g[0]["made_at"])).replace("T", " ").left(16),
			", ".join(PackedStringArray(g.map(func(fc): return LeagueSettings.label(str(fc["class"]))))), str(g[0].get("course", ""))])
		watch_pick.set_item_metadata(watch_pick.item_count - 1, i)
	for i in watch_pick.item_count:
		if watch_pick.get_item_text(i) == keep:
			watch_pick.select(i)


# The classes of a forecast: [{"cls", "rows"}]. src = WATCH_PREDICT or a saved group index.
func _forecast_classes(src: int) -> Array:
	var out := []
	if src == WATCH_PREDICT:
		if shell != null:
			for e in shell.predict_view._last_results:
				out.append({"cls": e["cls"], "rows": e["res"]["rows"]})
	elif src >= 0:
		var groups := _saved_forecast_groups()
		if src < groups.size():
			for fc in groups[src]:
				out.append({"cls": fc["class"], "rows": fc["rows"]})
	return out


# Race length: the series' last race at this track, else its last race anywhere.
func _default_minutes() -> void:
	if source_pick.selected < 0 or champ_pick.selected < 0:
		return
	minutes_spin.set_block_signals(true)
	minutes_spin.value = series_minutes(source_pick.get_item_text(source_pick.selected), str(champ_pick.get_item_metadata(champ_pick.selected)))
	minutes_spin.set_block_signals(false)


func series_minutes(course: String, series: String) -> int:
	Profiles.ensure()
	var anywhere := 0
	for i in range(Profiles.days.size() - 1, -1, -1):
		var day: Dictionary = Profiles.days[i]
		var m := roundi(float(day["race"].get("minutes", 0.0))) if not day["race"].is_empty() else 0
		if m <= 0 or str(day.get("series", "")) != series or day.get("training", false):
			continue
		if str(day["course"]) == course:
			return m
		if anywhere == 0:
			anywhere = m
	return anywhere if anywhere > 0 else 30


func _load_notes() -> void:
	if _kind() != "track" or source_pick.selected < 0:
		return
	var cfg := ConfigFile.new()
	cfg.load(UI_CFG)
	var t := str(cfg.get_value("track_notes", source_pick.get_item_text(source_pick.selected), ""))
	if notes_edit.text != t:
		notes_edit.set_block_signals(true)
		notes_edit.text = t
		notes_edit.set_block_signals(false)


func _track_spec() -> Dictionary:
	if source_pick.selected < 0 or champ_pick.selected < 0:
		return {"kind": "track", "title": "Track card", "subtitle": "No track data yet.", "empty": true}
	var course := source_pick.get_item_text(source_pick.selected)
	var series := str(champ_pick.get_item_metadata(champ_pick.selected))
	var watch_src := int(watch_pick.get_item_metadata(watch_pick.selected)) if watch_pick.selected >= 0 else WATCH_HISTORY
	return track_spec(course, series, int(minutes_spin.value), notes_edit.text, watch_src)


# Everything the track card shows for one track and series: grades averaged over the series'
# classes, one row per class (lap, laps, stops) for a race of `minutes`.
func track_spec(course: String, series: String, minutes: int, notes := "", watch_src := WATCH_HISTORY) -> Dictionary:
	var classes: Array = Predict.series_classes(series)   # fastest first
	if classes.is_empty():   # a one-off with no classes ticked (Predict) and none run yet: the classes with telemetry here
		for p in TrackStore.list():
			if str(p["course"]) == course and not classes.has(str(p["class"])):
				classes.append(str(p["class"]))
		classes.sort_custom(func(a, b): return Predict.class_rank(str(a)) < Predict.class_rank(str(b)))
	var rule := LeagueSettings.rules_for(series, 0)
	var profs := {}    # class -> telemetry profile
	var any_prof := {}  # any class's telemetry here: the map and length when the event's classes have none
	for p in TrackStore.list():
		if str(p["course"]) == course:
			if str(p["class"]) in classes:
				profs[str(p["class"])] = p
			if any_prof.is_empty() or Predict.class_rank(str(p["class"])) < Predict.class_rank(str(any_prof["class"])):
				any_prof = p
	var prof := {}
	for c in classes:   # the map and length from the fastest class with telemetry
		if prof.is_empty() and profs.has(c):
			prof = profs[c]
	if prof.is_empty():
		prof = any_prof
	# grades: one value per class on each line (0 = no data for that class), in the usual order;
	# the card splits each pip between the classes
	var per := {}   # trait name -> {class: grade}
	var est := {}   # trait name -> {class: true} for grades from training races or estimates
	var est_notes := PackedStringArray()
	for c in classes:
		for g in TrackGrades.grade(course, c, true):
			if int(g["grade"]) > 0:
				if not per.has(g["name"]):
					per[g["name"]] = {}
					est[g["name"]] = {}
				per[g["name"]][c] = int(g["grade"])
				if g.get("estimated", false):
					est[g["name"]][c] = true
					est_notes.append("%s %s %s" % [LeagueSettings.label(c), str(g["name"]).to_lower(), g["basis"]])
	var grades := []
	for t in TrackGrades.TRAITS:
		if per.has(t["name"]):
			var by: Array = classes.map(func(c): return int(per[t["name"]].get(c, 0)))
			var hatched: Array = classes.map(func(c): return bool(est[t["name"]].get(c, false)))
			grades.append({"name": t["name"], "grade": by[0], "by_class": by, "est_by_class": hatched})
	var grade_note := ""
	# one row per class: race lap, laps in the race, planned stops
	var rows := []
	for c in classes:
		var info := Profiles.track_info(course, c)
		Predict.fill_pit_data(info, c, course)
		# race lap: the telemetry lap + its class factor (Predict.tel_ratio) when the class has telemetry here, else the front-runners'
		# race pace from the league results
		var ref := float(info.get("ref_s", 0.0))
		var tel := Predict.telemetry_race_lap(course, c)
		if tel > 0.0:
			ref = tel
		elif not bool(info.get("known_race", false)):
			rows.append([LeagueSettings.label(c), "-", "-", "-"])
			continue
		var laps := int(minutes * 60.0 / ref) + 1   # timed race: the lap running at the flag counts, as in the predictor
		var stops := 0
		if bool(rule["pits"]):
			stops = int(rule["min_stops"])
			if float(info.get("tank_laps", 0.0)) > 0.0:
				stops = maxi(stops, int(ceil(laps / (float(info["tank_laps"]) / float(rule["fuel"])))) - 1)
			if float(info.get("tyre_laps", 0.0)) > 0.0:
				stops = maxi(stops, int(ceil(laps / (float(info["tyre_laps"]) / float(rule["tyre"])))) - 1)
		rows.append([LeagueSettings.label(c), "%d:%04.1f" % [int(ref / 60.0), fmod(ref, 60.0)], "~%d" % laps, str(stops)])
	var facts := []
	var length := float(prof.get("lap", {}).get("length_m", 0.0)) / 1000.0
	if length > 0.0:
		facts.append(["Length", "%.2f km" % length])
	# corners: the most any class's telemetry found here (a slower class can miss a flat-out kink)
	var n_corners := (prof["corners"] as Array).size() if prof.has("corners") else 0
	for p in TrackStore.list():
		if str(p["course"]) == course and p.has("corners"):
			n_corners = maxi(n_corners, (p["corners"] as Array).size())
	if n_corners > 0:
		facts.append(["Corners", str(n_corners)])
	facts.append(["Race length", "%d min" % minutes])
	# past winners of the series' classes here, and drivers with this track as a strong spot
	var winners := []
	for i in range(Elo.history.size() - 1, -1, -1):
		var ev: Dictionary = Elo.history[i]
		if str(ev.get("course", "")) != course or Elo.series_code(str(ev["file"])) != series:
			continue
		for c in ev["changes"]:
			if c["sess"] == "race" and int(c["pos"]) == 1 and c["cls"] in classes and winners.size() < 4:
				winners.append(["%s %s" % [Elo.season_of(ev).replace("Season ", "S"), LeagueSettings.label(c["cls"])], Elo.resolve(str(c["driver"]))])
	var watch := []
	var watch_title := "DRIVERS TO WATCH"
	if watch_src == WATCH_HISTORY:
		for c in classes:
			for sp in DriverTrackFit.spots(course, c):
				if str(sp["flag"]) in ["strong spot", "leaning strong"] and watch.size() < 3:
					watch.append([LeagueSettings.label(c), sp["driver"]])
	else:
		# a forecast's favourites: the two most likely winners of each class, fastest class first
		watch_title = "FAVOURITES"
		var by_class := {}
		for e in _forecast_classes(watch_src):
			by_class[e["cls"]] = e["rows"]
		for c in classes:   # only the classes this series runs, fastest first
			if not by_class.has(c):
				continue
			var fav: Array = by_class[c].duplicate()
			fav.sort_custom(func(a, b): return float(a["win"]) > float(b["win"]))
			for r in fav.slice(0, 2):
				watch.append([LeagueSettings.label(c), "%s  %d%%" % [r["name"], roundi(100.0 * float(r["win"]))]])
	var sname := LeagueSettings.series_name(series)
	return {"kind": "track", "title": course, "subtitle": "%s · %s" % [sname, " / ".join(PackedStringArray(classes.map(func(c): return LeagueSettings.label(c))))],
		"tags": {"track": course, "series": sname}, "map": prof, "facts": facts, "class_rows": rows, "grades": grades, "grade_note": grade_note,
		"grade_estimates": est_notes, "grade_class": sname, "grade_classes": classes.map(func(c): return LeagueSettings.label(c)), "watch": watch, "watch_title": watch_title, "winners": winners, "notes": notes,
		"show_stops": bool(rule["pits"]),
		"accent": LeagueSettings.series_color(series), "empty": classes.is_empty()}


# Driver card: "Main class" (the one with the most duels), then every class the driver has raced.
func _fill_driver_classes() -> void:
	var keep := champ_pick.get_item_text(champ_pick.selected) if champ_pick.selected >= 0 else ""
	champ_pick.clear()
	champ_pick.add_item("Main class")
	champ_pick.set_item_metadata(0, "")
	if source_pick.selected < 0:
		return
	var duels := _class_duels(source_pick.get_item_text(source_pick.selected))
	var classes := duels.keys()
	classes.sort()
	for c in classes:
		champ_pick.add_item(LeagueSettings.label(str(c)))
		champ_pick.set_item_metadata(champ_pick.item_count - 1, c)
		if LeagueSettings.label(str(c)) == keep:
			champ_pick.select(champ_pick.item_count - 1)


func _class_duels(nm: String) -> Dictionary:
	var duels := {}
	for k in Elo.ratings:
		var parts: PackedStringArray = str(k).rsplit("|", true, 2)
		if parts[0] == nm:
			duels[parts[1]] = int(duels.get(parts[1], 0)) + int(Elo.ratings[k]["d"])
	return duels


# Saved forecasts made together (an all-classes forecast saves one file per class) form one image.
func _saved_forecast_groups() -> Array:
	var groups := []
	for fc in Predict.list_forecasts():
		if not groups.is_empty() and int(groups[-1][0]["made_at"]) == int(fc["made_at"]):
			groups[-1].append(fc)
		else:
			groups.append([fc])
	return groups


# ---------- the image ----------
func _render() -> void:
	var size_px: Vector2i = FORMATS[maxi(format_pick.selected, 0)][1]
	viewport.size = size_px
	var sp := _spec()
	sp["size"] = size_px
	sp["brand"] = _brand()
	sp["background"] = _background()
	sp["tint"] = tint_slider.value
	var see_through := format_pick.selected == OVERLAY_FORMAT
	viewport.transparent_bg = see_through
	backdrop.visible = see_through
	if see_through:
		sp["overlay"] = builder.graphic.get("overlay", {"place": "full"}) if _kind().begins_with("custom:") else {"place": "full"}
		sp["background"] = null
	card.set_spec(customise.apply(_pretty_spec(sp), _choice()))
	save_btn.disabled = bool(sp.get("empty", false))
	if _kind().begins_with("custom:"):
		_check_overflow.call_deferred()
	var pages := int(sp.get("pages", 1)) if _kind() in PAGED_KINDS else 1
	page_label.visible = pages > 1
	page_pick.visible = pages > 1
	var ticks := _kind() in TICK_KINDS
	batch_pages.visible = pages > 1 and not ticks
	page_ticks.visible = ticks
	if ticks:
		var n := _ticked_pages().size()
		save_btn.text = "Save PNG (%d page%s)" % [n, "" if n == 1 else "s"]
		save_btn.disabled = save_btn.disabled or n == 0
	else:
		save_btn.text = "Save PNG" if pages <= 1 or not batch_pages.button_pressed else "Save PNG (%d pages)" % pages


# Stream size: the whole field over pages of 10 (the rest on the last page); sets "per_page",
# "page", "pages" and the "page x of y" mark (batch save only).
func _page_spec(sp: Dictionary, n: int, note: String) -> void:
	var size_px: Vector2i = FORMATS[maxi(format_pick.selected, 0)][1]
	var pages := 1
	if size_px.x > size_px.y:
		pages = maxi(1, ceili(n / float(STREAM_PER_PAGE)))
		_sync_pages(pages, STREAM_PER_PAGE, n)
		var page := clampi(page_pick.selected, 0, pages - 1)
		sp["per_page"] = STREAM_PER_PAGE
		sp["page"] = page
		if pages > 1 and batch_pages.button_pressed:
			sp["rounds_note"] = note + "  ·  page %d of %d" % [page + 1, pages]
	sp["pages"] = pages


# Team standings: teams by points (sum of both drivers after their own drops), then wins, podiums.
func _teams_spec() -> Dictionary:
	if source_pick.selected < 0 or champ_pick.selected < 0:
		return {"kind": "standings", "title": "Team standings", "subtitle": "No teams yet: add them in Settings > Teams.", "rows": [], "empty": true}
	var season := source_pick.get_item_text(source_pick.selected)
	var key := str(champ_pick.get_item_metadata(champ_pick.selected))
	var ch: Dictionary = Reports.team_points(season).get(key, {})
	var rows := []
	for tn in ch.get("teams", {}):
		var e: Dictionary = ch["teams"][tn]
		if (e["drivers"] as Array).size() < 2:
			continue   # line-up not complete yet (one driver set): not shown
		var members := PackedStringArray((e["drivers"] as Array).map(func(d): return Elo.pretty(str(d["name"]))))
		var short := PackedStringArray((e["drivers"] as Array).map(func(d):   # surnames, for the narrow sizes
			var parts := Elo.pretty(str(d["name"])).split(" ", false)
			return parts[parts.size() - 1] if parts.size() > 0 else str(d["name"])))
		rows.append({"name": str(tn), "members": " · ".join(members), "members_short": " · ".join(short), "points": e["points"], "wins": e["wins"], "pod": e["pod"], "dropped": e["dropped"],
			"p2": e.get("p2", 0), "p3": e.get("p3", 0), "poles": e.get("poles", 0), "places": e.get("places", {}),
			"dnfs": e.get("dnfs", 0), "races": e.get("races", 0)})
	var rs: Dictionary = ch.get("rules", LeagueRules.for_season(season, ""))
	rows.sort_custom(func(a, b): return Reports.standing_ahead(a, b, rs["tie"]))
	var rounds := int(ch.get("rounds", 0))
	var drops := LeagueRules.drops_for(rs, rounds)
	var note := "After %d round%s · both drivers' points, each after their dropped round%s" % [rounds, "" if rounds == 1 else "s", "" if drops <= 1 else "s"] if drops > 0 else "After %d round%s · both drivers' points" % [rounds, "" if rounds == 1 else "s"]
	var sp := {"kind": "standings", "team_mode": true, "title": "%s team standings" % LeagueSettings.label(key), "subtitle": season,
		"rows": rows, "rounds_note": note, "empty": rows.is_empty(), "show_dropped": drops > 0}
	_page_spec(sp, rows.size(), note)
	var code := LeagueSettings.series_code(str(ch.get("series", "")))
	if code != "":
		sp["accent"] = LeagueSettings.series_color(code)
	return sp


const PAGED_KINDS := ["standings", "teams", "season_recap", "season"]
const TICK_KINDS := ["season_recap", "season"]   # named pages, ticked for saving
const SEASON_PAGES := ["Title fight", "What each needs"]


# The named pages of a kind ([] = not a named-page kind).
func _page_names() -> Array:
	match _kind():
		"season_recap":
			return SEASON_RECAP_PAGES
		"season":
			return SEASON_PAGES
	return []


# One tick per named page, all ticked when the pages change.
func _sync_page_ticks(names: Array) -> void:
	var same := page_ticks.get_child_count() == names.size()
	for i in mini(page_ticks.get_child_count(), names.size()):
		same = same and (page_ticks.get_child(i) as CheckBox).text == str(names[i])
	if same:
		return
	for c in page_ticks.get_children():
		page_ticks.remove_child(c)
		c.queue_free()
	for n in names:
		var cb := CheckBox.new()
		cb.text = str(n)
		cb.button_pressed = true
		cb.tooltip_text = "Save PNG writes the ticked pages."
		cb.toggled.connect(func(_on): _render())
		page_ticks.add_child(cb)
const SEASON_RECAP_PAGES := ["Champion", "Timeline", "Season in numbers", "Awards"]


# Season recap of one championship: champion, timeline, season in numbers, awards; one page each,
# in every size (Batch save writes all four).
func _season_recap_spec() -> Dictionary:
	if source_pick.selected < 0 or champ_pick.selected < 0:
		return {"kind": "season_recap", "title": "Season recap", "subtitle": "No championship results yet.", "empty": true}
	var season := source_pick.get_item_text(source_pick.selected)
	var key := str(champ_pick.get_item_metadata(champ_pick.selected))
	var ck := "%s|%s|%d|%d" % [season, key, Elo.revision, LeagueSettings.revision]
	if not _recap_cache.has(ck):
		_recap_cache.clear()
		_recap_cache[ck] = SeasonRecap.build(season, key)
	var sr: Dictionary = _recap_cache[ck]
	if sr.is_empty():
		return {"kind": "season_recap", "title": "Season recap", "subtitle": "No results in this championship.", "empty": true}
	_sync_page_names(SEASON_RECAP_PAGES)
	_sync_page_ticks(SEASON_RECAP_PAGES)
	var page := clampi(page_pick.selected, 0, SEASON_RECAP_PAGES.size() - 1)
	var code := LeagueSettings.series_code(str(sr["series"]))
	var state := "Final" if bool(sr["final"]) else "Season so far · R%d of %d" % [sr["done"], sr["total"]]
	var sp := sr.duplicate()
	sp.merge({"kind": "season_recap", "page": page, "pages": SEASON_RECAP_PAGES.size(), "empty": false,
		"title": "%s season recap" % LeagueSettings.label(str(sr["cls"])),
		"subtitle": "%s · %s · %s" % [season, _series_name(code), state]}, true)
	var ticked := _ticked_pages()
	if ticked.size() > 1 and ticked.has(page):   # "2/3": its place among the pages being saved
		sp["subtitle"] += "  ·  %d/%d" % [ticked.find(page) + 1, ticked.size()]
	# names shown as on every graphic
	sp["standings"] = (sr["standings"] as Array).map(func(r):
		var x: Dictionary = r.duplicate()
		x["name"] = Elo.pretty(str(r["name"]))
		return x)
	sp["awards"] = (sr["awards"] as Array).map(func(a):
		var x: Dictionary = a.duplicate()
		x["name"] = Elo.pretty(str(a["name"]))
		return x)
	var tl: Dictionary = sr.get("timeline", {}).duplicate(true)
	for l in tl.get("lines", []):
		l["name"] = Elo.pretty(str(l["name"]))
	tl["leaders"] = (tl.get("leaders", []) as Array).map(func(d):
		var parts := Elo.pretty(str(d)).split(" ", false)   # surnames: the strip is one line
		return parts[parts.size() - 1] if parts.size() > 0 else str(d))
	sp["timeline"] = tl
	if not (sr["team"] as Dictionary).is_empty():
		sp["team_line"] = "%s: %s (%s), %d points" % ["Team champions" if bool(sr["final"]) else "Leading team", sr["team"]["name"],
			" & ".join(PackedStringArray((sr["team"]["members"] as Array).map(func(m): return Elo.pretty(str(m))))), sr["team"]["points"]]
	var dec: Dictionary = sr["decided"]
	if bool(sr["final"]) and not dec.is_empty():
		var at := str(sr["rounds"][int(dec["round"]) - 1]) if int(dec["round"]) - 1 < (sr["rounds"] as Array).size() else ""
		sp["decided_line"] = ("Champion with %d round%s to spare, at R%d %s" % [dec["left"], "" if int(dec["left"]) == 1 else "s", dec["round"], at]) \
			if int(dec["left"]) > 0 else "Decided at the final round, %s" % at
	elif not bool(sr["final"]) and not dec.is_empty():
		sp["decided_line"] = "Title already settled at R%d" % dec["round"]
	if sr.has("margin"):
		sp["margin_line"] = "%d point%s ahead of %s" % [sr["margin"], "" if int(sr["margin"]) == 1 else "s", sp["standings"][1]["name"]] \
			if bool(sr["final"]) else "Leads by %d point%s" % [sr["margin"], "" if int(sr["margin"]) == 1 else "s"]
	if code != "":
		sp["accent"] = LeagueSettings.series_color(code)
	return sp


# Season recap pages ticked for saving (indices).
func _ticked_pages() -> Array:
	var out := []
	for i in page_ticks.get_child_count():
		if (page_ticks.get_child(i) as CheckBox).button_pressed:
			out.append(i)
	return out


# Page picker with named pages (season recap), keeping the choice.
func _sync_page_names(names: Array) -> void:
	if page_pick.item_count == names.size() and page_pick.get_item_text(0) == "1: " + str(names[0]):
		return
	var keep := maxi(page_pick.selected, 0)
	page_pick.clear()
	for i in names.size():
		page_pick.add_item("%d: %s" % [i + 1, names[i]])
	page_pick.select(mini(keep, names.size() - 1))


# Page picker for paged standings: one entry per page, keeping the choice.
func _sync_pages(pages: int, per: int, n: int) -> void:
	var first_label := "1: P1-%d" % mini(per, n)
	if page_pick.item_count == pages and page_pick.get_item_text(0) == first_label:
		return
	var keep := maxi(page_pick.selected, 0)
	page_pick.clear()
	for p in pages:
		page_pick.add_item("%d: P%d-%d" % [p + 1, p * per + 1, mini((p + 1) * per, n)])
	page_pick.select(mini(keep, pages - 1))


func _brand() -> Dictionary:
	var out := {"name": str(LeagueSettings.get_value("brand_name")),
		"accent": Color.from_string(str(LeagueSettings.get_value("brand_accent")), Color("cdfe02")),
		"primary": Color.from_string(str(LeagueSettings.get_value("brand_primary")), Color("512f89")),
		"secondary": Color.from_string(str(LeagueSettings.get_value("brand_secondary")), Color.WHITE),
		"third": Color.from_string(str(LeagueSettings.get_value("brand_third")), Color("5aa9e6")),
		"logo": null, "title_font": null}
	for k in ["background", "panel", "heading", "text", "muted"]:
		var def := str(LeagueSettings.DEFAULTS["brand_" + k])
		out[k] = Color.from_string(str(LeagueSettings.get_value("brand_" + k)), Color(def))
	var font_path := _brand_file("brand_title_font")
	if font_path != "":
		out["title_font"] = _read_once(_font_cache, font_path, func():
			var f := FontFile.new()
			if FileAccess.file_exists(font_path) and f.load_dynamic_font(font_path) == OK:
				return f
			notice.emit("Could not read the title font %s (Settings > Look > Graphics): using the default font." % font_path.get_file())
			return null)
	var path := _brand_file("brand_logo")
	if path != "" and FileAccess.file_exists(path):
		out["logo"] = _read_once(_logo_cache, path, func():
			var img := Image.load_from_file(path)
			return ImageTexture.create_from_image(img) if img != null and not img.is_empty() else null)
		if out["logo"] == null and not _logo_warned:
			_logo_warned = true
			notice.emit("Could not read the logo %s (Settings > Look > Graphics)." % path.get_file())
	elif path != "" and not _logo_warned:
		_logo_warned = true
		notice.emit("The logo file is missing: %s. Choose it again in Settings > Look > Graphics." % path)
	return out


# The league's logo or title font file. One set before 1.3.3 points at the original file: a copy is
# made in the data folder now and used from then on.
func _brand_file(key: String) -> String:
	var path := str(LeagueSettings.get_value(key))
	if path == "" or not FileAccess.file_exists(path):
		return path
	var kept := SettingsView.keep_logo(path)
	if kept != path:
		LeagueSettings.save_keys({key: kept})
	return kept


# A file read once and kept; read again when the file itself changed (same name, new picture).
func _read_once(cache: Dictionary, path: String, read: Callable) -> Variant:
	var stamp := FileAccess.get_modified_time(path) if FileAccess.file_exists(path) else 0
	if not cache.has(path) or cache[path][0] != stamp:
		cache[path] = [stamp, read.call()]
	return cache[path][1]


func _spec() -> Dictionary:
	if _kind().begins_with("custom:"):
		var season := source_pick.get_item_text(source_pick.selected) if source_pick.selected > 0 else ""
		# the graphic as being edited (saved a moment after the last change), so the preview follows
		var editing := str(builder.graphic.get("id", "")) == _kind().substr(7)
		var g: Dictionary = builder.graphic if editing else CustomGraphic.find(_kind().substr(7))
		var csp := CustomGraphic.spec(g, season)
		if editing and builder.selected >= 0 and builder.selected < (csp["blocks"] as Array).size():
			csp["blocks"][builder.selected]["selected"] = true
		return csp
	match _kind():
		"forecast":
			return _forecast_spec()
		"standings":
			return _standings_spec()
		"season":
			return _season_spec()
		"team_season":
			return _season_spec(true)
		"season_recap":
			return _season_recap_spec()
		"story":
			return _story_spec()
		"teams":
			return _teams_spec()
		"recap":
			return _recap_spec()
		"result":
			return RaceGraphics.result_spec(_picked(source_pick), _picked(champ_pick))
		"grid":
			return RaceGraphics.grid_spec(_picked(source_pick), _picked(champ_pick))
		"h2h":
			return RaceGraphics.h2h_spec(_choice(), _picked(champ_pick), _picked(fc_pick), _picked(vs_pick))
		"rounds":
			return RaceGraphics.rounds_spec(_choice(), _picked(champ_pick))
		"ranks":
			return _ranks_spec()
		"cars":
			return _cars_spec()
		"track":
			var ts := _track_spec()
			ts["corner_numbers"] = corners_check.button_pressed
			return ts
		"driver":
			if source_pick.selected < 0:
				return {"kind": "driver", "title": "Driver card", "empty": true}
			var cls := str(champ_pick.get_item_metadata(champ_pick.selected)) if champ_pick.selected >= 0 else ""
			return _driver_spec(source_pick.get_item_text(source_pick.selected), cls)
	return {"kind": "standings", "title": "", "rows": [], "empty": true}


static func _picked(p: OptionButton) -> String:
	return str(p.get_item_metadata(p.selected)) if p.selected >= 0 and p.get_item_metadata(p.selected) != null else ""


# Head to head: both driver lists, in championship order; the leader against 2nd to begin with.
func _fill_duel() -> void:
	var names := RaceGraphics.standing_names(_choice(), _picked(champ_pick))
	var first := 0
	for p in [fc_pick, vs_pick]:
		var keep := _picked(p)
		p.clear()
		for i in names.size():
			p.add_item("P%d  %s" % [i + 1, Elo.pretty(str(names[i]))])
			p.set_item_metadata(i, str(names[i]))
		var at := names.find(keep)
		if names.size() > first:
			p.select(at if at >= 0 else first)
		first += 1


# ---------- season story ----------
# The drivers of the championship picked, in standings order (the one shown is kept when it raced).
func _fill_story_drivers() -> void:
	var keep := _story_driver()
	fc_pick.clear()
	if source_pick.selected < 0 or champ_pick.selected < 0:
		return
	var season := source_pick.get_item_text(source_pick.selected)
	var key := str(champ_pick.get_item_metadata(champ_pick.selected))
	if key == SeasonStory.ALL:   # everyone of the season, A-Z, with how many championships they raced
		for d in SeasonStory.season_drivers(season):
			var n := SeasonStory.championships_of(season, str(d)).size()
			fc_pick.add_item("%s%s" % [Elo.pretty(str(d)), "  (%d championships)" % n if n > 1 else ""])
			fc_pick.set_item_metadata(fc_pick.item_count - 1, str(d))
			if str(d) == keep:
				fc_pick.select(fc_pick.item_count - 1)
		return
	var names := SeasonStory.drivers(season, key)
	for i in names.size():
		fc_pick.add_item("P%d  %s" % [i + 1, Elo.pretty(str(names[i]))])
		fc_pick.set_item_metadata(fc_pick.item_count - 1, str(names[i]))
		if str(names[i]) == keep:
			fc_pick.select(fc_pick.item_count - 1)


func _story_driver() -> String:
	return str(fc_pick.get_item_metadata(fc_pick.selected)) if fc_pick.selected >= 0 and _kind() == "story" else ""


func _story_spec(driver := "") -> Dictionary:
	if driver == "":
		driver = _story_driver()
	if source_pick.selected < 0 or champ_pick.selected < 0 or driver == "":
		return {"kind": "story", "title": "Season story", "subtitle": "No championship results yet.", "empty": true}
	var season := source_pick.get_item_text(source_pick.selected)
	var key := str(champ_pick.get_item_metadata(champ_pick.selected))
	var rev := "%d|%d" % [Elo.revision, LeagueSettings.revision]
	if str(_story_cache.get("_rev", "")) != rev:
		_story_cache.clear()
		_story_cache["_rev"] = rev
	var recap_of := func(k: String) -> Dictionary:
		var ck := season + "|" + k
		if not _story_cache.has(ck):
			_story_cache[ck] = SeasonRecap.build(season, k)
		return _story_cache[ck]
	if key == SeasonStory.ALL:
		var recaps := {}
		for k in SeasonStory.championships_of(season, driver):
			recaps[k] = recap_of.call(k)
		var cs := SeasonStory.build_combined(season, driver, recaps)
		if cs.is_empty():
			return {"kind": "story", "title": Elo.pretty(driver), "subtitle": "No races this season.", "empty": true}
		if cs.has("combined"):
			return {"kind": "story", "empty": false, "combined": true, "title": Elo.pretty(driver),
				"subtitle": "%s story · %s" % [season, " + ".join(PackedStringArray((cs["stories"] as Array).map(func(x): return str(x["label"]))))],
				"headline": str(cs["headline"]["text"]), "tiles": cs["tiles"], "columns": cs["columns"], "rating": cs["rating"],
				"cards": cs["cards"], "beats": cs["beats"], "aligned": cs["aligned"]}
		key = str(cs["key"])   # one championship only: its own story
	var st := SeasonStory.build(season, key, driver, recap_of.call(key))
	if st.is_empty():
		return {"kind": "story", "title": Elo.pretty(driver), "subtitle": "No races in this championship.", "empty": true}
	var code := LeagueSettings.series_code(str(st["series"]))
	var state := "" if bool(st["final"]) else " · so far, R%d of %d" % [st["done"], st["total"]]
	return {"kind": "story", "empty": false, "title": Elo.pretty(driver),
		"subtitle": "%s %s story · %s%s" % [season, LeagueSettings.label(str(st["cls"])), _series_name(code), state],
		"tags": {"season": season, "class": LeagueSettings.label(str(st["cls"])), "series": _series_name(code)},
		"headline": str(st["headline"]["text"]), "tiles": st["tiles"], "rounds": st["rounds"], "beats": st["beats"],
		"stat_pool": RaceGraphics.stats(driver, str(st["cls"]), season, str(st["series"]))}


# Every driver of the championship, one image each, in the size chosen.
func _save_stories() -> void:
	if _batch_running or source_pick.selected < 0 or champ_pick.selected < 0:
		return
	var season := source_pick.get_item_text(source_pick.selected)
	var key := str(champ_pick.get_item_metadata(champ_pick.selected))
	var names := SeasonStory.season_drivers(season) if key == SeasonStory.ALL else SeasonStory.drivers(season, key)
	if names.is_empty():
		return
	_batch_running = true
	story_btn.disabled = true
	var dir: String = _save_target()[0]
	var cls := _slug(LeagueSettings.label(str(Reports.season_points(season).get(key, {}).get("cls", key)))) if key != SeasonStory.ALL else "season"
	DirAccess.make_dir_recursive_absolute(dir)
	var size_px: Vector2i = FORMATS[maxi(format_pick.selected, 0)][1]
	viewport.size = size_px
	viewport.transparent_bg = false
	var saved := 0
	for i in names.size():
		if shell != null:
			shell.progress(i, names.size(), "Season stories: %d of %d (%s)" % [i + 1, names.size(), Elo.pretty(str(names[i]))])
		var sp := _story_spec(str(names[i]))
		if bool(sp.get("empty", false)):
			continue
		sp["size"] = size_px
		sp["brand"] = _brand()
		sp["background"] = _background()
		sp["tint"] = tint_slider.value
		card.set_spec(customise.apply(sp, _choice()))
		await RenderingServer.frame_post_draw
		await RenderingServer.frame_post_draw
		var img := viewport.get_texture().get_image()
		if img != null and img.save_png(dir.path_join("%s_%s_season_story%s.png" % [_slug(Elo.pretty(str(names[i]))), cls, _size_suffix()])) == OK:
			saved += 1
	if shell != null:
		shell.progress_done()
	_batch_running = false
	story_btn.disabled = false
	_render()
	notice.emit("Saved %d season stories in %s" % [saved, dir])
	OS.shell_open(dir)


# ---------- race recap ----------
# Classes of the race picked: "All classes" (one image for the race) or one class.
# Race recap: which forecast the biggest surprise and the forecast line are judged on.
func _fill_recap_forecasts() -> void:
	var keep := str(fc_pick.get_item_metadata(fc_pick.selected)) if fc_pick.selected >= 0 else "auto"
	fc_pick.clear()
	fc_pick.add_item("Automatic: the forecast saved for this race")
	fc_pick.set_item_metadata(0, "auto")
	fc_pick.add_item("None: ratings only")
	fc_pick.set_item_metadata(1, "none")
	var groups := _saved_forecast_groups()
	for gi in range(groups.size() - 1, -1, -1):   # newest first
		var g: Array = groups[gi]
		var classes := PackedStringArray(g.map(func(fc): return LeagueSettings.label(str(fc["class"]))))
		fc_pick.add_item("Saved %s: %s, %s" % [Time.get_datetime_string_from_unix_time(int(g[0]["made_at"])).replace("T", " ").left(16),
			str(g[0].get("course", "")), ", ".join(classes)])
		fc_pick.set_item_metadata(fc_pick.item_count - 1, str(g[0]["made_at"]))
	fc_pick.select(0)
	for i in fc_pick.item_count:
		if str(fc_pick.get_item_metadata(i)) == keep:
			fc_pick.select(i)


# The picked forecasts for the race recap: null (automatic), [] (none) or the saved group.
func _recap_forecasts() -> Variant:
	var m := str(fc_pick.get_item_metadata(fc_pick.selected)) if fc_pick.selected >= 0 else "auto"
	if m == "auto":
		return null
	if m == "none":
		return []
	for g in _saved_forecast_groups():
		if str(g[0]["made_at"]) == m:
			return g
	return null


func _fill_recap_classes() -> void:
	var keep := champ_pick.get_item_text(champ_pick.selected) if champ_pick.selected >= 0 else ""
	champ_pick.clear()
	champ_pick.add_item("All classes")
	champ_pick.set_item_metadata(0, "")
	if source_pick.selected < 0:
		return
	var file := str(source_pick.get_item_metadata(source_pick.selected))
	var seen := {}
	for h in Elo.history:
		if str(h["file"]) == file:
			for c in h["changes"]:
				if c["sess"] == ("quali" if _kind() == "grid" else "race") and not seen.has(c["cls"]):
					seen[c["cls"]] = true
	var order: Array = Predict.series_classes("")
	var cls_list := seen.keys()
	cls_list.sort_custom(func(a, b): return (order.find(a) if order.has(a) else 99) < (order.find(b) if order.has(b) else 99))
	for c in cls_list:
		champ_pick.add_item(LeagueSettings.label(str(c)))
		champ_pick.set_item_metadata(champ_pick.item_count - 1, str(c))
	for i in champ_pick.item_count:
		if champ_pick.get_item_text(i) == keep:
			champ_pick.select(i)


func _recap_spec() -> Dictionary:
	if source_pick.selected < 0:
		return {"kind": "recap", "title": "Race recap", "subtitle": "No race imported yet.", "empty": true}
	var rc := RaceRecap.build(str(source_pick.get_item_metadata(source_pick.selected)), _recap_forecasts())
	if rc.is_empty():
		return {"kind": "recap", "title": "Race recap", "subtitle": "", "empty": true}
	var only := str(champ_pick.get_item_metadata(champ_pick.selected)) if champ_pick.selected >= 0 else ""
	var blocks := []
	for b in rc["classes"]:
		if only == "" or str(b["cls"]) == only:
			blocks.append(_recap_block(b))
	var order: Array = Predict.series_classes(LeagueSettings.series_code(str(rc["series"])))
	blocks.sort_custom(func(a, b): return (order.find(a["cls_raw"]) if order.has(a["cls_raw"]) else 99) < (order.find(b["cls_raw"]) if order.has(b["cls_raw"]) else 99))
	var title := "Race recap" if only == "" else "%s race recap" % LeagueSettings.label(only)
	var sub := "%s · Round %d · %s" % [rc["series"], int(rc["round"]), rc["course"]]
	if Elo.is_oneoff(str(rc["file"])):   # one-off event: its name, no round
		var en := Elo.event_name(str(rc["file"]))
		sub = "%s · %s" % [en if en != "" else "One-off event", rc["course"]]
	var sp := {"kind": "recap", "title": title, "subtitle": sub,
		"tags": {"series": str(rc["series"]), "round": str(int(rc["round"])), "track": str(rc["course"]), "class": LeagueSettings.label(only) if only != "" else ""},
		"blocks": blocks, "per_class": only != "", "empty": blocks.is_empty()}
	var code := LeagueSettings.series_code(str(rc["series"]))
	if code != "":
		sp["accent"] = LeagueSettings.series_color(code)
	return sp


# One class of the recap, as display text (names tidied).
func _recap_block(b: Dictionary) -> Dictionary:
	var out := {"cls": LeagueSettings.label(str(b["cls"])), "cls_raw": str(b["cls"]), "podium": [], "highlights": [], "lines": []}
	for p in b["podium"]:
		var note := str(p["gap"])
		if int(p["grid"]) > 3:
			note += ("  ·  " if note != "" else "") + "from P%d" % int(p["grid"])
		out["podium"].append({"pos": p["pos"], "name": Elo.pretty(str(p["name"])), "note": note})
	for h in b["highlights"]:
		out["highlights"].append({"tag": h["tag"], "name": Elo.pretty(str(h["name"])), "text": h["text"]})
	if b.has("pole"):
		var pp: Dictionary = b["pole"]
		out["lines"].append("Pole: %s → %s" % [Elo.pretty(str(pp["name"])), "won" if int(pp["pos"]) == 1 else "finished P%d" % int(pp["pos"])])
	var ch: Dictionary = b.get("champ", {})
	if not ch.is_empty():
		var lead := Elo.pretty(str(ch["leader"]))
		if bool(ch.get("new_leader", false)):
			out["lines"].append("New championship leader: %s, %d ahead of %s" % [lead, int(ch["gap"]), Elo.pretty(str(ch["second"]))])
		elif ch.has("gap_before") and int(ch["gap"]) != int(ch["gap_before"]):
			if int(ch["gap"]) > int(ch["gap_before"]):
				out["lines"].append("%s extends the championship lead to %d" % [lead, int(ch["gap"])])
			else:
				out["lines"].append("%s's championship lead cut to %d" % [lead, int(ch["gap"])])
		else:
			out["lines"].append("Championship: %s leads by %d" % [lead, int(ch["gap"])])
	var fc: Dictionary = b.get("forecast", {})
	if not fc.is_empty():
		if bool(fc["fav_won"]):
			out["lines"].append("Forecast: favourite %s won (%d%% chance)" % [Elo.pretty(str(fc["fav"])), roundi(100.0 * float(fc["chance"]))])
		else:
			out["lines"].append("Forecast upset: %s won from %d%% (favourite %s)" % [Elo.pretty(str(fc["winner"])), roundi(100.0 * float(fc["chance"])), Elo.pretty(str(fc["fav"]))])
	return out


# ---------- season scenarios ----------
var _season_cache := {}     # inputs key -> scenarios (title chances take a few seconds: kept)
var _season_busy := ""


func _season_spec(teams := false) -> Dictionary:
	var what := "team title fight" if teams else "title fight"
	if source_pick.selected < 0 or champ_pick.selected < 0:
		return {"kind": "season", "title": "Team scenarios" if teams else "Season scenarios", "empty": true,
			"subtitle": "No teams yet: add them in Settings > Teams." if teams else "No championship results yet."}
	var season := source_pick.get_item_text(source_pick.selected)
	var key := str(champ_pick.get_item_metadata(champ_pick.selected))
	# any import, penalty, merge, setting or telemetry change starts it over
	var ck := "%s|%s|%s|%d|%d|%d|%d" % ["T" if teams else "D", season, key, Elo.revision, LeagueSettings.revision, Profiles.revision, TrackStore.revision]
	if not _season_cache.has(ck):
		if _season_busy != ck:
			_season_busy = ck
			_compute_season(season, key, ck, teams)
		return {"kind": "season", "title": "%s %s" % [LeagueSettings.label(key), what], "subtitle": "Working out the title chances...", "empty": true}
	var sc: Dictionary = _season_cache[ck]
	if teams and (sc["rows"] as Array).is_empty():
		return {"kind": "season", "title": "%s %s" % [LeagueSettings.label(key), what], "empty": true,
			"subtitle": "No team with both drivers set in this championship (Settings > Teams)."}
	var code := str(sc["series"])
	var series_name := LeagueSettings.series_name(code)
	var left := int(sc["left"])
	var sp := {"kind": "season", "title": "%s %s" % [LeagueSettings.label(str(sc["cls"])), what], "team_mode": teams,
		"subtitle": "%s · %s · %s" % [season, series_name, "season over" if left == 0 else "%d round%s left" % [left, "" if left == 1 else "s"]],
		"empty": false, "tags": {"season": season, "series": series_name, "class": LeagueSettings.label(str(sc["cls"]))}}
	sp["accent"] = LeagueSettings.series_color(code)
	# rounds still to come
	var rl := []
	for rd in sc["rounds_left"]:
		var course := str(rd.get("course", ""))
		rl.append({"round": "R%d" % int(rd["round"]), "course": course if course != "" else "Track to be confirmed",
			"weather": {"dry": "Dry", "mixed": "Mixed weather", "wet": "Wet"}.get(str(rd.get("weather", "dry")), "Dry")})
	sp["rounds_left"] = rl
	# contenders: still able to win it, in table order, at most 6
	var rows := []
	var alive := 0
	for r in sc["rows"]:
		if not bool(r["alive"]):
			continue
		alive += 1
		if rows.size() < 6:
			rows.append({"name": r["name"], "points": r["points"], "max": r["max"], "title": float(r.get("title", 0.0))})
	sp["rows"] = rows
	sp["alive_note"] = "%d %s%s can still win it on points" % [alive, "team" if teams else "driver", "" if alive == 1 else "s"] if left > 0 else ""
	# what settles it at the next round
	var cl: Dictionary = sc.get("clinch", {})
	# "at Lusail", or "at round 5" while its track is not in the calendar
	var next_course := ""
	if not rl.is_empty():
		next_course = str(rl[0]["course"]) if str(sc["rounds_left"][0].get("course", "")) != "" else "round %s" % str(rl[0]["round"]).trim_prefix("R")
	var who := str(cl.get("driver", "")) if teams else Elo.pretty(str(cl.get("driver", "")))
	var is_ := "are" if teams else "is"
	if left == 0:
		sp["clinch"] = "%s %s champion%s" % [str(sc["rows"][0]["name"]) if teams else Elo.pretty(str(sc["rows"][0]["name"])), is_, "s" if teams else ""]
	elif int(cl.get("place", 0)) == -1:
		sp["clinch"] = "%s %s champion%s whatever happens" % [who, is_, "s" if teams else ""]
	elif teams and int(cl.get("place", 0)) == 1:
		sp["clinch"] = "%s are champions at %s with a 1-2 finish" % [who, next_course]
	elif int(cl.get("place", 0)) == 1:
		sp["clinch"] = "%s is champion by winning at %s" % [who, next_course]
	elif int(cl.get("place", 0)) > 0:
		sp["clinch"] = "%s is champion at %s by finishing P%d or better" % [who, next_course, int(cl["place"])]
	elif left == 1:
		sp["clinch"] = "It all comes down to %s" % next_course
	else:
		sp["clinch"] = "It cannot be settled at %s: the fight goes on to the next round" % next_course
	var watch: Array = (sc["watch"] as Array).map(func(x): return str(x["text"]))
	var drop_line := _drop_line(sc) if not teams else ""
	if drop_line != "":
		watch.push_front(drop_line)
	sp["watch"] = watch.slice(0, SeasonScenarios.MAX_WATCH)
	if not teams:   # two pages: the title fight, what each of the top 3 needs
		_sync_page_names(SEASON_PAGES)
		_sync_page_ticks(SEASON_PAGES)
		var page := clampi(page_pick.selected, 0, SEASON_PAGES.size() - 1)
		sp["page"] = page
		sp["pages"] = SEASON_PAGES.size()
		var ticked := _ticked_pages()
		if ticked.size() > 1 and ticked.has(page):
			sp["subtitle"] += "  ·  %d/%d" % [ticked.find(page) + 1, ticked.size()]
		if page == 1:
			sp["needs"] = SeasonScenarios.requirements(sc).map(func(x):
				var y: Dictionary = x.duplicate()
				y["name"] = Elo.pretty(str(x["name"]))
				return y)
			sp["title"] = "What it takes"
			sp["subtitle"] = LeagueSettings.label(str(sc["cls"])) + " · " + str(sp["subtitle"])
	return sp


# The dropped rounds of the two likeliest champions, as a safety net: what each one finishes on
# even scoring nothing more (a dropped result comes back when a worse one replaces it), which the
# plain standings do not show. Only when the two nets differ (else there is no story).
func _drop_line(sc: Dictionary) -> String:
	var drops := LeagueRules.drops_for(sc.get("rules", LeagueRules.for_series("", 0)), int(sc["total"]))
	if drops <= 0 or int(sc["left"]) == 0:
		return ""
	var top: Array = (sc["rows"] as Array).filter(func(r): return bool(r["alive"]) and float(r.get("title", 0.0)) >= 0.05)
	top.sort_custom(func(a, b): return float(a["title"]) > float(b["title"]))
	top = top.slice(0, 2)
	if top.size() < 2 or int(top[0]["min"]) - int(top[0]["points"]) == int(top[1]["min"]) - int(top[1]["points"]):
		return ""
	# "Bad-race insurance: Paret's worst result so far is a 44, Thom's is a missed round. A bad race
	#  costs Thom more." (a bad race replaces the dropped round, so a high worst result is a cushion)
	var info := []   # [name, worst, missed]
	for r in top:
		var pts := (r["by_round"] as Array).map(func(x): return int(x["pts"]))
		var raced := (r["by_round"] as Array).filter(func(x): return int(x["pos"]) > 0).size()
		while pts.size() < int(sc["done"]):
			pts.append(0)
		pts.sort()
		info.append([Elo.pretty(str(r["name"])), int(pts[0]), int(pts[0]) == 0 and raced < int(sc["done"])])
	if int(info[0][1]) == int(info[1][1]):
		return ""
	info.sort_custom(func(a, b): return int(a[1]) > int(b[1]))   # best cushion first
	var desc := func(x: Array) -> String:
		return "a missed round" if bool(x[2]) else "a %d" % int(x[1])
	return "Bad-race insurance: %s's worst result so far is %s, %s's is %s. A bad race costs %s more" % [
		info[0][0], desc.call(info[0]), info[1][0], desc.call(info[1]), info[1][0]]


func _compute_season(season: String, key: String, ck: String, teams := false) -> void:
	var sc := SeasonScenarios.build_teams(season, key) if teams else SeasonScenarios.build(season, key)
	if not sc.is_empty():
		await SeasonScenarios.title_chances(sc)
	_season_cache[ck] = sc if not sc.is_empty() else {"series": "", "cls": key, "left": 0, "rounds_left": [], "rows": [], "watch": []}
	if _season_busy == ck:
		_season_busy = ""
	if _kind() in ["season", "team_season"]:
		_render()


func _forecast_spec() -> Dictionary:
	var classes := []
	var course := ""
	var series := ""
	var mode := -1
	var weather := "dry"
	var rain := 0.0
	var src := int(source_pick.get_item_metadata(source_pick.selected)) if source_pick.selected >= 0 else -1
	if src < 0:
		var pv = shell.predict_view if shell != null else null
		if pv != null:
			for e in pv._last_results:
				classes.append({"cls": e["cls"], "rows": e["res"]["rows"]})
				course = str(e["res"]["track"].get("course", ""))
				weather = str(e["res"].get("weather", "dry"))
				rain = float(e["res"].get("rain", 0.0))
			series = pv._current_series()
			mode = int(pv._last_mode)
	else:
		var g: Array = _saved_forecast_groups()[src]
		for fc in g:
			var rows: Array = fc["rows"].duplicate()
			rows.sort_custom(func(a, b): return float(a["exp_pos"]) < float(b["exp_pos"]))
			classes.append({"cls": fc["class"], "rows": rows})
			course = str(fc.get("course", ""))
			series = str(fc.get("series", ""))
			mode = int(fc.get("mode", -1))
			weather = str(fc.get("weather", "dry"))
			rain = float(fc.get("rain", 0.0))
	if classes.is_empty():
		return {"kind": "forecast", "title": "Event Predictions", "subtitle": "Run a forecast on the Predict screen first.", "classes": [], "empty": true}
	# fastest class first, GT3 last (top to bottom, or left to right on the stream size): the
	# series' usual order from lap times; a class not known there goes after them, GT classes last
	var order: Array = Predict.series_classes(series)
	var rank := func(c: Dictionary) -> int:
		var i := order.find(c["cls"])
		if i >= 0:
			return i
		return 100 + (50 if str(c["cls"]).to_upper().contains("GT") else 0)
	classes.sort_custom(func(a, b): return rank.call(a) < rank.call(b))
	var series_name := LeagueSettings.series_name(series)
	var sub := PackedStringArray()
	if course != "":
		sub.append(course)
	if series_name != "":
		sub.append(series_name)
	var sp := {"kind": "forecast", "title": "Event Predictions", "subtitle": " · ".join(sub), "classes": classes, "mode": mode,
		"weather": weather, "rain": rain, "rain_swing": rain_check.button_pressed and weather == "mixed",
		"rain_style": str(LeagueSettings.get_value("forecast_rain_style"))}
	if series != "":
		sp["accent"] = LeagueSettings.series_color(series)
	return sp


func _standings_spec() -> Dictionary:
	if source_pick.selected < 0 or champ_pick.selected < 0:
		return {"kind": "standings", "title": "Standings", "subtitle": "No championship results yet.", "rows": [], "empty": true}
	var season := source_pick.get_item_text(source_pick.selected)
	var key := str(champ_pick.get_item_metadata(champ_pick.selected))
	var ch: Dictionary = Reports.season_points(season).get(key, {})
	var rows := []
	for d in ch.get("drivers", {}):
		var e: Dictionary = ch["drivers"][d]
		rows.append({"name": d, "points": e["points"], "wins": e["wins"], "pod": e["pod"], "dropped": e.get("dropped", 0),
			"p2": e.get("p2", 0), "p3": e.get("p3", 0), "poles": e.get("poles", 0), "places": e.get("places", {}),
			"dnfs": e.get("dnfs", 0), "races": e.get("races", 0), "by_round": e.get("by_round", []), "ballast": int(e.get("ballast", -1))})
	var rs: Dictionary = ch.get("rules", LeagueRules.for_season(season, str(ch.get("series", ""))))
	rows.sort_custom(func(a, b): return Reports.standing_ahead(a, b, rs["tie"]))
	# Customise columns: rating in the class now, and the team the driver is in this season
	var team_of := {}
	for t in LeagueSettings.get_value("teams"):
		if int(t.get("season", 0)) == LeagueRules.season_number(season) and str(t.get("cls", "")) == str(ch.get("cls", "")) \
				and LeagueSettings.series_name(str(t.get("series", ""))) == str(ch.get("series", "")):
			for d in t.get("drivers", []):
				team_of[str(d)] = str(t.get("name", ""))
	for r in rows:
		r["rating"] = int(round(float(Elo.ratings.get("%s|%s|race" % [r["name"], ch.get("cls", "")], {}).get("r", 0.0))))
		r["team"] = team_of.get(str(r["name"]), "")
	var drops := LeagueRules.drops_for(rs, int(ch.get("rounds", 0)))
	var note := "After %d round%s" % [int(ch.get("rounds", 0)), "" if int(ch.get("rounds", 0)) == 1 else "s"]
	if drops > 0:
		note += " · worst %d result%s dropped" % [drops, "" if drops == 1 else "s"]
	var code := LeagueSettings.series_code(str(ch.get("series", "")))   # "Sprint" -> "sc"
	# success ballast for the next race: while the season still has races to run, in classes that carry it
	var show_ballast := not LeagueRules.ballast_class(rs, str(ch.get("cls", ""))).is_empty() \
		and (code == "" or int(ch.get("rounds", 0)) < int(rs["rounds"]))
	var sp := {"kind": "standings", "title": "%s standings" % LeagueSettings.label(key), "subtitle": season, "rows": rows,
		"rounds_note": note, "empty": rows.is_empty(), "show_dropped": drops > 0, "show_ballast": show_ballast,
		"tags": {"season": season, "series": str(ch.get("series", "")), "class": LeagueSettings.label(str(ch.get("cls", ""))),
			"rounds": str(int(ch.get("rounds", 0)))}}
	_page_spec(sp, rows.size(), note)
	if code != "":
		sp["accent"] = LeagueSettings.series_color(code)
	return sp


func _cars_spec() -> Dictionary:
	if source_pick.selected < 0:
		return {"kind": "cars", "title": "Which car is quick?", "subtitle": "No league races with lap data yet.", "empty": true}
	var cls := str(source_pick.get_item_metadata(source_pick.selected))
	var season := str(champ_pick.get_item_metadata(champ_pick.selected)) if champ_pick.selected >= 0 else ""
	var sp := CarBalance.graphic(cls, season)
	sp["kind"] = "cars"
	sp["title"] = "Which car is quick?"
	sp["subtitle"] = "%s car balance · %s" % [LeagueSettings.label(cls), season if season != "" else "all seasons"]
	if bool(sp["empty"]):
		sp["subtitle"] += " · fewer than two cars with lap data"
	return sp


func _ranks_spec() -> Dictionary:
	if source_pick.selected < 0:
		return {"kind": "ranks", "title": "Driver ranks", "subtitle": "No ranked drivers yet.", "tiers": [], "empty": true}
	var cls := str(source_pick.get_item_metadata(source_pick.selected))
	var data: Dictionary = Ranks.all().get(cls, {})
	var tiers := LeagueSettings.ranks()
	var out := []
	for t in range(tiers.size() - 1, -1, -1):
		var names := []
		for d in data:
			if int(data[d]["tier"]) == t and not data[d]["inactive"]:
				names.append(d)
		names.sort_custom(func(a, b): return float(data[a]["rating"]) > float(data[b]["rating"]))
		var info_rows := []
		if not (customise.live().get("columns", []) as Array).is_empty():   # figures beside the names
			for d in names:
				var rs := RaceGraphics.races_of(str(d), cls)
				info_rows.append({"rating": str(roundi(float(data[d]["rating"]))), "races": "%d race%s" % [rs.size(), "" if rs.size() == 1 else "s"],
					"wins": "%d win%s" % [rs.filter(func(r): return int(r["pos"]) == 1).size(), "" if rs.filter(func(r): return int(r["pos"]) == 1).size() == 1 else "s"],
					"last": "P%d" % int(rs[-1]["pos"]) if not rs.is_empty() else ""})
		out.append({"name": tiers[t]["name"], "color": tiers[t]["color"], "drivers": names, "info": info_rows})
	var idle := int(LeagueSettings.get_value("rank_inactive_days"))
	return {"kind": "ranks", "title": "%s ranks" % LeagueSettings.label(cls), "subtitle": "Active ranked drivers, best rated first",
		"tiers": out, "rounds_note": ("Drivers who have not raced for %d days are left out." % idle) if idle > 0 else ""}


# A driver's card for one class (cls "" = their main class: the one with the most duels). Races,
# wins, podiums, ratings and grades are all from that class.
func _driver_spec(nm: String, cls := "") -> Dictionary:
	var duels := _class_duels(nm)
	var main := cls
	if main == "":
		for c in duels:
			if main == "" or duels[c] > duels[main]:
				main = c
	var ranks := []
	for c in duels:
		var rk := Ranks.of(nm, c)
		if int(rk["tier"]) >= 0 and not rk["inactive"]:
			ranks.append({"cls": c, "name": rk["name"], "color": rk["color"]})
	var races := 0
	var wins := 0
	var pods := 0
	for ev in Elo.history:
		for c in ev["changes"]:
			if c["sess"] == "race" and Elo.resolve(str(c["driver"])) == nm and (main == "" or c["cls"] == main):
				races += 1
				wins += 1 if int(c["pos"]) == 1 else 0
				pods += 1 if int(c["pos"]) <= 3 else 0
	var stats := [["%s races" % LeagueSettings.label(main) if main != "" else "Races", races], ["Wins", wins], ["Podiums", pods]]
	if main != "":
		stats.append(["Race rating", roundi(float(Elo.ratings.get("%s|%s|race" % [nm, main], {"r": Elo.START})["r"]))])
		stats.append(["Quali rating", roundi(float(Elo.ratings.get("%s|%s|quali" % [nm, main], {"r": Elo.START})["r"]))])
		stats.append(["Class", LeagueSettings.label(main)])
	var grades := []
	if main != "":
		for g in DriverGrades.driver(nm, main):
			if int(g["grade"]) > 0:
				grades.append({"name": g["name"], "grade": g["grade"]})
	var strong := []
	var weak := []
	var wet := ""
	if main != "":
		var fit := DriverTrackFit.fit(nm, main)
		strong = fit.get("consistency", {}).get("strong", [])
		weak = fit.get("consistency", {}).get("weak", [])
		var w := WetWeather.verdict(WetWeather.of(nm, main))
		if w.contains("in the wet"):
			wet = w
	return {"kind": "driver", "title": nm, "subtitle": "Driver card", "ranks": ranks, "stats": stats, "stat_pool": RaceGraphics.stats(nm, main), "grades": grades,
		"grade_class": main, "strong": strong, "weak": weak, "wet": wet}


# Every driver name on an image as people expect to read it (Elo.pretty): "DAN POULIN" -> "Dan
# Poulin", "David Carter#4131" -> "David Carter". The data keeps the names as stored.
func _pretty_spec(sp: Dictionary) -> Dictionary:
	var out := sp.duplicate(true)
	match str(out.get("kind", "")):
		"forecast":
			for c in out.get("classes", []):
				for r in c["rows"]:
					r["name"] = Elo.pretty(str(r["name"]))
		"standings", "season":
			if not bool(out.get("team_mode", false)):   # team names are shown as typed
				for r in out.get("rows", []):
					r["name"] = Elo.pretty(str(r["name"]))
		"ranks":
			for t in out.get("tiers", []):
				t["drivers"] = t["drivers"].map(func(n): return Elo.pretty(str(n)))
		"driver":
			if customise.title_edit.text.strip_edges() == "":
				out["title"] = Elo.pretty(str(out.get("title", "")))
		"track":
			for w in out.get("winners", []):
				w[1] = Elo.pretty(str(w[1]))
			for w in out.get("watch", []):
				var parts := str(w[1]).split("  ")   # "Name  47%" from a forecast
				parts[0] = Elo.pretty(parts[0])
				w[1] = "  ".join(parts)
	return out


# ---------- background ----------
func _set_background(path: String) -> void:
	_show_bg_name(path)
	_save_ui("background", path)
	_render()


func _show_bg_name(path: String) -> void:
	_bg_file = path
	bg_path.text = path.get_file()
	bg_path.tooltip_text = path if path != "" else "A photo shown behind everything, under the league purple. Remembered until you change it."


func _background() -> Variant:
	var path := _bg_file
	if path == "":
		return null
	return _read_once(_bg_cache, path, func():
		var img := Image.load_from_file(path) if FileAccess.file_exists(path) else null
		if img != null and not img.is_empty():
			return ImageTexture.create_from_image(img)
		notice.emit("Could not open the background photo %s." % path.get_file())
		return null)


func _save_ui(key: String, value: Variant) -> void:
	_save_ui_section("graphics", key, value)


func _save_ui_section(section: String, key: String, value: Variant) -> void:
	var cfg := ConfigFile.new()
	cfg.load(UI_CFG)
	cfg.set_value(section, key, value)
	cfg.save(UI_CFG)


# ---------- all driver cards of a class ----------
func _fill_batch() -> void:
	var keep := [batch_series.get_item_text(batch_series.selected) if batch_series.selected >= 0 else "",
		batch_class.get_item_text(batch_class.selected) if batch_class.selected >= 0 else "",
		batch_season.get_item_text(batch_season.selected) if batch_season.selected >= 0 else ""]
	batch_series.clear()
	batch_series.add_item("All series")
	batch_series.set_item_metadata(0, "")
	var names: Dictionary = LeagueSettings.get_value("series_names")
	for code in names:
		batch_series.add_item(str(names[code]))
		batch_series.set_item_metadata(batch_series.item_count - 1, str(code))
	batch_class.clear()
	var classes := {}
	for b in Elo.boards():
		classes[b[0]] = true
	var cl := classes.keys()
	cl.sort()
	for c in cl:
		batch_class.add_item(LeagueSettings.label(str(c)))
		batch_class.set_item_metadata(batch_class.item_count - 1, c)
	batch_season.clear()
	var seasons := Elo.seasons()
	for i in range(seasons.size() - 1, -1, -1):   # newest first
		batch_season.add_item(str(seasons[i]))
		batch_season.set_item_metadata(batch_season.item_count - 1, str(seasons[i]))
	batch_season.add_item("All seasons")
	batch_season.set_item_metadata(batch_season.item_count - 1, "")
	var obs := [batch_series, batch_class, batch_season]
	for k in 3:
		for i in obs[k].item_count:
			if obs[k].get_item_text(i) == keep[k]:
				obs[k].select(i)
	_update_batch_count()


# Drivers who raced the class in the series and season, alphabetical.
func batch_drivers(series: String, cls: String, season: String) -> Array:
	var seen := {}
	for ev in Elo.history:
		if series != "" and Elo.series_code(str(ev["file"])) != series:
			continue
		if season != "" and Elo.season_of(ev) != season:
			continue
		for c in ev["changes"]:
			if c["sess"] == "race" and c["cls"] == cls:
				seen[Elo.resolve(str(c["driver"]))] = true
	var out := seen.keys()
	out.sort_custom(func(a, b): return str(a).to_lower() < str(b).to_lower())
	return out


func _batch_choice() -> Array:
	return [str(batch_series.get_item_metadata(batch_series.selected)) if batch_series.selected >= 0 else "",
		str(batch_class.get_item_metadata(batch_class.selected)) if batch_class.selected >= 0 else "",
		str(batch_season.get_item_metadata(batch_season.selected)) if batch_season.selected >= 0 else ""]


func _update_batch_count() -> void:
	var ch := _batch_choice()
	var n := batch_drivers(ch[0], ch[1], ch[2]).size() if ch[1] != "" else 0
	batch_btn.text = "Save %d driver card%s" % [n, "" if n == 1 else "s"]
	batch_btn.disabled = n == 0 or _batch_running


func _save_batch() -> void:
	if _batch_running:
		return
	var ch := _batch_choice()
	var drivers := batch_drivers(ch[0], ch[1], ch[2])
	if drivers.is_empty():
		return
	_batch_running = true
	batch_btn.disabled = true
	# s6_r4/Enduro/Driver Cards/GT3/ (all seasons: a folder of their own)
	var dir := _out_dir().path_join(_round_folder(ch[2], ch[0]) if ch[2] != "" else "all_seasons")
	dir = dir.path_join(_series_name(ch[0])).path_join(CATEGORY["driver"]).path_join(LeagueSettings.label(ch[1]))
	DirAccess.make_dir_recursive_absolute(dir)
	var size_px: Vector2i = FORMATS[maxi(format_pick.selected, 0)][1]
	viewport.size = size_px
	var saved := 0
	for i in drivers.size():
		if shell != null:
			shell.progress(i, drivers.size(), "Driver cards: %d of %d (%s)" % [i + 1, drivers.size(), drivers[i]])
		var sp := _driver_spec(str(drivers[i]), ch[1])
		sp["size"] = size_px
		sp["brand"] = _brand()
		sp["background"] = _background()
		sp["tint"] = tint_slider.value
		card.set_spec(customise.apply(_pretty_spec(sp), _choice()))
		await RenderingServer.frame_post_draw
		await RenderingServer.frame_post_draw
		var img := viewport.get_texture().get_image()
		if img != null and img.save_png(dir.path_join("%s%s.png" % [_slug(Elo.pretty(str(drivers[i]))), _size_suffix()])) == OK:
			saved += 1
	if shell != null:
		shell.progress_done()
	_batch_running = false
	_update_batch_count()
	_render()
	notice.emit("Saved %d driver cards in %s" % [saved, dir])
	OS.shell_open(dir)


# ---------- saving ----------
# Saved images are filed the way they go to the broadcaster:
#   Grid Ledger/Graphics/s6_r4/Enduro/Standings/enduro_gt3_standings_p1.png
# round folder / series / kind of graphic / a descriptive name. The round folder is the round the
# image is for: s6_r5 for the round 5 forecast, track card and title fight (calendar round at that
# track, else the next one), s6_r4 for standings, ranks and driver cards after round 4 and for the
# round 4 recap.
# Saving again replaces the file of the same name.
const CATEGORY := {"forecast": "Forecast", "standings": "Standings", "teams": "Standings",
	"season": "Championship Scenario", "team_season": "Championship Scenario", "season_recap": "Season Recap", "story": "Season Story", "track": "Track", "driver": "Driver Cards", "ranks": "Ranks", "recap": "Recap", "result": "Race Result", "grid": "Starting Grid", "h2h": "Head to Head", "rounds": "Round by Round", "cars": "Car Balance"}


static func _slug(s: String) -> String:
	return s.strip_edges().to_lower().replace(" ", "_").replace("-", "_").validate_filename()


func _series_name(code: String) -> String:
	if code == "":
		return "League"
	return LeagueSettings.series_name(code)


# "s6_r4": the season and the last round a series (or any series) has run in it (the latest
# season when `season` is "").
func _round_folder(season: String, code: String) -> String:
	if season == "":
		season = _latest_season()
	return AppPaths.round_folder(season, _rounds_run(season, code))


# The round a series races next: the calendar round at `course` when the calendar has it, else
# the one after the last round run (round 1 of the next season once a season is complete).
func _next_round_folder(code: String, course := "") -> String:
	var season := _latest_season()
	var n := int(season.trim_prefix("Season").strip_edges())
	var done := _rounds_run(season, code)
	if course != "":
		for c in LeagueSettings.calendar_for(code, n):
			if str(c.get("course", "")) == course and int(c["round"]) > done:
				return AppPaths.round_folder(season, int(c["round"]))
	if code != "" and n > 0 and done >= LeagueSettings.season_rounds(code, n):
		return AppPaths.round_folder("Season %d" % (n + 1), 1)
	return AppPaths.round_folder(season, done + 1)


func _latest_season() -> String:
	var list := _championship_seasons()
	return list[0] if not list.is_empty() else "Season"


# Newest first, only seasons with a championship race: a one-off event run before a season starts
# (s7-x1-r) does not make that season the latest one.
func _championship_seasons() -> Array:
	var out := []
	var seasons := Elo.seasons()
	for i in range(seasons.size() - 1, -1, -1):
		if not Reports.season_points(str(seasons[i])).is_empty():
			out.append(str(seasons[i]))
	return out


func _rounds_run(season: String, code: String) -> int:
	var rounds := 0
	var sname := _series_name(code)
	var champs := Reports.season_points(season)
	for k in champs:
		if code == "" or str(champs[k].get("series", "")) == sname:
			rounds = maxi(rounds, int(champs[k].get("rounds", 0)))
	return rounds


# Where the image on screen goes: [folder, file name without page or format part].
func _save_target() -> Array:
	var kind := _kind()
	var season := ""
	var code := ""
	var base := kind
	var next_dir := ""   # set for graphics about the next race (forecast, track, title fight)
	if kind.begins_with("custom:"):   # <season>/Custom/<its name>.png (an id has a colon: not allowed in a file name)
		var sea := _season_now()
		var gname := _slug(str(CustomGraphic.find(kind.substr(7)).get("name", "")))
		return [_out_dir().path_join(_slug(sea) if sea != "" else "all_seasons").path_join("Custom"), gname if gname != "" else "custom_graphic"]
	match kind:
		"standings", "teams", "season", "team_season", "season_recap", "story":
			season = source_pick.get_item_text(source_pick.selected) if source_pick.selected >= 0 else ""
			var key := str(champ_pick.get_item_metadata(champ_pick.selected)) if champ_pick.selected >= 0 else ""
			var ch: Dictionary = Reports.season_points(season).get(key, {})
			code = LeagueSettings.series_code(str(ch.get("series", "")))
			var cls := _slug(LeagueSettings.label(str(ch.get("cls", key)))) if key != SeasonStory.ALL else "all_championships"
			var sname := _slug(_series_name(code))
			base = {"standings": "%s_%s_standings" % [sname, cls], "teams": "%s_%s_team_standings" % [sname, cls],
				"season": "%s_title_fight" % cls, "team_season": "%s_team_title_fight" % cls,
				"season_recap": "%s_%s_season_recap" % [sname, cls],
				"story": "%s_%s_season_story" % [_slug(Elo.pretty(_story_driver())), cls]}[kind]
			if kind == "season" or kind == "team_season":   # about what comes next: the next round's folder
				var total := LeagueSettings.season_rounds(code, LeagueRules.season_number(season))
				var done := int(ch.get("rounds", 0))
				next_dir = AppPaths.round_folder(season, done + 1 if done < total else done)
		"forecast":
			var src := int(source_pick.get_item_metadata(source_pick.selected)) if source_pick.selected >= 0 else -1
			var course := ""
			if src >= 0:
				var g: Array = _saved_forecast_groups()[src]
				code = str(g[0].get("series", "")) if not g.is_empty() else ""
				course = str(g[0].get("course", "")) if not g.is_empty() else ""
			elif shell != null and shell.predict_view != null:
				code = str(shell.predict_view._current_series())
				var tp: OptionButton = shell.predict_view.track_pick
				if tp.selected > 0:
					course = tp.get_item_text(tp.selected)
			base = "event_predictions"
			next_dir = _next_round_folder(code, course)
		"track":
			code = str(champ_pick.get_item_metadata(champ_pick.selected)) if champ_pick.selected >= 0 else ""
			base = _slug(source_pick.get_item_text(source_pick.selected)) if source_pick.selected >= 0 else "track"
			next_dir = _next_round_folder(code, source_pick.get_item_text(source_pick.selected) if source_pick.selected >= 0 else "")
		"driver":
			base = _slug(Elo.pretty(source_pick.get_item_text(source_pick.selected))) if source_pick.selected >= 0 else "driver"
		"result", "grid":
			var ev := RaceGraphics.event(_picked(source_pick))
			var only := _picked(champ_pick)
			base = {"result": "race_result", "grid": "starting_grid"}[kind] if only == "" else "%s_%s" % [_slug(LeagueSettings.label(only)), {"result": "race_result", "grid": "starting_grid"}[kind]]
			if not ev.is_empty():
				var sname := Elo.series_of(ev)
				return [_out_dir().path_join(AppPaths.round_folder(Elo.season_of(ev), RaceGraphics.round_no(ev))).path_join(sname if sname != "" else "League").path_join(CATEGORY[kind]), base]
		"h2h":
			season = _choice()
			code = LeagueSettings.series_code(str(Reports.season_points(season).get(_picked(champ_pick), {}).get("series", "")))
			base = "%s_vs_%s" % [_slug(Elo.pretty(_picked(fc_pick))), _slug(Elo.pretty(_picked(vs_pick)))]
		"rounds":
			season = _choice()
			code = LeagueSettings.series_code(_picked(champ_pick))
			base = "%s_round_by_round" % _slug(_picked(champ_pick))
		"recap":
			# the race's own round folder: s6_r4/Enduro/Recap/race_recap.png (or gt3_race_recap)
			var file := str(source_pick.get_item_metadata(source_pick.selected)) if source_pick.selected >= 0 else ""
			var rc := RaceRecap.build(file) if file != "" else {}
			var only := str(champ_pick.get_item_metadata(champ_pick.selected)) if champ_pick.selected >= 0 else ""
			base = "race_recap" if only == "" else "%s_race_recap" % _slug(LeagueSettings.label(only))
			if not rc.is_empty():
				var sname := str(rc["series"])
				var rdir := AppPaths.round_folder(str(rc["season"]), int(rc["round"]))
				return [_out_dir().path_join(rdir).path_join(sname if sname != "" else "League").path_join(CATEGORY["recap"]), base]
		"cars":
			var sea := str(champ_pick.get_item_metadata(champ_pick.selected)) if champ_pick.selected >= 0 else ""
			base = "%s_car_balance_%s" % [_slug(source_pick.get_item_text(source_pick.selected)) if source_pick.selected >= 0 else "cars",
				_slug(sea) if sea != "" else "all_seasons"]
		"ranks":
			base = "%s_ranks" % _slug(LeagueSettings.label(source_pick.get_item_text(source_pick.selected))) if source_pick.selected >= 0 else "ranks"
	var rdir := next_dir if next_dir != "" else _round_folder(season, code)
	var dir := _out_dir().path_join(rdir).path_join(_series_name(code)).path_join(CATEGORY.get(kind, "Other"))
	return [dir, base]


# Post / story sizes get their own ending so they never overwrite the stream image; standings say
# how many places they show ("_top10" on a post, "_top15" on a story).
func _size_suffix() -> String:
	var size_px: Vector2i = FORMATS[maxi(format_pick.selected, 0)][1]
	if size_px.x > size_px.y:
		return "_overlay" if format_pick.selected == OVERLAY_FORMAT else ""
	var story := size_px == Vector2i(1080, 1920)
	if _kind() == "standings" or _kind() == "teams":
		var own := int(customise.live().get("rows", 0))   # rows set under Customise
		return "_top%d%s" % [own, "_story" if story else ""] if own > 0 else ("_top15" if story else "_top10")
	return "_story" if story else "_post"


func _out_dir() -> String:
	return AppPaths.graphics()


func _save() -> void:
	builder.selected = -1   # no edit outline on the saved image
	_render()
	var pages := int(card.spec.get("pages", 1)) if _kind() in PAGED_KINDS and batch_pages.button_pressed else 1
	var page_list := range(pages) if pages > 1 else [maxi(page_pick.selected, 0)]
	if _kind() in TICK_KINDS:
		page_list = _ticked_pages()
		pages = page_list.size()
		if pages == 0:
			return
	var keep := page_pick.selected
	var target := _save_target()
	var dir: String = target[0]
	DirAccess.make_dir_recursive_absolute(dir)
	var paged := int(card.spec.get("pages", 1)) > 1   # stream standings: pages, also when saving one
	var saved := 0
	var last := ""
	var err := OK
	for p in page_list:   # paged standings: every page, same name with _p1, _p2...
		if pages > 1 or _kind() in TICK_KINDS:
			page_pick.select(p)
			_render()
		await RenderingServer.frame_post_draw
		await RenderingServer.frame_post_draw
		var img := await _straight(viewport.get_texture()) if viewport.transparent_bg else viewport.get_texture().get_image()
		var page_part := ""
		if paged:
			page_part = "_p%d" % (int(p) + 1)
			if _kind() in TICK_KINDS:   # "_p2_timeline"
				page_part += "_" + _slug(str(_page_names()[int(p)]))
		var path := dir.path_join("%s%s%s.png" % [target[1], page_part, _size_suffix()])
		last = path
		err = img.save_png(path)
		if err != OK:
			break
		saved += 1
	if pages > 1 or _kind() in TICK_KINDS:
		page_pick.select(keep)
		_render()
	if err == OK:
		notice.emit("Saved %s" % (last if pages <= 1 else "%d pages in %s" % [saved, dir]))
		OS.shell_open(dir)
	else:
		notice.emit("Could not save the image (error %d)." % err)


# ---------- the Image list: built-in kinds and custom graphics (★), in the league's order ----------
func _fill_kinds() -> void:
	var keep := _kind() if kind_pick.selected >= 0 else ""
	kind_pick.clear()
	var order: Array = LeagueSettings.get_value("graphic_order") if LeagueSettings.get_value("graphic_order") is Array else []
	var entries := []   # [id, label, group]
	for k in KINDS:
		entries.append([k[0], k[1], k[2]])
	for g in CustomGraphic.all():
		entries.append(["custom:" + str(g["id"]), "★ " + str(g.get("name", "Custom graphic")), "Custom"])
	if order.is_empty():
		var last_group := ""
		for e in entries:
			if e[2] != last_group:
				kind_pick.add_separator(e[2])
				last_group = e[2]
			kind_pick.add_item(e[1])
			kind_pick.set_item_metadata(kind_pick.item_count - 1, e[0])
	else:   # arranged: the order saved, anything new at the end
		entries.sort_custom(func(a, b):
			var ia := order.find(a[0])
			var ib := order.find(b[0])
			return (ia if ia >= 0 else 999) < (ib if ib >= 0 else 999))
		for e in entries:
			kind_pick.add_item(e[1])
			kind_pick.set_item_metadata(kind_pick.item_count - 1, e[0])
	var i := kind_index(keep) if keep != "" else -1
	if i >= 0:
		kind_pick.select(i)


# Arrange list: drag the entries into the order wanted.
class DragList extends ItemList:
	func _get_drag_data(at: Vector2) -> Variant:
		var i := get_item_at_position(at, true)
		if i < 0:
			return null
		var l := Label.new()
		l.text = get_item_text(i)
		set_drag_preview(l)
		return {"drag_item": i}

	func _can_drop_data(_at: Vector2, data: Variant) -> bool:
		return data is Dictionary and data.has("drag_item")

	func _drop_data(at: Vector2, data: Variant) -> void:
		var to := get_item_at_position(at, true)
		if to < 0:
			to = item_count - 1
		move_item(int(data["drag_item"]), to)
		select(to)


func _arrange() -> void:
	var dlg := ConfirmationDialog.new()
	dlg.title = "Arrange the Image list"
	dlg.ok_button_text = "Save order"
	var v := VBoxContainer.new()
	v.add_child(Ui.muted("Drag the graphics into the order you want. ★ = your custom graphics."))
	var list := DragList.new()
	list.custom_minimum_size = Vector2(380, 420)
	for i in kind_pick.item_count:
		if kind_pick.is_item_separator(i):
			continue
		list.add_item(kind_pick.get_item_text(i))
		list.set_item_metadata(list.item_count - 1, kind_pick.get_item_metadata(i))
	v.add_child(list)
	dlg.add_child(v)
	dlg.add_button("Back to groups", true, "groups")
	dlg.custom_action.connect(func(_a):
		_save_order([])
		dlg.hide())
	dlg.confirmed.connect(func():
		var ids := []
		for i in list.item_count:
			ids.append(str(list.get_item_metadata(i)))
		_save_order(ids))
	dlg.visibility_changed.connect(func():
		if not dlg.visible:
			dlg.queue_free())
	add_child(dlg)
	dlg.popup_centered()


func _save_order(ids: Array) -> void:
	LeagueSettings.save_keys({"graphic_order": ids})
	_fill_kinds()


# An overlay opens in the overlay size, anything else out of it.
func _match_format() -> void:
	if builder.graphic.has("overlay"):
		if format_pick.selected != OVERLAY_FORMAT:
			_format_before = maxi(format_pick.selected, 0)
			format_pick.select(OVERLAY_FORMAT)
	elif format_pick.selected == OVERLAY_FORMAT:
		format_pick.select(_format_before)


var _format_before := 0


# One published overlay as an image with real transparency (overlay_pack.gd).
func render_overlay(g: Dictionary) -> Image:
	var kind := "custom:" + str(g["id"])
	var sp := CustomGraphic.spec(g, _latest_season())
	sp["size"] = Vector2i(1920, 1080)
	sp["brand"] = _brand()
	sp["background"] = null
	sp["overlay"] = g["overlay"]
	viewport.size = sp["size"]
	viewport.transparent_bg = true
	card.set_spec(customise.apply_saved(sp, kind))
	await RenderingServer.frame_post_draw
	await RenderingServer.frame_post_draw
	return await _straight(viewport.get_texture())


# A see-through viewport's picture with its colours put back to full strength (they come out
# multiplied by their alpha, which darkens edges in every other program).
func _straight(tex: Texture2D) -> Image:
	var vp := SubViewport.new()
	vp.size = viewport.size
	vp.transparent_bg = true
	vp.disable_3d = true
	vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	var t := TextureRect.new()
	t.texture = tex
	var sh := Shader.new()
	sh.code = "shader_type canvas_item;\nrender_mode unshaded, blend_disabled;\nvoid fragment() { vec4 c = texture(TEXTURE, UV); COLOR = vec4(c.a > 0.0 ? c.rgb / c.a : vec3(0.0), c.a); }"
	var m := ShaderMaterial.new()
	m.shader = sh
	t.material = m
	vp.add_child(t)
	add_child(vp)
	await RenderingServer.frame_post_draw
	await RenderingServer.frame_post_draw
	var img := vp.get_texture().get_image()
	vp.queue_free()
	return img


# "+ New custom graphic": blank or from a template.
func _new_menu() -> MenuButton:
	var m := MenuButton.new()
	m.text = "+ New custom graphic"
	m.flat = false
	var pop := m.get_popup()
	for t in GraphicBuilder.TEMPLATES:
		pop.add_item(t)
	pop.add_separator("Stream overlay")
	for t in GraphicBuilder.OVERLAYS:
		pop.add_item(t)
	pop.index_pressed.connect(func(i):
		if i > GraphicBuilder.TEMPLATES.size():
			new_overlay(pop.get_item_text(i))
		else:
			_new_custom(pop.get_item_text(i)))
	return m


# The championship templates start on: the one shown now, else the first of the latest season.
func _champ_now() -> String:
	var key := _picked(champ_pick) if _kind() in ["standings", "season", "season_recap", "story", "h2h"] else ""
	var champs := Reports.season_points(_latest_season())
	if champs.has(key) or champs.is_empty():
		return key if champs.has(key) else ""
	var keys: Array = champs.keys()
	keys.sort()
	return str(keys[0])


func _new_custom(template := "Blank") -> void:
	builder.flush()
	_show_custom(GraphicBuilder.create(template, _champ_now()))
	builder.name_edit.grab_focus()
	builder.name_edit.select_all()


func new_overlay(template: String) -> void:
	builder.flush()
	_show_custom(GraphicBuilder.create_overlay(template, _champ_now()))


func _show_custom(id: String, season := "") -> void:
	_fill_kinds()
	open_kind("custom:" + id)
	for i in source_pick.item_count:
		if season != "" and source_pick.get_item_text(i) == season and source_pick.selected != i:
			source_pick.select(i)
			source_pick.item_selected.emit(i)


# "Turn into a custom graphic": the graphic shown, as blocks that can each be changed.
func _convert() -> void:
	_flush_edits()
	var g := _to_blocks()
	if g.is_empty():
		return
	var season := str(g["season"])
	g.erase("season")
	var id := GraphicBuilder.add(g)
	_show_custom(id, season)
	notice.emit("Copied as \"%s\". The original is unchanged." % g["name"])


func _to_blocks() -> Dictionary:
	var sp: Dictionary = card.spec
	if bool(sp.get("empty", false)):
		return {}
	var out := {"name": str(sp["title"]), "champ": "", "race": "", "season": _choice()}
	var cols = customise.live().get("columns", null)
	var with := func(b: Dictionary) -> Dictionary:   # the data picked under Customise goes along
		if cols != null:
			b["columns"] = (cols as Array).duplicate()
		return b
	var shown := int(customise.live().get("rows", 0))
	match _kind():
		"result", "grid", "recap":
			var ev := RaceGraphics.event(_picked(source_pick))
			out["season"] = Elo.season_of(ev)
			out["race"] = str(ev["file"])
			var only := _picked(champ_pick)
			var of := func(cls: String) -> String: return ("%s %s" % [Elo.series_of(ev), cls]).strip_edges()
			if only != "" and Reports.season_points(out["season"]).has(of.call(only)):
				out["champ"] = of.call(only)
			if _kind() == "result":
				out["blocks"] = [with.call({"type": "result", "rows": shown})]
			elif _kind() == "grid":
				out["blocks"] = [with.call({"type": "grid"})]
			else:
				var list := []
				for cls in RaceGraphics.classes_of(ev, "race"):
					if only == "" or cls == only:
						var own: String = of.call(cls) if Reports.season_points(out["season"]).has(of.call(cls)) else ""
						var race: String = out["race"] if own != "" else ""
						list.append({"type": "result", "rows": 3, "columns": ["gap", "grid"], "champ": own, "race": race, "heading": LeagueSettings.label(cls)})
						list.append(with.call({"type": "highlights", "rows": 4, "champ": own, "race": race}))
						if own == "":   # a one-off: every class is in the first pair
							list[0]["heading"] = ""
							break
				out["blocks"] = list
		"h2h":
			out["champ"] = _picked(champ_pick)
			out["blocks"] = [with.call({"type": "h2h", "a": _picked(fc_pick), "b": _picked(vs_pick), "by_round": true})]
		"standings":
			out["champ"] = _picked(champ_pick)
			out["blocks"] = [with.call({"type": "standings", "rows": shown if shown > 0 else 10})]
		"rounds":
			for k in Reports.season_points(_choice()):   # any championship of the series
				if str(Reports.season_points(_choice())[k]["series"]) == _picked(champ_pick):
					out["champ"] = k
			out["blocks"] = [with.call({"type": "rounds", "tiles": true})]
		"driver", "story":
			var nm := _story_driver() if _kind() == "story" else source_pick.get_item_text(source_pick.selected)
			var cls := str(sp.get("grade_class", "")) if _kind() == "driver" else ""
			out["season"] = _choice() if _kind() == "story" else _latest_season()
			var champs := Reports.season_points(out["season"])
			for k in champs:   # the championship the driver raced in
				if champs[k]["drivers"].has(nm) and (cls == "" or str(champs[k]["cls"]) == cls) and (out["champ"] == "" or k == _picked(champ_pick)):
					out["champ"] = k
			if out["champ"] == "":
				notice.emit("%s raced in no championship of %s, so there is nothing to build blocks from." % [Elo.pretty(nm), out["season"]])
				return {}
			var tiles := {"type": "driver", "driver": nm, "grades": _kind() == "driver"}
			if cols != null and not (cols as Array).has("auto"):
				tiles["columns"] = (cols as Array).duplicate()
			out["blocks"] = [tiles, {"type": "driver_rounds", "driver": nm, "heading": "Round by round"}]
			if _kind() == "story":
				out["blocks"].push_front({"type": "text", "style": "normal", "text": str(sp.get("headline", ""))})
				out["blocks"].append({"type": "chart", "champ": "", "top": 5, "heading": "Points"})
		"ranks":
			out["season"] = ""
			var cls := _picked(source_pick)
			var title := CustomGraphic.champ_table("ranks", {"season": "", "champ": "", "cls": cls})
			out["blocks"] = [{"type": "table", "report": "ranks", "table": title, "columns": ["Pos", "Driver", "Rank", "Rating"], "sort": "", "desc": true, "rows": 15, "bar": ""}]
	return out


# A click on a block in the picture opens it in the builder.
func _preview_input(ev: InputEvent) -> void:
	if not (ev is InputEventMouseButton and ev.pressed and ev.button_index == MOUSE_BUTTON_LEFT) or builder.graphic.is_empty():
		return
	var px := Vector2(viewport.size)
	var k := minf(preview.size.x / px.x, preview.size.y / px.y)
	var at: Vector2 = (ev.position - (preview.size - px * k) / 2.0) / k
	for i in card.block_nodes:
		var n: Control = card.block_nodes[i]
		if is_instance_valid(n) and n.get_global_rect().has_point(at):
			builder.select(i)
			_show_block.call_deferred()
			return


# Scrolls the panel to the block being edited.
func _show_block() -> void:
	await get_tree().process_frame
	var i := builder.selected
	if i >= 0 and i < builder.block_box.get_child_count():
		(get_child(0) as ScrollContainer).ensure_control_visible(builder.block_box.get_child(i))


# Custom graphics can hold more than the image has room for: say so in the builder.
func _check_overflow() -> void:
	await get_tree().process_frame
	builder.show_overflow(card.overflow())


# Edits wait a moment before they are written: write them now (leaving the screen, closing the app).
func _flush_edits() -> void:
	builder.flush()
	customise.flush()


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST or what == NOTIFICATION_EXIT_TREE:
		_flush_edits()


func _choice() -> String:
	return source_pick.get_item_text(source_pick.selected) if source_pick.selected >= 0 else ""


# The season picked for a custom graphic ("" = all seasons, the first item).
func _season_now() -> String:
	return source_pick.get_item_text(source_pick.selected) if source_pick.selected > 0 else ""


# Track card for a one-off event: a tick per class taking part (shared with the Predict screen's
# one-off ticks, Settings "oneoff_classes"). None ticked: the classes with telemetry at the track.
func _fill_oneoff_ticks() -> void:
	Ui.clear(oneoff_ticks)
	var on_kind := _kind() == "track" and champ_pick.selected >= 0 and str(champ_pick.get_item_metadata(champ_pick.selected)) == LeagueSettings.ONEOFF
	oneoff_ticks.visible = on_kind
	if not on_kind:
		return
	oneoff_ticks.add_child(Ui.muted("Classes taking part"))
	var ticked: Array = LeagueSettings.get_value("oneoff_classes")
	var all := Profiles.classes().duplicate()
	all.sort_custom(func(a, b): return Predict.class_rank(str(a)) < Predict.class_rank(str(b)))
	for c in all:
		var cb := CheckBox.new()
		cb.text = LeagueSettings.label(str(c))
		cb.button_pressed = ticked.has(c)
		cb.toggled.connect(func(t):
			var list: Array = (LeagueSettings.get_value("oneoff_classes") as Array).duplicate()
			if t and not list.has(c):
				list.append(c)
			elif not t:
				list.erase(c)
			LeagueSettings.save_keys({"oneoff_classes": list})
			_render())
		oneoff_ticks.add_child(cb)
