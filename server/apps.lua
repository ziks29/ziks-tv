-- ziks-tv app registry (server): addon resources register an app, the page loads its scripts, the server asks it
-- to validate the data of its play commands. Pure (testable); server/main.lua wires the exports and events.
TVApps = {}
local M = TVApps
M.__index = M

function M.new() return setmetatable({ byId = {}, seq = 0 }, M) end

---@param resource string  the resource that registers (GetInvokingResource())
---@param def table        { id = 'movies', scripts = { 'html/a.js', ... }, validate = function(data) -> table | nil, err }
---@return boolean ok, string|nil err
function M:register(resource, def)
    if not TVCore.validResource(resource) then return false, 'invalid resource name' end
    if type(def) ~= 'table' then return false, 'definition must be a table' end
    if not TVCore.validAppId(def.id) then return false, 'invalid app id (a-z 0-9 _, starts with a letter, not link/power/settings)' end
    if type(def.validate) ~= 'function' and type(def.validate) ~= 'table' then return false, 'validate must be a function' end
    if type(def.scripts) ~= 'table' or #def.scripts < 1 or #def.scripts > 8 then return false, 'scripts: 1-8 files under html/' end
    local urls = {}
    for i, path in ipairs(def.scripts) do
        if not TVCore.validScript(path) then return false, 'invalid script path: ' .. tostring(path) end
        urls[i] = ('https://cfx-nui-%s/%s'):format(resource, path)
    end
    local old = self.byId[def.id]
    if old and old.resource ~= resource then return false, 'app id already used by ' .. old.resource end
    self.seq = old and old.order or self.seq + 1
    self.byId[def.id] = { id = def.id, resource = resource, scripts = urls, validate = def.validate, order = self.seq }
    return true
end

function M:get(id) return self.byId[id] end

---@return string[] ids removed
function M:dropResource(resource)
    local gone = {}
    for id, a in pairs(self.byId) do
        if a.resource == resource then gone[#gone + 1] = id end
    end
    for _, id in ipairs(gone) do self.byId[id] = nil end
    table.sort(gone)
    return gone
end

---What clients get: id + script urls, in registration order (that is the tile order on the home screen).
function M:list()
    local out = {}
    for _, a in pairs(self.byId) do out[#out + 1] = a end
    table.sort(out, function(x, y) return x.order < y.order end)
    for i, a in ipairs(out) do out[i] = { id = a.id, scripts = a.scripts } end
    return out
end

return M
