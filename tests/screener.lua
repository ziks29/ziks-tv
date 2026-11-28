-- shared/screener.lua: studio tool maths
dofile('shared/quad.lua')
local S = dofile('shared/screener.lua')
local function near(a, b, e) return math.abs(a - b) < (e or 1e-6) end
local function vnear(a, b, e) return near(a.x, b.x, e) and near(a.y, b.y, e) and near(a.z, b.z, e) end
local origin = { x = 100, y = 200, z = 450 }
local base = { x = 0.1, y = -0.05, z = 0.5, w = 1.2, h = 0.7, tilt = 0, heading = 0 }

-- ===== shift: the drawn middle moves by exactly across*right + up*up + out*normal, for any tilt and heading =====
for _, sp in ipairs({ base, { x = 0.1, y = -0.05, z = 0.5, w = 1.2, h = 0.7, tilt = 25, heading = 0 },
    { x = 0.1, y = -0.05, z = 0.5, w = 1.2, h = 0.7, tilt = 15, heading = 90 }, { x = -0.2, y = 0.1, z = 0.3, w = 1, h = 1, tilt = -10, heading = -130 } }) do
    local f0 = S.frame(sp, origin)
    local s = S.shift(sp, 0.03, 0.02, 0.01)
    local f1 = S.frame(s, origin)
    local want = S.add(S.add(S.mul(f0.right, 0.03), S.mul(f0.up, 0.02)), S.mul(f0.n, 0.01))
    assert(vnear(S.sub(f1.c, f0.c), want), 'shift moves the middle along the screen axes (tilt ' .. sp.tilt .. ', heading ' .. sp.heading .. ')')
    assert(near(s.w, sp.w) and near(s.tilt, sp.tilt) and near(s.heading, sp.heading), 'size and angles untouched')
end
assert(base.x == 0.1, 'shift never mutates')

-- ===== turn: about its own middle =====
for _, deg in ipairs({ 90, -90, 180, 37 }) do
    local f0 = S.frame(base, origin); local t = S.turn(base, deg); local f1 = S.frame(t, origin)
    assert(vnear(f0.c, f1.c), 'turn(' .. deg .. ') keeps the middle in place')
    assert(near(t.heading, deg), 'heading follows the turn: ' .. t.heading)
end
local f90 = S.frame(S.turn(base, 90), origin)
assert(near(f90.n.x, 1, 1e-6) or near(f90.n.x, -1, 1e-6), 'a screen turned 90 degrees faces along x')

-- ===== ray -> plane: a ray through a known point of the plane gives back its (across, up) =====
local f = S.frame({ x = 0, y = 0, z = 0, w = 1.6, h = 0.9, tilt = 10, heading = 20 }, origin)
local target = S.add(S.add(f.c, S.mul(f.right, 0.3)), S.mul(f.up, -0.2))
local eye = S.add(S.add(f.c, S.mul(f.n, 2)), S.v(0.3, 0.1, 0.2))
local a, b = S.onPlane(f, eye, S.unit(S.sub(target, eye)))
assert(near(a, 0.3) and near(b, -0.2), 'plane coordinates recovered')
assert(S.onPlane(f, eye, S.unit(S.cross(f.n, f.up))) == nil, 'a ray parallel to the plane meets nothing')
assert(S.onPlane(f, S.add(f.c, S.mul(f.n, -2)), f.n) ~= nil and S.onPlane(f, eye, f.n) == nil, 'a plane behind the ray is nothing')

-- ===== what a press grabs =====
local gf = { hw = 0.8, hh = 0.45 }
local k, ex, ey = S.grabAt(gf, 0, 0, 0.01); assert(k == 'move' and ex == 0 and ey == 0)
k, ex, ey = S.grabAt(gf, -0.8, 0.1, 0.01); assert(k == 'resize' and ex == -1 and ey == 0, 'left edge')
k, ex, ey = S.grabAt(gf, 0.795, 0.45, 0.01); assert(k == 'resize' and ex == 1 and ey == 1, 'top-right corner')
k, ex, ey = S.grabAt(gf, 0.1, -0.455, 0.01); assert(k == 'resize' and ex == 0 and ey == -1, 'bottom edge')
k = S.grabAt(gf, 1.0, 0, 0.01); assert(k == 'draw', 'outside: draw a new box')
k = S.grabAt(gf, 0.805, 0, 0.01); assert(k == 'resize', 'a little outside the edge still counts (reach)')

