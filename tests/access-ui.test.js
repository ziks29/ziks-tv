// access control UI: the PIN gate and the Settings app (pure logic through TVApp; the server decides, this only shows + asks)
const { test } = require('node:test');
const assert = require('node:assert/strict');
const fs = require('fs');
const { createApp } = require('../html/tvapp.js');

const home = { power: true, view: 'home', revision: 1, volume: 0.5, offset: 0, playing: false };
const playing = { power: true, view: 'playing', revision: 2, volume: 0.5, offset: 5, playing: true, videoUrl: 'https://example.com/a.mp4' };
const JOBS = [
  { name: 'police', label: 'Police', grades: [{ level: 0, name: 'Recruit' }, { level: 2, name: 'Officer' }, { level: 4, name: 'Chief' }] },
  { name: 'ambulance', label: 'EMS', grades: [{ level: 0, name: 'Medic' }] },
];
const locked = { allowed: false, locked: true, admin: false, employee: false, guest: false, settings: false, remaining: 0 };
const admin = (policy = { mode: 'public', jobs: {}, onDuty: false }, extra = {}) => Object.assign({ allowed: true, locked: policy.mode !== 'public', admin: true, employee: false, guest: false, settings: true, remaining: 0, policy, jobs: JOBS, jobsAvailable: true }, extra);
const employee = (extra = {}) => Object.assign({ allowed: true, locked: true, admin: false, employee: true, guest: false, settings: true, remaining: 0, pin: '0739', pinUsed: false, pinRemaining: 0 }, extra);
const guest = (extra = {}) => Object.assign({ allowed: true, locked: true, admin: false, employee: false, guest: true, settings: true, remaining: 300 }, extra);

function setup(tv = home) {
  const sent = [];
  let now = 0;
  const app = createApp({ send: (m) => sent.push(m), clock: () => now });
  if (tv) app.setTv(tv);
  return { app, sent, time: (t) => { now = t; } };
}
const tileIds = (app) => app.model().nav.items.filter((i) => i.id !== 'grow').map((i) => i.id);
const openSettings = (app) => { app.setControl(true); };
const rows = (app) => app.model().screen.items.map((i) => i.label);
const press = (app, label) => {
  const i = app.model().screen.items.findIndex((r) => r.label.startsWith(label));
  assert.ok(i >= 0, 'row ' + label + ' in ' + rows(app).join(' | '));
  app.hover('item:' + i); app.click('item:' + i);
};
const sub = (app, label) => app.model().screen.items.find((i) => i.label.startsWith(label)).sub;

test('locked TV: only the PIN field, even while the TV is off; leading zeroes kept; nothing behind it works', () => {
  const { app, sent } = setup(null);
  app.setControl(true); app.setAccess(locked, { ok: true });
  const m = app.model();
  assert.equal(m.view, 'app'); assert.equal(m.screen.type, 'input'); assert.equal(m.screen.icon, 'lock');
  app.paste('0739'); app.key('Enter');
  assert.deepEqual(sent.pop(), { cmd: 'access:redeem', data: { pin: '0739' } });
  app.click('tile:power'); app.click('tile:link'); app.key('ArrowRight');
  assert.equal(sent.length, 0);
  app.key('Escape'); assert.deepEqual(sent.pop(), { cmd: 'exit' });
});

