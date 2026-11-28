// A tiny addon used to test the host side (tvapp.js / render.js / tv.js) without any real addon.
// "demo" app: tile -> text field -> list -> play; OSD gets an extra "next" button; ends by playing the next item.
const ICON = '<svg viewBox="0 0 24 24"><circle cx="12" cy="12" r="9"/></svg>';
const NEXT = '<svg viewBox="0 0 24 24"><path d="m5 4 10 8-10 8z"/></svg>';

function makeDef(log = {}) {
  log.instances = 0; log.closed = 0; log.opened = 0; log.streams = []; log.hosts = [];
  return {
    id: 'demo', label: 'Demo', hint: 'A test app', icon: ICON, osdIcons: { next: NEXT, menu: NEXT },
    create(host) {
      log.instances++; log.hosts.push(host);
      let st = null;
      return {
        open() { log.opened++; st = { stage: 'input', text: '', error: null }; },
        close() { log.closed++; st = null; },
        key(k) {
          if (!st) return;
          if (st.stage === 'input') {
            if (k === 'Escape') host.close();
            else if (k === 'Backspace') { if (st.text) st.text = st.text.slice(0, -1); else host.close(); }
            else if (k === 'Enter') { if (!/^\d+$/.test(st.text)) st.error = 'Digits only'; else { st = { stage: 'list', idx: 0, n: Number(st.text) }; } }
            else if (k.length === 1) { st.text += k; st.error = null; }      // Space types here
            return;
          }
          if (k === ' ') k = 'Enter';
          if (k === 'Escape' || k === 'Backspace') host.close();
          else if (k === 'ArrowRight') st.idx = Math.min(st.n - 1, st.idx + 1);
          else if (k === 'ArrowLeft') st.idx = Math.max(0, st.idx - 1);
          else if (k === 'Enter' && st.overlay) { host.update(Object.assign({}, host.tv().app.data, { audio: st.idx })); host.close(); }
          else if (k === 'Enter') host.play({ id: st.idx + 1, title: 'Item ' + (st.idx + 1), audio: 0 });
        },
        paste(t) { if (st && st.stage === 'input') st.text += t; },
        hover(a) { if (st && st.stage === 'list' && a.startsWith('item:')) st.idx = Number(a.slice(5)); },
        click(a) { if (a === 'back') host.close(); else if (st && st.stage === 'list' && a.startsWith('item:')) { st.idx = Number(a.slice(5)); host.play({ id: st.idx + 1, title: 'Item ' + (st.idx + 1), audio: 0 }); } },
        screen() {
          if (!st) return null;
          if (st.stage === 'input') return { type: 'input', icon: ICON, label: 'Demo', text: st.text, error: st.error, hint: 'Digits', submit: 'Open' };
          const items = []; for (let i = 1; i <= st.n; i++) items.push({ id: i, label: 'Item ' + i, sub: i === 2 ? '<b>x</b>' : '' });
          return { type: 'grid', stage: 'list', title: 'Demo list', items, focus: st.idx, cols: 3, pageSize: 9, offset: Math.floor(st.idx / 9) * 9 };
        },
        osdItems(base, tv) { const out = base.slice(); if (tv.app.data.id < 9) out.splice(out.indexOf('fwd') + 1, 0, 'next'); out.splice(out.indexOf('stop'), 0, 'menu'); return out; },
        osd(id, tv) { if (id === 'menu') { st = { stage: 'list', idx: 0, n: 3, overlay: true }; host.open(); } if (id === 'next') host.play({ id: tv.app.data.id + 1, title: 'Item ' + (tv.app.data.id + 1), audio: 0 }); },
        title(tv) { return tv.app.data.title || ''; },
        ended(tv, rev) { if (tv.app.data.id < 9) { host.play({ id: tv.app.data.id + 1, title: 'Item ' + (tv.app.data.id + 1), audio: 0 }, { ifRev: rev }); return true; } return false; },
        stream(data) { log.streams.push(data); return Promise.resolve('https://media.example.com/demo-' + data.id + '.m3u8'); },
        audioIndex(tracks, wanted) { return wanted + 100; },
      };
    },
  };
}
module.exports = { makeDef, ICON, NEXT };
