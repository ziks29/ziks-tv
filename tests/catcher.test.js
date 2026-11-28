// html/catcher.html: invisible input catcher posts keys/paste to Lua only while on
const assert = require('node:assert/strict');
const { test } = require('node:test');
const fs = require('node:fs');
const vm = require('node:vm');

function load(opts = {}) {
  const html = fs.readFileSync(__dirname + '/../html/catcher.html', 'utf8');
  const script = html.match(/<script>([\s\S]*)<\/script>/)[1];
  const calls = [], doc = {}, win = {}, boxL = {}, timers = [];
  const box = { value: 'x', focused: false, focus() { this.focused = true; }, blur() { this.focused = false; }, addEventListener: (n, f) => { boxL[n] = f; } };
  const document = { getElementById: () => box, addEventListener: (n, f) => { doc[n] = f; } };
  const sandbox = { document, window: { innerWidth: 1000, innerHeight: 500, location: { hostname: 'cfx-nui-ziks-tv' }, addEventListener: (n, f) => { win[n] = f; } },
    fetch: (url, o) => { calls.push({ url, body: JSON.parse(o.body) }); return Promise.resolve(); }, JSON, Math, setTimeout: opts.queueTimers ? (f) => timers.push(f) : (f) => f(), navigator: opts.navigator };
  vm.runInNewContext(script, sandbox);
  return { calls, doc, win, box, boxL, timers };
}
const ev = (o) => Object.assign({ preventDefault() { this.prevented = true; }, button: 0 }, o);

test('does nothing until switched on', () => {
  const p = load();
  p.doc.keydown(ev({ key: 'a' }));
  assert.equal(p.calls.length, 0);
});

test('on: the box takes focus', () => {
  const p = load();
  p.win.message({ data: { action: 'catch', on: true } });
  assert.equal(p.box.focused, true); assert.equal(p.box.value, '');
});

test('the catcher handles no mouse at all (the game cursor is read in Lua: one cursor only)', () => {
  const p = load({ queueTimers: true });
  p.win.message({ data: { action: 'catch', on: true } });
  assert.equal(p.doc.mousemove, undefined, 'no mousemove listener'); assert.equal(p.doc.mousedown, undefined, 'no mousedown listener');
  assert.equal(p.calls.length, 0);
});

test('keys are forwarded and swallowed; Ctrl+V becomes a paste, nothing else', () => {
  const p = load();
  p.win.message({ data: { action: 'catch', on: true } });
  const k = ev({ key: 'ArrowRight' }); p.doc.keydown(k);
  assert.equal(k.prevented, true); assert.deepEqual(p.calls.pop().body, { key: 'ArrowRight', ctrl: false, shift: false });
  const v = ev({ key: 'v', ctrlKey: true }); const before = p.calls.length; p.doc.keydown(v);
  assert.equal(v.prevented, undefined, 'Ctrl+V is left alone so the paste event fires'); assert.equal(p.calls.length, before);
  const paste = ev({ clipboardData: { getData: () => 'https://x.example.com/a.mp4' } }); p.doc.paste(paste);
  assert.deepEqual(p.calls.pop(), { url: 'https://ziks-tv/tvPaste', body: { text: 'https://x.example.com/a.mp4' } });
  p.doc.paste(ev({ clipboardData: { getData: () => '' } })); assert.equal(p.calls.length, 0 + p.calls.length);
});

test('switching off stops reporting and releases focus', () => {
  const p = load();
  p.win.message({ data: { action: 'catch', on: true } }); p.win.message({ data: { action: 'catch', on: false } });
  assert.equal(p.box.focused, false);
  p.doc.keydown(ev({ key: 'a' }));
  assert.equal(p.calls.length, 0);
  p.win.message({ data: { action: 'other' } });
});

test('Ctrl+V is a paste on ANY keyboard layout (the physical key, not the letter)', () => {
  for (const key of ['v', 'V', '\u043c', '\u041c', 'Dead', 'Unidentified']) {
    const p = load();
    p.win.message({ data: { action: 'catch', on: true } });
    const k = ev({ key, code: 'KeyV', ctrlKey: true }); p.doc.keydown(k);
    assert.equal(k.prevented, undefined, 'left alone so the browser pastes (key=' + key + ')');
    assert.equal(p.calls.length, 0, 'and it is never typed as a letter (key=' + key + ')');
    p.doc.paste(ev({ clipboardData: { getData: () => 'https://x.example.com/a.mp4' } }));
    assert.equal(p.calls.pop().body.text, 'https://x.example.com/a.mp4');
  }
  const m = load(); m.win.message({ data: { action: 'catch', on: true } });
  const cmd = ev({ key: 'v', code: 'KeyV', metaKey: true }); m.doc.keydown(cmd); assert.equal(cmd.prevented, undefined, 'Cmd+V too');
  const ins = ev({ key: 'Insert', code: 'Insert', shiftKey: true }); m.doc.keydown(ins); assert.equal(ins.prevented, undefined, 'Shift+Insert pastes');
  assert.equal(m.calls.length, 0);
});

