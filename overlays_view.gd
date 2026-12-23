class_name OverlaysView
extends HBoxContainer
## "Overlays" screen: the see-through overlays for the stream, and publishing them for OBS
## (overlay_pack.gd). They are made and changed on the Graphics screen, like any custom graphic.

signal notice(text: String)

var shell: Node
var list := VBoxContainer.new()
var publish_btn := Button.new()
var last := Ui.muted("")
var auto := CheckBox.new()
var web_box: VBoxContainer          # the GitHub card
var remote_box: VBoxContainer       # the relay card
var uploader := GithubUpload.new()
var _busy := false


func _ready() -> void:
	add_theme_constant_override("separation", 16)
	var left := VBoxContainer.new()
	left.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	left.size_flags_stretch_ratio = 1.5
	left.add_theme_constant_override("separation", 10)
	add_child(left)
	publish_btn.theme_type_variation = "AccentButton"
	publish_btn.pressed.connect(publish)
	var add := MenuButton.new()
	add.text = "+ New overlay"
	add.flat = false
	for t in GraphicBuilder.OVERLAYS:
		add.get_popup().add_item(t)
	add.get_popup().index_pressed.connect(func(i):
		shell.show_view("graphics")
		shell.graphics_view.new_overlay(add.get_popup().get_item_text(i)))
	left.add_child(Ui.row([add, publish_btn, Ui.btn("Open the folder", func():
		DirAccess.make_dir_recursive_absolute(AppPaths.overlays())
		OS.shell_open(AppPaths.overlays()))], 8))
	auto.text = "Publish again after every import"
	auto.tooltip_text = "The overlays in OBS follow within half a minute (a few minutes through the web link)."
	auto.toggled.connect(func(on): _pref(on, true))
	left.add_child(auto)
	left.add_child(last)
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	list.add_theme_constant_override("separation", 8)
	scroll.add_child(list)
	left.add_child(scroll)
	var right := VBoxContainer.new()
	right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right.add_theme_constant_override("separation", 12)
	add_child(right)
	var how := Ui.card(right, "IN OBS")
	for t in ["1. Publish, then copy the whole Overlays folder to the streaming PC. With a web link (below) there is nothing to copy: use its two links in steps 2 and 3.",
			"2. Sources > + > Browser. Paste the overlay page's address, width 1920, height 1080. Put it above the game and Broadcast Control.",
			"3. Docks > Custom browser docks. Paste the control page's address. Show and hide from there.",
			"No dock? Each overlay has a Link on the control page that always shows just that one: give it its own source and use OBS's own show and hide."]:
		how.add_child(Ui.note(t))
	how.add_child(Ui.row([Ui.btn("Copy overlay address", func(): _copy("overlay.html")), Ui.btn("Copy control address", func(): _copy("control.html")),
		Ui.btn("Try it here", func(): OS.shell_open(AppPaths.overlays().path_join("control.html")))], 8))
	how.add_child(Ui.note("The control page also has live cards, filled in on the spot: rivalry, battle, driver, name tag, standings, if it ends like this, last five races, past race, text."))
	web_box = Ui.card(right, "AS A WEB LINK (GITHUB)")
	remote_box = Ui.card(right, "PHONE REMOTE")
	uploader.progress.connect(func(t): notice.emit(t))
	add_child(uploader)


static func _pref(on := false, write := false) -> bool:
	var cfg := ConfigFile.new()
	cfg.load(AppPaths.file("ui.cfg"))
	if write:
		cfg.set_value("overlays", "auto", on)
		cfg.save(AppPaths.file("ui.cfg"))
		return on
	return bool(cfg.get_value("overlays", "auto", false))


static func address(page: String) -> String:
	return "file:///" + AppPaths.overlays().path_join(page).trim_prefix("/").replace(" ", "%20")


func _copy(page: String) -> void:
	DisplayServer.clipboard_set(address(page))
	notice.emit("Copied: %s" % address(page) if FileAccess.file_exists(AppPaths.overlays().path_join(page)) else "Copied. Publish once so the page exists.")


