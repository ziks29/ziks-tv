// html/tv.js page glue run in a vm with a fake DOM, real tvapp/render/player modules and a recording fetch
const assert = require('node:assert/strict');
const { test } = require('node:test');
const fs = require('node:fs');
const vm = require('node:vm');
const path = require('node:path');

class El {
  constructor(tag) { this.tag = tag; this.children = []; this.dataset = {}; this.listeners = {}; this._cls = new Set(); this.hidden = false; this.textContent = ''; this.innerHTML = '';
    this.style = { props: {}, setProperty: (k, v) => { this.style.props[k] = v; } };
    const self = this;
    this.classList = { add: (...c) => c.forEach(x => self._cls.add(x)), remove: (...c) => c.forEach(x => self._cls.delete(x)), toggle: (c, on) => { (on === undefined ? !self._cls.has(c) : on) ? self._cls.add(c) : self._cls.delete(c); }, contains: c => self._cls.has(c) };
  }
  set className(v) { this._cls = new Set(String(v).split(/\s+/).filter(Boolean)); }
  appendChild(c) { this.children.push(c); return c; }
  addEventListener(n, f) { (this.listeners[n] = this.listeners[n] || []).push(f); }
  getBoundingClientRect() { return { left: 100, top: 100, width: 400, height: 20 }; }
  closest() { return this.dataset.action ? this : null; }
}
const { makeDef } = require('./fake_addon.js');
// `scripts` maps a script url to what "running it" does (registering an addon); anything else fails to load
function load(scripts = {}) {
  const ids = {}, calls = [], docListeners = {}, winListeners = {};
  const video = new El('video');
  Object.assign(video, { paused: true, readyState: 4, duration: 100, currentTime: 0, volume: 1, muted: false, play() { this.paused = false; return Promise.resolve(); }, pause() { this.paused = true; }, load() {}, removeAttribute() { this.src = ''; } });
  ids.movie = video;
  const head = { appendChild(el) { setImmediate(() => { const f = scripts[el.src]; if (f) { f(sandbox); el.onload(); } else el.onerror(); }); return el; } };
  const document = { head, createElement: (t) => new El(t), getElementById: (id) => ids[id] || (ids[id] = new El('div')), addEventListener: (n, f) => { (docListeners[n] = docListeners[n] || []).push(f); } };
  const timers = [];
  const sandbox = {
    document, console, performance: { now: () => 0 }, Date, URLSearchParams, Promise, Math, Number, String, JSON, Object, Array,
    setInterval: (f) => { timers.push(f); return timers.length; }, setTimeout: () => 0, clearTimeout() {},
    fetch: (url, opts) => {
      calls.push({ url, body: opts && opts.body ? JSON.parse(opts.body) : null });
      return Promise.resolve({ json: () => Promise.resolve({ ok: true }) });
    },
    CinemaYouTube: { createYouTube: (mk, rep, clk, ended, onState) => { sandbox.ytState = onState; return { apply() {}, stop() {}, volume() {}, tick() {}, duration: () => 0 }; }, makeBrowserPlayer() {}, loadAPI: () => Promise.resolve() },
  };
  sandbox.window = sandbox;
  sandbox.location = { search: '?key=prop_tv_flat_01@201,-101,60', hostname: 'cfx-nui-ziks-tv' };
  sandbox.window.location = sandbox.location;
  sandbox.window.addEventListener = (n, f) => { (winListeners[n] = winListeners[n] || []).push(f); };
  vm.createContext(sandbox);
  for (const f of ['player.js', 'access.js', 'tvapp.js', 'render.js', 'tv.js']) {
    vm.runInContext(fs.readFileSync(path.join(__dirname, '..', 'html', f), 'utf8'), sandbox, { filename: f });
  }
  const msg = (data) => winListeners.message.forEach(f => f({ data }));
  const click = (action, clientX = 300) => { const t = new El('button'); t.dataset.action = action; docListeners.click.forEach(f => f({ target: t, clientX })); };
  const cmds = () => calls.filter(c => c.url.endsWith('/tvCmd')).map(c => c.body);
  return { ids, calls, video, sandbox, msg, click, cmds, winListeners, docListeners, document, tick: () => timers.forEach(f => f()) };
}
const KEY = 'prop_tv_flat_01@201,-101,60';
const home = { key: KEY, power: true, view: 'home', revision: 1, playing: false, offset: 0, volume: 0.5 };

