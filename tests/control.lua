-- control mode: prompt, power-on, camera square to the screen, invisible NUI input catcher -> DUI mouse/keys (fake natives)
local threads, nui, nuiMsgs, serverEvents, handlers, cams, texts, focus = {}, {}, {}, {}, {}, {}, {}, { false, false }
local duiMouse, duiMsgs, radar, frozen = {}, {}, true, false
Config = { UseRange = 5, TargetRange = 2.5, ScreenWidth = 1280, ScreenHeight = 720, MaxActive = 2, Range = 12 }
local blobs = {}
_G.json = { encode = function(t) blobs[#blobs + 1] = t; return '#' .. #blobs end }
function RegisterNetEvent(n, f) handlers[n] = f end
local commands, keymaps = {}, {}
function RegisterCommand(n, f) commands[n] = f end
function RegisterKeyMapping(cmd, _, dev, key) keymaps[cmd] = dev .. ':' .. key end
function AddEventHandler(n, f) handlers[n] = f end
function RegisterNUICallback(n, f) nui[n] = f end
-- ziks-tv:access requests are answered at once by a fake server: accessAnswer(key, action) -> status | nil, message
local accessEvents, accessAnswer = {}, function() return { allowed = true, locked = false } end
function TriggerServerEvent(n, ...)
    if n == 'ziks-tv:access' then
        local action, key, data = ...
        accessEvents[#accessEvents + 1] = { action, key, data }
        if handlers['ziks-tv:access'] then
            if action == 'release' then handlers['ziks-tv:access']({ key = key, action = action, ok = true })
            else
                local status, message = accessAnswer(key, action)
                handlers['ziks-tv:access']({ key = key, action = action, ok = status ~= nil, access = status, message = message })
            end
        end
        return
    end
    serverEvents[#serverEvents + 1] = { n, ... }
end
function GetCurrentResourceName() return 'ziks-tv' end
function CreateThread(f) threads[#threads + 1] = coroutine.create(f) end
function Wait() coroutine.yield() end
local now = 1000
function GetGameTimer() return now end
function PlayerPedId() return 1 end
local player = { x = 6, y = -2, z = 0 }
function GetEntityCoords() return player end
function DoesEntityExist() return true end
function GetEntityModel() return 0 end
function IsEntityDead() return false end
function GetOffsetFromEntityInWorldCoords(e, x, y, z) return { x = 6 + x, y = 0 + y, z = 0 + z } end
-- cameras
function CreateCam() cams[#cams + 1] = { alive = true }; return #cams end
function SetCamCoord(c, x, y, z) cams[c].pos = { x, y, z } end
function PointCamAtCoord(c, x, y, z) cams[c].at = { x, y, z } end
function SetCamFov(c, f) cams[c].fov = f end
function RenderScriptCams(on) cams.rendering = on end
function DestroyCam(c) cams[c].alive = false end
function GetAspectRatio() return 16 / 9 end
function DisplayRadar(on) radar = on end
function FreezeEntityPosition(_, on) frozen = on end
function SetEntityLocallyInvisible() end
function SetNuiFocus(a, b) focus = { a, b } end
function SendNUIMessage(m) nuiMsgs[#nuiMsgs + 1] = m end
-- project world -> window: the screen occupies x 0.2..0.8, y 0.1..0.7 of the window (corners given in screen order)
function GetScreenCoordFromWorldCoord(x, y, z)
    local u = (x - (6 - 0.8)) / 1.6        -- tl.x = 5.2 .. tr.x = 6.8
    local v = ((0.45 + 0.45) - z) / 0.9     -- top z = 0.9 .. bottom z = 0
    return true, 0.2 + u * 0.6, 0.1 + v * 0.6
end
-- dui
function SendDuiMouseMove(d, x, y) duiMouse[#duiMouse + 1] = { 'move', d, x, y } end
function SendDuiMouseDown(d, b) duiMouse[#duiMouse + 1] = { 'down', d, b } end
function SendDuiMouseUp(d, b) duiMouse[#duiMouse + 1] = { 'up', d, b } end
-- text / controls for the prompt
function SetTextFont() end function SetTextScale() end function SetTextColour() end function SetTextOutline() end
function SetTextCentre() end function SetTextEntry(s) end function DrawText() texts[#texts + 1] = 'drawn' end
function AddTextComponentString(s) texts[#texts + 1] = s end
function SetDrawOrigin() end function ClearDrawOrigin() end
local disabled, cursorFrames, sprite = {}, 0, nil
local axes, jp, jr = {}, {}, {}
function DisableControlAction(_, c) disabled[c] = true end function DisableAllControlActions() end
function SetMouseCursorActiveThisFrame() cursorFrames = cursorFrames + 1 end
function SetMouseCursorSprite(n) sprite = n end
function GetDisabledControlNormal(_, c) return axes[c] or 0 end
function IsDisabledControlJustPressed(_, c) return jp[c] == true end
function IsDisabledControlJustReleased(_, c) return jr[c] == true end
local pressed = {}
local oxCalls, targetState = {}, 'started'
GlobalState = { ['ziks-tv:screens'] = { prop_tv_flat_01 = { x = 0, y = 0, z = 0.45, w = 1.6, h = 0.9, tilt = 0, heading = 0 } } }
function AddStateBagChangeHandler(k, _, f) handlers['bag:' .. k] = f end
function SetTimeout(_, f) f() end
function GetResourceState(n) return n == 'ox_target' and targetState or 'missing' end
exports = { ox_target = { addModel = function(_, models, opts) oxCalls[#oxCalls + 1] = { 'add', models, opts } end,
    removeModel = function(_, models, names) oxCalls[#oxCalls + 1] = { 'remove', models, names } end } }
function IsControlJustPressed(_, k) return pressed[k] == true end
function SetNotificationTextEntry() end function AddTextComponentSubstringPlayerName(m) texts[#texts + 1] = 'notify:' .. m end function DrawNotification() end

TVLocale = dofile('shared/locale.lua')
TVCore, TVQuad, TVView = dofile('shared/core.lua'), dofile('shared/quad.lua'), dofile('shared/view.lua')
-- a 1.6 x 0.9 screen centred at (6, 0, 0.45) facing -y; the player stands in front at (6,-2)
local quad = TVQuad.make({ x = 0, y = 0, z = 0.45, w = 1.6, h = 0.9, tilt = 0, heading = 0 }, 0)
local KEY = 'prop_tv_flat_01@12,0,0'
local vis = { { entity = 101, key = KEY, dist = 2, quad = quad, model = 'prop_tv_flat_01' } }
local tvState = nil
local inst = nil
local forcedKeys = {}
TVClient = { me = function() return { interior = 0, room = 0 } end, allowed = function(v, me) return v.interior == nil end, visible = function() return vis end, notify = function(m) texts[#texts + 1] = 'notify:' .. m end }
TVPlayback = { stateOf = function() return tvState end, instanceFor = function() return inst end,
    force = function(k) forcedKeys[k] = true end, unforce = function(k) forcedKeys[k] = nil end }
TVClient.pool = function() return { send = function(_, b, msg) duiMsgs[#duiMsgs + 1] = msg end } end
assert(loadfile('client/control.lua'))()
local function step(n) for _ = 1, n or 1 do for _, co in ipairs(threads) do if coroutine.status(co) == 'suspended' then assert(coroutine.resume(co)) end end end end
local function lastMsg(action) local r; for _, m in ipairs(duiMsgs) do if m.action == action then r = m end end; return r end
local function nuiAction(a) for i = #nuiMsgs, 1, -1 do if nuiMsgs[i].action == a then return nuiMsgs[i] end end end
local function res() local r; return function(x) r = x end, function() return r end end

-- no [E] prompt any more: pressing E near a TV does nothing
pressed[38] = true; step(3); pressed[38] = nil
assert(#serverEvents == 0 and not TVControl.active(), 'E no longer opens a TV')

-- ox_target: one eye option on every configured model, registered once the resource is up
step(2)
local add; for _, c in ipairs(oxCalls) do if c[1] == 'add' then add = c end end
assert(add and add[2][1] == 'prop_tv_flat_01' and #add[2] == 1, 'eye registered on the configured model')
local opt = add[3][1]; assert(opt.name == 'ziks-tv:use' and opt.distance == 2.5 and type(opt.onSelect) == 'function', 'option: name, 2.5 m, onSelect')
assert(type(add[3][1].canInteract) == 'function', 'eye has canInteract')
local realIsTv = TVClient.isTv
TVClient.isTv = function(e) return e == 101 end
assert(add[3][1].canInteract(101) == true and add[3][1].canInteract(5) == false, 'eye only on a TV model')
TVClient.isTv = realIsTv
handlers['bag:ziks-tv:screens']()   -- screens changed: old option removed, new one added (no duplicates)
assert(oxCalls[#oxCalls][1] == 'add' and oxCalls[#oxCalls - 1][1] == 'remove', 'sync = remove then add')

-- tv_remote item (ox_inventory client event): nearest TV within 5 m in the same interior; says WHY when it cannot
local function remote() texts = {}; handlers['ziks-tv:useRemote'](); step(2) end
local function said(m, why) assert(#serverEvents == 0 and texts[#texts] == 'notify:' .. m, why .. ' (got ' .. tostring(texts[#texts]) .. ')') end
vis[1].dist = 9; remote(); said('Too far from the TV.', 'remote: too far')
vis[1].dist = 5.1; remote(); said('Too far from the TV.', 'remote: not beyond 5 m')
vis[1].dist = 2; vis[1].interior = 71; remote(); said('The TV is in another room', 'remote: other interior'); vis[1].interior = nil
local savedVis = vis; vis = {}; remote(); said('No TV in range', 'remote: no configured TV near'); vis = savedVis
vis[1].dist = 4.9; handlers['ziks-tv:useRemote'](); step(2)
assert(serverEvents[#serverEvents][2] == 'power', 'remote works at 4.9 m (radius 5 m)')
serverEvents = {}; vis[1].dist = 2
step(60)   -- let the power-on wait time out
-- from behind / the side of the screen it still works (the camera goes to the front)
local savedPlayer = player; player = { x = 6, y = 4, z = 0 }; handlers['ziks-tv:useRemote'](); step(2)
assert(serverEvents[#serverEvents][2] == 'power', 'remote: from behind the screen still works'); player = savedPlayer
serverEvents = {}; step(60)

-- the eye on a TV that is off: asks the server to power it on, nothing else yet
opt.onSelect({ entity = 999 }); step(8); assert(#serverEvents == 0 and texts[#texts] == 'notify:This TV is not set up', 'eye on an unknown entity')
-- first click: the entity is not resolvable yet (stale handle / cold scan); a short retry finds it -> no notification
do
    local calls = 0; texts = {}
    TVClient.adopt = function(e) calls = calls + 1; if calls >= 2 and e == 997 then return { entity = 997, key = KEY, dist = 2, quad = quad, model = 'prop_tv_flat_01' } end end
    opt.onSelect({ entity = 997 }); step(8)
    assert(calls >= 2 and #texts == 0 and serverEvents[#serverEvents][1] == 'ziks-tv:cmd', 'first-click miss is retried, no error shown')
    serverEvents = {}; step(60); TVClient.adopt = nil
end
-- a TV the pool scan does not list (map prop): adopted from the entity itself
TVClient.adopt = function(e) if e == 998 then return { entity = 998, key = KEY, dist = 2, quad = quad, model = 'prop_tv_flat_01' } end end
opt.onSelect({ entity = 998 }); step(2); assert(serverEvents[#serverEvents][1] == 'ziks-tv:cmd' and serverEvents[#serverEvents][3] == KEY, 'eye on an adopted map prop opens it')
serverEvents = {}; step(60)
-- ox_target wipes its target before onSelect: data.entity arrives nil/0; the entity canInteract saw is used instead
do
    local seen = 0; local oldAdopt = TVClient.adopt
    TVClient.adopt = function(e) seen = e; if e == 998 then return { entity = 998, key = KEY, dist = 2, quad = quad, model = 'prop_tv_flat_01' } end end
    add[3][1].canInteract(998); opt.onSelect({}); step(8)
    assert(seen == 998 and serverEvents[#serverEvents] and serverEvents[#serverEvents][2] == 'power', 'nil entity from ox_target: the canInteract entity is used')
    serverEvents = {}; step(60); seen = 0
    opt.onSelect({ entity = 0 }); step(8); assert(seen == 998, 'entity 0 too')
    serverEvents = {}; step(60); now = now + 6000; texts = {}; opt.onSelect({}); step(8)
    assert(texts[#texts] == 'notify:This TV is not set up', 'a stale canInteract entity (> 5 s) is not reused')
    serverEvents = {}; step(60)
end
TVClient.adopt = nil
vis[1].interior = 71; texts = {}; opt.onSelect({ entity = 101 }); step(2); assert(#serverEvents == 0 and texts[#texts] == 'notify:The TV is in another room', 'eye: other interior says so'); vis[1].interior = nil
opt.onSelect({ entity = 101 }); step(2)
assert(serverEvents[#serverEvents][1] == 'ziks-tv:cmd' and serverEvents[#serverEvents][2] == 'power' and serverEvents[#serverEvents][3] == KEY and serverEvents[#serverEvents][4].on == true)
assert(not TVControl.active(), 'not in control yet')

-- the state arrives and the page is ready -> session starts
tvState = { key = KEY, power = true, view = 'home', revision = 1, volume = 0.5 }
inst = { ready = true, browser = { obj = 'dui1' } }
step(4)
assert(TVControl.active() and forcedKeys[KEY], 'control session active and the TV forced to keep a browser')
local cam = cams[1]
assert(cam and cam.alive and cams.rendering == true and cam.fov == 40, 'scripted camera on')
assert(math.abs(cam.at[1] - 6) < 1e-9 and math.abs(cam.at[3] - 0.45) < 1e-9, 'looks at the screen centre')
assert(cam.pos[2] < 0 and math.abs(cam.pos[1] - 6) < 1e-9 and math.abs(cam.pos[3] - 0.45) < 1e-9, 'sits straight out in front of the screen')
local want = TVView.camDistance(1.6, 0.9, 40, 0.76, 16 / 9); assert(math.abs(-cam.pos[2] - want) < 1e-6, 'distance from camDistance')
assert(focus[1] == true and focus[2] == false and nuiAction('catch').on == true, 'NUI focus is keyboard-only (no NUI cursor), catcher on')
assert(lastMsg('control').native == true, 'page told to draw no cursor of its own')
assert(lastMsg('control').on == true, 'page told it is being controlled')
assert(radar == false and frozen == true, 'radar hidden, player held')

-- mouse = the GAME cursor (one cursor): position -> texture pixels, hand over the screen, arrow elsewhere, left click = down/up
axes[239], axes[240] = 0.5, 0.4; local f0 = cursorFrames; step(1)
assert(cursorFrames > f0 and sprite == 5, 'native cursor active, hand over the screen')
for _, c in ipairs({ 1, 2, 24, 25 }) do assert(disabled[c], 'mouse control ' .. c .. ' disabled while controlling') end
local m = duiMouse[#duiMouse]; assert(m[1] == 'move' and m[2] == 'dui1' and m[3] == 640 and m[4] == 360, 'centre -> 640,360')
local n = #duiMouse; step(2); assert(#duiMouse == n, 'no move while the cursor does not move')
jp[24] = true; step(1); jp[24] = nil
assert(duiMouse[#duiMouse][1] == 'down' and duiMouse[#duiMouse][3] == 'left', 'left click = down')
jr[24] = true; step(1); jr[24] = nil; assert(duiMouse[#duiMouse][1] == 'up', 'release = up')
axes[239] = 0.0; n = #duiMouse; step(1)
assert(sprite == 1 and #duiMouse == n + 1 and duiMouse[#duiMouse][3] == 0 and duiMouse[#duiMouse][4] == 0, 'off the screen: arrow, one move to the corner clears hover')
step(2); assert(#duiMouse == n + 1, 'no more moves off the screen')
jp[24] = true; step(1); jp[24] = nil; assert(duiMouse[#duiMouse][1] ~= 'down', 'a click outside the screen is ignored')
axes[239] = 0.5

-- while a video plays the cursor hides after 3.5 s of no input, and comes back on movement
tvState.view = 'playing'; step(1); local fp = cursorFrames; step(1); assert(cursorFrames > fp, 'visible right after input')
now = now + 4000; step(1); fp = cursorFrames; step(2); assert(cursorFrames == fp, 'hidden after 3.5 s idle in the player')
axes[1] = 0.01; step(1); axes[1] = nil; assert(cursorFrames > fp, 'mouse movement brings it back')
-- mouse wheel = volume: read as the game control (even while the cursor is hidden) and as a key mapping; one notch counts once
assert(disabled[241] and disabled[242], 'the wheel controls are taken (no weapon wheel / zoom while on a TV)')
duiMsgs = {}; jp[241] = true; step(1); jp[241] = nil; assert(#duiMsgs >= 1 and lastMsg('wheel').dir == 1, 'wheel up -> page (cursor hidden, video playing)')
jp[242] = true; step(1); jp[242] = nil; assert(lastMsg('wheel').dir == -1, 'wheel down -> page')
duiMsgs = {}; jp[241] = true; step(1); jp[241] = nil; commands['ziks_tv_vol_up'](); local wheels = 0; for _, m in ipairs(duiMsgs) do if m.action == 'wheel' then wheels = wheels + 1 end end
assert(wheels == 1, 'the same notch seen by the control and by the key mapping is sent once')
now = now + 100; duiMsgs = {}; commands['ziks_tv_vol_down'](); assert(lastMsg('wheel').dir == -1, 'the key mapping alone works too')
assert(keymaps.ziks_tv_vol_up == 'MOUSE_WHEEL:IOM_WHEEL_UP' and keymaps.ziks_tv_vol_down == 'MOUSE_WHEEL:IOM_WHEEL_DOWN')
tvState.view = 'home'

-- keys and paste are forwarded to the page
nui.tvKey({ key = 'ArrowRight' }, function() end); assert(lastMsg('key').key == 'ArrowRight')
nui.tvKey({ key = 'a' }, function() end); assert(lastMsg('key').key == 'a')
nui.tvKey({ key = 'c', ctrl = true }, function() end); assert(lastMsg('key').key == 'a', 'other ctrl combos are not typed')
nui.tvPaste({ text = 'https://example.com/a.mp4' }, function() end); assert(lastMsg('paste').text == 'https://example.com/a.mp4')
nui.tvPaste({ text = ('x'):rep(5000) }, function() end); assert(#lastMsg('paste').text == 512, 'paste is capped')
nui.tvKey({ key = 5 }, function() end); nui.tvPaste({ text = 5 }, function() end)

-- the page asks to exit (Escape at home) -> everything is put back
TVControl.exit()
step(2); assert(not TVControl.active() and not cams[1].alive and cams.rendering == false, 'camera released (destroyed after the ease-out)')
assert(focus[1] == false and nuiAction('catch').on == false and lastMsg('control').on == false)
assert(radar == true and frozen == false and not forcedKeys[KEY], 'radar back, player free, browser no longer forced')
TVControl.exit()   -- idempotent
duiMsgs = {}; commands['ziks_tv_vol_up'](); assert(lastMsg('wheel') == nil, 'no TV in use: the wheel does nothing (and is not swallowed by this resource)')

-- Escape reaches Lua only when the page is not ready (safety hatch so nobody is stuck behind a dead page)
opt.onSelect({ entity = 101 }); step(4)
assert(TVControl.active(), 'session again (TV already on, no power command needed)')
inst.ready = false
nui.tvKey({ key = 'Escape' }, function() end); assert(not TVControl.active(), 'Escape exits when the page is not ready')

-- the TV switching off under us ends the session
inst.ready = true; handlers['ziks-tv:useRemote'](); step(4); assert(TVControl.active())
tvState = nil; step(3); assert(not TVControl.active(), 'TV powered off -> session ends')

-- ===== playlist + history: sent to the page of the TV being controlled, wiped when it ends =====
do
    tvState = { key = KEY, power = true, view = 'home', revision = 9, volume = 0.5 }; inst = { ready = true, browser = { obj = 'dui1' } }
    accessAnswer = function() return { allowed = true, locked = false } end
    local snap = { key = KEY, queue = { items = { { kind = 'url', value = 'https://example.com/a.mp4' } }, repeatOn = false }, history = { link = {} } }
    handlers['ziks-tv:lists'](snap)                                   -- arrives right after the status, before the session starts
    duiMsgs = {}; opt.onSelect({ entity = 101 }); step(6)
    assert(TVControl.active(), 'session started')
    local order = {}; for _, m in ipairs(duiMsgs) do order[#order + 1] = m.action end
    local li, ci; for i, a in ipairs(order) do if a == 'lists' and not li then li = i end; if a == 'control' and not ci then ci = i end end
    assert(li and ci and li < ci, 'the page has the lists before control starts'); assert(lastMsg('lists').lists.queue.items[1].value == 'https://example.com/a.mp4')
    duiMsgs = {}; snap.queue.items[2] = { kind = 'url', value = 'https://example.com/b.mp4' }; handlers['ziks-tv:lists'](snap)
    assert(#lastMsg('lists').lists.queue.items == 2, 'changes while controlling reach the page')
    handlers['ziks-tv:lists']({ key = 5 }); handlers['ziks-tv:lists']('junk')
    TVControl.exit(); step(2); duiMsgs = {}
    opt.onSelect({ entity = 101 }); step(6); assert(lastMsg('lists') == nil, 'wiped with the session: the next session starts without old lists')
    TVControl.exit(); step(2)
end

-- ===== a LOCKED TV (access control) =====
-- a player without access gets the PIN prompt on the screen: no power-on, no TV state needed, the server decides everything
do
    serverEvents, accessEvents, duiMsgs = {}, {}, {}
    tvState = nil; inst = { ready = true, browser = { obj = 'dui1' } }; texts = {}
    accessAnswer = function() return { allowed = false, locked = true } end
    opt.onSelect({ entity = 101 }); step(8)
    assert(accessEvents[1][1] == 'status' and accessEvents[1][2] == KEY, 'the first thing asked is the access status')
    assert(TVControl.active() and forcedKeys[KEY], 'locked: the player still gets the (off) TV screen for the PIN prompt')
    assert(#serverEvents == 0, 'locked: a player without access never powers the TV on')
    local order = {}; for _, m in ipairs(duiMsgs) do if m.action == 'access' or m.action == 'control' then order[#order + 1] = m.action end end
    assert(order[1] == 'access' and order[2] == 'control', 'the page learns the status BEFORE control starts')
    local a = lastMsg('access'); assert(a.access.locked == true and a.access.allowed == false and a.ok == true and not a.access.pin)
    step(10); assert(TVControl.active(), 'a locked, switched-off TV does not end the session for lack of TV state')
    -- a wrong PIN: the page keeps the status and gets the message (translated by locale)
    handlers['ziks-tv:access']({ key = KEY, action = 'redeem', ok = false, message = 'Wrong PIN.' })
    a = lastMsg('access'); assert(a.ok == false and a.message == 'Wrong PIN.' and a.access.locked == true, 'wrong PIN: message to the page, status kept')
    assert(texts[#texts] ~= 'notify:Wrong PIN.', 'no toast while the page shows the error itself')
    -- a late "release" answer is never taken for a status answer
    handlers['ziks-tv:access']({ key = KEY, action = 'release', ok = true })
    -- the PIN is accepted: the server pushes the new status, the TV is switched on for the guest
    handlers['ziks-tv:access']({ key = KEY, action = 'redeem', ok = true, message = 'Access granted.', access = { allowed = true, locked = true, guest = true, remaining = 300, settings = true } })
    a = lastMsg('access'); assert(a.access.allowed == true and a.access.guest == true and a.message == 'Access granted.')
    assert(serverEvents[#serverEvents][1] == 'ziks-tv:cmd' and serverEvents[#serverEvents][2] == 'power' and serverEvents[#serverEvents][4].on == true, 'PIN accepted: the TV is powered on')
    step(3); assert(TVControl.active(), 'waits for the TV state to arrive')
    tvState = { key = KEY, power = true, view = 'home', revision = 2, volume = 0.5 }; step(3); assert(TVControl.active())
    -- the guest's five minutes run out while the TV plays: the page is told, the session stays (the PIN prompt shows again)
    handlers['ziks-tv:access']({ key = KEY, action = 'status', ok = true, access = { allowed = false, locked = true } })
    a = lastMsg('access'); assert(a.access.allowed == false and TVControl.active(), 'expiry reaches the open screen, no session end')
    TVControl.exit(); step(2)
    assert(accessEvents[#accessEvents][1] == 'release' and accessEvents[#accessEvents][2] == KEY, 'leaving releases the private status on the server')
    assert(not TVControl.active())

    -- locked TV that is ON, ordinary player: no power command, the prompt is shown over the playing TV
    serverEvents = {}; tvState = { key = KEY, power = true, view = 'playing', revision = 3, volume = 0.5 }
    opt.onSelect({ entity = 101 }); step(6); assert(TVControl.active() and #serverEvents == 0, 'locked + on: prompt, no command')
    TVControl.exit(); step(2)

    -- the server refuses the status (too far, not a TV): said once, no session, nothing left behind
    accessAnswer = function() return nil, 'Too far from the TV.' end
    texts = {}; accessEvents = {}; opt.onSelect({ entity = 101 }); step(6)
    assert(not TVControl.active() and texts[#texts] == 'notify:Too far from the TV.', 'refused status is told to the player')
    assert(accessEvents[#accessEvents][1] == 'release', 'and released again')
    -- no answer at all: the TV "did not respond"
    accessAnswer = function() return nil end
    local plain = TriggerServerEvent
    function TriggerServerEvent(n, ...) if n ~= 'ziks-tv:access' then return plain(n, ...) end local action, key = ...; accessEvents[#accessEvents + 1] = { action, key } end
    texts = {}; opt.onSelect({ entity = 101 }); step(60)
    assert(not TVControl.active() and texts[#texts] == 'notify:ziks-tv: the TV did not respond', 'no answer: the TV did not respond (got ' .. tostring(texts[#texts]) .. ')')
    TriggerServerEvent = plain
end
print('control tests passed')
