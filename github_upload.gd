class_name GithubUpload
extends Node
## Uploads the published overlays (overlay_pack.gd) to a GitHub repository, whose GitHub Pages site
## is then the broadcaster's link. One commit per upload, only the files that changed.
## The access token is kept on this computer only (user://private, outside the data folder), so it
## is in no backup, settings file or export, and it is never shown or logged. It should be a
## fine-grained token for that one repository with "Contents: read and write" and nothing else.

signal progress(text: String)

const STORE := "user://private/github.cfg"
const OWN := ["data.js", "overlay.html", "control.html", ".nojekyll"]            # ours in the root; pictures are in img/
const HARMLESS := ["readme.md", "license", "license.md", ".gitignore", "cname"]   # what a new repository can hold

static var api := "https://api.github.com"   # the tests point it at a stand-in
static var store := STORE


# ---------- the connection ----------
static func _pass() -> String:
	return "grid-ledger|" + OS.get_unique_id()


# {"repo": "owner/name", "token", "auto": upload whenever overlays are published} or {}
static func connection() -> Dictionary:
	var cfg := ConfigFile.new()
	if not FileAccess.file_exists(store) or cfg.load_encrypted_pass(store, _pass()) != OK:
		return {}
	var c := {"repo": str(cfg.get_value("github", "repo", "")), "token": str(cfg.get_value("github", "token", "")), "auto": bool(cfg.get_value("github", "auto", true))}
	return c if c["repo"] != "" and c["token"] != "" else {}


static func save_connection(repo: String, token: String, auto := true) -> Error:
	DirAccess.make_dir_recursive_absolute(store.get_base_dir())
	var cfg := ConfigFile.new()
	cfg.set_value("github", "repo", repo)
	cfg.set_value("github", "token", token)
	cfg.set_value("github", "auto", auto)
	return cfg.save_encrypted_pass(store, _pass())


static func disconnect_repo() -> void:
	if FileAccess.file_exists(store):
		DirAccess.remove_absolute(store)


# "owner/name" from what was typed or pasted (a GitHub address too); "" = neither.
static func clean_repo(text: String) -> String:
	var t := text.strip_edges().trim_prefix("https://").trim_prefix("http://").trim_prefix("www.").trim_prefix("github.com/").trim_suffix("/").trim_suffix(".git")
	var p := t.split("/")
	var rx := RegEx.create_from_string("^[A-Za-z0-9._-]+$")
	return "%s/%s" % [p[0], p[1]] if p.size() >= 2 and rx.search(p[0]) != null and rx.search(p[1]) != null else ""


# Where GitHub Pages serves a repository.
static func site(repo: String, page := "") -> String:
	var owner := repo.get_slice("/", 0)
	var rname := repo.get_slice("/", 1)
	var root := "https://%s.github.io/" % owner.to_lower()
	return (root if rname.to_lower() == owner.to_lower() + ".github.io" else root + rname + "/") + page


# ---------- requests ----------
# -> [status (0 = no connection), answer]
func _ask(token: String, method: int, path: String, body: Variant = null) -> Array:
	var http := HTTPRequest.new()
	http.timeout = 60.0
	add_child(http)
	var head := PackedStringArray(["Authorization: Bearer " + token, "Accept: application/vnd.github+json", "X-GitHub-Api-Version: 2022-11-28", "User-Agent: Grid-Ledger", "Content-Type: application/json"])
	if http.request(api + path, head, method, JSON.stringify(body) if body != null else "") != OK:
		http.queue_free()
		return [0, {}]
	var r: Array = await http.request_completed
	http.queue_free()
	if r[0] != HTTPRequest.RESULT_SUCCESS:
		return [0, {}]
	var json := JSON.new()
	var ok := json.parse((r[3] as PackedByteArray).get_string_from_utf8()) == OK
	return [int(r[1]), json.data if ok else {}]


static func _why(status: int, repo: String) -> String:
	match status:
		0:
			return "GitHub cannot be reached. Check the internet connection and try again."
		401:
			return "GitHub refused the token: it has expired, was deleted, or was not pasted whole. Make a new one and connect again."
		403:
			return "The token may not change %s (it needs Contents: Read and write), or GitHub asks to wait a while." % repo
		404:
			return "%s was not found with this token. Check the name, and that the token was made for that repository." % repo
		409, 422:
			return "%s changed while uploading. Try again." % repo
	return "GitHub answered with error %d. Try again later." % status


# Is the repository there, and may the token write to it? {"error", "branch", "pages", "private"}
func check(repo: String, token: String) -> Dictionary:
	var r := await _ask(token, HTTPClient.METHOD_GET, "/repos/" + repo)
	if r[0] != 200:
		return {"error": _why(r[0], repo)}
	if not bool(r[1].get("permissions", {}).get("push", false)):
		return {"error": _why(403, repo)}
	return {"error": "", "branch": str(r[1].get("default_branch", "main")), "pages": bool(r[1].get("has_pages", false)), "private": bool(r[1].get("private", false))}


