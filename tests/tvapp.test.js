// Smart TV app logic (pure): views, remote-style focus, text input, source parsing, commands
const assert = require('node:assert/strict');
const { test } = require('node:test');
const { createApp, parseSource } = require('../html/tvapp.js');
const { makeDef } = require('./fake_addon.js');

function make(withAddon = false) {
  const sent = [], log = {};
  let t = 1000;
  const defs = withAddon ? [makeDef(log)] : [];
  const app = createApp({ send: (m) => sent.push(m), clock: () => t, addons: () => defs });
  return { app, sent, log, defs, tick: (ms) => { t += ms; } };
}
const navIds = (app) => app.model().nav.items.filter((i) => i.id !== 'grow').map((i) => i.id);
const navOn = (app, id) => app.model().nav.items.find((i) => i.id === id).enabled;
const home = { key: 'k', power: true, view: 'home', revision: 1, playing: false, offset: 0, volume: 0.5 };
const playing = { key: 'k', power: true, view: 'playing', revision: 3, playing: true, offset: 10, volume: 0.5, videoUrl: 'https://m.example.com/a.mp4' };

test('parseSource: only direct files and YouTube (KP is an addon now), garbage', () => {
  assert.deepEqual(parseSource('https://media.example.com/a.mp4'), { cmd: 'play', kind: 'url', value: 'https://media.example.com/a.mp4' });
  assert.deepEqual(parseSource('https://media.example.com/a.m3u8?token=1'), { cmd: 'play', kind: 'url', value: 'https://media.example.com/a.m3u8?token=1' });
  assert.deepEqual(parseSource('https://youtu.be/M7lc1UVf-VE'), { cmd: 'play', kind: 'youtube', value: 'https://youtu.be/M7lc1UVf-VE' });
  assert.ok(parseSource('361').error, 'a bare KP id is not a link any more');
  assert.ok(parseSource('https://bulkikim.lol/film/361/').kind === 'url', 'a KP page is just another https page now (tried as video, will not play)');
  assert.ok(parseSource('hello').error);
  assert.ok(parseSource('http://insecure.example.com/a.mp4').error, 'https only');
  assert.equal(parseSource('https://example.com/page').kind, 'url', 'any other https page: tried as a direct video');
  assert.ok(parseSource('').error);
});

test('home without addons: the sidebar has Home, Link, Playlist, History, Settings, Power off; Link is focused; Down/Up wrap', () => {
  const { app } = make();
  app.setTv(home); app.setControl(true);
  const m = app.model();
  assert.deepEqual(navIds(app), ['home', 'link', 'settings', 'power']);
  assert.equal(m.nav.visible, true); assert.equal(m.nav.mini, false, 'full sidebar on Home'); assert.equal(m.nav.focus, 'link');
  assert.equal(m.nav.items.find((i) => i.id === 'home').cur, true, 'Home is the current screen');
  assert.equal(navOn(app, 'settings'), false, 'no access status yet: Settings is drawn but inert');
  app.key('ArrowDown'); assert.equal(app.model().focus, 'power', 'the inert Settings is skipped (no Playlist / History entries: they live in Link)');
  app.key('ArrowDown'); assert.equal(app.model().focus, 'link', 'wraps');
  app.key('Enter');
  const m2 = app.model(); assert.equal(m2.view, 'input'); assert.equal(m2.input.label, 'Link'); assert.equal(m2.input.icon, 'link');
  assert.equal(m2.nav.mini, true, 'icons only on every other screen'); assert.equal(m2.nav.items.find((i) => i.id === 'link').cur, true);
});

test('home with an addon: its entry sits between Link and Playlist, Enter opens the addon screen', () => {
  const { app, sent, log } = make(true);
  app.setTv(home); app.setControl(true);
  let m = app.model();
  assert.deepEqual(navIds(app), ['home', 'link', 'demo', 'settings', 'power']);
  const demo = m.nav.items.find((i) => i.id === 'demo'); assert.equal(demo.label, 'Demo'); assert.ok(demo.icon.startsWith('<svg'));
  app.key('ArrowDown'); assert.equal(app.model().focus, 'demo');
  app.key('Enter');
  m = app.model(); assert.equal(m.view, 'app'); assert.equal(m.screen.type, 'input'); assert.equal(log.opened, 1);
  assert.equal(m.nav.items.find((i) => i.id === 'demo').cur, true, 'the open app is the current one');
  assert.equal(sent.length, 0, 'opening an app sends nothing');
});

