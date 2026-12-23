class_name OverlayRelay
extends RefCounted
## The phone remote: a small Cloudflare Worker that passes what the control page shows on to the
## overlay on another device. Its files are uploaded beside the overlays (relay/, github_upload.gd),
## from where Cloudflare's own "Deploy" page installs it in William's free account.
## There is one secret, the control key. It is part of the control link, after the "#", so it never
## reaches GitHub. The room the overlay listens to is a hash of the key: the published data.js can
## name the room without letting anybody control it.
## Nothing here talks to the game: it only carries what somebody picked on the control page.

const VERSION := 1
const STORE := "user://private/relay.cfg"
static var store := STORE

const WORKER := r"""// Grid Ledger relay: passes "show this" from the control page to the overlay.
// One Durable Object per room. A room's name is a hash of its control key, so only somebody with
// the key can change what is shown; anybody can listen (the overlay is public anyway).
import { DurableObject } from 'cloudflare:workers';

const VERSION = @VERSION@, KEEP = 12 * 3600e3;   // a card left on is forgotten after twelve hours
const keyOf = s => s.type ? 'card:' + s.type : s.id;
const roomOf = async key => [...new Uint8Array(await crypto.subtle.digest('SHA-256', new TextEncoder().encode(key)))].map(b => b.toString(16).padStart(2, '0')).join('').slice(0, 24);

export default {
  async fetch(request, env) {
    const url = new URL(request.url), room = (url.pathname.match(/^\/room\/([0-9a-f]{24})$/) || [])[1];
    if (!room) return Response.json({ app: 'grid-ledger-relay', version: VERSION }, { headers: { 'Access-Control-Allow-Origin': '*' } });
    if (request.headers.get('Upgrade') !== 'websocket') return new Response('A web page connects here.', { status: 426 });
    return env.ROOMS.get(env.ROOMS.idFromName(room)).fetch(request);
  }
};

export class Room extends DurableObject {
  constructor(ctx, env) {
    super(ctx, env);
    ctx.setWebSocketAutoResponse(new WebSocketRequestResponsePair('ping', 'pong'));   // answered without waking the room
  }
  async fetch(request) {
    const url = new URL(request.url), [page, line] = Object.values(new WebSocketPair());
    if (this.ctx.getWebSockets().length >= 50) return new Response('This room is full.', { status: 503 });
    this.ctx.acceptWebSocket(line);
    line.serializeAttachment({ room: url.pathname.split('/')[2], overlay: url.searchParams.get('as') === 'overlay', control: false });
    line.send(JSON.stringify({ state: await this.state(), overlays: this.overlays() }));
    this.tell({ overlays: this.overlays() }, line);
    return new Response(null, { status: 101, webSocket: page });
  }
  async state() {
    const s = await this.ctx.storage.get('state');
    return s && Date.now() - s.at < KEEP ? s : null;
  }
  overlays(gone) { return this.ctx.getWebSockets().filter(w => w !== gone && w.readyState === 1 && (w.deserializeAttachment() || {}).overlay).length }
  tell(what, but) { const t = JSON.stringify(what); for (const w of this.ctx.getWebSockets()) if (w !== but) try { w.send(t) } catch (e) {} }
  async webSocketMessage(line, text) {
    let m; try { if (typeof text !== 'string' || text.length > 16000) return; m = JSON.parse(text) } catch (e) { return }
    const who = line.deserializeAttachment();
    if (typeof m.key === 'string') {
      who.control = await roomOf(m.key) === who.room; line.serializeAttachment(who);
      return line.send(JSON.stringify({ control: who.control }));
    }
    if (!who.control || !Array.isArray(m.shown)) return;
    const shown = m.shown.filter(s => s && typeof s === 'object').slice(0, 12), old = (await this.state()) || {}, until = {}, hide = m.hide || {}, now = Date.now();
    for (const s of shown) { const k = keyOf(s); if (k in hide) { if (hide[k] > 0) until[k] = now + Math.min(+hide[k], 3600) * 1000 } else if (old.until && old.until[k]) until[k] = old.until[k] }
    await this.save({ shown, until, at: now }, line);
  }
  // hiding after some seconds happens here: a phone that locks its screen stops its own timers
  async save(s, but) {
    await this.ctx.storage.put('state', s);
    const next = Object.values(s.until); if (next.length) await this.ctx.storage.setAlarm(Math.min(...next)); else await this.ctx.storage.deleteAlarm();
    this.tell({ state: s }, but);
  }
  async alarm() {
    const s = await this.state(); if (!s) return; const now = Date.now() + 50, over = k => s.until[k] && s.until[k] <= now;
    await this.save({ shown: s.shown.filter(x => !over(keyOf(x))), until: Object.fromEntries(Object.entries(s.until).filter(([k]) => !over(k))), at: s.at });
  }
  async webSocketClose(line) { try { line.close() } catch (e) {} this.tell({ overlays: this.overlays(line) }, line) }
  async webSocketError(line) { this.tell({ overlays: this.overlays(line) }, line) }
}
"""