test('PIN field: digits only, max four, masked, errors, Backspace, buttons', () => {
  const { app, sent } = setup(playing);
  app.setControl(true); app.setAccess(locked, { ok: true });
  for (const k of ['a', ' ', '1', '2', 'x', '3', '4', '5']) app.key(k);
  assert.equal(app.model().screen.text, '\u2022 \u2022 \u2022 \u2022');
  assert.ok(!JSON.stringify(app.model()).includes('1234'));
  app.key('Backspace'); app.key('Backspace'); assert.equal(app.model().screen.text, '\u2022 \u2022 \u2013 \u2013');
  app.key('Enter'); assert.equal(sent.length, 0); assert.match(app.model().screen.error, /four digits/i);
  app.paste('9x8-7'); assert.equal(app.model().screen.error, '');
  app.click('submit'); assert.deepEqual(sent.pop(), { cmd: 'access:redeem', data: { pin: '1298' } });
  for (let i = 0; i < 4; i++) app.key('Backspace');
  assert.equal(sent.length, 0);
  app.key('Backspace'); assert.deepEqual(sent.pop(), { cmd: 'exit' });
  app.click('back'); assert.deepEqual(sent.pop(), { cmd: 'exit' });
});

test('wrong PIN: error shown, field cleared, prompt stays', () => {
  const { app } = setup(home);
  app.setControl(true); app.setAccess(locked, { ok: true });
  app.paste('1111'); app.key('Enter');
  app.setAccess(locked, { ok: false, message: 'Wrong PIN.' });
  const s = app.model().screen; assert.equal(s.error, 'Wrong PIN.'); assert.equal(s.text, '\u2013 \u2013 \u2013 \u2013');
});

test('the prompt covers a playing TV; once allowed the player returns', () => {
  const { app, sent } = setup(playing);
  app.setControl(true); app.setAccess(locked, { ok: true });
  assert.equal(app.model().osd, null);
  app.key('ArrowUp'); app.key(' '); assert.equal(sent.length, 0);
  app.setAccess(guest(), { ok: true, message: 'Access granted.' });
  assert.equal(app.model().view, 'player');
  app.key('ArrowUp'); assert.equal(sent.pop().cmd, 'volume');
});

test('control ends: private status wiped; public TV / no status shows no prompt', () => {
  const { app } = setup(home);
  app.setControl(true); app.setAccess(admin(), { ok: true }); assert.equal(app.model().nav.items.find((i) => i.id === 'settings').enabled, true);
  app.setControl(false); app.setControl(true); assert.equal(app.model().nav.items.find((i) => i.id === 'settings').enabled, false, 'status wiped with the session until the server answers again');
  app.setAccess({ allowed: true, locked: false, settings: false }, { ok: true }); assert.equal(app.model().view, 'home');
  app.setAccess(null, { ok: true }); assert.equal(app.model().view, 'home');
});

test('Settings is a sidebar entry: drawn in every role, live only with an access status and control; addons cannot fake it', () => {
  const { app } = setup(home);
  const ent = (a) => a.model().nav.items.find((i) => i.id === 'settings');
  app.setControl(true);
  assert.ok(ent(app), 'drawn even before the server answered'); assert.equal(ent(app).enabled, false);
  for (const st of [admin(), employee(), guest(), { allowed: true, locked: false, settings: false }]) {
    app.setAccess(st, { ok: true }); assert.equal(ent(app).enabled, true); assert.deepEqual(tileIds(app), ['home', 'link', 'settings', 'power'], 'not an app entry');
  }
  const bystander = setup(home).app; assert.ok(ent(bystander), 'onlookers see the same sidebar');
  assert.equal(ent(bystander).enabled, false); bystander.click('tile:settings'); bystander.hover('tile:settings'); assert.equal(bystander.model().nav.focus, null, 'but it does nothing without control');
  const evil = createApp({ send() {}, addons: () => [{ id: 'settings', label: 'Evil', create: () => ({}) }] });
  evil.setTv(home); evil.setControl(true); assert.deepEqual(tileIds(evil), ['home', 'link', 'settings', 'power']);
});

