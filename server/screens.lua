-- ziks-tv screen rectangles: validation, permissions, defaults, publishing.
-- deps: { store, publish(table), isAdmin(src), defaults = {model -> spec} }
TVScreens = {}
local M = TVScreens
M.__index = M

function M.new(deps)
    return setmetatable({ store = deps.store, publish = deps.publish, isAdmin = deps.isAdmin,
        defaults = deps.defaults or {}, saved = {} }, M)
end

local function copy(s) return { x = s.x, y = s.y, z = s.z, w = s.w, h = s.h, tilt = s.tilt or 0, heading = s.heading or 0 } end

---Stored specs win over the config defaults.
function M:merged()
    local out = {}
    for model, s in pairs(self.defaults) do out[model] = copy(s) end
    for model, s in pairs(self.saved) do out[model] = copy(s) end
    return out
end

function M:init()
    self.saved = self.store:load() or {}
    self.publish(self:merged())
end

local function result(ok, message) return { ok = ok, message = message } end

function M:save(src, model, spec)
    if not self.isAdmin(src) then return result(false, 'Admin only.') end
    if not TVCore.validModel(model) then return result(false, 'Invalid model name.') end
    local clean, err = TVCore.validSpec(spec)
    if not clean then return result(false, 'Invalid screen: ' .. err) end
    self.store:save(model, clean, tostring(src))
    self.saved[model] = clean
    self.publish(self:merged())
    return result(true, 'Saved ' .. model)
end

function M:reset(src, model)
    if not self.isAdmin(src) then return result(false, 'Admin only.') end
    if not TVCore.validModel(model) then return result(false, 'Invalid model name.') end
    self.store:remove(model)
    self.saved[model] = nil
    self.publish(self:merged())
    return result(true, 'Reset ' .. model)
end

return M
