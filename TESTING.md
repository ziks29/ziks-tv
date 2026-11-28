# ziks-tv in-game test plan

Setup: resource started on a test server (not live), `add_ace group.admin ziks_tv.admin allow`, F8 console open, server console visible.
Tip for the 5-minute auto-off test: set `Config.EmptyStopSeconds = 60` temporarily.
Collect for every failure: F8 + server console lines, a screenshot, the TV model name, your distance, and what you pressed.

## Part 1 - one player

### 0. Start
- [ ] Resource starts with no red errors (server console + F8).
- [ ] A non-admin player: `/tvtool` and `/tvtest` say "admin only".

### 1. /tvtool (admin): the studio, then check the result in the world
Models: prop_tv_flat_01, prop_tv_flat_02, prop_tv_flat_michael, prop_tv_flat_03b, prop_tv_flat_03, prop_tv_flat_02b, prop_trev_tv_01, apa_mp_h_str_avunits_04, apa_mp_h_str_avunits_01, apa_mp_h_str_avunitm_01 (they come first; Esc after the 10th). Within the xm_prop_x17 family only xm_prop_x17_tv_flat_01 and xm_prop_x17_tv_flat_02 are offered. Previously saved rectangles remain supported even for removed setup candidates.
- [ ] `/tvtool` opens the studio: prop high above the map on a grey backdrop, camera square on, the mouse cursor visible, radar hidden, you cannot move. No crash on a prop that is far from the map.
- [ ] The test pattern is drawn in the box and is NOT mirrored/flipped: "TL" top-left, arrow + "TOP" at the top. (If wrong: report it, do not save.)
- [ ] Drag outside the box draws a new one corner to corner; drag inside moves; edges and corners resize (the grip under the cursor turns green); a bare click changes nothing.
- [ ] Hold right mouse: the cursor goes and the camera orbits; release brings the cursor back. F = front, V = side; from the side you can see the picture standing off the glass.
- [ ] Wheel moves the screen into/out of the prop (0.5 mm), Shift x10, Alt /10; Ctrl+Wheel zooms. Too deep: the picture disappears into the glass but the white outline stays visible.
- [ ] Arrows nudge 1 mm, Q/E tilt, R turns 90, G snaps to the surface (or says none found), H hides the picture, Ctrl+Z undoes (a held arrow is one step), Delete resets.
- [ ] Enter saves, prints a config line to F8 and opens the next model without a screen; PageUp/PageDown switch model; a model missing from the game files is skipped with a message; Esc cancels a drag, a second Esc closes and gives back radar/movement.
- [ ] Rebind check: Settings > Key Bindings > FiveM lists the ziks-tv studio keys.
- [ ] Then in the world: `/tvtest` shows the pattern on all configured TVs near you at 1 m, 8 m and 20 m from both sides: edges on the glass, no flicker/z-fighting; two TVs of the same model are drawn independently. `/tvtool world` is there for fine corrections in real light.
- [ ] Rectangles survive a resource restart (only when the owner says restart is OK).

### 2. Control mode
- [ ] Look at a configured TV within 2.5 m: ox_target eye shows "Use TV"; E does nothing. Using the `tv_remote` item at 4-5 m in front of the TV opens it; not from behind, not through a wall, not beyond 5 m ("No TV in range").
- [ ] E on an off TV: it powers on and the camera goes square to the screen; radar hidden, you cannot walk.
- [ ] The home screen shows 5 tiles. The cursor follows your mouse and lands exactly where you click (test all four corners of the screen).
- [ ] Hover moves the focus ring; click opens a tile; arrows/Enter/Backspace/Esc work like a remote.
- [ ] Type a link and paste one with Ctrl+V (long https URL).
- [ ] Esc at home leaves control: camera eases back, radar and movement return, the TV keeps its state.
- [ ] If the page is broken/not ready, Esc still gets you out.

