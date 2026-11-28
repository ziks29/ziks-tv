-- ziks-tv: where a TV's screen is on its prop. Pure maths (plain {x,y,z} tables), no natives.
-- A screen is measured from the prop's origin with the screen FACING YOU:
--   x = right, y = away from you, z = up.   (so its normal points toward -y)
-- spec = { x, y, z (centre), w, h (metres), tilt (deg leaning back), heading (deg turned from the front) }
TVQuad = {}
local M = TVQuad

local function v(x, y, z) return { x = x, y = y, z = z } end
local function add(a, b) return v(a.x + b.x, a.y + b.y, a.z + b.z) end
local function sub(a, b) return v(a.x - b.x, a.y - b.y, a.z - b.z) end
local function mul(a, k) return v(a.x * k, a.y * k, a.z * k) end

---Build the rectangle (corners, normal, axes, size) in the prop's own space.
---@param s table spec
---@param lift? number metres to push the rectangle out along its normal
function M.make(s, lift)
    local tilt, heading = math.rad(s.tilt or 0), math.rad(s.heading or 0)
    local ch, sh = math.cos(heading), math.sin(heading)
    local function turn(x, y, z) return v(x * ch - y * sh, x * sh + y * ch, z) end
    local n = turn(0, -math.cos(tilt), math.sin(tilt))
    local right = turn(1, 0, 0)
    local up = turn(0, math.sin(tilt), math.cos(tilt))
    local mid = add(turn(s.x, s.y, s.z), mul(n, lift or 0))
    local hr, hu = mul(right, s.w / 2), mul(up, s.h / 2)
    return {
        tl = sub(add(mid, hu), hr), tr = add(add(mid, hu), hr),
        bl = sub(sub(mid, hu), hr), br = add(sub(mid, hu), hr),
        c = mid, n = n, right = right, up = up,
        w = s.w, h = s.h, aspect = s.w / s.h,
    }
end

---First guess for a model from its dimensions (GetModelDimensions min/max): the face at min y,
---slightly inset. The admin tunes it afterwards.
function M.guess(min, max)
    local w, h = max.x - min.x, max.z - min.z
    return { x = (min.x + max.x) / 2, y = min.y, z = (min.z + max.z) / 2,
        w = w * 0.92, h = h * 0.88, tilt = 0, heading = 0 }
end

---Map a quad through an entity transform (fn takes a point in prop space, returns world point).
---The normal comes back as a direction.
function M.place(fn, q)
    local c = fn(q.c)
    return { tl = fn(q.tl), tr = fn(q.tr), bl = fn(q.bl), br = fn(q.br), c = c, n = sub(fn(add(q.c, q.n)), c) }
end

---Metres to push a screen out along its normal, by camera distance. A picture lying exactly in the
---glass fights it for the pixel, and more so the further away you are (value measured in sd-computers).
function M.lift(dist) return 0.0006 + 0.0005 * dist end

---Is the camera on the side the screen faces? (centre c, unit normal n, camera cam; world points)
function M.facing(c, n, cam)
    return (cam.x - c.x) * n.x + (cam.y - c.y) * n.y + (cam.z - c.z) * n.z > 0
end

return M
