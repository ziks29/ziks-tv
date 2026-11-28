-- ziks-tv screener maths (pure, plain {x,y,z} tables, no natives). The studio tool (client/screener.lua) puts a prop
-- on its own high above the map, looks at it square on and lets the admin DRAG the screen rectangle with the mouse.
-- This file holds everything that can be tested without a game: moving a spec in its own plane, turning a mouse
-- position into a point on the screen's plane, what a press there would grab, the drag itself, undo and the camera.
-- spec = { x, y, z (centre), w, h, tilt, heading } exactly as TVQuad / Config.Screens (prop space: x right, y away, z up).
TVScreener = {}
local M = TVScreener

M.MIN_SIZE = 0.02

local function v(x, y, z) return { x = x, y = y, z = z } end
local function add(a, b) return v(a.x + b.x, a.y + b.y, a.z + b.z) end
local function sub(a, b) return v(a.x - b.x, a.y - b.y, a.z - b.z) end
local function mul(a, k) return v(a.x * k, a.y * k, a.z * k) end
local function dot(a, b) return a.x * b.x + a.y * b.y + a.z * b.z end
local function cross(a, b) return v(a.y * b.z - a.z * b.y, a.z * b.x - a.x * b.z, a.x * b.y - a.y * b.x) end
local function len(a) return math.sqrt(dot(a, a)) end
local function unit(a) return mul(a, 1 / math.max(len(a), 1e-9)) end
local function clamp(x, lo, hi) return math.max(lo, math.min(hi, x)) end
M.v, M.add, M.sub, M.mul, M.dot, M.cross, M.unit, M.clamp = v, add, sub, mul, dot, cross, unit, clamp

function M.copy(s)
    return { x = s.x, y = s.y, z = s.z, w = s.w, h = s.h, tilt = s.tilt or 0, heading = s.heading or 0 }
end

---The screen as the tool draws it: middle, facing, right/up axes and half sizes, all in WORLD space
---(the studio prop stands at `origin` with heading 0, so prop space + origin = world).
function M.frame(spec, origin)
    local q = TVQuad.make(spec, 0)
    return { c = add(origin, q.c), n = q.n, right = q.right, up = q.up, hw = spec.w / 2, hh = spec.h / 2 }
end

---Move a spec by `across` (to the right as you look at the screen), `up` (along the screen) and `out`
---(towards the viewer, along its normal). The stored centre is turned by the heading, so the move is undone
---through that turn: the drawn centre moves by exactly that vector, whatever the tilt and heading.
function M.shift(spec, across, up, out)
    local q = TVQuad.make(spec, 0)
    local d = add(add(mul(q.right, across), mul(q.up, up)), mul(q.n, out))
    local h = math.rad(spec.heading or 0)
    local ch, sh = math.cos(h), math.sin(h)
    local s = M.copy(spec)
    s.x = s.x + d.x * ch + d.y * sh
    s.y = s.y - d.x * sh + d.y * ch
    s.z = s.z + d.z
    return s
end

---Turn the screen by `deg` about the vertical line through its own middle (the middle stays where it is).
function M.turn(spec, deg)
    local a = math.rad(-deg)
    local ca, sa = math.cos(a), math.sin(a)
    local s = M.copy(spec)
    s.x, s.y = spec.x * ca - spec.y * sa, spec.x * sa + spec.y * ca
    s.heading = ((spec.heading or 0) + deg) % 360
    if s.heading > 180 then s.heading = s.heading - 360 end
    return s
end

---Where a ray meets the plane of `f`, measured from its middle: across, up. nil when the plane is seen too nearly edge-on.
function M.onPlane(f, ro, rd)
    local facing = dot(rd, f.n)
    if math.abs(facing) < 0.2 then return nil end
    local t = dot(sub(f.c, ro), f.n) / facing
    if t <= 0 then return nil end
    local p = sub(add(ro, mul(rd, t)), f.c)
    return dot(p, f.right), dot(p, f.up)
end

---What a press at (a, b) takes hold of: 'resize' (with ex, ey = -1/0/1 for the edge or corner), 'move' (inside it),
---or 'draw' (outside: a new box starts there).
function M.grabAt(f, a, b, reach)
    if a < -f.hw - reach or a > f.hw + reach or b < -f.hh - reach or b > f.hh + reach then return 'draw', 0, 0 end
    local ex = (math.abs(a + f.hw) <= reach and -1) or (math.abs(a - f.hw) <= reach and 1) or 0
    local ey = (math.abs(b + f.hh) <= reach and -1) or (math.abs(b - f.hh) <= reach and 1) or 0
    if ex ~= 0 or ey ~= 0 then return 'resize', ex, ey end
    return 'move', 0, 0
end