# ---------- the web link ----------
func _fill_web() -> void:
	_fill_remote()
	Ui.clear(web_box)
	web_box.add_child(Ui.label("AS A WEB LINK (GITHUB)", "SectionLabel"))
	var c := GithubUpload.connection()
	if c.is_empty():
		web_box.add_child(Ui.note("The broadcaster keeps one link and you update it from here, with nothing to send. It uses GitHub's free website hosting (GitHub Pages)."))
		web_box.add_child(Ui.note("The page is public: names, results, points and ratings. Never penalties or notes."))
		var b := Ui.btn("Set up...", _setup)
		b.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
		web_box.add_child(b)
		return
	var repo: String = c["repo"]
	web_box.add_child(Ui.label(GithubUpload.site(repo)))
	web_box.add_child(Ui.tick("Upload every time I publish", bool(c["auto"]), func(on): GithubUpload.save_connection(repo, c["token"], on)))
	var up := Ui.btn("Upload now", upload)
	up.disabled = _busy
	web_box.add_child(Ui.row([up, Ui.btn("Copy overlay link", _copy_link.bind(repo, "overlay.html")), Ui.btn("Copy control link", _copy_link.bind(repo, "control.html"))], 8))
	web_box.add_child(Ui.note("New to this? After the first upload, switch the site on once: Pages settings > Branch: main, / (root) > Save. A change is usually online within a few minutes."))
	web_box.add_child(Ui.row([Ui.btn("Pages settings", func(): OS.shell_open("https://github.com/%s/settings/pages" % repo)), Ui.btn("Disconnect", func():
		Ui.confirm(self, "Disconnect from GitHub?", "The token is removed from this computer. The site stays online as it is; delete the repository on GitHub to take it down.", "Disconnect", func():
			GithubUpload.disconnect_repo()
			_fill_web(), true))], 8))


func _copy_link(repo: String, page: String) -> void:
	var relay := OverlayRelay.connection()
	if page == "control.html" and not relay.is_empty():
		DisplayServer.clipboard_set("%s#key=%s" % [GithubUpload.site(repo, page), relay["key"]])
		notice.emit("Control link copied, with its key. Whoever has it can control the overlay: send it to the broadcaster only.")
		return
	DisplayServer.clipboard_set(GithubUpload.site(repo, page))
	notice.emit("Copied: %s" % GithubUpload.site(repo, page))


# ---------- the phone remote ----------
func _fill_remote() -> void:
	Ui.clear(remote_box)
	remote_box.add_child(Ui.label("PHONE REMOTE", "SectionLabel"))
	var c := GithubUpload.connection()
	var relay := OverlayRelay.connection()
	if relay.is_empty():
		remote_box.add_child(Ui.note("Lets the control page run on a phone or another computer than the one with OBS. It needs a small relay on a free Cloudflare account. Nothing touches the game." if not c.is_empty() else "Lets a phone control the overlay. Set up the web link above first."))
		var b := Ui.btn("Set up...", _setup_remote.bind(c))
		b.disabled = c.is_empty() or _busy
		b.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
		remote_box.add_child(b)
		return
	remote_box.add_child(Ui.label(str(relay["url"]).trim_prefix("https://")))
	remote_box.add_child(Ui.note("The same control link works on a phone and as an OBS dock, at the same time. Whoever has it can control the overlay, so send it to the broadcaster only."))
	var copy := Ui.btn("Copy control link", func(): _copy_link(str(c["repo"]), "control.html"))
	copy.disabled = c.is_empty()
	var fresh := Ui.btn("New key...", func():
		Ui.confirm(self, "Make a new key?", "The control link in use stops working once this is online. Send the broadcaster the new one.", "New key", func():
			OverlayRelay.save_connection(relay["url"], OverlayRelay.new_key())
			_republish(), true))
	var off := Ui.btn("Turn off", func():
		Ui.confirm(self, "Turn the phone remote off?", "The control page then works only on the computer with OBS. To remove the relay itself, delete grid-ledger-relay in Cloudflare.", "Turn off", func():
			OverlayRelay.turn_off()
			_republish(), true))
	fresh.disabled = _busy
	off.disabled = _busy
	remote_box.add_child(Ui.row([copy, fresh, off], 8))


# The pages learn about the relay from data.js, so a change has to be published and uploaded.
func _republish() -> void:
	_fill_remote()
	var c := GithubUpload.connection()
	await publish()
	if not c.is_empty() and not bool(c["auto"]):
		await _send(c)


