class_name PenaltyRulesView
extends ScrollContainer
## Settings > Penalties & licence: the league's penalty types (name, race penalty, licence points)
## on the left; licence points (counting, scope, expiry) and the thresholds on the right. Saved
## with the Settings screen's Save button (values()). See licence.gd.

var type_rows := VBoxContainer.new()
var use_check := CheckBox.new()
var collect_radio := CheckBox.new()
var lose_radio := CheckBox.new()
var start_spin := SpinBox.new()
var scope_pick := OptionButton.new()
var expire_pick := OptionButton.new()
var n_spin := SpinBox.new()
var n_unit := Label.new()
var th_rows := VBoxContainer.new()
var clears_check := CheckBox.new()
var lic_box := VBoxContainer.new()   # everything under "Use licence points"
var th_card: Control                 # the thresholds card, shown with licence points on
var at_word := "points"

const SCOPES := [["league", "For the whole league"], ["series", "Per series"]]


func _ready() -> void:
	horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	var cols := HBoxContainer.new()
	cols.add_theme_constant_override("separation", 16)
	cols.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	add_child(cols)
	# ---- penalty types
	var left := _card(cols, "PENALTY TYPES")
	left.get_parent().size_flags_horizontal = Control.SIZE_EXPAND_FILL
	left.get_parent().size_flags_stretch_ratio = 1.15
	var hd := HBoxContainer.new()
	for h in [["Name (yours to choose)", 250], ["Race penalty", 230], ["Licence points", 110]]:
		var l := _label(h[0])
		l.theme_type_variation = "TableHeader"
		l.custom_minimum_size = Vector2(h[1], 0)
		hd.add_child(l)
	left.add_child(hd)
	left.add_child(type_rows)
	var tb := HBoxContainer.new()
	tb.add_child(_btn("+ Add a penalty type", func(): _add_type({"name": "", "type": "time", "value": 5, "lp": 0})))
	tb.add_child(_btn("Load a preset list", func():
		_clear(type_rows)
		for t in Licence.PRESET_TYPES:
			_add_type(t)))
	left.add_child(tb)
	left.add_child(_note("The Penalties screen and its right-click menu list these, in this order. Race penalty: a time in seconds, places dropped, disqualification, or none. Every value can still be changed for one case on the Penalties screen (a 15 s penalty instead of 10, say)."))

	# ---- licence points
	var right := VBoxContainer.new()
	right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right.add_theme_constant_override("separation", 14)
	cols.add_child(right)
	var lic := _card(right, "LICENCE POINTS")
	use_check.text = "Use licence points"
	use_check.toggled.connect(func(on):
		lic_box.visible = on
		th_card.visible = on)
	lic.add_child(use_check)
	lic.add_child(lic_box)
	var g := GridContainer.new()
	g.columns = 2
	g.add_theme_constant_override("h_separation", 16)
	g.add_theme_constant_override("v_separation", 8)
	lic_box.add_child(g)
	var bg := ButtonGroup.new()
	collect_radio.text = "Drivers collect points (from 0 up)"
	collect_radio.button_group = bg
	lose_radio.text = "Drivers start with"
	lose_radio.button_group = bg
	collect_radio.toggled.connect(func(_on): _mode_changed())
	g.add_child(_muted("Counting"))
	g.add_child(collect_radio)
	g.add_child(Control.new())
	var lr := HBoxContainer.new()
	lr.add_child(lose_radio)
	start_spin.min_value = 1
	start_spin.max_value = 99
	lr.add_child(start_spin)
	lr.add_child(_label("and lose them"))
	g.add_child(lr)
	for s in SCOPES:
		scope_pick.add_item(s[1])
	scope_pick.tooltip_text = "Per series: a driver's points in one series do nothing in another, and a ban is for their next race in that series."
	g.add_child(_muted("Kept"))
	g.add_child(scope_pick)
	var er := HBoxContainer.new()
	for e in Licence.EXPIRES:
		expire_pick.add_item(e[1])
	expire_pick.item_selected.connect(func(_i): _expire_changed())
	er.add_child(expire_pick)
	n_spin.min_value = 1
	n_spin.max_value = 999
	er.add_child(n_spin)
	er.add_child(n_unit)
	g.add_child(_muted("Points expire"))
	g.add_child(er)

	var th := _card(right, "WHAT HAPPENS")
	var th_h := HBoxContainer.new()
	for h in [["When a driver reaches", 210], ["Consequence (name it)", 190], ["What the app does", 160]]:
		var l := _label(h[0])
		l.theme_type_variation = "TableHeader"
		l.custom_minimum_size = Vector2(h[1], 0)
		th_h.add_child(l)
	th_card = th.get_parent()
	th.add_child(th_h)
	th.add_child(th_rows)
	var thb := HBoxContainer.new()
	thb.add_theme_constant_override("separation", 16)
	thb.add_child(_btn("+ Add a threshold", func(): _add_threshold({"at": 0, "name": "", "action": "warning"})))
	clears_check.text = "A race ban clears the driver's points"
	clears_check.tooltip_text = "Once the race ban is served (their next race), their points go back to the start."
	thb.add_child(clears_check)
	th.add_child(thb)
	th.add_child(_note("A warning is shown on the driver's row and in the Licence watch. A qualifying ban: Predict puts them at the back of the grid for their next race. A race ban: flagged on Import if they appear in their next race's result file. The app can't keep anyone off a server; it flags it."))
	var use := _card(right, "IN USE")
	use.add_child(_note("Penalties applied before licence points existed have no type. Turning licence points on lists them once on the Penalties screen, to match each to a type (or leave it at 0 points). Licence points never change ratings, standings or results."))
	load_settings()


