// html/render.js against a tiny fake DOM (no browser)
const assert = require('node:assert/strict');
const { test } = require('node:test');
const { createApp } = require('../html/tvapp.js');
const { createRenderer, formatTime } = require('../html/render.js');
const { makeDef } = require('./fake_addon.js');
const mk = (withAddon) => createApp({ send() {}, clock: () => 0, addons: () => (withAddon ? [defOf] : []) });
const defOf = makeDef({});

class El {
  constructor(tag) { this.tag = tag; this.children = []; this.dataset = {}; this.style = { setProperty() {} }; this._cls = new Set(); this.hidden = false; this.textContent = ''; this.innerHTML = ''; this.attrs = {};
    const self = this;
    this.classList = { add: (...c) => c.forEach(x => self._cls.add(x)), remove: (...c) => c.forEach(x => self._cls.delete(x)), toggle: (c, on) => { (on === undefined ? !self._cls.has(c) : on) ? self._cls.add(c) : self._cls.delete(c); }, contains: c => self._cls.has(c) };
  }
  set className(v) { this._cls = new Set(String(v).split(/\s+/).filter(Boolean)); }
  get className() { return [...this._cls].join(' '); }
  appendChild(c) { this.children.push(c); return c; }
  append(...cs) { cs.forEach(c => this.children.push(c)); }
  setAttribute(k, v) { this.attrs[k] = v; }
}
function dom() {
  const ids = {};
  const doc = { createElement: (t) => new El(t), getElementById: (id) => (ids[id] = ids[id] || new El('div')) };
  return { doc, ids };
}
const home = { key: 'k', power: true, view: 'home', revision: 1, playing: false, offset: 0, volume: 0.5 };
const playing = { key: 'k', power: true, view: 'playing', revision: 2, playing: true, offset: 125, volume: 0.5, app: { id: 'demo', data: { id: 2, title: 'Test film' } } };

test('formatTime', () => {
  assert.equal(formatTime(0), '0:00'); assert.equal(formatTime(65), '1:05'); assert.equal(formatTime(3725), '1:02:05');
  assert.equal(formatTime(-4), '0:00'); assert.equal(formatTime(NaN), '0:00');
});

test('input view shows label, text, error, and escapes nothing into innerHTML', () => {
  const { doc, ids } = dom();
  const r = createRenderer(doc); const app = createApp({ send() {}, clock: () => 0 });
  app.setTv(home); app.setControl(true); app.key('Enter');
  for (const c of '<img src=x onerror=1>') app.key(c);
  app.key('Enter');
  r.render(app.model());
  assert.equal(ids.input.hidden, false); assert.equal(ids.home.hidden, true);
  assert.equal(ids.fieldText.textContent, '<img src=x onerror=1>', 'user text goes through textContent');
  assert.ok(ids.inputError.textContent.length > 0);
  assert.equal(ids.inputLabel.textContent, 'Link'); assert.ok(ids.inputIcon.innerHTML.includes('<svg'));
  assert.match(ids.inputHint.textContent, /Enter to play/, 'default hint'); assert.equal(ids.submitBtn.title, 'Play', 'the play button is an arrow icon (title = Play)'); assert.match(ids.submitBtn.innerHTML, /<svg/);
});

test('player view: OSD shown with times/progress/volume, extra buttons and title from the addon; hidden class when idle', () => {
  const { doc, ids } = dom();
  let t = 0; const r = createRenderer(doc); const app = createApp({ send() {}, clock: () => t, addons: () => [defOf] });
  app.setTv(playing); app.setControl(true); app.setMeta({ duration: 250 });
  r.render(app.model());
  assert.equal(ids.osd.hidden, false); assert.ok(ids.osd.classList.contains('show'));
  assert.equal(ids.tPos.textContent, '2:05'); assert.equal(ids.tDur.textContent, '4:10');
  assert.equal(ids.progressFill.style.width, '50%');
  assert.equal(ids.volFill.style.width, '50%'); assert.equal(ids.volText.textContent, '50%');
  assert.equal(ids.osdTitle.textContent, 'Test film');
  assert.deepEqual(ids.osdBtns.children.map(b => b.dataset.action), ['osd:rew', 'osd:play', 'osd:fwd', 'osd:next', 'osd:menu', 'osd:stop'], 'core buttons + the addon buttons, in the addon\'s order');
  assert.ok(ids.osdBtns.children[1].classList.contains('focus'), 'play is focused first');
  assert.ok(ids.osdBtns.children.every(b => b.innerHTML.includes('<svg')), 'addon buttons use the addon icons');
  const play = ids.osdBtns.children[1]; r.render(app.model()); assert.equal(ids.osdBtns.children[1], play, 'buttons are not rebuilt while the list is unchanged');
  app.setTv({ ...playing, revision: 3, app: { id: 'demo', data: { id: 9, title: 'Last' } } }); r.render(app.model());
  assert.deepEqual(ids.osdBtns.children.map(b => b.dataset.action), ['osd:rew', 'osd:play', 'osd:fwd', 'osd:menu', 'osd:stop'], 'the list follows the addon');
  assert.equal(ids.osdBtns.children[1], play, 'a button is reused when it comes back');
  t = 10000; r.render(app.model());
  assert.ok(ids.osd.classList.contains('show'), 'the panel stays while controlling (never fades)');
  const off = createApp({ send() {}, clock: () => 0 }); r.render(off.model());
  assert.equal(ids.home.hidden, true); assert.equal(ids.input.hidden, true); assert.equal(ids.osd.hidden, true); assert.equal(ids.grid.hidden, true, 'powered off: nothing drawn');
  const plain = dom(); const r3 = createRenderer(plain.doc); const a3 = mk(false);
  a3.setTv({ ...home, view: 'playing', playing: true, revision: 2, videoUrl: 'https://x.example.com/a.mp4' }); a3.setControl(true); r3.render(a3.model());
  assert.deepEqual(plain.ids.osdBtns.children.map(b => b.dataset.action), ['osd:rew', 'osd:play', 'osd:fwd', 'osd:qlist', 'osd:stop'], 'plain video: the core buttons + the playlist button (no Power)');
});