-- ===== drag: draw / move / resize =====
local sp = { x = 0, y = -0.05, z = 0.5, w = 1.0, h = 0.6, tilt = 0, heading = 0 }
local fp = S.frame(sp, origin)
-- draw corner to corner: from (-0.2, -0.1) to (0.4, 0.3)
local d = S.beginDrag('draw', 0, 0, -0.2, -0.1, sp, true)
local ds = S.follow(d, 0.4, 0.3)
local fd = S.frame(ds, origin)
assert(near(ds.w, 0.6) and near(ds.h, 0.4), 'drawn size = the two corners')
assert(vnear(S.sub(fd.c, fp.c), S.add(S.mul(fp.right, 0.1), S.mul(fp.up, 0.1))), 'drawn middle = middle of the two corners')
ds = S.follow(d, -0.5, -0.5); assert(near(ds.w, 0.3) and near(ds.h, 0.4), 'dragging up-left of the start works the same way')
assert(S.follow(d, -0.2, -0.1).w == 0.001, 'a zero-size drag stays a legal (tiny) box')
-- move
d = S.beginDrag('move', 0, 0, 0.1, 0.1, sp, false)
ds = S.follow(d, 0.15, 0.07); assert(vnear(S.sub(S.frame(ds, origin).c, fp.c), S.add(S.mul(fp.right, 0.05), S.mul(fp.up, -0.03))) and near(ds.w, 1.0))
-- resize: right edge, opposite edge stays; the cursor offset is kept (no jump when grabbing slightly off the edge)
d = S.beginDrag('resize', 1, 0, 0.5 + 0.004, 0.1, sp, false)
ds = S.follow(d, 0.504 + 0.1, 0.1)
local fr = S.frame(ds, origin)
assert(near(ds.w, 1.1) and near(ds.h, 0.6), 'right edge moved 10 cm')
assert(near(S.dot(S.sub(fr.c, fp.c), fp.right) - ds.w / 2, -0.5), 'left edge did not move')
-- resize a corner: only the grabbed edges move
d = S.beginDrag('resize', -1, 1, -0.5, 0.3, sp, false)
ds = S.follow(d, -0.4, 0.4); fr = S.frame(ds, origin)
assert(near(ds.w, 0.9) and near(ds.h, 0.7), 'top-left corner: narrower and taller')
local right_edge = S.dot(S.sub(fr.c, fp.c), fp.right) + ds.w / 2
local bottom_edge = S.dot(S.sub(fr.c, fp.c), fp.up) - ds.h / 2
assert(near(right_edge, 0.5) and near(bottom_edge, -0.3), 'bottom-right corner stayed put')
-- never smaller than the minimum
d = S.beginDrag('resize', 1, 0, 0.5, 0, sp, false); ds = S.follow(d, -3, 0); assert(near(ds.w, S.MIN_SIZE), 'dragging an edge past the other one stops at the minimum size')
-- results are always specs the server accepts
local core = dofile('shared/core.lua')
for _, dd in ipairs({ S.beginDrag('draw', 0, 0, 0, 0, sp, true), S.beginDrag('move', 0, 0, 0, 0, sp, false), S.beginDrag('resize', 1, 1, 0.5, 0.3, sp, false) }) do
    assert(core.validSpec(S.follow(dd, 0.2, 0.2)), dd.kind)
end

