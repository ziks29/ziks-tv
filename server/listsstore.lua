-- ziks-tv playlist + history storage: oxmysql when available, else data/lists.json.
-- Interface the lists service uses: load() -> { queues = { [tvId] = { items, repeatOn } }, history = { [tvId] = { [app] = { entries } } } }, save(all) -> true | false.
-- The DB keeps one row per TV; save() writes only the TVs that changed, in ONE transaction (all or nothing), so a failed save changes nothing.
-- Deps: { mysql = { query(sql,args), update(sql,args), transaction({ {sql,args}, ... }) -> bool } | nil, json, readFile(), writeFile(str) -> bool, writeBackup(str)|nil, log(msg)|nil }
TVListsStore = {}
local M = TVListsStore
M.__index = M

local CREATE = [[CREATE TABLE IF NOT EXISTS ziks_tv_lists (
    tv_id VARCHAR(128) NOT NULL PRIMARY KEY,
    queue MEDIUMTEXT NOT NULL,
    repeat_on TINYINT(1) NOT NULL DEFAULT 0,
    history MEDIUMTEXT NOT NULL,
    updated_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP
)]]
local UPSERT = [[INSERT INTO ziks_tv_lists (tv_id, queue, repeat_on, history) VALUES (?, ?, ?, ?)
    ON DUPLICATE KEY UPDATE queue = VALUES(queue), repeat_on = VALUES(repeat_on), history = VALUES(history)]]

---load / save work called with a dot or a colon (the lists service calls `store.load()` / `store.save(t)` without self).
function M.new(d)
    local self = setmetatable({ d = d, last = {} }, M)
    self.load = function() return M.load(self) end
    self.save = function(a, b) return M.save(self, b ~= nil and b or a) end
    return self
end

---Canonical text of a value (sorted keys): the same data always gives the same string, so "did it change" is a string compare.
local function canon(v)
    if type(v) ~= 'table' then return type(v) == 'string' and ('%q'):format(v) or tostring(v) end
    local keys = {}
    for k in pairs(v) do keys[#keys + 1] = k end
    table.sort(keys, function(a, b) return tostring(a) < tostring(b) end)
    local parts = {}
    for _, k in ipairs(keys) do parts[#parts + 1] = tostring(k) .. '=' .. canon(v[k]) end
    return '{' .. table.concat(parts, ',') .. '}'
end

---Per-TV rows { id = { items, repeatOn, history, enc } } from the service's table.
local function rows(all)
    local out = {}
    for id, q in pairs(type(all.queues) == 'table' and all.queues or {}) do
        out[id] = out[id] or { items = {}, repeatOn = false, history = {} }
        out[id].items = q.items or {}; out[id].repeatOn = q.repeatOn == true
    end
    for id, apps in pairs(type(all.history) == 'table' and all.history or {}) do
        out[id] = out[id] or { items = {}, repeatOn = false, history = {} }
        out[id].history = apps
    end
    for _, r in pairs(out) do r.enc = canon({ r.items, r.repeatOn, r.history }) end
    return out
end

local function snapshot(r)
    local s = {}
    for id, row in pairs(r) do s[id] = row.enc end
    return s
end

local function writes(self, r)
    local q = {}
    for id, row in pairs(r) do
        if self.last[id] ~= row.enc then
            q[#q + 1] = { UPSERT, { id, self.d.json.encode(row.items), row.repeatOn and 1 or 0, self.d.json.encode(row.history) } }
        end
    end
    for id in pairs(self.last) do
        if r[id] == nil then q[#q + 1] = { 'DELETE FROM ziks_tv_lists WHERE tv_id = ?', { id } } end
    end
    return q
end

local function jsonLoad(self)
    local ok, t = pcall(self.d.json.decode, self.d.readFile and self.d.readFile() or '')
    return ok and type(t) == 'table' and t or {}
end

local function empty(t) return next(t.queues or {}) == nil and next(t.history or {}) == nil end

---@return table { queues, history } (the lists service cleans every entry)
function M.load(self)
    local db = self.d.mysql
    if not db then return jsonLoad(self) end
    db.update(CREATE, {})
    local out = { queues = {}, history = {} }
    for _, r in ipairs(db.query('SELECT tv_id, queue, repeat_on, history FROM ziks_tv_lists', {}) or {}) do
        local okq, items = pcall(self.d.json.decode, r.queue or '[]')
        local okh, hist = pcall(self.d.json.decode, r.history or '{}')
        if okq and type(items) == 'table' and #items > 0 then out.queues[r.tv_id] = { items = items, repeatOn = r.repeat_on == 1 or r.repeat_on == true } end
        if okh and type(hist) == 'table' and next(hist) ~= nil then out.history[r.tv_id] = hist end
    end
    if empty(out) then                              -- first start on the database: take over the old JSON file once
        local old = jsonLoad(self)
        if not empty(old) then
            self.last = {}
            local q = writes(self, rows(old))
            local okT, doneT = pcall(db.transaction, q)
            if okT and doneT == true then
                out = { queues = old.queues or {}, history = old.history or {} }
                if self.d.writeBackup then self.d.writeBackup(self.d.json.encode(old)) end   -- kept as data/lists.migrated.json
                if self.d.writeFile then self.d.writeFile('{}') end                          -- an emptied table never re-imports stale lists
                if self.d.log then self.d.log(('imported %d TV playlist/history record(s) from data/lists.json into the database'):format(#q)) end
            end
        end
    end
    self.last = snapshot(rows(out))
    return out
end

function M.save(self, all)
    local db = self.d.mysql
    if not db then return self.d.writeFile(self.d.json.encode(all)) ~= false end
    local r = rows(all)
    local q = writes(self, r)
    if #q == 0 then return true end
    local ok, done = pcall(db.transaction, q)
    if not ok or done ~= true then return false end
    self.last = snapshot(r)
    return true
end

return M