test('addon input screen uses the input layer with its own icon, label, hint and button text', () => {
  const { doc, ids } = dom(); const r = createRenderer(doc);
  r.render({ view: 'app', tiles: [], focus: null, input: null, control: true, screen: { type: 'input', icon: defOf.icon, label: 'Demo', text: 'abc', error: null, hint: 'Digits', submit: 'Open' } });
  assert.equal(ids.input.hidden, false); assert.equal(ids.grid.hidden, true); assert.equal(ids.home.hidden, true);
  assert.equal(ids.inputLabel.textContent, 'Demo'); assert.equal(ids.inputHint.textContent, 'Digits'); assert.equal(ids.submitBtn.title, 'Open'); assert.equal(ids.fieldText.textContent, 'abc');
  assert.equal(ids.inputIcon.innerHTML, defOf.icon);
  r.render({ view: 'app', tiles: [], focus: null, input: null, control: true, screen: { type: 'input', icon: '<img src=x onerror=1>', label: 'x', text: '' } });
  assert.equal(ids.inputIcon.innerHTML, '', 'an icon that is not an svg is dropped');
  r.render({ view: 'app', tiles: [], focus: null, input: null, control: true, screen: null });
  assert.equal(ids.input.hidden, true); assert.equal(ids.grid.hidden, true, 'an addon with no screen draws nothing instead of crashing');
});

test('list screen (addon): built once per page, focus moves cheaply, remote text only via textContent, pager', () => {
  const { doc, ids } = dom();
  const r = createRenderer(doc);
  const eps = []; for (let i = 1; i <= 20; i++) eps.push({ id: i, label: 'Episode ' + i, sub: i === 2 ? '<b onclick=x>evil</b>' : 'title ' + i });
  const model = (focus) => ({ view: 'app', tiles: [], focus: null, input: null, control: true,
    screen: { type: 'grid', stage: 'episodes', items: eps, focus, cols: 3, pageSize: 9, offset: Math.floor(focus / 9) * 9, title: 'Show <i>x</i> \u00b7 Season 1' } });
  r.render(model(0));
  assert.equal(ids.grid.hidden, false); assert.equal(ids.home.hidden, true); assert.equal(ids.input.hidden, true);
  assert.equal(ids.gridList.children.length, 9);
  assert.equal(ids.gridList.children[0].dataset.action, 'item:0');
  assert.equal(ids.gridTitle.textContent, 'Show <i>x</i> \u00b7 Season 1', 'title via textContent');
  const second = ids.gridList.children[1];
  assert.equal(second.children[1].textContent, '<b onclick=x>evil</b>'); assert.ok(!second.innerHTML.includes('evil'), 'never innerHTML');
  assert.ok(ids.gridList.children[0].classList.contains('focus'));
  const firstNode = ids.gridList.children[0];
  r.render(model(4));
  assert.equal(ids.gridList.children[0], firstNode, 'same page: nodes are reused (no rebuild, hover survives)');
  assert.ok(ids.gridList.children[4].classList.contains('focus') && !firstNode.classList.contains('focus'));
  r.render(model(10));
  assert.equal(ids.gridList.children.length, 9); assert.equal(ids.gridList.children[0].dataset.action, 'item:9', 'next page rebuilt');
  assert.equal(ids.gridPager.hidden, false); assert.equal(ids.pageText.textContent, '2 / 3');
  r.render({ view: 'app', tiles: [], focus: null, input: null, control: true, screen: { type: 'grid', stage: 'error', items: [], focus: 0, status: 'Not found (KP 1)', error: true, title: '' } });
  assert.equal(ids.gridStatus.textContent, 'Not found (KP 1)'); assert.ok(ids.gridStatus.classList.contains('error')); assert.equal(ids.gridList.children.length, 0);
  assert.equal(ids.gridPager.hidden, true);
});

