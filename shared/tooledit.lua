-- /tvtool editing maths (pure). Arrow input -> spec changes for the current mode.
TVToolEdit = {}
local M = TVToolEdit

local MODES = { 'move', 'size', 'tl', 'br', 'rotate', 'depth' }   -- tl / br: drag the top-left / bottom-right corner on its own
local COARSE, FINE = 0.01, 0.001      -- metres
local R_COARSE, R_FINE = 1.0, 0.1     -- degrees
local ULTRA, R_ULTRA = 0.0001, 0.01   -- Ctrl: 0.1 mm / 0.01 degree (depth against z-fighting, last-pixel alignment)

local function clamp(v, lo, hi) return math.max(lo, math.min(hi, v)) end
local function round(v) return math.floor(v * 1000000 + 0.5) / 1000000 end

function M.nextMode(mode)
    for i, m in ipairs(MODES) do
        if m == mode then return MODES[i % #MODES + 1] end
    end
    return MODES[1]
end

---@param spec table current spec (not modified)
---@param mode string move | size | tl | br | rotate | depth
---@param dx number -1/0/1 (left/right)
---@param dy number -1/0/1 (down/up)
---@param fine boolean|string true: 1 mm / 0.1 deg, 'ultra': 0.1 mm / 0.01 deg, otherwise 1 cm / 1 deg
---@return table new spec
function M.apply(spec, mode, dx, dy, fine)
    local s = { x = spec.x, y = spec.y, z = spec.z, w = spec.w, h = spec.h, tilt = spec.tilt or 0, heading = spec.heading or 0 }
    local step = fine == 'ultra' and ULTRA or (fine and FINE or COARSE)
    local rstep = fine == 'ultra' and R_ULTRA or (fine and R_FINE or R_COARSE)
    if mode == 'tl' or mode == 'br' then
        -- one corner follows the arrows (right/up in the screen plane), the opposite corner stays where it is
        local sx, sy = mode == 'tl' and -1 or 1, mode == 'tl' and 1 or -1
        local a, b = dx * step, dy * step
        if s.w + sx * a < 0.05 then a = 0 end
        if s.h + sy * b < 0.05 then b = 0 end
        local th, hd = math.rad(s.tilt), math.rad(s.heading)
        local ch, sh = math.cos(hd), math.sin(hd)
        -- screen axes in prop space (same maths as TVQuad.make), centre shift = half of the corner's move
        local rx, ry = ch, sh
        local ux, uy, uz = -math.sin(th) * sh, math.sin(th) * ch, math.cos(th)
        local px, py, pz = (a * rx + b * ux) / 2, (a * ry + b * uy) / 2, (b * uz) / 2
        -- the centre is stored before the heading turn, so undo it
        s.x = s.x + px * ch + py * sh
        s.y = s.y - px * sh + py * ch
        s.z = s.z + pz
        s.w, s.h = s.w + sx * a, s.h + sy * b
    elseif mode == 'move' then s.x = s.x + dx * step; s.z = s.z + dy * step
    elseif mode == 'size' then s.w = s.w + dx * step; s.h = s.h + dy * step
    elseif mode == 'rotate' then s.heading = s.heading + dx * rstep; s.tilt = s.tilt + dy * rstep
    elseif mode == 'depth' then s.y = s.y + dy * step end
    s.x, s.y, s.z = clamp(s.x, -10, 10), clamp(s.y, -10, 10), clamp(s.z, -10, 10)
    s.w, s.h = clamp(s.w, 0.05, 6), clamp(s.h, 0.05, 6)
    s.tilt = clamp(s.tilt, -90, 90)
    if s.heading > 180 then s.heading = s.heading - 360 elseif s.heading < -180 then s.heading = s.heading + 360 end
    for _, k in ipairs({ 'x', 'y', 'z', 'w', 'h', 'tilt', 'heading' }) do s[k] = round(s[k]) end
    return s
end

local function num(v)
    local t = ('%.4f'):format(v):gsub('0+$', ''):gsub('%.$', '')
    if t == '-0' or t == '' then t = '0' end
    return t
end

---A copy-pasteable Config.Screens line.
function M.luaLine(model, s)
    return ('%s = { x = %s, y = %s, z = %s, w = %s, h = %s, tilt = %s, heading = %s },'):format(
        model, num(s.x), num(s.y), num(s.z), num(s.w), num(s.h), num(s.tilt or 0), num(s.heading or 0))
end

---Index of `list` after moving `dir` (+1/-1) from `idx`, wrapping around.
function M.cycle(list, idx, dir)
    local n = #list
    if n == 0 then return 0 end
    return ((idx - 1 + (dir < 0 and -1 or 1)) % n) + 1
end

---Next index after `idx` whose model is not done yet (isDone(model) -> bool); plain next one if all are done.
function M.nextUnsaved(list, idx, isDone)
    local n = #list
    if n == 0 then return 0 end
    for step = 1, n do
        local i = ((idx - 1 + step) % n) + 1
        if not isDone(list[i]) then return i end
    end
    return M.cycle(list, idx, 1)
end

---Index of `name` in `list` (exact match), or nil.
function M.find(list, name)
    for i, m in ipairs(list) do if m == name then return i end end
end

return M