test('announces itself ready with its key', async () => {
  const p = load();
  p.winListeners.load.forEach(f => f());
  await new Promise(r => setImmediate(r));
  assert.ok(p.calls.some(c => c.url === 'https://ziks-tv/tvReady' && c.body.key === KEY));
});

test('layout message squeezes the root so a wide screen is not stretched', () => {
  const p = load();
  p.msg({ action: 'layout', aspect: 2.0 });
  assert.equal(p.ids.root.style.width, '1440px');
  assert.ok(Math.abs(parseFloat(/scaleX\(([\d.]+)\)/.exec(p.ids.root.style.transform)[1]) - 1280 / 1440) < 1e-6);
  p.msg({ action: 'layout', aspect: -3 });
  assert.equal(p.ids.root.style.width, '1280px', 'bad aspect falls back to 16:9');
});

test('home -> input -> typed link -> Enter posts the play command', async () => {
  const p = load();
  p.msg({ action: 'state', tv: home });
  assert.equal(p.ids.home.hidden, false);
  p.msg({ action: 'control', on: true }); p.msg({ action: 'key', key: 'Enter' });
  assert.equal(p.ids.input.hidden, false);
  for (const c of 'https://media.example.com/a.mp4') p.msg({ action: 'key', key: c });
  p.msg({ action: 'key', key: 'Enter' });
  assert.deepEqual(p.cmds().pop(), { key: KEY, cmd: 'play', kind: 'url', value: 'https://media.example.com/a.mp4' });
  p.msg({ action: 'paste', text: '' });
});

test('playing state starts the video at the synced offset; OSD click sends commands with the key', async () => {
  const p = load();
  p.msg({ action: 'state', tv: { ...home, view: 'playing', revision: 3, playing: true, offset: 42, videoUrl: 'https://media.example.com/a.mp4' } });
  await new Promise(r => setImmediate(r));
  assert.equal(p.video.src, 'https://media.example.com/a.mp4');
  assert.ok(Math.abs(p.video.currentTime - 42) < 0.5, 'seeked to the server offset');
  p.msg({ action: 'control', on: true });
  assert.equal(p.ids.osd.hidden, false);
  p.click('osd:stop'); assert.deepEqual(p.cmds().pop(), { key: KEY, cmd: 'stop' });
  p.video.duration = 200; p.video.listeners.loadedmetadata.forEach(f => f());
  p.click('seek', 300);                                  // bar spans x 100..500 -> 0.5 -> 100 s
  assert.deepEqual(p.cmds().pop(), { key: KEY, cmd: 'seek', t: 100 });
  p.click('vol', 500); assert.deepEqual(p.cmds().pop(), { key: KEY, cmd: 'volume', v: 1 });
});

test('volume message reaches the video element; shutdown/off stops everything', async () => {
  const p = load();
  p.msg({ action: 'state', tv: { ...home, view: 'playing', revision: 2, playing: true, offset: 0, videoUrl: 'https://media.example.com/a.mp4' } });
  await new Promise(r => setImmediate(r));
  p.msg({ action: 'volume', volume: 0.25 });
  assert.equal(p.video.volume, 0.25);
  p.msg({ action: 'state', tv: { ...home, power: false } });
  assert.equal(p.ids.home.hidden, true); assert.equal(p.ids.osd.hidden, true);
  assert.equal(p.video.paused, true);
});

test('stale state revisions after a stop cannot be blocked by the startup stop', async () => {
  const p = load();
  p.msg({ action: 'state', tv: { ...home, view: 'playing', revision: 1, playing: true, offset: 0, videoUrl: 'https://media.example.com/a.mp4' } });
  await new Promise(r => setImmediate(r));
  assert.equal(p.video.src, 'https://media.example.com/a.mp4', 'first real revision is accepted');
});

