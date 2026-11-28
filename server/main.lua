-- ziks-tv server: screen rectangles (admin-edited via /tvtool), published to every client by state bag.
local STATE_KEY = 'ziks-tv:screens'
local started = false

local function isAdmin(src)
    if type(src) ~= 'number' or src <= 0 then return false end
    for _, ace in ipairs((Config.Admin and Config.Admin.ace) or { 'ziks_tv.admin', 'command' }) do
        if IsPlayerAceAllowed(src, ace) then return true end
    end
    -- optional framework bridge (only if that framework is running; nothing here is required)
    if Config.Admin and Config.Admin.qbcore and GetResourceState('qb-core') == 'started' then
        local ok, allowed = pcall(function() return exports['qb-core']:GetCoreObject().Functions.HasPermission(src, 'admin') end)
        if ok and allowed then return true end
    end
    return false
end

---oxmysql as a small table (or nil: not running / Config.Storage = 'json'). Shared by the screens and the per-TV settings.
local function mysqlBridge()
    local state = GetResourceState('oxmysql')
    for _ = 1, 50 do -- oxmysql may still be starting
        if state ~= 'starting' then break end
        Wait(200); state = GetResourceState('oxmysql')
    end
    if (Config.Storage or 'auto') == 'json' or state ~= 'started' then return nil end
    return {
        query = function(q, args) return exports.oxmysql:query_async(q, args) end,
        update = function(q, args) return exports.oxmysql:update_async(q, args) end,
        transaction = function(queries)   -- { {sql, args}, ... } all or nothing
            local list = {}
            for i, q in ipairs(queries) do list[i] = { query = q[1], values = q[2] } end
            return exports.oxmysql:transaction_async(list)
        end,
    }
end

local function makeStore()
    local mysql = mysqlBridge()
    local res = GetCurrentResourceName()
    return TVStore.new({ mysql = mysql, json = json,
        readFile = function() return LoadResourceFile(res, 'data/screens.json') end,
        writeFile = function(str) return SaveResourceFile(res, 'data/screens.json', str, -1) end })
end

local service

CreateThread(function()
    service = TVScreens.new({
        store = makeStore(),
        publish = function(t) GlobalState[STATE_KEY] = t end,
        isAdmin = isAdmin,
        defaults = Config.Screens or {},
    })
    service:init()
    started = true
end)

-- ===== apps (addon resources) =====
local apps = TVApps.new()
local tvs

local function sendApps(target) TriggerClientEvent('ziks-tv:apps', target, apps:list()) end

---exports['ziks-tv']:RegisterApp({ id = 'movies', scripts = { 'html/movies.js' }, validate = function(data) ... end })
---Returns { ok = true } or { ok = false, error = '...' }. The calling resource is the owner of the app.
exports('RegisterApp', function(def)
    local res = GetInvokingResource()
    local ok, err = apps:register(res, def)
    if not ok then print(('[ziks-tv] app from %s refused: %s'):format(tostring(res), tostring(err))); return { ok = false, error = err } end
    sendApps(-1)
    return { ok = true }
end)

AddEventHandler('onResourceStop', function(res)
    local gone = apps:dropResource(res)
    if #gone == 0 then return end
    local set = {}
    for _, id in ipairs(gone) do set[id] = true end
    if tvs then tvs:dropApps(set) end
    sendApps(-1)
end)

-- ===== TV runtime =====
local function now() return GetGameTimer() / 1000 end
local function playerInfo(src)
    local ped = GetPlayerPed(src)
    if not ped or ped == 0 then return nil end
    local c = GetEntityCoords(ped)
    return { bucket = GetPlayerRoutingBucket(src), x = c.x, y = c.y, z = c.z }
end

-- ===== access control (per-TV policy edited on the TV itself, see server/access.lua) =====
-- Jobs come from an optional framework bridge (qbx_core or qb-core, only if running); without one the job mode is simply unavailable.
local function framework()
    if GetResourceState('qbx_core') == 'started' then return 'qbx_core' end
    if GetResourceState('qb-core') == 'started' then return 'qb-core' end