test('sidebar: built from model().nav (built-ins + addon, Lucide svg, no emoji), reused while unchanged, mini on other screens', () => {
  const { doc, ids } = dom();
  const r = createRenderer(doc); const app = mk(true);
  app.setTv(home); app.setControl(true); r.render(app.model());
  const items = () => ids.side.children;
  assert.deepEqual(items().filter(t => t.dataset.action).map(t => t.dataset.action), ['tile:home', 'tile:link', 'tile:demo', 'tile:settings', 'tile:power']);
  assert.equal(ids.side.hidden, false); assert.ok(!ids.side.classList.contains('mini'));
  assert.ok(items().filter(t => t.dataset.action).every(t => t.innerHTML.includes('<svg')), 'every entry has an svg icon (the addon brings its own)');
  assert.ok(items().some(t => t.className === 'grow'), 'a spacer pushes Settings and Power to the bottom');
  const link = items().find(t => t.dataset.action === 'tile:link'); r.render(app.model());
  assert.equal(items().find(t => t.dataset.action === 'tile:link'), link, 'entries are not rebuilt while the list is unchanged');
  assert.ok(link.classList.contains('on')); assert.ok(items().find(t => t.dataset.action === 'tile:home').classList.contains('cur'));
  assert.ok(items().find(t => t.dataset.action === 'tile:settings').classList.contains('off'), 'Settings is drawn but inert without an access status');
  app.key('Enter'); r.render(app.model()); assert.ok(ids.side.classList.contains('mini'), 'icons only on the Link screen'); assert.ok(link.classList.contains('cur'));
  const solo = dom(); const r2 = createRenderer(solo.doc); const a2 = mk(false); a2.setTv(home); r2.render(a2.model());
  assert.equal(solo.ids.side.children.filter(t => t.dataset.action).length, 4, 'without addons: 4 entries');
  assert.ok(!/[\u{1F300}-\u{1FAFF}\u2600-\u27BF]/u.test(items().map(t => t.innerHTML).join('')), 'no emoji');
  app.setTv(playing); r.render(app.model()); assert.equal(ids.side.hidden, true, 'no sidebar while a video plays');
});

test('home view: only the home layer, card + up next + history + buttons, focus classes; bystanders see no focus', () => {
  const { doc, ids } = dom();
  const r = createRenderer(doc); const app = mk(true);
  const q = [{ kind: 'youtube', value: 'https://youtu.be/M7lc1UVf-VE', title: '<b>A</b>' }, { kind: 'url', value: 'https://cdn.example.com/b.mp4' }];
  app.setTv({ ...home, last: { youtubeId: 'M7lc1UVf-VE' } }); app.setControl(true);
  app.setLists({ queue: { items: q, repeatOn: false }, history: { link: [{ kind: 'url', value: 'https://cdn.example.com/h.mp4' }] } });
  r.render(app.model());
  assert.equal(ids.home.hidden, false); assert.equal(ids.input.hidden, true); assert.equal(ids.osd.hidden, true); assert.equal(ids.grid.hidden, true); assert.equal(ids.form.hidden, true);
  assert.equal(ids.shelfKicker.textContent, 'Last played'); assert.equal(ids.shelfImg.src, 'https://i.ytimg.com/vi/M7lc1UVf-VE/hqdefault.jpg'); assert.equal(ids.shelfImg.hidden, false);
  assert.equal(ids.upRows.children.length, 2); assert.equal(ids.upRows.children[0].dataset.action, 'up:0');
  assert.equal(ids.upRows.children[0].children[1].children[0].textContent, '<b>A</b>', 'titles go through textContent'); assert.ok(!ids.upRows.children[0].innerHTML.includes('<b>A'));
  assert.equal(ids.upRows.children[0].children[0].children[0].src, 'https://i.ytimg.com/vi/M7lc1UVf-VE/mqdefault.jpg', 'YouTube rows get a thumbnail'); assert.ok(ids.upRows.children[1].children[0].innerHTML.includes('<svg'), 'a direct link gets the placeholder');
  assert.equal(ids.hhBox.hidden, false); assert.equal(ids.hhRows.children.length, 1);
  assert.equal(ids.actLink.hidden, false); assert.equal(ids.actApp.hidden, false); assert.equal(ids.actApp.dataset.action, 'b:demo');
  const rows = ids.upRows.children[0]; r.render(app.model()); assert.equal(ids.upRows.children[0], rows, 'rows are reused while the list is unchanged');
  app.key('ArrowRight'); app.key('ArrowDown'); r.render(app.model());
  assert.ok(ids.upRows.children[0].classList.contains('focus')); assert.ok(!ids.shelf.classList.contains('focus')); assert.ok(ids.side.children.every(t => !t.classList.contains('on')), 'the sidebar lets go');
  app.setControl(false); r.render(app.model());
  assert.ok(ids.upRows.children.every(t => !t.classList.contains('focus')), 'bystanders see no focus ring'); assert.ok(ids.side.children.every(t => !t.classList.contains('on')));
  const empty = dom(); const r3 = createRenderer(empty.doc); const a3 = mk(false); a3.setTv(home); r3.render(a3.model());
  assert.equal(empty.ids.hhBox.hidden, true, 'no history: no History row'); assert.match(empty.ids.upRows.children[0].textContent, /empty/i); assert.equal(empty.ids.actApp.hidden, true);
});