test('addon ids cannot shadow the built-in entries, broken addons are ignored', () => {
  const log = {}; const good = makeDef(log);
  const defs = [Object.assign(makeDef({}), { id: 'link' }), Object.assign(makeDef({}), { id: 'power' }), Object.assign(makeDef({}), { id: 'Bad Id' }), { id: 'nocreate' }, null, good,
    { id: 'throws', create() { throw new Error('boom'); } }];
  const app = createApp({ send() {}, clock: () => 0, addons: () => defs });
  app.setTv(home); app.setControl(true);
  assert.deepEqual(navIds(app), ['home', 'link', 'demo', 'throws', 'settings', 'power'], 'only well-formed ids; a throwing create() is dealt with when opened');
  app.key('ArrowDown'); app.key('ArrowDown'); app.key('Enter');
  assert.equal(app.model().view, 'home', 'an addon that cannot be created does not open (and does not crash the TV)');
  const bad = createApp({ send() {}, clock: () => 0, addons: () => { throw new Error('x'); } });
  bad.setTv(home); assert.deepEqual(navIds(bad), ['home', 'link', 'settings', 'power']);
});

test('bystanders (no control) see the same home without a focus ring and cannot navigate', () => {
  const { app, sent } = make();
  app.setTv(home);
  assert.equal(app.model().focus, null); assert.equal(app.model().nav.visible, true, 'the sidebar is drawn for onlookers too'); assert.equal(app.model().nav.focus, null);
  assert.ok(app.model().nav.items.filter((i) => i.id !== 'grow' && i.id !== 'home').every((i) => i.enabled === false), 'but everything is inert');
  app.click('tile:link'); app.click('shelf'); assert.equal(app.model().view, 'home');
  app.key('ArrowDown'); app.key('ArrowRight'); app.key('Enter');
  assert.equal(app.model().view, 'home'); assert.equal(sent.length, 0);
});

test('input: typing, backspace, paste, submit, errors, back', () => {
  const { app, sent } = make();
  app.setTv(home); app.setControl(true);
  app.key('Enter');                                  // link tile
  for (const c of 'https://media.example.com/a.mp4') app.key(c);
  assert.equal(app.model().input.text, 'https://media.example.com/a.mp4');
  app.key('Backspace'); assert.equal(app.model().input.text, 'https://media.example.com/a.mp');
  app.paste('4'); assert.equal(app.model().input.text, 'https://media.example.com/a.mp4');
  app.key('Enter');
  assert.deepEqual(sent.pop(), { cmd: 'play', kind: 'url', value: 'https://media.example.com/a.mp4' });
  // wrong input stays on the page with an error and sends nothing
  const b = make(); b.app.setTv(home); b.app.setControl(true); b.app.key('Enter');
  for (const c of 'nonsense') b.app.key(c);
  b.app.key('Enter'); assert.ok(b.app.model().input.error); assert.equal(b.sent.length, 0);
  b.app.key('x'); assert.equal(b.app.model().input.error, null, 'typing clears the error');
  // Backspace on an empty field goes back; Escape always goes back
  const c = make(); c.app.setTv(home); c.app.setControl(true); c.app.key('Enter'); c.app.key('Backspace');
  assert.equal(c.app.model().view, 'home');
  c.app.key('Enter'); c.app.key('a'); c.app.key('Escape'); assert.equal(c.app.model().view, 'home');
  // length cap and control characters ignored
  const d = make(); d.app.setTv(home); d.app.setControl(true); d.app.key('Enter');
  d.app.paste('x'.repeat(2000)); assert.equal(d.app.model().input.text.length, 512);
  d.app.key('Shift'); d.app.key('F5'); d.app.key('Tab'); assert.equal(d.app.model().input.text.length, 512);
});

test('escape / backspace at home leaves control mode', () => {
  const { app, sent } = make();
  app.setTv(home); app.setControl(true);
  app.key('Escape'); assert.deepEqual(sent.pop(), { cmd: 'exit' });
  app.key('Backspace'); assert.deepEqual(sent.pop(), { cmd: 'exit' });
});