### 3. Playback
- [ ] Direct mp4/webm link plays with sound.
- [ ] online video link plays; playlists/channels are refused with a message.
- [ ] Link: a KP id (`361`) is refused (it is the Movies addon's job).
- [ ] Addons: with `ziks-tv-movies` started a Movies tile appears (restart ziks-tv: it appears again). Stop `ziks-tv-movies`: the tile goes and a TV that was playing a film returns home.
- [ ] Movies: film id `361` -> audio list -> plays; series id `77044` -> seasons -> episodes -> audio (skipped if one track) -> plays. Back works at every level.
- [ ] **Addon script loads in the real client** (the Movies tile appears and its list draws; if not, F8 shows `Could not load app script`).
- [ ] Mouse: the cursor moves on the screen, tiles/buttons highlight under it, left click presses, progress/volume bars set by click; exactly ONE cursor (the game's: hand over the screen, arrow outside, no second drawn one); arrows still work meanwhile.
- [ ] OSD: play/pause, rewind/forward 10 s, progress click, volume click, Up/Down volume, stop (back to home), power off. Movies: prev/next/voiceover buttons.
- [ ] A bad link, an `http://` link, nonsense text, an unknown KP id: each shows an error and nothing breaks.
- [ ] End of a short video returns to the home screen; end of an episode starts the next one.
- [ ] Picture is not stretched on a non-16:9 TV (cabinet TV, wide monitor); text is readable.

### 4. Sound and budget
- [ ] Walk away: sound fades to silence by about 15 m and comes back when you return.
- [ ] Three TVs on at once: the two nearest play; the third is a dark poster; walking changes which two, without flicker.
- [ ] `resmon`: idle ~0.00 ms with no TV on; note ms with 1 and with 2 playing. FPS with 2 playing at 8 m.

### 5. Interior
- [ ] TV inside a flat: from outside (even in view through a window) no picture and no sound; inside both work.
- [ ] Next flat / flat above: nothing. (If `Config.CrossRoom = false`, another room of the same interior is silent too.)

### 6. Auto-off
- [ ] Leave a TV playing and walk 30 m+ away for the EmptyStopSeconds time: it switches off; walking back shows a vanilla TV.

## Part 2 - two players (P1, P2)

### 7. Sync
- [ ] P1 plays a video; P2 (in range) sees it start; both timestamps match within ~2 s after a minute.
- [ ] P1 pauses / resumes / seeks / changes volume: P2 follows within ~1 s.
- [ ] P2 also controls the same TV (any player near may): both can enter control mode at once without a crash.
- [ ] Late join: P2 arrives after 1-2 min of playback: picture starts at the right position, sound present.
- [ ] P2 relogs while the TV plays: the TV is back after reconnect (snapshot).

### 8. Independence
- [ ] Two TVs of the same model in different rooms: P1 plays on A, P2 on B; each shows only its own content.
- [ ] Each player hears the volume by their own distance; the TV has one shared volume (changing it changes it for both).

### 9. Routing buckets (another script moves a player; ziks-tv never does)
- [ ] Move P2 to another bucket: P2 no longer sees/hears P1's TV within about a second; the TV in P2's bucket (same coordinates) is a separate TV.
- [ ] Move P2 back: P1's TV reappears.

### 10. Interiors with two players
- [ ] P1 inside a flat plays; P2 outside / in another flat sees and hears nothing; P2 enters: it appears.

### 11. Series with two viewers
- [ ] Both watch an episode to the end: the next episode starts once (not skipped twice).

### 12. Leaving and abuse
- [ ] P1 disconnects while controlling: P2 and the TV are unaffected; P1's camera/radar are normal after relog.
- [ ] P2 stops P1's film: allowed by design (any player near may control).
- [ ] After everyone leaves for the EmptyStopSeconds time the TV switches off.

### 13. Home screen (0.5.0)
- [ ] Home shows the card above the tile row; the focused tile lifts with a white ring and its name appears under it; the card text follows the tile.
- [ ] Play a online video link, power the TV off and on: the Link card shows that video's thumbnail ("Last played"); Up then Enter replays it. Another TV does not show it. After a server restart it is still there (data/last.json).
- [ ] The thumbnail loads in the TV (i.ytimg.com may be blocked in the DUI: then only the text shows).
- [ ] While a video plays, leave the mouse alone ~3.5 s: the cursor disappears; moving the mouse or any key brings it back.
- [ ] Mouse: hovering a tile focuses it; clicking the card replays the last video.

## Report format
`Test # - pass/fail - what you saw - F8/console text - screenshot`.

### Locked TVs: Settings app, PIN gate, guest PIN (0.7.0)
- [ ] Admin: Settings tile -> Who can control (Everyone / Selected jobs / Admins only), Allowed jobs with minimum grade, On duty only, Save. Reset to public.
- [ ] Locked TV, normal player (eye or remote, TV on or OFF): the PIN field appears at once, no power-on; wrong PIN shows an error; 5 wrong in a row = 60 s pause.
- [ ] Employee (job/grade/duty): opens the TV directly; Settings shows the 4-digit PIN, New PIN, End guest access.
- [ ] Guest enters the PIN: 5 min of control of THAT TV only, countdown in Settings, Leave; after expiry the guest sees the PIN field again and employees get a new PIN.
- [ ] Everyone nearby can still watch/hear a locked TV; forged commands from a non-authorised player are refused (server).
- [ ] Needs a framework (qbx_core or qb-core) for the job list; without one only Everyone / Admins only. Policy: data/access.json.
- [ ] Admin Settings -> Draw distance (3-60 m, default Config.Range): the screen of that one TV is drawn only within it; also works beyond the default range.

### Playlist, history, player panel
- [ ] Link input: the arrow inside the field plays now; the list-plus button (or Tab) adds the link to the playlist; the field clears. With nothing playing the first added link starts at once.
- [ ] Playlist under the input (x removes, Clear empties, click/Enter plays that item); history next to it (click plays, + adds to the playlist). video titles appear a moment after adding (needs outbound HTTPS to youtube.com/oembed; otherwise "online video - id").
- [ ] A video ends -> the next playlist item starts for everybody; the last one returns to the home screen; the repeat button wraps. Previous / next buttons and "Playlist 2/5" in the player panel.
- [ ] Movies input shows its own history (latest episode per film); Down + Enter replays.
- [ ] Player panel stays visible the whole time you are in TV view (no click-through to the video page); there is no Power button in it.
- [ ] A locked TV: a player without access cannot add/play/remove playlist items (server refuses).

### Playlist panel (player)
- [ ] The list button in the player bar opens the panel: video shrinks to the left, list on the right, input at the bottom; Esc / Back closes it.
- [ ] Playlist tab: thumbnails for online videos, placeholder for direct files; the playing item is marked red. Up/Down arrows on a row (or PgUp/PgDn) reorder it, the playing item stays correct; x / Del removes.
- [ ] History tab: 2-column thumbnail grid (arrows move by card, Up/Down by line); click or Enter plays it, + / Tab adds it to the playlist.
- [ ] Input at the bottom: Enter plays now, Tab / the list-plus button adds to the playlist.
- [ ] With 6+ items the list scrolls with the focus. Thumbnails need outbound HTTPS to i.ytimg.com from the player browser.

### Settings in the database, volume radius, mouse wheel
- [ ] First start after this update (oxmysql running): console prints "imported N TV setting(s) from data/access.json into the database"; table `ziks_tv_access` exists with one row per TV that had a job rule / distance; `data/access.migrated.json` holds the old copy and `data/access.json` is `{}`.
- [ ] Change a TV's jobs / draw distance in Settings -> Save -> `SELECT * FROM ziks_tv_access` shows it; restart the resource: the rules are still in force.
- [ ] Settings -> "Volume radius" (admin): Left/Right changes it, Enter = default (15 m). Stand 10 m from a playing TV: with radius 5 m it is silent, with 30 m it is clearly audible. Sound only exists inside the draw distance, so keep radius <= draw distance.
- [ ] Mouse wheel while using a TV with a video: up/down = volume +-5 % (the number in the player bar changes); no weapon wheel pops up. Works with the cursor hidden. Home screen: wheel does nothing.
- [ ] Wheel does nothing outside TV mode; the two key mappings "ziks-tv: volume up/down (mouse wheel...)" show up in the FiveM key bindings.

### Wheel scrolling of the playlist / history
- [ ] Playlist panel open, pointer over the list: the wheel scrolls it a row a notch (fast spin = faster), the scrollbar on the right follows; History tab scrolls a card line (2 cards) at a time. The volume does NOT change over the list.
- [ ] Pointer over the video / anywhere outside the list: the wheel is the volume again.
- [ ] Link input screen (not playing): the wheel over the Playlist column or the History column scrolls that one; Movies input: its history scrolls the same way.
- [ ] Arrow keys still bring the focused row into view; after wheel scrolling the focused row can be off screen (the next arrow key jumps back to it). The panel opens with the playing item in view.

### Settings in two columns
- [ ] Settings opens as two columns (4 rows each, filled top to bottom). Up/Down walk the list in order and flow into the second column; Left/Right change the value on Who can control / Draw distance / Volume radius, and hop to the other column on every other row. Mouse hover/click works on both columns. The job picker is two columns too (8 per page).

## Design B (tvOS-style) - in game

Everything below was only checked in a desktop browser at 1280x720 with fake data. Restart `ziks-tv` and `ziks-tv-movies`, then check on a real TV:

- [ ] Inter loads (letters are not a system sans) incl. Russian; if the font is missing the text still shows (fallback).
- [ ] Home: sidebar full; card shows the last online video (thumbnail needs outbound HTTPS from the game browser); Up next = first 3 playlist items; History = 4 cards.
- [ ] Keys: Down/Up in the sidebar; Right enters the content (card, Up next, History, buttons); Left/Up at the first item goes back to the sidebar; Enter acts; Esc leaves.
- [ ] Mouse: hover lifts / highlights, click acts; the sidebar works as navigation on Link, Settings and app screens.
- [ ] Onlookers see the same home (sidebar included) with no focus and nothing reacts.
- [ ] Link: wide field, Playlist and History side by side; wheel scrolls the list under the pointer.
- [ ] Player: video fills the screen, capsule at the bottom; playlist button opens the drawer; drawer does not shrink the video.
- [ ] Settings: two groups; sliders for draw distance and volume radius (Left/Right 1 m, PgUp/PgDn 5 m, click on the track, Tab hops column).
- [ ] Movies: poster on seasons / episodes / audio screens; no Power button in its player.
- [ ] Performance: no stutter with the TV on screen (there is no blur, but check anyway).