test('home card: text via textContent, image only through src, an unknown host is dropped, progress', () => {
  const { doc, ids } = dom(); const r = createRenderer(doc);
  const base = { view: 'home', focus: null, input: null, control: true, screen: null, osd: null, nav: null, cursor: true, home: { title: 'Home', up: { items: [] }, hist: { items: [] }, acts: [],
    now: { kicker: 'Last played', title: '<b>t</b>', text: 'Press Enter', image: 'https://i.ytimg.com/vi/M7lc1UVf-VE/hqdefault.jpg', progress: 0.5 } } };
  r.render(base);
  assert.equal(ids.shelfTitle.textContent, '<b>t</b>'); assert.equal(ids.shelfImg.src, 'https://i.ytimg.com/vi/M7lc1UVf-VE/hqdefault.jpg'); assert.equal(ids.shelfImg.hidden, false);
  assert.equal(ids.shelfProgress.hidden, false); assert.equal(ids.shelfProgressFill.style.width, '50%'); assert.equal(ids.cursor.hidden, false);
  r.render({ ...base, cursor: false, home: { ...base.home, now: { ...base.home.now, image: 'https://evil.example.com/a.jpg', progress: null, focus: true } } });
  assert.equal(ids.shelfImg.hidden, true, 'only the YouTube thumbnail host'); assert.equal(ids.shelfProgress.hidden, true); assert.ok(ids.shelf.classList.contains('focus')); assert.equal(ids.cursor.hidden, true);
});

test('Settings form: two groups, rows and sliders, focus class, rebuilt only when the content changes', () => {
  const { doc, ids } = dom(); const r = createRenderer(doc);
  const mkm = (focus, pos) => ({ view: 'app', nav: null, focus: null, input: null, control: true, screen: { type: 'form', stage: 'root:1', title: 'Settings', subtitle: 'sub', focus, note: '', groups: [
    { label: 'Access', items: [{ id: 'mode', index: 0, kind: 'row', label: 'Who can control', value: 'Admins only', chev: true }] },
    { label: 'Range', note: 'Sound note', items: [{ id: 'range', index: 1, kind: 'slider', label: 'Draw distance', value: '25 m', pos, min: '3 m', max: '60 m' }, { id: 'save', index: 2, kind: 'button', label: 'Save' }] }] } });
  r.render(mkm(0, 0.4));
  assert.equal(ids.form.hidden, false); assert.equal(ids.grid.hidden, true); assert.equal(ids.formTitle.textContent, 'Settings');
  assert.equal(ids.formGroups.children.length, 2);
  const g2 = ids.formGroups.children[1].children[1];
  assert.equal(g2.children[0].className, 'sl'); assert.equal(g2.children[0].children[1].dataset.action, 'slider:range', 'the track is the mouse target');
  assert.equal(g2.children[0].children[1].children[0].style.width, '40%'); assert.equal(g2.children[0].children[1].children[1].style.left, '40%');
  assert.equal(g2.children[1].dataset.action, 'item:2');
  const first = ids.formGroups.children[0];
  r.render(mkm(1, 0.4)); assert.equal(ids.formGroups.children[0], first, 'focus moves are class toggles');
  assert.ok(g2.children[0].classList.contains('on')); assert.ok(!first.children[1].children[0].classList.contains('on'));
  r.render(mkm(1, 0.7)); assert.notEqual(ids.formGroups.children[0], first, 'a changed value rebuilds the groups');
  r.render({ view: 'home', nav: null, focus: null, input: null, control: true, screen: null, home: null }); assert.equal(ids.form.hidden, true);
});