func _setup_remote(c: Dictionary) -> void:
	var d := ConfirmationDialog.new()
	d.title = "Phone remote"
	d.ok_button_text = "Connect"
	d.get_ok_button().theme_type_variation = "AccentButton"
	d.dialog_hide_on_ok = false
	d.min_size = Vector2i(620, 0)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 8)
	d.add_child(v)
	var url := LineEdit.new()
	url.placeholder_text = "https://grid-ledger-relay.your-name.workers.dev"
	var said := Ui.note("", 560)
	said.add_theme_color_override("font_color", Color("eac45a"))
	var open := Button.new()
	open.text = "Upload the relay and open Cloudflare"
	open.pressed.connect(func():
		open.disabled = true
		said.text = "Uploading the relay to %s..." % c["repo"]
		var r: Dictionary = await _send_files(c)
		if not is_instance_valid(d):
			return
		open.disabled = false
		said.text = r["error"]
		if r["error"] == "":
			OS.shell_open(OverlayRelay.deploy_link(c["repo"], str(r.get("branch", "main")))))
	v.add_child(Ui.label("1. INSTALL THE RELAY", "SectionLabel"))
	v.add_child(Ui.note("Cloudflare opens in the browser: sign in or make a free account, connect GitHub when it asks, keep the names it suggests, and press Deploy.", 560))
	v.add_child(Ui.row([open]))
	v.add_child(Ui.label("2. PASTE ITS ADDRESS", "SectionLabel"))
	v.add_child(Ui.note("Cloudflare shows it when it is done (Visit). It ends in workers.dev.", 560))
	v.add_child(url)
	v.add_child(said)
	d.confirmed.connect(func():
		var u := OverlayRelay.clean_url(url.text)
		if u == "":
			said.text = "Paste the relay's address."
			return
		d.get_ok_button().disabled = true
		said.text = "Checking..."
		var wrong: String = await OverlayRelay.check(self, u)
		if not is_instance_valid(d):
			return
		d.get_ok_button().disabled = false
		if wrong != "":
			said.text = wrong
			return
		if OverlayRelay.save_connection(u, OverlayRelay.new_key()) != OK:
			said.text = "The connection could not be saved on this computer."
			return
		d.hide()
		await _republish())
	d.visibility_changed.connect(func():
		if not d.visible:
			d.queue_free())
	add_child(d)
	d.popup_centered()


# Three steps on one dialog: a repository, a token, connect.
func _setup() -> void:
	var d := ConfirmationDialog.new()
	d.title = "Overlays on GitHub"
	d.ok_button_text = "Connect"
	d.get_ok_button().theme_type_variation = "AccentButton"
	d.dialog_hide_on_ok = false
	d.min_size = Vector2i(620, 0)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 8)
	d.add_child(v)
	var repo := LineEdit.new()
	repo.placeholder_text = "your-name/oofs-overlays, or its address"
	var token := LineEdit.new()
	token.secret = true
	token.placeholder_text = "github_pat_..."
	var said := Ui.note("", 560)
	v.add_child(Ui.label("1. MAKE A REPOSITORY", "SectionLabel"))
	v.add_child(Ui.note("A new one, only for the overlays. Public (the free plan needs that). Everything else can stay as it is.", 560))
	v.add_child(Ui.row([Ui.btn("Open GitHub: new repository", func(): OS.shell_open("https://github.com/new"))]))
	v.add_child(repo)
	v.add_child(Ui.label("2. MAKE A TOKEN", "SectionLabel"))
	v.add_child(Ui.note("Repository access: Only select repositories, and pick that one. Permissions > Repositories > Contents: Read and write. When it expires, make a new one and connect again.", 560))
	v.add_child(Ui.row([Ui.btn("Open GitHub: new token", func(): OS.shell_open("https://github.com/settings/personal-access-tokens/new"))]))
	v.add_child(token)
	v.add_child(Ui.note("The token is a password for that repository. It stays on this computer, in no backup or export. Do not send it to anyone.", 560))
	said.add_theme_color_override("font_color", Color("eac45a"))
	v.add_child(said)
	d.confirmed.connect(func():
		var r := GithubUpload.clean_repo(repo.text)
		var t := token.text.strip_edges()
		if r == "" or t == "":
			said.text = "Fill in the repository (owner/name) and the token."
			return
		d.get_ok_button().disabled = true
		said.text = "Checking..."
		var c: Dictionary = await uploader.check(r, t)
		if not is_instance_valid(d):
			return
		d.get_ok_button().disabled = false
		if c["error"] != "":
			said.text = c["error"]
			return
		if GithubUpload.save_connection(r, t) != OK:
			said.text = "The connection could not be saved on this computer."
			return
		d.hide()
		_fill_web()
		notice.emit("Connected to %s. Press Upload now for the first upload.%s" % [r, " This repository is private: GitHub Pages then needs a paid plan." if c["private"] else ""]))
	d.visibility_changed.connect(func():
		if not d.visible:
			d.queue_free())
	add_child(d)
	d.popup_centered()