# The name git gives a file's content: tells which files GitHub already has.
static func blob_sha(data: PackedByteArray) -> String:
	var h := HashingContext.new()
	h.start(HashingContext.HASH_SHA1)
	var head := ("blob %d" % data.size()).to_utf8_buffer()
	head.append(0)
	h.update(head)
	if not data.is_empty():
		h.update(data)
	return h.finish().hex_encode()


# The published folder: path in the repository -> content.
static func local_files(dir: String) -> Dictionary:
	var out := {".nojekyll": "\n".to_utf8_buffer()}   # tells GitHub to serve the files as they are
	for f in ["data.js", "overlay.html", "control.html"]:
		if FileAccess.file_exists(dir.path_join(f)):
			out[f] = FileAccess.get_file_as_bytes(dir.path_join(f))
	out.merge(OverlayRelay.files())   # the phone remote, for Cloudflare to install from
	for f in DirAccess.get_files_at(dir.path_join("img")):
		if f.ends_with(".png"):
			out["img/" + f] = FileAccess.get_file_as_bytes(dir.path_join("img").path_join(f))
	return out


# Uploads the folder. {"error", "changed": files, "pages": the site is switched on}
func upload(repo: String, token: String, dir: String) -> Dictionary:
	var base := "/repos/" + repo
	var files := local_files(dir)
	if not files.has("data.js"):
		return {"error": "Nothing is published yet."}
	var info := await check(repo, token)
	if info["error"] != "":
		return info
	var ref: String = "/git/ref/heads/" + str(info["branch"])
	var r := await _ask(token, HTTPClient.METHOD_GET, base + ref)
	if r[0] in [404, 409]:   # a repository without a first commit: give it one
		var first := await _ask(token, HTTPClient.METHOD_PUT, base + "/contents/README.md", {"message": "First commit", "branch": info["branch"],
			"content": Marshalls.utf8_to_base64("# Stream overlays\n\nPublished by Grid Ledger.\n")})
		if not first[0] in [200, 201]:
			return {"error": _why(first[0], repo)}
		r = await _ask(token, HTTPClient.METHOD_GET, base + ref)
	if r[0] != 200:
		return {"error": _why(r[0], repo)}
	var parent := str(r[1]["object"]["sha"])
	r = await _ask(token, HTTPClient.METHOD_GET, base + "/git/commits/" + parent)
	if r[0] != 200:
		return {"error": _why(r[0], repo)}
	var base_tree := str(r[1]["tree"]["sha"])
	r = await _ask(token, HTTPClient.METHOD_GET, base + "/git/trees/%s?recursive=1" % base_tree)
	if r[0] != 200:
		return {"error": _why(r[0], repo)}
	var there := {}
	for x in r[1].get("tree", []):
		if x["type"] == "blob":
			there[str(x["path"])] = str(x["sha"])
	# never in among other work: a repository with files that are not ours is left alone
	if not there.has("data.js") or not there.has("overlay.html"):
		for p in there:
			if not (OWN.has(p) or HARMLESS.has(str(p).to_lower())):
				return {"error": "%s already holds other files (%s...). Use a repository of its own for the overlays." % [repo, p]}
	var tree := []
	for p in files:
		var sha := blob_sha(files[p])
		if there.get(p, "") == sha:
			continue
		progress.emit("Uploading %s..." % p)
		r = await _ask(token, HTTPClient.METHOD_POST, base + "/git/blobs", {"content": Marshalls.raw_to_base64(files[p]), "encoding": "base64"})
		if r[0] != 201:
			return {"error": _why(r[0], repo)}
		tree.append({"path": p, "mode": "100644", "type": "blob", "sha": str(r[1]["sha"])})
	for p in there:   # overlays taken out since
		if str(p).begins_with("img/") and str(p).ends_with(".png") and not files.has(p):
			tree.append({"path": p, "mode": "100644", "type": "blob", "sha": null})
	if tree.is_empty():
		return {"error": "", "changed": 0, "pages": info["pages"], "branch": info["branch"]}
	r = await _ask(token, HTTPClient.METHOD_POST, base + "/git/trees", {"base_tree": base_tree, "tree": tree})
	if r[0] != 201:
		return {"error": _why(r[0], repo)}
	r = await _ask(token, HTTPClient.METHOD_POST, base + "/git/commits", {"message": "Overlays, %s" % Time.get_datetime_string_from_system(false, true).left(16), "tree": str(r[1]["sha"]), "parents": [parent]})
	if r[0] != 201:
		return {"error": _why(r[0], repo)}
	r = await _ask(token, HTTPClient.METHOD_PATCH, base + "/git/refs/heads/" + str(info["branch"]), {"sha": str(r[1]["sha"])})
	if r[0] != 200:
		return {"error": _why(r[0], repo)}
	return {"error": "", "changed": tree.size(), "pages": info["pages"], "branch": info["branch"]}
