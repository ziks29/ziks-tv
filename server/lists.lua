-- ziks-tv playlists and history (server, pure + injectable). Per physical TV (bucket-qualified id):
--   * a playlist of pasted links (Link app): up to MAX_QUEUE items, optional repeat; it outlives the TV being switched off
--   * a history of the last MAX_HISTORY things played, kept per app ('link' for Link, the app id for addons)
-- deps: store = { load() -> table, save(table) -> boolean } | nil, title = function(url, cb(title|nil)) | nil
TVLists = {}
local M = TVLists
M.__index = M

M.MAX_QUEUE, M.MAX_HISTORY, M.MAX_TVS = 30, 10, 500

local function clip(v, n) return (tostring(v):gsub('[%c<>]', ''):sub(1, n)) end

---A link a player pasted -> a clean entry { kind = 'youtube'|'url', value }, or nil + reason.
function M.entryFromLink(link)
    if type(link) ~= 'string' then return nil, 'Invalid link (https only).' end
    local yt = TVCore.youtubeId(link)
    if yt then return { kind = 'youtube', value = 'https://youtu.be/' .. yt, yt = yt } end
    if TVCore.validUrl(link) then return { kind = 'url', value = link } end
    return nil, 'Invalid link (https only).'
end

local function cleanEntry(raw)
    if type(raw) ~= 'table' then return nil end
    local title = type(raw.title) == 'string' and clip(raw.title, 120) or nil
    if title == '' then title = nil end
    if raw.kind == 'youtube' or raw.kind == 'url' then
        local e = M.entryFromLink(raw.value)
        if not e then return nil end
        e.title = title
        return e
    elseif raw.kind == 'app' and TVCore.validAppId(raw.app) then
        local data = TVCore.cleanAppData(raw.data)
        if not data then return nil end
        return { kind = 'app', app = raw.app, data = data, title = title or (type(data.title) == 'string' and data.title ~= '' and data.title or nil) }
    end
    return nil
end

---History key: the same link / the same title (series, film) is one entry that moves to the front.
local function keyOf(e)
    if e.kind == 'app' then return 'app:' .. e.app .. ':' .. tostring(e.data.id or e.data.kp or e.data.title or '') end
    return e.value
end
local function appOf(e) return e.kind == 'app' and e.app or 'link' end

function M.new(d)
    local self = setmetatable({ d = d or {}, queues = {}, history = {}, seq = 0 }, M)
    local ok, saved = pcall(function() return self.d.store and self.d.store.load() or {} end)
    if not ok then print(('[ziks-tv] could not load playlists / history: %s'):format(tostring(saved))) end
    saved = ok and type(saved) == 'table' and saved or {}
    for id, q in pairs(type(saved.queues) == 'table' and saved.queues or {}) do
        if type(id) == 'string' and TVCore.parseTvId(id) and type(q) == 'table' then
            local items = {}
            for _, raw in ipairs(type(q.items) == 'table' and q.items or {}) do
                local e = cleanEntry(raw)
                if e and e.kind ~= 'app' and #items < M.MAX_QUEUE then items[#items + 1] = e end
            end
            if #items > 0 then self.queues[id] = { items = items, repeatOn = q.repeatOn == true } end
        end
    end
    for id, apps in pairs(type(saved.history) == 'table' and saved.history or {}) do
        if type(id) == 'string' and TVCore.parseTvId(id) and type(apps) == 'table' then
            for _, list in pairs(apps) do
                if type(list) == 'table' then
                    for i = #list, 1, -1 do               -- saved newest first; _remember puts each entry in front, so walk oldest first
                        local e = cleanEntry(list[i])
                        if e then self:_remember(id, e, true) end
                    end
                end
            end
        end
    end
    return self
end

function M:_save()
    if not (self.d.store and self.d.store.save) then return end
    local out = { queues = {}, history = {} }
    for id, q in pairs(self.queues) do if #q.items > 0 then out.queues[id] = { items = q.items, repeatOn = q.repeatOn } end end
    for id, apps in pairs(self.history) do out.history[id] = apps end
    local ok, saved = pcall(self.d.store.save, out)
    if not ok or saved == false then print(('[ziks-tv] could not save playlists / history: %s'):format(ok and 'the store refused' or tostring(saved))) end
end

local function queueOf(self, id)
    local q = self.queues[id]
    if not q then q = { items = {}, repeatOn = false }; self.queues[id] = q end
    return q
end

function M:queue(id) return queueOf(self, id) end