test('Power off in the sidebar powers the TV off', () => {
  const { app, sent } = make();
  app.setTv(home); app.setControl(true);
  app.key('ArrowUp'); assert.equal(app.model().focus, 'power', 'Up from the first entry wraps to the last'); app.key('Enter');
  assert.deepEqual(sent.pop(), { cmd: 'power', on: false });
});

test('player: model has position/duration/volume; OSD buttons send commands', () => {
  const { app, sent, tick } = make();
  app.setTv(playing); app.setControl(true); app.setMeta({ duration: 3600 });
  assert.equal(app.model().osd.visible, true, 'OSD is up right after control starts');
  tick(5000);
  let m = app.model();
  assert.equal(m.view, 'player');
  assert.ok(Math.abs(m.osd.pos - 15) < 1e-6, 'offset 10 + 5 s of playback');
  assert.equal(m.osd.duration, 3600); assert.equal(m.osd.playing, true); assert.equal(m.osd.volume, 0.5);
  assert.equal(m.focus, 'play');
  app.key('Enter'); assert.deepEqual(sent.pop(), { cmd: 'pause' });
  app.setTv({ ...playing, playing: false, revision: 4, offset: 15 });
  app.key('Enter'); assert.deepEqual(sent.pop(), { cmd: 'resume' });
  app.key('ArrowRight'); assert.equal(app.model().focus, 'fwd');
  app.key('Enter'); assert.deepEqual(sent.pop(), { cmd: 'seek', t: 25 }, '+10 s from the current position');
  app.key('ArrowLeft'); app.key('ArrowLeft'); app.key('Enter');
  assert.deepEqual(sent.pop(), { cmd: 'seek', t: 5 }, '-10 s');
  app.key('ArrowUp'); assert.deepEqual(sent.pop(), { cmd: 'volume', v: 0.55 });
  app.key('ArrowDown'); assert.deepEqual(sent.pop(), { cmd: 'volume', v: 0.45 });
});

test('player: seek never goes below 0, stop/power buttons, mouse actions', () => {
  const { app, sent } = make();
  app.setTv({ ...playing, offset: 3, playing: false }); app.setControl(true);
  app.click('osd:rew'); assert.deepEqual(sent.pop(), { cmd: 'seek', t: 0 });
  app.click('osd:stop'); assert.deepEqual(sent.pop(), { cmd: 'stop' });
  app.click('osd:power'); assert.equal(sent.length, 0, 'there is no Power button in the player any more');
  app.setMeta({ duration: 200 });
  app.click('seek', { fraction: 0.5 }); assert.deepEqual(sent.pop(), { cmd: 'seek', t: 100 });
  app.click('vol', { fraction: 0.8 }); assert.deepEqual(sent.pop(), { cmd: 'volume', v: 0.8 });
  app.click('seek', { fraction: 7 }); assert.deepEqual(sent.pop(), { cmd: 'seek', t: 200 }, 'fraction is clamped');
  app.click('vol', { fraction: -1 }); assert.deepEqual(sent.pop(), { cmd: 'volume', v: 0 });
  app.click('unknown'); assert.equal(sent.length, 0);
});

test('mouse: clicking a sidebar entry focuses+opens it; hover moves focus; clicks are ignored without control', () => {
  const { app } = make(true);
  app.setTv(home);
  app.click('tile:demo'); assert.equal(app.model().view, 'home', 'no control, no effect');
  app.setControl(true);
  app.hover('tile:demo'); assert.equal(app.model().focus, 'demo');
  app.hover('tile:nonsense'); assert.equal(app.model().focus, 'demo', 'unknown targets are ignored');
  app.hover('tile:settings'); assert.equal(app.model().focus, 'demo', 'an inert entry cannot be focused');
  app.click('tile:demo'); assert.equal(app.model().view, 'app');
  app.click('back'); assert.equal(app.model().view, 'home', 'the addon gets the click and closes itself');
  app.click('tile:link'); assert.equal(app.model().view, 'input'); app.click('back'); assert.equal(app.model().view, 'home');
});