-- ===== undo: coalescing =====
local h = S.history()
S.remember(h, sp, false, 'nudge', 1000); S.remember(h, S.shift(sp, 0.001, 0, 0), false, 'nudge', 1200); S.remember(h, S.shift(sp, 0.002, 0, 0), false, 'nudge', 1300)
assert(#h.list == 1, 'a held arrow is one step back')
S.remember(h, sp, false, 'nudge', 2500); assert(#h.list == 2, 'after a pause it is a new step')
S.remember(h, sp, false, nil, 2500); S.remember(h, sp, false, nil, 2501); assert(#h.list == 4, 'unnamed steps never merge')
local back, fresh = S.undo(h); assert(back and fresh == false and #h.list == 3)
for _ = 1, 3 do S.undo(h) end; assert(S.undo(h) == nil, 'nothing left')
for i = 1, 70 do S.remember(h, sp, false, nil, i) end; assert(#h.list == 60, 'history is capped')

-- ===== camera: orbits the middle; looks at it; the ray through the screen centre hits the middle =====
local ff = S.frame({ x = 0, y = 0, z = 0.3, w = 1, h = 0.6, tilt = 0, heading = 0 }, origin)
local pos, fwd, right, up = S.aimCamera(ff.n, ff.c, 2.0, 0, 0)
assert(vnear(pos, S.add(ff.c, S.mul(ff.n, 2))), 'az=el=0: straight in front, at the distance')
assert(vnear(fwd, S.mul(ff.n, -1)), 'looking at the screen')
assert(near(S.dot(right, fwd), 0) and near(S.dot(up, fwd), 0) and near(S.dot(right, up), 0) and near(S.dot(S.cross(right, fwd), up), 1) and S.dot(up, S.v(0, 0, 1)) > 0, 'orthonormal, up is up')
local ray = S.cursorRay(fwd, right, up, 960, 540, 1920, 1080, 35, 16 / 9)
assert(vnear(ray, fwd, 1e-9), 'the cursor in the middle of the window looks straight ahead')
local a2, b2 = S.onPlane(ff, pos, ray); assert(near(a2, 0) and near(b2, 0), 'and hits the middle of the screen')
-- a click at the right edge of the window hits a point to the RIGHT (as the viewer sees it), a click high on the window hits a point ABOVE
local ray2 = S.cursorRay(fwd, right, up, 1440, 270, 1920, 1080, 35, 16 / 9); local a3, b3 = S.onPlane(ff, pos, ray2)
assert(a3 > 0 and b3 > 0, 'cursor right/up of centre = across/up positive')
-- orbiting: az turns round the vertical axis, el lifts; distance is kept
local p2 = S.aimCamera(ff.n, ff.c, 2.0, 75, 0); assert(near(math.sqrt(S.dot(S.sub(p2, ff.c), S.sub(p2, ff.c))), 2.0), 'side view keeps the distance')
local p3 = S.aimCamera(ff.n, ff.c, 2.0, 0, 30); assert(p3.z > ff.c.z + 0.9, 'el lifts the camera')
-- camera rotation points along fwd (GTA: rz heading, rx pitch)
local rx, ry, rz = S.camRot(S.unit(S.v(0, 1, 0))); assert(near(rx, 0) and near(rz, 0), 'looking along +y = heading 0')
rx, ry, rz = S.camRot(S.unit(S.v(-1, 0, 0))); assert(near(rz, 90), 'looking along -x = heading 90 (GTA turns left)')
rx = S.camRot(S.unit(S.v(0, 1, 1))); assert(near(rx, 45))

-- ===== fit distance and the first guess =====
assert(S.fitDistance(1.6, 0.9, 16 / 9, 35) > S.fitDistance(0.4, 0.3, 16 / 9, 35), 'bigger prop, further camera')
assert(S.fitDistance(0.01, 0.01, 1, 35) >= 0.3 and S.fitDistance(100, 100, 1, 35) <= 10, 'clamped')
local g = S.firstGuess({ x = -0.8, y = -0.05, z = 0 }, { x = 0.8, y = 0.05, z = 0.9 })
assert(near(g.x, 0) and near(g.y, -0.05) and near(g.w, 1.12) and near(g.h, 0.45) and core.validSpec(g), 'guess: middle of the front, smaller than the prop')
print('screener tests passed')
