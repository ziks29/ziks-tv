# ziks-tv addon apps

ziks-tv has ONE built-in app, **Link** (an online video link or a direct video file), plus **Power**. Anything else is an **addon**: a
separate FiveM resource that registers an app. Example: `ziks-tv-movies` (KP films and series).

```
ensure ziks-tv
ensure ziks-tv-movies      # order does not matter; NO `dependency 'ziks-tv'` in the addon manifest (see below)
```

## 1. Register (server)

```lua
exports['ziks-tv']:RegisterApp({
    id = 'movies',                                   -- a-z 0-9 _ ; not 'link' / 'power' / 'settings'; the first resource to take an id owns it
    scripts = { 'html/collaps.js', 'html/movies.js' },-- <= 8 files under html/, loaded in this order into the TV page
    validate = function(data) ... end,               -- see below
})                                                    -- -> { ok = true } | { ok = false, error = '...' }
```
List the scripts in your manifest `files {}`. ziks-tv loads them from `https://cfx-nui-<your-resource>/html/...`.
Register again on `onServerResourceStart` of `ziks-tv` (it forgets apps when it restarts). **Do not put `dependency 'ziks-tv'` in your manifest**: FiveM stops dependents when the dependency restarts and never starts them again, so you would have to restart the addon by hand after every ziks-tv restart. Without it the addon keeps running and re-registers itself (retry for ~50 s if ziks-tv is not up yet). When your resource stops, its
app disappears and TVs that were playing it go back to the home screen.

**`validate(data)`** is the ONLY thing standing between a client and the TV state: every `play` / `appdata` request of your
app goes through it. Return a table or `nil, 'message shown to the player'`. ziks-tv then also forces the result to a flat
table (<= 16 keys, string values <= 200 chars with no control characters or `<>`, finite numbers, booleans); anything
else is refused. An error thrown inside `validate` is caught.

## 2. The page side (inside the TV page)

Your last script calls `window.TVAddons.register(def)`:

```js
TVAddons.register({
  id: 'movies', label: 'Movies', hint: 'KP films and series',
  icon: '<svg viewBox="0 0 24 24">…</svg>',          // Lucide, no emoji
  color: '#2a9d6f',                                    // optional tile colour (#rrggbb); default is the accent red
  shelf(tv) { return { kicker, title, text, image, progress }; },   // optional: the card shown above the tiles while your tile is focused
  osdIcons: { prev: '<svg…>', next: '<svg…>' },      // icons for the extra player buttons you add
  create(host) { return instance; },                 // called once, on first use
});
```

`host`: `play(data, extra)` start playing (`extra = { ifRev }` = only if nothing changed meanwhile) · `update(data)` change the
data of what is playing (same position, same revision bump for every viewer) · `tv()` current TV state · `clock()` ·
`position()` seconds · `open()` show your screen (e.g. a list opened from the player) · `close()` leave it · `send(msg)` raw.

`instance` (all optional except what you use):

| method | when |
|---|---|
| `open()` / `close()` | the tile was activated / the TV started playing or control ended (drop your state) |
| `key(k)` `paste(text)` `hover(action)` `click(action, data)` | your screen is open. **Space arrives as `' '`: type it in text fields, treat it as Enter in lists.** Actions: `back`, `submit`, `item:N`, `page:-1` / `page:1` |
| `screen()` | what to draw (below) |
| `osdItems(base, tv)` | ids of the player buttons in order; `base` = `['rew','play','fwd','stop']` (there is no Power button in the player), add your own ids (their icons come from `osdIcons`) |
| `osd(id, tv)` | one of your buttons was activated |
| `title(tv)` | title line in the player |
| `ended(tv, rev)` | video ended: return `true` after `host.play(..., { ifRev: rev })`, otherwise the TV returns to home |
| `stream(data)` | **required for playback**: `Promise<string>` https url (HLS `.m3u8` or a file) for `tv.app.data` |
| `audioIndex(hlsTracks, wanted)` | optional map from your track number to the HLS audio track index |

`screen()` returns `null` or one of:

```js
{ type: 'input', icon, label, text, error, hint, submit }                       // the big text field
{ type: 'grid', stage, title, items: [{ label, sub }], focus, cols, pageSize, offset, status, error }   // list (status = text, error = true colours it)
```
All text is drawn with `textContent` (never HTML); icons must be `<svg…>` strings or they are dropped.

## 3. Server state

A playing app is `tv.app = { id, data }` (`data` is your validated table). Page -> server: `{ cmd = 'play', kind = 'app', app, data }`
and `{ cmd = 'appdata', app, data }` (built by `host.play` / `host.update`).

## Limits worth knowing

- The page loads your script from another resource's NUI origin: **not verified in a real client yet** (the page-side loader
  and the registry are tested with fakes only).
- Addon code runs inside the TV page of every viewer: only install addons you trust.

## Home shelf (0.5.0)
The home screen has a card above the tile row that follows the focused tile. `shelf(tv)` is optional; without it the card shows your `label` and `hint`.
Return `{ kicker, title, text, image, progress }`: strings are cut to a safe length and drawn with `textContent`; `image` is only accepted when it is a
video thumbnail (`https://i.ytimg.com/vi/<id>/<name>.jpg`); `progress` is 0..1 or omitted. A throwing hook falls back to label + hint. The card is not clickable for addons yet.

## History under your input screen
ziks-tv keeps the last 10 things played per TV and per app (`data/lists.json`). For an app, an entry is the flat `data` your `validate` returned
for a user-started `play` (auto-next plays with `ifRev` are not recorded). Entries with the same `id`, else `kp`, else `title` are one entry
(the newest moves to the front); the label is `data.title`. If your `screen()` returns `{ type = 'input' }`, the host draws that history under
it: Down moves into the list, Enter / click plays the entry again (`play` with the stored data, validated by your `validate` again).
Typing, Enter in the field and Escape still go to your addon.

## Design (tvOS-style, v0.8)

- The home screen has a glass **sidebar** (Home, Link, your addons in registration order, Playlist, History, Settings, Power off). Your addon appears there with its `label` and `icon` (an `<svg>`; Lucide style, stroke `currentColor`). `color`, `hint` and `shelf(tv)` are no longer used.
- Your screens (`input`, `grid`) are drawn in the same style automatically. A grid screen may set `image` (a `https://st.kp.yandex.net/images/film_big/<id>.jpg` or a video thumbnail URL) for a poster on the left; any other host is dropped.
- Player: the video is full-bleed and the controls float in a capsule. `osdItems` order = left to right.
- No blur / `backdrop-filter` anywhere (costly in CEF, missing in RedM). "Glass" = translucent dark fill + hairline.