end
local function frameworkPlayer(src)
    local fw = framework()
    if fw == 'qbx_core' then return exports.qbx_core:GetPlayer(src) end
    if fw == 'qb-core' then return exports['qb-core']:GetCoreObject().Functions.GetPlayer(src) end
end
local jobsCache, jobsAt = {}, 0
local function frameworkJobs()
    if GetGameTimer() - jobsAt < 30000 then return jobsCache end
    local fw, list = framework(), nil
    local ok = pcall(function()
        if fw == 'qbx_core' then list = exports.qbx_core:GetJobs()
        elseif fw == 'qb-core' then list = exports['qb-core']:GetCoreObject().Shared.Jobs end
    end)
    jobsCache, jobsAt = ok and type(list) == 'table' and list or {}, GetGameTimer()
    return jobsCache
end

-- per-TV settings (who may control, draw distance, volume radius): database rows, or data/access.json without oxmysql
local accessStore

local access
local titleWarned = false
local lists   -- playlists + history (server/lists.lua): database rows (ziks_tv_lists), or data/lists.json without oxmysql
local listsStore
math.randomseed(GetGameTimer() + os.time())

CreateThread(function()
    while not started do Wait(100) end
    local res = GetCurrentResourceName()
    accessStore = TVAccessStore.new({
        mysql = mysqlBridge(), json = json,
        readFile = function() return LoadResourceFile(res, 'data/access.json') end,
        writeFile = function(str) return SaveResourceFile(res, 'data/access.json', str, -1) == true end,
        writeBackup = function(str) return SaveResourceFile(res, 'data/access.migrated.json', str, -1) == true end,
        log = function(msg) print(('[ziks-tv] %s'):format(msg)) end,
    })
    access = TVAccess.new({
        now = now,
        player = playerInfo,
        models = function() return service:merged() end,
        isAdmin = isAdmin,
        jobs = frameworkJobs,
        job = function(src)
            local ok, job = pcall(function()
                local p = frameworkPlayer(src)
                local j = p and p.PlayerData and p.PlayerData.job
                if not j then return nil end
                local g = type(j.grade) == 'table' and j.grade.level or j.grade
                return { name = j.name, grade = tonumber(g) or 0, onduty = j.onduty == true }
            end)
            return ok and job or nil
        end,
        random = function(n) return math.random(0, n - 1) end,
        send = function(src, payload) TriggerClientEvent('ziks-tv:access', src, payload) end,
        store = { load = function() return accessStore:load() end, save = function(t) return accessStore:save(t) end },
        cfg = Config,
        changed = function(id) if tvs then tvs:refresh(id) end end,
    })
    listsStore = TVListsStore.new({
        mysql = mysqlBridge(), json = json,
        readFile = function() return LoadResourceFile(res, 'data/lists.json') end,
        writeFile = function(str) return SaveResourceFile(res, 'data/lists.json', str, -1) == true end,
        writeBackup = function(str) return SaveResourceFile(res, 'data/lists.migrated.json', str, -1) == true end,
        log = function(msg) print(('[ziks-tv] %s'):format(msg)) end,
    })
    lists = TVLists.new({
        store = listsStore,
        -- Video titles through the public oEmbed endpoint (best effort, no key); the lists then update
        title = function(url, cb)
            if type(PerformHttpRequest) ~= 'function' then return end
            PerformHttpRequest('https://www.youtube.com/oembed?format=json&url=' .. url, function(status, body)
                if status ~= 200 or type(body) ~= 'string' then
                    if not titleWarned then titleWarned = true; print(('[ziks-tv] title lookup failed (HTTP %s); players\' screens fill titles in instead'):format(tostring(status))) end
                    return
                end
                local ok, t = pcall(json.decode, body)
                if ok and type(t) == 'table' and type(t.title) == 'string' then cb(t.title) end
            end, 'GET')
        end,
        onTitle = function() if tvs then tvs:pushListsAll() end end,
    })
    tvs = TVService.new({
        now = now,
        models = function() return service:merged() end,
        player = playerInfo,
        authorize = function(src, id) return access:allowedId(src, id) end,
        lists = lists,
        sendLists = function(src, key, snap) snap.key = key; TriggerClientEvent('ziks-tv:lists', src, snap) end,
        watchers = function() return access:watchers() end,
        rangeOf = function(id) return access:rangeOf(id) end,
        hearOf = function(id) return access:hearOf(id) end,
        app = function(id) return apps:get(id) end,
        allPlayers = function()
            local out = {}
            for _, id in ipairs(GetPlayers()) do
                local src = tonumber(id)
                local info = src and playerInfo(src)
                if info then out[#out + 1] = { src = src, bucket = info.bucket, x = info.x, y = info.y, z = info.z } end
            end
            return out
        end,
        send = function(target, event, payload) TriggerClientEvent(event, target, payload) end,
        -- last online video per TV, kept in data/last.json (no database needed)
        lastStore = {
            load = function()
                local ok, t = pcall(json.decode, LoadResourceFile(GetCurrentResourceName(), 'data/last.json') or '')
                return ok and type(t) == 'table' and t or {}
            end,
            save = function(t) SaveResourceFile(GetCurrentResourceName(), 'data/last.json', json.encode(t), -1) end,
        },
        cfg = Config,
    })
    local sinceTick = 0
    while true do
        Wait(1000)
        if tvs:any() then tvs:watch() end
        if access:busy() then access:tick() end
        sinceTick = sinceTick + 1
        if sinceTick >= 30 then sinceTick = 0; tvs:tick() end
    end
end)

RegisterNetEvent('ziks-tv:cmd', function(cmd, key, data)
    local src = source
    if not tvs or type(cmd) ~= 'string' or type(key) ~= 'string' then return end
    local res = tvs:cmd(src, cmd, key, data)
    -- end-of-video reports come from every viewer's page (some are out of range): never toast those
    local silent = cmd == 'ended' or (type(data) == 'table' and data.ifRev ~= nil)
    if not res.ok and not silent then TriggerClientEvent('ziks-tv:result', src, res) end
end)

-- access: status / release / save / redeem / regen / revoke / leave. The answer goes to the asking player only.
RegisterNetEvent('ziks-tv:access', function(action, key, data)
    local src = source
    if not access or type(action) ~= 'string' or type(key) ~= 'string' then return end
    local res = access:request(src, action, key, type(data) == 'table' and data or {})
    TriggerClientEvent('ziks-tv:access', src, { key = key, action = action, ok = res.ok, message = res.message, access = res.access })
    -- a player who may control the TV gets its playlist and history when it is opened
    if action == 'status' and res.ok and res.access and res.access.allowed and tvs then tvs:listsFor(src, key) end
end)

AddEventHandler('playerDropped', function()
    if access then access:drop(source) end
end)

RegisterNetEvent('ziks-tv:requestSnapshot', function()
    local src = source
    if not tvs then return end
    sendApps(src)
    TriggerClientEvent('ziks-tv:snapshot', src, tvs:snapshot(src))
end)

RegisterNetEvent('ziks-tv:requestAdmin', function()
    local src = source
    TriggerClientEvent('ziks-tv:admin', src, isAdmin(src))
end)

RegisterNetEvent('ziks-tv:saveScreen', function(model, spec)
    local src = source
    if not started or type(model) ~= 'string' or type(spec) ~= 'table' then return end
    TriggerClientEvent('ziks-tv:result', src, service:save(src, model, spec))
end)

RegisterNetEvent('ziks-tv:resetScreen', function(model)
    local src = source
    if not started or type(model) ~= 'string' then return end
    TriggerClientEvent('ziks-tv:result', src, service:reset(src, model))
end)