const WRANGLER := """{
  "name": "grid-ledger-relay",
  "main": "worker.js",
  "compatibility_date": "2026-04-07",
  "durable_objects": { "bindings": [{ "name": "ROOMS", "class_name": "Room" }] },
  "migrations": [{ "tag": "v1", "new_sqlite_classes": ["Room"] }]
}
"""

const PACKAGE := """{
  "name": "grid-ledger-relay",
  "private": true,
  "description": "Passes what the Grid Ledger control page shows on to the overlay on another device.",
  "scripts": { "deploy": "wrangler deploy" },
  "devDependencies": { "wrangler": "^4" }
}
"""


# Uploaded beside the overlays: path -> content.
static func files() -> Dictionary:
	return {"relay/worker.js": WORKER.replace("@VERSION@", str(VERSION)).to_utf8_buffer(), "relay/wrangler.jsonc": WRANGLER.to_utf8_buffer(), "relay/package.json": PACKAGE.to_utf8_buffer()}


# Cloudflare's page that installs the relay from a public repository.
static func deploy_link(repo: String, branch := "main") -> String:
	return "https://deploy.workers.cloudflare.com/?url=" + ("https://github.com/%s/tree/%s/relay" % [repo, branch]).uri_encode()


# {"url": "https://...workers.dev", "key"} or {}
static func connection() -> Dictionary:
	var cfg := ConfigFile.new()
	if not FileAccess.file_exists(store) or cfg.load_encrypted_pass(store, GithubUpload._pass()) != OK:
		return {}
	var c := {"url": str(cfg.get_value("relay", "url", "")), "key": str(cfg.get_value("relay", "key", ""))}
	return c if c["url"] != "" and c["key"] != "" else {}


static func save_connection(url: String, key: String) -> Error:
	DirAccess.make_dir_recursive_absolute(store.get_base_dir())
	var cfg := ConfigFile.new()
	cfg.set_value("relay", "url", url)
	cfg.set_value("relay", "key", key)
	return cfg.save_encrypted_pass(store, GithubUpload._pass())


static func turn_off() -> void:
	if FileAccess.file_exists(store):
		DirAccess.remove_absolute(store)


static func new_key() -> String:
	return Crypto.new().generate_random_bytes(12).hex_encode()


static func room(key: String) -> String:
	return key.sha256_text().left(24)


# "https://host" from what was pasted; "" = not a web address. http only for this computer (tests).
static func clean_url(text: String) -> String:
	var t := text.strip_edges()
	if not t.contains("://"):
		t = "https://" + t
	var m := RegEx.create_from_string("^(https://[A-Za-z0-9-]+(\\.[A-Za-z0-9-]+)+|http://127\\.0\\.0\\.1:[0-9]+)(/.*)?$").search(t)
	return m.get_string(1).to_lower() if m != null else ""


# What data.js says about it: never the key.
static func public_part() -> Variant:
	var c := connection()
	return {"url": str(c["url"]).replace("https://", "wss://").replace("http://", "ws://"), "room": room(c["key"])} if not c.is_empty() else null


# Is a relay there? "" = yes, or what is wrong.
static func check(owner: Node, url: String) -> String:
	var http := HTTPRequest.new()
	http.timeout = 30.0
	owner.add_child(http)
	if http.request(url + "/") != OK:
		http.queue_free()
		return "That address cannot be opened."
	var r: Array = await http.request_completed
	http.queue_free()
	if r[0] != HTTPRequest.RESULT_SUCCESS:
		return "Nothing answers at that address. A new one can need a minute or two: try again."
	var data: Variant = JSON.parse_string((r[3] as PackedByteArray).get_string_from_utf8()) if int(r[1]) == 200 else null
	return "" if data is Dictionary and str(data.get("app", "")) == "grid-ledger-relay" else "Something else answers at that address, not the relay. Copy the workers.dev address of grid-ledger-relay."