func load_settings() -> void:
	_clear(type_rows)
	for t in Licence.types():
		_add_type(t)
	var c := Licence.cfg()
	use_check.button_pressed = c["enabled"]
	lic_box.visible = c["enabled"]
	th_card.visible = c["enabled"]
	collect_radio.button_pressed = c["mode"] == "collect"
	lose_radio.button_pressed = c["mode"] == "lose"
	start_spin.value = c["start"]
	scope_pick.select(1 if c["scope"] == "series" else 0)
	for i in Licence.EXPIRES.size():
		if Licence.EXPIRES[i][0] == c["expire"]:
			expire_pick.select(i)
	n_spin.value = c["n"]
	_expire_changed()
	_clear(th_rows)
	for t in c["thresholds"]:
		_add_threshold(t)
	clears_check.button_pressed = c["ban_clears"]
	_mode_changed()


func values() -> Dictionary:
	var types := []
	for row in type_rows.get_children():
		if row.is_queued_for_deletion():
			continue
		var n := str((row.get_child(1) as LineEdit).text).strip_edges()
		if n == "":
			continue
		var eff: String = Licence.EFFECTS[maxi((row.get_child(2) as OptionButton).selected, 0)][0]
		types.append({"name": n, "type": eff, "value": 0 if eff in ["dsq", "none"] else int((row.get_child(3) as SpinBox).value),
			"lp": int((row.get_child(4) as SpinBox).value)})
	var th := []
	for row in th_rows.get_children():
		if row.is_queued_for_deletion():
			continue
		th.append({"at": int((row.get_child(1) as SpinBox).value), "name": str((row.get_child(3) as LineEdit).text).strip_edges(),
			"action": Licence.ACTIONS[maxi((row.get_child(4) as OptionButton).selected, 0)][0]})
	return {"penalty_types": types, "licence": {"enabled": use_check.button_pressed, "mode": "lose" if lose_radio.button_pressed else "collect",
		"start": int(start_spin.value), "scope": SCOPES[maxi(scope_pick.selected, 0)][0],
		"expire": Licence.EXPIRES[maxi(expire_pick.selected, 0)][0], "n": int(n_spin.value), "thresholds": th,
		"ban_clears": clears_check.button_pressed}}


