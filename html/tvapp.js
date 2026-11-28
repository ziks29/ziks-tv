// ziks-tv Smart TV app logic (pure, no DOM): views, remote-style focus, the built-in Link app, command sending,
// and the host side of ADDON apps (separate resources, see ADDONS.md).
// The renderer (render.js) draws model(); tv.js feeds it Lua messages and DOM events.
(function (root, factory) {
  if (typeof module === 'object' && module.exports) module.exports = factory(require('./access.js'));
  else root.TVApp = factory(root.TVAccess);
})(typeof window === 'undefined' ? globalThis : window, function (TVAccess) {
  'use strict';

  // Built-in apps. Addon apps are placed between them (Link first, Power last).
  const LINK = { id: 'link', label: 'Link', hint: 'Play a video link', icon: 'link' };
  const OSD_BASE = ['rew', 'play', 'fwd', 'stop'];            // no Power button here any more (the home screen has one)
  const OSD_LINK = ['rew', 'play', 'fwd', 'qlist', 'stop'];      // Link: the list button opens the playlist panel
  const OSD_QUEUE = ['qprev', 'rew', 'play', 'fwd', 'qnext', 'qloop', 'qlist', 'stop'];   // Link in playlist mode
  const MAX_TEXT = 512;
  const CURSOR_HIDE_MS = 3500;       // the cursor hides in the player after this long without input
  const YT_ID = /^[\w-]{11}$/;
  const THUMB = /^https:\/\/i\.ytimg\.com\/vi\/[\w-]{11}\/[a-z0-9]+\.jpg$/;   // the only image host a shelf may use
  const YT = /^https:\/\/(?:www\.|m\.|music\.)?(?:youtube\.com|youtube-nocookie\.com|youtu\.be)\//i;
  const FILE = /\.(mp4|webm|m3u8|mov|mkv)(\?|#|$)/i;

  const clamp = (v, lo, hi) => Math.min(hi, Math.max(lo, v));
  const round2 = (v) => Math.round(v * 100) / 100;
  const text = (v, max) => String(v == null ? '' : v).replace(/[\u0000-\u001f\u007f]/g, ' ').slice(0, max);

  /** Link app: text -> command for the server, or { error }. Only online-player and direct video links. */
  function parseSource(text) {
    const t = String(text || '').trim();
    if (!t) return { error: 'Enter a link' };
    if (/^http:\/\//i.test(t)) return { error: 'Links must start with https://' };
    if (FILE.test(t) && /^https:\/\//i.test(t)) return { cmd: 'play', kind: 'url', value: t };
    if (YT.test(t)) return { cmd: 'play', kind: 'youtube', value: t };
    if (/^https:\/\/[^\s/]+\.[^\s/]+/i.test(t)) return { cmd: 'play', kind: 'url', value: t };
    return { error: 'Not a link I can play' };
  }

  /**
   * addons: () => [ { id, label, hint, icon (svg), osdIcons: { id: svg }, create(host) -> instance } ]
   * host given to an addon: { play(data, extra), update(data), send(msg), tv(), clock(), position(), open(), close() }
   */
  function createApp({ send, clock = () => Date.now(), addons = () => [] }) {
    let tv = null, receivedAt = 0, control = false, duration = 0;
    let input = null;                 // { text, error } while the Link text field is open
    let active = null;                // id of the addon whose screen is open
    let focus = null;                 // focused sidebar item (home) / osd item id (player)
    let zone = 'nav';                 // home: 'nav' (the sidebar) or 'content' (the card, up next, history, buttons)
    let cfocus = null;                // focused content id on the home screen: 'shelf' | 'up:N' | 'hh:N' | 'b:link' | 'b:app'
    let lastInput = 0;
    const made = new Map();           // addon id -> { def, inst }
    // playlist + history of THIS TV (private to the controlling player, sent by the server when the TV is opened)
    let lists = { queue: { items: [], repeatOn: false }, history: {} };
    let inputFocus = 'field';         // Link input: 'field' | 'pl:N' | 'hi:N'
    let appFocus = 'field';
    let panelOpen = false, panelTab = 'pl', panelFocus = 'field';   // the playlist panel next to the (smaller) video
    let panelInput = { text: '', error: null };           // an addon's input screen with a history list: 'field' | 'hi:N'
    const gate = TVAccess.create({ send: (m) => send(m), clock });   // PIN gate + the built-in Settings app (private, from the server)

    const playing = () => !!tv && tv.view === 'playing';
    const touch = () => { lastInput = clock(); };
    const position = () => {
      if (!tv) return 0;
      const p = (tv.offset || 0) + (tv.playing ? Math.max(0, (clock() - receivedAt) / 1000) : 0);
      return duration > 0 ? Math.min(p, duration) : p;
    };

    // --- addons ---
    const usable = (d) => d && typeof d.id === 'string' && /^[a-z][a-z0-9_]*$/.test(d.id) && d.id !== 'link' && d.id !== 'power' && d.id !== 'settings' && typeof d.create === 'function';
    const defs = () => {
      let l = []; try { l = addons() || []; } catch (e) { l = []; }
      l = l.filter(usable);
      return gate.hasSettings() ? l.concat([gate.def]) : l;     // Settings: only for admins / employees / a guest of a locked TV
    };
    function addonInst(id) {
      const def = defs().find((d) => d.id === id);
      if (!def) { made.delete(id); return null; }
      const have = made.get(id);
      if (have && have.def === def) return have.inst;
      const host = {
        send: (m) => send(m),
        play: (data, extra) => send(Object.assign({ cmd: 'play', kind: 'app', app: id, data }, extra || {})),
        update: (data) => send({ cmd: 'appdata', app: id, data }),
        tv: () => tv, clock, position,
        open: () => { active = id; },                       // show this addon's screen (e.g. a list opened from the player's OSD)
        close: () => { if (active === id) active = null; },
      };
      let inst = null;
      try { inst = def.create(host); } catch (e) { inst = null; }
      if (!inst) return null;
      made.set(id, { def, inst });
      return inst;
    }
    const activeInst = () => { const i = active ? addonInst(active) : null; if (!i) active = null; return i; };
    function closeActive() {
      const i = activeInst();
      active = null; appFocus = 'field'; resetScroll('pl', 'hi');
      if (i && typeof i.close === 'function') { try { i.close(); } catch (e) { /* addon bug: ignore */ } }
    }
    const safe = (fn, fallback) => { try { return fn(); } catch (e) { return fallback; } };
    // ---- sidebar: Home, Link, the addons ... Settings, Power off (the playlist and history live in the Link screen) ----
    const NAV_FIXED = { home: { id: 'home', label: 'Home', icon: 'home' }, link: { id: 'link', label: 'Link', icon: 'link' },
      settings: { id: 'settings', label: 'Settings', icon: 'settings' }, power: { id: 'power', label: 'Power off', icon: 'power' } };
    const appDefs = () => defs().filter((d) => d.id !== 'settings');
    function navEnabled(id) {
      if (id === 'home') return true;
      if (id === 'settings') return control && gate.hasSettings();
      return control;
    }
    function navList() {
      const out = [NAV_FIXED.home, NAV_FIXED.link];
      for (const d of appDefs()) out.push({ id: d.id, label: d.label || d.id, icon: d.icon || '' });
      out.push({ id: 'grow' }, NAV_FIXED.settings, NAV_FIXED.power);
      return out;
    }
    const navFocusable = () => navList().filter((t) => t.id !== 'grow' && t.id !== 'home' && navEnabled(t.id)).map((t) => t.id);

    // ---- playlist + history rows ----
    const validEntry = (e) => !!e && typeof e === 'object' && (((e.kind === 'youtube' || e.kind === 'url') && typeof e.value === 'string' && /^https:\/\//.test(e.value)) ||
      (e.kind === 'app' && typeof e.app === 'string' && /^[a-z][a-z0-9_]*$/.test(e.app) && e.data && typeof e.data === 'object'));
    function entryLabel(e) {
      if (e.title) return text(e.title, 120);
      if (e.kind === 'youtube') return 'Video';
      if (e.kind === 'url') {
        const m = /^https:\/\/([^/?#]+)([^?#]*)/i.exec(e.value) || [];
        let file = (m[2] || '').split('/').filter(Boolean).pop() || '';
        try { file = decodeURIComponent(file); } catch (err) { /* keep raw */ }
        return text(file || m[1] || e.value, 120);
      }
      return text((e.data && e.data.title) || e.app, 120);
    }
    function entrySub(e) {
      if (e.kind === 'youtube') return 'Video';
      if (e.kind === 'url') return text((/^https:\/\/([^/?#]+)/i.exec(e.value) || [])[1] || '', 80);
      const d = defs().find((x) => x.id === e.app);
      return text(d && d.label ? d.label : e.app, 40);
    }
    const linkRows = () => lists.queue.items.map((e, i) => ({ id: 'pl:' + i, zone: 'pl', i, e }))
      .concat((lists.history.link || []).map((e, i) => ({ id: 'hi:' + i, zone: 'hi', i, e })));
    const appRows = (id) => (lists.history[id] || []).map((e, i) => ({ id: 'hi:' + i, zone: 'hi', i, e }));
    function thumbOf(e) {
      const id = e.kind === 'youtube' ? (String(e.value).match(/\/([\w-]{11})(?:[?#]|$)/) || [])[1] : null;
      const url = id ? 'https://i.ytimg.com/vi/' + id + '/mqdefault.jpg' : null;
      return url && THUMB.test(url) ? url : null;          // only the player's thumbnail host; everything else gets a placeholder
    }
    const fmtRow = (r, focusId) => ({ id: r.id, label: entryLabel(r.e), sub: entrySub(r.e), thumb: thumbOf(r.e), focus: focusId === r.id,
      now: r.zone === 'pl' && !!tv && !!tv.queue && tv.queue.index === r.i + 1, add: r.zone === 'hi' && r.e.kind !== 'app', remove: r.zone === 'pl', move: r.zone === 'pl' });
    // ---- scrolling: every list has its own offset (in items; a multiple of `cols` for the thumbnail grid). The wheel moves it;
    // keyboard focus moving to a row that is out of view brings it in. Mouse hover never scrolls (hovered rows are visible).
    const scroll = {}, seen = {};
    const SIZE = { input: 4, panelList: 5, panelGrid: 4 };
    const resetScroll = (...keys) => { for (const k of (keys.length ? keys : Object.keys(scroll))) { delete scroll[k]; delete seen[k]; } };
    /** The visible slice of `items` (at most `size`, whole lines of `cols`) + where it sits, for the list called `key`. */
    function windowOf(items, size, cols, key) {
      cols = cols || 1;
      const lines = Math.ceil(items.length / cols), vis = Math.max(1, Math.floor(size / cols)), maxTop = Math.max(0, lines - vis);
      let top = Math.floor((scroll[key] || 0) / cols);
      const fi = items.findIndex((x) => x.focus), fid = fi >= 0 ? items[fi].id : null;
      if (fid !== null && seen[key] !== fid) {              // the focus moved: keep it in view
        const fl = Math.floor(fi / cols);
        if (fl < top) top = fl; else if (fl >= top + vis) top = fl - vis + 1;
      }
      seen[key] = fid;
      top = Math.min(Math.max(0, top), maxTop);
      scroll[key] = top * cols;
      return { items: items.slice(top * cols, (top + vis) * cols), offset: top * cols, total: items.length, size: vis * cols };
    }
    const scrollInfo = (w) => ({ offset: w.offset, total: w.total, size: w.size });
    /** One wheel step on list `key` (dir +1 = wheel up = towards the start). Fast spinning goes faster. */
    let wheelAt = -1e9, wheelStreak = 0;
    function scrollList(key, dir, total, size, cols) {
      cols = cols || 1;
      const t = clock(); wheelStreak = t - wheelAt < 120 ? wheelStreak + 1 : 0; wheelAt = t;
      const step = 1 + Math.min(2, Math.floor(wheelStreak / 2));
      const lines = Math.ceil(total / cols), vis = Math.max(1, Math.floor(size / cols)), maxTop = Math.max(0, lines - vis);
      const top = Math.floor((scroll[key] || 0) / cols);
      scroll[key] = Math.min(Math.max(0, top - dir * step), maxTop) * cols;
    }
    function listsModel(rows, focusId, withQueue) {
      const pl = windowOf(rows.filter((r) => r.zone === 'pl').map((r) => fmtRow(r, focusId)), SIZE.input, 1, 'pl');
      const hi = windowOf(rows.filter((r) => r.zone === 'hi').map((r) => fmtRow(r, focusId)), SIZE.input, 1, 'hi');
      return {
        queue: withQueue ? { title: 'Playlist', repeatOn: lists.queue.repeatOn, total: pl.total, items: pl.items, scroll: scrollInfo(pl) } : null,
        history: { title: 'History', total: hi.total, items: hi.items, scroll: scrollInfo(hi) },
      };
    }
    // ---- playlist panel (player view, video shrinks to the left) ----
    const panelRows = () => linkRows().filter((r) => r.zone === panelTab);
    function openPanel() {
      panelOpen = true; panelFocus = 'field'; panelInput = { text: '', error: null };
      resetScroll('pn:pl', 'pn:hi');
      if (tv && tv.queue && tv.queue.index > 0) scroll['pn:pl'] = Math.max(0, tv.queue.index - 3);   // the playing item is in view (the window clamps it)
      panelTab = lists.queue.items.length || !(lists.history.link || []).length ? 'pl' : 'hi';
    }
    function panelPlayTyped() {
      const r = parseSource(panelInput.text);
      if (r.error) { panelInput.error = r.error; return; }
      send(r); panelInput.text = ''; panelInput.error = null;
    }
    function panelAddTyped() {
      const r = parseSource(panelInput.text);
      if (r.error) { panelInput.error = r.error; return; }
      send({ cmd: 'qadd', value: r.value }); panelInput.text = ''; panelInput.error = null;
    }
    function panelType(t) { panelInput.text = (panelInput.text + String(t).replace(/[\u0000-\u001f\u007f]/g, '')).slice(0, MAX_TEXT); panelInput.error = null; }
    function moveRow(row, dir) {
      if (!row || row.zone !== 'pl') return;
      const to = row.i + 1 + dir;
      if (to < 1 || to > lists.queue.items.length) return;
      send({ cmd: 'qmove', i: row.i + 1, to });
      panelFocus = 'pl:' + (row.i + dir);                 // the focus follows the moved row
    }
    function panelKey(k) {
      const rows = panelRows();
      if (panelFocus !== 'field' && !rows.some((r) => r.id === panelFocus)) panelFocus = 'field';
      if (k === 'Escape') { panelOpen = false; return; }
      if (panelFocus === 'field') {
        if (k === 'Enter') panelPlayTyped();
        else if (k === 'Tab') panelAddTyped();
        else if (k === 'ArrowDown') { if (rows.length) panelFocus = rows[0].id; }
        else if (k === 'ArrowLeft' || k === 'ArrowRight') { panelTab = panelTab === 'pl' ? 'hi' : 'pl'; }
        else if (k === 'Backspace') { panelInput.text = panelInput.text.slice(0, -1); panelInput.error = null; }
        else if (k.length === 1) panelType(k);
        return;
      }
      const at = rows.findIndex((r) => r.id === panelFocus), row = rows[at];
      if (panelTab === 'hi') {                              // 2-column grid: Left/Right +-1, Up/Down +-2
        if (k === 'ArrowRight') { if (at + 1 < rows.length) panelFocus = rows[at + 1].id; return; }
        if (k === 'ArrowLeft') { if (at > 0) panelFocus = rows[at - 1].id; return; }
        if (k === 'ArrowDown') { if (at + 2 < rows.length) panelFocus = rows[at + 2].id; return; }
        if (k === 'ArrowUp') { panelFocus = at >= 2 ? rows[at - 2].id : 'field'; return; }
      }
      if (k === 'ArrowDown') panelFocus = rows[Math.min(rows.length - 1, at + 1)].id;
      else if (k === 'ArrowUp') panelFocus = at > 0 ? rows[at - 1].id : 'field';
      else if (k === 'Enter' || k === ' ') activateRow(row);
      else if (k === 'Delete') removeRow(row);
      else if (k === 'PageUp') moveRow(row, -1);
      else if (k === 'PageDown') moveRow(row, 1);
      else if (k === 'Tab') { if (row.zone === 'hi') addEntry(row.e); }
      else if (k === 'ArrowLeft' || k === 'ArrowRight') { panelTab = panelTab === 'pl' ? 'hi' : 'pl'; panelFocus = 'field'; }
      else if (k === 'Backspace') panelFocus = 'field';
      else if (k.length === 1) { panelFocus = 'field'; panelType(k); }
    }
    function panelClick(a) {
      const m = /^(pl|plrm|plup|pldn|hi|hadd):(\d+)$/.exec(a);
      if (m) {
        const n = Number(m[2]), zone = (m[1] === 'hi' || m[1] === 'hadd') ? 'hi' : 'pl';
        const row = linkRows().find((r) => r.zone === zone && r.i === n);
        if (!row) return true;
        if (m[1] === 'plrm') removeRow(row); else if (m[1] === 'hadd') addEntry(row.e);
        else if (m[1] === 'plup') moveRow(row, -1); else if (m[1] === 'pldn') moveRow(row, 1); else activateRow(row);
        return true;
      }
      const t = /^pltab:(pl|hi)$/.exec(a);
      if (t) { panelTab = t[1]; panelFocus = 'field'; return true; }
      if (a === 'add') { panelAddTyped(); return true; }
      if (a === 'submit') { panelPlayTyped(); return true; }
      if (a === 'plclear') { send({ cmd: 'qclear' }); return true; }
      if (a === 'plloop') { send({ cmd: 'qloop', on: !lists.queue.repeatOn }); return true; }
      if (a === 'plclose') { panelOpen = false; return true; }
      return false;
    }
    function panelModel() {
      const rows = panelRows().map((r) => fmtRow(r, panelFocus));
      const w = panelTab === 'hi' ? windowOf(rows, SIZE.panelGrid, 2, 'pn:hi') : windowOf(rows, SIZE.panelList, 1, 'pn:pl');
      return { tab: panelTab, grid: panelTab === 'hi', scroll: scrollInfo(w), plCount: lists.queue.items.length, hiCount: (lists.history.link || []).length, repeatOn: lists.queue.repeatOn,
        rows: w.items, total: w.total, offset: w.offset, input: { text: panelInput.text, error: panelInput.error }, field: panelFocus === 'field' };
    }
    function playEntry(e) {
      if (e.kind === 'app') send({ cmd: 'play', kind: 'app', app: e.app, data: e.data });
      else send({ cmd: 'play', kind: e.kind, value: e.value });
    }
    const addEntry = (e) => { if (e.kind !== 'app') send({ cmd: 'qadd', value: e.value }); };
    const activateRow = (row) => { if (!row) return; if (row.zone === 'pl') send({ cmd: 'qplay', i: row.i + 1 }); else playEntry(row.e); };
    const removeRow = (row) => { if (row && row.zone === 'pl') send({ cmd: 'qdel', i: row.i + 1 }); };
    // an addon's own input screen gets the history of that app under it (the addon keeps typing/Enter)
    function appInputRows() {
      const i = active ? activeInst() : null;
      const scr = i && typeof i.screen === 'function' ? safe(() => i.screen(), null) : null;
      return scr && scr.type === 'input' ? appRows(active) : [];
    }

    const gearOn = () => control && gate.hasSettings() && view() === 'home';
    function openSettings() {
      const i = gate.hasSettings() ? addonInst('settings') : null;
      if (i) { active = 'settings'; appFocus = 'field'; if (typeof i.open === 'function') safe(() => i.open(), null); }
    }

    const sentTitles = new Set();
    function untitled() {
      const ids = [];
      for (const e of lists.queue.items.concat(lists.history.link || [])) {
        if (e.kind !== 'youtube' || e.title) continue;
        const id = (String(e.value).match(/\/([\w-]{11})(?:[?#]|$)/) || [])[1];
        if (id && !ids.includes(id)) ids.push(id);
      }
      return ids;
    }
    let ytMeta = { id: '', title: '' };                    // title the player itself reports for the video that is playing
    /** What the player title shows for a Link video: the playlist / history title when we know it. */
    function currentTitle() {
      if (!tv || tv.app) return '';
      const q = tv.queue ? lists.queue.items[tv.queue.index - 1] : null;
      const e = q || (lists.history.link || []).find((x) => (tv.youtubeId && x.kind === 'youtube' && String(x.value).indexOf(tv.youtubeId) >= 0) || (tv.videoUrl && x.kind === 'url' && x.value === tv.videoUrl));
      if (e && e.title) return entryLabel(e);
      if (tv.youtubeId && ytMeta.id === tv.youtubeId && ytMeta.title) return ytMeta.title;   // read from the player itself
      return e ? entryLabel(e) : (tv.youtubeId ? 'Video' : '');
    }
    // ---- Home content: the card (last played), up next, history, buttons ----
    const lastId = () => (tv && tv.last && typeof tv.last.youtubeId === 'string' && YT_ID.test(tv.last.youtubeId) ? tv.last.youtubeId : null);
    const titleOfYoutube = (id) => { const e = (lists.history.link || []).concat(lists.queue.items).find((x) => x.kind === 'youtube' && String(x.value).indexOf(id) >= 0); return e ? entryLabel(e) : null; };
    function nowCard() {
      const last = lastId();
      return last
        ? { kicker: 'Last played', title: titleOfYoutube(last) || 'Video', text: 'Press Enter to play it again', image: 'https://i.ytimg.com/vi/' + last + '/hqdefault.jpg', progress: null, action: 'replay', youtubeId: last }
        : { kicker: 'Link', title: 'Play anything with a link', text: 'Paste a video link', image: null, progress: null, action: null };
    }
    const replay = () => { const c = nowCard(); if (c.action === 'replay') send({ cmd: 'play', kind: 'youtube', value: 'https://youtu.be/' + c.youtubeId }); else openInput(); };
    const firstApp = () => appDefs()[0] || null;
    const homeUp = () => lists.queue.items.slice(0, 3).map((e, i) => ({ id: 'up:' + i, zone: 'pl', i, e }));
    const homeHist = () => (lists.history.link || []).slice(0, 4).map((e, i) => ({ id: 'hh:' + i, zone: 'hi', i, e }));
    /** Everything the keyboard can reach on the home screen besides the sidebar, in reading order. */
    function contentSeq() {
      const seq = ['shelf'].concat(homeUp().map((r) => r.id), homeHist().map((r) => r.id), ['b:link']);
      if (firstApp()) seq.push('b:app');
      return seq;
    }
    function activateContent(id) {
      if (id === 'shelf') replay();
      else if (id === 'b:link') openInput();
      else if (id === 'b:app') { const d = firstApp(); if (d) activate(d.id); }
      else {
        const m = /^(up|hh):(\d+)$/.exec(id || '');
        if (!m) return;
        if (m[1] === 'up') { const r = homeUp().find((x) => x.i === Number(m[2])); if (r) send({ cmd: 'qplay', i: r.i + 1 }); }
        else { const r = homeHist().find((x) => x.i === Number(m[2])); if (r) playEntry(r.e); }
      }
    }
    /** Click on the sidebar while another screen is open: leave it and go there. */
    function navTo(id) {
      if (playing() || !navEnabled(id)) return;
      input = null; closeActive();
      if (id !== 'home') activate(id);
    }

    // 'gate' = a locked TV and this player has no control: only the PIN field is shown (even while the TV is off)
    const view = () => (gate.locked() ? 'gate' : !tv ? 'off' : input ? 'input' : activeInst() ? 'app' : playing() ? 'player' : 'home');
    const defaultFocus = () => (playing() ? 'play' : 'link');
    const sideVisible = () => { const v = view(); return !gate.locked() && (v === 'home' || v === 'input' || v === 'app'); };

    function osdItems() {
      const i = tv && tv.app ? addonInst(tv.app.id) : null;
      if (!i && tv && !tv.app) return (tv.queue ? OSD_QUEUE : OSD_LINK).slice();
      if (!i || typeof i.osdItems !== 'function') return OSD_BASE.slice();
      const list = safe(() => i.osdItems(OSD_BASE.slice(), tv), null);
      return Array.isArray(list) && list.includes('play') && list.every((x) => typeof x === 'string') ? list : OSD_BASE.slice();
    }
    const items = () => {
      const v = view();
      if (v === 'player') return osdItems();
      if (v === 'home') return navFocusable();
      return [];
    };

    function openInput() { input = { text: '', error: null }; inputFocus = 'field'; resetScroll('pl', 'hi'); }
    function addTyped() {
      const r = parseSource(input.text);
      if (r.error) { input.error = r.error; return; }
      send({ cmd: 'qadd', value: r.value });              // joins the playlist (starts it when nothing plays)
      input.text = ''; input.error = null;
    }
    function submit() {
      const r = parseSource(input.text);
      if (r.error) { input.error = r.error; return; }
      send(r);
    }
    function activate(id) {
      const v = view();
      if (v === 'home') {
        if (id === 'home') return;
        if (id === 'power') send({ cmd: 'power', on: false });
        else if (id === 'link') openInput();
        else if (id === 'settings') openSettings();
        else {
          const i = addonInst(id);
          if (i) { active = id; appFocus = 'field'; resetScroll('hi'); if (typeof i.open === 'function') safe(() => i.open(), null); }
        }
      } else if (v === 'player') {
        if (id === 'play') send({ cmd: tv.playing ? 'pause' : 'resume' });
        else if (id === 'rew') send({ cmd: 'seek', t: Math.max(0, Math.round(position() - 10)) });
        else if (id === 'fwd') send({ cmd: 'seek', t: Math.round(position() + 10) });
        else if (id === 'stop') send({ cmd: 'stop' });
        else if (id === 'qlist') openPanel();
        else if (id === 'qprev') send({ cmd: 'qprev' });
        else if (id === 'qnext') send({ cmd: 'qnext' });
        else if (id === 'qloop') send({ cmd: 'qloop', on: !lists.queue.repeatOn });
        else {
          const i = tv.app ? addonInst(tv.app.id) : null;
          if (i && typeof i.osd === 'function') safe(() => i.osd(id, tv), null);
        }
      }
    }
    function typeChar(text) {
      const clean = String(text).replace(/[\u0000-\u001f\u007f]/g, '');
      input.text = (input.text + clean).slice(0, MAX_TEXT);
      input.error = null;
    }

    return {
      setTv(state) {
        if (state && tv && state.revision < tv.revision) return;
        const before = tv && tv.view;
        tv = state ? { ...state } : null;
        receivedAt = clock();
        if (!tv) { input = null; panelOpen = false; closeActive(); focus = null; duration = 0; return; }
        // once the TV plays, any menu is done; a state update while PLAYING (another viewer paused) must not close
        // an overlay opened from the player (the voiceover list)
        if (tv.view === 'playing' && before !== 'playing') { input = null; closeActive(); }
        if (before !== tv.view) { focus = defaultFocus(); zone = 'nav'; cfocus = null; }
        if (tv.view !== 'playing' || tv.app) panelOpen = false;
      },
      setControl(on) {
        control = !!on; zone = 'nav'; cfocus = null; if (!on) panelOpen = false;
        input = null; closeActive();
        focus = control ? defaultFocus() : null;
        if (control) touch(); else { gate.clear(); lists = { queue: { items: [], repeatOn: false }, history: {} }; }   // private data goes away with the control session
      },
      /** Playlist + history of this TV from the server: { queue = { items, repeatOn }, history = { link = {...}, <app> = {...} } }. */
      setLists(l) {
        const q = l && l.queue && Array.isArray(l.queue.items) ? l.queue : { items: [] };
        const next = { queue: { items: q.items.filter(validEntry).slice(0, 30), repeatOn: q.repeatOn === true }, history: {} };
        const h = l && l.history && typeof l.history === 'object' ? l.history : {};
        for (const name of Object.keys(h)) if (/^[a-z][a-z0-9_]*$/.test(name) && Array.isArray(h[name])) next.history[name] = h[name].filter(validEntry).slice(0, 10);
        lists = next;
      },
      /** The private access status of THIS player for this TV ({ allowed, locked, settings, ... }) and the server's answer. */
      setAccess(status, answer) {
        gate.set(status, answer);
        if (gate.locked()) { input = null; closeActive(); zone = 'nav'; cfocus = null; }
        if (tv && control && view() === 'home' && zone === 'nav' && !items().includes(focus)) focus = defaultFocus();
      },
      setMeta(meta) {
        duration = Number(meta && meta.duration) > 0 ? Number(meta.duration) : 0;
        if (meta && typeof meta.title === 'string' && meta.title && typeof meta.id === 'string') {
          ytMeta = { id: meta.id, title: text(meta.title, 120) };
          if (control && !sentTitles.has(meta.id) && untitled().includes(meta.id)) { sentTitles.add(meta.id); send({ cmd: 'titles', items: [{ id: meta.id, title: ytMeta.title }] }); }
        }
      },
      /** Ids of the online videos in the playlist / history that have no title yet. */
      untitled,
      /** Tell the server titles this screen looked up ({ id, title }), once per id. */
      sendTitles(items) {
        const out = (Array.isArray(items) ? items : []).filter((x) => x && typeof x.id === 'string' && typeof x.title === 'string' && x.title && !sentTitles.has(x.id)).slice(0, 10);
        out.forEach((x) => sentTitles.add(x.id));
        if (control && out.length) send({ cmd: 'titles', items: out.map((x) => ({ id: x.id, title: text(x.title, 120) })) });
      },
      /** The addon instance of an app id (created on first use), or null. tv.js uses it to resolve streams. */
      addon: (id) => addonInst(id),
      /** The player reached the end of the video (revision = the TV state it was playing). */
      ended(rev) {
        if (!tv || tv.revision !== rev || !playing()) return;
        const i = tv.app ? addonInst(tv.app.id) : null;
        if (i && typeof i.ended === 'function' && safe(() => i.ended(tv, rev), false)) return;
        send({ cmd: 'ended', rev });
      },
      /** Mouse moved (anywhere): wakes the cursor. */
      activity() { if (control && tv) touch(); },
      key(k) {
        if (!control) return;
        touch();
        const v = view();
        if (v === 'off') return;
        if (v === 'gate') { gate.gate.key(k); return; }
        if (v === 'player' && panelOpen) { panelKey(k); return; }
        if (v === 'app') {
          const i = activeInst();
          const rows = appInputRows();                       // history rows under an addon's input screen
          if (rows.length) {
            if (!rows.some((r) => r.id === appFocus)) appFocus = 'field';
            const at = rows.findIndex((r) => r.id === appFocus);
            if (appFocus === 'field') { if (k === 'ArrowDown') { appFocus = rows[0].id; return; } }
            else if (k === 'ArrowDown') { appFocus = rows[Math.min(rows.length - 1, at + 1)].id; return; }
            else if (k === 'ArrowUp') { appFocus = at > 0 ? rows[at - 1].id : 'field'; return; }
            else if (k === 'Enter' || k === ' ') { playEntry(rows[at].e); return; }
            else if (k === 'Backspace') { appFocus = 'field'; return; }
            else if (k !== 'Escape') appFocus = 'field';       // typing goes back to the field
          }
          if (i && typeof i.key === 'function') safe(() => i.key(k), null);
          return;
        }
        if (k === ' ' && (v !== 'input' || inputFocus !== 'field')) k = 'Enter';     // Space confirms like Enter everywhere except a text field
        if (v === 'input') {
          const rows = linkRows();
          if (inputFocus !== 'field' && !rows.some((r) => r.id === inputFocus)) inputFocus = 'field';
          if (inputFocus === 'field') {
            if (k === 'Escape') input = null;
            else if (k === 'Enter') submit();
            else if (k === 'Tab') addTyped();
            else if (k === 'ArrowDown') { if (rows.length) inputFocus = rows[0].id; }
            else if (k === 'Backspace') { if (input.text) { input.text = input.text.slice(0, -1); input.error = null; } else input = null; }
            else if (k.length === 1) typeChar(k);
          } else {
            const at = rows.findIndex((r) => r.id === inputFocus);
            if (k === 'ArrowDown') inputFocus = rows[Math.min(rows.length - 1, at + 1)].id;
            else if (k === 'ArrowUp') inputFocus = at > 0 ? rows[at - 1].id : 'field';
            else if (k === 'Enter') activateRow(rows[at]);
            else if (k === 'Delete') removeRow(rows[at]);
            else if (k === 'Tab') { if (rows[at].zone === 'hi') addEntry(rows[at].e); }
            else if (k === 'Escape') input = null;
            else if (k === 'Backspace') inputFocus = 'field';
            else if (k.length === 1) { inputFocus = 'field'; typeChar(k); }
          }
          return;
        }
        if (k === 'Escape' || k === 'Backspace') { send({ cmd: 'exit' }); return; }
        const list = items();
        if (v === 'home') {
          const seq = contentSeq();
          if (zone === 'content') {
            if (!seq.includes(cfocus)) cfocus = seq[0];
            const at = seq.indexOf(cfocus);
            if (k === 'Enter') activateContent(cfocus);
            else if (k === 'ArrowRight' || k === 'ArrowDown') cfocus = seq[Math.min(seq.length - 1, at + 1)];
            else if (k === 'ArrowLeft' || k === 'ArrowUp') { if (at > 0) cfocus = seq[at - 1]; else zone = 'nav'; }
            return;
          }
          const i = Math.max(0, list.indexOf(focus));
          if (k === 'ArrowDown') focus = list[(i + 1) % list.length];
          else if (k === 'ArrowUp') focus = list[(i - 1 + list.length) % list.length];
          else if (k === 'ArrowRight') { zone = 'content'; cfocus = seq[0]; }
          else if (k === 'Enter') activate(list.includes(focus) ? focus : list[0]);
          return;
        }
        const i = Math.max(0, list.indexOf(focus));
        if (k === 'ArrowRight') focus = list[(i + 1) % list.length];
        else if (k === 'ArrowLeft') focus = list[(i - 1 + list.length) % list.length];
        else if (k === 'Enter') activate(list.includes(focus) ? focus : list[0]);
        else if (v === 'player' && (k === 'ArrowUp' || k === 'ArrowDown')) {
          send({ cmd: 'volume', v: clamp(round2((tv.volume || 0) + (k === 'ArrowUp' ? 0.05 : -0.05)), 0, 1) });
        }
      },
      // mouse wheel: over a playlist / history list it scrolls that list; elsewhere in the player it is the volume (5 % a notch, like Up/Down).
      // `zone` = which list the pointer is over, told by the page: 'pn' (the playlist panel), 'pl' / 'hi' (the lists under an input), or ''.
      wheel(dir, zone) {
        if (!control || !tv) return;
        const v = view();
        if (v === 'player' && panelOpen && zone === 'pn') {
          if (panelTab === 'hi') scrollList('pn:hi', dir, panelRows().length, SIZE.panelGrid, 2);
          else scrollList('pn:pl', dir, panelRows().length, SIZE.panelList, 1);
          return;
        }
        if (v === 'input') {
          if (zone === 'pl') scrollList('pl', dir, lists.queue.items.length, SIZE.input, 1);
          else if (zone === 'hi') scrollList('hi', dir, (lists.history.link || []).length, SIZE.input, 1);
          return;
        }
        if (v === 'app') { if (zone === 'hi') scrollList('hi', dir, appInputRows().length, SIZE.input, 1); return; }
        if (v !== 'player') return;
        send({ cmd: 'volume', v: clamp(round2((tv.volume || 0) + (dir > 0 ? 0.05 : -0.05)), 0, 1) });
      },
      paste(text) {
        if (!control) return;
        const v = view();
        if (v === 'off') return;
        if (v === 'gate') { touch(); gate.gate.paste(String(text)); return; }
        if (v === 'player' && panelOpen) { touch(); panelFocus = 'field'; panelType(text); return; }
        if (v === 'input') { touch(); inputFocus = 'field'; typeChar(text); }
        else if (v === 'app') { const i = activeInst(); if (i && typeof i.paste === 'function') { touch(); appFocus = 'field'; safe(() => i.paste(String(text)), null); } }
      },
      hover(action) {
        if (!control) return;
        touch();
        const a = String(action || '');
        if (view() === 'off') return;
        if (view() === 'gate') { gate.gate.hover(a); return; }
        if (view() === 'player' && panelOpen) { if (/^(pl|hi):\d+$/.test(a) && panelRows().some((r) => r.id === a)) panelFocus = a; return; }
        if (view() === 'input' && /^(pl|hi):\d+$/.test(a)) { if (linkRows().some((r) => r.id === a)) inputFocus = a; return; }
        if (view() === 'app') {
          if (/^hi:\d+$/.test(a) && appInputRows().some((r) => r.id === a)) { appFocus = a; return; }
          const i = activeInst(); if (i && typeof i.hover === 'function') safe(() => i.hover(a), null); return;
        }
        if (view() === 'home' && (a === 'shelf' || /^(up|hh):\d+$/.test(a) || a === 'b:link' || a === 'b:app')) { if (contentSeq().includes(a)) { zone = 'content'; cfocus = a; } return; }
        const id = a.replace(/^(tile|osd):/, '');
        if (items().includes(id)) { focus = id; zone = 'nav'; }
      },
      click(action, data) {
        if (!control) return;
        touch();
        const v = view();
        const a = String(action || '');
        if (v === 'off') return;
        if (v === 'gate') { gate.gate.click(a, data); return; }
        if (a.startsWith('tile:') && (v === 'input' || v === 'app') && sideVisible()) { navTo(a.slice(5)); return; }
        if (v === 'app') {
          const m = /^hi:(\d+)$/.exec(a), rows = m ? appInputRows() : [];
          if (m && rows[Number(m[1])]) { playEntry(rows[Number(m[1])].e); return; }
          const i = activeInst(); if (i && typeof i.click === 'function') safe(() => i.click(a, data), null); return;
        }
        if (v === 'player' && panelOpen && panelClick(a)) return;
        if (v === 'input') {
          const m = /^(pl|plrm|hi|hadd):(\d+)$/.exec(a);
          if (m) {
            const n = Number(m[2]);
            const row = linkRows().find((r) => r.zone === (m[1] === 'pl' || m[1] === 'plrm' ? 'pl' : 'hi') && r.i === n);
            if (!row) return;
            if (m[1] === 'plrm') removeRow(row); else if (m[1] === 'hadd') addEntry(row.e); else activateRow(row);
            return;
          }
          if (a === 'add') { addTyped(); return; }
          if (a === 'plclear') { send({ cmd: 'qclear' }); return; }
        }
        if (a === 'back') { if (v === 'input') input = null; return; }
        if (v === 'home' && (a === 'shelf' || /^(up|hh):\d+$/.test(a) || a === 'b:link' || a === 'b:app')) { if (contentSeq().includes(a)) { zone = 'content'; cfocus = a; activateContent(a); } return; }
        if (a === 'submit') { if (v === 'input') submit(); return; }
        if (a.startsWith('tile:') && v === 'home') { const id = a.slice(5); if (navEnabled(id)) { focus = id === 'home' ? focus : id; zone = 'nav'; activate(id); } return; }
        if (a.startsWith('osd:') && v === 'player') { const id = a.slice(4); if (osdItems().includes(id)) { focus = id; activate(id); } return; }
        if (a === 'seek' && v === 'player' && duration > 0) {
          send({ cmd: 'seek', t: Math.round(clamp(Number(data && data.fraction) || 0, 0, 1) * duration) });
        } else if (a === 'vol' && v === 'player') {
          send({ cmd: 'volume', v: round2(clamp(Number(data && data.fraction) || 0, 0, 1)) });
        }
      },
      model() {
        const v = view();
        const idle = clock() - lastInput >= CURSOR_HIDE_MS;
        const m = { view: v, cursor: control && !(v === 'player' && idle), focus: null, control, screen: null, osd: null, panel: null, nav: null, home: null,
          input: input ? { icon: LINK.icon, label: LINK.label, sub: 'Play any video link, or add it to the playlist.', text: input.text, error: input.error, add: true, lists: listsModel(linkRows(), inputFocus, true) } : null };
        if (v === 'home') {
          m.focus = control ? (zone === 'content' ? cfocus : focus) : null;
          const card = nowCard(), up = homeUp(), hist = homeHist(), cf = control && zone === 'content' ? cfocus : null;
          m.home = {
            title: 'Home',
            now: Object.assign({}, card, { focus: cf === 'shelf' }),
            up: { title: 'Up next', total: Math.max(0, lists.queue.items.length - 3), empty: up.length ? '' : 'Your playlist is empty. Add links in Link.', items: up.map((r) => Object.assign(fmtRow(r, cf), { id: r.id })) },
            hist: { title: 'History', items: hist.map((r) => Object.assign(fmtRow(r, cf), { id: r.id })) },
            acts: [{ id: 'b:link', label: 'Play a link', icon: 'link', primary: true, focus: cf === 'b:link' }].concat(firstApp() ? [{ id: 'b:app', app: firstApp().id, label: firstApp().label || firstApp().id, icon: firstApp().icon || '', focus: cf === 'b:app' }] : []),
          };
        }
        if (sideVisible() && tv) {
          const curId = v === 'home' ? 'home' : v === 'input' ? 'link' : (active || 'home');
          const navFocus = control && v === 'home' && zone === 'nav' ? focus : null;
          m.nav = { visible: true, mini: v !== 'home', focus: navFocus, items: navList().map((t) => (t.id === 'grow' ? t : Object.assign({}, t, { cur: t.id === curId, enabled: navEnabled(t.id) }))) };
        }
        if (v === 'gate') { m.view = 'app'; m.screen = gate.gate.screen(); m.focus = null; m.nav = null; }
        if (v === 'app') {
          const i = activeInst();
          m.screen = i && typeof i.screen === 'function' ? safe(() => i.screen(), null) : null;
          if (m.screen && m.screen.type === 'input') {
            const rows = appInputRows();
            if (rows.length) m.screen = Object.assign({}, m.screen, { lists: listsModel(rows, rows.some((r) => r.id === appFocus) ? appFocus : null, false) });
          }
        }
        if (v === 'player') {
          if (panelOpen) m.panel = panelModel();
          const list = osdItems();
          const i = tv.app ? addonInst(tv.app.id) : null;
          const def = i ? defs().find((d) => d.id === tv.app.id) : null;
          m.focus = control ? (list.includes(focus) ? focus : 'play') : null;
          m.osd = {
            visible: control,                                  // stays on while somebody controls the TV (it also keeps clicks off the video behind)
            playing: !!tv.playing, pos: position(), duration, volume: tv.volume || 0,
            title: i && typeof i.title === 'function' ? String(safe(() => i.title(tv), '') || '') : currentTitle(),
            sub: tv.app ? '' : (tv.queue ? 'Playlist ' + tv.queue.index + ' of ' + tv.queue.count : (tv.youtubeId ? 'Video' : '')),
            loop: lists.queue.repeatOn,
            items: list, icons: (def && def.osdIcons) || {},
          };
        }
        return m;
      },
    };
  }

  return { createApp, parseSource, OSD_BASE };
});
