// ziks-tv screen page glue: Lua messages + DOM events -> TVApp -> TVRender, and the media players.
// Media code is adapted from ziks-autocinema/html/screen.js (same sync engine, HLS and online-player modules).
// Addon apps (separate resources) are loaded as scripts and register themselves with window.TVAddons.
(function () {
  'use strict';
  const params = new URLSearchParams(window.location.search);
  const key = params.get('key') || '';
  const resource = typeof GetParentResourceName === 'function' ? GetParentResourceName()
    : (window.location.hostname.startsWith('cfx-nui-') ? window.location.hostname.slice(8) : 'ziks-tv');
  const $ = (id) => document.getElementById(id);

  function post(name, body) {
    return fetch('https://' + resource + '/' + name, { method: 'POST', headers: { 'Content-Type': 'application/json' }, body: JSON.stringify(body) }).catch(() => {});
  }

  // ---- layout: the page is laid out at the screen's real aspect, then squeezed to the 1280x720 texture ----
  let scaleX = 1;
  function layout(aspect) {
    const a = aspect > 0.2 && aspect < 8 ? aspect : 16 / 9;
    const w = Math.round(720 * a);
    scaleX = 1280 / w;
    const r = $('root');
    r.style.width = w + 'px'; r.style.height = '720px'; r.style.transform = 'scaleX(' + scaleX + ')';
  }
  layout(16 / 9);

  // ---- addon apps: scripts of other resources call TVAddons.register({ id, label, hint, icon, create(host), ... }) ----
  const addonDefs = [];
  window.TVAddons = {
    register(def) {
      if (def && typeof def.id === 'string' && typeof def.create === 'function' && !addonDefs.some((d) => d.id === def.id)) addonDefs.push(def);
    },
  };
  const loadedScripts = {};
  let appsFirst = null;   // resolves once the first app list is handled (or after 5 s: never wait forever)
  const firstApps = new Promise((resolve) => { appsFirst = resolve; setTimeout(resolve, 5000); });
  let appsReady = Promise.resolve();
  const SCRIPT_URL = /^https:\/\/cfx-nui-[\w-]+\/html\/[\w\-./]+\.js$/;
  function loadScript(url) {
    return new Promise((resolve) => {
      const el = document.createElement('script');
      el.src = url; el.onload = () => resolve(true);
      el.onerror = () => { post('tvError', { key, error: 'Could not load app script ' + url.replace(/^https:\/\/cfx-nui-/, '') }); resolve(false); };
      (document.head || document.body || document.documentElement).appendChild(el);
    });
  }
  /** The server's list of apps: [{ id, scripts: [url] }]. Scripts of one app load in order; new ones are added later too. */
  async function loadApps(list) {
    for (const a of Array.isArray(list) ? list : []) {
      for (const url of (a && Array.isArray(a.scripts) ? a.scripts : [])) {
        if (typeof url !== 'string' || !SCRIPT_URL.test(url) || url.includes('..') || loadedScripts[url]) continue;
        loadedScripts[url] = true;
        if (!(await loadScript(url))) delete loadedScripts[url];   // a failed script is tried again with the next list
      }
    }
  }

  // ---- app + renderer ----
  const app = TVApp.createApp({
    send: (m) => post('tvCmd', Object.assign({ key }, m)),
    addons: () => addonDefs,
  });
  const renderer = TVRender.createRenderer(document);
  const redraw = () => renderer.render(app.model());

  // ---- media ----
  const video = $('movie'), ytBox = $('youtube'), errorBox = $('error'), ytCover = $('ytcover'), ytCoverImg = $('ytcoverImg');
  let mode = 'direct', latest = null, wanted = 0, volume = 0;
  function report(msg) { errorBox.textContent = (typeof TVLocale !== 'undefined' ? TVLocale.t(String(msg)) : msg); errorBox.hidden = false; post('tvError', { key, error: String(msg) }); }

  let hls = null, wantAudio = 0, audioIndexOf = null;
  function applyAudio() {
    if (!hls || !hls.audioTracks || !hls.audioTracks.length) return;
    // an addon may map its own track number to the HLS track (audioIndex); by default the number IS the index
    const i = audioIndexOf ? audioIndexOf(hls.audioTracks, wantAudio) : (wantAudio < hls.audioTracks.length ? wantAudio : -1);
    if (i >= 0 && hls.audioTrack !== i) hls.audioTrack = i;
  }
  const hlsLoader = {
    attach(v, url) {
      if (!/\.m3u8(\?|$)/.test(url) || typeof Hls === 'undefined' || !Hls.isSupported()) return false;
      this.detach();
      let recover = 0;
      const retry = (n) => ({ default: { maxTimeToFirstByteMs: 15000, maxLoadTimeMs: 30000,
        timeoutRetry: { maxNumRetry: n, retryDelayMs: 500, maxRetryDelayMs: 4000 },
        errorRetry: { maxNumRetry: n, retryDelayMs: 1000, maxRetryDelayMs: 8000 } } });
      // capLevelToPlayerSize: the page is 720p, so never pull more than that
      hls = new Hls({ maxBufferLength: 30, backBufferLength: 30, startLevel: -1, capLevelToPlayerSize: true,
        manifestLoadPolicy: retry(4), playlistLoadPolicy: retry(6), fragLoadPolicy: retry(8) });
      hls.on(Hls.Events.MANIFEST_PARSED, applyAudio);
      hls.on(Hls.Events.AUDIO_TRACKS_UPDATED, applyAudio);
      hls.on(Hls.Events.ERROR, (_, d) => {
        if (!d.fatal) return;
        if (d.type === Hls.ErrorTypes.MEDIA_ERROR && recover++ < 3) { hls.recoverMediaError(); return; }
        if (recover++ < 3) { const inst = hls; setTimeout(() => { if (hls === inst) { inst.detachMedia(); inst.loadSource(url); inst.attachMedia(v); } }, 2000 * recover); return; }
        report('HLS error: ' + d.details);
      });
      hls.loadSource(url); hls.attachMedia(v);
      return true;
    },
    live() { try { const l = hls && hls.levels && hls.levels[Math.max(0, hls.currentLevel)]; return !!(l && l.details && l.details.live); } catch (e) { return false; } },
    detach() { if (hls) { try { hls.destroy(); } catch (e) {} hls = null; } },
  };
  const screen = TVPlayer.createScreen(video, report, undefined, () => {}, hlsLoader, (rev) => app.ended(rev));
  // our own thumbnail covers the embedded player until it really plays, and again when paused / ended
  let coverId = null;
  function coverOff() { ytCover.hidden = true; coverId = null; }
  function coverFor(id) {
    if (!/^[\w-]{11}$/.test(String(id))) { ytCover.hidden = false; ytCoverImg.hidden = true; coverId = null; return; }
    if (coverId === id) return;
    coverId = id; ytCover.hidden = false; ytCoverImg.hidden = false;
    let tried = 0;
    ytCoverImg.onerror = () => { if (tried++ === 0) ytCoverImg.src = 'https://i.ytimg.com/vi/' + id + '/mqdefault.jpg'; else ytCoverImg.hidden = true; };
    ytCoverImg.src = 'https://i.ytimg.com/vi/' + id + '/maxresdefault.jpg';
  }
  function ytState(code) {                        // player states: -1 unstarted, 0 ended, 1 playing, 2 paused, 3 buffering, 5 cued
    if (mode !== 'youtube') return;
    if (code === 1) ytCover.hidden = true;
    else if (code === -1 || code === 0 || code === 2 || code === 5) ytCover.hidden = false;
  }
  const youtube = CinemaYouTube.createYouTube(CinemaYouTube.makeBrowserPlayer, report, undefined, (rev) => app.ended(rev), ytState);

  function stopMedia() {
    try { video.pause(); video.removeAttribute('src'); video.load(); } catch (e) {}
    screen.apply({ revision: Math.max(-1, screen.getRevision()), url: null, playing: false });
    try { youtube.stop(); } catch (e) {}
    if (hlsLoader.detach) hlsLoader.detach();
    ytBox.hidden = true; video.style.display = 'none'; coverOff();
  }

  // titles of playlist / history videos that have none: look them up from this screen (it can reach the video site even when the game server cannot) and tell the server
  const askedTitles = new Set();
  async function fillTitles() {
    const ids = app.untitled().filter((id) => !askedTitles.has(id)).slice(0, 10);
    if (!ids.length) return;
    ids.forEach((id) => askedTitles.add(id));
    const found = [];
    await Promise.all(ids.map(async (id) => {
      try {
        for (const base of ['https://www.youtube.com/oembed?format=json&url=', 'https://noembed.com/embed?url=']) {   // second source only when the first fails
          try {
            const r = await fetch(base + encodeURIComponent('https://youtu.be/' + id));
            if (!r || !r.ok) continue;
            const j = await r.json();
            if (j && typeof j.title === 'string' && j.title) { found.push({ id, title: j.title }); return; }
          } catch (e) { /* try the next source */ }
        }
      } catch (e) { /* offline: the rows keep the plain label */ }
    }));
    if (found.length) app.sendTitles(found);
  }

  async function playState(tv) {
    errorBox.hidden = true;
    latest = tv;
    const received = performance.now();
    const offset = () => (tv.offset || 0) + (tv.playing ? (performance.now() - received) / 1000 : 0);
    if (tv.app) {
      // an addon app plays: its page code turns the app data into a stream url (HLS or a direct file)
      youtube.stop(); mode = 'direct'; ytBox.hidden = true; coverOff(); video.style.display = 'block';
      try {
        await firstApps; await appsReady;
        if (latest !== tv) return;
        const addon = app.addon(tv.app.id);
        if (!addon || typeof addon.stream !== 'function') throw new Error('App "' + tv.app.id + '" is not loaded');
        wantAudio = Number(tv.app.data && tv.app.data.audio) || 0; audioIndexOf = typeof addon.audioIndex === 'function' ? addon.audioIndex : null; applyAudio();
        const url = await addon.stream(tv.app.data || {});
        if (latest !== tv) return;
        screen.apply({ revision: tv.revision, url, offset: offset(), playing: tv.playing });
        screen.volume(volume);
      } catch (e) { if (latest === tv) { screen.apply({ revision: tv.revision, url: null, playing: false }); report(tv.app.id + ': ' + e.message); } }
    } else if (tv.youtubeId) {
      screen.apply({ revision: tv.revision, url: null, playing: false });
      mode = 'youtube'; video.style.display = 'none'; ytBox.hidden = false; coverFor(tv.youtubeId);
      try {
        await CinemaYouTube.loadAPI();
        if (latest !== tv || mode !== 'youtube') return;
        youtube.volume(volume);
        youtube.apply({ revision: tv.revision, youtubeId: tv.youtubeId, offset: offset(), playing: tv.playing });
      } catch (e) { if (latest === tv) report(e.message); }
    } else if (tv.videoUrl) {
      youtube.stop(); mode = 'direct'; ytBox.hidden = true; coverOff(); video.style.display = 'block';
      screen.apply({ revision: tv.revision, url: tv.videoUrl, offset: offset(), playing: tv.playing });
      screen.volume(volume);
    } else {
      latest = null; stopMedia();
    }
  }

  video.addEventListener('loadedmetadata', () => { app.setMeta({ duration: screen.duration() }); });
  setInterval(() => {
    if (mode === 'youtube') { youtube.tick(); const t = youtube.title && youtube.title(); app.setMeta(t ? { duration: youtube.duration(), title: t, id: latest && latest.youtubeId } : { duration: youtube.duration() }); } else { screen.tick(); app.setMeta({ duration: screen.duration() }); }
  }, 2000);

  // ---- clock + redraw ----
  function clock() {
    const d = new Date(), t = String(d.getHours()).padStart(2, '0') + ':' + String(d.getMinutes()).padStart(2, '0');
    for (const id of ['clock', 'clock2', 'clock3', 'clock5']) if ($(id)) $(id).textContent = t;
  }
  clock(); setInterval(clock, 15000);
  // the OSD/progress only matters while somebody controls the TV: 4 fps there, 1 fps otherwise (cheaper CEF)
  let controlled = false;
  const nativeCursor = (on) => { const el = document.documentElement; if (el && el.classList) el.classList.toggle('native-cursor', on); };   // in-game the page draws no cursor
  (function tick() { redraw(); setTimeout(tick, controlled ? 250 : 1000); })();

  // ---- messages from Lua ----
  window.addEventListener('message', (event) => {
    const data = event.data || {};
    switch (data.action) {
      case 'layout': layout(Number(data.aspect)); break;
      case 'apps': appsReady = Promise.race([loadApps(data.apps), new Promise((r) => setTimeout(r, 8000))]).then(() => { appsFirst(); redraw(); }); break;
      case 'state':
        if (data.tv && data.tv.power) { app.setTv(data.tv); playState(data.tv); } else { app.setTv(null); latest = null; stopMedia(); }
        redraw(); break;
      case 'control': nativeCursor(!!data.native); controlled = !!data.on; app.setControl(!!data.on); redraw(); break;     // the renderer shows/hides the cursor (model().cursor)
      case 'lists': app.setLists(data.lists && typeof data.lists === 'object' ? data.lists : null); redraw(); fillTitles(); break;
      case 'access': app.setAccess(data.access && typeof data.access === 'object' ? data.access : null, { ok: data.ok !== false, message: typeof data.message === 'string' ? data.message.slice(0, 160) : '' }); redraw(); break;
      case 'key': app.key(String(data.key || '')); redraw(); break;
      case 'paste': app.paste(String(data.text || '')); redraw(); break;
      case 'wheel': app.wheel(Number(data.dir) > 0 ? 1 : -1, wheelZone()); redraw(); break;
      case 'volume':
        volume = Math.min(1, Math.max(0, Number(data.volume) || 0));
        youtube.volume(volume); screen.volume(mode === 'direct' ? volume : 0); break;
      case 'shutdown': latest = null; stopMedia(); break;
      default: break;
    }
  });

  // ---- mouse (real DOM events: Lua feeds SendDuiMouse* with texture pixels) ----
  // where the pointer is, for the mouse wheel: over a playlist/history list (data-wheel = pn | pl | hi) or not. Looked up at wheel time by
  // position, because the rows under the pointer are rebuilt all the time.
  let pointer = null;
  function wheelZone() {
    if (!pointer || typeof document.elementFromPoint !== 'function') return '';
    const el = document.elementFromPoint(pointer.x, pointer.y);
    const z = el && el.closest ? el.closest('[data-wheel]') : null;
    return z && z.dataset ? String(z.dataset.wheel) : '';
  }
  const actionOf = (t) => { const el = t && t.closest ? t.closest('[data-action]') : null; return el ? { el, action: el.dataset.action } : null; };
  document.addEventListener('mousemove', (e) => {
    const c = $('cursor');
    c.style.left = (e.clientX / scaleX) + 'px'; c.style.top = e.clientY + 'px';   // keep following while hidden, so it reappears in the right place
    pointer = { x: e.clientX, y: e.clientY };
    app.activity(); redraw();
    const hit = actionOf(e.target);
    if (hit) app.hover(hit.action);
  });
  document.addEventListener('click', (e) => {
    const hit = actionOf(e.target);
    if (!hit) return;
    let data;
    if (hit.action === 'seek' || hit.action === 'vol' || hit.action.startsWith('slider:')) {
      const r = hit.el.getBoundingClientRect();
      data = { fraction: (e.clientX - r.left) / r.width };
    }
    app.click(hit.action, data); redraw();
  });

  // ---- ready handshake (retry: the page can load before Lua is listening) ----
  window.addEventListener('load', () => {
    let attempts = 0;
    async function ready() {
      try {
        const res = await fetch('https://' + resource + '/tvReady', { method: 'POST', headers: { 'Content-Type': 'application/json' }, body: JSON.stringify({ key }) });
        if ((await res.json()).ok) return;
      } catch (e) {}
      if (++attempts < 10) setTimeout(ready, 500);
    }
    ready();
  });
  stopMedia();
  redraw();
})();
