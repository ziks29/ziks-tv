-- ziks-tv playback (client): server state -> a browser for each of the nearest TVs that are on,
-- volume by distance, solid poster for TVs that are on but out of the browser budget.
-- Budget: Config.MaxActive browsers; one that is no longer wanted keeps living Config.KeepSeconds (no flicker).
TVPlayback = {}
local M = TVPlayback

local TVs = {}      -- prop key -> state from the server
local inst = {}     -- prop key -> { browser, ready, entity, dist, quad, wantedAt, vol }
local drawList = {} -- visible TVs that are on (nearest first)
local POSTER = { 11, 11, 12 }

local function encode(s) return (tostring(s):gsub('[^%w%-_%.~]', function(c) return ('%%%02X'):format(c:byte()) end)) end
local function pageUrl(key) return ('https://cfx-nui-%s/html/screen.html?key=%s&lang=%s'):format(GetCurrentResourceName(), encode(key), TVLocale.lang()) end
local function send(i, msg) TVClient.pool():send(i.browser, msg) end

local apps = {}     -- addon apps registered on the server: { { id, scripts = { urls } } }
local forced = {}   -- keys that must have a browser (being controlled), whatever the budget
function M.force(key) forced[key] = true end
function M.unforce(key) forced[key] = nil end
function M.stateOf(key) return TVs[key] end
function M.instanceFor(key) return inst[key] end

---Push the current state (and layout) of a TV to its browser.
local function push(key)
    local i, s = inst[key], TVs[key]
    if i and i.ready and s then send(i, { action = 'state', tv = s }) end
end
M.push = push

local function release(key)
    local i = inst[key]
    if not i then return end
    inst[key] = nil
    pcall(send, i, { action = 'shutdown' })
    TVClient.pool():release(i.browser)
end

local function setState(s)
    if type(s) ~= 'table' or type(s.key) ~= 'string' then return end
    local old = TVs[s.key]
    if old and (s.revision or 0) < (old.revision or 0) then return end
    TVs[s.key] = s
    if not TVClient.hot then TVClient.hot = true; if TVClient.scanNow then TVClient.scanNow() end end   -- first TV on: look around now
    push(s.key)
end

