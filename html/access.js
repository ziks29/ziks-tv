// ziks-tv access UI (pure, no DOM): the PIN gate a normal player sees on a locked TV, and the Settings app
// (admin policy, employee guest PIN, guest countdown). It only SHOWS what the server sent to this one player and sends
// requests back; the server decides everything (hidden fields here are convenience, not security).
(function (root, factory) {
  if (typeof module === 'object' && module.exports) module.exports = factory();
  else root.TVAccess = factory();
})(typeof window === 'undefined' ? globalThis : window, function () {
  'use strict';

  const ROWS = 4, COLS = 2, PAGE = ROWS * COLS;   // Settings: two columns of 4 rows (filled top to bottom, then the next column) = 8 per page
  const MODES = ['public', 'jobs', 'admins'];
  const tr = (s) => (typeof TVLocale !== 'undefined' ? TVLocale.t(String(s)) : String(s));
  const fmt = (s) => { s = Math.max(0, Math.floor(s)); return Math.floor(s / 60) + ':' + String(s % 60).padStart(2, '0'); };
  const MODE_LABEL = { public: 'Everyone', jobs: 'Selected jobs', admins: 'Admins only' };
  const MODE_HINT = { public: 'Anyone near the TV can control it', jobs: 'Only the chosen jobs (and admins) can control it', admins: 'Only admins can control it' };

  const cloneDraft = (p) => {
    const q = p && typeof p === 'object' ? p : {};
    const out = { mode: MODES.includes(q.mode) ? q.mode : 'public', jobs: Object.assign({}, q.jobs || {}), onDuty: !!q.onDuty };
    if (typeof q.range === 'number') out.range = q.range;     // draw distance in metres; absent = the default
    if (typeof q.hear === 'number') out.hear = q.hear;        // volume radius in metres; absent = the default
    return out;
  };
  const sameDraft = (a, b) => {
    if (!a || !b || a.mode !== b.mode || a.onDuty !== b.onDuty || a.range !== b.range || a.hear !== b.hear) return false;
    const ka = Object.keys(a.jobs), kb = Object.keys(b.jobs);
    return ka.length === kb.length && ka.every((k) => a.jobs[k] === b.jobs[k]);
  };

  function create({ send, clock = () => Date.now() }) {
    let st = null, receivedAt = 0, info = { ok: true, message: '' };
    // gate (PIN)
    let pin = '', gateError = '';
    // settings
    let stage = 'root', focus = 0, ver = 0, note = '', draft = null, dirty = false, hostClose = null;

    const left = (n) => Math.max(0, (Number(n) || 0) - (clock() - receivedAt) / 1000);
    const locked = () => !!st && st.locked === true && st.allowed !== true;
    const bump = () => { ver += 1; };

    // ---------- gate ----------
    function submitPin() {
      if (!/^\d{4}$/.test(pin)) { gateError = 'Enter four digits'; return; }
      gateError = '';
      send({ cmd: 'access:redeem', data: { pin } });
    }
    const gate = {
      key(k) {
        if (k === 'Escape') { send({ cmd: 'exit' }); return; }
        if (k === 'Enter') { submitPin(); return; }
        if (k === 'Backspace') { if (pin) { pin = pin.slice(0, -1); gateError = ''; } else send({ cmd: 'exit' }); return; }
        if (/^\d$/.test(k)) { pin = (pin + k).slice(0, 4); gateError = ''; }
      },
      paste(text) { pin = (pin + String(text).replace(/\D/g, '')).slice(0, 4); gateError = ''; },
      hover() {},
      click(action) { if (action === 'submit') submitPin(); else if (action === 'back') send({ cmd: 'exit' }); },
      screen() {
        const dots = [0, 1, 2, 3].map((i) => (i < pin.length ? '\u2022' : '\u2013')).join(' ');
        return { type: 'input', icon: 'lock', label: 'This TV is locked', text: dots, error: gateError,
          hint: 'Enter the 4-digit guest PIN \u00b7 Enter to unlock \u00b7 Esc to leave', submit: 'Unlock' };
      },
    };

    // ---------- settings ----------
    const jobList = () => (st && Array.isArray(st.jobs) ? st.jobs : []);
    const gradesOf = (job) => (job && Array.isArray(job.grades) && job.grades.length ? job.grades.map((g) => g.level) : null);
    function gradeText(job, level) {
      const g = job && Array.isArray(job.grades) ? job.grades.find((x) => x.level === level) : null;
      return tr('from grade') + ' ' + level + (g && g.name ? ' (' + g.name + ')' : '');
    }
    const spaced = (p) => String(p || '').split('').join(' ');
    const jobNames = () => {
      if (!draft) return '';
      const names = Object.keys(draft.jobs).map((k) => { const j = jobList().find((x) => x.name === k); return j && j.label ? j.label : k; });
      const t = names.join(', ');
      return t.length > 22 ? names.length + ' ' + tr('selected') : t;
    };
    /** The Settings rows, flat; `group` (0 = left column, 1 = right column) says where each one is drawn. Sliders carry their position. */
    function rootItems() {
      const s = st || {}, out = [];
      if (s.pin) {
        out.push({ id: 'pin', group: 0, kind: 'row', label: tr('Guest PIN'), value: spaced(s.pin), sub: s.pinUsed ? tr('In use') + ' \u00b7 ' + fmt(left(s.pinRemaining)) : tr('Give this PIN to one player'), tick: !!s.pinUsed });
        out.push(s.pinUsed ? { id: 'revoke', group: 0, kind: 'button', label: tr('End guest access'), sub: tr('The guest loses control now') }
          : { id: 'regen', group: 0, kind: 'button', label: tr('New PIN'), sub: tr('Replace the PIN with a new one') });
      }
      if (s.guest) {
        out.push({ id: 'guest', group: 0, kind: 'row', label: tr('Guest access'), sub: fmt(left(s.remaining)) + ' ' + tr('left'), tick: true });
        out.push({ id: 'leave', group: 0, kind: 'button', label: tr('Leave guest access'), sub: tr('Hand the control back') });
      }
      if (!s.admin && !s.pin && !s.guest) out.push({ id: 'info', group: 0, kind: 'row', label: tr('Who can control'), value: tr(s.locked ? 'Selected jobs' : 'Everyone'), sub: tr('Only admins can change this') });
      if (s.admin && draft) {
        out.push({ id: 'mode', group: 0, kind: 'row', chev: true, label: tr('Who can control'), value: tr(MODE_LABEL[draft.mode]), sub: tr(MODE_HINT[draft.mode]) });
        if (draft.mode === 'jobs') {
          const n = Object.keys(draft.jobs).length;
          out.push({ id: 'jobs', group: 0, kind: 'row', chev: true, label: tr('Allowed jobs'), value: n ? jobNames() : tr('None selected'), sub: n ? n + ' ' + tr('selected') : tr('None selected') });
          out.push({ id: 'duty', group: 0, kind: 'row', label: tr('On duty only'), value: tr(draft.onDuty ? 'On' : 'Off'), sub: tr('Employees must be on duty') });
        }
      }
      if (s.admin && draft) {
        const lr = Array.isArray(s.rangeLimits) ? s.rangeLimits : [3, 60], dr = Number(s.defaultRange) || 12;
        const lh = Array.isArray(s.hearLimits) ? s.hearLimits : [2, 60], dh = Number(s.defaultHear) || 15;
        const frac = (v, lim) => Math.min(1, Math.max(0, (v - lim[0]) / (lim[1] - lim[0])));
        out.push({ id: 'range', group: 1, kind: 'slider', label: tr('Draw distance'), value: draft.range ? draft.range + ' ' + tr('m') : tr('Default') + ' (' + dr + ' ' + tr('m') + ')',
          pos: frac(draft.range || dr, lr), min: lr[0] + ' ' + tr('m'), max: lr[1] + ' ' + tr('m'), sub: tr('Left/Right to change, Enter for default') });
        out.push({ id: 'hear', group: 1, kind: 'slider', label: tr('Volume radius'), value: draft.hear ? draft.hear + ' ' + tr('m') : tr('Default') + ' (' + dh + ' ' + tr('m') + ')',
          pos: frac(draft.hear || dh, lh), min: lh[0] + ' ' + tr('m'), max: lh[1] + ' ' + tr('m'), sub: tr('Sound fades out over this distance') });
        out.push({ id: 'save', group: 1, kind: 'button', label: tr('Save'), sub: dirty ? tr('Apply the changes to this TV') : tr('No changes') });
        if (st.policy && st.policy.mode !== 'public') out.push({ id: 'reset', group: 1, kind: 'button', label: tr('Reset to public'), sub: tr('Everyone can control this TV') });
      }
      return out;
    }
    function jobItems() {
      return jobList().map((j) => {
        const on = draft && draft.jobs[j.name] !== undefined;
        return { id: 'job:' + j.name, label: j.label, sub: on ? tr('Allowed') + ' \u00b7 ' + gradeText(j, draft.jobs[j.name]) : tr('Not allowed') };
      });
    }
    const items = () => (stage === 'jobs' ? jobItems() : rootItems());
    const clampFocus = () => { const n = items().length; focus = n ? Math.min(Math.max(0, focus), n - 1) : 0; };
    const touch = () => { note = ''; };

    function adjustMode(dir) {
      const modes = MODES.filter((m) => m !== 'jobs' || (st && st.jobsAvailable));
      const i = Math.max(0, modes.indexOf(draft.mode));
      draft.mode = modes[(i + dir + modes.length) % modes.length];
      dirty = !sameDraft(draft, cloneDraft(st && st.policy)); bump();
    }
    const SLIDERS = { range: { key: 'range', limits: 'rangeLimits', dflt: 'defaultRange', lim0: [3, 60], d0: 12 }, hear: { key: 'hear', limits: 'hearLimits', dflt: 'defaultHear', lim0: [2, 60], d0: 15 } };
    function sliderSet(id, value) {                    // a slider moved by `value` metres (clamped to the server's limits)
      const sp = SLIDERS[id], lim = st && Array.isArray(st[sp.limits]) ? st[sp.limits] : sp.lim0;
      draft[sp.key] = Math.min(lim[1], Math.max(lim[0], Math.round(value)));
      dirty = !sameDraft(draft, cloneDraft(st && st.policy)); bump();
    }
    function sliderStep(id, dir) { const sp = SLIDERS[id]; sliderSet(id, (draft[sp.key] || Number(st && st[sp.dflt]) || sp.d0) + dir); }
    function sliderAt(id, fraction) { const sp = SLIDERS[id], lim = st && Array.isArray(st[sp.limits]) ? st[sp.limits] : sp.lim0; sliderSet(id, lim[0] + Math.min(1, Math.max(0, Number(fraction) || 0)) * (lim[1] - lim[0])); }
    const adjustRange = (dir) => sliderStep('range', dir);
    const adjustHear = (dir) => sliderStep('hear', dir);
    function adjustJob(job, dir) {
      if (draft.jobs[job.name] === undefined) return;
      const levels = gradesOf(job);
      const cur = draft.jobs[job.name];
      let next;
      if (levels) {
        const i = levels.indexOf(cur);
        const j = i < 0 ? 0 : Math.min(levels.length - 1, Math.max(0, i + dir));
        next = levels[j];
      } else next = Math.min(100, Math.max(0, cur + dir));
      draft.jobs[job.name] = next;
      dirty = !sameDraft(draft, cloneDraft(st && st.policy)); bump();
    }
    function toggleJob(job) {
      if (draft.jobs[job.name] === undefined) { const levels = gradesOf(job); draft.jobs[job.name] = levels ? levels[0] : 0; }
      else delete draft.jobs[job.name];
      dirty = !sameDraft(draft, cloneDraft(st && st.policy)); bump();
    }
    function save() {
      if (!draft) return;
      if (draft.mode === 'jobs' && !Object.keys(draft.jobs).length) { note = 'Select at least one job.'; bump(); return; }
      const data = { mode: draft.mode, jobs: draft.mode === 'jobs' ? Object.assign({}, draft.jobs) : {}, onDuty: draft.mode === 'jobs' && draft.onDuty };
      if (draft.range) data.range = draft.range;
      if (draft.hear) data.hear = draft.hear;
      send({ cmd: 'access:save', data });
    }
    function activate(it) {
      if (!it) return;
      if (stage === 'jobs') {
        const job = jobList().find((j) => 'job:' + j.name === it.id);
        if (job) toggleJob(job);
        return;
      }
      if (it.id === 'mode') adjustMode(1);
      else if (it.id === 'jobs') { stage = 'jobs'; focus = 0; bump(); }
      else if (it.id === 'duty') { draft.onDuty = !draft.onDuty; dirty = !sameDraft(draft, cloneDraft(st && st.policy)); bump(); }
      else if (it.id === 'save') save();
      else if (it.id === 'range') { delete draft.range; dirty = !sameDraft(draft, cloneDraft(st && st.policy)); bump(); }
      else if (it.id === 'hear') { delete draft.hear; dirty = !sameDraft(draft, cloneDraft(st && st.policy)); bump(); }
      else if (it.id === 'reset') { const keepR = draft.range, keepH = draft.hear; draft = cloneDraft(null); if (keepR) draft.range = keepR; if (keepH) draft.hear = keepH; dirty = false; save(); }
      else if (it.id === 'regen') send({ cmd: 'access:regen' });
      else if (it.id === 'revoke') send({ cmd: 'access:revoke' });
      else if (it.id === 'leave') send({ cmd: 'access:leave' });
    }
    function back() {
      if (stage === 'jobs') { stage = 'root'; focus = 0; bump(); return; }
      if (hostClose) hostClose();
    }
    const settings = {
      open() { stage = 'root'; focus = 0; note = ''; if (!dirty) draft = cloneDraft(st && st.policy); bump(); },
      close() { stage = 'root'; focus = 0; note = ''; },
      key(k) {
        touch();
        const list = items();
        if (k === 'Escape' || k === 'Backspace') { back(); return; }
        if (!list.length) return;
        const col = (g) => list.map((x, i) => i).filter((i) => (list[i].group || 0) === g);     // item indexes of one column (root stage)
        const it0 = list[focus];
        if (k === 'ArrowDown' || k === 'ArrowUp') {
          const dir = k === 'ArrowDown' ? 1 : -1;
          if (stage === 'jobs') focus = (focus + dir + list.length) % list.length;
          else { const idx = col((it0 && it0.group) || 0), at = Math.max(0, idx.indexOf(focus)); focus = idx[(at + dir + idx.length) % idx.length]; }
        } else if (k === 'Tab') {                          // Tab always hops to the other column
          if (stage !== 'jobs' && it0) { const g = it0.group || 0, mine = col(g), other = col(g === 0 ? 1 : 0); if (other.length) focus = other[Math.min(Math.max(0, mine.indexOf(focus)), other.length - 1)]; }
        } else if (k === 'PageUp' || k === 'PageDown') {
          if (stage !== 'jobs' && it0 && SLIDERS[it0.id]) sliderStep(it0.id, k === 'PageUp' ? 5 : -5);
        } else if (k === 'ArrowRight' || k === 'ArrowLeft') {
          const dir = k === 'ArrowRight' ? 1 : -1, it = list[focus];
          const job = stage === 'jobs' && it ? jobList().find((j) => 'job:' + j.name === it.id) : null;
          if (job && draft && draft.jobs[job.name] !== undefined) adjustJob(job, dir);
          else if (stage !== 'jobs' && it && it.id === 'mode') adjustMode(dir);
          else if (stage !== 'jobs' && it && SLIDERS[it.id]) sliderStep(it.id, dir);
          else if (stage === 'jobs') {                    // the job picker is a two-column list: Left/Right hop columns
            const page = Math.floor(focus / PAGE), local = focus - page * PAGE, ncol = Math.floor(local / ROWS) + dir;
            if (ncol >= 0 && ncol < COLS) {
              const first = page * PAGE + ncol * ROWS;
              const target = Math.min(first + (local % ROWS), list.length - 1);
              if (target >= first) focus = target;
            }
          } else {                                         // nothing to adjust on this row: hop to the other column (same row, or its last)
            const g = (it && it.group) || 0, mine = col(g), other = col(g + dir);
            if (other.length) focus = other[Math.min(Math.max(0, mine.indexOf(focus)), other.length - 1)];
          }
        } else if (k === 'Enter' || k === ' ') activate(list[focus]);
      },
      paste() {},
      hover(action) {
        const m = /^item:(\d+)$/.exec(String(action));
        if (m && Number(m[1]) < items().length) focus = Number(m[1]);
      },
      click(action, data) {
        const a = String(action || '');
        touch();
        if (a === 'back') { back(); return; }
        const sl = /^slider:(range|hear)$/.exec(a);
        if (sl) {
          if (stage === 'jobs' || !draft || !st || !st.admin) return;
          const at = items().findIndex((x) => x.id === sl[1]); if (at >= 0) focus = at;
          if (data && typeof data.fraction === 'number') sliderAt(sl[1], data.fraction);
          return;
        }
        const p = /^page:(-?1)$/.exec(a);
        if (p) { const n = items().length; if (n) focus = Math.min(n - 1, Math.max(0, focus + Number(p[1]) * PAGE)); return; }
        const m = /^item:(\d+)$/.exec(a);
        if (m) { const list = items(); if (Number(m[1]) < list.length) { focus = Number(m[1]); activate(list[focus]); } }
      },
      screen() {
        clampFocus();
        const list = items();
        const ticking = list.some((i) => i.tick) ? ':' + Math.floor(clock() / 1000) : '';
        const shownNote = gateError || note;
        if (stage === 'jobs') {
          return {
            type: 'grid', title: tr('Allowed jobs'), subtitle: tr('Choose who may control this TV'), status: list.length ? '' : tr('Nothing to show'), error: false, cols: COLS, rows: ROWS, flow: 'column', pageSize: PAGE,
            offset: Math.floor(focus / PAGE) * PAGE, focus, stage: stage + ':' + ver + ticking, items: list.map((i) => ({ label: i.label, sub: i.sub })),
          };
        }
        const s = st || {};
        const labels = s.admin ? ['Access', 'Range & sound'] : [s.pin ? 'Guest PIN' : s.guest ? 'Guest access' : 'Access'];
        const groups = labels.map((label, gi) => ({ label: tr(label), items: list.map((it, index) => Object.assign({}, it, { index })).filter((it) => (it.group || 0) === gi) }))
          .filter((g) => g.items.length);
        if (s.admin && groups.length > 1) groups[1].note = tr('Sound only plays inside the draw distance.');
        return {
          type: 'form', stage: stage + ':' + ver + ticking, title: tr('Settings'), subtitle: tr(s.admin ? 'Choose who can control this TV, and how far its picture and sound reach.' : 'This TV'),
          groups, items: list.map((i) => ({ label: i.value ? i.label + ': ' + i.value : i.label, sub: i.sub })), focus, note: shownNote ? tr(shownNote) : '', noteError: !!gateError, status: list.length ? '' : tr('Nothing to show'),
        };
      },
    };
    const def = {
      id: 'settings', label: 'Settings', hint: 'Who can control this TV', icon: 'settings', color: '#4b5563',
      create(host) { hostClose = host && typeof host.close === 'function' ? () => host.close() : null; return settings; },
    };

    return {
      /** A private status from the server (or null), plus the answer to the last request ({ ok, message }). */
      set(status, answer) {
        const wasLocked = locked();
        st = status && typeof status === 'object' ? Object.assign({}, status) : null;
        receivedAt = clock();
        info = answer && typeof answer === 'object' ? answer : { ok: true, message: '' };
        pin = '';
        gateError = info.ok === false && info.message ? String(info.message) : '';
        if (info.ok !== false && info.message) note = String(info.message);
        if (st && st.admin) {
          if (dirty && sameDraft(draft, cloneDraft(st.policy))) dirty = false;
          if (!dirty) draft = cloneDraft(st.policy);
        } else { draft = null; dirty = false; if (stage === 'jobs') stage = 'root'; }
        bump();
        return { lockedNow: locked(), wasLocked };
      },
      clear() { st = null; pin = ''; gateError = ''; note = ''; stage = 'root'; focus = 0; draft = null; dirty = false; bump(); },
      locked,
      hasSettings: () => !!st,                     // the Settings tile is always on screen while the TV is controlled (what is inside depends on the role)
      /** Seconds of guest control left (0 when not a guest). */
      guestLeft: () => (st && st.guest ? left(st.remaining) : 0),
      gate, def,
    };
  }
  return { create };
});
