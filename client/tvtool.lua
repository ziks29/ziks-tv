-- /tvtool (admin): aim at a TV prop, tune its screen rectangle with a live test pattern, save for the model.
-- Logic lives in shared/toolstate.lua (tested); this file is the natives side: raycast, controls, drawing, HUD.
local KEY_E, KEY_ENTER, KEY_BACK, KEY_X, KEY_Q, KEY_C, KEY_R = 38, 191, 177, 73, 44, 26, 45
local KEY_UP, KEY_DOWN, KEY_LEFT, KEY_RIGHT, KEY_SHIFT, KEY_CTRL = 172, 173, 174, 175, 21, 36
local WHEEL_UP, WHEEL_DOWN = 15, 14
local BLOCK = { KEY_E, KEY_ENTER, KEY_BACK, KEY_X, KEY_Q, KEY_C, KEY_R, KEY_UP, KEY_DOWN, KEY_LEFT, KEY_RIGHT, WHEEL_UP, WHEEL_DOWN,
    37, 200, 36, 24, 25, 140, 141, 142, 257, 263, 16, 17, 99, 100 }

local running = false

local function drawText(x, y, str, scale, r, g, b)
    SetTextFont(4); SetTextScale(0.0, scale or 0.34); SetTextColour(r or 244, g or 244, b or 245, 255)
    SetTextOutline(); SetTextEntry('STRING'); AddTextComponentString(str); DrawText(x, y)
end

local function hud(lines)
    local h = 0.026 * #lines + 0.02
    DrawRect(0.87, 0.97 - h / 2, 0.25, h, 11, 11, 12, 215)
    DrawRect(0.745, 0.97 - h / 2, 0.003, h, 229, 72, 77, 255)
    for i, l in ipairs(lines) do
        drawText(0.752, 0.97 - h + 0.008 + (i - 1) * 0.026, l.text, 0.31, l.r, l.g, l.b)
    end
end

local function camRay()
    local origin = GetGameplayCamCoord()
    local rot = GetGameplayCamRot(2)
    local rx, rz = math.rad(rot.x), math.rad(rot.z)
    local dir = vector3(-math.sin(rz) * math.abs(math.cos(rx)), math.cos(rz) * math.abs(math.cos(rx)), math.sin(rx))
    return origin, dir
end

---The object under the crosshair (within 12 m), or nil.
local function aimedObject()
    local o, d = camRay()
    local to = o + d * 12.0
    local handle = StartExpensiveSynchronousShapeTestLosProbe(o.x, o.y, o.z, to.x, to.y, to.z, 16, PlayerPedId(), 4)
    local _, hit, _, _, entity = GetShapeTestResult(handle)
    if hit == 1 and entity and entity ~= 0 and GetEntityType(entity) == 3 then return entity end
end

local function keyboard(title)
    DisplayOnscreenKeyboard(1, 'FMMC_KEY_TIP8', '', '', '', '', '', 64)
    while UpdateOnscreenKeyboard() == 0 do Wait(0) end
    if UpdateOnscreenKeyboard() == 1 then return GetOnscreenKeyboardResult() end
end

-- held-key repeat: first press at once, then every 60 ms after a 280 ms hold
local held = {}
local function repeating(key)
    if IsDisabledControlJustPressed(0, key) then held[key] = GetGameTimer() + 280; return true end
    if IsDisabledControlPressed(0, key) and held[key] and GetGameTimer() >= held[key] then held[key] = GetGameTimer() + 60; return true end
    if not IsDisabledControlPressed(0, key) then held[key] = nil end
    return false
end

local function guessFor(entityModelHash)
    local min, max = GetModelDimensions(entityModelHash)
    return TVQuad.guess({ x = min.x, y = min.y, z = min.z }, { x = max.x, y = max.y, z = max.z })
end

---Spawns a local (non-networked, frozen, no collision) copy of the model in front of the player, facing them.
---Returns the entity, or nil + reason.
local function spawnProp(name)
    local hash = joaat(name)
    if IsModelInCdimage and not IsModelInCdimage(hash) then return nil, 'model not found in the game files' end
    RequestModel(hash)
    local waited = 0
    while not HasModelLoaded(hash) do
        Wait(0); waited = waited + 1
        if waited > 300 then return nil, 'model did not load' end
    end
    local ped = PlayerPedId()
    local at = GetOffsetFromEntityInWorldCoords(ped, 0.0, 3.0, 0.4)
    local e = CreateObject(hash, at.x, at.y, at.z, false, false, false)
    if not e or e == 0 then SetModelAsNoLongerNeeded(hash); return nil, 'could not create the prop' end
    SetEntityHeading(e, (GetEntityHeading(ped) + 180.0) % 360.0)
    FreezeEntityPosition(e, true)
    SetEntityCollision(e, false, false)
    SetModelAsNoLongerNeeded(hash)
    return e
end

