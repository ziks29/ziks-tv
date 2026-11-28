-- /tvtool editing maths (pure): arrows -> spec changes, modes, clamping, config line
local Core = dofile('shared/core.lua')
local E = dofile('shared/tooledit.lua')
local function near(a, b, eps) return math.abs(a - b) < (eps or 1e-9) end
local base = { x = 0, y = -0.05, z = 0.45, w = 1.4, h = 0.8, tilt = 0, heading = 0 }

-- move: left/right = x, up/down = z; coarse 1 cm, fine 1 mm
local s = E.apply(base, 'move', 1, 0, false); assert(near(s.x, 0.01) and near(s.z, 0.45), 'right = +x 1 cm')
s = E.apply(base, 'move', 0, -1, true); assert(near(s.z, 0.449), 'down fine = -z 1 mm')
assert(base.x == 0 and base.z == 0.45, 'apply never mutates its input')
-- size
s = E.apply(base, 'size', 1, 1, false); assert(near(s.w, 1.41) and near(s.h, 0.81))
s = E.apply({ x = 0, y = 0, z = 0, w = 0.05, h = 0.05, tilt = 0, heading = 0 }, 'size', -1, -1, false); assert(near(s.w, 0.05) and near(s.h, 0.05), 'size floor 0.05')
-- rotate: left/right = heading deg, up/down = tilt deg (1 deg, fine 0.1 deg)
s = E.apply(base, 'rotate', 1, 1, false); assert(near(s.heading, 1) and near(s.tilt, 1))
s = E.apply(base, 'rotate', 1, 1, true); assert(near(s.heading, 0.1) and near(s.tilt, 0.1))
s = E.apply({ x = 0, y = 0, z = 0, w = 1, h = 1, tilt = 90, heading = 0 }, 'rotate', 0, 1, false); assert(near(s.tilt, 90), 'tilt cap 90')
s = E.apply({ x = 0, y = 0, z = 0, w = 1, h = 1, tilt = 0, heading = 179.5 }, 'rotate', 1, 0, false); assert(near(s.heading, -179.5), 'heading wraps to +-180')
-- depth: up/down = y
s = E.apply(base, 'depth', 0, 1, false); assert(near(s.y, -0.04) and near(s.x, 0))
s = E.apply({ x = 9.995, y = 0, z = 0, w = 1, h = 1, tilt = 0, heading = 0 }, 'move', 1, 0, false); assert(near(s.x, 10), 'centre cap 10 m')
-- results always pass validSpec
for _, mode in ipairs({ 'move', 'size', 'rotate', 'depth' }) do
    for _, d in ipairs({ -1, 1 }) do assert(Core.validSpec(E.apply(base, mode, d, d, false)), mode) end
end
assert(E.apply(base, 'move', 0, 0, false).x == 0, 'no input = no change')

