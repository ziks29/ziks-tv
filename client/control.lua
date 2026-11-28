-- ziks-tv control mode: aim at a TV, press E, the camera goes square to the screen and the screen's own
-- interface (in the DUI) is driven by an INVISIBLE full-window NUI page that only catches keys/paste
-- (html/catcher.html). Keys and paste are forwarded to the TV page as messages. The mouse is the GAME's own cursor (like ziks-parkmeter:
-- SetMouseCursorActiveThisFrame + the disabled mouse controls); its position is mapped to texture pixels and sent with SendDuiMouse*, so the
-- page gets real hover/click events. NUI focus is keyboard-only (no NUI cursor) and the page draws no cursor: exactly ONE cursor on screen.
-- Both work together: the arrows keep moving the focus, Space/Enter confirm.
-- Pattern from sd-computers (camera square to the prop's screen, client/computers/view.lua), but the UI stays in the DUI.
TVControl = {}
local M = TVControl

local FOV, FILL, EASE = 40.0, 0.76, 600
local MAX_PASTE = 512
local CURSOR_NORMAL, CURSOR_HAND = 1, 5
local MOUSE_CONTROLS = { 1, 2, 24, 25, 257, 140, 141, 142 }   -- look + attack/aim: the mouse only drives the cursor here
local CTRL_CURSOR_X, CTRL_CURSOR_Y, CTRL_CLICK = 239, 240, 24
local CTRL_SCROLL_UP, CTRL_SCROLL_DOWN = 241, 242        -- the mouse wheel: volume while using a TV
local CURSOR_HIDE_MS = 3500   -- while a video plays the cursor hides after this long without input (as before)

local session   -- { key, entity, cam, rect, tex, locked }
local accessState, accessReply = {}, {}
local listsState = {}                  -- key -> last playlist / history snapshot from the server   -- key -> last good private access status / last answer of the server
local starting = false
local ped

local function worldQuad(v)
    return TVQuad.place(function(p) return GetOffsetFromEntityInWorldCoords(v.entity, p.x, p.y, p.z) end, v.quad)
end

local function browserOf(key)
    local i = TVPlayback.instanceFor(key)
    return i, i and i.browser
end

local function sendPage(key, msg)
    local i, b = browserOf(key)
    if i and b then TVClient.pool():send(b, msg) end
end

-- ===== entry points =====
-- No [E] prompt any more. A TV is opened (1) with the ox_target eye on the prop, or (2) with the `tv_remote` item,
-- which works on the nearest TV in front of the player within Config.UseRange (5 m).
-- Why a TV cannot be used, so the message says what is wrong (not one vague "no TV in range").
local REASON = { none = 'No TV in range', far = 'Too far from the TV.', room = 'The TV is in another room' }

---Nearest usable TV within UseRange (in the player's interior). A TV the player faces is preferred, but standing beside
---or behind it still works: the camera goes to the front of the screen anyway.
---Returns v, or nil + reason key.
local function candidate()
    if TVClient.scanNow then TVClient.scanNow() end   -- the list is not kept warm while every TV is off
    local p = GetEntityCoords(PlayerPedId())
    local me = TVClient.me()
    local range = Config.UseRange or 5.0
    local anyNear, inRange, back
    for _, v in ipairs(TVClient.visible()) do
        if DoesEntityExist(v.entity) then
            anyNear = anyNear or v
            if v.dist <= range then
                inRange = inRange or v
                if TVClient.allowed(v, me) then
                    local q = worldQuad(v)
                    if TVQuad.facing(q.c, q.n, p) then return v end
                    back = back or v
                end
            end
        end
    end
    if back then return back end
    if inRange then return nil, 'room' end
    if anyNear then return nil, 'far' end
    return nil, 'none'
end

---Use the remote: nearest allowed TV within UseRange.
function M.useRemote()
    if session or starting then return false end
    local v, why = candidate()
    if not v then TVClient.notify(REASON[why or 'none']); return false end
    CreateThread(function() M.begin(v) end)
    return true
end
RegisterNetEvent('ziks-tv:useRemote', function() M.useRemote() end)

-- ===== session =====
function M.active() return session ~= nil end

local function pushAccess(key, reply)
    -- the page always gets the last GOOD status; a failed request only adds its message (e.g. a wrong PIN)
    sendPage(key, { action = 'access', access = accessState[key], ok = not reply or reply.ok ~= false,
        message = reply and reply.message and TVLocale.t(reply.message) or nil })
end

local function pushLists(key)
    if listsState[key] then sendPage(key, { action = 'lists', lists = listsState[key] }) end
end

local function releaseAccess(key)
    accessState[key], accessReply[key], listsState[key] = nil, nil, nil
    TriggerServerEvent('ziks-tv:access', 'release', key, {})
end

local function endSession()
    local s = session
    if not s then return end
    session = nil
    releaseAccess(s.key)
    pcall(sendPage, s.key, { action = 'control', on = false })
    SendNUIMessage({ action = 'catch', on = false })
    SetNuiFocus(false, false)
    RenderScriptCams(false, true, EASE, true, false)
    CreateThread(function() Wait(EASE + 100); DestroyCam(s.cam, false) end)
    DisplayRadar(true)
    FreezeEntityPosition(PlayerPedId(), false)
    TVPlayback.unforce(s.key)
end
M.exit = endSession

---A locked TV opened by a player without access: no power-on, the page shows the PIN prompt. Once the server says the
---player is allowed (PIN accepted), the TV is switched on like for anyone else.
local function unlock(s)
    s.locked = false
    if not TVPlayback.stateOf(s.key) then
        s.grace = GetGameTimer() + 5000
        TriggerServerEvent('ziks-tv:cmd', 'power', s.key, { on = true })
    end
end

-- playlist + history of the TV being controlled (sent when it is opened and whenever they change)
RegisterNetEvent('ziks-tv:lists', function(snap)
    if type(snap) ~= 'table' or type(snap.key) ~= 'string' then return end
    listsState[snap.key] = { queue = snap.queue, history = snap.history }
    if session and session.key == snap.key then pushLists(snap.key) end
end)

-- every answer of the server to a ziks-tv:access request lands here
RegisterNetEvent('ziks-tv:access', function(res)
    if type(res) ~= 'table' or type(res.key) ~= 'string' or res.action == 'release' then return end   -- a late 'release' answer must never count as a 'status' answer
    if res.ok and type(res.access) == 'table' then accessState[res.key] = res.access end
    accessReply[res.key] = res
    local s = session
    if s and s.key == res.key then
        pushAccess(res.key, res)
        local a = accessState[res.key]
        if a and a.allowed and s.locked then unlock(s) end
    elseif not starting and res.ok == false and res.message then
        TVClient.notify(res.message)
    end
end)

---One wheel notch (dir +1 up / -1 down) -> the page, which turns it into volume. The wheel is read two ways (the disabled game control, and a
---key mapping for setups where the game eats the control); the same notch seen by both counts once.
local lastWheel = { dir = 0, at = 0, src = '' }
function M.wheel(dir, src)
    local s = session
    if not s or not s.rect or (dir ~= 1 and dir ~= -1) then return false end
    local now = GetGameTimer()
    if lastWheel.dir == dir and lastWheel.src ~= src and now - lastWheel.at < 40 then return false end
    lastWheel = { dir = dir, at = now, src = src }
    sendPage(s.key, { action = 'wheel', dir = dir })
    return true
end
RegisterCommand('ziks_tv_vol_up', function() M.wheel(1, 'map') end, false)
RegisterCommand('ziks_tv_vol_down', function() M.wheel(-1, 'map') end, false)
RegisterKeyMapping('ziks_tv_vol_up', 'ziks-tv: volume up (mouse wheel, while using a TV)', 'MOUSE_WHEEL', 'IOM_WHEEL_UP')
RegisterKeyMapping('ziks_tv_vol_down', 'ziks-tv: volume down (mouse wheel, while using a TV)', 'MOUSE_WHEEL', 'IOM_WHEEL_DOWN')

---The game cursor over the TV screen -> DUI mouse events. Runs every frame while controlling.
---One cursor only: the native one (hand over the screen, arrow elsewhere). It hides while a video plays and nothing moves.
function M.mouseFrame(s)
    local i, b = browserOf(s.key)
    local now = GetGameTimer()
    for _, c in ipairs(MOUSE_CONTROLS) do DisableControlAction(0, c, true) end
    DisableControlAction(0, CTRL_SCROLL_UP, true); DisableControlAction(0, CTRL_SCROLL_DOWN, true)    -- no weapon switching / zoom while on the wheel
    if IsDisabledControlJustPressed(0, CTRL_SCROLL_UP) then M.wheel(1, 'ctl') end
    if IsDisabledControlJustPressed(0, CTRL_SCROLL_DOWN) then M.wheel(-1, 'ctl') end
    local moved = GetDisabledControlNormal(0, 1) ~= 0 or GetDisabledControlNormal(0, 2) ~= 0
    local clicked = IsDisabledControlJustPressed(0, CTRL_CLICK)
    if moved or clicked or s.held then s.lastInput = now end
    local tv = TVPlayback.stateOf(s.key)
    if tv and tv.view == 'playing' and now - (s.lastInput or now) > CURSOR_HIDE_MS then return end   -- hidden: no cursor, no work
    SetMouseCursorActiveThisFrame()
    if not (i and b and i.ready) then return end
    local px, py = TVView.mapMouse(s.rect, GetDisabledControlNormal(0, CTRL_CURSOR_X), GetDisabledControlNormal(0, CTRL_CURSOR_Y), Config.ScreenWidth, Config.ScreenHeight)
    if px then
        SetMouseCursorSprite(CURSOR_HAND)
        if not s.mouseOn or px ~= s.mx or py ~= s.my then s.mouseOn, s.mx, s.my = true, px, py; SendDuiMouseMove(b.obj, px, py) end
        if not s.held and clicked then s.held = true; SendDuiMouseDown(b.obj, 'left') end
    else
        SetMouseCursorSprite(CURSOR_NORMAL)
        if s.mouseOn then s.mouseOn, s.mx, s.my = false, nil, nil; SendDuiMouseMove(b.obj, 0, 0) end   -- clear :hover once
    end
    if s.held and IsDisabledControlJustReleased(0, CTRL_CLICK) then s.held = false; SendDuiMouseUp(b.obj, 'left') end
end

local function startSession(v, key, locked)
    local q = worldQuad(v)
    local dist = TVView.camDistance(v.quad.w, v.quad.h, FOV, FILL, GetAspectRatio(false))
    local cam = CreateCam('DEFAULT_SCRIPTED_CAMERA', true)
    SetCamCoord(cam, q.c.x + q.n.x * dist, q.c.y + q.n.y * dist, q.c.z + q.n.z * dist)
    PointCamAtCoord(cam, q.c.x, q.c.y, q.c.z)
    SetCamFov(cam, FOV)
    RenderScriptCams(true, true, EASE, true, false)
    DisplayRadar(false)
    FreezeEntityPosition(PlayerPedId(), true)
    session = { key = key, entity = v.entity, cam = cam, locked = locked == true }
    Wait(EASE)
    if session == nil or session.cam ~= cam then return end -- ended while the camera travelled

    -- where the screen sits in the window now that the camera is square to it
    local pts = {}
    for _, c in ipairs({ q.tl, q.tr, q.bl, q.br }) do
        local ok, sx, sy = GetScreenCoordFromWorldCoord(c.x, c.y, c.z)
        if ok then pts[#pts + 1] = { x = sx, y = sy } end
    end
    session.rect = TVView.rectFrom(pts)
    pushAccess(key, accessReply[key])                       -- before control: the page knows what to show at once
    pushLists(key)
    sendPage(key, { action = 'control', on = true, native = true })
    SetNuiFocus(true, false)   -- keyboard only: no NUI cursor; the mouse is the game cursor (mouseFrame)
    SendNUIMessage({ action = 'catch', on = true })
    session.lastInput = GetGameTimer()

    CreateThread(function()
        local mine = session
        while session == mine and mine ~= nil do
            Wait(0)
            local p = PlayerPedId()
            SetEntityLocallyInvisible(p)
            if mine.rect then M.mouseFrame(mine) end
            local waiting = mine.locked or (mine.grace and GetGameTimer() < mine.grace)   -- a locked TV that is off has no state yet
            if not DoesEntityExist(mine.entity) or (not TVPlayback.stateOf(mine.key) and not waiting) or IsEntityDead(p) then
                endSession()
                break
            end
        end
    end)
end

---Start controlling a visible TV (call inside a thread: it waits for the TV / page).
function M.begin(v)
    if session or starting then return end
    starting = true
    local key = v.key
    local ok, err = pcall(function()
        -- 1. may this player control the TV? (the server answers with the player's PRIVATE status)
        accessReply[key] = nil
        TriggerServerEvent('ziks-tv:access', 'status', key, {})
        local waited = 0
        while not accessReply[key] and waited < 40 do Wait(50); waited = waited + 1 end
        local reply = accessReply[key]
        if not reply then TVClient.notify('ziks-tv: the TV did not respond'); return end
        if not reply.ok then TVClient.notify(reply.message or 'Invalid request.'); releaseAccess(key); return end
        local locked = type(accessState[key]) == 'table' and accessState[key].allowed == false
        if not locked and not TVPlayback.stateOf(key) then
            TriggerServerEvent('ziks-tv:cmd', 'power', key, { on = true })
            local tries = 0
            while not TVPlayback.stateOf(key) and tries < 40 do Wait(50); tries = tries + 1 end
            if not TVPlayback.stateOf(key) then TVClient.notify('ziks-tv: the TV did not respond'); return end
        end
        TVPlayback.force(key)
        local tries, i = 0, nil
        repeat
            i = TVPlayback.instanceFor(key)
            if i and i.ready then break end
            Wait(50); tries = tries + 1
        until tries >= 60
        if not (i and i.ready) then TVPlayback.unforce(key); releaseAccess(key); TVClient.notify('ziks-tv: the TV screen is not ready'); return end
        startSession(v, key, locked)
    end)
    starting = false
    if not ok then print('[ziks-tv] control error: ' .. tostring(err)); endSession(); releaseAccess(key) end
end

---The page of the controlled TV (re)loaded: tell it it is being controlled.
function M.onReady(key)
    if session and session.key == key then
        pushAccess(key, accessReply[key])
        pushLists(key)
        sendPage(key, { action = 'control', on = true, native = true })
    end
end

-- ===== ox_target eye on every configured TV model =====
local targetModels = {}   -- names currently registered
local function targetOn() return type(GetResourceState) == 'function' and GetResourceState('ox_target') == 'started' end

-- ox_target closes its eye before it calls onSelect (setActive(false) + Wait(0)) and its loop wipes currentTarget in
-- that frame, so the entity in `data` can be nil/0 (the first-click error). canInteract still sees the right entity
-- every few frames while the eye is up: remember it and use it when `data.entity` is not usable.
local eye = { entity = nil, at = 0 }
local function eyeEntity(entity)
    if type(entity) == 'number' and entity ~= 0 and DoesEntityExist(entity) then return entity end
    if eye.entity and GetGameTimer() - eye.at < 5000 then return eye.entity end
    return entity
end

local function targetSelect(data)
    if session or starting or type(data) ~= 'table' then return end
    local entity = eyeEntity(data.entity)
    CreateThread(function()
        local found
        -- the first eye click right after aiming often misses (entity handle / pool scan not ready yet): retry shortly
        for attempt = 1, 4 do
            -- build the entry from the entity itself (works for map props the pool scan never lists) ...
            if TVClient.adopt then found = TVClient.adopt(entity) end
            -- ... else fall back to the scan
            if not found then
                if TVClient.scanNow then TVClient.scanNow() end
                for _, v in ipairs(TVClient.visible()) do
                    if v.entity == entity then found = v; break end
                end
            end
            if found then break end
            if attempt < 4 then Wait(100) end
        end
        if not found then
            print(('[ziks-tv] eye: entity %s is not a configured TV (model %s, exists %s)'):format(tostring(entity),
                tostring(type(entity) == 'number' and GetEntityModel(entity) or nil),
                tostring(type(entity) == 'number' and DoesEntityExist(entity) or false)))
            TVClient.notify('This TV is not set up'); return
        end
        if session or starting then return end
        if not TVClient.allowed(found, TVClient.me()) then TVClient.notify(REASON.room); return end
        M.begin(found)
    end)
end

local function syncTargets()
    if not targetOn() then targetModels = {}; return end
    local want = {}
    for model, spec in pairs(type(GlobalState['ziks-tv:screens']) == 'table' and GlobalState['ziks-tv:screens'] or {}) do
        if TVCore.validModel(model) and TVCore.validSpec(spec) then want[#want + 1] = model end
    end
    pcall(function() exports.ox_target:removeModel(targetModels, 'ziks-tv:use') end)
    targetModels = want
    if #want == 0 then return end
    pcall(function()
        exports.ox_target:addModel(want, { {
            name = 'ziks-tv:use', label = 'Use TV', icon = 'fa-solid fa-tv',
            distance = Config.TargetRange or 2.5, onSelect = targetSelect,
            -- like sd-computers: the eye only shows on a real TV model, so onSelect can trust the entity
            canInteract = function(entity)
                if TVClient.isTv and not TVClient.isTv(entity) then return false end
                eye.entity, eye.at = entity, GetGameTimer()
                return true
            end,
        } })
    end)
end
M.syncTargets = syncTargets

AddStateBagChangeHandler('ziks-tv:screens', 'global', function() SetTimeout(0, syncTargets) end)
AddEventHandler('onClientResourceStart', function(res)
    if res == 'ox_target' or res == GetCurrentResourceName() then SetTimeout(500, syncTargets) end
end)
CreateThread(function() Wait(1000); syncTargets() end)

-- ===== invisible NUI catcher -> DUI =====
RegisterNUICallback('tvKey', function(data, cb)
    cb({ ok = true })
    if not session or type(data) ~= 'table' or type(data.key) ~= 'string' then return end
    local i = browserOf(session.key)
    if data.key == 'Escape' and not (i and i.ready) then endSession(); return end -- safety hatch: dead page
    if data.ctrl then return end
    session.lastInput = GetGameTimer()
    sendPage(session.key, { action = 'key', key = data.key })
end)

RegisterNUICallback('tvPaste', function(data, cb)
    cb({ ok = true })
    if not session or type(data) ~= 'table' or type(data.text) ~= 'string' then return end
    sendPage(session.key, { action = 'paste', text = data.text:sub(1, MAX_PASTE) })
end)

AddEventHandler('onResourceStop', function(res)
    if res == GetCurrentResourceName() and session then
        SetNuiFocus(false, false); RenderScriptCams(false, false, 0, true, false); DisplayRadar(true)
        FreezeEntityPosition(PlayerPedId(), false)
    end
end)

return M
