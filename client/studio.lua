-- /tvtool (studio): the screen rectangle is DRAWN with the mouse instead of measured.
-- The model is stood on its own high above the map in front of a plain backdrop and a camera that looks at it square
-- on. Drag a box over the glass (corner to corner), move it, or pull its edges and corners; the wheel pushes it into
-- the prop or out of it; the test picture is drawn in the box exactly as it will be in the world. Enter saves and goes
-- straight to the next model that has no screen yet.
-- The maths is in shared/screener.lua (tested); this file is the natives side: spawn, camera, cursor, drawing, keys.
TVStudio = {}

local FOV, CLIP, NEAR = 35.0, 0.03, 0.05
local NUDGE, DEPTH, LEAN, COARSE, FINE = 0.001, 0.0005, 0.2, 10.0, 0.1
local SIDE, LOOK, REACH_MIN = 75.0, 6.0, 0.004
local COL = { line = { 237, 237, 239 }, hot = { 62, 207, 115 }, backdrop = { 96, 102, 114 }, accent = { 229, 72, 77 } }
local C = {
    enter = 191, back = 194, pause = 200, pauseAlt = 322, shift = 21, ctrl = 36, alt = 19,
    up = 172, down = 173, left = 174, right = 175,
    leanBack = 44, leanForward = 38,          -- Q, E
    front = 23, side = 0,                     -- F, V
    snap = 47, turn = 45, picture = 74,       -- G, R, H
    undo = 20, copy = 26,                     -- Z, C
    reset = 178, resetAlt = 214,              -- Delete
    lookX = 1, lookY = 2, talk = 249,
}

local S = TVScreener
local active = false
local ui, spec, prop, origin, cam, preview, pool = {}, nil, nil, nil, nil, nil, nil
local session = nil            -- { list, idx, done, model }

local function down(control) return IsControlPressed(0, control) or IsDisabledControlPressed(0, control) end
local function line(a, b, col) DrawLine(a.x, a.y, a.z, b.x, b.y, b.z, col[1], col[2], col[3], 255) end
local function patch(a, b, c, d, col, alpha)
    DrawPoly(a.x, a.y, a.z, b.x, b.y, b.z, c.x, c.y, c.z, col[1], col[2], col[3], alpha)
    DrawPoly(a.x, a.y, a.z, c.x, c.y, c.z, d.x, d.y, d.z, col[1], col[2], col[3], alpha)
    DrawPoly(c.x, c.y, c.z, b.x, b.y, b.z, a.x, a.y, a.z, col[1], col[2], col[3], alpha)
    DrawPoly(d.x, d.y, d.z, c.x, c.y, c.z, a.x, a.y, a.z, col[1], col[2], col[3], alpha)
end

-- ===== HUD (native text, same look as the in-world tool) =====
local function drawText(x, y, str, scale, r, g, b)
    SetTextFont(4); SetTextScale(0.0, scale or 0.32); SetTextColour(r or 244, g or 244, b or 245, 255)
    SetTextOutline(); SetTextEntry('STRING'); AddTextComponentString(str); DrawText(x, y)
end
local function hud(lines)
    local h = 0.026 * #lines + 0.02
    DrawRect(0.84, 0.975 - h / 2, 0.31, h, 11, 11, 12, 215)
    DrawRect(0.685, 0.975 - h / 2, 0.003, h, 229, 72, 77, 255)
    for i, l in ipairs(lines) do drawText(0.692, 0.975 - h + 0.008 + (i - 1) * 0.026, l.text, 0.3, l.r, l.g, l.b) end
end

-- ===== studio: one prop, one camera =====
local function clearProp()
    if prop and DoesEntityExist(prop) then TVClient.suppress(nil); DeleteEntity(prop) end
    prop = nil
end

local function frame(s) return S.frame(s, origin) end

