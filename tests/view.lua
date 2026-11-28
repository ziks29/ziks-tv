-- pure view maths: audio fade, camera distance, mouse mapping from window to texture
local V = dofile('shared/view.lua')
local function near(a, b, eps) return math.abs(a - b) < (eps or 1e-6) end

-- fade: 1 at the TV, 0 at/after the hear distance, quadratic in between
assert(V.fade(0, 15) == 1 and V.fade(15, 15) == 0 and V.fade(40, 15) == 0 and V.fade(-3, 15) == 1)
assert(near(V.fade(7.5, 15), 0.25), 'half way = 0.25')
assert(V.fade(5, 0) == 0 and V.fade('x', 15) == 0, 'bad input is silence, not an error')

-- camera: tall/narrow fits vertically, wide screens on a 16:9 display fit horizontally
local fov, fill = 40, 0.76
local tan = math.tan(math.rad(fov / 2))
local dv = V.camDistance(1.0, 1.0, fov, fill, 16 / 9)
assert(near(dv, 0.5 / tan / fill), 'square screen: limited by height')
local dw = V.camDistance(6.0, 1.0, fov, fill, 16 / 9)
assert(near(dw, 3.0 / (tan * (16 / 9)) / 0.9), 'very wide screen: limited by width (90% of the display)')
assert(V.camDistance(1.4, 0.8, fov, fill, 16 / 9) > 0.4, 'a normal TV needs more than 40 cm')
assert(V.camDistance(0, 0, fov, fill, 16 / 9) == 1.0 and V.camDistance(1, 1, 0, fill, 16 / 9) == 1.0, 'degenerate input falls back')

-- mouse mapping: window fractions -> texture pixels inside the screen rectangle
local rect = { left = 0.2, top = 0.1, right = 0.8, bottom = 0.7 }
local x, y = V.mapMouse(rect, 0.5, 0.4, 1280, 720); assert(near(x, 640) and near(y, 360), 'centre of the rectangle = centre of the texture')
x, y = V.mapMouse(rect, 0.2, 0.1, 1280, 720); assert(x == 0 and y == 0, 'top-left corner')
x, y = V.mapMouse(rect, 0.8, 0.7, 1280, 720); assert(x == 1279 and y == 719, 'bottom-right is the last pixel')
assert(V.mapMouse(rect, 0.1, 0.4, 1280, 720) == nil and V.mapMouse(rect, 0.5, 0.9, 1280, 720) == nil, 'outside the rectangle')
assert(V.mapMouse(nil, 0.5, 0.5, 1280, 720) == nil and V.mapMouse({ left = 0.5, right = 0.5, top = 0, bottom = 1 }, 0.5, 0.5, 1280, 720) == nil, 'no / empty rectangle')
-- a rectangle given corner-order-agnostic (screen coords of tl/br can come in any order)
local r2 = V.rectFrom({ { x = 0.8, y = 0.7 }, { x = 0.2, y = 0.1 }, { x = 0.8, y = 0.1 }, { x = 0.2, y = 0.7 } })
assert(near(r2.left, 0.2) and near(r2.right, 0.8) and near(r2.top, 0.1) and near(r2.bottom, 0.7))
assert(V.rectFrom({}) == nil)
-- interior gate: a TV only counts when the player is in the same interior (and optionally the same room)
local out = { interior = 0, room = 0 }
local flatA, flatA2, flatB = { interior = 71, room = 111 }, { interior = 71, room = 222 }, { interior = 72, room = 111 }
assert(V.gate(out, out, { enabled = true, crossRoom = true }), 'outdoors <-> outdoors (e.g. an instanced shell with no interior id)')
assert(not V.gate(flatA, out, { enabled = true }) and not V.gate(out, flatA, { enabled = true }), 'inside <-> outside: separated (no picture/sound through a wall)')
assert(V.gate(flatA, flatA, { enabled = true, crossRoom = false }))
assert(not V.gate(flatA, flatB, { enabled = true, crossRoom = true }), 'a different interior (the flat next door / above) never passes')
assert(V.gate(flatA, flatA2, { enabled = true, crossRoom = true}), 'same interior, other room: allowed by default')
assert(not V.gate(flatA, flatA2, { enabled = true, crossRoom = false }), 'same interior, other room: refused when CrossRoom is off')
assert(V.gate(flatA, flatB, { enabled = false }) and V.gate(flatA, out, nil), 'gate can be switched off (and nil options = off)')
assert(V.gate({}, out, { enabled = true }), 'missing interior info counts as outdoors, never an error')
print('view tests passed')
