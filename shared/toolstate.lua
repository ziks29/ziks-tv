-- /tvtool state machine (pure). step(state, input) -> new state, effects.
-- input: { dx, dy (-1/0/1), fine, ultra, enter, back, mode, q, r, x, c, target = {model, entity, saved, guess} | nil }
-- effects: { kind = 'notify'|'select'|'save'|'reset'|'cancel'|'print', ... } - the caller performs them.
TVToolState = {}
local M = TVToolState

local function copy(s) return { x = s.x, y = s.y, z = s.z, w = s.w, h = s.h, tilt = s.tilt or 0, heading = s.heading or 0 } end
local function clone(st)
    local n = {}
    for k, v in pairs(st) do n[k] = v end
    return n
end

function M.new() return { phase = 'aim' } end

function M.step(st, input)
    input = input or {}
    local fx = {}
    if st.phase == 'done' then return st, fx end
    local n = clone(st)

    if input.x then
        -- X in the editor drops the edit and goes back to aiming/spawning; X while aiming closes the tool
        n.phase = st.phase == 'edit' and 'aim' or 'done'
        fx[#fx + 1] = { kind = 'cancel', closed = n.phase == 'done' }
        return n, fx
    end

    if st.phase == 'aim' then
        if input.enter then
            local t = input.target
            if not t then
                fx[#fx + 1] = { kind = 'notify', text = 'Aim at a TV (the highlighted prop) and press Enter' }
                return n, fx
            end
            local spec = copy(t.saved or t.guess)
            n.phase, n.model, n.entity, n.mode, n.spawned = 'edit', t.model, t.entity, 'move', t.spawned == true
            n.spec, n.start, n.guess = spec, copy(spec), copy(t.guess)
            fx[#fx + 1] = { kind = 'select', entity = t.entity, model = t.model }
        end
        return n, fx
    end

    -- edit phase
    if input.r then
        if n.confirmReset then
            n.phase = 'aim'
            fx[#fx + 1] = { kind = 'reset', model = n.model }
        else
            n.confirmReset = true
            fx[#fx + 1] = { kind = 'notify', text = 'Press R again to reset ' .. n.model .. ' to its default' }
        end
        return n, fx
    end
    n.confirmReset = false

    if input.enter then
        n.phase = 'aim'      -- saved: back to aiming/spawning so the next model is quick
        fx[#fx + 1] = { kind = 'save', model = n.model, spec = copy(n.spec) }
        fx[#fx + 1] = { kind = 'print', text = TVToolEdit.luaLine(n.model, n.spec) }
    elseif input.back then n.spec = copy(n.start)
    elseif input.q then n.spec = copy(n.guess)
    elseif input.c then fx[#fx + 1] = { kind = 'print', text = TVToolEdit.luaLine(n.model, n.spec) }
    elseif input.mode then n.mode = TVToolEdit.nextMode(n.mode)
    elseif (input.dx or 0) ~= 0 or (input.dy or 0) ~= 0 then
        n.spec = TVToolEdit.apply(n.spec, n.mode, input.dx or 0, input.dy or 0, input.ultra and 'ultra' or input.fine == true)
    end
    return n, fx
end

return M
