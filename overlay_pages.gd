class_name OverlayPages
extends RefCounted
## The two web pages of the published overlays (overlay_pack.gd writes them beside data.js and the
## pictures). Plain HTML and JavaScript, no libraries, no internet needed.
##   overlay.html  goes in OBS as a browser source, 1920 x 1080. It shows what the control page
##                 picked; with "#show=<id>" it always shows that one overlay.
##   control.html  for whoever runs the stream: an OBS dock or any browser tab on the same PC.
## They talk through localStorage and BroadcastChannel, which work between pages of the same
## browser and the same address. Names are only ever put on a page as text, never as HTML.

const SHARED := r"""
const KEY = 'grid-ledger-overlay';
const read = () => { try { return JSON.parse(localStorage.getItem(KEY)) || {} } catch (e) { return {} } };
const el = (tag, cls, text) => { const e = document.createElement(tag); if (cls) e.className = cls; if (text !== undefined) e.textContent = text; return e };
const champ = k => (GL.champs.find(c => c.key === k) || GL.champs[0]);
const avg = a => a.length ? a.reduce((x, y) => x + y, 0) / a.length : 0;
const short = n => { const p = n.split(' '); return p.length < 2 || p[0].length < 2 ? n : p[0][0] + '. ' + p.slice(1).join(' ') };
// published again: reload, once the newer data is really there (a web host can answer with the old for a while)
function watch(free) {
  const mine = GL;
  setInterval(() => { const s = document.createElement('script'); s.src = 'data.js?t=' + Date.now(); s.onerror = () => s.remove();
    s.onload = () => { s.remove(); const newer = GL.stamp > mine.stamp; GL = mine; if (newer && free()) location.reload() }; document.head.append(s) }, 20000);
}
// two drivers of a championship: [label, left, right, 1 left better / -1 right / 0 level]
function rivalry(c, a, b) {
  const ahead = f => { let x = 0, y = 0; a[f].forEach((p, i) => { const q = b[f][i]; if (p && q) p < q ? x++ : y++ }); return [x, y] };
  const cmp = (x, y, low) => x === y ? 0 : ((x < y) === !!low ? 1 : -1);
  const r = ahead('races'), q = ahead('quali'), av = [avg(a.races.filter(Boolean)), avg(b.races.filter(Boolean))];
  return { race: r, rows: [
    ['Points', a.points, b.points, cmp(a.points, b.points)], ['Wins', a.wins, b.wins, cmp(a.wins, b.wins)],
    ['Podiums', a.pod, b.pod, cmp(a.pod, b.pod)], ['Average finish', av[0].toFixed(1), av[1].toFixed(1), cmp(+av[0].toFixed(1), +av[1].toFixed(1), 1)],
    ['Ahead in qualifying', q[0], q[1], cmp(q[0], q[1])], ['Rating', a.rating, b.rating, cmp(a.rating, b.rating)]] };
}
"""

