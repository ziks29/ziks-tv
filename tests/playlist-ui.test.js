// playlist + history UI (pure logic through TVApp): Link input rows, keyboard + mouse, OSD playlist buttons, addon history
const { test } = require('node:test');
const assert = require('node:assert/strict');
const { createApp } = require('../html/tvapp.js');

const home = { power: true, view: 'home', revision: 1, volume: 0.5, offset: 0, playing: false };
const YT = 'https://youtu.be/dQw4w9WgXcQ';
const lists = (extra = {}) => Object.assign({
  queue: { items: [{ kind: 'youtube', value: YT, title: 'Song' }, { kind: 'url', value: 'https://cdn.example.com/a/film%20one.mp4' }], repeatOn: false },
  history: { link: [{ kind: 'url', value: 'https://cdn.example.com/old.mp4' }, { kind: 'youtube', value: 'https://youtu.be/aaaaaaaaaaa' }],
    movies: [{ kind: 'app', app: 'movies', data: { kp: 7, season: 1, episode: 2, title: 'Show S1E2' } }] },
}, extra);

function setup(tv = home, opts = {}) {
  const sent = [];
  const app = createApp(Object.assign({ send: (m) => sent.push(m), clock: () => 0 }, opts));
  app.setTv(tv); app.setControl(true); app.setLists(lists());
  return { app, sent };
}
const openLink = (app) => { app.key('Enter'); };               // the sidebar focus is on Link
const rowsOf = (app) => { const l = app.model().input.lists; return { pl: l.queue.items, hi: l.history.items }; };

test('Link input: the playlist and the history are listed under the field with readable labels', () => {
  const { app } = setup(); openLink(app);
  const m = app.model(); assert.equal(m.view, 'input'); assert.equal(m.input.add, true);
  const { pl, hi } = rowsOf(app);
  assert.deepEqual(pl.map((r) => r.label), ['Song', 'film one.mp4']); assert.deepEqual(pl.map((r) => r.sub), ['Video', 'cdn.example.com']);
  assert.deepEqual(hi.map((r) => r.label), ['old.mp4', 'Video']);
  assert.ok(pl.every((r) => r.remove && !r.add) && hi.every((r) => r.add && !r.remove), 'x on the playlist, + on the history');
  assert.equal(m.input.lists.queue.title, 'Playlist'); assert.equal(m.input.lists.history.title, 'History');
});

test('Link input: Enter plays now, Tab / the + button add to the playlist and clear the field', () => {
  const { app, sent } = setup(); openLink(app);
  app.paste('https://youtu.be/bbbbbbbbbbb'); app.key('Enter');
  assert.deepEqual(sent.pop(), { cmd: 'play', kind: 'youtube', value: 'https://youtu.be/bbbbbbbbbbb' });
  app.key('Tab'); assert.deepEqual(sent.pop(), { cmd: 'qadd', value: 'https://youtu.be/bbbbbbbbbbb' }); assert.equal(app.model().input.text, '', 'field cleared after adding');
  app.paste('https://cdn.example.com/x.mp4'); app.click('add'); assert.deepEqual(sent.pop(), { cmd: 'qadd', value: 'https://cdn.example.com/x.mp4' });
  app.paste('not a link'); app.key('Tab'); assert.equal(sent.length, 0); assert.ok(app.model().input.error, 'bad link: error, nothing sent');
  app.click('submit'); assert.equal(sent.length, 0);
});

