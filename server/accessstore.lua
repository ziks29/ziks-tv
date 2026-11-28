-- ziks-tv per-TV settings storage (who may control, draw distance, volume radius): oxmysql when available, else data/access.json.
-- Same interface the access service already used: load() -> { [tvId] = policy }, save(all) -> true | false.
-- The DB keeps one row per TV; save() writes only what changed, in ONE transaction (all or nothing), so a failed save changes nothing.
-- Deps: { mysql = { query(sql,args), update(sql,args), transaction({ {sql,args}, ... }) -> bool } | nil, json, readFile(), writeFile(str), writeBackup(str)|nil, log(msg)|nil }
TVAccessStore = {}
local M = TVAccessStore
M.__index = M

local CREATE = [[CREATE TABLE IF NOT EXISTS ziks_tv_access (
    tv_id VARCHAR(128) NOT NULL PRIMARY KEY,
    mode VARCHAR(16) NOT NULL DEFAULT 'public',
    jobs TEXT NOT NULL,
    on_duty TINYINT(1) NOT NULL DEFAULT 0,
    draw_range INT NULL,
    hear_range INT NULL,
    updated_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP
)]]
local UPSERT = [[INSERT INTO ziks_tv_access (tv_id, mode, jobs, on_duty, draw_range, hear_range) VALUES (?, ?, ?, ?, ?, ?)
    ON DUPLICATE KEY UPDATE mode = VALUES(mode), jobs = VALUES(jobs), on_duty = VALUES(on_duty), draw_range = VALUES(draw_range), hear_range = VALUES(hear_range)]]

function M.new(d)
    return setmetatable({ d = d, last = {} }, M)
end

local function same(a, b) return a ~= nil and b ~= nil and a.enc == b.enc end

---A policy as stored: a stable text form (jobs sorted) so "did it change" is a string compare.
local function encode(self, p)
    local names = {}
    for name in pairs(p.jobs or {}) do names[#names + 1] = name end
    table.sort(names)
    local parts = {}
    for _, name in ipairs(names) do parts[#parts + 1] = ('%s=%d'):format(name, p.jobs[name]) end
    return table.concat(parts, ',')
end

local function row(self, id, p)
    local jobs = {}
    for k, v in pairs(p.jobs or {}) do jobs[k] = v end
    return { id = id, mode = p.mode, jobs = jobs, onDuty = p.onDuty == true, range = p.range, hear = p.hear,
        enc = table.concat({ tostring(p.mode), tostring(p.onDuty == true), tostring(p.range), tostring(p.hear), encode(self, p) }, '|') }
end

local function jsonLoad(self)
    local ok, t = pcall(self.d.json.decode, self.d.readFile and self.d.readFile() or '')
    return ok and type(t) == 'table' and t or {}
end

local function snapshot(self, all)
    local snap = {}
    for id, p in pairs(all) do snap[id] = row(self, id, p) end
    return snap
end

local function writes(self, all)
    local q = {}
    for id, p in pairs(all) do
        local r = row(self, id, p)
        if not same(r, self.last[id]) then
            q[#q + 1] = { UPSERT, { id, r.mode, self.d.json.encode(r.jobs), r.onDuty and 1 or 0, r.range, r.hear } }
        end
    end
    for id in pairs(self.last) do
        if all[id] == nil then q[#q + 1] = { 'DELETE FROM ziks_tv_access WHERE tv_id = ?', { id } } end
    end
    return q
end

---@return table<string, table> tvId -> raw policy (the access service cleans every one of them)
function M:load()
    local db = self.d.mysql
    if not db then return jsonLoad(self) end
    db.update(CREATE, {})
    local out = {}
    for _, r in ipairs(db.query('SELECT tv_id, mode, jobs, on_duty, draw_range, hear_range FROM ziks_tv_access', {}) or {}) do
        local okj, jobs = pcall(self.d.json.decode, r.jobs or '{}')
        out[r.tv_id] = { mode = r.mode, jobs = okj and type(jobs) == 'table' and jobs or {}, onDuty = r.on_duty == 1 or r.on_duty == true,
            range = r.draw_range, hear = r.hear_range }
    end
    if next(out) == nil then                         -- first start on the database: take over the old JSON file once
        local old = jsonLoad(self)
        if next(old) ~= nil then
            self.last = {}
            local q = writes(self, old)
            local okT, doneT = pcall(db.transaction, q)
            if okT and doneT == true then
                out = old
                if self.d.writeBackup then self.d.writeBackup(self.d.json.encode(old)) end   -- kept as data/access.migrated.json
                if self.d.writeFile then self.d.writeFile('{}') end                          -- so an emptied table never re-imports stale rules
                if self.d.log then self.d.log(('imported %d TV setting(s) from data/access.json into the database'):format(#q)) end
            end
        end
    end
    self.last = snapshot(self, out)
    return out
end

function M:save(all)
    local db = self.d.mysql
    if not db then return self.d.writeFile(self.d.json.encode(all)) ~= false end
    local q = writes(self, all)
    if #q == 0 then return true end
    local ok, done = pcall(db.transaction, q)
    if not ok or done ~= true then return false end
    self.last = snapshot(self, all)
    return true
end

return M
