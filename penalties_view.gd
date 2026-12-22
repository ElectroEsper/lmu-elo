class_name PenaltiesView
extends VBoxContainer
## "Penalties" screen: steward decisions applied to a race after it was rated. Time penalties
## (re-sorted by laps, then time + penalty), dropped positions and disqualifications. The original
## result stays in the event file; every penalty can be undone. Applying or undoing replays all
## events (Elo.set_race_penalties), so ratings, ranks, standings, grades and reports follow.

signal notice(text: String)

var shell: Node   # the main screen: data_changed() after a change

var event_pick := OptionButton.new()
var class_pick := OptionButton.new()
var table := Tree.new()            # the classification as it stands, penalties included
var driver_pick := OptionButton.new()
var type_pick := OptionButton.new()      # the league's penalty types, then "Other penalty"
var effect_pick := OptionButton.new()    # the race penalty: time, places, disqualify, none
var value_spin := SpinBox.new()
var lp_spin := SpinBox.new()             # licence points, this case only
var lp_row := HBoxContainer.new()
var lp_preview := Label.new()
var watch_box := VBoxContainer.new()     # Licence watch
var watch_card := PanelContainer.new()
var match_card := PanelContainer.new()   # past penalties with no type, to match once
var match_box := VBoxContainer.new()
var reason_edit := LineEdit.new()
var preview := Label.new()
var apply_btn := Button.new()
var applied_box := VBoxContainer.new()   # every penalty applied so far, each with Undo

var pen_dialog := FileDialog.new()

var types: Array = []   # Licence.types() as the form and menu were last filled
var row_menu := PopupMenu.new()   # right-click on a driver's row: the league's penalty types
var _menu_driver := ""