test('the collapsed sidebar works as navigation: from Link to an app, to Playlist / History, back Home', () => {
  const { app } = make(true);
  app.setTv(home); app.setControl(true);
  app.click('tile:link'); assert.equal(app.model().view, 'input');
  app.click('tile:demo'); assert.equal(app.model().view, 'app'); assert.equal(app.model().nav.items.find((i) => i.id === 'demo').cur, true);
  app.click('tile:link'); assert.equal(app.model().view, 'input');
  app.click('tile:home'); assert.equal(app.model().view, 'home');
  app.click('tile:link'); app.click('tile:settings'); assert.equal(app.model().view, 'input', 'Settings is inert without access: nothing happens');
  app.setLists({ queue: { items: [{ kind: 'url', value: 'https://x.example.com/a.mp4' }], repeatOn: false }, history: { link: [{ kind: 'url', value: 'https://x.example.com/b.mp4' }] } });
  app.click('tile:home'); app.click('tile:playlist'); assert.equal(app.model().view, 'home', 'there is no Playlist / History entry any more');
  const play = make(); play.app.setTv(playing); play.app.setControl(true); play.app.click('tile:link'); assert.equal(play.app.model().view, 'player', 'no sidebar while a video plays');
  assert.equal(play.app.model().nav, null);
});

test('OSD stays up for as long as somebody controls the TV (also keeps clicks off the video)', () => {
  const { app, tick } = make();
  app.setTv(playing); app.setControl(true);
  assert.equal(app.model().osd.visible, true);
  tick(60000); assert.equal(app.model().osd.visible, true, 'never hides while controlling');
  app.key('ArrowRight'); assert.equal(app.model().osd.visible, true);
  tick(5000); app.setTv({ ...playing, playing: false, revision: 4 });
  assert.equal(app.model().osd.visible, true, 'paused keeps the OSD up');
  app.setControl(false); assert.equal(app.model().osd.visible, false, 'no OSD for bystanders');
});

test('tv state transitions: powered off, stale revisions ignored, leaving control resets input', () => {
  const { app } = make();
  app.setTv(home); app.setControl(true); app.key('Enter'); assert.equal(app.model().view, 'input');
  app.setTv(null); assert.equal(app.model().view, 'off');
  app.setTv({ ...home, revision: 5 }); app.setTv({ ...home, revision: 2, view: 'playing', videoUrl: 'https://x.example.com/a.mp4' });
  assert.equal(app.model().view, 'home', 'stale revision ignored');
  app.setControl(false); app.setControl(true); assert.equal(app.model().view, 'home', 'a new control session starts at home');
});

test('Space confirms like Enter outside a text field and types a space inside one', () => {
  const { app, sent } = make();
  app.setTv(home); app.setControl(true);
  app.key(' '); assert.equal(app.model().view, 'input', 'Space on the focused Link tile opens it');
  app.key('a'); app.key(' '); app.key('b'); assert.equal(app.model().input.text, 'a b', 'typed space');
  app.key('Escape');
  app.setTv(playing); app.key(' ');
  assert.deepEqual(sent.pop(), { cmd: 'pause' }, 'Space pauses the focused play button');
});

test('addon screen: keys, paste, hover and clicks go to the addon; Space types in its field; the screen model is passed through', () => {
  const { app, sent, log } = make(true);
  app.setTv(home); app.setControl(true); app.click('tile:demo');
  app.key('1'); app.key(' '); app.key('2'); app.paste('3'); assert.equal(app.model().screen.text, '1 23', 'Space typed, paste reached the addon');
  app.key('Enter'); assert.equal(app.model().screen.error, 'Digits only');
  for (let i = 0; i < 4; i++) app.key('Backspace');
  app.key('Backspace'); assert.equal(app.model().view, 'home', 'the addon closed itself through host.close()');
  app.click('tile:demo'); app.key('4'); app.key('Enter');
  let m = app.model(); assert.equal(m.screen.type, 'grid'); assert.equal(m.screen.items.length, 4);
  app.hover('item:2'); assert.equal(app.model().screen.focus, 2);
  app.key(' '); assert.deepEqual(sent.pop(), { cmd: 'play', kind: 'app', app: 'demo', data: { id: 3, title: 'Item 3', audio: 0 } }, 'host.play builds the command, Space = Enter in lists');
  app.click('item:0'); assert.deepEqual(sent.pop().data.id, 1);
  assert.equal(log.instances, 1, 'one instance, created on first use');
});

test('when the TV starts playing the addon screen is closed; a new control session never starts inside an app', () => {
  const { app, log } = make(true);
  app.setTv(home); app.setControl(true); app.click('tile:demo'); app.key('4'); app.key('Enter');
  app.setTv({ ...home, view: 'playing', revision: 2, playing: true, app: { id: 'demo', data: { id: 1, title: 'Item 1' } } });
  assert.equal(app.model().view, 'player'); assert.equal(log.closed, 1, 'addon told to close');
  app.setControl(false); app.setControl(true); assert.equal(app.model().view, 'player', 'a new control session starts at the player/home, never inside an app');
});