test('Settings: reachable with Down in the sidebar, Enter opens it, Esc goes back; mouse hover/click', () => {
  const { app } = setup(home);
  app.setControl(true); app.setAccess(admin(), { ok: true });
  app.key('ArrowDown'); assert.equal(app.model().focus, 'settings'); assert.equal(app.model().nav.focus, 'settings');
  app.key('Enter'); assert.equal(app.model().screen.type, 'form'); app.key('Escape'); assert.equal(app.model().view, 'home');
  app.hover('tile:settings'); assert.equal(app.model().nav.focus, 'settings'); app.hover('tile:power'); assert.equal(app.model().nav.focus, 'power');
  app.click('tile:settings'); assert.equal(app.model().screen.title, 'Settings');
  const plain = setup(home).app; plain.setControl(true); plain.key('ArrowDown'); plain.key('ArrowDown'); plain.key('ArrowDown'); assert.equal(plain.model().focus, 'power', 'no status: Settings is skipped');
});

test('a normal player opens Settings: read-only info, no admin rows, no PIN', () => {
  const { app, sent } = setup(home);
  app.setControl(true); app.setAccess({ allowed: true, locked: false, settings: false }, { ok: true }); app.click('tile:settings');
  assert.deepEqual(rows(app), ['Who can control: Everyone']); assert.equal(app.model().screen.items[0].sub, 'Only admins can change this');
  app.key('Enter'); app.key('ArrowRight'); assert.equal(sent.length, 0, 'nothing to change');
  app.key('Escape'); assert.equal(app.model().view, 'home');
});

test('losing the right while Settings is open closes it', () => {
  const { app } = setup(home);
  openSettings(app); app.setAccess(employee(), { ok: true }); app.click('tile:settings');
  assert.equal(app.model().screen.type, 'form');
  app.setAccess(Object.assign(employee(), { allowed: false, settings: false, pin: undefined }), { ok: true });
  assert.equal(app.model().screen.type, 'input');
  app.setAccess({ allowed: true, locked: false, settings: false }, { ok: true });
  assert.equal(app.model().view, 'home'); assert.equal(app.model().nav.items.find((i) => i.id === 'settings').enabled, true, 'the screen was closed by the PIN prompt; Settings stays');
});

test('employee: PIN, new PIN; PIN in use shows countdown and can be ended', () => {
  const { app, sent, time } = setup(home);
  app.setControl(true); app.setAccess(employee(), { ok: true }); app.click('tile:settings');
  assert.equal(app.model().screen.items[0].label, 'Guest PIN: 0 7 3 9');
  assert.deepEqual(rows(app).map((r) => r.split(':')[0]), ['Guest PIN', 'New PIN']);
  press(app, 'New PIN'); assert.deepEqual(sent.pop(), { cmd: 'access:regen' });
  time(10000); app.setAccess(employee({ pinUsed: true, pinRemaining: 250 }), { ok: true });
  assert.match(app.model().screen.items[0].sub, /In use \u00b7 4:10/);
  press(app, 'End guest access'); assert.deepEqual(sent.pop(), { cmd: 'access:revoke' });
  time(70000); assert.match(app.model().screen.items[0].sub, /In use \u00b7 3:10/);
});

test('list rebuilt each second only while a countdown is shown', () => {
  const { app, time } = setup(home);
  app.setControl(true); app.setAccess(employee(), { ok: true }); app.click('tile:settings');
  time(1000); const a = app.model().screen.stage; time(5000); assert.equal(app.model().screen.stage, a);
  app.setAccess(employee({ pinUsed: true, pinRemaining: 100 }), { ok: true });
  time(6000); const b = app.model().screen.stage; time(7000); assert.notEqual(app.model().screen.stage, b);
});

test('guest: time left and leave; no PIN, no admin rows', () => {
  const { app, sent, time } = setup(home);
  app.setControl(true); time(0); app.setAccess(guest(), { ok: true }); app.click('tile:settings');
  assert.deepEqual(rows(app), ['Guest access', 'Leave guest access']);
  assert.equal(sub(app, 'Guest access'), '5:00 left'); time(60000); assert.equal(sub(app, 'Guest access'), '4:00 left');
  press(app, 'Leave guest access'); assert.deepEqual(sent.pop(), { cmd: 'access:leave' });
});