func _ready() -> void:
	add_theme_constant_override("separation", 12)
	var bar := HFlowContainer.new()
	bar.add_theme_constant_override("h_separation", 12)
	bar.add_child(Ui.muted("Race"))
	event_pick.custom_minimum_size = Vector2(420, 0)
	event_pick.clip_text = true
	event_pick.item_selected.connect(func(_i):
		_fill_classes()
		_show())
	bar.add_child(event_pick)
	bar.add_child(Ui.muted("Class"))
	class_pick.custom_minimum_size = Vector2(140, 0)
	class_pick.item_selected.connect(func(_i): _show())
	bar.add_child(class_pick)
	add_child(bar)

	var cols := HBoxContainer.new()
	cols.add_theme_constant_override("separation", 20)
	cols.size_flags_vertical = Control.SIZE_EXPAND_FILL
	add_child(cols)
	# the classification
	table.columns = 7
	table.column_titles_visible = true
	table.hide_root = true
	table.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	table.size_flags_vertical = Control.SIZE_EXPAND_FILL
	var titles := ["Pos", "Driver", "Laps", "Time / gap", "Status", "Penalties", "Licence"]
	for i in titles.size():
		table.set_column_title(i, titles[i])
		table.set_column_title_alignment(i, HORIZONTAL_ALIGNMENT_LEFT)
		table.set_column_expand(i, i == 1 or i == 5)
		if i in [0, 2, 3, 4, 6]:
			table.set_column_custom_minimum_width(i, [50, 0, 60, 110, 110, 0, 80][i])
	cols.add_child(table)
	# click a row: that driver in the form; right-click: a quick penalty for them
	table.allow_rmb_select = true
	table.item_selected.connect(func():
		var it := table.get_selected()
		if it != null:
			_pick_driver(str(it.get_metadata(1))))
	table.item_mouse_selected.connect(func(at: Vector2, button: int):
		var it := table.get_selected()
		if it == null or button != MOUSE_BUTTON_RIGHT:
			return
		_menu_driver = str(it.get_metadata(1))
		row_menu.set_item_text(0, Elo.pretty(_menu_driver))
		row_menu.position = Vector2i(table.get_screen_position() + at)
		row_menu.reset_size()
		row_menu.popup())
	row_menu.id_pressed.connect(_quick)
	add_child(row_menu)

	# the form
	var form := VBoxContainer.new()
	form.custom_minimum_size = Vector2(330, 0)
	form.add_theme_constant_override("separation", 8)
	cols.add_child(form)
	var h := Label.new()
	h.text = "ADD A PENALTY"
	h.theme_type_variation = "SectionLabel"
	form.add_child(h)
	form.add_child(Ui.muted("Driver"))
	driver_pick.clip_text = true
	driver_pick.item_selected.connect(func(_i): _update_preview())
	form.add_child(driver_pick)
	form.add_child(Ui.muted("Penalty type"))
	type_pick.clip_text = true
	type_pick.item_selected.connect(func(_i): _type_picked())
	form.add_child(type_pick)
	var eff_row := HBoxContainer.new()
	for e in Licence.EFFECTS:
		effect_pick.add_item(e[1])
	effect_pick.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	effect_pick.tooltip_text = "The race penalty. Picking a type fills it in; it can be changed for this case only."
	effect_pick.item_selected.connect(func(_i):
		_type_changed()
		_update_preview())
	eff_row.add_child(effect_pick)
	value_spin.min_value = 1
	value_spin.max_value = 600
	value_spin.value = 5
	value_spin.custom_minimum_size = Vector2(110, 0)
	value_spin.value_changed.connect(func(_v): _update_preview())
	eff_row.add_child(value_spin)
	form.add_child(eff_row)
	lp_spin.min_value = 0
	lp_spin.max_value = 99
	lp_spin.suffix = "licence points"
	lp_spin.custom_minimum_size = Vector2(170, 0)
	lp_spin.value_changed.connect(func(_v): _update_preview())
	lp_row.add_child(lp_spin)
	lp_row.add_child(Ui.muted("this case only"))
	form.add_child(lp_row)
	form.add_child(Ui.muted("Reason (optional)"))
	reason_edit.placeholder_text = "e.g. avoidable contact, T1 lap 3"
	form.add_child(reason_edit)
	preview.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	preview.theme_type_variation = "Muted"
	form.add_child(preview)
	lp_preview.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	lp_preview.add_theme_color_override("font_color", Color("f0b36a"))
	form.add_child(lp_preview)
	apply_btn.text = "Apply penalty"
	apply_btn.theme_type_variation = "AccentButton"
	apply_btn.pressed.connect(_apply)
	form.add_child(apply_btn)
	var note := Ui.muted("Applying or undoing recomputes every rating, rank and the standings. The result as imported is kept, so any penalty can be undone. Lap data (pace, fuel, tyres) is not changed.")
	note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	form.add_child(note)

	var ah_row := HBoxContainer.new()
	var ah := Label.new()
	ah.text = "APPLIED PENALTIES"
	ah.theme_type_variation = "SectionLabel"
	ah.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	ah_row.add_child(ah)
	var export_btn := Button.new()
	export_btn.text = "Export to Excel"
	export_btn.tooltip_text = "Every penalty (with positions before and after) and the corrected result of each race that has one."
	export_btn.pressed.connect(_export)
	ah_row.add_child(export_btn)
	var save_btn := Button.new()
	save_btn.text = "Save penalties file"
	save_btn.tooltip_text = "Every race's penalties in one file (penalties.json) you can import again later.\nThey are also kept automatically in the data folder and in Backups, and a race imported again after starting over gets its penalties back."
	save_btn.pressed.connect(_save_ledger)
	ah_row.add_child(save_btn)
	var load_btn := Button.new()
	load_btn.text = "Import penalties file..."
	load_btn.tooltip_text = "Apply a saved penalties file. Races already here get its penalties; races not imported yet get them when their result file is imported."
	load_btn.pressed.connect(func():
		pen_dialog.current_dir = AppPaths.exports()
		pen_dialog.popup_centered_ratio(0.6))
	ah_row.add_child(load_btn)
	pen_dialog.file_mode = FileDialog.FILE_MODE_OPEN_FILE
	pen_dialog.access = FileDialog.ACCESS_FILESYSTEM
	pen_dialog.filters = PackedStringArray(["*.json ; Penalties files"])
	pen_dialog.use_native_dialog = true
	pen_dialog.file_selected.connect(_load_ledger)
	add_child(pen_dialog)
	# past penalties with no type yet (licence points on): matched once
	match_card.theme_type_variation = "Card"
	var mv := VBoxContainer.new()
	match_card.add_child(mv)
	var mh := Label.new()
	mh.text = "PENALTIES FROM BEFORE LICENCE POINTS"
	mh.theme_type_variation = "SectionLabel"
	mv.add_child(mh)
	var mn := Ui.muted("These were applied before penalty types existed. Match each to a type once, to give it that type's licence points (the race result does not change), or leave it at none.")
	mn.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	mv.add_child(mn)
	var ms := ScrollContainer.new()
	ms.custom_minimum_size = Vector2(0, 120)
	ms.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	match_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	ms.add_child(match_box)
	mv.add_child(ms)
	add_child(match_card)
	# bottom: applied penalties, and the licence watch beside them
	var bottom := HBoxContainer.new()
	bottom.add_theme_constant_override("separation", 20)
	add_child(bottom)
	var left := VBoxContainer.new()
	left.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	left.add_child(ah_row)
	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size = Vector2(0, 150)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	applied_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(applied_box)
	left.add_child(scroll)
	bottom.add_child(left)
	watch_card.theme_type_variation = "Card"
	watch_card.custom_minimum_size = Vector2(520, 0)
	var wv := VBoxContainer.new()
	watch_card.add_child(wv)
	var wh := HBoxContainer.new()
	var wl := Label.new()
	wl.text = "LICENCE WATCH"
	wl.theme_type_variation = "SectionLabel"
	wl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	wh.add_child(wl)
	wh.add_child(Ui.muted("Reports > Licence points has everyone"))
	wv.add_child(wh)
	var ws := ScrollContainer.new()
	ws.custom_minimum_size = Vector2(0, 150)
	ws.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	watch_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	ws.add_child(watch_box)
	wv.add_child(ws)
	bottom.add_child(watch_card)
	_fill_types()


