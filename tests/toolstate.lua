-- /tvtool state machine (pure): aim -> edit -> save/cancel/reset, effects returned to the caller
local S = dofile('shared/tooledit.lua')
local T = dofile('shared/toolstate.lua')
local function near(a, b) return math.abs(a - b) < 1e-9 end
local guess = { x = 0, y = -0.05, z = 0.45, w = 1.4, h = 0.8, tilt = 0, heading = 0 }
local saved = { x = 0.01, y = -0.06, z = 0.44, w = 1.3, h = 0.75, tilt = 2, heading = 0 }
local target = { model = 'prop_tv_flat_01', entity = 77, saved = nil, guess = guess }

-- aim phase
local st = T.new()
assert(st.phase == 'aim')
local fx; st, fx = T.step(st, {})
assert(st.phase == 'aim' and #fx == 0, 'no input, no change')
st, fx = T.step(st, { enter = true, target = nil })
assert(st.phase == 'aim' and fx[1].kind == 'notify', 'Enter with nothing aimed at tells the player')
st, fx = T.step(st, { x = true }); assert(st.phase == 'done' and fx[1].kind == 'cancel', 'X cancels from aim')

-- select: unsaved model starts from the guess; saved model from the saved spec
st = T.new(); st, fx = T.step(st, { enter = true, target = target })
assert(st.phase == 'edit' and st.model == 'prop_tv_flat_01' and st.entity == 77 and near(st.spec.w, 1.4) and st.mode == 'move')
assert(fx[1].kind == 'select' and fx[1].entity == 77, 'select effect lets the tool highlight/suppress the entity')
local st2 = T.new(); st2 = T.step(st2, { enter = true, target = { model = 'm', entity = 1, saved = saved, guess = guess } })
assert(near(st2.spec.w, 1.3) and near(st2.start.w, 1.3), 'saved spec wins and is the revert point')

-- edit: arrows apply in the current mode, E cycles, shift = fine
st, fx = T.step(st, { dx = 1 }); assert(near(st.spec.x, 0.01))
st, fx = T.step(st, { dy = 1, fine = true }); assert(near(st.spec.z, 0.451))
st = T.step(st, { mode = true }); assert(st.mode == 'size')
st = T.step(st, { dx = 1 }); assert(near(st.spec.w, 1.41))
st = T.step(st, { mode = true }); assert(st.mode == 'tl')
st = T.step(st, { dx = 1 }); assert(near(st.spec.w, 1.4), 'top-left corner mode: arrows move that corner')
st = T.step(st, { mode = true }); assert(st.mode == 'br')
st = T.step(st, { mode = true }); st = T.step(st, { mode = true }); assert(st.mode == 'depth')

local ul = T.step(T.step(T.new(), { enter = true, target = target }), { mode = true }); ul = T.step(T.step(ul, { mode = true }), { mode = true }); ul = T.step(ul, { mode = true }); ul = T.step(ul, { mode = true }); assert(ul.mode == 'depth')
ul = T.step(ul, { dy = 1, ultra = true }); assert(near(ul.spec.y, -0.0499), 'Ctrl = 0.1 mm depth through the state machine')
-- Q = back to the auto-guess, Backspace = back to where editing started
st = T.step(st, { q = true }); assert(near(st.spec.w, 1.4) and near(st.spec.x, 0))
local ed = T.step(st2, { dx = 1 }); ed = T.step(ed, { back = true }); assert(near(ed.spec.x, 0.01), 'backspace reverts to the starting spec')

-- C prints the config line
st, fx = T.step(st, { c = true }); assert(fx[1].kind == 'print' and fx[1].text:match('^prop_tv_flat_01 = { x = '), fx[1].text)

-- R needs a second press; anything else in between cancels the confirmation
st, fx = T.step(st, { r = true }); assert(fx[1].kind == 'notify' and st.confirmReset)
st, fx = T.step(st, { dx = 1 }); assert(not st.confirmReset)
st, fx = T.step(st, { r = true }); st, fx = T.step(st, { r = true })
assert(fx[1].kind == 'reset' and fx[1].model == 'prop_tv_flat_01' and st.phase == 'aim', 'second R resets the model and returns to aiming')

-- Enter saves and returns to aiming (next model)
local s3 = T.step(T.new(), { enter = true, target = target }); s3 = T.step(s3, { dx = 1 })
local s4, fx4 = T.step(s3, { enter = true })
assert(s4.phase == 'aim' and fx4[1].kind == 'save' and fx4[1].model == 'prop_tv_flat_01' and near(fx4[1].spec.x, 0.01))
assert(fx4[2] and fx4[2].kind == 'print', 'a copy-pasteable config line is printed on save too')
-- X in the editor drops the edit and returns to aiming; X while aiming closes the tool
local s5, fx5 = T.step(s3, { x = true }); assert(s5.phase == 'aim' and fx5[1].kind == 'cancel' and fx5[1].closed == false)
local s5b, fx5b = T.step(s5, { x = true }); assert(s5b.phase == 'done' and fx5b[1].closed == true)
-- spawned props are flagged so the caller can delete them afterwards
local sp = T.step(T.new(), { enter = true, target = { model = 'm', entity = 9, guess = guess, spawned = true } }); assert(sp.spawned == true)
assert(T.step(T.new(), { enter = true, target = target }).spawned == false)
-- done is terminal
local s6, fx6 = T.step(s5b, { dx = 1 }); assert(s6.phase == 'done' and #fx6 == 0)
print('toolstate tests passed')