test('keyboard: Down enters the rows, Enter plays the playlist item / history item, Delete removes, Tab re-adds from history', () => {
  const { app, sent } = setup(); openLink(app);
  app.key('ArrowDown'); assert.equal(rowsOf(app).pl[0].focus, true);
  app.key('Enter'); assert.deepEqual(sent.pop(), { cmd: 'qplay', i: 1 });
  app.key('ArrowDown'); app.key('Delete'); assert.deepEqual(sent.pop(), { cmd: 'qdel', i: 2 });
  app.key('ArrowDown'); assert.equal(rowsOf(app).hi[0].focus, true, 'continues into the history');
  app.key('Enter'); assert.deepEqual(sent.pop(), { cmd: 'play', kind: 'url', value: 'https://cdn.example.com/old.mp4' });
  app.key('Tab'); assert.deepEqual(sent.pop(), { cmd: 'qadd', value: 'https://cdn.example.com/old.mp4' });
  app.key('Delete'); assert.equal(sent.length, 0, 'history rows are not deleted');
  app.key('ArrowDown'); app.key('ArrowDown'); assert.equal(rowsOf(app).hi[1].focus, true, 'stops at the last row');
  app.key('ArrowUp'); app.key('ArrowUp'); app.key('ArrowUp'); app.key('ArrowUp'); assert.ok(rowsOf(app).pl.every((r) => !r.focus) && rowsOf(app).hi.every((r) => !r.focus), 'Up from the first row: back to the field');
  app.key('ArrowDown'); app.key('x'); assert.equal(app.model().input.text, 'x', 'typing from a row goes back to the field');
  app.key('ArrowDown'); app.key('Backspace'); app.key('Backspace'); assert.equal(app.model().view, 'input', 'Backspace on a row only returns to the field');
});

test('mouse: rows play, x removes, + adds, Clear empties, hover focuses', () => {
  const { app, sent } = setup(); openLink(app);
  app.hover('pl:1'); assert.equal(rowsOf(app).pl[1].focus, true);
  app.click('pl:0'); assert.deepEqual(sent.pop(), { cmd: 'qplay', i: 1 });
  app.click('plrm:1'); assert.deepEqual(sent.pop(), { cmd: 'qdel', i: 2 });
  app.click('hi:1'); assert.deepEqual(sent.pop(), { cmd: 'play', kind: 'youtube', value: 'https://youtu.be/aaaaaaaaaaa' });
  app.click('hadd:0'); assert.deepEqual(sent.pop(), { cmd: 'qadd', value: 'https://cdn.example.com/old.mp4' });
  app.click('plclear'); assert.deepEqual(sent.pop(), { cmd: 'qclear' });
  app.click('pl:9'); app.click('hi:9'); app.click('plrm:9'); assert.equal(sent.length, 0, 'unknown rows are ignored');
});

test('lists from the server are cleaned; they vanish with the control session', () => {
  const { app } = setup(); openLink(app);
  app.setLists({ queue: { items: [{ kind: 'url', value: 'http://bad' }, { kind: 'evil' }, null, { kind: 'url', value: 'https://ok.example.com/a.mp4' }], repeatOn: true }, history: { 'Bad Name': [{}], link: 'nope' } });
  assert.equal(rowsOf(app).pl.length, 1); assert.equal(rowsOf(app).hi.length, 0);
  app.setLists(null); assert.equal(app.model().input.lists.queue.items.length, 0);
  app.setLists(lists()); app.setControl(false); app.setControl(true); app.key('Enter'); assert.equal(app.model().input.lists.queue.items.length, 0, 'wiped when control ended');
});

test('player in playlist mode: previous / next / repeat buttons, counter, commands', () => {
  const tv = { power: true, view: 'playing', revision: 5, volume: 0.5, offset: 0, playing: true, videoUrl: 'https://cdn.example.com/a.mp4', queue: { index: 2, count: 3 } };
  const { app, sent } = setup(tv);
  const m = app.model(); assert.deepEqual(m.osd.items, ['qprev', 'rew', 'play', 'fwd', 'qnext', 'qloop', 'qlist', 'stop']); assert.equal(m.osd.sub, 'Playlist 2 of 3');
  app.click('osd:qnext'); assert.deepEqual(sent.pop(), { cmd: 'qnext' });
  app.click('osd:qprev'); assert.deepEqual(sent.pop(), { cmd: 'qprev' });
  app.click('osd:qloop'); assert.deepEqual(sent.pop(), { cmd: 'qloop', on: true });
  app.setLists(lists({ queue: { items: lists().queue.items, repeatOn: true } })); assert.equal(app.model().osd.loop, true);
  app.click('osd:qloop'); assert.deepEqual(sent.pop(), { cmd: 'qloop', on: false });
  app.setTv({ ...tv, revision: 6, queue: undefined }); assert.deepEqual(app.model().osd.items, ['rew', 'play', 'fwd', 'qlist', 'stop'], 'no playlist: the plain buttons + list button');
  assert.equal(app.model().osd.title, '');
});