func refresh() -> void:
	_fill_types()
	_fill_events()
	_fill_classes()
	_show()


# ---------- pickers ----------
# Rated events with a race result, newest first.
func _fill_events() -> void:
	var keep := str(event_pick.get_item_metadata(event_pick.selected)) if event_pick.selected >= 0 else ""
	event_pick.clear()
	for i in range(Elo.history.size() - 1, -1, -1):
		var h: Dictionary = Elo.history[i]
		var has_race := false
		for c in h["changes"]:
			if c["sess"] == "race":
				has_race = true
				break
		if not has_race:
			continue
		var date := Time.get_date_string_from_unix_time(int(h.get("time", 0))) if int(h.get("time", 0)) > 0 else ""
		var n_pen := Elo.event_penalties(str(h["file"])).size()
		event_pick.add_item("%s  ·  %s  ·  %s%s" % [Elo.event_title(str(h["file"]), false), str(h.get("course", "")), date,
			("  (%d penalt%s)" % [n_pen, "y" if n_pen == 1 else "ies"]) if n_pen > 0 else ""])
		event_pick.set_item_metadata(event_pick.item_count - 1, str(h["file"]))
		if str(h["file"]) == keep:
			event_pick.select(event_pick.item_count - 1)


func _fill_classes() -> void:
	var keep := class_pick.get_item_text(class_pick.selected) if class_pick.selected >= 0 else ""
	class_pick.clear()
	var orig := Elo.original_race(_file())
	var classes: Array = orig.get("orders", {}).keys()
	classes.sort()
	for c in classes:
		class_pick.add_item(LeagueSettings.label(str(c)))
		class_pick.set_item_metadata(class_pick.item_count - 1, c)
		if LeagueSettings.label(str(c)) == keep:
			class_pick.select(class_pick.item_count - 1)


func _file() -> String:
	return str(event_pick.get_item_metadata(event_pick.selected)) if event_pick.selected >= 0 else ""