-- corners: the arrow moves ONE corner, the opposite corner stays where it is
local Q = dofile('shared/quad.lua')
local function corners(sp) local q = Q.make(sp, 0); return q end
local function same(a, b) return near(a.x, b.x, 1e-6) and near(a.y, b.y, 1e-6) and near(a.z, b.z, 1e-6) end
local q0 = corners(base)
s = E.apply(base, 'tl', 1, 0, false)             -- top-left 1 cm to the right: narrower by 1 cm
assert(near(s.w, 1.39) and near(s.h, 0.8) and near(s.x, 0.005) and near(s.z, 0.45), 'TL right: w-1cm, centre shifts half')
local q1 = corners(s); assert(same(q1.br, q0.br) and not same(q1.tl, q0.tl) and near(q1.tl.x, q0.tl.x + 0.01, 1e-6), 'bottom-right did not move, top-left moved 1 cm')
s = E.apply(base, 'tl', 0, 1, false); assert(near(s.h, 0.81) and near(s.z, 0.455) and near(s.w, 1.4), 'TL up: taller by 1 cm')
q1 = corners(s); assert(same(q1.br, q0.br) and near(q1.tl.z, q0.tl.z + 0.01, 1e-6))
s = E.apply(base, 'br', 1, -1, false); assert(near(s.w, 1.41) and near(s.h, 0.81), 'BR right+down: bigger')
q1 = corners(s); assert(same(q1.tl, q0.tl) and near(q1.br.x, q0.br.x + 0.01, 1e-6) and near(q1.br.z, q0.br.z - 0.01, 1e-6), 'top-left stays, bottom-right follows')
-- two corners = any rectangle: TL then BR
s = E.apply(E.apply(base, 'tl', 1, 0, false), 'br', -1, 0, false); assert(near(s.w, 1.38) and near(s.x, 0), 'TL +1cm then BR -1cm: 2 cm narrower, centred again')
-- fine step
s = E.apply(base, 'br', 1, 0, true); assert(near(s.w, 1.401) and near(s.x, 0.0005))
-- corners with heading and tilt: the opposite corner still does not move (checked in world/prop space)
local rot = { x = 0.1, y = -0.05, z = 0.4, w = 1.2, h = 0.7, tilt = 10, heading = 30 }
local r0 = corners(rot); local r1
for _, d in ipairs({ { 'tl', 1, 1 }, { 'tl', -1, 1 }, { 'br', 1, -1 }, { 'br', -1, -1 } }) do
    r1 = corners(E.apply(rot, d[1], d[2], d[3], false))
    local fixed = d[1] == 'tl' and 'br' or 'tl'
    assert(same(r1[fixed], r0[fixed]), d[1] .. ' with heading/tilt keeps the ' .. fixed .. ' corner fixed')
    assert(not same(r1[d[1]], r0[d[1]]), d[1] .. ' moved')
end
-- never below the minimum size: that axis is simply refused
s = E.apply({ x = 0, y = 0, z = 0, w = 0.05, h = 0.5, tilt = 0, heading = 0 }, 'tl', 1, 0, false); assert(near(s.w, 0.05) and near(s.x, 0), 'too small: no change, no drift')
for _, m in ipairs({ 'tl', 'br' }) do for _, d in ipairs({ -1, 1 }) do assert(Core.validSpec(E.apply(base, m, d, d, false)), m) end end

-- ultra fine (Ctrl): 0.1 mm / 0.01 deg in every mode, depth included
s = E.apply(base, 'depth', 0, 1, 'ultra'); assert(near(s.y, -0.0499), 'depth 0.1 mm')
s = E.apply(base, 'move', 1, 1, 'ultra'); assert(near(s.x, 0.0001) and near(s.z, 0.4501))
s = E.apply(base, 'rotate', 1, 1, 'ultra'); assert(near(s.heading, 0.01) and near(s.tilt, 0.01))
s = E.apply(base, 'br', 1, 0, 'ultra'); assert(near(s.w, 1.4001))
s = E.apply(base, 'depth', 0, 1, true); assert(near(s.y, -0.049), 'Shift is still 1 mm')
-- modes cycle
assert(E.nextMode('move') == 'size' and E.nextMode('size') == 'tl' and E.nextMode('tl') == 'br' and E.nextMode('br') == 'rotate' and E.nextMode('rotate') == 'depth' and E.nextMode('depth') == 'move' and E.nextMode('?') == 'move')

-- config line (4 decimals, copy-pasteable into Config.Screens)
local line = E.luaLine('prop_tv_flat_01', { x = 0.00123456, y = -0.05, z = 0.45, w = 1.4, h = 0.8, tilt = 0, heading = 0 })
assert(line == "prop_tv_flat_01 = { x = 0.0012, y = -0.05, z = 0.45, w = 1.4, h = 0.8, tilt = 0, heading = 0 },", line)
-- model list helpers for the spawn workflow
local L = { 'a', 'b', 'c', 'd' }
assert(E.cycle(L, 1, 1) == 2 and E.cycle(L, 4, 1) == 1 and E.cycle(L, 1, -1) == 4 and E.cycle({}, 1, 1) == 0, 'cycle wraps both ways')
local done = { b = true, c = true }
assert(E.nextUnsaved(L, 1, function(m) return done[m] end) == 4, 'skips the models that are done')
assert(E.nextUnsaved(L, 4, function(m) return done[m] end) == 1, 'wraps')
assert(E.nextUnsaved(L, 2, function() return true end) == 3, 'all done: just the next one')
assert(E.find(L, 'c') == 3 and E.find(L, 'z') == nil)
print('tooledit tests passed')