const OVERLAY := r"""<!doctype html><html lang="en"><head><meta charset="utf-8"><link rel="icon" href="data:,"><title>Grid Ledger overlay</title><style>
html,body{margin:0;background:transparent;overflow:hidden}
body{width:1920px;height:1080px;font-family:"Segoe UI",Inter,Roboto,sans-serif;color:var(--text);position:relative}
.it{position:absolute;inset:0;opacity:0;transform:translate(var(--dx,0),var(--dy,0));transition:opacity .35s ease,transform .45s cubic-bezier(.2,.8,.2,1);pointer-events:none}
.it.on{opacity:1;transform:none}.it img{position:absolute;inset:0;width:1920px;height:1080px}
@media (prefers-reduced-motion:reduce){.it{transition:opacity .2s;transform:none}}
.box{position:absolute;background:color-mix(in srgb,var(--bg) 93%,transparent);border-left:8px solid var(--accent);border-radius:12px;padding:16px 26px 18px;box-sizing:border-box}
.rival{left:512px;width:1072px;bottom:206px}.card{right:40px;top:40px;width:600px}
.t{font-weight:700;font-size:19px;letter-spacing:.06em;color:var(--head);text-transform:uppercase;display:flex;justify-content:space-between;margin-bottom:6px}
.t span:last-child{color:var(--muted)}
.vs{display:grid;grid-template-columns:1fr 190px 1fr;align-items:center}
.nm{font-weight:800;font-size:40px;line-height:1.1;white-space:nowrap;overflow:hidden;text-overflow:ellipsis}.r{text-align:right}
.pl{color:var(--muted);font-size:20px}.sc{text-align:center}.sc b{display:block;font-size:54px;font-weight:800;line-height:1}.sc small{color:var(--muted);font-size:17px}
.g{display:grid;grid-template-columns:1fr 1fr 1fr;gap:8px 26px;margin-top:14px}
.k{display:grid;grid-template-columns:1fr auto 1fr;align-items:baseline;font-size:24px;font-weight:700;background:var(--panel);border-radius:8px;padding:5px 14px}
.k i{font-style:normal;font-weight:400;font-size:16px;color:var(--muted)}.k b:last-child{text-align:right}.up{color:var(--accent)}
.st{display:grid;grid-template-columns:repeat(4,1fr);gap:8px;margin-top:12px}.st div{background:var(--panel);border-radius:8px;padding:8px 12px}
.st b{display:block;font-size:30px;font-weight:800}.st span{font-size:15px;color:var(--muted)}
.rd{display:flex;gap:6px;margin-top:8px}.rd div{flex:1;background:var(--panel);border-radius:8px;text-align:center;padding:6px 2px;min-width:0}
.rd b{display:block;font-size:22px}.rd span{font-size:13px;color:var(--muted);display:block;white-space:nowrap;overflow:hidden;text-overflow:ellipsis}
</style></head><body><script>document.write('<script src="data.js?t=' + Date.now() + '"><\/script>')</script><script>
@SHARED@
for (const [k, v] of Object.entries(GL.colors)) document.documentElement.style.setProperty('--' + k, v);
const only = (location.hash.match(/show=([^&]+)/) || location.search.match(/show=([^&]+)/) || [])[1];
const from = { left: ['-60px', 0], right: ['60px', 0], top: [0, '-50px'], bottom: [0, '50px'] };
const nodes = {};
function rivalCard(s) {
  const c = champ(s.champ), a = c.drivers.find(d => d.id === s.a), b = c.drivers.find(d => d.id === s.b);
  if (!a || !b || a === b) return null;
  const m = rivalry(c, a, b), x = el('div', 'box rival'), t = el('div', 't');
  t.append(el('span', '', 'Rivalry'), el('span', '', c.label + ' · ' + c.season));
  const vs = el('div', 'vs'), l = el('div'), mid = el('div', 'sc'), r = el('div', 'r');
  l.append(el('div', 'nm', a.name), el('div', 'pl', 'P' + a.place + ' · ' + a.points + ' pts'));
  mid.append(el('b', '', m.race[0] + ' – ' + m.race[1]), el('small', '', 'ahead at the flag'));
  r.append(el('div', 'nm', b.name), el('div', 'pl', 'P' + b.place + ' · ' + b.points + ' pts'));
  vs.append(l, mid, r);
  const g = el('div', 'g');
  m.rows.filter(w => w[0] !== 'Points').concat([['Best finish', 'P' + Math.min(...a.races.filter(Boolean)), 'P' + Math.min(...b.races.filter(Boolean)), Math.sign(Math.min(...b.races.filter(Boolean)) - Math.min(...a.races.filter(Boolean)))]]).slice(0, 6).forEach(w => {
    const k = el('div', 'k'); k.append(el('b', w[3] > 0 ? 'up' : '', w[1]), el('i', '', w[0]), el('b', w[3] < 0 ? 'up' : '', w[2])); g.append(k) });
  x.append(t, vs, g); return x;
}
function driverCard(s) {
  const c = champ(s.champ), d = c.drivers.find(d => d.id === s.a); if (!d) return null;
  const x = el('div', 'box card'), t = el('div', 't'); t.append(el('span', '', c.label), el('span', '', c.season));
  const st = el('div', 'st');
  [['P' + d.place, 'championship'], [d.points, 'points'], [d.wins, d.wins === 1 ? 'win' : 'wins'], [d.pod, d.pod === 1 ? 'podium' : 'podiums']].forEach(w => { const q = el('div'); q.append(el('b', '', w[0]), el('span', '', w[1])); st.append(q) });
  const rd = el('div', 'rd');
  d.races.forEach((p, i) => { const q = el('div'); q.append(el('b', p === 1 ? 'up' : '', p ? 'P' + p : '–'), el('span', '', c.rounds[i])); rd.append(q) });
  x.append(t, el('div', 'nm', d.name), el('div', 'pl', 'Rating ' + d.rating + (d.rank ? ' · ' + d.rank : '')), st, rd); return x;
}
function make(s) {
  const n = el('div', 'it'); let side = 'right';
  if (s.type === 'rivalry' || s.type === 'driver') {
    const x = s.type === 'rivalry' ? rivalCard(s) : driverCard(s); if (!x) return null; n.append(x); side = s.type === 'rivalry' ? 'bottom' : 'right';
  } else {
    const o = GL.overlays.find(o => o.id === s.id); if (!o) return null;
    const i = el('img'); i.src = o.file + '?t=' + GL.stamp; i.alt = ''; n.append(i); side = o.side;
  }
  const [dx, dy] = from[side] || from.bottom; n.style.setProperty('--dx', dx); n.style.setProperty('--dy', dy); return n;
}
function draw(state) {
  const want = only ? [{ id: decodeURIComponent(only) }] : (state.shown || []);
  const keys = want.map(s => JSON.stringify(s));
  for (const k in nodes) if (!keys.includes(k)) { const n = nodes[k]; delete nodes[k]; n.classList.remove('on'); setTimeout(() => n.remove(), 500) }
  want.forEach((s, i) => { if (nodes[keys[i]]) return; const n = make(s); if (!n) return; nodes[keys[i]] = n; document.body.append(n); const im = n.querySelector('img');
    const go = () => { void n.offsetWidth; n.classList.add('on') };   // no waiting for a frame: OBS may not draw a hidden source
    im && !im.complete ? im.onload = go : go() });
}
let last = '';
const tick = () => { const s = localStorage.getItem(KEY) || '{}'; if (s !== last) { last = s; draw(read()) } };
draw(read()); last = localStorage.getItem(KEY) || '{}';
if (!only) { addEventListener('storage', tick); setInterval(tick, 300); try { new BroadcastChannel(KEY).onmessage = e => { last = JSON.stringify(e.data); draw(e.data) } } catch (e) {} }
watch(() => true);
</script></body></html>
"""