test('admin: modes, jobs with grades, duty, Save sends the whole policy', () => {
  const { app, sent } = setup(home);
  openSettings(app); app.setAccess(admin(), { ok: true }); app.click('tile:settings');
  assert.deepEqual(rows(app).map((r) => r.split(':')[0]), ['Who can control', 'Draw distance', 'Volume radius', 'Save']);
  assert.equal(rows(app)[0], 'Who can control: Everyone');
  app.key('ArrowRight'); assert.match(rows(app)[0], /Selected jobs/);
  assert.deepEqual(rows(app).map((r) => r.split(':')[0]), ['Who can control', 'Allowed jobs', 'On duty only', 'Draw distance', 'Volume radius', 'Save']);
  app.key('ArrowRight'); assert.match(rows(app)[0], /Admins only/); assert.equal(rows(app).length, 4, 'mode, draw distance, volume radius, save');
  app.key('ArrowLeft'); app.key('ArrowLeft'); assert.match(rows(app)[0], /Everyone/);
  app.key('Enter'); assert.match(rows(app)[0], /Selected jobs/);
  press(app, 'Allowed jobs');
  assert.equal(app.model().screen.title, 'Allowed jobs'); assert.deepEqual(rows(app), ['Police', 'EMS'], 'in the order the server sent (sorted there)');
  press(app, 'Police'); assert.equal(sub(app, 'Police'), 'Allowed \u00b7 from grade 0 (Recruit)');
  app.key('ArrowRight'); assert.match(sub(app, 'Police'), /grade 2 \(Officer\)/);
  app.key('ArrowRight'); app.key('ArrowRight'); assert.match(sub(app, 'Police'), /grade 4 \(Chief\)/);
  app.key('ArrowLeft'); assert.match(sub(app, 'Police'), /grade 2/);
  app.key('Escape'); assert.equal(app.model().screen.title, 'Settings');
  assert.equal(sub(app, 'Allowed jobs'), '1 selected');
  press(app, 'On duty only'); assert.match(rows(app).find((r) => r.startsWith('On duty')), /On$/);
  press(app, 'Save');
  assert.deepEqual(sent.pop(), { cmd: 'access:save', data: { mode: 'jobs', jobs: { police: 2 }, onDuty: true } });
});

test('admin: Selected jobs with no job is stopped locally', () => {
  const { app, sent } = setup(home);
  openSettings(app); app.setAccess(admin(), { ok: true }); app.click('tile:settings');
  app.key('ArrowRight'); press(app, 'Save'); assert.equal(sent.length, 0); assert.match(app.model().screen.note, /Select at least one job/);
});

test('admin: Admins only / Everyone send no jobs; Reset only for a locked TV', () => {
  const { app, sent } = setup(home);
  openSettings(app); app.setAccess(admin({ mode: 'jobs', jobs: { police: 2 }, onDuty: true }), { ok: true }); app.click('tile:settings');
  assert.ok(rows(app).some((r) => r.startsWith('Reset to public')));
  app.key('ArrowRight'); press(app, 'Save');
  assert.deepEqual(sent.pop(), { cmd: 'access:save', data: { mode: 'admins', jobs: {}, onDuty: false } });
  press(app, 'Reset to public'); assert.deepEqual(sent.pop(), { cmd: 'access:save', data: { mode: 'public', jobs: {}, onDuty: false } });
});

test('admin: unsaved edits survive a refresh; saved policy clears them; admin of a locked TV sees the PIN', () => {
  const { app } = setup(home);
  openSettings(app); app.setAccess(admin(), { ok: true }); app.click('tile:settings');
  app.key('ArrowRight'); press(app, 'Allowed jobs'); press(app, 'Police'); app.key('Escape'); app.setAccess(admin(), { ok: true });
  assert.match(rows(app)[0], /Selected jobs/);
  assert.equal(sub(app, 'Save'), 'Apply the changes to this TV');
  app.setAccess(admin({ mode: 'jobs', jobs: { police: 0 }, onDuty: false }, { pin: '0042', pinUsed: false }), { ok: true, message: 'Saved.' });
  assert.equal(rows(app)[0], 'Guest PIN: 0 0 4 2');
  assert.ok(app.model().screen.note.includes('Saved.'));
  assert.equal(sub(app, 'Save'), 'No changes');
});