const URL1 = 'https://cfx-nui-ziks-tv-demo/html/demo.js';
const flush = () => new Promise(r => setTimeout(r, 15));

test('addon apps: the server list loads their scripts, the tile appears, the addon screen is drawn in the page', async () => {
  const log = {};
  const p = load({ [URL1]: (w) => w.TVAddons.register(makeDef(log)) });
  p.msg({ action: 'state', tv: home }); p.msg({ action: 'control', on: true });
  p.tick(); assert.deepEqual(p.ids.side.children.filter(t => t.dataset.action).map(t => t.dataset.action), ['tile:home', 'tile:link', 'tile:settings', 'tile:power'], 'no addon yet');
  p.msg({ action: 'apps', apps: [{ id: 'demo', scripts: [URL1] }] }); await flush(); p.tick();
  assert.deepEqual(p.ids.side.children.filter(t => t.dataset.action).map(t => t.dataset.action), ['tile:home', 'tile:link', 'tile:demo', 'tile:settings', 'tile:power'], 'the addon registered itself and got a sidebar entry');
  p.click('tile:demo'); p.tick(); assert.equal(p.ids.input.hidden, false); assert.equal(p.ids.inputLabel.textContent, 'Demo');
  for (const c of '4') p.msg({ action: 'key', key: c });
  p.msg({ action: 'key', key: 'Enter' }); p.tick();
  assert.equal(p.ids.grid.hidden, false); assert.equal(p.ids.gridList.children.length, 4);
  p.click('item:1'); assert.deepEqual(p.cmds().pop(), { key: KEY, cmd: 'play', kind: 'app', app: 'demo', data: { id: 2, title: 'Item 2', audio: 0 } });
  p.msg({ action: 'apps', apps: [{ id: 'demo', scripts: [URL1] }] }); await flush();
  assert.equal(log.instances, 1, 'the same list again loads nothing twice');
});

test('addon scripts: only cfx-nui html/*.js urls load; a failing script reports and is retried; bad lists are ignored', async () => {
  let runs = 0;
  const p = load({ [URL1]: (w) => { runs++; w.TVAddons.register(makeDef({})); } });
  p.msg({ action: 'apps', apps: [{ id: 'x', scripts: ['https://evil.example.com/a.js', 'http://cfx-nui-a/html/a.js', 'https://cfx-nui-a/html/../a.js', 'https://cfx-nui-a/other/a.js', 'https://cfx-nui-a/html/a.css', 5, null] }, 'junk', null] });
  p.msg({ action: 'apps', apps: 'nope' }); p.msg({ action: 'apps' });
  await flush(); assert.equal(runs, 0); assert.equal(p.calls.filter(c => c.url.endsWith('/tvError')).length, 0, 'unsafe urls are dropped silently, nothing is fetched');
  const p2 = load({});
  p2.msg({ action: 'apps', apps: [{ id: 'demo', scripts: [URL1] }] }); await flush();
  assert.ok(p2.calls.some(c => c.url.endsWith('/tvError') && /demo\.js/.test(c.body.error)), 'a script that does not load is reported');
  const n = p2.calls.length; p2.msg({ action: 'apps', apps: [{ id: 'demo', scripts: [URL1] }] }); await flush();
  assert.ok(p2.calls.length > n, 'the next list tries it again');
});