test('player with an addon app: OSD list/icons/title come from the addon, its buttons call back, core buttons still work', () => {
  const { app, sent } = make(true);
  app.setTv({ ...home, view: 'playing', revision: 2, playing: true, app: { id: 'demo', data: { id: 2, title: 'Item 2' } } }); app.setControl(true);
  let m = app.model();
  assert.deepEqual(m.osd.items, ['rew', 'play', 'fwd', 'next', 'menu', 'stop']);
  assert.ok(m.osd.icons.next.startsWith('<svg')); assert.equal(m.osd.title, 'Item 2');
  app.click('osd:next'); assert.deepEqual(sent.pop(), { cmd: 'play', kind: 'app', app: 'demo', data: { id: 3, title: 'Item 3', audio: 0 } });
  app.click('osd:stop'); assert.deepEqual(sent.pop(), { cmd: 'stop' });
  app.setTv({ ...home, view: 'playing', revision: 3, playing: true, app: { id: 'demo', data: { id: 9, title: 'Item 9' } } });
  assert.deepEqual(app.model().osd.items, ['rew', 'play', 'fwd', 'menu', 'stop'], 'the addon decides when its button shows');
  app.click('osd:next'); assert.equal(sent.length, 0, 'a button that is not shown does nothing');
});

test('end of video: the addon may handle it (ifRev), otherwise a plain ended report; stale revisions ignored', () => {
  const { app, sent } = make(true);
  app.setTv({ ...home, view: 'playing', revision: 5, playing: true, app: { id: 'demo', data: { id: 1, title: 'Item 1' } } });
  app.ended(4); assert.equal(sent.length, 0, 'not the current revision');
  app.ended(5); assert.deepEqual(sent.pop(), { cmd: 'play', kind: 'app', app: 'demo', data: { id: 2, title: 'Item 2', audio: 0 }, ifRev: 5 });
  app.setTv({ ...home, view: 'playing', revision: 6, playing: true, app: { id: 'demo', data: { id: 9, title: 'Item 9' } } });
  app.ended(6); assert.deepEqual(sent.pop(), { cmd: 'ended', rev: 6 }, 'the addon declines: report the end');
  const d = make(false);
  d.app.setTv({ ...home, view: 'playing', revision: 2, playing: true, videoUrl: 'https://x.example.com/a.mp4' });
  d.app.ended(2); assert.deepEqual(d.sent.pop(), { cmd: 'ended', rev: 2 }, 'plain video: report the end');
  d.app.setTv(null); d.app.ended(2); assert.equal(d.sent.length, 0);
});

test('an app that is playing but whose addon is gone: plain OSD, no crash', () => {
  const { app, defs } = make(true);
  app.setTv({ ...home, view: 'playing', revision: 2, playing: true, app: { id: 'demo', data: { id: 1 } } }); app.setControl(true);
  defs.length = 0;
  const m = app.model(); assert.deepEqual(m.osd.items, ['rew', 'play', 'fwd', 'stop']); assert.equal(m.osd.title, '');
  assert.equal(app.addon('demo'), null);
});

test('an overlay opened from the player survives other viewers updating the TV; picking updates the app data in place', () => {
  const { app, sent } = make(true);
  const st = (rev, extra) => ({ ...home, view: 'playing', revision: rev, playing: true, app: { id: 'demo', data: { id: 2, title: 'Item 2', audio: 0 } }, ...extra });
  app.setTv(st(2)); app.setControl(true);
  app.click('osd:menu'); assert.equal(app.model().view, 'app'); assert.equal(app.model().screen.type, 'grid');
  app.setTv(st(3, { playing: false })); assert.equal(app.model().view, 'app', 'another viewer paused: the list stays open');
  app.key('ArrowRight'); app.key('Enter');
  assert.deepEqual(sent.pop(), { cmd: 'appdata', app: 'demo', data: { id: 2, title: 'Item 2', audio: 1 } });
  assert.equal(app.model().view, 'player', 'closed after picking');
  app.click('osd:menu'); app.key('Escape'); assert.equal(app.model().view, 'player'); assert.equal(sent.length, 0, 'back closes without sending');
});