test('admin: draw distance per TV - Left/Right, Enter = default, saved with the policy, kept by Reset', () => {
  const { app, sent } = setup(home);
  const a = (policy) => admin(policy, { defaultRange: 12, rangeLimits: [3, 60] });
  openSettings(app); app.setAccess(a({ mode: 'public', jobs: {}, onDuty: false }), { ok: true }); app.click('tile:settings');
  assert.equal(rows(app).find((r) => r.startsWith('Draw distance')), 'Draw distance: Default (12 m)');
  press(app, 'Draw distance'); // Enter = default (no change)
  app.hover('item:' + app.model().screen.items.findIndex((r) => r.label.startsWith('Draw distance')));
  app.key('ArrowRight'); assert.equal(rows(app).find((r) => r.startsWith('Draw distance')), 'Draw distance: 13 m');
  for (let i = 0; i < 80; i++) app.key('ArrowRight'); assert.match(rows(app).find((r) => r.startsWith('Draw distance')), /: 60 m$/, 'capped at the server limit');
  for (let i = 0; i < 80; i++) app.key('ArrowLeft'); assert.match(rows(app).find((r) => r.startsWith('Draw distance')), /: 3 m$/);
  app.key('ArrowRight'); press(app, 'Save');
  assert.deepEqual(sent.pop(), { cmd: 'access:save', data: { mode: 'public', jobs: {}, onDuty: false, range: 4 } });
  app.setAccess(a({ mode: 'jobs', jobs: { police: 0 }, onDuty: false, range: 4 }), { ok: true });
  press(app, 'Reset to public'); assert.deepEqual(sent.pop(), { cmd: 'access:save', data: { mode: 'public', jobs: {}, onDuty: false, range: 4 } }, 'reset keeps the distance');
  press(app, 'Draw distance'); assert.match(rows(app).find((r) => r.startsWith('Draw distance')), /Default/, 'Enter = back to default');
  press(app, 'Save'); assert.equal(sent.pop().data.range, undefined, 'default = no range sent');
});

test('admin: volume radius per TV - Left/Right, Enter = default, saved with the policy, kept by Reset', () => {
  const { app, sent } = setup(home);
  const a = (policy) => admin(policy, { defaultRange: 12, rangeLimits: [3, 60], defaultHear: 15, hearLimits: [2, 60] });
  const row = () => rows(app).find((r) => r.startsWith('Volume radius'));
  openSettings(app); app.setAccess(a({ mode: 'public', jobs: {}, onDuty: false }), { ok: true }); app.click('tile:settings');
  assert.equal(row(), 'Volume radius: Default (15 m)'); assert.equal(app.model().screen.items.find((r) => r.label.startsWith('Volume radius')).sub, 'Sound fades out over this distance');
  app.hover('item:' + app.model().screen.items.findIndex((r) => r.label.startsWith('Volume radius')));
  app.key('ArrowRight'); assert.equal(row(), 'Volume radius: 16 m');
  for (let i = 0; i < 80; i++) app.key('ArrowRight'); assert.match(row(), /: 60 m$/, 'capped at the server limit');
  for (let i = 0; i < 80; i++) app.key('ArrowLeft'); assert.match(row(), /: 2 m$/);
  app.key('ArrowRight'); press(app, 'Save');
  assert.deepEqual(sent.pop(), { cmd: 'access:save', data: { mode: 'public', jobs: {}, onDuty: false, hear: 3 } });
  app.setAccess(a({ mode: 'jobs', jobs: { police: 0 }, onDuty: false, range: 20, hear: 3 }), { ok: true });
  press(app, 'Reset to public'); const r1 = sent.pop().data; assert.deepEqual([r1.mode, r1.hear], ['public', 3], 'reset keeps the volume radius');
  press(app, 'Volume radius'); assert.match(row(), /Default/, 'Enter = back to default');
  press(app, 'Save'); const d1 = sent.pop().data; assert.equal(d1.hear, undefined, 'default = no radius sent');
});