test('a playing addon app: the page asks the addon for the stream and reports a missing addon', async () => {
  const log = {};
  const p = load({ [URL1]: (w) => w.TVAddons.register(makeDef(log)) });
  p.msg({ action: 'apps', apps: [{ id: 'demo', scripts: [URL1] }] });
  p.msg({ action: 'state', tv: { ...home, view: 'playing', revision: 3, playing: true, offset: 5, app: { id: 'demo', data: { id: 7, title: 'Item 7', audio: 2 } } } });
  await flush();
  assert.deepEqual(log.streams, [{ id: 7, title: 'Item 7', audio: 2 }]);
  assert.equal(p.video.src, 'https://media.example.com/demo-7.m3u8', 'the addon decides the url');
  p.msg({ action: 'control', on: true }); p.tick();
  assert.equal(p.ids.osdTitle.textContent, 'Item 7'); assert.equal(p.ids.osdBtns.children.length, 6, 'addon OSD buttons');
  // an app nobody registered
  const q = load({});
  q.msg({ action: 'apps', apps: [] });
  q.msg({ action: 'state', tv: { ...home, view: 'playing', revision: 2, playing: true, app: { id: 'ghost', data: {} } } }); await flush();
  assert.ok(q.calls.some(c => c.url.endsWith('/tvError') && /ghost/.test(c.body.error)), 'told that the app is not loaded');
  assert.equal(q.video.src === undefined || q.video.src === '', true, 'nothing is played');
});

test('a TV state that needs an addon waits for the first app list instead of failing', async () => {
  const log = {};
  const p = load({ [URL1]: (w) => w.TVAddons.register(makeDef(log)) });
  p.msg({ action: 'state', tv: { ...home, view: 'playing', revision: 3, playing: true, offset: 0, app: { id: 'demo', data: { id: 1, title: 'Item 1', audio: 0 } } } });
  await flush(); assert.equal((log.streams || []).length, 0, 'state came before the apps: waiting');
  p.msg({ action: 'apps', apps: [{ id: 'demo', scripts: [URL1] }] }); await flush();
  assert.equal(log.streams.length, 1); assert.equal(p.video.src, 'https://media.example.com/demo-1.m3u8');
  assert.equal(p.calls.filter(c => c.url.endsWith('/tvError')).length, 0);
});

test('end of a video is reported with its revision', async () => {
  const p = load();
  p.msg({ action: 'state', tv: { ...home, view: 'playing', revision: 7, playing: true, offset: 0, videoUrl: 'https://media.example.com/a.mp4' } });
  await new Promise(r => setImmediate(r));
  p.video.listeners.ended.forEach(f => f());
  assert.deepEqual(p.cmds().pop(), { key: KEY, cmd: 'ended', rev: 7 });
});

test('mouse wheel: the page tells the app which list the pointer is over (looked up by position at wheel time); elsewhere it is the volume', async () => {
  const p = load();
  const items = Array.from({ length: 12 }, (_, i) => ({ kind: 'url', value: 'https://cdn.example.com/' + i + '.mp4' }));
  p.msg({ action: 'state', tv: { ...home, view: 'playing', revision: 2, playing: true, offset: 0, volume: 0.5, videoUrl: 'https://media.example.com/a.mp4', queue: { index: 1, count: 12 } } });
  await new Promise(r => setImmediate(r));
  p.msg({ action: 'lists', lists: { queue: { items, repeatOn: false }, history: {} } });
  p.msg({ action: 'control', on: true, native: true });
  p.click('osd:qlist');
  const volumes = () => p.cmds().filter(c => c.cmd === 'volume');
  p.msg({ action: 'wheel', dir: 1 });                                                          // the pointer was never seen: volume
  assert.equal(volumes().length, 1); assert.equal(volumes()[0].v, 0.55);
  p.document.elementFromPoint = (x, y) => ({ closest: () => ({ dataset: { wheel: x === 10 && y === 20 ? 'pn' : '' } }) });
  p.docListeners.mousemove.forEach(f => f({ clientX: 10, clientY: 20, target: new El('div') }));
  p.msg({ action: 'wheel', dir: -1 });
  assert.equal(volumes().length, 1, 'over the panel: no volume command');
  assert.equal(p.ids.pnSb.hidden, false); assert.equal(p.ids.pnSbThumb.style.top, '8.33%', 'scrolled one row of 12: the scrollbar moved');
  p.docListeners.mousemove.forEach(f => f({ clientX: 500, clientY: 400, target: new El('div') }));   // pointer moves onto the video
  p.msg({ action: 'wheel', dir: 1 }); assert.equal(volumes().length, 2, 'over the video: volume again');
  p.document.elementFromPoint = undefined; p.msg({ action: 'wheel', dir: 1 }); assert.equal(volumes().length, 3, 'no elementFromPoint: volume, never a crash');
});

