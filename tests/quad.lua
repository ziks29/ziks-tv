-- shared/quad.lua: pure screen-rectangle maths (no game natives)
local Q = dofile('shared/quad.lua')
local function near(a, b, eps) return math.abs(a - b) < (eps or 1e-9) end

-- flat TV, facing the viewer (screen normal = -y), 1.6 x 0.9 at origin height 0.5
local q = Q.make({ x = 0, y = 0, z = 0.5, w = 1.6, h = 0.9, tilt = 0, heading = 0 })
assert(near(q.w, 1.6) and near(q.h, 0.9) and near(q.aspect, 1.6 / 0.9), 'size + aspect')
assert(near(q.tl.x, -0.8) and near(q.tr.x, 0.8) and near(q.bl.x, -0.8) and near(q.br.x, 0.8), 'x edges')
assert(near(q.tl.z, 0.95) and near(q.bl.z, 0.05), 'z edges')
assert(near(q.n.x, 0) and near(q.n.y, -1) and near(q.n.z, 0), 'normal faces -y')

-- tilt leans the screen back: normal gains +z, top moves away (+y)
local t = Q.make({ x = 0, y = 0, z = 0, w = 1, h = 1, tilt = 30, heading = 0 })
assert(near(t.n.z, math.sin(math.rad(30))) and near(t.n.y, -math.cos(math.rad(30))), 'tilted normal')
assert(t.tl.y > t.bl.y, 'top leans away from the viewer')

-- heading turns everything about z: 90 deg => normal faces +x ... (turn(0,-1)) = (sin h, -cos h)
local h = Q.make({ x = 1, y = 0, z = 0, w = 1, h = 1, tilt = 0, heading = 90 })
assert(near(h.n.x, 1, 1e-9) and near(h.n.y, 0, 1e-9), 'heading 90 normal')
assert(near(h.c.x, 0, 1e-9) and near(h.c.y, 1, 1e-9), 'heading turns the centre offset too')

-- lift pushes the centre out along the normal
local l = Q.make({ x = 0, y = 0, z = 0, w = 1, h = 1 }, 0.01)
assert(near(l.c.y, -0.01), 'lift along normal')

-- guess from model dimensions: front face = min y plane, inset
local g = Q.guess({ x = -0.8, y = -0.05, z = 0.0 }, { x = 0.8, y = 0.05, z = 0.9 })
assert(near(g.x, 0) and near(g.y, -0.05) and near(g.z, 0.45), 'guess centre on front face')
assert(g.w < 1.6 and g.w > 1.3 and g.h < 0.9 and g.h > 0.7, 'guess is slightly inset')
assert(g.tilt == 0 and g.heading == 0)

-- project a quad corner set through an entity transform function
local corners = Q.place(function(v) return { x = v.x + 10, y = v.y + 20, z = v.z + 30 } end, q)
assert(near(corners.tl.x, 9.2) and near(corners.br.z, 30.05) and near(corners.c.y, 20), 'place maps every point')
assert(near(corners.n.y, -1), 'place returns the world normal (direction, not a point)')
-- camera distance lift (avoids z-fighting with the prop's own glass) and back-face test
assert(near(Q.lift(0), 0.0006) and near(Q.lift(10), 0.0056), 'lift grows 0.5 mm per metre')
local front = { x = 0, y = -5, z = 0.5 }   -- viewer in front (normal is -y)
local behind = { x = 0, y = 5, z = 0.5 }
assert(Q.facing(q.c, q.n, front) == true and Q.facing(q.c, q.n, behind) == false, 'only draw toward the viewer')
print('quad tests passed')
