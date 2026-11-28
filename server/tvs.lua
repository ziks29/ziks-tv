-- ziks-tv server runtime: which TVs are on, what they play, who may change it, who gets told.
-- deps: now(), models() -> {name=true}, player(src) -> {bucket,x,y,z}|nil, allPlayers() -> {{src,bucket,x,y,z}},
--       lists = TVLists | nil (playlist + history), sendLists(src, key, snapshot), watchers() -> {{src,id}} (players with a control screen open),
--       rangeOf(tvId) -> metres | nil (admin-set draw distance of that TV), hearOf(tvId) -> metres | nil (its volume radius),
--       authorize(src, tvId) -> boolean | nil (access control: may this player change this TV? nil = everyone),
--       send(target, event, payload), lastStore = { load() -> {tvId = {youtubeId, seq}}, save(t) } | nil (last online video per TV), app(id) -> {validate = function(data) -> table | nil, err}|nil, cfg = { ControlRange, ViewRange, EmptyStopSeconds, DefaultVolume, RateLimit, RatePeriod }
TVService = {}
local M = TVService
M.__index = M

local MAX_LAST = 500
local DEFAULTS = { ControlRange = 6.0, ViewRange = 25.0, EmptyStopSeconds = 300, DefaultVolume = 0.5, RateLimit = 12, RatePeriod = 3 }

function M.new(deps)
    -- a config with missing lines still works: fall back to the defaults
    deps.cfg = setmetatable(deps.cfg or {}, { __index = DEFAULTS })
    local self = setmetatable({ d = deps, tvs = {}, rate = {}, last = {}, lastSeq = 0 }, M)
    -- last online video per TV (outlives power-off; saved through the optional store); stored ids are re-checked
    local ok, loaded = pcall(function() return deps.lastStore and deps.lastStore.load() or {} end)
    for id, rec in pairs(ok and type(loaded) == 'table' and loaded or {}) do
        if type(id) == 'string' and type(rec) == 'table' and type(rec.youtubeId) == 'string' and #rec.youtubeId == 11 and rec.youtubeId:match('^[%w_-]+$') then
            local seq = type(rec.seq) == 'number' and rec.seq or 0
            self.last[id] = { youtubeId = rec.youtubeId, seq = seq }
            if seq > self.lastSeq then self.lastSeq = seq end
        end
    end
    return self
end

local function remember(self, tvId, youtubeId)
    self.lastSeq = self.lastSeq + 1
    self.last[tvId] = { youtubeId = youtubeId, seq = self.lastSeq }
    local count = 0
    for _ in pairs(self.last) do count = count + 1 end
    while count > MAX_LAST do
        local oldest, oldSeq
        for id, rec in pairs(self.last) do if not oldSeq or rec.seq < oldSeq then oldest, oldSeq = id, rec.seq end end
        self.last[oldest] = nil; count = count - 1
    end
    if self.d.lastStore then pcall(self.d.lastStore.save, self.last) end
end

local function result(ok, message) return { ok = ok, message = message } end