test('mouse: hover focuses, click activates, back leaves', () => {
  const { app, sent } = setup(home);
  openSettings(app); app.setAccess(admin(), { ok: true }); app.click('tile:settings');
  app.hover('item:1'); assert.equal(app.model().screen.focus, 1);
  app.click('item:9'); assert.equal(app.model().screen.focus, 1);
  app.click('item:0'); assert.match(rows(app)[0], /Selected jobs/);
  app.click('back'); assert.equal(app.model().view, 'home');
  assert.equal(sent.length, 0);
});

test('every access string has a Russian translation', () => {
  const TVLocale = require('../html/locale.js'); TVLocale._set('ru'); globalThis.TVLocale = TVLocale;
  try {
    const src = fs.readFileSync(__dirname + '/../html/access.js', 'utf8');
    const found = new Set();
    for (const m of src.matchAll(/tr\('((?:[^'\\]|\\.)+)'\)/g)) found.add(m[1]);
    for (const m of src.matchAll(/(?:MODE_LABEL|MODE_HINT) = \{([^}]*)\}/g)) for (const s of m[1].matchAll(/: '([^']+)'/g)) found.add(s[1]);
    for (const s of ['This TV is locked', 'Enter four digits', 'Unlock', 'Enter the 4-digit guest PIN \u00b7 Enter to unlock \u00b7 Esc to leave', 'Settings', 'Select at least one job.']) found.add(s);
    assert.ok(found.size > 30, 'found ' + found.size);
    const missing = [...found].map((s) => s.replace(/\\u00b7/g, '\u00b7')).filter((s) => TVLocale.t(s) === s);
    assert.deepEqual(missing, []);
  } finally { delete globalThis.TVLocale; }
});

test('Settings is a form of two groups: Access rows left, range / sound sliders + Save right; Up/Down stay in a column, Left/Right hop on rows with nothing to adjust, Tab always hops', () => {
  const { app } = setup(home);
  openSettings(app); app.setAccess(admin({ mode: 'jobs', jobs: { police: 0 }, onDuty: false }), { ok: true }); app.click('tile:settings');
  let s = app.model().screen; assert.equal(s.type, 'form'); assert.deepEqual(s.groups.map((g) => g.items.map((i) => i.id)), [['mode', 'jobs', 'duty'], ['range', 'hear', 'save', 'reset']]);
  assert.deepEqual(s.groups[1].items.map((i) => i.kind), ['slider', 'slider', 'button', 'button']); assert.equal(s.focus, 0);
  assert.deepEqual(rows(app).map((r) => r.split(':')[0]), ['Who can control', 'Allowed jobs', 'On duty only', 'Draw distance', 'Volume radius', 'Save', 'Reset to public']);
  app.key('ArrowDown'); app.key('ArrowDown'); assert.equal(app.model().screen.focus, 2); app.key('ArrowDown'); assert.equal(app.model().screen.focus, 0, 'Down wraps inside the left column');
  app.key('ArrowUp'); assert.equal(app.model().screen.focus, 2);
  app.key('Tab'); assert.equal(app.model().screen.focus, 5, 'Tab hops to the other column, same row (clamped to its last row if shorter)'.replace('5', '5'));
  app.key('Tab'); assert.equal(app.model().screen.focus, 2);
  app.key('ArrowUp'); app.key('ArrowRight'); assert.equal(app.model().screen.focus, 4, 'Allowed jobs has no value: Right hops to the same row of the second column');
  app.key('ArrowDown'); assert.equal(app.model().screen.focus, 5, 'Down inside the right column');
  app.key('ArrowLeft'); assert.equal(app.model().screen.focus, 2, 'Left on a button hops back');
  app.key('ArrowLeft'); assert.equal(app.model().screen.focus, 2, 'no column to the left');
  app.key('Tab'); app.key('ArrowUp'); app.key('ArrowUp'); assert.equal(app.model().screen.focus, 3, 'Draw distance');
  app.key('ArrowLeft'); assert.match(rows(app)[3], /Draw distance: 11 m/, 'Left on a slider changes it (no hop)'); assert.equal(app.model().screen.focus, 3);
  assert.ok(app.model().screen.groups[1].items[0].pos > 0 && app.model().screen.groups[1].items[0].pos < 1);
});