# Sends the published folder; publishes first when there is none yet.
func upload() -> void:
	var c := GithubUpload.connection()
	if c.is_empty() or _busy:
		return
	if not FileAccess.file_exists(AppPaths.overlays().path_join("data.js")):
		await publish()   # uploads by itself when that is ticked
		if bool(c["auto"]):
			return
	await _send(c)


# The upload itself, publishing first when there is nothing yet.
func _send_files(c: Dictionary) -> Dictionary:
	if _busy:
		return {"error": "Still publishing: try again in a moment."}
	_busy = true
	publish_btn.disabled = true
	_fill_web()
	var r := {"error": ""}
	if not FileAccess.file_exists(AppPaths.overlays().path_join("data.js")):
		r = await OverlayPack.publish(shell.graphics_view, shell)
		shell.progress_done()
	if r["error"] == "":
		r = await uploader.upload(c["repo"], c["token"], AppPaths.overlays())
	_busy = false
	publish_btn.disabled = false
	_fill_web()
	return r


func _send(c: Dictionary) -> void:
	notice.emit("Uploading to %s..." % c["repo"])
	var r: Dictionary = await _send_files(c)
	if r["error"] != "":
		notice.emit("Not uploaded. " + r["error"])
	elif int(r["changed"]) == 0:
		notice.emit("The site already has the latest overlays.")
	elif not bool(r["pages"]):
		notice.emit("Uploaded. One step left: switch the site on under Pages settings (Branch: main, / (root), Save).")
	else:
		notice.emit("Uploaded. The overlays update by themselves, usually within a few minutes.")


func refresh() -> void:
	_fill_web()
	auto.set_pressed_no_signal(_pref())
	Ui.clear(list)
	var all := CustomGraphic.all().filter(func(g): return g.get("overlay") is Dictionary)
	for g in all:
		list.add_child(_card(g))
	if all.is_empty():
		var c := Ui.card(list, "")
		c.add_child(Ui.label("No overlays yet", "HeaderMedium"))
		c.add_child(Ui.note("Start from + New overlay, or tick Stream overlay on any custom graphic. The live cards on the control page (rivalry, standings, name tag...) work without any."))
	var n := OverlayPack.overlays().size()
	publish_btn.text = "Publish %d overlay%s" % [n, "" if n == 1 else "s"] if n > 0 else "Publish"
	var f := AppPaths.overlays().path_join("data.js")
	last.text = "Published %s." % Time.get_datetime_string_from_unix_time(FileAccess.get_modified_time(f) + int(Time.get_time_zone_from_system().get("bias", 0)) * 60, true).left(16) if FileAccess.file_exists(f) else "Not published yet."


func _card(g: Dictionary) -> Control:
	var p := PanelContainer.new()
	p.theme_type_variation = "Card"
	var names := VBoxContainer.new()
	names.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	names.add_theme_constant_override("separation", 0)
	names.add_child(Ui.label(str(g.get("name", ""))))
	var o: Dictionary = g["overlay"]
	names.add_child(Ui.muted("%s  ·  %s" % [GraphicCard.PLACES.get(str(o.get("place", "")), ["?"])[0], LeagueSettings.label(str(g["champ"])) if str(g.get("champ", "")) != "" else "no championship"]))
	var id := str(g["id"])
	p.add_child(Ui.row([Ui.tick("", bool(o.get("publish", true)), func(on): _set_publish(id, on), "Part of what is published"), names, Ui.btn("Edit", func():
		shell.show_view("graphics")
		shell.graphics_view.open_kind("custom:" + id))], 12))
	return p


func _set_publish(id: String, on: bool) -> void:
	LeagueSettings.save_keys({"custom_graphics": CustomGraphic.all().map(func(g):
		if str(g["id"]) != id:
			return g
		var x: Dictionary = g.duplicate(true)
		x["overlay"]["publish"] = on
		return x)})
	refresh.call_deferred()


func publish() -> void:
	if _busy:
		return
	_busy = true
	publish_btn.disabled = true
	var r: Dictionary = await OverlayPack.publish(shell.graphics_view, shell)
	shell.progress_done()
	publish_btn.disabled = false
	_busy = false
	notice.emit(r["error"] if r["error"] != "" else "Published %d overlay%s, the control page and the latest standings to %s" % [r["count"], "" if r["count"] == 1 else "s", r["dir"]])
	if visible:
		refresh()
	var c := GithubUpload.connection()
	if r["error"] == "" and not c.is_empty() and bool(c["auto"]):
		await _send(c)


# After an import, when asked to.
func auto_publish() -> void:
	if _pref():
		publish()
