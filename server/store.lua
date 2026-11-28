-- ziks-tv screen storage: oxmysql when available, otherwise a JSON file in the resource's data/ folder.
-- Injected deps keep this testable: { mysql = {query(sql,args), update(sql,args)} | nil, json, readFile(), writeFile(str) }
TVStore = {}
local M = TVStore
M.__index = M

local CREATE = [[CREATE TABLE IF NOT EXISTS ziks_tv_screens (
    model VARCHAR(64) NOT NULL PRIMARY KEY,
    x DOUBLE NOT NULL, y DOUBLE NOT NULL, z DOUBLE NOT NULL,
    w DOUBLE NOT NULL, h DOUBLE NOT NULL,
    tilt DOUBLE NOT NULL DEFAULT 0, heading DOUBLE NOT NULL DEFAULT 0,
    updated_by VARCHAR(64) NULL,
    updated_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP
)]]

function M.new(deps)
    return setmetatable({ mysql = deps.mysql, json = deps.json, readFile = deps.readFile, writeFile = deps.writeFile, cache = nil }, M)
end

local function spec(row)
    return { x = row.x, y = row.y, z = row.z, w = row.w, h = row.h, tilt = row.tilt or 0, heading = row.heading or 0 }
end

---@return table<string, table> model -> spec
function M:load()
    if self.mysql then
        self.mysql.update(CREATE, {})
        local out = {}
        for _, row in ipairs(self.mysql.query('SELECT model, x, y, z, w, h, tilt, heading FROM ziks_tv_screens', {}) or {}) do
            out[row.model] = spec(row)
        end
        return out
    end
    local raw = self.readFile and self.readFile() or nil
    local ok, decoded = pcall(self.json.decode, raw or '')
    self.cache = (ok and type(decoded) == 'table') and decoded or {}
    local copy = {}
    for k, v in pairs(self.cache) do copy[k] = v end
    return copy
end

function M:save(model, s, by)
    if self.mysql then
        self.mysql.update([[INSERT INTO ziks_tv_screens (model, x, y, z, w, h, tilt, heading, updated_by)
            VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)
            ON DUPLICATE KEY UPDATE x = VALUES(x), y = VALUES(y), z = VALUES(z), w = VALUES(w), h = VALUES(h),
                tilt = VALUES(tilt), heading = VALUES(heading), updated_by = VALUES(updated_by)]],
            { model, s.x, s.y, s.z, s.w, s.h, s.tilt, s.heading, by })
        return true
    end
    self.cache = self.cache or {}
    self.cache[model] = spec(s)
    return self.writeFile(self.json.encode(self.cache)) ~= false
end

function M:remove(model)
    if self.mysql then
        self.mysql.update('DELETE FROM ziks_tv_screens WHERE model = ?', { model })
        return true
    end
    self.cache = self.cache or {}
    self.cache[model] = nil
    return self.writeFile(self.json.encode(self.cache)) ~= false
end

return M