test('online video: our own thumbnail covers the player until it plays, and again when paused or ended', async () => {
  const p = load();
  const yt = { key: KEY, power: true, view: 'playing', revision: 2, playing: true, offset: 0, volume: 0.5, youtubeId: 'Dw3fmd9ARvg' };
  p.msg({ action: 'state', tv: yt });
  await new Promise(r => setImmediate(r)); await new Promise(r => setImmediate(r));
  assert.equal(p.ids.ytcover.hidden, false, 'covered while loading');
  assert.equal(p.ids.ytcoverImg.src, 'https://i.ytimg.com/vi/Dw3fmd9ARvg/maxresdefault.jpg');
  p.ids.ytcoverImg.onerror(); assert.match(p.ids.ytcoverImg.src, /mqdefault/, 'no maxres: the smaller picture');
  p.ids.ytcoverImg.onerror(); assert.equal(p.ids.ytcoverImg.hidden, true, 'no picture at all: plain black');
  p.sandbox.ytState(3); assert.equal(p.ids.ytcover.hidden, false, 'buffering before the first frame stays covered');
  p.sandbox.ytState(1); assert.equal(p.ids.ytcover.hidden, true, 'playing: cover gone');
  p.sandbox.ytState(3); assert.equal(p.ids.ytcover.hidden, true, 'buffering mid-play does not flash the picture');
  p.sandbox.ytState(2); assert.equal(p.ids.ytcover.hidden, false, 'paused');
  p.sandbox.ytState(1); p.sandbox.ytState(0); assert.equal(p.ids.ytcover.hidden, false, 'ended: no suggestions grid');
  p.msg({ action: 'state', tv: { ...yt, revision: 3, view: 'home', youtubeId: undefined } });
  assert.equal(p.ids.ytcover.hidden, true, 'cover goes with the video');
});

test('lists without titles: the page looks them up itself and sends ONE titles command', async () => {
  const p = load();
  const urls = [];
  p.sandbox.fetch = (url, opts) => { urls.push(url); if (/\/tvCmd$/.test(url)) { p.calls.push({ url, body: JSON.parse(opts.body) }); return Promise.resolve({ ok: true, json: () => Promise.resolve({ ok: true }) }); }
    const id = /youtu\.be%2F([\w-]{11})/.exec(url)[1]; return id === 'bbbbbbbbbbb' || (id === 'ccccccccccc' && /oembed\?/.test(url)) ? Promise.resolve({ ok: false }) : Promise.resolve({ ok: true, json: () => Promise.resolve({ title: 'Title of ' + id }) }); };
  p.msg({ action: 'state', tv: home }); p.msg({ action: 'control', on: true });
  p.msg({ action: 'lists', lists: { queue: { items: [{ kind: 'youtube', value: 'https://youtu.be/aaaaaaaaaaa' }, { kind: 'youtube', value: 'https://youtu.be/bbbbbbbbbbb' }], repeatOn: false }, history: {} } });
  for (let i = 0; i < 6; i++) await new Promise((r) => setImmediate(r));
  assert.equal(urls.filter((u) => /youtube\.com\/oembed/.test(u)).length, 2);
  const t = p.cmds().filter((c) => c.cmd === 'titles');
  assert.deepEqual(t, [{ key: KEY, cmd: 'titles', items: [{ id: 'aaaaaaaaaaa', title: 'Title of aaaaaaaaaaa' }] }], 'only the lookup that worked is reported');
  p.msg({ action: 'lists', lists: { queue: { items: [{ kind: 'youtube', value: 'https://youtu.be/aaaaaaaaaaa' }, { kind: 'youtube', value: 'https://youtu.be/bbbbbbbbbbb' }], repeatOn: false }, history: {} } });
  for (let i = 0; i < 6; i++) await new Promise((r) => setImmediate(r));
  assert.equal(urls.filter((u) => /youtube\.com\/oembed/.test(u)).length, 2, 'asked once per video');
});
