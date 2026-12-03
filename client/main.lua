-- ziks-tv client core: screen rectangles from the server's state bag, scan of nearby TV props, and the
-- DrawSpritePoly quad draw. Phase 1 only draws a test pattern (/tvtest, admin) - TVs look vanilla for players.
-- Cost when nothing is active: one idle thread that sleeps; no pool scan, no browser.
TVClient = {}
local M = TVClient

local STATE_KEY = 'ziks-tv:screens'
local TXD = 'ziks_tv_screens'

local pool                  -- TVDui pool (built on first use)
local specs, quads = {}, {} -- model name -> spec / quad (prop space)
local hashes = {}           -- model hash -> model name (configured + candidates)
local testMode = false
local testTex               -- browser showing the shared test pattern
local visible = {}          -- last scan result
local suppressed            -- entity /tvtool is editing (drawn by the tool instead)
local pendingAdmin          -- callback waiting for the server's admin answer

local function getPool()
    pool = pool or TVDui.new(_G, { width = Config.ScreenWidth, height = Config.ScreenHeight,
        maxSpare = Config.MaxSpareDui, txd = TXD })
    return pool
end

function M.pool() return getPool() end
function M.txd() return TXD end

-- ox_lib is optional: used for notifications when it is running (Config.UseOxLib), native otherwise.
function M.ox()
    if Config.UseOxLib == false or type(GetResourceState) ~= 'function' or GetResourceState('ox_lib') ~= 'started' then return nil end
    return exports.ox_lib
end

function M.notify(text)
    text = TVLocale.t((tostring(text):gsub('^ziks%-tv: ', '')))
    local ox = M.ox()
    if ox then
        local ok = pcall(function() ox:notify({ title = TVLocale.t('TV'), description = text, type = 'inform', duration = 4000 }) end)
        if ok then return end
    end
    SetNotificationTextEntry('STRING')
    AddTextComponentSubstringPlayerName(tostring(text))
    DrawNotification(false, false)
end

-- ===== screens =====
local function rebuild(value)
    specs, quads = {}, {}
    for model, spec in pairs(type(value) == 'table' and value or {}) do
        if TVCore.validModel(model) and TVCore.validSpec(spec) then
            specs[model] = spec
            quads[model] = TVQuad.make(spec, 0)
            hashes[joaat(model)] = model
        end
    end
end
for _, name in ipairs(Config.Candidates or {}) do hashes[joaat(name)] = name end
AddStateBagChangeHandler(STATE_KEY, 'global', function(_, _, value) rebuild(value) end)
rebuild(GlobalState[STATE_KEY])

