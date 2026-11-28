-- ziks-tv view maths (pure): audio fade, control camera distance, window->texture mouse mapping.
TVView = {}
local M = TVView

---Volume factor 0..1 by distance: 1 at the TV, 0 at `hear`, quadratic between.
function M.fade(dist, hear)
    if type(dist) ~= 'number' or type(hear) ~= 'number' or hear <= 0 then return 0 end
    if dist <= 0 then return 1 end
    if dist >= hear then return 0 end
    local f = 1 - dist / hear
    return f * f
end

---Metres from the screen's centre, straight out along its normal, so the screen fills `fill` of the display
---height (and at most 90% of its width). fov = vertical degrees; aspect = display width / height.
function M.camDistance(w, h, fov, fill, aspect)
    if not (w > 0 and h > 0 and fov > 0 and fill > 0 and aspect > 0) then return 1.0 end
    local tan = math.tan(math.rad(fov / 2))
    return math.max((h / 2) / tan / fill, (w / 2) / (tan * aspect) / 0.9)
end

---Axis-aligned rectangle (fractions of the window) around projected corner points {x=,y=}.
function M.rectFrom(points)
    if not points or #points == 0 then return nil end
    local l, t, r, b = math.huge, math.huge, -math.huge, -math.huge
    for _, p in ipairs(points) do
        l, t, r, b = math.min(l, p.x), math.min(t, p.y), math.max(r, p.x), math.max(b, p.y)
    end
    return { left = l, top = t, right = r, bottom = b }
end

---Window fractions (0..1) -> pixel in a texture, or nil when outside the screen rectangle.
function M.mapMouse(rect, nx, ny, texW, texH)
    if not rect or rect.right <= rect.left or rect.bottom <= rect.top then return nil end
    if nx < rect.left or nx > rect.right or ny < rect.top or ny > rect.bottom then return nil end
    local u = (nx - rect.left) / (rect.right - rect.left)
    local v = (ny - rect.top) / (rect.bottom - rect.top)
    return math.min(texW - 1, math.floor(u * texW + 0.5)), math.min(texH - 1, math.floor(v * texH + 0.5))
end

---May this TV (info {interior, room} of its prop) be shown/heard by a player at `me` ({interior, room})?
---opts = { enabled = bool, crossRoom = bool } (nil / enabled == false: no gating).
function M.gate(tv, me, opts)
    if not opts or opts.enabled ~= true then return true end
    local ti, mi = (tv and tv.interior) or 0, (me and me.interior) or 0
    if ti ~= mi then return false end
    if ti == 0 then return true end
    if opts.crossRoom == false then return ((tv and tv.room) or 0) == ((me and me.room) or 0) end
    return true
end

return M