---Start a drag. `a, b` = where the press landed on the plane (from the middle), `spec` = the screen as it is now.
function M.beginDrag(kind, ex, ey, a, b, spec, fresh)
    return { kind = kind, ex = ex, ey = ey, a = a, b = b, spec = M.copy(spec), fresh = fresh, moved = false,
        ox = a - ex * spec.w / 2, oy = b - ey * spec.h / 2 }
end

---The spec while a drag is at (a, b) on the plane (both measured from the middle the screen had as the drag began).
function M.follow(d, a, b)
    local s = M.copy(d.spec)
    if d.kind == 'move' then
        return M.shift(s, a - d.a, b - d.b, 0)
    elseif d.kind == 'draw' then
        s.w, s.h = math.max(math.abs(a - d.a), 0.001), math.max(math.abs(b - d.b), 0.001)
        return M.shift(s, (a + d.a) / 2, (b + d.b) / 2, 0)
    end
    -- resize: the grabbed edge follows the cursor from where it was taken hold of; the opposite edges stay
    local l, r, bottom, top = -d.spec.w / 2, d.spec.w / 2, -d.spec.h / 2, d.spec.h / 2
    if d.ex < 0 then l = math.min(a - d.ox, r - M.MIN_SIZE) elseif d.ex > 0 then r = math.max(a - d.ox, l + M.MIN_SIZE) end
    if d.ey < 0 then bottom = math.min(b - d.oy, top - M.MIN_SIZE) elseif d.ey > 0 then top = math.max(b - d.oy, bottom + M.MIN_SIZE) end
    s.w, s.h = r - l, top - bottom
    return M.shift(s, (l + r) / 2, (bottom + top) / 2, 0)
end

-- ===== undo =====
-- steps of one kind in quick succession (a turn of the wheel, a held arrow) are ONE step back
local COALESCE_MS, HISTORY = 700, 60

function M.history() return { list = {} } end

function M.remember(h, spec, fresh, kind, now)
    if kind and h.lastKind == kind and now - (h.lastAt or 0) < COALESCE_MS then h.lastAt = now; return end
    h.lastKind, h.lastAt = kind, now
    h.list[#h.list + 1] = { spec = M.copy(spec), fresh = fresh }
    if #h.list > HISTORY then table.remove(h.list, 1) end
end

---Pop the last step: returns spec, fresh (or nil when there is nothing to go back to).
function M.undo(h)
    local was = table.remove(h.list)
    if not was then return nil end
    h.lastKind = nil
    return was.spec, was.fresh
end

function M.dropLast(h) table.remove(h.list) end

-- ===== camera (orbits the middle of the screen, measured from straight in front of it) =====
---@return table pos, table fwd, table right, table up
function M.aimCamera(n, focus, dist, az, el)
    local yaw = math.atan(n.y, n.x) + math.rad(az)
    local pitch = clamp(math.asin(clamp(n.z, -1, 1)) + math.rad(el), -1.45, 1.45)
    local out = v(math.cos(pitch) * math.cos(yaw), math.cos(pitch) * math.sin(yaw), math.sin(pitch))
    local pos = add(focus, mul(out, dist))
    local fwd = mul(out, -1)
    local right = unit(v(fwd.y, -fwd.x, 0))
    return pos, fwd, right, cross(right, fwd)
end

---GTA camera rotation (degrees) that looks along fwd.
function M.camRot(fwd)
    return math.deg(math.asin(clamp(fwd.z, -1, 1))), 0.0, math.deg(math.atan(-fwd.x, fwd.y))
end

---Direction of the ray through the cursor (cx, cy pixels in a rw x rh window).
function M.cursorRay(fwd, right, up, cx, cy, rw, rh, fovDeg, aspect)
    local reach = math.tan(math.rad(fovDeg) / 2)
    return unit(add(fwd, add(mul(right, (2 * cx / rw - 1) * reach * aspect), mul(up, (1 - 2 * cy / rh) * reach))))
end

---How far back shows the whole prop with room to spare (whichever of its width and its height asks for more).
function M.fitDistance(width, height, aspect, fovDeg)
    local need = math.max(height, width / aspect, 0.15)
    return clamp((need / 2) / math.tan(math.rad(fovDeg) / 2) / 0.55, 0.3, 10.0)
end

---First guess when a model has no screen yet: the middle of its front, a bit smaller than the prop.
function M.firstGuess(mn, mx)
    local width, height = mx.x - mn.x, mx.z - mn.z
    return { x = (mn.x + mx.x) / 2, y = mn.y, z = mn.z + height * 0.55,
        w = math.max(M.MIN_SIZE, width * 0.7), h = math.max(M.MIN_SIZE, height * 0.5), tilt = 0, heading = 0 }
end

return M