// ---- an addon with an input screen (like Movies) gets its own history list; typing/Enter stay with the addon
function makeAddon(log) {
  return { id: 'movies', label: 'Movies', hint: '', icon: 'x', create() {
    let text = '';
    return {
      screen: () => ({ type: 'input', icon: 'x', label: 'Movies', text, error: '', hint: 'h', submit: 'Open' }),
      key: (k) => { log.push(['key', k]); if (k.length === 1) text += k; },
      paste: (t) => { log.push(['paste', t]); },
      click: (a) => { log.push(['click', a]); }, hover: (a) => { log.push(['hover', a]); },
      open() { log.push(['open']); }, close() {},
    };
  } };
}
test('addon input screen: history rows under it; Down/Enter play from history; everything else reaches the addon', () => {
  const log = [], sent = [];
  const app = createApp({ send: (m) => sent.push(m), clock: () => 0, addons: () => [makeAddon(log)] });
  app.setTv(home); app.setControl(true); app.setLists(lists());
  app.click('tile:movies');
  let s = app.model().screen; assert.equal(s.type, 'input'); assert.equal(s.lists.queue, null); assert.deepEqual(s.lists.history.items.map((r) => r.label), ['Show S1E2']);
  app.key('x'); assert.deepEqual(log.pop(), ['key', 'x'], 'typing reaches the addon');
  app.key('ArrowDown'); assert.equal(app.model().screen.lists.history.items[0].focus, true); assert.ok(!log.some((e) => e[1] === 'ArrowDown'), 'Down was taken by the history, not sent to the addon');
  app.key('Enter'); assert.deepEqual(sent.pop(), { cmd: 'play', kind: 'app', app: 'movies', data: { kp: 7, season: 1, episode: 2, title: 'Show S1E2' } });
  app.key('a'); assert.equal(log[log.length - 1][1], 'a', 'typing from a row goes back to the field and reaches the addon');
  assert.ok(!app.model().screen.lists.history.items[0].focus);
  app.click('hi:0'); assert.equal(sent.pop().kind, 'app'); app.hover('hi:0'); assert.equal(app.model().screen.lists.history.items[0].focus, true);
  app.paste('kp 5'); assert.deepEqual(log[log.length - 1], ['paste', 'kp 5']);
  app.key('Escape'); assert.deepEqual(log[log.length - 1], ['key', 'Escape'], 'Escape is the addon\'s (it closes itself)');
  app.setLists({ queue: { items: [] }, history: {} }); app.click('tile:movies'); assert.equal(app.model().screen.lists, undefined, 'no history: the plain screen');
});

test('Russian: playlist / history strings and the counter', () => {
  const TVLocale = require('../html/locale.js'); TVLocale._set('ru');
  try {
    for (const s of ['Playlist', 'History', 'Clear', 'Add to playlist', 'Type or paste (Ctrl+V) \u00b7 Enter to play \u00b7 Tab to add to the playlist \u00b7 Esc to go back']) assert.notEqual(TVLocale.t(s), s, s);
    assert.equal(TVLocale.t('Playlist 2/3'), 'Плейлист 2/3');
  } finally { TVLocale._set('en'); }
});

// ---- the playlist panel inside the player (video shrinks, list on the right, input at the bottom)
const playing = { power: true, view: 'playing', revision: 5, volume: 0.5, offset: 0, playing: true, videoUrl: 'https://cdn.example.com/a/film%20one.mp4', queue: { index: 2, count: 2 } };
test('panel: the list button opens it; tabs, rows with thumbnail only for YouTube; Esc closes', () => {
  const { app, sent } = setup(playing);
  assert.equal(app.model().panel, null); app.click('osd:qlist');
  const p = app.model().panel; assert.equal(p.tab, 'pl'); assert.equal(p.plCount, 2); assert.equal(p.hiCount, 2);
  assert.match(p.rows[0].thumb, /^https:\/\/i\.ytimg\.com\/vi\/dQw4w9WgXcQ\/mqdefault\.jpg$/); assert.equal(p.rows[1].thumb, null, 'direct file: placeholder');
  assert.equal(p.rows[1].now, true); assert.ok(p.rows.every((r) => r.move && r.remove));
  app.click('pltab:hi'); assert.equal(app.model().panel.tab, 'hi'); assert.equal(app.model().panel.grid, true, 'history is a thumbnail grid'); assert.ok(app.model().panel.rows.every((r) => r.add && !r.move));
  app.key('Escape'); assert.equal(app.model().panel, null); assert.equal(app.model().view, 'player', 'Esc closes the panel only');
  assert.equal(sent.length, 0);
});