---Sit the screen on whatever the prop has under its middle (first guess; the wheel does the rest). Returns true when it found a surface.
local function snapToSurface()
    local f = frame(spec)
    local best
    for _, at in ipairs({ { 0.0, 0.0 }, { -0.25, 0.0 }, { 0.25, 0.0 }, { 0.0, -0.25 }, { 0.0, 0.25 } }) do
        local p = S.add(f.c, S.add(S.mul(f.right, at[1] * spec.w), S.mul(f.up, at[2] * spec.h)))
        local from, to = S.add(p, S.mul(f.n, 0.75)), S.sub(p, S.mul(f.n, 0.75))
        local _, hit, where, _, entity = GetShapeTestResult(StartExpensiveSynchronousShapeTestLosProbe(from.x, from.y, from.z, to.x, to.y, to.z, 16, PlayerPedId(), 4))
        if hit == 1 and entity == prop and where then
            local out = S.dot(S.sub(where, f.c), f.n)
            if at[1] == 0.0 and at[2] == 0.0 then best = out; break end
            if not best or out > best then best = out end
        end
    end
    if not best then return false end
    spec = S.shift(spec, 0, 0, best)
    return true
end

local function note(text) ui.note, ui.noteAt = text, GetGameTimer() end

local function loadModel(name)
    clearProp()
    local hash = joaat(name)
    if IsModelInCdimage and not IsModelInCdimage(hash) then return false, 'model not found in the game files' end
    RequestModel(hash)
    local waited = 0
    while not HasModelLoaded(hash) do
        Wait(0); waited = waited + 1
        if waited > 300 then return false, 'model did not load' end
    end
    local pc = GetEntityCoords(PlayerPedId())
    local e = CreateObjectNoOffset(hash, pc.x, pc.y, math.max(pc.z + 150.0, 450.0), false, false, false)
    SetModelAsNoLongerNeeded(hash)
    if not e or e == 0 or not DoesEntityExist(e) then return false, 'could not create the prop' end
    SetEntityHeading(e, 0.0); FreezeEntityPosition(e, true); SetEntityLodDist(e, 500)
    Wait(100)       -- a moment to be solid: the first guess is sat on its surface
    if not DoesEntityExist(e) then return false, 'the prop disappeared' end
    prop = e
    local c = GetEntityCoords(e)
    origin = S.v(c.x, c.y, c.z)
    TVClient.suppress(e)

    local mn, mx = GetModelDimensions(hash)
    local saved = TVClient.specFor(name)
    local fit = S.fitDistance(mx.x - mn.x, mx.z - mn.z, GetAspectRatio(false), FOV)
    ui = { az = 0.0, el = 0.0, dist = fit, taz = 0.0, tel = 0.0, tdist = fit, fit = fit, picture = true, looking = ui.looking == true,
        drag = nil, hist = S.history(), pressed = false, released = false, radar = ui.radar, cursor = ui.cursor, repeatAt = {},
        saved = saved ~= nil }
    spec = saved and S.copy(saved) or S.firstGuess(mn, mx)
    if not saved then snapToSurface() end
    ui.first = S.copy(spec)
    ui.focus = frame(spec).c
    session.model = name
    return true
end

local function stepping(control)
    local now = GetGameTimer()
    if IsDisabledControlJustPressed(0, control) then ui.repeatAt[control] = now + 350; return true end
    if IsDisabledControlPressed(0, control) and ui.repeatAt[control] and now >= ui.repeatAt[control] then
        ui.repeatAt[control] = now + 45; return true
    end
    return false
end

local function remember(kind) S.remember(ui.hist, spec, false, kind, GetGameTimer()) end

-- ===== drawing =====
local function studioBackdrop(pos, fwd, right, up)
    local back = ui.dist + 4.0
    local c = S.add(pos, S.mul(fwd, back))
    local hh = math.tan(math.rad(FOV) / 2) * back * 1.4
    local hr, hu = S.mul(right, hh * GetAspectRatio(false)), S.mul(up, hh)
    patch(S.sub(S.sub(c, hr), hu), S.sub(S.add(c, hr), hu), S.add(S.add(c, hr), hu), S.add(S.sub(c, hr), hu), COL.backdrop, 255)
    local lamp = S.sub(S.add(pos, S.mul(up, ui.dist * 0.9)), S.mul(right, ui.dist * 0.7))
    DrawLightWithRange(lamp.x, lamp.y, lamp.z, 255, 255, 255, ui.dist * 2.0 + 3.0, 1.2)