func _cls() -> String:
	return str(class_pick.get_item_metadata(class_pick.selected)) if class_pick.selected >= 0 else ""


func _type() -> String:
	return Licence.EFFECTS[maxi(effect_pick.selected, 0)][0]


# The form's type list and the right-click menu, from Settings > Penalties & licence.
func _fill_types() -> void:
	types = Licence.types()
	var keep := type_pick.get_item_text(type_pick.selected) if type_pick.selected >= 0 else ""
	type_pick.clear()
	for t in types:
		type_pick.add_item(t["name"])
		if t["name"] == keep:
			type_pick.select(type_pick.item_count - 1)
	type_pick.add_item("Other penalty (no type)")
	if type_pick.selected < 0 or (keep == "" and not types.is_empty()):
		type_pick.select(0)
	var lic := Licence.on()
	row_menu.clear()
	row_menu.add_separator(" ")
	for i in types.size():
		var t: Dictionary = types[i]
		row_menu.add_item("%s     %s%s" % [t["name"], _effect_text(t["type"], int(t["value"])), (" · %d" % int(t["lp"])) if lic else ""], i)
	row_menu.add_separator()
	row_menu.add_item("Other penalty...", 1000)
	lp_row.visible = lic
	table.set_column_title(6, "Licence" if lic else "")
	table.set_column_custom_minimum_width(6, 80 if lic else 1)
	watch_card.visible = lic
	_type_picked()


# A type picked in the form: its race penalty and licence points go in (each can be changed).
func _type_picked() -> void:
	var i := type_pick.selected
	if i >= 0 and i < types.size():
		var t: Dictionary = types[i]
		for k in Licence.EFFECTS.size():
			if Licence.EFFECTS[k][0] == t["type"]:
				effect_pick.select(k)
		_type_changed()
		if int(t["value"]) > 0:
			value_spin.value = int(t["value"])
		lp_spin.value = int(t["lp"])
	else:
		_type_changed()
	_update_preview()


func _kind() -> String:
	var i := type_pick.selected
	return str(types[i]["name"]) if i >= 0 and i < types.size() else ""


func _type_changed() -> void:
	value_spin.visible = _type() not in ["dsq", "none"]
	value_spin.suffix = "s" if _type() == "time" else "places"
	value_spin.max_value = 600 if _type() == "time" else 60


