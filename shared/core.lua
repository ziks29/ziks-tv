-- ziks-tv shared logic (pure, testable): TV ids, screen-spec validation, urls, server-clock sync, addon-app data.
-- Sync/url functions are ported from ziks-autocinema/shared/core.lua (same behaviour).
TVCore = {}
local M = TVCore

local function finite(n) return type(n) == 'number' and n == n and math.abs(n) < 1000000 end

-- ===== TV ids =====
-- <bucket>:<model>@<x2>,<y2>,<z2>   coordinates in HALF-METRE units (rounded), so a prop is the same
-- id on the server and on every client regardless of float noise, and another routing bucket is another TV.
local function half(v) return math.floor(v * 2 + 0.5) end

function M.validModel(name)
    return type(name) == 'string' and #name >= 1 and #name <= 64 and name:match('^[%w_]+$') ~= nil
end

---What a client can know about a prop (it cannot read its own routing bucket): model + rounded coords.
function M.propKey(model, x, y, z)
    return ('%s@%d,%d,%d'):format(model, half(x), half(y), half(z))
end

---Server-side id: the prop key qualified by routing bucket.
function M.tvId(bucket, model, x, y, z)
    return ('%d:%s'):format(bucket, M.propKey(model, x, y, z))
end

---@return string|nil model, number|nil x, number|nil y, number|nil z  (metres)
function M.parseKey(key)
    if type(key) ~= 'string' or #key > 128 then return nil end
    local model, x, y, z = key:match('^([%w_]+)@(%-?%d+),(%-?%d+),(%-?%d+)$')
    if not model or not M.validModel(model) then return nil end
    return model, tonumber(x) / 2, tonumber(y) / 2, tonumber(z) / 2
end

---The prop key inside a tv id ("3:model@..." -> "model@...").
function M.keyOf(id)
    return type(id) == 'string' and id:match('^%-?%d+:([%w_]+@%-?%d+,%-?%d+,%-?%d+)$') or nil
end

function M.nearKey(key, px, py, pz, range)
    local _, x, y, z = M.parseKey(key)
    if not x or not (finite(px) and finite(py) and finite(pz)) then return false end
    return math.sqrt((px - x) ^ 2 + (py - y) ^ 2 + (pz - z) ^ 2) <= range
end

---@return integer|nil bucket, string|nil model, number|nil x, number|nil y, number|nil z   (metres)
function M.parseTvId(id)
    if type(id) ~= 'string' or #id > 128 then return nil end
    local b, model, x, y, z = id:match('^(%-?%d+):([%w_]+)@(%-?%d+),(%-?%d+),(%-?%d+)$')
    if not b or not M.validModel(model) then return nil end
    return tonumber(b), model, tonumber(x) / 2, tonumber(y) / 2, tonumber(z) / 2
end

---Is (px,py,pz) within `range` metres of the TV the id names?
function M.near(id, px, py, pz, range)
    local _, _, x, y, z = M.parseTvId(id)
    if not x or not (finite(px) and finite(py) and finite(pz)) then return false end
    return math.sqrt((px - x) ^ 2 + (py - y) ^ 2 + (pz - z) ^ 2) <= range
end

-- ===== screen spec (see shared/quad.lua) =====
---@return table|nil spec, string|nil err
function M.validSpec(s)
    if type(s) ~= 'table' then return nil, 'spec must be a table' end
    for _, k in ipairs({ 'x', 'y', 'z', 'w', 'h' }) do
        if not finite(s[k]) then return nil, k .. ' must be a finite number' end
    end
    local tilt, heading = s.tilt or 0, s.heading or 0
    if not finite(tilt) or not finite(heading) then return nil, 'tilt/heading must be numbers' end
    if math.abs(s.x) > 10 or math.abs(s.y) > 10 or math.abs(s.z) > 10 then return nil, 'centre too far from the prop' end
    if s.w < 0.05 or s.w > 6 or s.h < 0.05 or s.h > 6 then return nil, 'size must be 0.05 - 6 m' end
    if math.abs(tilt) > 90 then return nil, 'tilt must be within 90 deg' end
    if math.abs(heading) > 360 then return nil, 'heading must be within 360 deg' end
    return { x = s.x, y = s.y, z = s.z, w = s.w, h = s.h, tilt = tilt, heading = heading }
end