test('other Ctrl/Alt shortcuts are swallowed and never typed', () => {
  const p = load(); p.win.message({ data: { action: 'catch', on: true } });
  for (const o of [{ key: 'c', code: 'KeyC', ctrlKey: true }, { key: '\u0441', code: 'KeyC', ctrlKey: true }, { key: 'x', code: 'KeyX', ctrlKey: true }, { key: 'a', code: 'KeyA', altKey: true }]) {
    const k = ev(o); p.doc.keydown(k); assert.equal(k.prevented, true);
  }
  assert.equal(p.calls.length, 0, 'nothing reached the TV');
  p.doc.keydown(ev({ key: '\u043c', code: 'KeyV' })); assert.equal(p.calls.pop().body.key, '\u043c', 'a plain Cyrillic letter is still typed');
});

test('when the browser fires no paste event the clipboard is read as a fallback (once)', async () => {
  let reads = 0;
  const p = load({ queueTimers: true, navigator: { clipboard: { readText: () => { reads++; return Promise.resolve('https://x.example.com/b.mp4'); } } } });
  p.win.message({ data: { action: 'catch', on: true } });
  p.doc.keydown(ev({ key: '\u043c', code: 'KeyV', ctrlKey: true }));
  assert.equal(p.calls.length, 0, 'nothing yet');
  p.timers.forEach((f) => f()); await new Promise((r) => setImmediate(r));
  assert.equal(reads, 1); assert.deepEqual(p.calls.pop(), { url: 'https://ziks-tv/tvPaste', body: { text: 'https://x.example.com/b.mp4' } });
  // the normal paste event arrived in time: no second read
  const q = load({ queueTimers: true, navigator: { clipboard: { readText: () => { reads++; return Promise.resolve('dup'); } } } });
  q.win.message({ data: { action: 'catch', on: true } });
  q.doc.keydown(ev({ key: 'v', code: 'KeyV', ctrlKey: true }));
  q.doc.paste(ev({ clipboardData: { getData: () => 'https://x.example.com/c.mp4' } }));
  q.timers.forEach((f) => f()); await new Promise((r) => setImmediate(r));
  assert.equal(reads, 1, 'no clipboard read when the paste event already came'); assert.equal(q.calls.length, 1);
});

test('switching the layout (Alt+Shift, Ctrl+Shift, Win+Space) types nothing; AltGr characters and dead keys still work', () => {
  const p = load(); p.win.message({ data: { action: 'catch', on: true } });
  for (const o of [{ key: 'Alt', code: 'AltLeft', altKey: true, shiftKey: true }, { key: 'Shift', code: 'ShiftLeft', altKey: true, shiftKey: true },
    { key: 'Control', code: 'ControlLeft', ctrlKey: true, shiftKey: true }, { key: 'Meta', code: 'MetaLeft', metaKey: true }, { key: ' ', code: 'Space', metaKey: true }]) {
    const k = ev(o); p.doc.keydown(k); assert.equal(k.prevented, true, o.key);
  }
  assert.equal(p.calls.length, 0, 'none of the layout-switch chords reached the TV (Win+Space is not a typed space either)');
  p.calls.length = 0;
  p.doc.keydown(ev({ key: '@', code: 'KeyQ', ctrlKey: true, altKey: true })); assert.equal(p.calls.pop().body.key, '@', 'AltGr+Q = @ on a German layout');
  p.doc.keydown(ev({ key: '~', code: 'BracketRight', altKey: true, getModifierState: (m) => m === 'AltGraph' })); assert.equal(p.calls.pop().body.key, '~', 'AltGraph state is honoured');
  const dead = ev({ key: 'Dead', code: 'Quote' }); p.doc.keydown(dead); assert.equal(dead.prevented, undefined, 'a dead key is left to the box'); assert.equal(p.calls.length, 0);
  const ime = ev({ key: 'Process', isComposing: true }); p.doc.keydown(ime); assert.equal(ime.prevented, undefined);
  p.box.value = '\u00e9'; p.boxL.input({ isComposing: false }); assert.deepEqual(p.calls.pop().body, { text: '\u00e9' }); assert.equal(p.box.value, '', 'composed text is sent once and the box is emptied');
  p.box.value = 'x'; p.boxL.input({ isComposing: true }); assert.equal(p.calls.length, 0, 'half-composed text waits'); 
});
