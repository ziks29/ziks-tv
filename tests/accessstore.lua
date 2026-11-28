-- TV settings storage: the DB path (diff writes in one transaction, failure changes nothing, one-time JSON import) and the JSON fallback
dofile('server/accessstore.lua')
local json = {}
function json.encode(t)   -- tiny deterministic encoder for the flat tables used here (the real server uses the FiveM json)
    local keys = {}; for k in pairs(t) do keys[#keys + 1] = k end; table.sort(keys)
    local parts = {}
    for _, k in ipairs(keys) do
        local v = t[k]
        if type(v) == 'table' then v = json.encode(v) elseif type(v) == 'string' then v = '"' .. v .. '"' else v = tostring(v) end
        parts[#parts + 1] = '"' .. tostring(k) .. '":' .. v
    end
    return '{' .. table.concat(parts, ',') .. '}'
end
function json.decode(s)
    local lua = s:gsub('"([^"]-)":', '["%1"]=')
    local f = load('return ' .. lua)
    assert(f, 'bad json: ' .. s)
    return f()
end

-- an in-memory "oxmysql"
local function fakeDb()
    local db = { rows = {}, created = 0, fail = false }
    local function run(sql, a)
        if sql:find('CREATE TABLE', 1, true) then db.created = db.created + 1
        elseif sql:find('INSERT INTO ziks_tv_access', 1, true) then db.rows[a[1]] = { tv_id = a[1], mode = a[2], jobs = a[3], on_duty = a[4], draw_range = a[5], hear_range = a[6] }
        elseif sql:find('DELETE FROM ziks_tv_access', 1, true) then db.rows[a[1]] = nil
        else error('unexpected sql ' .. sql) end
    end
    db.mysql = {
        update = function(sql, a) run(sql, a); return 0 end,
        query = function()
            local out = {}; for _, r in pairs(db.rows) do out[#out + 1] = r end; return out
        end,
        transaction = function(q)
            if db.fail then error('db down') end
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
    return TVAccessStore.new({ mysql = db and db.mysql, json = json, readFile = function() return file.text end,
        writeFile = function(s) file.text = s; return true end, writeBackup = function(s) file.backup = s; return true end,
        log = function(m) file.log = m end }), file
end
local ID1, ID2 = '0:prop_tv@0,0,0', '0:prop_tv@4,0,0'
local P1 = { mode = 'jobs', jobs = { police = 1, ambulance = 0 }, onDuty = true, range = 25, hear = 8 }
local P2 = { mode = 'public', jobs = {}, onDuty = false, range = 30 }

-- ---- DB: table created, save + load round trip, every field survives
do
    local db = fakeDb(); local s = store(db)
    assert(next(s:load()) == nil and db.created == 1, 'empty table, created once')
    assert(s:save({ [ID1] = P1, [ID2] = P2 }) == true)
    local again = store(db):load()
    assert(again[ID1].mode == 'jobs' and again[ID1].jobs.police == 1 and again[ID1].jobs.ambulance == 0 and again[ID1].onDuty == true and again[ID1].range == 25 and again[ID1].hear == 8, 'job rule, duty, draw distance, volume radius')
    assert(again[ID2].mode == 'public' and again[ID2].range == 30 and again[ID2].hear == nil and again[ID2].onDuty == false, 'NULL stays nil (= default)')
end

-- ---- only what changed is written; removed TVs are deleted; an unchanged save writes nothing
do
    local db = fakeDb(); local s = store(db); s:load()
    s:save({ [ID1] = P1, [ID2] = P2 })
    local writes = 0; local orig = db.mysql.transaction
    db.mysql.transaction = function(q) writes = writes + #q; return orig(q) end
    assert(s:save({ [ID1] = P1, [ID2] = P2 }) and writes == 0, 'nothing changed: nothing written')
    local P1b = { mode = 'jobs', jobs = { police = 2, ambulance = 0 }, onDuty = true, range = 25, hear = 8 }
    assert(s:save({ [ID1] = P1b, [ID2] = P2 }) and writes == 1 and db.rows[ID1].jobs:find('"police":2', 1, true), 'one changed TV = one row written')
    assert(s:save({ [ID1] = P1b }) and writes == 2 and db.rows[ID2] == nil, 'a TV back to default is deleted')
    local P1c = { mode = 'jobs', jobs = { police = 2, ambulance = 0 }, onDuty = true, range = 25, hear = 9 }
    assert(s:save({ [ID1] = P1c }) and writes == 3 and db.rows[ID1].hear_range == 9, 'volume radius change alone is saved')
end

-- ---- a failing database: save reports false, the DB is untouched and the next save retries the same change
do
    local db = fakeDb(); local s = store(db); s:load(); s:save({ [ID1] = P1 })
    db.fail = true
    assert(s:save({ [ID1] = P1, [ID2] = P2 }) == false and db.rows[ID2] == nil, 'failure is reported, nothing half-written')
    db.fail = false
    assert(s:save({ [ID1] = P1, [ID2] = P2 }) == true and db.rows[ID2], 'the retry writes it')
end

-- ---- first start on the DB: the old data/access.json is imported once, kept as a backup, and emptied
do
    local db = fakeDb(); local old = { [ID1] = P1, [ID2] = P2 }
    local s, file = store(db, { text = json.encode(old) })
    local got = s:load()
    assert(got[ID1].range == 25 and got[ID2].range == 30 and db.rows[ID1] and db.rows[ID2], 'imported into the table')
    assert(file.backup and file.backup:find('police', 1, true) and file.text == '{}' and file.log:find('imported 2', 1, true), 'backup written, the old file emptied, logged')
    -- an admin later empties the table: a restart must NOT bring the old rules back
    s:save({}); assert(next(db.rows) == nil)
    local s2 = store(db, file); assert(next(s2:load()) == nil, 'no re-import')
    -- the table already has data: the file is never read over it
    local db2 = fakeDb(); db2.mysql.update('INSERT INTO ziks_tv_access', { ID2, 'admins', '{}', 0, nil, nil })
    local g3 = store(db2, { text = json.encode(old) }):load(); assert(g3[ID2].mode == 'admins' and g3[ID1] == nil, 'database wins over the file')
    -- a failed import leaves the file alone (retry next start)
    local db3 = fakeDb(); db3.fail = true; local s4, f4 = store(db3, { text = json.encode(old) }); local g4 = s4:load()
    assert(next(g4) == nil and f4.text ~= '{}' and not f4.backup, 'failed import: file untouched')
end

-- ---- no database (oxmysql missing / Config.Storage = json): the old file behaviour
do
    local s, file = store(nil, { text = json.encode({ [ID1] = P1 }) })
    assert(s:load()[ID1].range == 25)
    assert(s:save({ [ID2] = P2 }) == true and file.text:find(ID2, 1, true) and not file.text:find(ID1, 1, true), 'whole table written to the file')
    local s2 = store(nil, { text = 'not json' }); assert(next(s2:load()) == nil, 'garbage file: empty')
end
print('accessstore tests passed')