end

-- the outline is drawn right in front of the camera, on the lines of sight to where the box really is, so a box
-- pushed too deep into the prop is never hidden by it
local function outline(f, pos, hot)
    local function near(p) return S.add(pos, S.mul(S.unit(S.sub(p, pos)), NEAR)) end
    local hr, hu = S.mul(f.right, f.hw), S.mul(f.up, f.hh)
    local tl, tr = near(S.add(S.sub(f.c, hr), hu)), near(S.add(S.add(f.c, hr), hu))
    local bl, br = near(S.sub(S.sub(f.c, hr), hu)), near(S.sub(S.add(f.c, hr), hu))
    local whole = hot and hot[1] == 0 and hot[2] == 0
    local col = whole and COL.hot or COL.line
    line(tl, tr, col); line(tr, br, col); line(br, bl, col); line(bl, tl, col)
    local s = ui.dist * 0.006
    local gr, gu = S.mul(f.right, s), S.mul(f.up, s)
    for ex = -1, 1 do
        for ey = -1, 1 do
            if ex ~= 0 or ey ~= 0 then
                local p = S.add(f.c, S.add(S.mul(hr, ex), S.mul(hu, ey)))
                local lit = hot and hot[1] == ex and hot[2] == ey
                patch(near(S.sub(S.sub(p, gr), gu)), near(S.sub(S.add(p, gr), gu)), near(S.add(S.add(p, gr), gu)), near(S.add(S.sub(p, gr), gu)), lit and COL.hot or COL.line, 255)
            end
        end
    end
end

local function printLine()
    print('[ziks-tv] ' .. TVToolEdit.luaLine(session.model, spec))
    note('config line printed to F8')
end

-- ===== session =====
local function finish()
    if not active then return end
    active = false
    if not ui.looking then LeaveCursorMode() end
    RenderScriptCams(false, false, 0, true, true)
    if cam and DoesCamExist(cam) then DestroyCam(cam, false) end
    cam = nil
    clearProp()
    if preview and pool then pool:release(preview) end
    preview = nil
    if ui.radar then DisplayRadar(true) end
    FreezeEntityPosition(PlayerPedId(), false)
    ui.pressed, ui.released = false, false
end

---Next model with no screen yet, after the current one (nil when every model is done).
local function nextModel(from)
    local all = true
    for _, m in ipairs(session.list) do if not session.isDone(m) then all = false end end
    if all then return nil end
    return TVToolEdit.nextUnsaved(session.list, from, session.isDone)
end

local function openIdx(i, dir)
    -- load the model at list index i; models missing from the game files are skipped in the direction of travel
    for _ = 1, #session.list do
        session.idx = i
        local ok, why = loadModel(session.list[i])
        if ok then return true end
        TVClient.notify('ziks-tv: ' .. session.list[i] .. ': ' .. tostring(why))
        i = TVToolEdit.cycle(session.list, i, dir or 1)
    end
    return false
end