# ---------- rows ----------
func _add_type(t: Dictionary) -> void:
	var row := HBoxContainer.new()
	var grip := _muted("⠿")
	grip.tooltip_text = "Order: use the arrows"
	row.add_child(grip)
	var name_e := LineEdit.new()
	name_e.text = str(t.get("name", ""))
	name_e.placeholder_text = "e.g. Causing a collision"
	name_e.custom_minimum_size = Vector2(235, 0)
	row.add_child(name_e)
	var eff := OptionButton.new()
	for e in Licence.EFFECTS:
		eff.add_item(e[1])
	for i in Licence.EFFECTS.size():
		if Licence.EFFECTS[i][0] == str(t.get("type", "time")):
			eff.select(i)
	eff.custom_minimum_size = Vector2(150, 0)
	row.add_child(eff)
	var val := SpinBox.new()
	val.min_value = 1
	val.max_value = 600
	val.value = maxi(int(t.get("value", 5)), 1)
	val.custom_minimum_size = Vector2(80, 0)
	row.add_child(val)
	var sync := func(_i := 0):
		var e: String = Licence.EFFECTS[maxi(eff.selected, 0)][0]
		val.modulate.a = 1.0 if e in ["time", "places"] else 0.0   # kept in place, so the columns line up
		val.editable = e in ["time", "places"]
		val.suffix = "s" if e == "time" else "pl."
		val.max_value = 600 if e == "time" else 60
	eff.item_selected.connect(sync)
	sync.call()
	var lpv := SpinBox.new()
	lpv.min_value = 0
	lpv.max_value = 99
	lpv.value = int(t.get("lp", 0))
	lpv.custom_minimum_size = Vector2(90, 0)
	lpv.tooltip_text = "Licence points (used when licence points are on)"
	row.add_child(lpv)
	var up := _btn("↑", func():
		if row.get_index() > 0:
			type_rows.move_child(row, row.get_index() - 1))
	up.flat = true
	row.add_child(up)
	var x := _btn("×", func(): row.queue_free())
	x.flat = true
	x.tooltip_text = "Remove this type (penalties already applied keep it)"
	row.add_child(x)
	type_rows.add_child(row)


func _add_threshold(t: Dictionary) -> void:
	var row := HBoxContainer.new()
	row.add_child(_label("At"))
	var at := SpinBox.new()
	at.min_value = 0
	at.max_value = 99
	at.value = int(t.get("at", 0))
	at.custom_minimum_size = Vector2(80, 0)
	row.add_child(at)
	var unit := _label(at_word)
	unit.custom_minimum_size = Vector2(90, 0)
	row.add_child(unit)
	var n := LineEdit.new()
	n.text = str(t.get("name", ""))
	n.placeholder_text = "Name it"
	n.custom_minimum_size = Vector2(170, 0)
	row.add_child(n)
	var act := OptionButton.new()
	for a in Licence.ACTIONS:
		act.add_item(a[1])
	for i in Licence.ACTIONS.size():
		if Licence.ACTIONS[i][0] == str(t.get("action", "warning")):
			act.select(i)
	act.tooltip_text = "Warning: shown only. Qualifying ban: back of the grid in Predict. Race ban: flagged on Import."
	row.add_child(act)
	var x := _btn("×", func(): row.queue_free())
	x.flat = true
	row.add_child(x)
	th_rows.add_child(row)


func _mode_changed() -> void:
	at_word = "points" if collect_radio.button_pressed else "points left"
	start_spin.editable = lose_radio.button_pressed
	for row in th_rows.get_children():
		(row.get_child(2) as Label).text = at_word


func _expire_changed() -> void:
	var e: String = Licence.EXPIRES[maxi(expire_pick.selected, 0)][0]
	n_spin.visible = e in ["races", "days"]
	n_unit.visible = n_spin.visible
	n_unit.text = "races the driver started" if e == "races" else "days"


# ---------- helpers ----------
func _card(parent: Control, title: String) -> VBoxContainer:
	var card := PanelContainer.new()
	card.theme_type_variation = "Card"
	card.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	parent.add_child(card)
	var inner := VBoxContainer.new()
	inner.add_theme_constant_override("separation", 8)
	card.add_child(inner)
	var l := _label(title)
	l.theme_type_variation = "SectionLabel"
	inner.add_child(l)
	return inner


func _clear(box: Node) -> void:
	for c in box.get_children():
		box.remove_child(c)
		c.queue_free()


func _note(text: String) -> Label:
	var l := _muted(text)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.custom_minimum_size = Vector2(300, 0)
	return l


func _muted(text: String) -> Label:
	var l := Label.new()
	l.text = text
	l.theme_type_variation = "Muted"
	return l


func _label(text: String) -> Label:
	var l := Label.new()
	l.text = text
	return l


func _btn(text: String, action: Callable) -> Button:
	var b := Button.new()
	b.text = text
	b.pressed.connect(action)
	return b