# ---------- the classification ----------
func _show() -> void:
	table.clear()
	var root := table.create_item()
	driver_pick.clear()
	var file := _file()
	var cls := _cls()
	if file == "" or cls == "":
		preview.text = "No rated race yet."
		_fill_applied()
		return
	var orig := Elo.original_race(file)
	var pens := Elo.event_penalties(file).filter(func(p): return str(p["cls"]) == cls)
	var stats: Dictionary = orig["stats"].get(cls, {})
	var r := Elo.penalised_order(orig["orders"][cls], stats, pens)
	var lic := Licence.on()
	var series := Elo.series_code(file)
	var adj := {}   # seconds added per driver
	for p in pens:
		if p["type"] == "time":
			adj[p["driver"]] = float(adj.get(p["driver"], 0.0)) + float(p["value"])
	var lead_t := 0.0
	var lead_l := 0
	for n in r["order"]:
		if not r["dsq"].has(n) and not Elo.retired(stats.get(n, {}).get("status", "")):
			lead_l = int(stats.get(n, {}).get("laps", 0))
			lead_t = float(stats.get(n, {}).get("time", 0.0)) + float(adj.get(n, 0.0))   # the leader's own penalty counts
			break
	var by_driver := {}
	for p in pens:
		if not by_driver.has(p["driver"]):
			by_driver[p["driver"]] = PackedStringArray()
		by_driver[p["driver"]].append(_describe(p))
	var orig_pos := {}
	for i in orig["orders"][cls].size():
		orig_pos[orig["orders"][cls][i]] = i + 1
	for i in r["order"].size():
		var n: String = r["order"][i]
		var s: Dictionary = stats.get(n, {})
		var it := table.create_item(root)
		it.set_text(0, str(i + 1))
		it.set_text(1, Elo.pretty(n))
		it.set_metadata(1, n)
		it.set_tooltip_text(1, "In the results file: %s. Finished P%d before penalties." % [n, int(orig_pos.get(n, 0))])
		it.set_text(2, str(int(s.get("laps", 0))))
		var t := float(s.get("time", 0.0))
		var my_adj := float(adj.get(n, 0.0))
		var gap := ""
		if r["dsq"].has(n) or Elo.retired(s.get("status", "")):
			gap = "-"
		elif int(s.get("laps", 0)) < lead_l:
			gap = "+%d lap%s" % [lead_l - int(s["laps"]), "" if lead_l - int(s["laps"]) == 1 else "s"]
		elif i == 0 or t <= 0.0:
			gap = _clock(t + my_adj) if t > 0.0 else "-"
		else:
			gap = "+%.3f" % (t + my_adj - lead_t)
		it.set_text(3, gap)
		var status := str(s.get("status", ""))
		it.set_text(4, "DQ" if r["dsq"].has(n) else ("Finished" if status.to_lower().begins_with("finished") else status))
		it.set_text(5, ", ".join(by_driver.get(n, PackedStringArray())))
		if by_driver.has(n):
			for c in 6:
				it.set_custom_color(c, Color("f0b36a"))
		if lic:
			var lr := Licence.of(n, series)
			if lr.is_empty() or (int(lr["pts"]) == 0 and lr["pending"].is_empty()):
				it.set_text(6, "-")
			else:
				it.set_text(6, str(int(lr["shown"])) + (" ⚑" if not lr["pending"].is_empty() else ""))
				it.set_tooltip_text(6, "%s%s" % [(str(lr["level"]) + ". ") if str(lr["level"]) != "" else "", Licence.next_text(lr)])
				if not lr["pending"].is_empty():
					it.set_custom_color(6, Color("ef6a6a"))
				elif str(lr["level"]) != "":
					it.set_custom_color(6, Color("f0b36a"))
		driver_pick.add_item("%s (P%d)" % [Elo.pretty(n), i + 1])
		driver_pick.set_item_metadata(driver_pick.item_count - 1, n)
	_update_preview()
	_fill_applied()


func _describe(p: Dictionary) -> String:
	var t := _effect_text(str(p["type"]), int(p.get("value", 0)))
	var kind := str(p.get("kind", ""))
	if kind != "" and not _plain_name(kind, str(p["type"])):
		t = (kind + " " + t) if str(p["type"]) != "none" else kind
	if Licence.lp(p) > 0:
		t += " (%d)" % Licence.lp(p)
	return t


# "5 s time penalty", "Drop 1 place", "Disqualify": names that only repeat the race penalty
static func _plain_name(kind: String, type: String) -> bool:
	var k := kind.to_lower()
	return k.ends_with("time penalty") or k.begins_with("drop ") or k == "disqualify" or (type == "dsq" and k == "dsq")


static func _effect_text(type: String, value: int) -> String:
	match type:
		"time":
			return "+%ds" % value
		"places":
			return "-%d place%s" % [value, "" if value == 1 else "s"]
		"dsq":
			return "DSQ"
		"none":
			return "no race penalty"
	return type


func _clock(t: float) -> String:
	var h := int(t / 3600.0)
	var m := int(fmod(t, 3600.0) / 60.0)
	return ("%d:%02d:%06.3f" % [h, m, fmod(t, 60.0)]) if h > 0 else "%d:%06.3f" % [m, fmod(t, 60.0)]


# ---------- adding ----------
# Selects a driver in the form ("Driver").
func _pick_driver(n: String) -> void:
	for i in driver_pick.item_count:
		if str(driver_pick.get_item_metadata(i)) == n:
			driver_pick.select(i)
			_update_preview()
			return