local function loop()
    local lastAspect, lastSend = 0, 0
    while active do
        if ui.model then
            -- PageUp / PageDown: another model (an unsaved edit is dropped)
            local dir = ui.model; ui.model = nil
            if not ui.drag then
                if openIdx(TVToolEdit.cycle(session.list, session.idx, dir), dir) then note(session.model)
                else finish(); return end
            end
        end
        DisableAllControlActions(0)
        EnableControlAction(0, C.talk, true)
        local dt = GetFrameTime()
        local ctrl = down(C.ctrl)
        local mult = down(C.shift) and COARSE or (down(C.alt) and FINE or 1.0)

        -- camera: eased towards where the view was last sent, round the middle of the screen
        if ui.looking then
            ui.taz = ui.taz - GetDisabledControlNormal(0, C.lookX) * LOOK
            ui.tel = S.clamp(ui.tel + GetDisabledControlNormal(0, C.lookY) * LOOK, -80.0, 80.0)
        end
        local ease = math.min(1.0, dt * 14.0)
        ui.az = ui.az + (ui.taz - ui.az) * ease
        ui.el = ui.el + (ui.tel - ui.el) * ease
        ui.dist = ui.dist + (ui.tdist - ui.dist) * ease
        local cur = frame(spec)
        if not ui.drag then ui.focus = S.add(ui.focus, S.mul(S.sub(cur.c, ui.focus), ease)) end
        local pos, fwd, right, up = S.aimCamera(cur.n, ui.focus, ui.dist, ui.az, ui.el)
        SetCamCoord(cam, pos.x, pos.y, pos.z)
        local rx, ry, rz = S.camRot(fwd)
        SetCamRot(cam, rx, ry, rz, 2)

        -- where the cursor is on the screen's plane, and what a press there would take hold of
        local a, b, kind, ex, ey
        if not ui.looking then
            local cx, cy = GetNuiCursorPosition()
            local rw, rh = GetActiveScreenResolution()
            local ray = S.cursorRay(fwd, right, up, cx, cy, rw, rh, FOV, GetAspectRatio(false))
            a, b = S.onPlane(ui.drag and ui.drag.f or cur, pos, ray)
            if a and not ui.drag then kind, ex, ey = S.grabAt(cur, a, b, math.max(REACH_MIN, ui.dist * 0.014)) end
        end

        if ui.pressed then
            ui.pressed = false
            if kind and not ui.drag then
                remember()
                ui.drag = S.beginDrag(kind, ex, ey, a, b, spec, false)
                ui.drag.f = cur
            end
        end
        local d = ui.drag
        if d and a then
            if not d.moved and math.abs(a - d.a) + math.abs(b - d.b) > 0.002 then d.moved = true end
            if d.moved then spec = S.follow(d, a, b) end
        end
        if ui.released then
            ui.released = false
            if d then
                ui.drag = nil
                -- a click that went nowhere, or a box too small to be one: as it was
                if not d.moved or spec.w < S.MIN_SIZE or spec.h < S.MIN_SIZE then spec = d.spec; S.dropLast(ui.hist) end
                d = nil
            end
        end

        if not d then
            local step = NUDGE * mult
            for _, m in ipairs({ { C.left, -step, 0.0 }, { C.right, step, 0.0 }, { C.up, 0.0, step }, { C.down, 0.0, -step } }) do
                if stepping(m[1]) then remember('nudge'); spec = S.shift(spec, m[2], m[3], 0.0) end
            end
            for _, m in ipairs({ { C.leanBack, 1.0 }, { C.leanForward, -1.0 } }) do
                if stepping(m[1]) then remember('lean'); spec.tilt = S.clamp(spec.tilt + m[2] * LEAN * mult, -89.0, 89.0) end
            end
            if IsDisabledControlJustPressed(0, C.snap) then
                remember(); if snapToSurface() then note('snapped to the surface') else S.dropLast(ui.hist); note('no surface found') end
            end
            if IsDisabledControlJustPressed(0, C.copy) then printLine() end
            if IsDisabledControlJustPressed(0, C.turn) then remember(); spec = S.turn(spec, 90.0) end
            if ctrl and IsDisabledControlJustPressed(0, C.undo) then
                local was = S.undo(ui.hist)
                if was then spec = was end
            elseif IsDisabledControlJustPressed(0, C.reset) or IsDisabledControlJustPressed(0, C.resetAlt) then
                remember(); spec = S.copy(ui.first)
            end
        end
        if ui.wheel and ui.wheel ~= 0 then
            local dir = ui.wheel; ui.wheel = 0
            if not ui.drag then
                if ctrl then ui.tdist = S.clamp(ui.tdist * (dir > 0 and 0.88 or 1.14), 0.12, 10.0)
                else remember('depth'); spec = S.shift(spec, 0.0, 0.0, -dir * DEPTH * mult) end
            end
        end
        if IsDisabledControlJustPressed(0, C.front) then ui.taz, ui.tel, ui.tdist = 0.0, 0.0, ui.fit end
        if IsDisabledControlJustPressed(0, C.side) then ui.taz, ui.tel = (ui.taz > 0.0 and -SIDE or SIDE), 0.0 end
        if IsDisabledControlJustPressed(0, C.picture) then ui.picture = not ui.picture end

        do
            local shown = frame(spec)
            studioBackdrop(pos, fwd, right, up)
            if ui.picture then
                local q = TVQuad.make(spec, 0)
                if IsDuiAvailable(preview.obj) and (math.abs(q.aspect - lastAspect) > 0.001 or GetGameTimer() - lastSend > 2000) then
                    lastAspect, lastSend = q.aspect, GetGameTimer()
                    pool:send(preview, { action = 'pattern', aspect = q.aspect, label = session.model })
                end
                TVClient.drawQuad(prop, q, preview.txn)
            end
            outline(shown, pos, (d and { d.ex, d.ey }) or ((kind == 'move' or kind == 'resize') and { ex, ey }) or nil)

            local over = d and d.kind or kind
            local verb = over == 'resize' and 'resize' or (over == 'move' and 'move' or 'draw a new box')
            hud({
                { text = ('ZIKS-TV STUDIO   %s   (%d/%d)%s'):format(session.model, session.idx, #session.list, session.isDone(session.model) and '  saved' or ''), r = 229, g = 72, b = 77 },
                { text = ('x %.4f  y %.4f  z %.4f   w %.4f  h %.4f'):format(spec.x, spec.y, spec.z, spec.w, spec.h) },
                { text = ('tilt %.2f  heading %.2f   drag: %s%s'):format(spec.tilt, spec.heading, ui.looking and 'looking around' or verb, a == nil and not ui.looking and '  (plane edge-on)' or '') },
                { text = (ui.note and GetGameTimer() - (ui.noteAt or 0) < 3000) and ui.note or '', r = 62, g = 207, b = 115 },
                { text = '[Drag] draw / move / resize   [Hold RMB] look around', r = 154, g = 154, b = 163 },
                { text = '[Wheel] depth  [Shift] x10  [Alt] /10  [Ctrl+Wheel] zoom', r = 154, g = 154, b = 163 },
                { text = '[Arrows] nudge  [Q/E] tilt  [R] turn 90  [G] snap to surface', r = 154, g = 154, b = 163 },
                { text = '[F/V] front/side  [H] picture  [Ctrl+Z] undo  [Del] reset  [C] print', r = 154, g = 154, b = 163 },
                { text = '[Enter] save + next   [PgUp/PgDn] other model   [Esc] exit', r = 154, g = 154, b = 163 },
            })
        end

        if not d and IsDisabledControlJustPressed(0, C.enter) then
            TriggerServerEvent('ziks-tv:saveScreen', session.model, S.copy(spec))
            session.doneNow[session.model] = true
            printLine()
            TVClient.notify('ziks-tv: ' .. session.model .. ' saved')
            local nx = nextModel(session.idx)
            if not nx or not openIdx(nx, 1) then
                TVClient.notify('ziks-tv: every model in the list has a screen')
                finish(); return
            end
        elseif IsDisabledControlJustPressed(0, C.back) or IsDisabledControlJustPressed(0, C.pause) or IsDisabledControlJustPressed(0, C.pauseAlt) then
            if d then spec, ui.drag = d.spec, nil; S.dropLast(ui.hist)      -- out of the drag, not out of the tool
            else finish(); return end
        end
        Wait(0)
    end
end

---Open the studio on `startModel` (or the first model without a screen) and run until the admin leaves.
function TVStudio.start(startModel)
    if active then return false end
    pool = TVClient.pool()
    local list, seen = {}, {}
    for _, m in ipairs(Config.Candidates or {}) do if not seen[m] then seen[m] = true; list[#list + 1] = m end end
    if startModel and not seen[startModel] then
        if not TVCore.validModel(startModel) then TVClient.notify('ziks-tv: invalid model name'); return false end
        list[#list + 1] = startModel; TVClient.addModel(startModel)
    end
    if #list == 0 then TVClient.notify('ziks-tv: Config.Candidates is empty'); return false end
    local doneNow = {}
    session = { list = list, idx = 1, doneNow = doneNow, model = list[1],
        isDone = function(m) return doneNow[m] or TVClient.specFor(m) ~= nil end }
    ui = {}
    active = true
    preview = pool:acquire(('https://cfx-nui-%s/html/test.html'):format(GetCurrentResourceName()))
    FreezeEntityPosition(PlayerPedId(), true)
    local first = startModel and TVToolEdit.find(list, startModel) or nextModel(0) or 1
    if not openIdx(first, 1) then finish(); return false end
    cam = CreateCamWithParams('DEFAULT_SCRIPTED_CAMERA', origin.x, origin.y - ui.fit, origin.z, 0.0, 0.0, 0.0, FOV, false, 2)
    SetCamNearClip(cam, CLIP)
    SetCamActive(cam, true)
    RenderScriptCams(true, false, 0, true, true)
    if not IsRadarHidden() then DisplayRadar(false); ui.radar = true end
    EnterCursorMode(); ui.cursor = true
    TVClient.notify('ziks-tv: studio - drag a box over the screen glass, Enter saves and goes to the next model')
    loop()
    return true
end

function TVStudio.isActive() return active end
function TVStudio.stop() finish() end

-- ===== mouse and wheel: key mappings (with the cursor out the game swallows these before any control sees them) =====
RegisterCommand('+ziks_tv_grab', function() if active then ui.pressed = true end end, false)
RegisterCommand('-ziks_tv_grab', function() if active then ui.released = true end end, false)
RegisterKeyMapping('+ziks_tv_grab', 'ziks-tv studio: draw, move or resize the screen', 'MOUSE_BUTTON', 'MOUSE_LEFT')

RegisterCommand('+ziks_tv_look', function()
    if not active or ui.drag or ui.looking then return end
    ui.looking = true; LeaveCursorMode()
end, false)
RegisterCommand('-ziks_tv_look', function()
    if not active or not ui.looking then return end
    ui.looking = false; EnterCursorMode()
end, false)
RegisterKeyMapping('+ziks_tv_look', 'ziks-tv studio: hold to look around the prop', 'MOUSE_BUTTON', 'MOUSE_RIGHT')

RegisterCommand('ziks_tv_wheel_in', function() if active then ui.wheel = 1 end end, false)
RegisterCommand('ziks_tv_wheel_out', function() if active then ui.wheel = -1 end end, false)
RegisterKeyMapping('ziks_tv_wheel_in', 'ziks-tv studio: push the screen into the prop', 'MOUSE_WHEEL', 'IOM_WHEEL_UP')
RegisterKeyMapping('ziks_tv_wheel_out', 'ziks-tv studio: pull the screen out of the prop', 'MOUSE_WHEEL', 'IOM_WHEEL_DOWN')

RegisterCommand('ziks_tv_model_prev', function() if active then ui.model = -1 end end, false)
RegisterCommand('ziks_tv_model_next', function() if active then ui.model = 1 end end, false)
RegisterKeyMapping('ziks_tv_model_prev', 'ziks-tv studio: previous model', 'keyboard', 'PAGEUP')
RegisterKeyMapping('ziks_tv_model_next', 'ziks-tv studio: next model', 'keyboard', 'PAGEDOWN')

AddEventHandler('onResourceStop', function(resource)
    if resource == GetCurrentResourceName() then finish() end
end)
