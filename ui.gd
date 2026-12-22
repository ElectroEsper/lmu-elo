class_name Ui
extends RefCounted
## Small controls every screen builds the same way: a button, a muted label, an emptied box, a
## headed card. (They used to be copied into each screen.)


static func btn(text: String, action: Callable) -> Button:
	var b := Button.new()
	b.text = text
	b.pressed.connect(action)
	return b


# A flat button for a row's end: ↑ ↓ ×
static func icon_btn(text: String, action: Callable, tip := "") -> Button:
	var b := btn(text, action)
	b.flat = true
	b.tooltip_text = tip
	return b


static func label(text: String, variation := "") -> Label:
	var l := Label.new()
	l.text = text
	if variation != "":
		l.theme_type_variation = variation
	return l


static func muted(text: String) -> Label:
	return label(text, "Muted")


# Takes every child out of a container straight away (queue_free alone leaves them a frame).
static func clear(box: Node) -> void:
	for c in box.get_children():
		box.remove_child(c)
		c.queue_free()


# A drop-down from [[value, label], ...] with `now` selected; `picked` gets the value.
static func pick(items: Array, now: Variant, picked: Callable) -> OptionButton:
	var o := OptionButton.new()
	for it in items:
		o.add_item(str(it[1]))
		o.set_item_metadata(o.item_count - 1, it[0])
		if it[0] == now:
			o.select(o.item_count - 1)
	o.item_selected.connect(func(i): picked.call(o.get_item_metadata(i)))
	return o


static func tick(text: String, on: bool, toggled: Callable, tip := "") -> CheckBox:
	var c := CheckBox.new()
	c.text = text
	c.button_pressed = on
	c.tooltip_text = tip
	c.toggled.connect(toggled)
	return c


static func spin(lo: float, hi: float, now: float, changed: Callable, suffix := "", step := 1.0) -> SpinBox:
	var sp := SpinBox.new()
	sp.min_value = lo
	sp.max_value = hi
	sp.step = step
	sp.suffix = suffix
	sp.value = now
	sp.value_changed.connect(changed)
	return sp


# Controls side by side.
static func row(items: Array, separation := -1) -> HBoxContainer:
	var h := HBoxContainer.new()
	if separation >= 0:
		h.add_theme_constant_override("separation", separation)
	for c in items:
		h.add_child(c)
	return h


# Asks before something that cannot be taken back in one click. ok: the button says what happens.
static func confirm(parent: Node, title: String, text: String, ok: String, action: Callable, danger := false) -> void:
	var d := ConfirmationDialog.new()
	d.title = title
	d.dialog_text = text
	d.dialog_autowrap = true
	d.min_size = Vector2i(460, 0)
	d.ok_button_text = ok
	d.get_ok_button().theme_type_variation = "DangerButton" if danger else "AccentButton"
	d.confirmed.connect(action)
	d.visibility_changed.connect(func():
		if not d.visible:
			d.queue_free())
	parent.add_child(d)
	d.popup_centered()


# A headed card; put things in the box it returns.
static func card(parent: Node, title: String) -> VBoxContainer:
	var p := PanelContainer.new()
	p.theme_type_variation = "Card"
	parent.add_child(p)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 8)
	p.add_child(v)
	if title != "":
		v.add_child(label(title, "SectionLabel"))
	return v


# Muted text that wraps.
static func note(text: String, width := 200.0) -> Label:
	var l := muted(text)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.custom_minimum_size = Vector2(width, 0)
	return l
