// html/test.html: run its script against a recording fake canvas (no browser needed)
const { test } = require('node:test');
const assert = require('node:assert');
const fs = require('node:fs');
const vm = require('node:vm');

function load() {
  const html = fs.readFileSync(__dirname + '/../html/test.html', 'utf8');
  const script = html.match(/<script>([\s\S]*)<\/script>/)[1];
  const calls = [];
  const ctx = new Proxy({}, { get: (t, k) => (...a) => calls.push([k, ...a]), set: (t, k, v) => { calls.push(['set:' + k, v]); return true; } });
  let handler;
  const sandbox = {
    document: { getElementById: () => ({ getContext: () => ctx }) },
    window: { addEventListener: (n, f) => { if (n === 'message') handler = f; } },
  };
  vm.runInNewContext(script, sandbox);
  return { calls, send: (data) => handler({ data }) };
}

test('draws once on load and registers a message handler', () => {
  const p = load();
  assert.ok(p.calls.some(c => c[0] === 'fillText' && c[1] === 'TL'), 'asymmetric TL marker present');
  assert.ok(p.calls.some(c => c[0] === 'fillText' && c[1] === 'TOP'), 'TOP label present');
});

test('pattern message redraws with the label and compensates the aspect', () => {
  const p = load();
  p.calls.length = 0;
  p.send({ action: 'pattern', aspect: 2.0, label: 'prop_tv_flat_01' });
  assert.ok(p.calls.some(c => c[0] === 'fillText' && c[1] === 'prop_tv_flat_01'), 'label drawn');
  const t = p.calls.find(c => c[0] === 'setTransform' && c[1] !== 1);
  assert.ok(t && Math.abs(t[1] - 1280 / (2.0 * 720)) < 1e-9, 'x is pre-scaled by tex/screen aspect');
});

test('garbage messages and bad aspects are ignored or defaulted', () => {
  const p = load();
  p.send(null); p.send({ action: 'other' }); p.send({ action: 'pattern', aspect: 'x', label: 5 });
  p.calls.length = 0;
  p.send({ action: 'pattern', aspect: 0, label: 'a'.repeat(200) });
  const label = p.calls.find(c => c[0] === 'fillText' && /^a+$/.test(c[1]));
  assert.ok(label && label[1].length === 40, 'label capped at 40');
});