test('panel: typing + Enter plays, Tab adds, bad link shows an error; paste goes to the field', () => {
  const { app, sent } = setup(playing); app.click('osd:qlist');
  app.paste('https://youtu.be/bbbbbbbbbbb'); app.key('Enter'); assert.deepEqual(sent.pop(), { cmd: 'play', kind: 'youtube', value: 'https://youtu.be/bbbbbbbbbbb' });
  assert.equal(app.model().panel.input.text, '');
  for (const c of 'https://cdn.example.com/z.mp4') app.key(c);
  app.key('Tab'); assert.deepEqual(sent.pop(), { cmd: 'qadd', value: 'https://cdn.example.com/z.mp4' });
  app.paste('nope'); app.click('add'); assert.ok(app.model().panel.input.error); assert.equal(sent.length, 0);
  app.key('Backspace'); assert.equal(app.model().panel.input.text, 'nop');
});

test('panel: keys - Down into rows, Enter plays, PgUp/PgDn reorder and the focus follows, Delete removes, Up returns to the field', () => {
  const { app, sent } = setup(playing); app.click('osd:qlist');
  app.key('ArrowDown'); assert.equal(app.model().panel.rows[0].focus, true);
  app.key('PageDown'); assert.deepEqual(sent.pop(), { cmd: 'qmove', i: 1, to: 2 }); assert.equal(app.model().panel.rows[1].focus, true, 'focus follows the moved row');
  app.key('PageDown'); assert.equal(sent.length, 0, 'already last');
  app.key('PageUp'); assert.deepEqual(sent.pop(), { cmd: 'qmove', i: 2, to: 1 });
  app.key('Enter'); assert.deepEqual(sent.pop(), { cmd: 'qplay', i: 1 });
  app.key('Delete'); assert.deepEqual(sent.pop(), { cmd: 'qdel', i: 1 });
  app.key('ArrowUp'); assert.equal(app.model().panel.field, true);
  app.key('ArrowRight'); assert.equal(app.model().panel.tab, 'hi'); app.key('ArrowDown'); assert.equal(app.model().panel.rows[0].focus, true); app.key('ArrowRight'); assert.equal(app.model().panel.rows[1].focus, true, 'grid: Right = next card'); app.key('ArrowLeft'); app.key('Tab'); assert.deepEqual(sent.pop(), { cmd: 'qadd', value: 'https://cdn.example.com/old.mp4' });
  app.key('Delete'); assert.equal(sent.length, 0, 'history is not deletable');
});

test('panel: mouse - rows, up/down/remove buttons, loop, clear, close', () => {
  const { app, sent } = setup(playing); app.click('osd:qlist');
  app.click('plup:1'); assert.deepEqual(sent.pop(), { cmd: 'qmove', i: 2, to: 1 }); app.click('plup:0'); assert.equal(sent.length, 0, 'cannot move above the top');
  app.click('pldn:0'); assert.deepEqual(sent.pop(), { cmd: 'qmove', i: 1, to: 2 });
  app.click('plrm:1'); assert.deepEqual(sent.pop(), { cmd: 'qdel', i: 2 });
  app.click('pl:0'); assert.deepEqual(sent.pop(), { cmd: 'qplay', i: 1 });
  app.click('plloop'); assert.deepEqual(sent.pop(), { cmd: 'qloop', on: true }); app.click('plclear'); assert.deepEqual(sent.pop(), { cmd: 'qclear' });
  app.hover('pl:1'); assert.equal(app.model().panel.rows[1].focus, true); app.click('plclose'); assert.equal(app.model().panel, null);
});