// ===== Home (B): last played card, up next, history, buttons =====
const lastTv = { ...home, last: { youtubeId: 'M7lc1UVf-VE' } };
const Q = (n) => Array.from({ length: n }, (_, i) => ({ kind: 'url', value: 'https://cdn.example.com/q' + i + '.mp4' }));
const H = (n) => Array.from({ length: n }, (_, i) => ({ kind: 'url', value: 'https://cdn.example.com/h' + i + '.mp4' }));

test('home card: the last YouTube video of this TV (with its title when known), else a text pane', () => {
  const { app } = make();
  app.setTv(home); app.setControl(true);
  let c = app.model().home.now;
  assert.equal(c.kicker, 'Link'); assert.equal(c.image, null); assert.equal(c.action, null); assert.match(c.title, /link/i);
  app.setTv({ ...lastTv, revision: 2 });
  c = app.model().home.now;
  assert.equal(c.kicker, 'Last played'); assert.equal(c.image, 'https://i.ytimg.com/vi/M7lc1UVf-VE/hqdefault.jpg'); assert.equal(c.action, 'replay'); assert.equal(c.title, 'Video');
  app.setLists({ queue: { items: [], repeatOn: false }, history: { link: [{ kind: 'youtube', value: 'https://youtu.be/M7lc1UVf-VE', title: 'Real Title' }] } });
  assert.equal(app.model().home.now.title, 'Real Title', 'the title comes from the history');
  const bad = make(); bad.app.setTv({ ...home, last: { youtubeId: '<img src=x>' } }); bad.app.setControl(true);
  assert.equal(bad.app.model().home.now.image, null, 'a malformed id never becomes an image url'); assert.equal(bad.app.model().home.now.action, null);
});

test('home: Up next = the first 3 playlist items, History = the first 4 link history entries, empty playlist says so; the model hands out thumbnails', () => {
  const { app } = make();
  app.setTv(home); app.setControl(true);
  assert.deepEqual(app.model().home.up.items, []); assert.match(app.model().home.up.empty, /empty/i); assert.equal(app.model().home.hist.items.length, 0);
  app.setLists({ queue: { items: [{ kind: 'youtube', value: 'https://youtu.be/M7lc1UVf-VE', title: 'A' }, ...Q(4)], repeatOn: false }, history: { link: H(6) } });
  const h = app.model().home;
  assert.equal(h.up.items.length, 3); assert.equal(h.up.total, 2, 'the rest of the playlist (5 - 3) is counted'); assert.equal(h.up.empty, '');
  assert.equal(h.up.items[0].label, 'A'); assert.equal(h.up.items[0].thumb, 'https://i.ytimg.com/vi/M7lc1UVf-VE/mqdefault.jpg'); assert.equal(h.up.items[1].thumb, null);
  assert.equal(h.hist.items.length, 4); assert.deepEqual(h.hist.items.map((i) => i.id), ['hh:0', 'hh:1', 'hh:2', 'hh:3']);
  assert.deepEqual(h.acts.map((a) => a.id), ['b:link']);
  const withApp = make(true); withApp.app.setTv(home); withApp.app.setControl(true);
  assert.deepEqual(withApp.app.model().home.acts.map((a) => a.id), ['b:link', 'b:app']); assert.equal(withApp.app.model().home.acts[1].app, 'demo');
});