# Right-click menu: a quick penalty goes into the form, previewed, ready to apply (Apply penalty);
# "Other penalty..." picks the driver and puts the cursor in the form.
func _quick(id: int) -> void:
	_pick_driver(_menu_driver)
	if id >= 0 and id < types.size():
		type_pick.select(id)
		_type_picked()
		apply_btn.grab_focus()   # Enter applies; the reason can still be typed first
	else:
		type_pick.select(type_pick.item_count - 1)
		_type_picked()
		effect_pick.grab_focus()


func _new_penalty() -> Dictionary:
	if driver_pick.selected < 0:
		return {}
	return {"id": "%d-%d" % [Time.get_unix_time_from_system(), randi() % 100000], "cls": _cls(),
		"driver": str(driver_pick.get_item_metadata(driver_pick.selected)), "type": _type(),
		"value": 0 if _type() in ["dsq", "none"] else int(value_spin.value), "reason": reason_edit.text.strip_edges(),
		"at": int(Time.get_unix_time_from_system()), "kind": _kind(), "lp": int(lp_spin.value) if Licence.on() else 0}


# What the new penalty would do: every driver whose position changes.
func _update_preview() -> void:
	var p := _new_penalty()
	apply_btn.disabled = p.is_empty()
	lp_preview.text = ""
	if p.is_empty():
		preview.text = ""
		return
	if Licence.on() and int(p["lp"]) > 0:
		var lv := Licence.preview(p["driver"], Elo.series_code(_file()), int(p["lp"]))
		var t := "Licence: %s %d → %d points." % [Elo.pretty(p["driver"]), int(lv["from"]), int(lv["to"])]
		for c in lv["crossed"]:
			t += " Reaches %s%s." % [c["name"], {"quali_ban": ": qualifying ban next race", "race_ban": ": race ban next race"}.get(c["action"], "")]
		lp_preview.text = t
	var orig := Elo.original_race(_file())
	var cls := _cls()
	var stats: Dictionary = orig["stats"].get(cls, {})
	var pens := Elo.event_penalties(_file()).filter(func(x): return str(x["cls"]) == cls)
	var before: Array = Elo.penalised_order(orig["orders"][cls], stats, pens)["order"]
	var after_r := Elo.penalised_order(orig["orders"][cls], stats, pens + [p])
	if not after_r["skipped"].is_empty():
		preview.text = "Cannot apply: %s has no finishing time (retired or disqualified)." % Elo.pretty(p["driver"])
		apply_btn.disabled = true
		return
	var after: Array = after_r["order"]
	var moves := PackedStringArray()
	for n in after:
		var a := before.find(n)
		var b := after.find(n)
		if a != b:
			moves.append("%s P%d → P%d" % [Elo.pretty(n), a + 1, b + 1])
	if _type() == "none":
		preview.text = "No change to the result."
	else:
		preview.text = ("Result: " + ", ".join(moves) + ".") if not moves.is_empty() else "No change in the order (the gap behind is larger than the penalty)."


func _apply() -> void:
	var p := _new_penalty()
	if p.is_empty():
		return
	var file := _file()
	var pens := Elo.event_penalties(file)
	pens.append(p)
	_save(file, pens, "Applied: %s %s in %s." % [Elo.pretty(p["driver"]), _describe(p), Elo.event_title(file, false)])
	reason_edit.text = ""


func _undo(file: String, id: String) -> void:
	var pens := Elo.event_penalties(file)
	var gone := pens.filter(func(x): return str(x["id"]) == id)
	pens = pens.filter(func(x): return str(x["id"]) != id)
	var what := ("%s %s" % [Elo.pretty(gone[0]["driver"]), _describe(gone[0])]) if not gone.is_empty() else "penalty"
	_save(file, pens, "Undone: %s in %s." % [what, Elo.event_title(file, false)])


func _save(file: String, pens: Array, done: String) -> void:
	notice.emit("Recomputing every rating...")
	await get_tree().process_frame
	var problems := Elo.set_race_penalties(file, pens)
	if shell != null:
		shell.data_changed()
	notice.emit(done + (" " + problems if problems != "" else " Ratings, ranks and standings recomputed."))
	refresh()