function M.quadFor(model) return quads[model] end
function M.specFor(model) return specs[model] end
function M.modelName(hash) return hashes[hash] end
function M.suppress(entity) suppressed = entity end
---Teach the client a model name (for /tvtool, when a prop's hash is not in the candidate list).
function M.addModel(name)
    if not TVCore.validModel(name) then return false end
    hashes[joaat(name)] = name
    return true
end

-- ===== admin gate =====
---Ask the server whether we are admin; run `fn` if so (otherwise tell the player).
function M.requireAdmin(fn)
    pendingAdmin = fn
    TriggerServerEvent('ziks-tv:requestAdmin')
end
RegisterNetEvent('ziks-tv:admin', function(isAdmin)
    local fn = pendingAdmin
    pendingAdmin = nil
    if not fn then return end
    if isAdmin then fn() else M.notify('ziks-tv: admin only') end
end)
RegisterNetEvent('ziks-tv:result', function(res)
    if type(res) == 'table' and res.message then M.notify('ziks-tv: ' .. tostring(res.message)) end
end)

-- ===== drawing =====
---Draw a quad (prop space) on an entity with a runtime texture. Skipped from behind.
---@param entity integer
---@param q table TVQuad.make result
---@param txn string texture name inside the ziks-tv texture dictionary
function M.drawQuad(entity, q, txn, placed)
    local cam = GetFinalRenderedCamCoord()
    local p = placed or TVQuad.place(function(v) return GetOffsetFromEntityInWorldCoords(entity, v.x, v.y, v.z) end, q)
    if not TVQuad.facing(p.c, p.n, cam) then return end
    local dx, dy, dz = cam.x - p.c.x, cam.y - p.c.y, cam.z - p.c.z
    local lift = TVQuad.lift(math.sqrt(dx * dx + dy * dy + dz * dz))
    local ox, oy, oz = p.n.x * lift, p.n.y * lift, p.n.z * lift
    local tl, tr, bl, br = p.tl, p.tr, p.bl, p.br
    local blx, bly, blz = bl.x + ox, bl.y + oy, bl.z + oz
    local trx, try, trz = tr.x + ox, tr.y + oy, tr.z + oz
    -- two triangles, anticlockwise seen from the front (the side the game draws)
    DrawSpritePoly(blx, bly, blz, br.x + ox, br.y + oy, br.z + oz, trx, try, trz, 255, 255, 255, 255, TXD, txn, 0.0, 1.0, 1.0, 1.0, 1.0, 1.0, 1.0, 0.0, 1.0)
    DrawSpritePoly(blx, bly, blz, trx, try, trz, tl.x + ox, tl.y + oy, tl.z + oz, 255, 255, 255, 255, TXD, txn, 0.0, 1.0, 1.0, 1.0, 0.0, 1.0, 0.0, 0.0, 1.0)
end

---Solid colour quad (no texture): the poster for a TV that is on but out of the browser budget.
function M.drawSolid(entity, q, r, g, b, placed)
    local cam = GetFinalRenderedCamCoord()
    local p = placed or TVQuad.place(function(v) return GetOffsetFromEntityInWorldCoords(entity, v.x, v.y, v.z) end, q)
    if not TVQuad.facing(p.c, p.n, cam) then return end
    local dx, dy, dz = cam.x - p.c.x, cam.y - p.c.y, cam.z - p.c.z
    local lift = TVQuad.lift(math.sqrt(dx * dx + dy * dy + dz * dz))
    local ox, oy, oz = p.n.x * lift, p.n.y * lift, p.n.z * lift
    local tl, tr, bl, br = p.tl, p.tr, p.bl, p.br
    DrawPoly(bl.x + ox, bl.y + oy, bl.z + oz, br.x + ox, br.y + oy, br.z + oz, tr.x + ox, tr.y + oy, tr.z + oz, r, g, b, 255)
    DrawPoly(bl.x + ox, bl.y + oy, bl.z + oz, tr.x + ox, tr.y + oy, tr.z + oz, tl.x + ox, tl.y + oy, tl.z + oz, r, g, b, 255)
end

-- ===== scan: configured TV props near the player =====
-- Runs only while screens are configured (zero cost otherwise). Faster while something is on or being tested.
M.hot = false           -- set by playback.lua while any TV is on
function M.visible() return visible end

---Where the player is (interior / room), for the interior gate.
function M.me()
    local ped = PlayerPedId()
    return { interior = GetInteriorFromEntity(ped), room = GetRoomKeyFromEntity(ped) }
end
---May the player see/hear this visible TV? (same interior, optionally same room; config InteriorGate/CrossRoom)
function M.allowed(v, me)
    return TVView.gate(v, me or M.me(), { enabled = Config.InteriorGate ~= false, crossRoom = Config.CrossRoom ~= false })
end

-- A TV entity as the rest of the resource sees it, or nil when it is not a configured TV model.
local function entryFor(entity, origin)
    local name = hashes[GetEntityModel(entity)]
    local q = name and quads[name]
    if not q or entity == suppressed then return nil end
    origin = origin or GetEntityCoords(PlayerPedId())
    local at = GetEntityCoords(entity)
    local d = math.sqrt((at.x - origin.x) ^ 2 + (at.y - origin.y) ^ 2 + (at.z - origin.z) ^ 2)
    return { entity = entity, quad = q, dist = d, model = name, key = TVCore.propKey(name, at.x, at.y, at.z),
        interior = GetInteriorFromEntity(entity), room = GetRoomKeyFromEntity(entity) }
end

-- TVs the game pool walk does not list (e.g. props baked into the map) but that the ox_target eye found: remembered
-- by handle and added to every scan while the entity exists.
local extras = {}
---Register an entity found by the eye. Returns its entry or nil.
function M.adopt(entity)
    if type(entity) ~= 'number' or not DoesEntityExist(entity) then return nil end
    local v = entryFor(entity)
    if v then extras[entity] = true end
    return v
end

---Is this entity a configured TV model? Cheap (hash lookup): used by the eye's canInteract.
function M.isTv(entity)
    if type(entity) ~= 'number' or entity == 0 or not DoesEntityExist(entity) then return false end
    local name = hashes[GetEntityModel(entity)]
    return name ~= nil and quads[name] ~= nil
end

local function scan()
    local origin = GetEntityCoords(PlayerPedId())
    local found, seen = {}, {}
    for _, entity in ipairs(GetGamePool('CObject')) do
        local v = entryFor(entity, origin)
        if v then found[#found + 1] = v; seen[entity] = true end
    end
    for entity in pairs(extras) do
        if not DoesEntityExist(entity) then extras[entity] = nil
        elseif not seen[entity] then
            local v = entryFor(entity, origin)
            if v then found[#found + 1] = v end
        end
    end
    visible = TVCore.select(found, M.scanRange or Config.Range, Config.MaxScreens)
end

---Scan right now (the remote / ox_target need an up-to-date list even when no TV is on).
function M.scanNow()
    if next(quads) then scan() else visible = {} end
end

-- Idle cost = zero: the pool is only walked while some TV is on (or /tvtest). When all TVs are off the thread just
-- sleeps; whoever needs the list (remote, eye, a TV switching on) calls scanNow().
CreateThread(function()
    while true do
        if M.hot or testMode then
            M.scanNow()
            Wait(1000)
        else
            Wait(1500)
        end
    end
end)

CreateThread(function()
    while true do
        if testMode and testTex and #visible > 0 then
            for _, s in ipairs(visible) do
                if DoesEntityExist(s.entity) then M.drawQuad(s.entity, s.quad, testTex.txn) end
            end
            Wait(0)
        else
            Wait(500)
        end
    end
end)

local function setTestMode(on)
    testMode = on
    if on then
        testTex = testTex or getPool():acquire(('https://cfx-nui-%s/html/test.html'):format(GetCurrentResourceName()))
    else
        visible = {}
        if testTex then getPool():release(testTex); testTex = nil end
    end
    M.notify('ziks-tv: test pattern ' .. (on and 'ON' or 'OFF'))
end

RegisterCommand('tvtest', function()
    M.requireAdmin(function() setTestMode(not testMode) end)
end, false)

AddEventHandler('onResourceStop', function(res)
    if res == GetCurrentResourceName() and pool then pool:destroyAll() end
end)

return M