test('panel: long lists show a 5-row window that follows the focus; closes when the video stops or control ends', () => {
  const many = Array.from({ length: 12 }, (_, i) => ({ kind: 'url', value: 'https://cdn.example.com/' + i + '.mp4' }));
  const { app } = setup({ ...playing, queue: { index: 1, count: 12 } }); app.setLists({ queue: { items: many, repeatOn: false }, history: {} }); app.click('osd:qlist');
  assert.equal(app.model().panel.rows.length, 5); assert.equal(app.model().panel.total, 12);
  app.key('ArrowDown'); for (let i = 0; i < 9; i++) app.key('ArrowDown');
  const p = app.model().panel; assert.equal(p.rows.length, 5); assert.ok(p.rows.some((r) => r.focus), 'the focused row is inside the window'); assert.ok(p.offset > 0);
  app.setTv({ ...home, revision: 9 }); assert.equal(app.model().panel, null);
  app.setTv(playing); app.click('osd:qlist'); app.setControl(false); app.setControl(true); assert.equal(app.model().panel, null);
});

test('panel history grid: 2 columns, Up/Down jump a line, a 4-card window of whole lines follows the focus', () => {
  const hist = Array.from({ length: 9 }, (_, i) => ({ kind: 'url', value: 'https://cdn.example.com/h' + i + '.mp4' }));
  const { app } = setup(playing); app.setLists({ queue: { items: [], repeatOn: false }, history: { link: hist } }); app.click('osd:qlist');
  assert.equal(app.model().panel.tab, 'hi'); assert.equal(app.model().panel.rows.length, 4);
  for (let i = 0; i < 5; i++) app.key('ArrowDown');           // field -> card 0 -> 2 -> 4 -> 6 -> 8
  const p = app.model().panel; assert.ok(p.rows.length <= 4); assert.equal(p.offset % 2, 0, 'whole lines'); assert.ok(p.rows.some((r) => r.focus && r.id === 'hi:8'));
  app.key('ArrowDown'); assert.ok(app.model().panel.rows.some((r) => r.focus && r.id === 'hi:8'), 'no card below: stays');
  for (let i = 0; i < 4; i++) app.key('ArrowUp'); assert.ok(app.model().panel.rows.some((r) => r.focus && r.id === 'hi:0'));
  app.key('ArrowUp'); assert.equal(app.model().panel.field, true, 'Up from the first line returns to the field');
});

// ---- mouse wheel: scrolls the playlist / history lists when the pointer is over them, volume elsewhere
const mk = (n, pre = 'https://cdn.example.com/') => Array.from({ length: n }, (_, i) => ({ kind: 'url', value: pre + i + '.mp4' }));
function wheelApp(tv, extra = {}) {
  let t = 0; const sent = [];
  const app = createApp({ send: (m) => sent.push(m), clock: () => t });
  app.setTv(tv); app.setControl(true); app.setLists({ queue: { items: mk(12), repeatOn: false }, history: { link: mk(9, 'https://x.example.com/h') }, ...extra });
  return { app, sent, tick: (ms = 500) => { t += ms; } };            // 500 ms between notches = no acceleration
}
const labels = (rows) => rows.map((r) => r.label);

test('wheel over the playlist panel scrolls the list by a row a notch; a scrollbar position is reported; it never moves the focus', () => {
  const { app, sent, tick } = wheelApp({ ...playing, queue: { index: 1, count: 12 } }); app.click('osd:qlist');
  let p = app.model().panel; assert.equal(p.rows.length, 5); assert.deepEqual(p.scroll, { offset: 0, total: 12, size: 5 }); assert.equal(labels(p.rows)[0], '0.mp4');
  app.wheel(-1, 'pn'); p = app.model().panel; assert.equal(p.scroll.offset, 1); assert.equal(labels(p.rows)[0], '1.mp4', 'wheel down = later items');
  tick(); app.wheel(-1, 'pn'); assert.equal(app.model().panel.scroll.offset, 2);
  tick(); app.wheel(1, 'pn'); assert.equal(app.model().panel.scroll.offset, 1, 'wheel up = back');
  for (let i = 0; i < 30; i++) { tick(); app.wheel(-1, 'pn'); } p = app.model().panel; assert.equal(p.scroll.offset, 7, 'stops at the end (12 - 5)'); assert.equal(labels(p.rows)[4], '11.mp4');
  for (let i = 0; i < 30; i++) { tick(); app.wheel(1, 'pn'); } assert.equal(app.model().panel.scroll.offset, 0, 'and at the start');
  assert.equal(sent.length, 0, 'scrolling sends nothing to the server (no volume change over the list)');
  assert.ok(p.rows.every((r) => !r.focus), 'the wheel does not focus rows');
});