const CONTROL := r"""<!doctype html><html lang="en"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1"><link rel="icon" href="data:,"><title>Overlay control</title><style>
*{box-sizing:border-box}body{margin:0;background:var(--bg);color:var(--text);font:15px/1.4 "Segoe UI",Inter,Roboto,sans-serif;padding:14px}
h1{font-size:18px;margin:0}h2{font-size:12px;letter-spacing:.07em;color:var(--muted);margin:20px 0 8px;text-transform:uppercase}
.top{display:flex;gap:10px;align-items:center;flex-wrap:wrap}.top h1{flex:1}
button,select,input{font:inherit;color:inherit;background:var(--panel);border:1px solid #ffffff22;border-radius:8px;padding:8px 12px;min-width:0}
button{cursor:pointer;font-weight:600}button:hover{border-color:#ffffff55}:focus-visible{outline:2px solid var(--accent);outline-offset:1px}
button.on{background:var(--accent);color:var(--ink);border-color:var(--accent)}button:disabled{opacity:.45;cursor:default}
.list{display:grid;grid-template-columns:repeat(auto-fill,minmax(210px,1fr));gap:10px}
.o{background:var(--panel);border:2px solid transparent;border-radius:10px;padding:8px;display:grid;gap:8px}.o.on{border-color:var(--accent)}
.o .pic{aspect-ratio:16/9;background:#56635c;border-radius:6px;overflow:hidden}.o img{width:100%;height:100%;display:block}
.o b{white-space:nowrap;overflow:hidden;text-overflow:ellipsis}.o .b{display:grid;grid-template-columns:1fr auto;gap:6px}.o small button,.link{font-size:12px;font-weight:400;color:var(--muted)}
.f{display:grid;grid-template-columns:repeat(auto-fit,minmax(170px,1fr));gap:8px;align-items:end}.f label{display:grid;gap:3px;font-size:12px;color:var(--muted)}
.f select,.f input{font-size:15px;color:var(--text);width:100%}
.pre{position:relative;aspect-ratio:16/9;background:#56635c;border-radius:10px;overflow:hidden;max-width:720px}.pre iframe{border:0;width:1920px;height:1080px;transform-origin:0 0;position:absolute}
p{color:var(--muted);margin:6px 0}#msg{min-height:1.4em}
</style></head><body><script>document.write('<script src="data.js?t=' + Date.now() + '"><\/script>')</script>
<div class="top"><h1 id="name"></h1><label>Hide after <select id="auto"><option value="0">never</option><option value="8">8 s</option><option value="12">12 s</option><option value="20">20 s</option></select></label><button id="off">Hide everything</button></div>
<p id="msg" role="status"></p>
<h2>Rivalry</h2><div class="f"><label>Championship<select id="champ"></select></label><label>Driver<select id="a"></select></label><label>Against<select id="b"></select></label><button id="riv">Show rivalry</button><button id="drv">Show driver card</button></div>
<h2>Overlays</h2><div class="list" id="list"></div>
<h2>On stream now</h2><div class="pre" id="pre"><iframe src="overlay.html" title="What the overlay shows"></iframe></div>
<script>
@SHARED@
for (const [k, v] of Object.entries(GL.colors)) document.documentElement.style.setProperty('--' + k, v);
const $ = id => document.getElementById(id); let ch = null; try { ch = new BroadcastChannel(KEY) } catch (e) {}
let timers = {}, pending = 0, state = read();
const same = (x, y) => JSON.stringify(x) === JSON.stringify(y), place = s => s.type === 'rivalry' ? 'battle' : s.type === 'driver' ? 'top_right' : (GL.overlays.find(o => o.id === s.id) || {}).place;
function send(shown) { state = { shown, at: Date.now() }; try { localStorage.setItem(KEY, JSON.stringify(state)) } catch (e) { $('msg').textContent = 'This browser blocks storage, so the overlay cannot hear this page.' } if (ch) ch.postMessage(state); paint() }
const isOn = s => (state.shown || []).some(x => same(x, s));
function toggle(s) {
  const k = JSON.stringify(s); if (timers[k]) { clearTimeout(timers[k]); delete timers[k]; pending-- }
  if (isOn(s)) return send(state.shown.filter(x => !same(x, s)));
  send((state.shown || []).filter(x => place(x) !== place(s)).concat([s]));   // one overlay a place
  const n = +$('auto').value; if (n) { pending++; timers[k] = setTimeout(() => { delete timers[k]; pending--; if (isOn(s)) send(state.shown.filter(x => !same(x, s))) }, n * 1000) }
}
const riv = () => ({ type: 'rivalry', champ: $('champ').value, a: $('a').value, b: $('b').value }), drv = () => ({ type: 'driver', champ: $('champ').value, a: $('a').value });
function fill() { const c = champ($('champ').value); ['a', 'b'].forEach((k, n) => { const s = $(k), was = s.value; s.replaceChildren(...c.drivers.map(d => { const o = el('option', '', 'P' + d.place + '  ' + d.name); o.value = d.id; return o })); s.value = c.drivers.some(d => d.id === was) ? was : (c.drivers[n] || c.drivers[0]).id }); paint() }
function paint() {
  document.querySelectorAll('.o').forEach(n => { const on = isOn({ id: n.dataset.id }), b = n.querySelector('.go'); n.classList.toggle('on', on); b.classList.toggle('on', on); b.textContent = on ? 'Hide' : 'Show' });
  if (GL.champs.length) { const r = isOn(riv()), d = isOn(drv()); $('riv').classList.toggle('on', r); $('riv').textContent = r ? 'Hide rivalry' : 'Show rivalry'; $('riv').disabled = $('a').value === $('b').value; $('drv').classList.toggle('on', d); $('drv').textContent = d ? 'Hide driver card' : 'Show driver card' }
}
$('name').textContent = (GL.name ? GL.name + ' · ' : '') + 'Overlays'; $('msg').textContent = 'Published ' + GL.published;
$('off').onclick = () => send([]);
GL.overlays.forEach(o => { const n = el('div', 'o'); n.dataset.id = o.id; const p = el('div', 'pic'), i = el('img'); i.src = o.file + '?t=' + GL.stamp; i.alt = ''; p.append(i);
  const go = el('button', 'go', 'Show'); go.onclick = () => toggle({ id: o.id }); const cp = el('button', 'link', 'Link'); cp.title = 'Copy a link that always shows only this overlay, for its own OBS source';
  cp.onclick = async () => { const u = new URL('overlay.html#show=' + encodeURIComponent(o.id), location.href).href; try { await navigator.clipboard.writeText(u); $('msg').textContent = 'Link copied: ' + o.name } catch (e) { prompt('Copy this link', u) } };
  const b = el('div', 'b'); b.append(go, cp); n.append(p, el('b', '', o.name), b); $('list').append(n) });
if (!GL.overlays.length) $('list').append(el('p', '', 'No overlays published yet: make one in Grid Ledger, Overlays.'));
if (GL.champs.length) { $('champ').append(...GL.champs.map(c => { const o = el('option', '', c.label + ' · ' + c.season); o.value = c.key; return o })); ['champ', 'a', 'b'].forEach(k => $(k).onchange = k === 'champ' ? fill : paint); $('riv').onclick = () => toggle(riv()); $('drv').onclick = () => toggle(drv()); fill() }
else ['riv', 'drv', 'champ', 'a', 'b'].forEach(k => $(k).disabled = true);
const fit = () => { document.querySelector('.pre iframe').style.transform = 'scale(' + $('pre').clientWidth / 1920 + ')' }; addEventListener('resize', fit); fit(); paint();
addEventListener('storage', () => { state = read(); paint() });
watch(() => !pending);   // not while an overlay waits to be hidden: its timer would be lost
</script></body></html>
"""


static func overlay() -> String:
	return OVERLAY.replace("@SHARED@", SHARED)


static func control() -> String:
	return CONTROL.replace("@SHARED@", SHARED)
