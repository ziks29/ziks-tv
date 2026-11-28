# ziks-tv (v0.2.0, Phase 2)

Smart TVs for any prop. Standalone: no framework, housing or UI library required (oxmysql optional).
A configured TV prop is a normal prop until someone presses **E** next to it: it then becomes a Smart TV with a home screen
(Link / Movies / Power), driven by the keyboard only (arrows move, Space/Enter confirm, Backspace/Esc go back), plays synced video with sound, and switches itself off after 5 minutes with nobody near.

Do not start/restart this resource on a live server without the owner's say-so. It is not in `[ziks]` yet.

## How it works
- Each TV *model* has one screen rectangle (`x, y, z, w, h, tilt, heading`, measured from the prop's origin with the screen facing you: x right, y away, z up; metres/degrees).
- The rectangle is drawn per prop with `DrawSpritePoly` (not a texture swap), so two TVs of the same model are independent.
- Rectangles are stored per model (oxmysql table `ziks_tv_screens`, or `data/screens.json`) and published to every client through the `ziks-tv:screens` state bag: edits go live **without a restart**.

## Install
1. Copy the folder to your resources and `ensure ziks-tv`.
2. Give admins permission: `add_ace group.admin ziks_tv.admin allow` (the server's `command` ACE also works; QBCore `admin` optional via `Config.Admin.qbcore`).
3. oxmysql, if running, is used automatically; otherwise `data/screens.json`.

## Using a TV (everyone)
- Open a TV two ways (no more **E**): the **ox_target** eye on the TV prop ("Use TV", `Config.TargetRange` 2.5 m), or the **`tv_remote`** item - use it within 5 m (`Config.UseRange`) of a TV, in front of it. The camera goes square to the screen.
- The `tv_remote` item is defined in your inventory, see `items/ox_inventory.lua` (usable item firing the client event `ziks-tv:useRemote`). ox_target is optional (not a dependency).
- The mouse is the game's own cursor, like in ziks-parkmeter (one cursor: hand over the TV screen, arrow elsewhere; it hides while a video plays and you do not move it). Move = hover, **left click** = press and the arrow keys / Enter / Space / Backspace / Esc work like a remote, both at once. Type or **Ctrl+V** a link.
- The built-in **Link** app plays direct `https://` video files (mp4/webm/m3u8) and online video links. Everything else is an addon (see below).
- Player: progress bar and volume bar are click-to-set; Up/Down change volume; one shared volume per TV. Esc leaves control (the TV keeps playing).
- **Addon apps** are separate resources that add tiles to the home screen, see `ADDONS.md`. Example: `ziks-tv-movies` (KP films and series: seasons, episodes, voiceover selector, previous/next, auto-next). Without it the home screen has just Link and Power.
- **ox_lib (optional)**: with `ox_lib` running (`Config.UseOxLib`) notifications use `lib.notify`; without it they fall back to native GTA ones. No hard dependency.
- Remote range is `Config.UseRange` (5 m).
- When a video ends the TV returns to its home screen.
- Separation: a TV is shown, heard and controllable only from the same interior (`Config.InteriorGate`, `Config.CrossRoom`). The resource never changes routing buckets; if another script moves a player to another bucket it notices within a second and shows that bucket's TVs (the same prop in another bucket is a separate TV).
- Not yet: locale (English only), hold-drag on sliders, personal volume (by design: one volume per TV).

## Commands (admin)
- `/tvtool [model]` - the **studio**: you draw the screen instead of measuring it. The model is stood on its own high above the map in front of a plain backdrop, with a camera square on and the mouse cursor out. Drag a box over the glass (corner to corner), move it from inside, or pull its edges and corners; the test picture is drawn in the box exactly as it will look on the TV.
  - **Drag** draw (outside the box) / move (inside) / resize (edges and corners, the grip under the cursor lights up). **Hold right mouse** to look around the prop, **F** front view, **V** side view.
  - **Wheel** pushes the screen into the prop or pulls it out (0.5 mm a notch; **Shift** x10, **Alt** /10). **Ctrl+Wheel** zoom. **Arrows** nudge 1 mm, **Q/E** tilt, **R** turn 90, **G** snap onto the prop's surface, **H** hide the picture.
  - **Ctrl+Z** undo (held keys count as one step), **Delete** back to how the model started, **C** print the config line to F8.
  - **Enter** saves and jumps to the next model that has no screen yet (the first 10 of `Config.Candidates` come first). **PageUp / PageDown** switch model without saving. **Esc** cancels a drag, a second **Esc** leaves. `/tvtool prop_tv_flat_03` starts on that model.
  - Mouse, wheel and PageUp/Down are FiveM key mappings (Settings > Key Bindings > FiveM) so they can be rebound.
- `/tvtool world [model]` - the older keyboard tool on real props or a spawned copy in the world (arrows, E mode, corner modes, Shift / Ctrl fine steps). Useful to check the result in real light.
- `/tvtest` - toggles the test pattern on every configured TV in range (local to you).

## Config
`config.lua`: `Range`, `MaxScreens`, DUI size (720p on purpose), `Storage`, `Admin`, `Screens` (defaults), `Candidates`.

## Verification
`sh tests/run.sh` runs the Lua/JS tests with fake natives and a syntax check. **It does not replace a real FiveM test**: draw alignment, z-fighting, mirrored texture and FPS must be checked in the game with at least two TVs of the same model.

## How it fits together
- Server (`server/tvs.lua`): which TVs are on and what they play (server-clock sync from ziks-autocinema), range check (6 m), rate limit, routing-bucket filtering, auto-off.
- Client (`client/playback.lua`): the nearest `Config.MaxActive` TVs that are on get a 720p browser; others show a solid dark poster; sound = TV volume x distance fade.
- Control (`client/control.lua` + `html/catcher.html`): camera square to the screen, an invisible keyboard-only NUI page catches keys and paste; Lua reads the game cursor (`SetMouseCursorActiveThisFrame` + disabled mouse controls), maps it to texture pixels (`SendDuiMouse*`) and relays keys/paste to the screen's DUI page, so the whole interface lives on the TV.
- Screen page (`html/screen.html`, `tvapp.js`, `render.js`, `tv.js`): Smart TV UI + players (`player.js`, `youtube.js`, `hls.min.js` are copied from ziks-autocinema). Addon apps load as scripts into this page (`window.TVAddons`).
- Apps (`server/apps.lua`): addon registry (`exports['ziks-tv']:RegisterApp`), per-app `validate`, script urls sent to clients.

## Roadmap
See `ADDONS.md` for the addon API and `TESTING.md` for verification procedures.

## Performance
- **All TVs off = zero work**: no pool scan, no per-frame loops (idle threads only sleep 0.5-1.5 s). The remote / ox_target scan once on demand.
- **TVs on**: pool scan 1x/s, distance + world placement of each screen 2x/s (cached, not recomputed per frame), the per-frame loop only does cheap math + 2 `DrawSpritePoly` per visible TV; screens behind the camera-facing check are skipped.
- Browsers: only the `Config.MaxActive` (2) nearest TVs get a DUI (1280x720); the rest are a solid poster. The screen page redraws 1x/s (4x/s only while someone controls the TV).
- Server: the bucket watch runs only while a TV is on.