test('wheel: fast spinning accelerates; a slow wheel stays at one row', () => {
  const { app, tick } = wheelApp({ ...playing, queue: { index: 1, count: 12 } }); app.click('osd:qlist');
  for (let i = 0; i < 4; i++) { tick(); app.wheel(-1, 'pn'); } assert.equal(app.model().panel.scroll.offset, 4, 'slow: 1 row each');
  tick(); app.wheel(1, 'pn'); app.wheel(1, 'pn'); app.wheel(1, 'pn'); app.wheel(1, 'pn'); app.wheel(1, 'pn'); app.wheel(1, 'pn');
  assert.equal(app.model().panel.scroll.offset, 0, 'a burst of six notches covers more than six rows of travel (clamped at the top)');
  const o = app.model().panel.scroll.offset; app.wheel(-1, 'pn'); app.wheel(-1, 'pn'); app.wheel(-1, 'pn'); app.wheel(-1, 'pn'); assert.ok(app.model().panel.scroll.offset - o > 4, 'fast burst: more than 1 row a notch');
});

test('wheel: the history grid scrolls by a whole line (2 cards); the keyboard still brings the focused card into view; the wheel does not snap back', () => {
  const { app, tick } = wheelApp({ ...playing, queue: undefined }); app.setLists({ queue: { items: [], repeatOn: false }, history: { link: mk(9, 'https://x.example.com/h') } }); app.click('osd:qlist');
  let p = app.model().panel; assert.equal(p.tab, 'hi'); assert.deepEqual(p.scroll, { offset: 0, total: 9, size: 4 });
  app.wheel(-1, 'pn'); p = app.model().panel; assert.equal(p.scroll.offset, 2); assert.equal(labels(p.rows)[0], 'h2.mp4');
  tick(); for (let i = 0; i < 10; i++) { app.wheel(-1, 'pn'); tick(); } p = app.model().panel; assert.equal(p.scroll.offset, 6, 'last window: cards 6..8 (5 lines, 2 visible; offset clamped to whole lines)'); assert.equal(p.rows.length, 3);
  app.key('ArrowDown'); p = app.model().panel; assert.equal(p.rows.find((r) => r.focus).id, 'hi:0'); assert.equal(p.scroll.offset, 0, 'keyboard focus on card 0 scrolls back to it');
  tick(); app.wheel(-1, 'pn'); app.wheel(-1, 'pn'); p = app.model().panel; assert.ok(p.scroll.offset > 0 && !p.rows.some((r) => r.focus), 'the wheel moves on; the focus stays where it was, off screen, and nothing snaps back');
  app.key('ArrowDown'); p = app.model().panel; assert.equal(p.rows.find((r) => r.focus).id, 'hi:2', 'the next key moves from the focused card and shows it');
});

test('wheel: keyboard navigation still scrolls a long list; moving a row keeps it in view', () => {
  const { app, sent } = wheelApp({ ...playing, queue: { index: 1, count: 12 } }); app.click('osd:qlist');
  app.key('ArrowDown'); for (let i = 0; i < 7; i++) app.key('ArrowDown');
  let p = app.model().panel; assert.equal(p.rows.find((r) => r.focus).id, 'pl:7'); assert.ok(p.scroll.offset >= 3 && p.scroll.offset + 5 > 7, 'row 7 is on screen');
  for (let i = 0; i < 5; i++) app.key('ArrowDown'); p = app.model().panel; assert.equal(p.rows.find((r) => r.focus).id, 'pl:11'); assert.equal(p.scroll.offset, 7);
  for (let i = 0; i < 11; i++) app.key('ArrowUp'); p = app.model().panel; assert.equal(p.rows.find((r) => r.focus).id, 'pl:0'); assert.equal(p.scroll.offset, 0);
  assert.equal(sent.length, 0);
});