local function run(startModel)
    local pool = TVClient.pool()
    local preview = pool:acquire(('https://cfx-nui-%s/html/test.html'):format(GetCurrentResourceName()))
    local state = TVToolState.new()
    local list, seen = {}, {}
    for _, m in ipairs(Config.Candidates or {}) do if not seen[m] then seen[m] = true; list[#list + 1] = m end end
    local listIdx = (startModel and TVToolEdit.find(list, startModel)) or 1
    local doneNow = {}                       -- saved/reset during this session (the server echo comes a bit later)
    local isDone = function(m) return doneNow[m] or TVClient.specFor(m) ~= nil end
    if startModel and not TVToolEdit.find(list, startModel) and TVCore.validModel(startModel) then
        list[#list + 1] = startModel; listIdx = #list; TVClient.addModel(startModel)
    end
    local spawned                            -- the local prop we created for the current edit
    local function despawn()
        if spawned then
            if DoesEntityExist(spawned) then DeleteEntity(spawned) end
            spawned = nil
        end
    end
    local outlined
    local lastAspect, lastSend = 0, 0

    local function outline(entity)
        if outlined and outlined ~= entity and DoesEntityExist(outlined) then SetEntityDrawOutline(outlined, false) end
        outlined = entity
        if entity then
            SetEntityDrawOutline(entity, true); SetEntityDrawOutlineColor(229, 72, 77, 255); SetEntityDrawOutlineShader(1)
        end
    end

    TVClient.notify('ziks-tv: /tvtool - aim at a TV or pick a model with the arrows, Enter to start, X to exit')
    while state.phase ~= 'done' do
        Wait(0)
        for _, k in ipairs(BLOCK) do DisableControlAction(0, k, true) end

        local input = {
            dx = (repeating(KEY_RIGHT) and 1 or 0) - (repeating(KEY_LEFT) and 1 or 0),
            dy = (repeating(KEY_UP) and 1 or 0) - (repeating(KEY_DOWN) and 1 or 0),
            fine = IsDisabledControlPressed(0, KEY_SHIFT),
            ultra = IsDisabledControlPressed(0, KEY_CTRL),
            enter = IsDisabledControlJustPressed(0, KEY_ENTER),
            back = IsDisabledControlJustPressed(0, KEY_BACK),
            mode = IsDisabledControlJustPressed(0, KEY_E),
            q = IsDisabledControlJustPressed(0, KEY_Q),
            r = IsDisabledControlJustPressed(0, KEY_R),
            x = IsDisabledControlJustPressed(0, KEY_X),
            c = IsDisabledControlJustPressed(0, KEY_C),
        }
        if IsDisabledControlJustPressed(0, WHEEL_UP) then input.dy = 1 elseif IsDisabledControlJustPressed(0, WHEEL_DOWN) then input.dy = -1 end

        local lines
        if state.phase == 'aim' then
            local entity = aimedObject()
            outline(entity)
            local hash = entity and GetEntityModel(entity)
            local model = hash and TVClient.modelName(hash)
            if model then
                input.target = { model = model, entity = entity, saved = TVClient.specFor(model), guess = guessFor(hash) }
            elseif not model and not entity and #list > 0 then
                -- nothing aimed: the arrow keys pick a model from the list and Enter spawns a copy in front of you
                local dir = input.dx
                if dir ~= 0 then listIdx = TVToolEdit.cycle(list, listIdx, dir) end
                if input.enter then
                    input.enter = false
                    local pick = list[listIdx]
                    local e, why = spawnProp(pick)
                    if e then
                        spawned = e
                        input.enter = true
                        input.target = { model = pick, entity = e, saved = TVClient.specFor(pick), guess = guessFor(joaat(pick)), spawned = true }
                    else
                        TVClient.notify('ziks-tv: ' .. pick .. ': ' .. tostring(why))
                    end
                end
            elseif entity and input.enter then
                -- unknown prop: let the admin name it (checked against the prop's real hash)
                input.enter = false
                local name = keyboard('Model name')
                if name and TVCore.validModel(name) and joaat(name) == hash then
                    TVClient.addModel(name)
                    TVClient.notify('ziks-tv: model ' .. name .. ' registered, press Enter again')
                elseif name then
                    TVClient.notify('ziks-tv: that name does not match the prop you are aiming at')
                end
            end
            local pick = list[listIdx]
            lines = {
                { text = 'ZIKS-TV TOOL', r = 229, g = 72, b = 77 },
                { text = model and ('Aimed: ' .. model .. (TVClient.specFor(model) and '  (saved)' or '  (new)'))
                    or (entity and ('Unknown prop, hash ' .. tostring(hash) .. ' - Enter to name it'))
                    or (pick and (('Spawn: %s  (%d/%d)%s'):format(pick, listIdx, #list, isDone(pick) and '  saved' or '')) or 'Aim at a TV prop') },
                { text = (model or entity) and '[Enter] select    [X] exit' or '[Left/Right] model   [Enter] spawn it here   [X] exit', r = 154, g = 154, b = 163 },
            }
        end

        local prevPhase = state.phase
        local nextState, effects = TVToolState.step(state, input)
        state = nextState

        if state.phase == 'edit' then
            -- preview: the test pattern on the quad, plus red edges so alignment is visible even if the texture is off
            local entity = state.entity
            if not DoesEntityExist(entity) then TVClient.notify('ziks-tv: the prop disappeared'); break end
            local q = TVQuad.make(state.spec, 0)
            TVClient.drawQuad(entity, q, preview.txn)
            local p = TVQuad.place(function(v) return GetOffsetFromEntityInWorldCoords(entity, v.x, v.y, v.z) end, q)
            local function edge(a, b) DrawLine(a.x, a.y, a.z, b.x, b.y, b.z, 229, 72, 77, 255) end
            edge(p.tl, p.tr); edge(p.tr, p.br); edge(p.br, p.bl); edge(p.bl, p.tl)
            if IsDuiAvailable(preview.obj) and (math.abs(q.aspect - lastAspect) > 0.001 or GetGameTimer() - lastSend > 2000) then
                lastAspect, lastSend = q.aspect, GetGameTimer()
                pool:send(preview, { action = 'pattern', aspect = q.aspect, label = state.model })
            end
            local s = state.spec
            local fine = input.fine or input.ultra
            if state.mode == 'tl' or state.mode == 'br' then
                -- the active corner gets a white cross so it is obvious which one the arrows move
                local c = state.mode == 'tl' and p.tl or p.br
                local d = 0.05
                DrawLine(c.x - d, c.y, c.z, c.x + d, c.y, c.z, 255, 255, 255, 255)
                DrawLine(c.x, c.y - d, c.z, c.x, c.y + d, c.z, 255, 255, 255, 255)
                DrawLine(c.x, c.y, c.z - d, c.x, c.y, c.z + d, 255, 255, 255, 255)
            end
            local MODE_LABEL = { tl = 'TOP-LEFT CORNER', br = 'BOTTOM-RIGHT CORNER' }
            lines = {
                { text = state.model .. '   mode: ' .. (MODE_LABEL[state.mode] or state.mode:upper()) .. (input.ultra and '  (0.1 mm)' or (input.fine and '  (1 mm)' or '')), r = 229, g = 72, b = 77 },
                { text = ('x %.4f  y %.4f  z %.4f'):format(s.x, s.y, s.z) },
                { text = ('w %.4f  h %.4f  tilt %.2f  head %.2f'):format(s.w, s.h, s.tilt, s.heading) },
                { text = '[Arrows/Wheel] adjust  [Shift] 1 mm  [Ctrl] 0.1 mm  [E] mode', r = 154, g = 154, b = 163 },
                { text = '[Enter] save  [Backspace] revert  [Q] auto-guess', r = 154, g = 154, b = 163 },
                { text = '[C] print line  [R][R] reset  [X] cancel', r = 154, g = 154, b = 163 },
            }
        end

        for _, fx in ipairs(effects) do
            if fx.kind == 'notify' then TVClient.notify(fx.text)
            elseif fx.kind == 'select' then TVClient.suppress(fx.entity); outline(fx.entity)
            elseif fx.kind == 'save' then
                TriggerServerEvent('ziks-tv:saveScreen', fx.model, fx.spec); doneNow[fx.model] = true
                if spawned then listIdx = TVToolEdit.nextUnsaved(list, TVToolEdit.find(list, fx.model) or listIdx, isDone) end
            elseif fx.kind == 'reset' then TriggerServerEvent('ziks-tv:resetScreen', fx.model); doneNow[fx.model] = nil
            elseif fx.kind == 'print' then print('[ziks-tv] ' .. fx.text); TVClient.notify('ziks-tv: config line printed to F8')
            elseif fx.kind == 'cancel' then TVClient.notify('ziks-tv: tool closed') end
        end
        if prevPhase == 'edit' and state.phase ~= 'edit' then
            -- left the editor (saved / reset / cancelled): the helper prop goes away, the real one is un-highlighted
            despawn(); outline(nil); TVClient.suppress(nil)
        end
        if lines then hud(lines) end
    end

    despawn()
    outline(nil)
    TVClient.suppress(nil)
    pool:release(preview)
end

-- /tvtool [model]        the studio: draw the screen with the mouse (client/studio.lua)
-- /tvtool world [model]  the old keyboard tool on real props / a spawned copy in the world
RegisterCommand('tvtool', function(_, args)
    if running then return end
    local inWorld = type(args) == 'table' and args[1] == 'world'
    local startModel = type(args) == 'table' and type(args[inWorld and 2 or 1]) == 'string' and args[inWorld and 2 or 1] or nil
    TVClient.requireAdmin(function()
        if running then return end
        running = true
        CreateThread(function()
            local ok, err = pcall(inWorld and run or TVStudio.start, startModel)
            if not ok then print('[ziks-tv] /tvtool error: ' .. tostring(err)) end
            running = false
        end)
    end)
end, false)
