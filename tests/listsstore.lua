-- Playlist + history storage: DB path (diff writes in one transaction, failure changes nothing, one-time JSON import), JSON fallback, and the lists service on top
dofile('shared/core.lua')
dofile('server/listsstore.lua')
dofile('server/lists.lua')
local json = {}
local function isArray(t) local n = 0; for _ in pairs(t) do n = n + 1 end; return n == #t end
function json.encode(v)
    if type(v) == 'string' then return '"' .. v:gsub('\\', '\\\\'):gsub('"', '\\"') .. '"' end
    if type(v) ~= 'table' then return tostring(v) end
    local parts = {}
    if isArray(v) then
        for i, x in ipairs(v) do parts[i] = json.encode(x) end
        return '[' .. table.concat(parts, ',') .. ']'
    end
    local keys = {}; for k in pairs(v) do keys[#keys + 1] = k end; table.sort(keys, function(a, b) return tostring(a) < tostring(b) end)
    for _, k in ipairs(keys) do parts[#parts + 1] = json.encode(tostring(k)) .. ':' .. json.encode(v[k]) end
    return '{' .. table.concat(parts, ',') .. '}'
end
function json.decode(s)
    local pos = 1
    local function ws() pos = s:find('%S', pos) or #s + 1 end
    local value
    local function str()
        local out, i = {}, pos + 1
        while true do
            local c = s:sub(i, i)
            if c == '"' then pos = i + 1; return table.concat(out) end
            if c == '\\' then i = i + 1; c = s:sub(i, i) end
            if c == '' then error('bad json') end
            out[#out + 1] = c; i = i + 1
        end
    end
    function value()
        ws()
        local c = s:sub(pos, pos)
        if c == '{' then
            local t = {}; pos = pos + 1; ws()
            if s:sub(pos, pos) == '}' then pos = pos + 1; return t end
            while true do
                ws(); local k = str(); ws(); assert(s:sub(pos, pos) == ':', 'bad json'); pos = pos + 1
                t[k] = value(); ws()
                local d = s:sub(pos, pos); pos = pos + 1
                if d == '}' then return t end
                assert(d == ',', 'bad json')
            end
        elseif c == '[' then
            local t = {}; pos = pos + 1; ws()
            if s:sub(pos, pos) == ']' then pos = pos + 1; return t end
            while true do
                t[#t + 1] = value(); ws()
                local d = s:sub(pos, pos); pos = pos + 1
                if d == ']' then return t end
                assert(d == ',', 'bad json')
            end
        elseif c == '"' then return str()
        else
            local lit = s:match('^[%w%.%-]+', pos); assert(lit, 'bad json'); pos = pos + #lit
            if lit == 'true' then return true elseif lit == 'false' then return false end
            return assert(tonumber(lit), 'bad json')
        end
    end
    local v = value(); ws(); assert(pos > #s, 'bad json'); return v
end

local function fakeDb()
    local db = { rows = {}, created = 0, fail = false, tx = 0 }
    local function run(sql, a)
        if sql:find('CREATE TABLE', 1, true) then db.created = db.created + 1
        elseif sql:find('INSERT INTO ziks_tv_lists', 1, true) then db.rows[a[1]] = { tv_id = a[1], queue = a[2], repeat_on = a[3], history = a[4] }
        elseif sql:find('DELETE FROM ziks_tv_lists', 1, true) then db.rows[a[1]] = nil
        else error('unexpected sql ' .. sql) end
    end
    db.mysql = {
        update = function(sql, a) run(sql, a); return 0 end,
        query = function() local out = {}; for _, r in pairs(db.rows) do out[#out + 1] = r end; return out end,
        transaction = function(q)
            if db.fail then error('db down') end
            db.tx = db.tx + 1
            local copy = {}; for k, v in pairs(db.rows) do copy[k] = v end
            local ok = pcall(function() for _, x in ipairs(q) do run(x[1], x[2]) end end)
            if not ok then db.rows = copy; return false end
            return true
        end,
    }
    return db
end
local function store(db, file)
    file = file or { text = '' }
    return TVListsStore.new({ mysql = db and db.mysql, json = json, readFile = function() return file.text end,
        writeFile = function(s) file.text = s; return true end, writeBackup = function(s) file.backup = s; return true end,
        log = function(m) file.log = m end }), file
end
local ID1, ID2 = '0:prop_tv@0,0,0', '0:prop_tv@4,0,0'
local function data()
    return {
        queues = { [ID1] = { items = { { kind = 'url', value = 'https://cdn.example.com/a.mp4' }, { kind = 'youtube', value = 'https://youtu.be/M7lc1UVf-VE', yt = 'M7lc1UVf-VE', title = 'Real "title"' } }, repeatOn = true } },
        history = {
            [ID1] = { link = { { kind = 'url', value = 'https://cdn.example.com/a.mp4' } }, movies = { { kind = 'app', app = 'movies', data = { kp = 301, title = 'Matrix' }, title = 'Matrix' } } },
            [ID2] = { link = { { kind = 'url', value = 'https://cdn.example.com/b.mp4' } } },
        },
    }
end

-- ---- DB: table created, round trip keeps queue order, repeat, titles, app history
do
    local db = fakeDb(); local s = store(db)
    local first = s:load()
    assert(next(first.queues) == nil and next(first.history) == nil and db.created == 1, 'empty, table created once')
    assert(s:save(data()) == true and db.rows[ID1] and db.rows[ID2])
    local back = store(db):load()
    local q = back.queues[ID1]
    assert(#q.items == 2 and q.items[1].value:find('a.mp4', 1, true) and q.items[2].title == 'Real "title"' and q.repeatOn == true, 'queue order, title, repeat')
    assert(back.queues[ID2] == nil, 'history-only TV has no queue')
    assert(back.history[ID1].movies[1].data.kp == 301 and back.history[ID2].link[1].value:find('b.mp4', 1, true), 'history per app per TV')
end

-- ---- only changed TVs are written; an unchanged save writes nothing; removed TVs are deleted
do
    local db = fakeDb(); local s = store(db); s:load(); s:save(data())
    local writes = 0; local orig = db.mysql.transaction
    db.mysql.transaction = function(q) writes = writes + #q; return orig(q) end
    assert(s:save(data()) and writes == 0, 'same data (other table instances): nothing written')
    local d = data(); d.history[ID2].link[1].title = 'B'
    assert(s:save(d) and writes == 1 and db.rows[ID2].history:find('"title":"B"', 1, true) and db.rows[ID1], 'one changed TV = one row')
    local d2 = data(); d2.history[ID2] = nil
    assert(s:save(d2) and writes == 2 and db.rows[ID2] == nil, 'a TV with nothing left is deleted')
    local d3 = data(); d3.queues[ID1] = nil
    assert(s:save(d3) and db.rows[ID1] and db.rows[ID1].queue == '[]' and db.rows[ID1].repeat_on == 0, 'cleared playlist keeps the history row')
end

-- ---- a failing database: false, nothing half-written, the retry writes it
do
    local db = fakeDb(); local s = store(db); s:load(); s:save({ queues = {}, history = { [ID1] = data().history[ID1] } })
    db.fail = true
    assert(s:save(data()) == false and db.rows[ID2] == nil, 'failure reported')
    db.fail = false
    assert(s:save(data()) == true and db.rows[ID2], 'retry writes it')
end

-- ---- first start on the DB: old data/lists.json imported once, backed up, emptied
do
    local db = fakeDb()
    local s, file = store(db, { text = json.encode(data()) })
    local got = s:load()
    assert(#got.queues[ID1].items == 2 and db.rows[ID1] and db.rows[ID2], 'imported')
    assert(file.backup and file.text == '{}' and file.log:find('imported 2', 1, true), 'backup, old file emptied, logged')
    s:save({ queues = {}, history = {} }); assert(next(db.rows) == nil)
    local g2 = store(db, file):load(); assert(next(g2.queues) == nil and next(g2.history) == nil, 'no re-import')
    local db2 = fakeDb(); db2.mysql.update('INSERT INTO ziks_tv_lists', { ID2, '[]', 0, '{"link":[{"kind":"url","value":"https://x.example.com/z.mp4"}]}' })
    local g3 = store(db2, { text = json.encode(data()) }):load()
    assert(g3.history[ID2].link[1].value:find('z.mp4', 1, true) and g3.history[ID1] == nil, 'database wins over the file')
    local db3 = fakeDb(); db3.fail = true
    local s4, f4 = store(db3, { text = json.encode(data()) }); local g4 = s4:load()
    assert(next(g4.queues) == nil and f4.text ~= '{}' and not f4.backup, 'failed import: file untouched')
end

-- ---- no database: the old file behaviour
do
    local s, file = store(nil, { text = json.encode(data()) })
    assert(#s:load().queues[ID1].items == 2)
    assert(s:save({ queues = {}, history = { [ID2] = data().history[ID2] } }) == true and file.text:find('b.mp4', 1, true) and not file.text:find('a.mp4', 1, true))
    assert(next(store(nil, { text = 'not json' }):load()) == nil, 'garbage file: empty')
end
-- ---- the REAL lists service on the store, with a restart in between (the service calls store.load() / store.save(t) with a dot)
do
    local TV = TVCore.tvId(0, 'prop_tv', 0, 0, 0)
    local db = fakeDb()
    local L = TVLists.new({ store = store(db) })                       -- the same object the server hands to the service
    L:add(TV, TVLists.entryFromLink('https://youtu.be/aaaaaaaaaaa')); L:add(TV, TVLists.entryFromLink('https://cdn.example.com/x.mp4')); L:setRepeat(TV, true)
    for i = 1, 3 do L:remember(TV, { kind = 'url', value = 'https://cdn.example.com/h' .. i .. '.mp4' }) end   -- newest = h3
    L:remember(TV, { kind = 'app', app = 'movies', data = { kp = 5, title = 'Film' } })
    assert(db.rows[TV], 'the service really wrote a row')
    local R = TVLists.new({ store = store(db) })                       -- "server restart": a new service on the same database
    local q = R:queue(TV)
    assert(#q.items == 2 and q.items[1].yt == 'aaaaaaaaaaa' and q.repeatOn == true, 'playlist and repeat survive')
    local h = R:snapshot(TV).history
    assert(#h.link == 3 and h.link[1].value:find('h3', 1, true) and h.link[3].value:find('h1', 1, true), 'history order survives (newest first)')
    assert(h.movies[1].data.kp == 5 and h.movies[1].title == 'Film', 'addon history survives')
    R:remember(TV, { kind = 'url', value = 'https://cdn.example.com/h4.mp4' })
    local R2 = TVLists.new({ store = store(db) }); assert(R2:snapshot(TV).history.link[1].value:find('h4', 1, true) and #R2:snapshot(TV).history.link == 4, 'second restart too')
    -- a broken store is reported (printed), not silent
    local said; local oldPrint = print; print = function(m) said = m end
    TVLists.new({ store = { load = function() error('boom') end, save = function() return false end } }):add(TV, TVLists.entryFromLink('https://cdn.example.com/y.mp4'))
    print = oldPrint; assert(said and said:find('could not save', 1, true), 'save failure is logged')
end
print('listsstore tests passed')