test('home keys: Right enters the content, Down/Right walk it in reading order, Enter acts, Left/Up at the start return to the sidebar', () => {
  const { app, sent } = make();
  app.setTv(lastTv); app.setControl(true);
  app.setLists({ queue: { items: Q(2), repeatOn: false }, history: { link: H(2) } });
  app.key('ArrowRight'); assert.equal(app.model().focus, 'shelf'); assert.equal(app.model().home.now.focus, true); assert.equal(app.model().nav.focus, null, 'the sidebar lets go of the focus');
  app.key('Enter'); assert.deepEqual(sent.pop(), { cmd: 'play', kind: 'youtube', value: 'https://youtu.be/M7lc1UVf-VE' });
  app.key('ArrowDown'); assert.equal(app.model().focus, 'up:0'); app.key('Enter'); assert.deepEqual(sent.pop(), { cmd: 'qplay', i: 1 });
  app.key('ArrowDown'); assert.equal(app.model().focus, 'up:1'); app.key('Enter'); assert.deepEqual(sent.pop(), { cmd: 'qplay', i: 2 });
  app.key('ArrowRight'); assert.equal(app.model().focus, 'hh:0'); app.key('Enter'); assert.deepEqual(sent.pop(), { cmd: 'play', kind: 'url', value: 'https://cdn.example.com/h0.mp4' });
  app.key('ArrowRight'); app.key('ArrowRight'); assert.equal(app.model().focus, 'b:link'); app.key('Enter'); assert.equal(app.model().view, 'input');
  app.key('Escape'); assert.equal(app.model().view, 'home');
  assert.equal(app.model().focus, 'b:link', 'the content focus is kept');
  app.key('ArrowDown'); assert.equal(app.model().focus, 'b:link', 'stops at the end');
  for (let i = 0; i < 5; i++) app.key('ArrowLeft');
  assert.equal(app.model().focus, 'shelf'); app.key('ArrowLeft'); assert.equal(app.model().focus, 'link', 'Left from the first content item = back to the sidebar'); assert.equal(app.model().nav.focus, 'link');
  app.key('ArrowRight'); app.key('ArrowUp'); assert.equal(app.model().focus, 'link', 'Up from the first content item too');
});

test('home card without a last video opens the Link input; the app button opens the first addon; hover/click on content', () => {
  const { app, sent } = make(true);
  app.setTv(home); app.setControl(true);
  app.setLists({ queue: { items: Q(1), repeatOn: false }, history: { link: H(1) } });
  app.hover('shelf'); assert.equal(app.model().focus, 'shelf'); app.click('shelf'); assert.equal(app.model().view, 'input'); app.key('Escape');
  app.hover('hh:0'); assert.equal(app.model().focus, 'hh:0'); app.hover('up:9'); assert.equal(app.model().focus, 'hh:0', 'unknown content is ignored');
  app.click('hh:0'); assert.deepEqual(sent.pop(), { cmd: 'play', kind: 'url', value: 'https://cdn.example.com/h0.mp4' });
  app.click('up:0'); assert.deepEqual(sent.pop(), { cmd: 'qplay', i: 1 });
  app.click('b:app'); assert.equal(app.model().view, 'app'); assert.equal(app.model().screen.type, 'input'); app.click('back');
  app.click('b:link'); assert.equal(app.model().view, 'input'); app.click('back');
  app.hover('tile:power'); assert.equal(app.model().focus, 'power'); assert.equal(app.model().nav.focus, 'power', 'hovering the sidebar takes the focus back');
  const none = make(); none.app.setTv(home); none.app.click('hh:0'); none.app.hover('shelf'); assert.equal(none.sent.length, 0, 'no control: nothing happens');
});

test('the sidebar marks the current screen and the focus; Settings is live only with an access status', () => {
  const app = createApp({ send() {}, clock: () => 0, addons: () => [] });
  app.setTv(home); app.setControl(true);
  assert.equal(app.model().nav.focus, 'link');
  app.setAccess({ allowed: true, locked: false, settings: false }, { ok: true });
  assert.equal(navOn(app, 'settings'), true, 'any role with a status can open Settings (read-only for normal players)');
  app.key('ArrowDown'); assert.equal(app.model().focus, 'settings'); app.key('Enter');
  assert.equal(app.model().view, 'app'); assert.equal(app.model().screen.type, 'form'); assert.equal(app.model().nav.items.find((i) => i.id === 'settings').cur, true);
  app.setControl(false); assert.equal(navOn(app, 'settings'), false);
});

test('cursor hides in the player after 3.5 s without input and comes back on any input', () => {
  const { app, tick } = make();
  assert.equal(app.model().cursor, false, 'off TV');
  app.setTv(playing); app.setControl(true);
  assert.equal(app.model().cursor, true); tick(3000); assert.equal(app.model().cursor, true);
  tick(600); assert.equal(app.model().cursor, false, 'idle in the player');
  app.activity(); assert.equal(app.model().cursor, true, 'mouse moved');
  tick(4000); assert.equal(app.model().cursor, false); app.key('ArrowLeft'); assert.equal(app.model().cursor, true, 'a key');
  tick(60000); app.setTv({ ...home, revision: 9 }); assert.equal(app.model().cursor, true, 'menus keep the cursor');
  app.setControl(false); assert.equal(app.model().cursor, false, 'nobody controls the TV');
});