RegisterNetEvent('ziks-tv:apps', function(list)
    if type(list) ~= 'table' then return end
    apps = {}
    for _, a in ipairs(list) do
        if type(a) == 'table' and type(a.id) == 'string' and type(a.scripts) == 'table' then apps[#apps + 1] = { id = a.id, scripts = a.scripts } end
    end
    for _, i in pairs(inst) do
        if i.ready then send(i, { action = 'apps', apps = apps }) end
    end
end)

RegisterNetEvent('ziks-tv:state', setState)
RegisterNetEvent('ziks-tv:removed', function(key)
    if type(key) ~= 'string' then return end
    TVs[key] = nil
    release(key)
    TVClient.hot = next(TVs) ~= nil
end)
RegisterNetEvent('ziks-tv:snapshot', function(list)
    if type(list) ~= 'table' then return end
    local keep = {}
    for _, s in ipairs(list) do
        if type(s) == 'table' and type(s.key) == 'string' then keep[s.key] = true; setState(s) end
    end
    for key in pairs(TVs) do
        if not keep[key] then TVs[key] = nil; release(key) end
    end
    TVClient.hot = next(TVs) ~= nil
end)

-- ===== NUI callbacks fired by the screen pages (DUIs) =====
RegisterNUICallback('tvReady', function(data, cb)
    local key = type(data) == 'table' and data.key
    local i = type(key) == 'string' and inst[key]
    if not i then cb({ ok = false }); return end
    i.ready = true
    send(i, { action = 'layout', aspect = i.aspect })
    send(i, { action = 'apps', apps = apps })   -- before the state: the page loads the addon scripts a playing app needs
    push(key)
    i.vol = nil
    if TVControl and TVControl.onReady then TVControl.onReady(key) end
    cb({ ok = true })
end)

RegisterNUICallback('tvCmd', function(data, cb)
    cb({ ok = true })
    if type(data) ~= 'table' or type(data.key) ~= 'string' or type(data.cmd) ~= 'string' then return end
    if data.cmd == 'exit' then
        if TVControl and TVControl.exit then TVControl.exit() end
        return
    end
    -- access control (PIN, Settings): its own server event; the server decides, the page only asks
    if data.cmd:sub(1, 7) == 'access:' then
        local sub = data.cmd:sub(8)
        if sub == 'redeem' or sub == 'save' or sub == 'regen' or sub == 'revoke' or sub == 'leave' then
            TriggerServerEvent('ziks-tv:access', sub, data.key, type(data.data) == 'table' and data.data or {})
        end
        return
    end
    local payload = {}
    for k, v in pairs(data) do if k ~= 'key' and k ~= 'cmd' then payload[k] = v end end
    TriggerServerEvent('ziks-tv:cmd', data.cmd, data.key, payload)
end)

RegisterNUICallback('tvError', function(data, cb)
    cb({ ok = true })
    if type(data) == 'table' and data.error then TVClient.notify('ziks-tv: ' .. tostring(data.error):sub(1, 120)) end
end)

-- ===== which TVs get a browser =====
local function create(key, v, now)
    inst[key] = { browser = TVClient.pool():acquire(pageUrl(key)), ready = false, entity = v.entity, dist = v.dist,
        quad = v.quad, aspect = v.quad.aspect, wantedAt = now }
end

local function arrange()
    if next(TVs) == nil and next(inst) == nil and next(forced) == nil then drawList = {}; return end   -- nothing on: no natives at all
    local now = GetGameTimer()
    local on = {}
    local me = TVClient.me()
    local pc = GetEntityCoords(PlayerPedId())
    for _, v in ipairs(TVClient.visible()) do
        if DoesEntityExist(v.entity) then
            -- distance + world placement are refreshed here (2x a second), not every frame and not only per scan
            local at = GetEntityCoords(v.entity)
            v.dist = math.sqrt((at.x - pc.x) ^ 2 + (at.y - pc.y) ^ 2 + (at.z - pc.z) ^ 2)
            if TVs[v.key] or forced[v.key] then
                local e = v.entity
                v.placed = TVQuad.place(function(p) return GetOffsetFromEntityInWorldCoords(e, p.x, p.y, p.z) end, v.quad)
            end
        end
        -- a forced TV without state is a LOCKED, switched-off TV whose PIN prompt is being shown to the player at it
        local s = TVs[v.key]
        -- per-TV draw distance (admin setting): beyond it the TV is not hosted/drawn (the one being controlled always is)
        local inRange = forced[v.key] or not s or v.dist <= (s.range or Config.Range or 12)
        if (s or forced[v.key]) and inRange and TVClient.allowed(v, me) then on[#on + 1] = v end
    end
    drawList = on
    -- the scan has to look as far as the farthest per-TV draw distance
    local reach = Config.Range or 12
    for _, s in pairs(TVs) do if type(s.range) == 'number' and s.range > reach then reach = s.range end end
    TVClient.scanRange = reach
    TVClient.hot = next(TVs) ~= nil or next(forced) ~= nil

    local wanted = {}
    for idx, v in ipairs(on) do
        if idx <= (Config.MaxActive or 2) or forced[v.key] then
            wanted[v.key] = true
            local i = inst[v.key]
            if i then i.entity, i.dist, i.quad, i.wantedAt = v.entity, v.dist, v.quad, now
            else create(v.key, v, now) end
        end
    end
    for _, v in ipairs(TVClient.visible()) do
        local i = inst[v.key]
        if i then
            i.dist = v.dist
            i.muted = not TVClient.allowed(v, me)   -- other interior: silent immediately, browser freed after KeepSeconds
        end
    end
    for key, i in pairs(inst) do
        if not wanted[key] and (not TVs[key] or now - i.wantedAt > (Config.KeepSeconds or 5) * 1000) then release(key) end
    end
end

CreateThread(function()
    while true do
        arrange()
        Wait(500)
    end
end)

-- ===== volume: tv volume x fade by distance, only sent when it changes =====
CreateThread(function()
    while true do
        if next(inst) == nil then Wait(1000) end
        for key, i in pairs(inst) do
            local s = TVs[key]
            if i.ready and s then
                local v = i.muted and 0 or (s.volume or 0) * TVView.fade(i.dist or 999, s.hear or Config.HearDistance or 15)
                if not i.vol or math.abs(v - i.vol) > 0.005 then i.vol = v; send(i, { action = 'volume', volume = v }) end
            end
        end
        Wait(250)
    end
end)

-- ===== draw =====
CreateThread(function()
    while true do
        if #drawList == 0 then
            Wait(500)
        else
            for _, v in ipairs(drawList) do
                if DoesEntityExist(v.entity) then
                    local i = inst[v.key]
                    if i and i.ready then TVClient.drawQuad(v.entity, v.quad, i.browser.txn, v.placed)
                    else TVClient.drawSolid(v.entity, v.quad, POSTER[1], POSTER[2], POSTER[3], v.placed) end
                end
            end
            Wait(0)
        end
    end
end)

-- ===== snapshot: at start and now and then (heals missed events, e.g. after a bucket change) =====
CreateThread(function()
    while true do
        TriggerServerEvent('ziks-tv:requestSnapshot')
        Wait(30000)
    end
end)

return M