local function serial(tv, now, last, queueCount)
    return {
        queue = tv.queueIndex and { index = tv.queueIndex, count = queueCount or 0 } or nil,   -- playlist position (public: every viewer's OSD needs it)
        last = last and { youtubeId = last.youtubeId } or nil,
        key = tv.key, power = true, view = (tv.videoUrl or tv.youtubeId or tv.app) and 'playing' or 'home',
        revision = tv.revision, playing = tv.playing, offset = TVCore.position(tv, now),
        videoUrl = tv.videoUrl, youtubeId = tv.youtubeId, app = tv.app, volume = tv.volume,
        range = tv.range,   -- per-TV draw distance (public: every client needs it); nil = the default
        hear = tv.hear,     -- per-TV volume radius (public: every client fades the sound with it); nil = the default
    }
end

function M:bucketPlayers(bucket)
    local out = {}
    for _, p in ipairs(self.d.allPlayers()) do
        if p.bucket == bucket then out[#out + 1] = p.src end
    end
    return out
end

function M:queueCount(tvId)
    local L = self.d.lists
    return L and #L:queue(tvId).items or 0
end

function M:broadcast(tv)
    local payload = serial(tv, self.d.now(), self.last[tv.id], self:queueCount(tv.id))
    for _, src in ipairs(self:bucketPlayers(tv.bucket)) do self.d.send(src, 'ziks-tv:state', payload) end
end

---An admin changed this TV's draw distance: tell everyone (if it is on).
function M:refresh(tvId)
    local tv = self.tvs[tvId]
    if not tv then return end
    tv.range = self.d.rangeOf and self.d.rangeOf(tvId) or nil
    tv.hear = self.d.hearOf and self.d.hearOf(tvId) or nil
    tv.revision = tv.revision + 1
    self:broadcast(tv)
end

function M:remove(tvId)
    local tv = self.tvs[tvId]
    if not tv then return end
    self.tvs[tvId] = nil
    for _, src in ipairs(self:bucketPlayers(tv.bucket)) do self.d.send(src, 'ziks-tv:removed', tv.key) end
end

local function limited(self, src)
    local cfg, now = self.d.cfg, self.d.now()
    local list = self.rate[src] or {}
    local keep = {}
    for _, t in ipairs(list) do if now - t < cfg.RatePeriod then keep[#keep + 1] = t end end
    self.rate[src] = keep
    if #keep >= cfg.RateLimit then return true end
    keep[#keep + 1] = now
    return false
end

local function ensure(self, tvId, bucket, key, model, x, y, z)
    local tv = self.tvs[tvId]
    if tv then return tv, false end
    tv = { id = tvId, key = key, bucket = bucket, model = model, x = x, y = y, z = z, revision = 0, offset = 0,
        playing = false, volume = self.d.cfg.DefaultVolume, lastSeen = self.d.now(),
        range = self.d.rangeOf and self.d.rangeOf(tvId) or nil, hear = self.d.hearOf and self.d.hearOf(tvId) or nil }
    self.tvs[tvId] = tv
    return tv, true
end

local function number(v, lo, hi) return type(v) == 'number' and v == v and v >= lo and v <= hi end

---Ask the addon that owns `appId` to validate its data; then force the result into a flat, bounded shape.
---@return table|nil clean, string|nil err
local function appData(self, appId, raw)
    local def = type(appId) == 'string' and self.d.app and self.d.app(appId) or nil
    if not def then return nil, 'Unknown app.' end
    local ok, res, err = pcall(def.validate, raw)
    if not ok then return nil, 'The app failed to check the request.' end
    if type(res) ~= 'table' then return nil, type(err) == 'string' and err:gsub('[%c<>]', ''):sub(1, 100) or 'Invalid request.' end
    local clean = TVCore.cleanAppData(res)
    if not clean then return nil, 'The app returned data that cannot be used.' end
    return clean
end

local function setSource(self, tv, data)
    local now = self.d.now()
    local kind = data.kind
    if kind == 'url' then
        if not TVCore.validUrl(data.value) then return 'Invalid link (https only).' end
        TVCore.stop(tv); TVCore.play(tv, data.value, tv.volume, now)
    elseif kind == 'youtube' then
        local id = TVCore.youtubeId(data.value)
        if not id then return 'Not a video link.' end
        TVCore.stop(tv); TVCore.play(tv, nil, tv.volume, now); tv.youtubeId = id
        remember(self, tv.id, id)
    elseif kind == 'app' then
        local clean, err = appData(self, data.app, data.data)
        if not clean then return err end
        TVCore.stop(tv); TVCore.play(tv, nil, tv.volume, now); tv.app = { id = data.app, data = clean }
    else
        return 'Unknown source.'
    end
end

-- ===== playlist + history =====
---Send one player the playlist/history of a TV (only to players allowed to control it).
function M:pushLists(src, tvId)
    local L = self.d.lists
    if not (L and self.d.sendLists) then return end
    if self.d.authorize and not self.d.authorize(src, tvId) then return end
    self.d.sendLists(src, TVCore.keyOf(tvId), L:snapshot(tvId))
end

---Tell every open control screen (of this TV, or all of them) about a change.
function M:pushListsAll(tvId)
    for _, w in ipairs(self.d.watchers and self.d.watchers() or {}) do
        if not tvId or w.id == tvId then self:pushLists(w.src, w.id) end
    end
end

---The player opened the TV: send the lists once (key = the prop key, resolved like a command).
function M:listsFor(src, key)
    local p = self.d.player(src)
    local model, x, y, z = TVCore.parseKey(key)
    if not p or not model or not self.d.models()[model] then return end
    if not TVCore.nearKey(key, p.x, p.y, p.z, self.d.cfg.ControlRange) then return end
    self:pushLists(src, TVCore.tvId(p.bucket, model, x, y, z))
end

---What to remember of a play request that worked.
local function historyEntry(tv, data)
    if data.kind == 'url' then return { kind = 'url', value = data.value } end
    if data.kind == 'youtube' and tv.youtubeId then return { kind = 'youtube', value = 'https://youtu.be/' .. tv.youtubeId, yt = tv.youtubeId } end
    if data.kind == 'app' and tv.app then return { kind = 'app', app = tv.app.id, data = tv.app.data } end
end

---Play playlist item i on this TV (nil on success, else a message).
local function playItem(self, tv, i)
    local e = self.d.lists:queue(tv.id).items[i]
    if not e then return 'Nothing to play.' end
    local now = self.d.now()
    TVCore.stop(tv)
    if e.kind == 'youtube' then
        TVCore.play(tv, nil, tv.volume, now); tv.youtubeId = e.yt or TVCore.youtubeId(e.value)
        remember(self, tv.id, tv.youtubeId)
    else
        TVCore.play(tv, e.value, tv.volume, now)
    end
    tv.queueIndex = i
end

---Playlist commands. Returns a result table.
local function queueCmd(self, cmd, tvId, key, p, data)
    local L = self.d.lists
    if not L then return result(false, 'Unknown command.') end
    local tv = self.tvs[tvId]
    local q = L:queue(tvId)
    local function done()
        if tv then self:broadcast(tv) end
        self:pushListsAll(tvId)
        return result(true, 'ok')
    end
    if cmd == 'qadd' then
        local entry, err = TVLists.entryFromLink(data.value)
        if not entry then return result(false, err) end
        local n, why = L:add(tvId, entry)
        if not n then return result(false, why) end
        -- nothing playing: the first pasted link starts at once; otherwise it just joins the list
        if tv and not (tv.videoUrl or tv.youtubeId or tv.app) then playItem(self, tv, n) end
        return done()
    elseif cmd == 'qdel' then
        if not number(data.i, 1, 1000) or data.i % 1 ~= 0 or not L:remove(tvId, data.i) then return result(false, 'Invalid request.') end
        if tv and tv.queueIndex then
            if data.i < tv.queueIndex then tv.queueIndex = tv.queueIndex - 1
            elseif data.i == tv.queueIndex then tv.queueIndex = nil end   -- the video goes on, it is just not in the list any more
        end
        return done()
    elseif cmd == 'qmove' then
        if not (number(data.i, 1, 1000) and number(data.to, 1, 1000)) or not L:move(tvId, data.i, data.to) then return result(false, 'Invalid request.') end
        local idx = tv and tv.queueIndex
        if idx then                                  -- the playing item keeps its place in the list
            if idx == data.i then tv.queueIndex = data.to
            elseif data.i < idx and data.to >= idx then tv.queueIndex = idx - 1
            elseif data.i > idx and data.to <= idx then tv.queueIndex = idx + 1 end
        end
        return done()
    elseif cmd == 'qclear' then
        L:clear(tvId)
        if tv then tv.queueIndex = nil end
        return done()
    elseif cmd == 'qloop' then
        if type(data.on) ~= 'boolean' then return result(false, 'Invalid request.') end
        L:setRepeat(tvId, data.on)
        return done()
    end
    -- qplay / qnext / qprev change what plays
    local created
    tv, created = ensure(self, tvId, p.bucket, key, TVCore.parseKey(key))
    local target
    if cmd == 'qplay' then
        if not number(data.i, 1, 1000) or data.i % 1 ~= 0 then return result(false, 'Invalid request.') end
        target = data.i
    elseif cmd == 'qnext' then
        if not tv.queueIndex then return result(false, 'Not in a playlist.') end
        target = L:nextIndex(tvId, tv.queueIndex)
        if not target then TVCore.stop(tv); self:broadcast(tv); self:pushListsAll(tvId); return result(true, 'ok') end
    else -- qprev
        if not tv.queueIndex then return result(false, 'Not in a playlist.') end
        target = tv.queueIndex > 1 and tv.queueIndex - 1 or (q.repeatOn and #q.items or 1)
    end
    local err = playItem(self, tv, target)
    if err then if created then self.tvs[tvId] = nil end; return result(false, err) end
    return done()
end

function M:cmd(src, cmd, key, data)
    local p = self.d.player(src)
    if not p then return result(false, 'Unknown player.') end
    if limited(self, src) then return result(false, 'Too fast.') end
    if type(data) ~= 'table' then return result(false, 'Invalid request.') end
    local model, x, y, z = TVCore.parseKey(key)
    if not model or not self.d.models()[model] then return result(false, 'Not a TV.') end
    if not TVCore.nearKey(key, p.x, p.y, p.z, self.d.cfg.ControlRange) then return result(false, 'Too far from the TV.') end
    local tvId = TVCore.tvId(p.bucket, model, x, y, z)
    -- a TV an admin locked: only its employees, admins and a PIN guest may change anything (viewers may still report the end of a video)
    if cmd ~= 'ended' and self.d.authorize and not self.d.authorize(src, tvId) then return result(false, 'This TV is locked.') end
    local now = self.d.now()
    local tv = self.tvs[tvId]

    if cmd == 'power' then
        if data.on == true then
            local created
            tv, created = ensure(self, tvId, p.bucket, key, model, x, y, z)
            if created then self:broadcast(tv) end
        else
            self:remove(tvId)
        end
        return result(true, 'ok')
    elseif cmd == 'play' then
        -- ifRev: "only if nothing changed since" (auto next episode: every viewer reports the same end)
        if data.ifRev ~= nil and not (tv and tv.revision == data.ifRev) then return result(true, 'stale') end
        local created
        tv, created = ensure(self, tvId, p.bucket, key, model, x, y, z)
        local err = setSource(self, tv, data)
        if err then
            if created then self.tvs[tvId] = nil end
            return result(false, err)
        end
        tv.queueIndex = nil                    -- a link played on its own leaves playlist mode
        if self.d.lists and data.ifRev == nil then
            local entry = historyEntry(tv, data)
            if entry then self.d.lists:remember(tvId, entry) end
        end
        self:broadcast(tv)
        self:pushListsAll(tvId)
        return result(true, 'ok')
    elseif cmd == 'qadd' or cmd == 'qplay' or cmd == 'qdel' or cmd == 'qmove' or cmd == 'qclear' or cmd == 'qnext' or cmd == 'qprev' or cmd == 'qloop' then
        return queueCmd(self, cmd, tvId, key, p, data)
    end

    if cmd == 'titles' then
        -- the controller's screen looked the titles up itself (the game server may not reach the video site); always 'ok', nothing to toast
        if self.d.lists and self.d.lists:setTitles(tvId, data.items) then self:pushListsAll(tvId) end
        return result(true, 'ok')
    end

    if cmd ~= 'pause' and cmd ~= 'resume' and cmd ~= 'seek' and cmd ~= 'volume' and cmd ~= 'stop' and cmd ~= 'ended' and cmd ~= 'appdata' then
        return result(false, 'Unknown command.')
    end
    if cmd == 'ended' then
        -- a viewer's player reached the end of the video; several report at once, only the matching revision counts
        if not number(data.rev, 0, 1e12) then return result(false, 'Invalid request.') end
        if tv and tv.revision == data.rev and (tv.videoUrl or tv.youtubeId or tv.app) then
            -- in a playlist the next item follows; otherwise (or at the end) the TV goes back to the home screen
            local nextIndex = tv.queueIndex and self.d.lists and self.d.lists:nextIndex(tvId, tv.queueIndex)
            if nextIndex and not playItem(self, tv, nextIndex) then self:pushListsAll(tvId)
            else TVCore.stop(tv) end
            self:broadcast(tv)
        end
        return result(true, 'ok')
    end
    if not tv then return result(false, 'The TV is off.') end
    if cmd == 'volume' then
        if not number(data.v, 0, 1) then return result(false, 'Invalid volume.') end
        TVCore.setVolume(tv, data.v)
    elseif cmd == 'stop' then
        TVCore.stop(tv)
    elseif cmd == 'appdata' then
        -- the running app changes its own data (e.g. another voiceover) without restarting: same position, new revision
        if not tv.app or data.app ~= tv.app.id then return result(false, 'That app is not running.') end
        local clean, err = appData(self, tv.app.id, data.data)
        if not clean then return result(false, err) end
        tv.app.data = clean
        TVCore.seek(tv, TVCore.position(tv, now), now)
    else
        if not (tv.videoUrl or tv.youtubeId or tv.app) then return result(false, 'Nothing is playing.') end
        if cmd == 'pause' then TVCore.pause(tv, now)
        elseif cmd == 'resume' then TVCore.resume(tv, now)
        elseif cmd == 'seek' then
            if not number(data.t, 0, 86400) then return result(false, 'Invalid time.') end
            TVCore.seek(tv, data.t, now)
        end
    end
    self:broadcast(tv)
    return result(true, 'ok')
end

---TVs a (late-joining) player should know about: those in their routing bucket.
function M:snapshot(src)
    local p = self.d.player(src)
    local out = {}
    if not p then return out end
    local now = self.d.now()
    for _, tv in pairs(self.tvs) do
        if tv.bucket == p.bucket then out[#out + 1] = serial(tv, now, self.last[tv.id], self:queueCount(tv.id)) end
    end
    table.sort(out, function(a, b) return a.key < b.key end)
    return out
end

---Another script may move a player to a different routing bucket (we never change buckets ourselves):
---notice it and resend that player's snapshot, so the TVs of the new bucket appear and the old ones go.
---Is any TV on? (the bucket watch has nothing to do otherwise)
function M:any() return next(self.tvs) ~= nil end

function M:watch()
    self.lastBucket = self.lastBucket or {}
    local seen = {}
    for _, p in ipairs(self.d.allPlayers()) do
        seen[p.src] = true
        local last = self.lastBucket[p.src]
        if last ~= nil and last ~= p.bucket then self.d.send(p.src, 'ziks-tv:snapshot', self:snapshot(p.src)) end
        self.lastBucket[p.src] = p.bucket
    end
    for src in pairs(self.lastBucket) do
        if not seen[src] then self.lastBucket[src] = nil end
    end
end

---An app went away (its resource stopped): TVs that were running it return to the home screen.
function M:dropApps(ids)
    for _, tv in pairs(self.tvs) do
        if tv.app and ids[tv.app.id] then TVCore.stop(tv); self:broadcast(tv) end
    end
end

---Power off TVs nobody has been near for EmptyStopSeconds.
function M:tick()
    local cfg, now = self.d.cfg, self.d.now()
    local players = self.d.allPlayers()
    for id, tv in pairs(self.tvs) do
        local viewed = false
        for _, p in ipairs(players) do
            if p.bucket == tv.bucket and TVCore.nearKey(tv.key, p.x, p.y, p.z, cfg.ViewRange) then viewed = true; break end
        end
        if viewed then tv.lastSeen = now
        elseif now - tv.lastSeen >= cfg.EmptyStopSeconds then self:remove(id) end
    end
end

return M
