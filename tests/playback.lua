-- playback: server state -> browsers for the nearest TVs, volume by distance, hysteresis (fake natives)
local threads, handlers, nui, serverEvents, log = {}, {}, {}, {}, {}
Config = { Range = 12.0, MaxActive = 2, HearDistance = 15.0, KeepSeconds = 5, ScreenWidth = 1280, ScreenHeight = 720, MaxSpareDui = 2 }
local blobs = {}
_G.json = { encode = function(t) blobs[#blobs + 1] = t; return '#' .. #blobs end }
local function sentTo(dui) local out = {}; for _, e in ipairs(log) do if e.kind == 'msg' and e.dui == dui then out[#out + 1] = e.msg end end; return out end
local function last(dui, action) local r; for _, m in ipairs(sentTo(dui)) do if m.action == action then r = m end end; return r end

function RegisterNetEvent(n, f) handlers[n] = f end
function AddEventHandler(n, f) handlers[n] = f end
function RegisterNUICallback(n, f) nui[n] = f end
function TriggerServerEvent(n, ...) serverEvents[#serverEvents + 1] = { n, ... } end
function GetCurrentResourceName() return 'ziks-tv' end
function CreateThread(f) threads[#threads + 1] = coroutine.create(f) end
function Wait() coroutine.yield() end
local now = 100000
function GetGameTimer() return now end
local duis = 0
function CreateRuntimeTxd() return 'txd' end
function CreateDui(url) duis = duis + 1; log[#log + 1] = { kind = 'create', dui = 'dui' .. duis, url = url }; return 'dui' .. duis end
function GetDuiHandle(d) return d end
function CreateRuntimeTextureFromDuiHandle() end
function SetDuiUrl(d, url) log[#log + 1] = { kind = 'url', dui = d, url = url } end
function SendDuiMessage(d, s) log[#log + 1] = { kind = 'msg', dui = d, msg = blobs[tonumber(s:match('^#(%d+)$'))] } end
function DestroyDui(d) log[#log + 1] = { kind = 'destroy', dui = d } end
function PlayerPedId() return 1 end
local player = { x = 0, y = 0, z = 0 }
local entPos = {}   -- entity -> where the fake world puts it (set by entry(): `dist` metres east of the origin)
function GetEntityCoords(e) return (e and e ~= 1 and entPos[e]) or player end
function DoesEntityExist() return true end
function GetOffsetFromEntityInWorldCoords(e, x, y, z) local c = entPos[e] or player; return { x = c.x + x, y = c.y + y, z = c.z + z } end

-- what main.lua would provide
local drawn, solids = {}, {}
local K1, K2, K3 = 'prop_tv_flat_01@6,0,0', 'prop_tv_flat_01@12,0,0', 'prop_tv_flat_01@18,0,0'
local vis = {}
local function entry(key, entity, dist) entPos[entity] = { x = dist, y = 0, z = 0 }; return { entity = entity, key = key, dist = dist, quad = TVQuad.make({ x = 0, y = 0, z = 0.45, w = 1.6, h = 0.9, tilt = 0, heading = 0 }, 0), model = 'prop_tv_flat_01' } end
local meNow = { interior = 0, room = 0 }
TVClient = { me = function() return meNow end, allowed = function(v, me) return TVView.gate(v, me, { enabled = true, crossRoom = true }) end, hot = false, visible = function() return vis end, notify = function() end,
    drawQuad = function(e, q, txn, placed) drawn[#drawn + 1] = { e, txn, placed } end,
    drawSolid = function(e, _, _, _, _, placed) solids[#solids + 1] = e end }
TVLocale = dofile('shared/locale.lua')
TVCore, TVView, TVDui, TVQuad = dofile('shared/core.lua'), dofile('shared/view.lua'), dofile('client/dui.lua'), dofile('shared/quad.lua')
TVClient.pool = (function() local p; return function() p = p or TVDui.new(_G, { width = 1280, height = 720, maxSpare = 2, txd = 'ziks_tv_screens' }); return p end end)()
assert(loadfile('client/playback.lua'))()
local function step(n) for _ = 1, n or 1 do for _, co in ipairs(threads) do if coroutine.status(co) == 'suspended' then assert(coroutine.resume(co)) end end end end
local function tv(key, extra) local s = { key = key, power = true, view = 'home', revision = 1, playing = false, offset = 0, volume = 0.5 }; for k, v in pairs(extra or {}) do s[k] = v end; return s end

-- start: asks for a snapshot, no browsers, TVClient not hot
step(2)
assert(serverEvents[1][1] == 'ziks-tv:requestSnapshot', 'asks the server what is on')
assert(duis == 0 and TVClient.hot == false)

-- three TVs are on; only the nearest two (MaxActive) get a browser; the third gets the solid poster
vis = { entry(K1, 101, 3), entry(K2, 102, 6), entry(K3, 103, 9) }
handlers['ziks-tv:snapshot']({ tv(K1), tv(K2), tv(K3) })
step(2)
assert(duis == 2 and TVClient.hot == true, 'two browsers, scan runs hot')
assert(log[1].url:match('^https://cfx%-nui%-ziks%-tv/html/screen%.html%?key=prop_tv_flat_01%%406'), 'page url carries the url-encoded key: ' .. log[1].url)
drawn, solids = {}, {}; step(1)
assert(#drawn == 0 and #solids == 3, 'not ready yet (and the third has no browser): everything is a solid poster for now')

-- page tells us it is ready: layout + state + volume are pushed, then the browser is drawn
local r; nui.tvReady({ key = K1 }, function(x) r = x end); assert(r.ok == true)
nui.tvReady({ key = 'unknown@1,2,3' }, function(x) r = x end); assert(r.ok == false, 'ready for a key we do not host is refused')
assert(math.abs(last('dui1', 'layout').aspect - 16 / 9) < 1e-9 and last('dui1', 'state').tv.key == K1)
assert(last('dui1', 'apps') and #last('dui1', 'apps').apps == 0, 'the page is told which addon apps exist (none yet)')
handlers['ziks-tv:apps']({ { id = 'movies', scripts = { 'https://cfx-nui-ziks-tv-movies/html/movies.js' } }, 'junk', { id = 5 } })
assert(#last('dui1', 'apps').apps == 1 and last('dui1', 'apps').apps[1].id == 'movies', 'a ready page gets a new app list at once; junk entries dropped')
assert(last('dui2', 'apps') == nil, 'a page that is not ready yet waits for its ready handshake')
step(2)   -- volume tick
local v = last('dui1', 'volume'); assert(v and math.abs(v.volume - 0.5 * 0.64) < 1e-9, 'tv volume 0.5 x fade(3 m of 15) = 0.32')
drawn, solids = {}, {}; step(1)
assert(#drawn == 1 and drawn[1][1] == 101 and drawn[1][2] == 'screen_1', 'ready browser is drawn with its texture')
assert(#solids == 2, 'the not-ready one and the out-of-budget one stay solid')

-- state updates reach a ready browser; removal shuts it down and frees it
handlers['ziks-tv:state'](tv(K1, { view = 'playing', revision = 2, playing = true, videoUrl = 'https://media.example.com/a.mp4' }))
assert(last('dui1', 'state').tv.revision == 2 and last('dui1', 'state').tv.videoUrl)
handlers['ziks-tv:removed'](K1)
assert(last('dui1', 'shutdown') and TVPlayback.stateOf(K1) == nil)
step(2); local parked = false; for _, e in ipairs(log) do if e.kind == 'url' and e.url == 'about:blank' then parked = true end end
assert(parked, 'browser is parked (about:blank) for reuse')

-- walking away: out of the visible list -> kept for KeepSeconds (no flicker), then released
handlers['ziks-tv:state'](tv(K1))
vis = { entry(K1, 101, 3), entry(K3, 103, 4) }; step(2)
assert(TVPlayback.instanceFor(K1) ~= nil, 'K1 hosted again')
vis = { entry(K3, 103, 4) }
now = now + 3000; step(2)
assert(TVPlayback.instanceFor(K1) ~= nil, 'still held after 3 s out of sight')
now = now + 4000; step(2)
assert(TVPlayback.instanceFor(K1) == nil, 'released after KeepSeconds without being wanted')

-- volume follows distance: the player walks closer to K3
player = { x = 0, y = 0, z = 0 }; vis = { entry(K3, 103, 1.5) }; step(2)
nui.tvReady({ key = K3 }, function() end); step(2)
local d3 = TVPlayback.instanceFor(K3).browser.obj
assert(math.abs(last(d3, 'volume').volume - 0.5 * TVView.fade(1.5, 15)) < 1e-9)
vis = { entry(K3, 103, 30) }; step(2)   -- beyond hearing -> 0 (browser still around for a moment)
assert(last(d3, 'volume').volume == 0)

-- DUI page commands go to the server (page cannot choose another key), exit goes to the control module
nui.tvCmd({ key = K3, cmd = 'pause' }, function() end)
local e = serverEvents[#serverEvents]; assert(e[1] == 'ziks-tv:cmd' and e[2] == 'pause' and e[3] == K3 and type(e[4]) == 'table')
nui.tvCmd({ key = K3, cmd = 'seek', t = 12 }, function() end)
e = serverEvents[#serverEvents]; assert(e[4].t == 12 and e[4].key == nil and e[4].cmd == nil, 'data = the other fields only')
local exited = false; TVControl = { exit = function() exited = true end }
nui.tvCmd({ key = K3, cmd = 'exit' }, function() end); assert(exited, 'exit is handled locally')
local n = #serverEvents; nui.tvCmd({ key = 5, cmd = 'pause' }, function() end); nui.tvCmd({ cmd = 5 }, function() end); assert(#serverEvents == n, 'garbage is ignored')

-- force(): a TV that is being controlled gets a browser even when the budget is full of nearer TVs
handlers['ziks-tv:snapshot']({ tv(K1), tv(K2), tv(K3) })
vis = { entry(K1, 101, 3), entry(K2, 102, 6), entry(K3, 103, 9) }
TVPlayback.force(K3); step(2)
assert(TVPlayback.instanceFor(K3) ~= nil, 'forced TV hosted although it is the third')
TVPlayback.unforce(K3); now = now + 7000; step(2)
assert(TVPlayback.instanceFor(K3) == nil, 'released again once unforced and unwanted')

-- interior gate: a TV in another interior shows nothing and is silent at once (browser released after KeepSeconds)
handlers['ziks-tv:snapshot']({ tv(K1) })
local inFlat = entry(K1, 101, 3); inFlat.interior = 71; inFlat.room = 1
vis = { inFlat }; meNow = { interior = 71, room = 1 }; step(2)
local g = TVPlayback.instanceFor(K1); assert(g ~= nil, 'player inside: the TV is hosted')
nui.tvReady({ key = K1 }, function() end); step(2)
assert(last(g.browser.obj, 'volume').volume > 0, 'audible inside')
meNow = { interior = 0, room = 0 }; drawn, solids = {}, {}; step(2)
assert(#drawn == 0 and #solids == 0, 'player outside, TV inside: nothing drawn')
assert(last(g.browser.obj, 'volume').volume == 0, 'and silent')
meNow = { interior = 72, room = 1 }; now = now + 7000; step(2)
assert(TVPlayback.instanceFor(K1) == nil, 'other flat for longer than KeepSeconds: released')
meNow = { interior = 0, room = 0 }

-- snapshot replaces everything; an empty snapshot turns hot off
handlers['ziks-tv:snapshot']({}); step(2)
assert(TVClient.hot == false and TVPlayback.stateOf(K3) == nil)

-- a LOCKED, switched-off TV being opened: no server state, but the player at it needs a browser for the PIN prompt
do
    vis = { entry(K1, 101, 3) }; serverEvents = {}
    step(2); assert(TVPlayback.instanceFor(K1) == nil and TVClient.hot == false, 'off and not forced: no browser, no scan')
    TVPlayback.force(K1); step(2)
    assert(TVPlayback.instanceFor(K1) ~= nil and TVClient.hot == true, 'forced without state: it gets a browser (for the PIN prompt)')
    drawn, solids = {}, {}; nui.tvReady({ key = K1 }, function() end); step(2)
    assert(#drawn > 0 and drawn[1][2] ~= nil, 'and the prompt is drawn on the TV')
    assert(last(TVPlayback.instanceFor(K1).browser.obj, 'state') == nil, 'no TV state was invented for it')
    TVPlayback.unforce(K1); now = now + 7000; step(2)
    assert(TVPlayback.instanceFor(K1) == nil and TVClient.hot == false, 'no longer controlled: browser freed, idle again')
end

-- per-TV volume radius (admin setting): the sound fades over it instead of Config.HearDistance
do
    handlers['ziks-tv:snapshot']({}); step(2)
    vis = { entry(K1, 101, 6) }
    meNow = { interior = 0, room = 0 }
    handlers['ziks-tv:snapshot']({ tv(K1, { hear = 30 }) }); step(2)
    local g = TVPlayback.instanceFor(K1); assert(g, 'hosted'); nui.tvReady({ key = K1 }, function() end); step(3)
    assert(math.abs(last(g.browser.obj, 'volume').volume - 0.5 * TVView.fade(6, 30)) < 1e-9, 'radius 30 m: 6 m away is louder than with the default 15 m')
    handlers['ziks-tv:snapshot']({ tv(K1, { hear = 4 }) }); step(3)
    assert(last(g.browser.obj, 'volume').volume == 0, 'radius 4 m: 6 m away is silent')
    handlers['ziks-tv:snapshot']({ tv(K1) }); step(3)
    assert(math.abs(last(g.browser.obj, 'volume').volume - 0.5 * TVView.fade(6, 15)) < 1e-9, 'no radius: Config.HearDistance')
    handlers['ziks-tv:snapshot']({}); step(2)
end

-- per-TV draw distance (admin setting): a short one hides a TV that is nearer than the default range, a long one reaches beyond it
do
    handlers['ziks-tv:snapshot']({}); step(2)
    vis = { entry(K1, 101, 6) }
    handlers['ziks-tv:snapshot']({ tv(K1, { range = 4 }) }); step(2)
    assert(TVPlayback.instanceFor(K1) == nil, 'range 4 m: a TV 6 m away is not hosted or drawn')
    handlers['ziks-tv:snapshot']({ tv(K1) }); step(2)
    assert(TVPlayback.instanceFor(K1) ~= nil, 'no range set: the default applies')
    vis = { entry(K1, 101, 20) }
    handlers['ziks-tv:snapshot']({ tv(K1, { range = 30 }) }); step(2)
    assert(TVPlayback.instanceFor(K1) ~= nil and TVClient.scanRange == 30, 'range 30 m: drawn at 20 m and the scan reaches that far')
    handlers['ziks-tv:snapshot']({ tv(K1) }); step(2)
    handlers['ziks-tv:snapshot']({}); step(2)
end

-- access commands from the page go to their own server event; only known actions, data must be a table
do
    serverEvents = {}
    nui.tvCmd({ key = K1, cmd = 'access:redeem', data = { pin = '0739' } }, function() end)
    assert(serverEvents[1][1] == 'ziks-tv:access' and serverEvents[1][2] == 'redeem' and serverEvents[1][3] == K1 and serverEvents[1][4].pin == '0739', 'redeem goes to the access event')
    for _, a in ipairs({ 'save', 'regen', 'revoke', 'leave' }) do nui.tvCmd({ key = K1, cmd = 'access:' .. a, data = {} }, function() end); assert(serverEvents[#serverEvents][2] == a) end
    local n = #serverEvents
    nui.tvCmd({ key = K1, cmd = 'access:evil', data = {} }, function() end); nui.tvCmd({ key = K1, cmd = 'access:status', data = {} }, function() end); nui.tvCmd({ key = K1, cmd = 'access:', data = {} }, function() end)
    assert(#serverEvents == n, 'unknown access actions are dropped (status/release belong to the client code only)')
    nui.tvCmd({ key = K1, cmd = 'access:save', data = 'x' }, function() end); assert(type(serverEvents[#serverEvents][4]) == 'table', 'data is always a table')
    nui.tvCmd({ key = K1, cmd = 'pause' }, function() end); assert(serverEvents[#serverEvents][1] == 'ziks-tv:cmd', 'normal commands are unchanged')
end
print('playback tests passed')
