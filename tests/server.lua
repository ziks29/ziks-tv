-- store + screens + server wiring, with test doubles (this is NOT a real FiveM run)
local Core = dofile('shared/core.lua')
local good = { x = 0, y = -0.05, z = 0.4, w = 1.2, h = 0.7, tilt = 0, heading = 0 }

-- tiny json stub that round-trips through "text" so we really test (de)serialisation boundaries
local blobs = {}
local json = { encode = function(t) blobs[#blobs + 1] = t; return '#' .. #blobs end,
               decode = function(s) return blobs[tonumber((s or ''):match('^#(%d+)$') or -1)] end }

-- ===== store: json file fallback =====
local Store = dofile('server/store.lua')
do
    local file
    local st = Store.new({ json = json, readFile = function() return file end, writeFile = function(s) file = s; return true end })
    assert(next(st:load()) == nil, 'empty file -> empty table')
    st:save('prop_tv_flat_01', good, 'ziks')
    local again = Store.new({ json = json, readFile = function() return file end, writeFile = function(s) file = s; return true end })
    local rows = again:load()
    assert(rows.prop_tv_flat_01 and rows.prop_tv_flat_01.w == 1.2, 'saved spec survives a reload')
    st:remove('prop_tv_flat_01')
    assert(next(Store.new({ json = json, readFile = function() return file end, writeFile = function(s) file = s; return true end }):load()) == nil, 'removed')
end

-- ===== store: oxmysql =====
do
    local sqls, rows = {}, {}
    local mysql = {
        query = function(q, args)
            sqls[#sqls + 1] = q
            if q:match('^%s*SELECT') then local out = {}; for _, r in pairs(rows) do out[#out + 1] = r end; return out end
            return {}
        end,
        update = function(q, args)
            sqls[#sqls + 1] = q
            if q:match('^%s*INSERT') then rows[args[1]] = { model = args[1], x = args[2], y = args[3], z = args[4], w = args[5], h = args[6], tilt = args[7], heading = args[8] } end
            if q:match('^%s*DELETE') then rows[args[1]] = nil end
            return 1
        end,
    }
    local st = Store.new({ mysql = mysql, json = json })
    st:save('prop_tv_flat_02', good, 'ziks')
    assert(rows.prop_tv_flat_02 and rows.prop_tv_flat_02.w == 1.2)
    assert(st:load().prop_tv_flat_02.h == 0.7, 'mysql rows come back as specs')
    st:remove('prop_tv_flat_02'); assert(rows.prop_tv_flat_02 == nil)
    for _, q in ipairs(sqls) do assert(not q:lower():match('[%s,(]by[%s,]'), 'reserved word BY as a column: ' .. q) end
    local created = false; for _, q in ipairs(sqls) do if q:match('CREATE TABLE IF NOT EXISTS ziks_tv_screens') then created = true end end
    assert(created, 'table is created on first load')
end

-- ===== screens service =====
local Screens = dofile('server/screens.lua')
do
    local published, mem = nil, {}
    local store = { load = function() return mem end,
        save = function(_, m, s) mem[m] = s end, remove = function(_, m) mem[m] = nil end }
    local admin = { [10] = true }
    local svc = Screens.new({ store = store, publish = function(t) published = t end,
        isAdmin = function(src) return admin[src] == true end,
        defaults = { prop_tv_flat_01 = { x = 0, y = -0.1, z = 0.3, w = 1, h = 0.6, tilt = 0, heading = 0 } } })
    svc:init()
    assert(published.prop_tv_flat_01 and published.prop_tv_flat_01.w == 1, 'defaults are published on init')

    local r = svc:save(11, 'prop_tv_flat_02', good); assert(r.ok == false and mem.prop_tv_flat_02 == nil, 'non-admin cannot save')
    r = svc:save(10, 'bad model', good); assert(not r.ok, 'invalid model name')
    r = svc:save(10, 'prop_tv_flat_02', { x = 0, y = 0, z = 0, w = 99, h = 1 }); assert(not r.ok and mem.prop_tv_flat_02 == nil, 'invalid spec')
    r = svc:save(10, 'prop_tv_flat_02', good); assert(r.ok and mem.prop_tv_flat_02.w == 1.2 and published.prop_tv_flat_02.w == 1.2, 'admin save persists + publishes')
    r = svc:save(10, 'prop_tv_flat_01', good); assert(r.ok and published.prop_tv_flat_01.w == 1.2, 'stored spec beats the default')
    r = svc:reset(11, 'prop_tv_flat_01'); assert(not r.ok, 'non-admin cannot reset')
    r = svc:reset(10, 'prop_tv_flat_01'); assert(r.ok and published.prop_tv_flat_01.w == 1, 'reset falls back to the default')
    r = svc:reset(10, 'prop_tv_flat_02'); assert(r.ok and published.prop_tv_flat_02 == nil, 'reset removes a model with no default')
end

-- ===== wiring (server/main.lua) =====
do
    local events, commands, bag, notes = {}, {}, {}, {}
    Config = { Admin = { ace = { 'ziks_tv.admin', 'command' } }, Screens = {} }
    GlobalState = setmetatable({}, { __newindex = function(_, k, v) bag[k] = v end, __index = function(_, k) return bag[k] end })
    _G.json = json
    function RegisterNetEvent(n, f) events[n] = f end
    function RegisterCommand(n, f) commands[n] = f end
    function TriggerClientEvent(n, target, ...) notes[#notes + 1] = { n, target, ... } end
    function IsPlayerAceAllowed(src, ace) return src == 12 and ace == 'ziks_tv.admin' end
    function GetResourceState() return 'missing' end
    function LoadResourceFile() return nil end
    function SaveResourceFile() return true end
    function GetCurrentResourceName() return 'ziks-tv' end
    function CreateThread(f) local co = coroutine.create(f); assert(coroutine.resume(co)) end
    function Wait() if coroutine.isyieldable() then coroutine.yield() end end
    function GetGameTimer() return 5000000 end
    TVCore, TVQuad = Core, dofile('shared/quad.lua')
    dofile('server/tvs.lua')
    dofile('server/accessstore.lua')
    dofile('server/access.lua')
    dofile('server/listsstore.lua')
    dofile('server/lists.lua')
    dofile('server/apps.lua')
    local exported, handlers, invoking = {}, {}, 'ziks-tv-movies'
    -- mock FiveM exports: exports('name', fn) registers an export for the CURRENT resource;
    -- exports['resourceName'] returns that resource's export table.
    -- FiveM's export tables support :FunctionName(args) by dropping the self argument.
    local exportTables = {}
    local currentResource = 'ziks-tv'  -- the resource whose exports we're defining (server/main.lua)
    local function makeExportTable(name)
        local t = exportTables[name] or {}
        exportTables[name] = t
        return setmetatable({}, {
            __index = t,
            __call = function(self, ...)
                -- FiveM: exports['res']:Fn(args) calls the exported function with just args
                -- We simulate this by returning a callable table
            end,
        })
    end
    exports = setmetatable({}, {
        __call = function(_, name, f)
            exportTables[currentResource] = exportTables[currentResource] or {}
            exportTables[currentResource][name] = f
        end,
        __index = function(_, name)
            local t = exportTables[name] or {}
            -- Make it callable with : syntax by wrapping functions
            local wrapped = {}
            for k, v in pairs(t) do
                if type(v) == 'function' then
                    wrapped[k] = function(_, ...) return v(...) end  -- drop self
                else
                    wrapped[k] = v
                end
            end
            return wrapped
        end,
    })
    function GetInvokingResource() return invoking end
    function AddEventHandler(n, f) handlers[n] = f end
    local pl = { ['1'] = { x = 100.4, y = -50.4, z = 30, b = 0 }, ['2'] = { x = 101, y = -50, z = 30, b = 0 }, ['12'] = { x = 100.9, y = -50.2, z = 30, b = 0 } }   -- 12 = the admin, not in GetPlayers
    function GetPlayers() return { '1', '2' } end
    function GetPlayerPed(src) return src end
    function GetEntityCoords(ped) local p = pl[tostring(ped)]; return { x = p.x, y = p.y, z = p.z } end
    function GetPlayerRoutingBucket(src) return pl[tostring(src)].b end
    assert(loadfile('server/main.lua'))()
    assert(bag['ziks-tv:screens'] ~= nil, 'state bag published at start')
    assert(events['ziks-tv:saveScreen'] and events['ziks-tv:resetScreen'] and events['ziks-tv:requestAdmin'])
    source = 11; events['ziks-tv:saveScreen']('prop_tv_flat_01', good)
    assert(bag['ziks-tv:screens'].prop_tv_flat_01 == nil, 'unauthorised event does nothing')
    source = 12; events['ziks-tv:saveScreen']('prop_tv_flat_01', good)
    assert(bag['ziks-tv:screens'].prop_tv_flat_01.w == 1.2, 'ACE ziks_tv.admin may save')
    assert(#notes > 0 and notes[#notes][2] == 12, 'result is sent back to the caller')
    source = 12; events['ziks-tv:requestAdmin']()
    assert(notes[#notes][1] == 'ziks-tv:admin' and notes[#notes][3] == true, 'client can ask whether it is admin')
    events['ziks-tv:saveScreen']('prop_tv_flat_01', 'not a table'); events['ziks-tv:saveScreen'](5, nil)
    assert(bag['ziks-tv:screens'].prop_tv_flat_01.w == 1.2, 'garbage payloads are ignored')

    -- TV commands go through the service: power on reaches both players in the bucket
    assert(events['ziks-tv:cmd'] and events['ziks-tv:requestSnapshot'])
    local key = 'prop_tv_flat_01@201,-101,60'
    notes = {}
    source = 1; events['ziks-tv:cmd']('power', key, { on = true })
    local stateTargets = 0; for _, n in ipairs(notes) do if n[1] == 'ziks-tv:state' then stateTargets = stateTargets + 1 end end
    assert(stateTargets == 2, 'both players in the bucket get the state, got ' .. stateTargets)
    notes = {}; source = 2; events['ziks-tv:requestSnapshot']()
    assert(notes[1][1] == 'ziks-tv:apps' and notes[2][1] == 'ziks-tv:snapshot' and notes[2][2] == 2 and #notes[2][3] == 1 and notes[2][3][1].key == key, 'late joiner gets the app list and the snapshot')
    -- addon apps: RegisterApp export -> clients are told; a late joiner gets the list with the snapshot; play goes through the addon's validate
    notes = {}
    local res = exports['ziks-tv']:RegisterApp({ id = 'movies', scripts = { 'html/movies.js' }, validate = function(d) if type(d) == 'table' and d.kp == 1 then return { kp = 1 } end return nil, 'Invalid id.' end })
    assert(res.ok == true and notes[#notes][1] == 'ziks-tv:apps' and notes[#notes][2] == -1 and notes[#notes][3][1].id == 'movies', 'registering tells every client')
    assert(notes[#notes][3][1].scripts[1] == 'https://cfx-nui-ziks-tv-movies/html/movies.js' and notes[#notes][3][1].validate == nil)
    invoking = 'intruder'; assert(exports['ziks-tv']:RegisterApp({ id = 'movies', scripts = { 'html/x.js' }, validate = function() end }).ok == false, 'an id cannot be taken over'); invoking = 'ziks-tv-movies'
    assert(exports['ziks-tv']:RegisterApp({ id = 'link', scripts = { 'html/x.js' }, validate = function() end }).ok == false, 'link is built in')
    notes = {}; source = 2; events['ziks-tv:requestSnapshot']()
    assert(notes[1][1] == 'ziks-tv:apps' and notes[1][2] == 2 and #notes[1][3] == 1 and notes[2][1] == 'ziks-tv:snapshot', 'apps come before the snapshot')
    notes = {}; source = 1; events['ziks-tv:cmd']('play', key, { kind = 'app', app = 'movies', data = { kp = 1 } })
    assert(notes[#notes][1] == 'ziks-tv:state' and notes[#notes][3].app.id == 'movies', 'an app can play')
    events['ziks-tv:cmd']('play', key, { kind = 'app', app = 'movies', data = { kp = 2 } })
    assert(notes[#notes][1] == 'ziks-tv:result' and notes[#notes][3].message == 'Invalid id.', 'the addon refuses bad data')
    notes = {}; handlers.onResourceStop('ziks-tv-movies')
    local stopped = false; for _, n in ipairs(notes) do if n[1] == 'ziks-tv:state' and n[3].view == 'home' then stopped = true end end
    assert(stopped and notes[#notes][1] == 'ziks-tv:apps' and #notes[#notes][3] == 0, 'stopping the addon stops its TVs and removes the app')
    handlers.onResourceStop('some-other-resource')
    notes = {}; source = 1; events['ziks-tv:cmd']('play', key, { kind = 'url', value = 'http://bad.example/x.mp4' })
    assert(notes[#notes][1] == 'ziks-tv:result' and notes[#notes][3].ok == false, 'a refused command tells the caller')
    notes = {}; pl['2'].x = 900; source = 2; events['ziks-tv:cmd']('ended', key, { rev = 1 }); events['ziks-tv:cmd']('play', key, { kind = 'url', value = 'https://media.example.com/a.mp4', ifRev = 1 })
    for _, n in ipairs(notes) do assert(n[1] ~= 'ziks-tv:result', 'out-of-range end-of-video reports never toast') end
    pl['2'].x = 101
    events['ziks-tv:cmd'](5, nil, nil); events['ziks-tv:cmd']('power', 7, {})

    -- access control through the real events: the answer goes to the asking player only, the policy is admin-only, commands are enforced
    assert(events['ziks-tv:access'] and handlers.playerDropped, 'access event + dropped handler registered')
    notes = {}; source = 2; events['ziks-tv:access']('save', key, { mode = 'admins', jobs = {}, onDuty = false })
    assert(#notes == 1 and notes[1][1] == 'ziks-tv:access' and notes[1][2] == 2 and notes[1][3].ok == false and notes[1][3].message == 'Admin only.', 'a normal player cannot lock a TV')
    notes = {}; source = 12; events['ziks-tv:access']('save', key, { mode = 'admins', jobs = {}, onDuty = false })
    local reply; for _, n in ipairs(notes) do if n[1] == 'ziks-tv:access' then reply = n end end
    assert(reply and reply[2] == 12 and reply[3].ok and reply[3].access.policy.mode == 'admins' and reply[3].access.pin:match('^%d%d%d%d$'), 'admin locks the TV and sees the PIN')
    notes = {}; source = 2; events['ziks-tv:access']('status', key, {})
    local st = notes[1][3].access; assert(notes[1][2] == 2 and st.locked and not st.allowed and not st.pin and not st.policy and not st.jobs, 'a normal player learns only that it is locked')
    notes = {}; source = 2; events['ziks-tv:cmd']('pause', key, {})
    assert(notes[#notes][1] == 'ziks-tv:result' and notes[#notes][3].message == 'This TV is locked.', 'locked: a forged command is refused')
    notes = {}; source = 12; events['ziks-tv:cmd']('volume', key, { v = 0.4 })
    for _, n in ipairs(notes) do if n[1] == 'ziks-tv:state' then assert(n[3].pin == nil and n[3].policy == nil and n[3].access == nil, 'no access data in the shared state') end end
    notes = {}; source = 2; events['ziks-tv:access']('status', key, {}); notes = {}; handlers.playerDropped()
    events['ziks-tv:access'](5, key, {}); events['ziks-tv:access']('status', 7, {})
    local bad = false; for _, n in ipairs(notes) do if n[1] == 'ziks-tv:access' then bad = true end end
    assert(not bad, 'garbage access events are ignored')
end
print('server tests passed')