# ---------- applied penalties, all events ----------
func _fill_applied() -> void:
	for c in applied_box.get_children():
		applied_box.remove_child(c)
		c.queue_free()
	var any := false
	for i in range(Elo.history.size() - 1, -1, -1):
		var file := str(Elo.history[i]["file"])
		for p in Elo.event_penalties(file):
			any = true
			var row := HBoxContainer.new()
			row.add_theme_constant_override("separation", 12)
			var l := Label.new()
			l.text = "%s  ·  %s  ·  %s %s%s" % [Elo.event_title(file, false), LeagueSettings.label(str(p["cls"])), Elo.pretty(str(p["driver"])),
				_describe(p), ("  ·  " + str(p["reason"])) if str(p.get("reason", "")) != "" else ""]
			l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			l.clip_text = true
			l.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
			row.add_child(l)
			var b := Button.new()
			b.text = "Undo"
			b.pressed.connect(_undo.bind(file, str(p["id"])))
			row.add_child(b)
			applied_box.add_child(row)
	if not any:
		applied_box.add_child(Ui.muted("None yet."))
	_fill_watch()
	_fill_match()


# ---------- licence points ----------
func _fill_watch() -> void:
	for c in watch_box.get_children():
		watch_box.remove_child(c)
		c.queue_free()
	if not Licence.on():
		return
	var g := GridContainer.new()
	g.columns = 3
	g.add_theme_constant_override("h_separation", 14)
	for h in ["Driver", "Points", "Next"]:
		var l := Ui.muted(h)
		l.theme_type_variation = "TableHeader"
		g.add_child(l)
	var list := Licence.watch_list()
	var scope_series: bool = Licence.cfg()["scope"] == "series"
	for r in list.slice(0, 12):
		var n := Label.new()
		n.text = Elo.pretty(r["driver"]) + ((" (%s)" % LeagueSettings.series_name(r["series"])) if scope_series else "")
		n.custom_minimum_size = Vector2(140, 0)
		n.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		g.add_child(n)
		var pl := Label.new()
		pl.text = str(int(r["shown"])) + (" ⚑" if not r["pending"].is_empty() else "")
		if not r["pending"].is_empty():
			pl.add_theme_color_override("font_color", Color("ef6a6a"))
		elif str(r["level"]) != "":
			pl.add_theme_color_override("font_color", Color("f0b36a"))
		g.add_child(pl)
		var nx := Label.new()
		var lvl := str(r["level"])
		nx.text = ((lvl + " · ") if lvl != "" and r["pending"].is_empty() else "") + Licence.next_text(r)
		nx.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		nx.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		g.add_child(nx)
	watch_box.add_child(g)
	if list.is_empty():
		watch_box.add_child(Ui.muted("No driver has licence points."))


func _fill_match() -> void:
	for c in match_box.get_children():
		match_box.remove_child(c)
		c.queue_free()
	var todo := Licence.untyped() if Licence.on() else []
	match_card.visible = not todo.is_empty()
	for x in todo:
		var p: Dictionary = x["p"]
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 12)
		var l := Label.new()
		l.text = "%s  ·  %s  ·  %s %s%s" % [Elo.event_title(str(x["file"]), false), LeagueSettings.label(str(p["cls"])), Elo.pretty(str(p["driver"])),
			_effect_text(str(p["type"]), int(p.get("value", 0))), ("  ·  " + str(p["reason"])) if str(p.get("reason", "")) != "" else ""]
		l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		l.clip_text = true
		l.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		row.add_child(l)
		var pick := OptionButton.new()
		pick.add_item("No type (0 points)")
		for t in types:
			pick.add_item("%s · %d" % [t["name"], int(t["lp"])])
		pick.custom_minimum_size = Vector2(240, 0)
		row.add_child(pick)
		var b := Button.new()
		b.text = "Set"
		b.pressed.connect(func():
			var k := pick.selected - 1
			var kind := str(types[k]["name"]) if k >= 0 else ""
			Elo.set_penalty_kind(str(x["file"]), str(p["id"]), kind, int(types[k]["lp"]) if k >= 0 else 0)
			notice.emit("%s: %s." % [Elo.pretty(str(p["driver"])), kind if kind != "" else "no type"])
			_show())
		row.add_child(b)
		match_box.add_child(row)