test('wheel: the panel opens on the playing item; elsewhere in the player the wheel is still the volume', () => {
  const { app, sent } = wheelApp({ ...playing, queue: { index: 10, count: 12 } }); app.click('osd:qlist');
  const p = app.model().panel; assert.ok(p.rows.some((r) => r.now), 'the playing item (10 of 12) is in the window'); assert.ok(p.scroll.offset > 0);
  app.wheel(1, ''); assert.deepEqual(sent.pop(), { cmd: 'volume', v: 0.55 }, 'pointer over the video: volume');
  app.wheel(-1, 'pl'); assert.deepEqual(sent.pop(), { cmd: 'volume', v: 0.45 }, 'a zone that is not on screen: volume');
  app.click('pltab:hi'); app.wheel(1, 'pn'); assert.equal(sent.length, 0);
  const plain = wheelApp(playing); plain.app.wheel(1, 'pn'); assert.deepEqual(plain.sent.pop(), { cmd: 'volume', v: 0.55 }, 'no panel open: volume even over a stale zone');
});

test('wheel on the Link input screen scrolls the list under the pointer (playlist or history), nothing else', () => {
  const { app, sent, tick } = wheelApp(home); app.key('Enter');
  let m = app.model().input.lists; assert.deepEqual(m.queue.scroll, { offset: 0, total: 12, size: 4 }); assert.deepEqual(m.history.scroll, { offset: 0, total: 9, size: 4 });
  app.wheel(-1, 'pl'); m = app.model().input.lists; assert.equal(m.queue.scroll.offset, 1); assert.equal(m.history.scroll.offset, 0, 'only the list under the pointer');
  tick(); app.wheel(-1, 'hi'); tick(); app.wheel(-1, 'hi'); m = app.model().input.lists; assert.equal(m.history.scroll.offset, 2); assert.equal(m.queue.scroll.offset, 1);
  tick(); app.wheel(-1, ''); app.wheel(-1, 'pn'); assert.equal(app.model().input.lists.queue.scroll.offset, 1, 'over the field: nothing');
  for (let i = 0; i < 30; i++) { tick(); app.wheel(-1, 'pl'); } assert.equal(app.model().input.lists.queue.scroll.offset, 8, '12 - 4');
  assert.equal(sent.length, 0, 'no volume on the input screen');
  app.key('Escape'); app.key('Enter'); assert.equal(app.model().input.lists.queue.scroll.offset, 0, 'a fresh input starts at the top');
});

test('wheel in an addon input screen scrolls its history', () => {
  const log = []; const sent = []; let t = 0;
  const app = createApp({ send: (m) => sent.push(m), clock: () => t, addons: () => [makeAddon(log)] });
  app.setTv(home); app.setControl(true);
  app.setLists({ queue: { items: [], repeatOn: false }, history: { movies: Array.from({ length: 9 }, (_, i) => ({ kind: 'app', app: 'movies', data: { kp: i, title: 'Film ' + i } })) } });
  app.click('tile:movies'); assert.deepEqual(app.model().screen.lists.history.scroll, { offset: 0, total: 9, size: 4 });
  app.wheel(-1, 'hi'); assert.equal(app.model().screen.lists.history.scroll.offset, 1); assert.deepEqual(app.model().screen.lists.history.items.map((r) => r.label).slice(0, 2), ['Film 1', 'Film 2']);
  app.wheel(-1, 'pl'); app.wheel(-1, ''); assert.equal(app.model().screen.lists.history.scroll.offset, 1, 'only over the history');
  assert.equal(sent.length, 0);
});

test('wheel: a list that shrinks cannot leave the window past its end; a bystander cannot scroll', () => {
  const { app, tick } = wheelApp({ ...playing, queue: { index: 1, count: 12 } }); app.click('osd:qlist');
  for (let i = 0; i < 30; i++) { tick(); app.wheel(-1, 'pn'); } assert.equal(app.model().panel.scroll.offset, 7);
  app.setLists({ queue: { items: mk(6), repeatOn: false }, history: {} }); const p = app.model().panel; assert.equal(p.scroll.offset, 1); assert.equal(p.rows.length, 5);
  app.setLists({ queue: { items: mk(3), repeatOn: false }, history: {} }); assert.equal(app.model().panel.scroll.offset, 0); assert.equal(app.model().panel.scroll.total, 3);
  app.setControl(false); tick(); app.wheel(-1, 'pn'); assert.equal(app.model().panel, null);
});