test('Settings sliders: Left/Right 1 m, PageUp/PageDown 5 m, a click on the track sets the value by fraction, clamped to the limits; shown as a slider position', () => {
  const { app } = setup(home);
  openSettings(app); app.setAccess(admin({ mode: 'public', jobs: {}, onDuty: false, range: 30 }), { ok: true }); app.click('tile:settings');
  const sl = (id) => app.model().screen.groups.flatMap((g) => g.items).find((i) => i.id === id);
  app.hover('item:1'); assert.equal(app.model().screen.focus, 1); assert.equal(sl('range').value, '30 m'); assert.ok(Math.abs(sl('range').pos - (30 - 3) / 57) < 1e-9); assert.equal(sl('range').min, '3 m'); assert.equal(sl('range').max, '60 m');
  app.key('PageUp'); assert.equal(sl('range').value, '35 m'); app.key('PageDown'); app.key('PageDown'); assert.equal(sl('range').value, '25 m');
  app.click('slider:hear', { fraction: 0.5 }); assert.equal(app.model().screen.focus, 2, 'clicking a track focuses its row'); assert.equal(sl('hear').value, '31 m');
  app.click('slider:hear', { fraction: 7 }); assert.equal(sl('hear').value, '60 m', 'clamped'); app.click('slider:hear', { fraction: -3 }); assert.equal(sl('hear').value, '2 m');
  app.click('slider:range', { fraction: 0 }); assert.equal(sl('range').value, '3 m');
  const emp = setup(home).app; emp.setControl(true); emp.setAccess(employee(), { ok: true }); emp.click('tile:settings'); emp.click('slider:range', { fraction: 0.5 });
  assert.ok(!emp.model().screen.groups.flatMap((g) => g.items).some((i) => i.kind === 'slider'), 'only admins get sliders');
});

test('Settings jobs stage: two columns, 8 jobs a page, a job that is not allowed lets Left/Right hop; an allowed one changes its grade', () => {
  const many = Array.from({ length: 11 }, (_, i) => ({ name: 'job' + i, label: 'Job ' + i }));
  const { app } = setup(home);
  openSettings(app); app.setAccess(admin({ mode: 'jobs', jobs: { job0: 0 }, onDuty: false }, { jobs: many, jobsAvailable: true }), { ok: true }); app.click('tile:settings');
  press(app, 'Allowed jobs'); let s = app.model().screen; assert.equal(s.items.length, 11); assert.equal(s.cols, 2); assert.equal(s.pageSize, 8);
  app.key('ArrowRight'); assert.equal(app.model().screen.focus, 0, 'job0 is allowed: Right changes its grade, no hop (its level is 0..100 here)');
  app.key('ArrowDown'); app.key('ArrowRight'); assert.equal(app.model().screen.focus, 5, 'job1 is not allowed: hop to the second column');
  app.click('page:1'); assert.equal(app.model().screen.offset, 8); assert.ok(app.model().screen.focus >= 8, 'the next page of 3 jobs');
});