# ---------- Excel ----------
func export_sheets() -> Array:
	var pen_rows := []
	var res_rows := []
	for h in Elo.history:
		var file := str(h["file"])
		var pens := Elo.event_penalties(file)
		if pens.is_empty():
			continue
		var date := Time.get_date_string_from_unix_time(int(h.get("time", 0))) if int(h.get("time", 0)) > 0 else ""
		var orig := Elo.original_race(file)
		var classes: Array = orig["orders"].keys()
		classes.sort()
		for cls in classes:
			var mine := pens.filter(func(p): return str(p["cls"]) == str(cls))
			if mine.is_empty():
				continue
			var o: Array = orig["orders"][cls]
			var stats: Dictionary = orig["stats"].get(cls, {})
			var r := Elo.penalised_order(o, stats, mine)
			for p in mine:
				pen_rows.append([file.get_basename(), date, str(h.get("course", "")), LeagueSettings.label(str(cls)),
					Elo.pretty(str(p["driver"])), _describe(p), str(p.get("reason", "")),
					Time.get_datetime_string_from_unix_time(int(p.get("at", 0))).replace("T", " ") if int(p.get("at", 0)) > 0 else "",
					o.find(p["driver"]) + 1, r["order"].find(p["driver"]) + 1])
			for i in r["order"].size():
				var n: String = r["order"][i]
				var notes := PackedStringArray()
				for p in mine:
					if p["driver"] == n:
						notes.append(_describe(p))
				var status := "DQ" if r["dsq"].has(n) else str(stats.get(n, {}).get("status", ""))
				res_rows.append([file.get_basename(), LeagueSettings.label(str(cls)), i + 1, Elo.pretty(n), o.find(n) + 1,
					int(stats.get(n, {}).get("laps", 0)), "Finished" if status.to_lower().begins_with("finished") else status, ", ".join(notes)])
	return [
		{"name": "Penalties", "headers": ["Race", "Date", "Track", "Class", "Driver", "Penalty", "Reason", "Applied", "Position before", "Position after"], "rows": pen_rows},
		{"name": "Corrected results", "headers": ["Race", "Class", "Pos", "Driver", "Pos before penalties", "Laps", "Status", "Penalties"], "rows": res_rows},
	]


func _export() -> void:
	var sheets := export_sheets()
	if sheets[0]["rows"].is_empty():
		notice.emit("No penalties to export yet.")
		return
	var dir := AppPaths.exports()
	var path := "%s/lmu_penalties_%s.xlsx" % [dir, Time.get_datetime_string_from_system().replace(":", "-")]
	var err := Elo.write_xlsx(path, sheets)
	if err == OK:
		notice.emit("Exported: " + path)
		OS.shell_open(dir)
	else:
		notice.emit("Export failed (error %d)" % err)


# Every race's penalties in one file, in Exports.
func _save_ledger() -> void:
	if Elo.penalty_ledger().is_empty():
		notice.emit("No penalties to save yet.")
		return
	var dir := AppPaths.exports()
	DirAccess.make_dir_recursive_absolute(dir)
	var path := "%s/penalties_%s.json" % [dir, Time.get_datetime_string_from_system().replace(":", "-")]
	var err := Elo.export_penalties(path)
	if err == OK:
		notice.emit("Penalties saved: " + path)
		OS.shell_open(dir)
	else:
		notice.emit("Could not save the penalties (error %d)" % err)


func _load_ledger(path: String) -> void:
	var r := Elo.import_penalties(path)
	if r.has("error"):
		notice.emit(str(r["error"]))
		return
	notice.emit("Penalties imported: %d race%s updated%s." % [r["applied"], "" if int(r["applied"]) == 1 else "s",
		", %d waiting for their result file" % r["waiting"] if int(r["waiting"]) > 0 else ""])
	if shell != null and int(r["applied"]) > 0:
		shell.data_changed()
	refresh()