-- ===== playlist =====
function M:add(id, entry)
    local q = queueOf(self, id)
    if #q.items >= M.MAX_QUEUE then return nil, 'The playlist is full.' end
    q.items[#q.items + 1] = entry
    self:_save()
    self:_fetchTitle(entry)
    return #q.items
end

function M:remove(id, i)
    local q = queueOf(self, id)
    if type(i) ~= 'number' or i % 1 ~= 0 or i < 1 or i > #q.items then return false end
    table.remove(q.items, i)
    self:_save()
    return true
end

---Move item i to position `to` (both 1-based). Returns true when something moved.
function M:move(id, i, to)
    local q = queueOf(self, id)
    local n = #q.items
    for _, v in ipairs({ i, to }) do if type(v) ~= 'number' or v % 1 ~= 0 or v < 1 or v > n then return false end end
    if i == to then return false end
    local item = table.remove(q.items, i)
    table.insert(q.items, to, item)
    self:_save()
    return true
end

function M:clear(id) self.queues[id] = nil; self:_save() end

function M:setRepeat(id, on) queueOf(self, id).repeatOn = on == true; self:_save() end

---Which item follows `index`? nil at the end (unless repeat wraps), nil when the list is empty.
function M:nextIndex(id, index)
    local q = self.queues[id]
    if not q or #q.items == 0 then return nil end
    if index < #q.items then return index + 1 end
    if q.repeatOn then return 1 end
    return nil
end

-- ===== history =====
function M:_remember(id, entry, quiet)
    self.seq = self.seq + 1
    local apps = self.history[id]
    if not apps then apps = {}; self.history[id] = apps end
    local name = appOf(entry)
    local list = apps[name] or {}
    apps[name] = list
    if entry.kind == 'app' and not entry.title and type(entry.data.title) == 'string' and entry.data.title ~= '' then entry.title = entry.data.title end
    local key = keyOf(entry)
    for i = #list, 1, -1 do
        if keyOf(list[i]) == key then
            if not entry.title then entry.title = list[i].title end
            table.remove(list, i)
        end
    end
    table.insert(list, 1, entry)
    for i = #list, M.MAX_HISTORY + 1, -1 do list[i] = nil end
    -- a TV nobody uses any more must not live for ever: keep at most MAX_TVS histories (oldest forgotten)
    local count = 0
    for _ in pairs(self.history) do count = count + 1 end
    if count > M.MAX_TVS then
        for other in pairs(self.history) do if other ~= id then self.history[other] = nil; break end end
    end
    if not quiet then self:_save(); self:_fetchTitle(entry) end
end

function M:remember(id, entry) self:_remember(id, entry, false) end

---What a controlling player's screen needs: { queue = { items, repeatOn }, history = { link = {...}, <app> = {...} } }
function M:snapshot(id)
    local q = self.queues[id]
    local items = {}
    for i, e in ipairs(q and q.items or {}) do items[i] = { kind = e.kind, value = e.value, title = e.title } end
    local hist = {}
    for name, list in pairs(self.history[id] or {}) do
        local out = {}
        for i, e in ipairs(list) do out[i] = { kind = e.kind, value = e.value, app = e.app, data = e.data, title = e.title } end
        hist[name] = out
    end
    return { queue = { items = items, repeatOn = q and q.repeatOn == true or false }, history = hist }
end

---Titles the players' own screens looked up ({ { id = '11 chars', title } }): fill the entries of THIS TV that have none yet.
---Entries that already have a title are never overwritten. Returns true when something changed.
function M:setTitles(tvId, items)
    if type(items) ~= 'table' then return false end
    local want = {}
    for i = 1, math.min(#items, 10) do
        local it = items[i]
        if type(it) == 'table' and type(it.id) == 'string' and it.id:match('^[%w_-]+$') and #it.id == 11 and type(it.title) == 'string' then
            local title = clip(it.title, 120)
            if title ~= '' then want[it.id] = title end
        end
    end
    local changed = false
    local function mark(e)
        if e.kind == 'youtube' and not e.title then
            local id = e.yt or TVCore.youtubeId(e.value)
            if id and want[id] then e.title = want[id]; changed = true end
        end
    end
    local q = self.queues[tvId]
    for _, e in ipairs(q and q.items or {}) do mark(e) end
    for _, list in pairs(self.history[tvId] or {}) do for _, e in ipairs(list) do mark(e) end end
    if changed then self:_save() end
    return changed
end

-- ===== titles (online videos only, asynchronous, best effort) =====
function M:_fetchTitle(entry)
    if entry.kind ~= 'youtube' or entry.title or not self.d.title then return end
    local value = entry.value
    self.d.title(value, function(title)
        if type(title) ~= 'string' or title == '' then return end
        title = clip(title, 120)
        local changed = false
        local function mark(e) if e.value == value and not e.title then e.title = title; changed = true end end
        for _, q in pairs(self.queues) do for _, e in ipairs(q.items) do mark(e) end end
        for _, apps in pairs(self.history) do for _, list in pairs(apps) do for _, e in ipairs(list) do mark(e) end end end
        if changed then
            self:_save()
            if self.d.onTitle then pcall(self.d.onTitle, value) end
        end
    end)
end

return M
