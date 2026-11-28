// Draws TVApp's model() into the screen page. Structure is built once (and again only when a list of things changes);
// render() otherwise toggles classes/text so hover state and CSS transitions survive.
// User/network text only ever goes through textContent. Addon icons are SVG strings from the addon's own script.
(function (root, factory) {
  if (typeof module === 'object' && module.exports) module.exports = factory(require('./tvapp.js'));
  else root.TVRender = factory(root.TVApp);
})(typeof window === 'undefined' ? globalThis : window, function (TVApp) {
  'use strict';

  // Lucide icons (24x24, stroke). Constants only: never built from user input.
  const svg = (inner) => '<svg viewBox="0 0 24 24" aria-hidden="true">' + inner + '</svg>';
  const ICONS = {
    home: svg('<path d="m17 2-5 5-5-5"/><rect width="20" height="15" x="2" y="7" rx="2"/>'),
    link: svg('<path d="M10 13a5 5 0 0 0 7.54.54l3-3a5 5 0 0 0-7.07-7.07l-1.72 1.71"/><path d="M14 11a5 5 0 0 0-7.54-.54l-3 3a5 5 0 0 0 7.07 7.07l1.71-1.71"/>'),
    playlist: svg('<path d="M21 5H3"/><path d="M10 12H3"/><path d="M10 19H3"/><path d="M15 12.003a1 1 0 0 1 1.517-.859l4.997 2.997a1 1 0 0 1 0 1.718l-4.997 2.997a1 1 0 0 1-1.517-.86z"/>'),
    history: svg('<path d="M3 12a9 9 0 1 0 9-9 9.75 9.75 0 0 0-6.74 2.74L3 8"/><path d="M3 3v5h5"/><path d="M12 7v5l4 2"/>'),
    power: svg('<path d="M18.36 6.64a9 9 0 1 1-12.73 0"/><line x1="12" x2="12" y1="2" y2="12"/>'),
    play: svg('<polygon points="6 3 20 12 6 21 6 3"/>'),
    pause: svg('<rect x="14" y="4" width="4" height="16" rx="1"/><rect x="6" y="4" width="4" height="16" rx="1"/>'),
    rew: svg('<path d="M12 6a2 2 0 0 0-3.414-1.414l-6 6a2 2 0 0 0 0 2.828l6 6A2 2 0 0 0 12 18z"/><path d="M22 6a2 2 0 0 0-3.414-1.414l-6 6a2 2 0 0 0 0 2.828l6 6A2 2 0 0 0 22 18z"/>'),
    fwd: svg('<path d="M12 6a2 2 0 0 1 3.414-1.414l6 6a2 2 0 0 1 0 2.828l-6 6A2 2 0 0 1 12 18z"/><path d="M2 6a2 2 0 0 1 3.414-1.414l6 6a2 2 0 0 1 0 2.828l-6 6A2 2 0 0 1 2 18z"/>'),
    stop: svg('<rect width="18" height="18" x="3" y="3" rx="2"/>'),
    vol: svg('<polygon points="11 5 6 9 2 9 2 15 6 15 11 19 11 5"/><path d="M15.54 8.46a5 5 0 0 1 0 7.07"/><path d="M19.07 4.93a10 10 0 0 1 0 14.14"/>'),
    settings: svg('<path d="M12.22 2h-.44a2 2 0 0 0-2 2v.18a2 2 0 0 1-1 1.73l-.43.25a2 2 0 0 1-2 0l-.15-.08a2 2 0 0 0-2.73.73l-.22.38a2 2 0 0 0 .73 2.73l.15.1a2 2 0 0 1 1 1.72v.51a2 2 0 0 1-1 1.74l-.15.09a2 2 0 0 0-.73 2.73l.22.38a2 2 0 0 0 2.73.73l.15-.08a2 2 0 0 1 2 0l.43.25a2 2 0 0 1 1 1.73V20a2 2 0 0 0 2 2h.44a2 2 0 0 0 2-2v-.18a2 2 0 0 1 1-1.73l.43-.25a2 2 0 0 1 2 0l.15.08a2 2 0 0 0 2.73-.73l.22-.39a2 2 0 0 0-.73-2.73l-.15-.08a2 2 0 0 1-1-1.74v-.5a2 2 0 0 1 1-1.74l.15-.09a2 2 0 0 0 .73-2.73l-.22-.38a2 2 0 0 0-2.73-.73l-.15.08a2 2 0 0 1-2 0l-.43-.25a2 2 0 0 1-1-1.73V4a2 2 0 0 0-2-2z"/><circle cx="12" cy="12" r="3"/>'),
    lock: svg('<rect width="18" height="11" x="3" y="11" rx="2" ry="2"/><path d="M7 11V7a5 5 0 0 1 10 0v4"/>'),
    arrow: svg('<path d="M5 12h14"/><path d="m12 5 7 7-7 7"/>'),
    plus: svg('<path d="M11 12H3"/><path d="M16 6H3"/><path d="M16 18H3"/><path d="M18 9v6"/><path d="M21 12h-6"/>'),
    x: svg('<path d="M18 6 6 18"/><path d="m6 6 12 12"/>'),
    qprev: svg('<path d="M17.971 4.285A2 2 0 0 1 21 6v12a2 2 0 0 1-3.029 1.715l-9.997-5.998a2 2 0 0 1-.003-3.432z"/><path d="M3 20V4"/>'),
    qnext: svg('<path d="M21 4v16"/><path d="M6.029 4.285A2 2 0 0 0 3 6v12a2 2 0 0 0 3.029 1.715l9.997-5.998a2 2 0 0 0 .003-3.432z"/>'),
    qloop: svg('<path d="m17 2 4 4-4 4"/><path d="M3 11v-1a4 4 0 0 1 4-4h14"/><path d="m7 22-4-4 4-4"/><path d="M21 13v1a4 4 0 0 1-4 4H3"/>'),
    qlist: svg('<path d="M21 5H3"/><path d="M10 12H3"/><path d="M10 19H3"/><path d="M15 12.003a1 1 0 0 1 1.517-.859l4.997 2.997a1 1 0 0 1 0 1.718l-4.997 2.997a1 1 0 0 1-1.517-.86z"/>'),
    up: svg('<path d="m18 15-6-6-6 6"/>'),
    down: svg('<path d="m6 9 6 6 6-6"/>'),
    chev: svg('<path d="m9 18 6-6-6-6"/>'),
    trash: svg('<path d="M3 6h18"/><path d="M19 6v14a2 2 0 0 1-2 2H7a2 2 0 0 1-2-2V6"/><path d="M8 6V4a2 2 0 0 1 2-2h4a2 2 0 0 1 2 2v2"/>'),
    back: svg('<path d="m12 19-7-7 7-7"/><path d="M19 12H5"/>'),
  };

  function formatTime(s) {
    s = Number(s);
    if (!Number.isFinite(s) || s < 0) s = 0;
    s = Math.floor(s);
    const h = Math.floor(s / 3600), m = Math.floor((s % 3600) / 60), sec = s % 60;
    const pad = (n) => String(n).padStart(2, '0');
    return h ? h + ':' + pad(m) + ':' + pad(sec) : m + ':' + pad(sec);
  }

  const DEFAULT_HINT = 'Type or paste (Ctrl+V) \u00b7 Enter to play \u00b7 Tab to add to the playlist \u00b7 Esc to go back';
  // the only image hosts a row, card or poster may load (everything else gets a placeholder)
  const THUMB = /^https:\/\/i\.ytimg\.com\/vi\/[\w-]{11}\/[a-z0-9]+\.jpg$/;
  const POSTER = /^https:\/\/(?:i\.ytimg\.com\/vi\/[\w-]{11}\/[a-z0-9]+\.jpg|st\.kp\.yandex\.net\/images\/film_big\/\d{1,9}\.jpg)$/;

  function createRenderer(doc) {
    const $ = (id) => doc.getElementById(id);
    const tr = (s) => (typeof TVLocale !== 'undefined' ? TVLocale.t(String(s)) : String(s));   // translated; English when no locale is loaded
    const clear = (el) => { el.innerHTML = ''; if (Array.isArray(el.children)) el.children.length = 0; };
    const buttons = {};          // osd button per id, created on first use
    let osdKey = '', playIcon = null;

    // icon = a key of ICONS or an addon's own <svg> string
    const iconHtml = (icon) => (typeof icon === 'string' && Object.prototype.hasOwnProperty.call(ICONS, icon) ? ICONS[icon] : '') || (typeof icon === 'string' && /^\s*<svg[\s>]/.test(icon) ? icon : '');
    const mkEl = (tag, cls, txt) => { const e = doc.createElement(tag); if (cls) e.className = cls; if (txt != null) e.textContent = txt; return e; };

    // ---------- thumbnails ----------
    function thumbEl(it, cls) {
      const t = mkEl('div', cls ? 'th ' + cls : 'th');
      if (typeof it.thumb === 'string' && THUMB.test(it.thumb)) { const img = doc.createElement('img'); img.alt = ''; img.src = it.thumb; t.appendChild(img); }
      else t.innerHTML = ICONS.play;                               // no thumbnail (direct file, addon): a placeholder
      return t;
    }

    // ---------- sidebar ----------
    let navKey = '', navEls = [];
    function renderNav(nav) {
      const side = $('side');
      side.hidden = !nav || !nav.visible;
      if (!nav || !nav.visible) return;
      side.classList.toggle('mini', !!nav.mini);
      const key = nav.items.map((i) => i.id + '|' + i.label + '|' + (typeof i.icon === 'string' ? i.icon.length : 0)).join(',');
      if (key !== navKey) {
        navKey = key; navEls = []; clear(side);
        for (const it of nav.items) {
          if (it.id === 'grow') { side.appendChild(mkEl('div', 'grow')); continue; }
          const b = doc.createElement('button'); b.className = 'it'; b.dataset.action = 'tile:' + it.id; b.title = tr(it.label);
          b.innerHTML = iconHtml(it.icon);                         // constants / the addon's own svg
          b.appendChild(mkEl('span', '', tr(it.label)));
          side.appendChild(b); navEls.push({ id: it.id, el: b });
        }
      }
      for (const n of navEls) {
        const it = nav.items.find((x) => x.id === n.id) || {};
        n.el.classList.toggle('on', nav.focus === n.id); n.el.classList.toggle('cur', !!it.cur && nav.focus !== n.id); n.el.classList.toggle('off', it.enabled === false);
      }
    }

    // ---------- Home ----------
    function renderHome(h, navFocus) {
      $('homeTitle').textContent = tr(h.title || 'Home');
      const n = h.now || {};
      $('shelfKicker').textContent = tr(n.kicker || '');
      $('shelfTitle').textContent = tr(n.title || '');
      $('shelfText').textContent = tr(n.text || '');
      const img = $('shelfImg');
      if (n.image && THUMB.test(n.image)) { if (img.src !== n.image) img.src = n.image; img.hidden = false; } else { img.hidden = true; }
      $('shelf').classList.toggle('focus', !!n.focus);
      const has = typeof n.progress === 'number';
      $('shelfProgress').hidden = !has;
      $('shelfProgressFill').style.width = has ? Math.round(n.progress * 100) + '%' : '0%';
      // up next
      const u = h.up || { items: [] };
      $('upTitle').textContent = tr(u.title || 'Up next'); $('upCount').textContent = u.total ? tr(u.total + ' more') : '';
      renderHomeList('upRows', 'up', u.items, u.empty ? tr(u.empty) : '');
      // history
      const hi = h.hist || { items: [] };
      $('hhBox').hidden = !hi.items.length;
      $('hhTitle').textContent = tr(hi.title || 'History');
      renderHomeCards(hi.items);
      // actions
      const acts = h.acts || [];
      const a1 = acts.find((a) => a.id === 'b:link'), a2 = acts.find((a) => a.id === 'b:app');
      $('actLink').hidden = !a1; $('actApp').hidden = !a2;
      if (a1) { $('actLink').innerHTML = iconHtml(a1.icon); $('actLink').appendChild(mkEl('span', '', tr(a1.label))); $('actLink').classList.toggle('focus', !!a1.focus); }
      if (a2) { $('actApp').innerHTML = iconHtml(a2.icon); $('actApp').dataset.action = 'b:' + a2.app; $('actApp').appendChild(mkEl('span', '', tr(a2.label))); $('actApp').classList.toggle('focus', !!a2.focus); }
    }
    const homeKeys = {};
    let upEls = [], hhEls = [];
    function renderHomeList(boxId, prefix, items, emptyText) {
      const box = $(boxId);
      const key = JSON.stringify([items.map((i) => [i.id, i.label, i.sub, i.thumb]), emptyText]);
      if (homeKeys[boxId] !== key) {
        homeKeys[boxId] = key; clear(box); upEls = [];
        if (!items.length && emptyText) box.appendChild(mkEl('div', 'empty', emptyText));
        for (const it of items) {
          const b = doc.createElement('button'); b.className = 'li'; b.dataset.action = it.id;
          b.appendChild(thumbEl(it));
          const tx = mkEl('div', 'tx'); tx.appendChild(mkEl('div', 'a', tr(it.label))); tx.appendChild(mkEl('div', 'b', tr(it.sub || ''))); b.appendChild(tx);
          box.appendChild(b); upEls.push({ id: it.id, el: b });
        }
      }
      for (const r of upEls) r.el.classList.toggle('focus', !!(items.find((i) => i.id === r.id) || {}).focus);
    }
    function renderHomeCards(items) {
      const box = $('hhRows');
      const key = JSON.stringify(items.map((i) => [i.id, i.label, i.thumb]));
      if (homeKeys.hh !== key) {
        homeKeys.hh = key; clear(box); hhEls = [];
        for (const it of items) {
          const b = doc.createElement('button'); b.className = 'hc'; b.dataset.action = it.id;
          b.appendChild(thumbEl(it)); b.appendChild(mkEl('div', 'n', tr(it.label)));
          box.appendChild(b); hhEls.push({ id: it.id, el: b });
        }
      }
      for (const r of hhEls) r.el.classList.toggle('focus', !!(items.find((i) => i.id === r.id) || {}).focus);
    }

    // ---------- OSD (player) ----------
    function osdButton(id, icons) {
      let b = buttons[id];
      if (!b) {
        b = doc.createElement('button');
        b.className = 'obtn' + (id === 'play' ? ' play' : '');
        b.dataset.action = 'osd:' + id;
        b.title = tr(id);
        b.innerHTML = iconHtml(id === 'play' ? 'pause' : (Object.prototype.hasOwnProperty.call(ICONS, id) ? id : (icons && icons[id])));
        buttons[id] = b;
      }
      return b;
    }
    function buildOsd(items, icons) {
      const key = items.join(',');
      if (key === osdKey) return;
      osdKey = key;
      const box = $('osdBtns');
      box.innerHTML = ''; if (Array.isArray(box.children)) box.children.length = 0;
      for (const id of items) box.appendChild(osdButton(id, icons));
      playIcon = null;
    }

    $('volIcon').innerHTML = ICONS.vol;
    if ($('plClose')) { $('plClose').innerHTML = ICONS.x; $('plClose').title = tr('Close'); $('pnLoop').innerHTML = ICONS.qloop; $('pnLoop').title = tr('Repeat'); $('pnClear').innerHTML = ICONS.trash; $('pnClear').title = tr('Clear'); $('pnAdd').innerHTML = ICONS.plus; $('pnAdd').title = tr('Add to playlist'); $('pnGo').innerHTML = ICONS.arrow; $('pnGo').title = tr('Play'); }
    if ($('plLoop')) { $('plLoop').innerHTML = ICONS.qloop; $('plLoop').title = tr('Repeat'); }
    for (const id of ['backBtn', 'gridBack', 'formBack']) if ($(id)) $(id).innerHTML = ICONS.back + '<span>' + tr('Back') + '</span>';
    $('pagePrev').innerHTML = ICONS.back;
    $('pageNext').innerHTML = ICONS.back;   // rotated by CSS

    // ---------- list screen (addons, job picker) ----------
    let gridKey = null, gridItems = [];
    function renderGrid(sr) {
      const status = sr.status || '';
      $('gridTitle').textContent = sr.title || '';
      $('gridSub').textContent = sr.subtitle || '';
      $('gridStatus').textContent = status;
      $('gridStatus').classList.toggle('error', !!sr.error);
      const poster = typeof sr.image === 'string' && POSTER.test(sr.image) ? sr.image : null;
      $('gridPoster').hidden = !poster;
      if (poster && $('gridPosterImg').src !== poster) $('gridPosterImg').src = poster;
      if (poster && !$('gridPosterImg').onerror) $('gridPosterImg').onerror = () => { $('gridPoster').hidden = true; };      // a poster that does not load: no broken image
      $('gridList').classList.toggle('withposter', !!poster);
      const items = Array.isArray(sr.items) ? sr.items : [];
      const cols = sr.cols > 0 ? sr.cols : 3, size = sr.pageSize > 0 ? sr.pageSize : 9, offset = sr.offset > 0 ? sr.offset : 0;
      const list = items.slice(offset, offset + size);
      const flowCol = sr.flow === 'column' && sr.rows > 0, rows = flowCol ? sr.rows : 0;
      const key = [sr.stage, offset, items.length, cols, rows, sr.title].join('|');
      if (key !== gridKey) {
        gridKey = key;
        clear($('gridList'));
        gridItems = [];
        $('gridList').style.setProperty('--cols', String(cols)); $('gridList').style.setProperty('--rows', String(rows || 1));
        $('gridList').classList.toggle('flowcol', flowCol);
        list.forEach((it, i) => {
          const b = doc.createElement('button');
          b.className = 'item';
          b.dataset.action = 'item:' + (offset + i);
          const l = mkEl('div', 'lbl', String(it.label)); const sub = mkEl('div', 'sub', String(it.sub || ''));
          b.appendChild(l); b.appendChild(sub);
          $('gridList').appendChild(b);
          gridItems.push({ idx: offset + i, el: b });
        });
      }
      for (const g of gridItems) g.el.classList.toggle('focus', g.idx === sr.focus);
      const paged = items.length > size;
      $('gridPager').hidden = !paged;
      if (paged) $('pageText').textContent = (Math.floor(offset / size) + 1) + ' / ' + Math.ceil(items.length / size);
    }

    // ---------- Settings form: groups of rows and sliders ----------
    let formKey = '', formEls = [];
    function renderForm(sr) {
      $('formTitle').textContent = tr(sr.title || '');
      $('formSub').textContent = tr(sr.subtitle || '');
      const note = $('formNote'); note.textContent = tr(sr.note || ''); note.classList.toggle('err', !!sr.noteError);
      const groups = Array.isArray(sr.groups) ? sr.groups : [];
      const key = JSON.stringify([sr.stage, groups.map((g) => [g.label, g.note, g.items.map((i) => [i.id, i.kind, i.label, i.value, i.pos, i.min, i.max, i.chev])])]);
      if (key !== formKey) {
        formKey = key; formEls = []; clear($('formGroups'));
        for (const g of groups) {
          const gb = mkEl('div', 'group');
          if (g.label) gb.appendChild(mkEl('div', 'cap', tr(g.label)));
          const grp = mkEl('div', 'grp');
          for (const it of g.items) {
            if (it.kind === 'slider') {
              const b = doc.createElement('div'); b.className = 'sl'; b.dataset.action = 'item:' + it.index;
              const h = mkEl('div', 'h'); h.appendChild(mkEl('span', '', tr(it.label))); h.appendChild(mkEl('span', '', tr(it.value)));
              const trk = mkEl('div', 'tr'); trk.dataset.action = 'slider:' + it.id; const fill = mkEl('i'); fill.style.width = Math.round(it.pos * 100) + '%'; const knob = mkEl('b'); knob.style.left = Math.round(it.pos * 100) + '%';
              trk.appendChild(fill); trk.appendChild(knob);
              const m = mkEl('div', 'm'); m.appendChild(mkEl('span', '', tr(it.min))); m.appendChild(mkEl('span', '', tr(it.max)));
              b.appendChild(h); b.appendChild(trk); b.appendChild(m); grp.appendChild(b); formEls.push({ index: it.index, el: b });
            } else {
              const b = doc.createElement('button'); b.className = it.kind === 'button' ? 'gr center' : 'gr'; b.dataset.action = 'item:' + it.index;
              b.appendChild(mkEl('span', 'gl', tr(it.label)));
              if (it.kind !== 'button' && (it.value || it.chev)) { const v = mkEl('span', 'gv', tr(it.value || '')); if (it.chev) v.insertAdjacentHTML ? v.insertAdjacentHTML('beforeend', ICONS.chev) : (v.innerHTML += ICONS.chev); b.appendChild(v); }
              grp.appendChild(b); formEls.push({ index: it.index, el: b });
            }
          }
          gb.appendChild(grp);
          if (g.note) gb.appendChild(mkEl('div', 'gnote', tr(g.note)));
          $('formGroups').appendChild(gb);
        }
      }
      for (const f of formEls) f.el.classList.toggle('on', f.index === sr.focus);
    }

    // ---------- playlist + history under the input ----------
    let listsKey = '', listRows = [];
    function buildRows(box, items, prefix) {
      clear(box);
      for (const it of items) {
        const row = mkEl('div', 'row');
        const main = doc.createElement('button'); main.className = 'main'; main.dataset.action = prefix + ':' + it.index;
        const tx = mkEl('div', 'tx'); tx.appendChild(mkEl('div', 'rl', tr(it.label))); tx.appendChild(mkEl('div', 'rs', tr(it.sub || '')));
        main.appendChild(thumbEl(it)); main.appendChild(tx); row.appendChild(main);
        if (it.add || it.remove) {
          const b = mkEl('button', 'mini'); b.dataset.action = (it.remove ? 'plrm:' : 'hadd:') + it.index;
          b.title = tr(it.remove ? 'Remove' : 'Add to playlist');
          b.innerHTML = it.remove ? ICONS.x : ICONS.plus; row.appendChild(b);
        }
        box.appendChild(row);
        listRows.push({ id: it.id, el: row, now: it.now });
      }
    }
    /** A thin scrollbar next to a list: shown only when the list is longer than the window. */
    function setScrollbar(id, rowsEl, info) {
      const sb = $(id), th = $(id + 'Thumb');
      const on = !!info && info.total > info.size && info.size > 0;
      sb.hidden = !on;
      if (!on) return;
      sb.style.top = (rowsEl.offsetTop || 0) + 'px'; sb.style.height = (rowsEl.offsetHeight || 0) + 'px';
      th.style.top = (info.offset / info.total * 100).toFixed(2) + '%'; th.style.height = (info.size / info.total * 100).toFixed(2) + '%';
    }
    function renderLists(lists) {
      const has = !!lists && ((lists.queue && lists.queue.items.length) || (lists.history && lists.history.items.length));
      $('inputLists').hidden = !has;
      if (!has) { listsKey = ''; return; }
      const q = lists.queue, h = lists.history;
      $('plCol').hidden = !(q && q.items.length); $('hiCol').hidden = !(h && h.items.length);
      const key = JSON.stringify([q && q.items.map((i) => [i.id, i.label, i.sub, i.thumb, i.now]), h && h.items.map((i) => [i.id, i.label, i.sub, i.thumb]), q && q.total, h && h.total]);
      if (key !== listsKey) {
        listsKey = key; listRows = [];
        $('plTitle').textContent = q ? tr(q.title) + ' \u00b7 ' + (q.total != null ? q.total : q.items.length) : '';
        $('plClear').textContent = tr('Clear');
        $('hiTitle').textContent = h ? tr(h.title) : '';
        // row ids carry their own index inside the zone ('pl:2' / 'hi:0')
        if (q) buildRows($('plRows'), q.items.map((i) => Object.assign({}, i, { index: Number(i.id.split(':')[1]) })), 'pl'); else clear($('plRows'));
        if (h) buildRows($('hiRows'), h.items.map((i) => Object.assign({}, i, { index: Number(i.id.split(':')[1]) })), 'hi'); else clear($('hiRows'));
      }
      $('plLoop').classList.toggle('on', !!(q && q.repeatOn));
      setScrollbar('plSb', $('plRows'), q && q.scroll); setScrollbar('hiSb', $('hiRows'), h && h.scroll);
      const focused = new Set();
      for (const i of (q ? q.items : []).concat(h ? h.items : [])) if (i.focus) focused.add(i.id);
      for (const r of listRows) { r.el.classList.toggle('focus', focused.has(r.id)); r.el.classList.toggle('now', !!r.now); }
    }

    // ---------- playlist drawer: rows are rebuilt when they change, focus is a class toggle ----------
    let pnKey = '', pnRowsEls = [];
    function renderPanel(pm) {
      $('tabPl').textContent = tr('Playlist') + ' \u00b7 ' + pm.plCount; $('tabHi').textContent = tr('History') + ' \u00b7 ' + pm.hiCount;
      $('tabPl').classList.toggle('on', pm.tab === 'pl'); $('tabHi').classList.toggle('on', pm.tab === 'hi');
      const pl = pm.tab === 'pl';
      $('pnLoop').hidden = !pl; $('pnClear').hidden = !pl || !pm.plCount;
      $('pnLoop').classList.toggle('on', !!pm.repeatOn);
      $('pnCount').textContent = pm.total ? (pm.offset + 1) + '\u2013' + (pm.offset + pm.rows.length) + ' / ' + pm.total : tr(pl ? 'The playlist is empty' : 'No history yet');
      $('pnRows').classList.toggle('grid', !!pm.grid);
      const key = JSON.stringify([pm.tab, pm.offset, pm.rows.map((r) => [r.id, r.label, r.sub, r.thumb, r.now])]);
      if (key !== pnKey) {
        pnKey = key; pnRowsEls = []; clear($('pnRows'));
        pm.rows.forEach((it, k) => {
          const n = Number(it.id.split(':')[1]), zone = it.id.split(':')[0];
          const row = doc.createElement('div'); row.className = 'pr';
          const main = doc.createElement('button'); main.className = 'rmain'; main.dataset.action = zone + ':' + n;
          const num = doc.createElement('span'); num.className = 'n'; if (!pm.grid) { num.innerHTML = it.now ? ICONS.play : ''; if (!it.now) num.textContent = String(pm.offset + k + 1); }
          const tx = doc.createElement('div'); tx.className = 'tx';
          const l = doc.createElement('div'); l.className = 'rl'; l.textContent = tr(it.label);
          const sub = doc.createElement('small'); sub.textContent = tr(it.sub || ''); tx.appendChild(l); tx.appendChild(sub);
          if (!pm.grid) main.appendChild(num); main.appendChild(thumbEl(it)); main.appendChild(tx); row.appendChild(main);
          const ac = doc.createElement('span'); ac.className = 'ac';
          const mk = (action, icon, title) => { const b = doc.createElement('button'); b.dataset.action = action; b.innerHTML = icon; b.title = tr(title); ac.appendChild(b); };
          if (it.move) { mk('plup:' + n, ICONS.up, 'Move up'); mk('pldn:' + n, ICONS.down, 'Move down'); }
          if (it.remove) mk('plrm:' + n, ICONS.x, 'Remove');
          if (it.add) mk('hadd:' + n, ICONS.plus, 'Add to playlist');
          row.appendChild(ac); $('pnRows').appendChild(row);
          pnRowsEls.push({ id: it.id, el: row, now: it.now });
        });
      }
      setScrollbar('pnSb', $('pnRows'), pm.scroll);
      const focused = new Set(pm.rows.filter((r) => r.focus).map((r) => r.id));
      for (const r of pnRowsEls) { r.el.classList.toggle('f', focused.has(r.id)); r.el.classList.toggle('now', !!r.now); }
      $('pnText').textContent = pm.input.text || '';
      $('pnErr').textContent = tr(pm.input.error || '');
      $('pnHint').textContent = tr('Enter \u2014 play now \u00b7 Tab \u2014 add \u00b7 \u2191\u2193 rows \u00b7 PgUp/PgDn \u2014 move \u00b7 Del \u2014 remove \u00b7 Esc \u2014 close');
      $('pnField').classList.toggle('dim', !pm.field);
    }

    // ---------- input ----------
    function renderInput(inp) {
      $('inputIcon').innerHTML = iconHtml(inp.icon);
      $('inputLabel').textContent = tr(inp.label || '');
      $('inputSub').textContent = tr(inp.sub || '');
      $('fieldText').textContent = String(inp.text || '');
      $('inputError').textContent = tr(inp.error || '');
      $('inputHint').textContent = tr(inp.hint || DEFAULT_HINT);
      $('submitBtn').innerHTML = ICONS.play + '<span>' + tr(inp.submit || 'Play') + '</span>';
      $('submitBtn').title = tr(inp.submit || 'Play');
      $('addBtn').hidden = !inp.add;
      if (inp.add) { $('addBtn').innerHTML = ICONS.plus + '<span>' + tr('Add') + '</span>'; $('addBtn').title = tr('Add to playlist'); }
      renderLists(inp.lists);
    }

    function render(m) {
      $('cursor').hidden = !m.cursor;
      const pm = m.view === 'player' && m.panel ? m.panel : null;
      const rootEl = doc.getElementById('root'); if (rootEl && rootEl.classList) rootEl.classList.toggle('panel-on', !!pm);
      if ($('panel')) { $('panel').hidden = !pm; if (pm) renderPanel(pm); }
      const scr = m.view === 'app' && m.screen && typeof m.screen === 'object' ? m.screen : null;
      const showInput = m.view === 'input' || (scr && scr.type === 'input');
      const showGrid = !!scr && scr.type === 'grid';
      const showForm = !!scr && scr.type === 'form';
      $('home').hidden = m.view !== 'home';
      $('input').hidden = !showInput;
      $('osd').hidden = m.view !== 'player';
      $('grid').hidden = !showGrid;
      $('form').hidden = !showForm;
      if (showGrid) renderGrid(scr); else gridKey = null;
      if (showForm) renderForm(scr); else formKey = '';
      renderNav(m.nav);

      if (m.view === 'home' && m.home) renderHome(m.home, m.nav && m.nav.focus);
      if (showInput) renderInput(m.view === 'input' ? m.input : scr);
      if (m.view === 'player' && m.osd) {
        const o = m.osd;
        buildOsd(o.items, o.icons);
        $('osd').classList.toggle('show', !!o.visible);
        $('osdTitle').textContent = tr(o.title || '');
        $('osdSub').textContent = tr(o.sub || '');
        $('tPos').textContent = formatTime(o.pos);
        $('tDur').textContent = o.duration ? formatTime(o.duration) : 'LIVE';
        const frac = o.duration ? Math.min(100, (o.pos / o.duration) * 100) : 0;
        $('progressFill').style.width = frac + '%'; $('progressKnob').style.left = frac + '%';
        const vp = Math.round(o.volume * 100);
        $('volFill').style.width = vp + '%';
        $('volText').textContent = vp + '%';
        const icon = o.playing ? 'pause' : 'play';
        if (playIcon !== icon) { playIcon = icon; buttons.play.innerHTML = ICONS[icon]; }
        for (const id of o.items) { buttons[id].classList.toggle('focus', m.focus === id); buttons[id].classList.toggle('on', id === 'qloop' && !!o.loop); }
      }
    }
    return { render, ICONS };
  }

  return { createRenderer, formatTime, ICONS };
});