-- ===== nearest-N selection: list of { dist = metres, ... } -> up to `max` within `range`, nearest first =====
function M.select(list, range, max)
    local out = {}
    for _, item in ipairs(list) do
        if type(item.dist) == 'number' and item.dist <= range then out[#out + 1] = item end
    end
    table.sort(out, function(a, b) return a.dist < b.dist end)
    for i = #out, max + 1, -1 do out[i] = nil end
    return out
end

-- ===== urls =====
function M.validUrl(url)
    if type(url) ~= 'string' or #url > 512 then return false end
    local host = url:match('^https://([^/%?#]+)')
    if not host or not host:match('^[%w][%w%-%.]*[%w]$') or not host:find('.', 1, true) then return false end
    host = host:lower()
    if host:match('%.local$') or host:match('%.internal$') or host:match('%.localhost$') or host == 'localhost' or host:match('^%d+%.%d+%.%d+%.%d+$') then return false end
    return true
end
local youtubeHosts = { ['youtube.com'] = true, ['www.youtube.com'] = true, ['m.youtube.com'] = true, ['music.youtube.com'] = true, ['youtu.be'] = true, ['www.youtu.be'] = true, ['youtube-nocookie.com'] = true, ['www.youtube-nocookie.com'] = true }
function M.youtubeHost(url)
    local host = type(url) == 'string' and url:match('^https://([^/%?#]+)')
    return host and youtubeHosts[host:lower()] or false
end
function M.youtubeId(url)
    if not M.youtubeHost(url) then return nil end
    local host, path = url:match('^https://([^/%?#]+)(.*)$')
    local id
    if host:lower():match('youtu%.be$') then id = path:match('^/([^/?#]+)')
    else
        id = path:match('[?&]v=([^&#]+)') or path:match('^/embed/([^/?#]+)') or path:match('^/shorts/([^/?#]+)') or path:match('^/live/([^/?#]+)')
    end
    if id and #id == 11 and id:match('^[%w_-]+$') then return id end
end

-- ===== server-clock sync (state s: revision, offset, startedAt, playing, volume, videoUrl, youtubeId, app) =====
function M.position(s, now)
    return math.max(0, (s.offset or 0) + (s.playing and math.max(0, now - (s.startedAt or now)) or 0))
end
function M.play(s, video, volume, now)
    s.revision = (s.revision or 0) + 1; s.videoUrl = video; s.volume = volume
    s.offset = 0; s.startedAt = now; s.playing = true
end
function M.pause(s, now) s.offset = M.position(s, now); s.playing = false; s.revision = s.revision + 1 end
function M.resume(s, now) s.startedAt = now; s.playing = true; s.revision = s.revision + 1 end
function M.seek(s, seconds, now) s.offset = seconds; s.startedAt = now; s.revision = s.revision + 1 end
function M.setVolume(s, volume) s.volume = volume end
function M.stop(s)
    s.revision = (s.revision or 0) + 1; s.videoUrl = nil; s.youtubeId = nil; s.app = nil
    s.playing = false; s.offset = 0; s.queueIndex = nil
end

-- ===== addon apps (separate resources that register an app with ziks-tv, see ADDONS.md) =====
function M.validAppId(id) return type(id) == 'string' and id:match('^[a-z][a-z0-9_]*$') ~= nil and #id <= 24 and id ~= 'link' and id ~= 'power' and id ~= 'settings' end
function M.validResource(name) return type(name) == 'string' and #name >= 1 and #name <= 64 and name:match('^[%w_%-]+$') ~= nil end
function M.validScript(path)
    return type(path) == 'string' and #path <= 120 and path:match('^html/[%w_%-%./]+%.js$') ~= nil and not path:find('..', 1, true)
end

---What an addon's validated data may look like when it is stored and sent to every client: a FLAT table
---(<= 16 keys), string values <= 200 chars without control characters or < >, finite numbers, booleans.
---@return table|nil
function M.cleanAppData(t)
    if type(t) ~= 'table' then return nil end
    local out, n = {}, 0
    for k, v in pairs(t) do
        if type(k) ~= 'string' or not k:match('^[%w_]+$') or #k > 32 then return nil end
        n = n + 1
        if n > 16 then return nil end
        local tv = type(v)
        if tv == 'string' then out[k] = v:gsub('[%c<>]', ''):sub(1, 200)
        elseif tv == 'number' then
            if v ~= v or math.abs(v) > 1e12 then return nil end
            out[k] = v
        elseif tv == 'boolean' then out[k] = v
        else return nil end
    end
    return out
end

return M