test('mouse wheel = volume: 5 % a notch, only for the controlling player while a video is on', () => {
  const sent = []; const app = createApp({ send: (m) => sent.push(m) });
  app.setTv(playing); app.setControl(true);
  app.wheel(1); assert.deepEqual(sent.pop(), { cmd: 'volume', v: 0.55 });
  app.wheel(-1); assert.deepEqual(sent.pop(), { cmd: 'volume', v: 0.45 });
  app.setTv({ ...playing, volume: 1, revision: 4 }); app.wheel(1); assert.deepEqual(sent.pop(), { cmd: 'volume', v: 1 }, 'capped at 100 %');
  app.setTv({ ...playing, volume: 0, revision: 5 }); app.wheel(-1); assert.deepEqual(sent.pop(), { cmd: 'volume', v: 0 }, 'capped at 0');
  app.setTv({ ...playing, volume: 0.5, revision: 6 });
  app.setTv({ ...home, revision: 7 }); app.wheel(1); assert.equal(sent.length, 0, 'home screen: nothing to turn up');
  app.setTv(playing); app.setControl(false); app.wheel(1); assert.equal(sent.length, 0, 'a bystander cannot change the volume');
  app.setControl(true); app.setTv(null); app.wheel(1); assert.equal(sent.length, 0);
});

test('player title for an online video: playlist/history title, else the title the player reports, never the id or a site name', () => {
  const { app } = make();
  const yt = { ...playing, videoUrl: undefined, youtubeId: 'Dw3fmd9ARvg' };
  app.setTv(yt); app.setControl(true);
  assert.equal(app.model().osd.title, 'Video'); assert.equal(app.model().osd.sub, 'Video');
  app.setMeta({ duration: 0, title: 'James May tests weird TV gadgets', id: 'otherVideo11' });
  assert.equal(app.model().osd.title, 'Video', 'a title for another video id is ignored');
  app.setMeta({ duration: 0, title: 'James May tests weird TV gadgets', id: 'Dw3fmd9ARvg' });
  assert.equal(app.model().osd.title, 'James May tests weird TV gadgets');
  app.setLists({ queue: { items: [], repeatOn: false }, history: { link: [{ kind: 'youtube', value: 'https://youtu.be/Dw3fmd9ARvg', title: 'Stored title' }] } });
  assert.equal(app.model().osd.title, 'Stored title');
});

test('titles: untitled online videos are listed, the player title is reported once, lookups are sent in one command', () => {
  const { app, sent } = make();
  app.setTv({ ...playing, videoUrl: undefined, youtubeId: 'Dw3fmd9ARvg' }); app.setControl(true);
  app.setLists({ queue: { items: [{ kind: 'youtube', value: 'https://youtu.be/Dw3fmd9ARvg' }, { kind: 'youtube', value: 'https://youtu.be/aaaaaaaaaaa', title: 'Known' }, { kind: 'url', value: 'https://x.example.com/a.mp4' }], repeatOn: false },
    history: { link: [{ kind: 'youtube', value: 'https://youtu.be/bbbbbbbbbbb' }, { kind: 'youtube', value: 'https://youtu.be/Dw3fmd9ARvg' }] } });
  assert.deepEqual(app.untitled(), ['Dw3fmd9ARvg', 'bbbbbbbbbbb']);
  app.setMeta({ duration: 0, title: 'From the player', id: 'Dw3fmd9ARvg' }); app.setMeta({ duration: 0, title: 'From the player', id: 'Dw3fmd9ARvg' });
  assert.deepEqual(sent.filter((m) => m.cmd === 'titles'), [{ cmd: 'titles', items: [{ id: 'Dw3fmd9ARvg', title: 'From the player' }] }], 'once');
  app.sendTitles([{ id: 'bbbbbbbbbbb', title: 'Looked up' }, { id: 'Dw3fmd9ARvg', title: 'again' }, { id: 5, title: 'x' }]);
  assert.deepEqual(sent.filter((m) => m.cmd === 'titles').pop(), { cmd: 'titles', items: [{ id: 'bbbbbbbbbbb', title: 'Looked up' }] }, 'only new ids');
  const n = sent.length; app.setControl(false); app.sendTitles([{ id: 'zzzzzzzzzzz', title: 'x' }]); assert.equal(sent.length, n, 'no control: nothing sent');
});
