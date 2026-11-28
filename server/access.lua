-- ziks-tv per-TV access control (server only). A TV is public until an admin locks it from the TV's own Settings app.
-- Policy is kept per PHYSICAL TV (the bucket-qualified TV id) and saved through deps.store. Everything private
-- (policy, job list, guest PIN) is sent ONLY to the one player it is meant for, never in shared TV state.
--
-- deps: now(), player(src) -> {bucket,x,y,z}|nil, models() -> {model=true}, isAdmin(src),
--       jobs() -> { name = { label, grades = { [level] = { name } } } }, job(src) -> { name, grade, onduty }|nil,
--       random(n) -> integer 0..n-1, send(src, payload),
--       store = { load() -> table, save(table) -> true },
--       cfg = { ControlRange, HearDistance, GuestSeconds, PinAttempts, PinLockSeconds, RateLimit, RatePeriod }
TVAccess = {}
local M = TVAccess
M.__index = M

local DEFAULTS = { Range = 12.0, ControlRange = 6.0, GuestSeconds = 300, PinAttempts = 5, PinLockSeconds = 60, RateLimit = 12, RatePeriod = 3 }
local MAX_JOBS, MAX_GRADES = 60, 40
local JOB_NAME = '^[%w_%-]+$'

local function result(ok, message, access) return { ok = ok, message = message, access = access } end

local function copy(t)
    local out = {}
    for k, v in pairs(t) do out[k] = type(v) == 'table' and copy(v) or v end
    return out
end

local function publicPolicy() return { mode = 'public', jobs = {}, onDuty = false } end
local MIN_RANGE, MAX_RANGE = 3, 60      -- metres: per-TV draw distance an admin may set (nil = Config.Range)
local MIN_HEAR, MAX_HEAR = 2, 60        -- metres: per-TV volume radius, the sound fades out over it (nil = Config.HearDistance)
local function wholeIn(v, lo, hi) return type(v) == 'number' and v == v and v % 1 == 0 and v >= lo and v <= hi end
local function clip(v, n) return (tostring(v):gsub('[%c<>]', ''):sub(1, n)) end

---A policy read from disk or sent by an admin, forced into a safe shape (or nil + reason).
local function cleanPolicy(raw, knownJobs)
    if type(raw) ~= 'table' then return nil, 'Invalid access policy.' end
    if raw.mode ~= 'public' and raw.mode ~= 'jobs' and raw.mode ~= 'admins' then return nil, 'Invalid access policy.' end
    if type(raw.onDuty) ~= 'boolean' or type(raw.jobs) ~= 'table' then return nil, 'Invalid access policy.' end
    local jobs, n = {}, 0
    if raw.mode == 'jobs' then
        for name, grade in pairs(raw.jobs) do
            if type(name) ~= 'string' or #name > 32 or not name:match(JOB_NAME) then return nil, 'Unknown job.' end
            if type(grade) ~= 'number' or grade ~= grade or grade < 0 or grade > 100 or grade % 1 ~= 0 then return nil, 'Invalid access policy.' end
            if knownJobs and next(knownJobs) and not knownJobs[name] then return nil, 'Unknown job.' end
            n = n + 1
            if n > MAX_JOBS then return nil, 'Invalid access policy.' end
            jobs[name] = grade
        end
        if n == 0 then return nil, 'Select at least one job.' end
    end
    local range, hear = raw.range, raw.hear
    if range ~= nil and not wholeIn(range, MIN_RANGE, MAX_RANGE) then return nil, 'Invalid draw distance.' end
    if hear ~= nil and not wholeIn(hear, MIN_HEAR, MAX_HEAR) then return nil, 'Invalid volume radius.' end
    return { mode = raw.mode, jobs = jobs, onDuty = raw.mode == 'jobs' and raw.onDuty or false, range = range, hear = hear }
end

function M.new(d)
    -- read-through wrapper: the shared Config table is never modified (other services give it their own defaults)
    local user = d.cfg or {}
    d.cfg = setmetatable({}, { __index = function(_, k) local v = user[k]; if v ~= nil then return v end; return DEFAULTS[k] end })
    local self = setmetatable({ d = d, policies = {}, pins = {}, watch = {}, sig = {}, rate = {}, fails = {}, tvFails = {} }, M)
    local ok, saved = pcall(function() return d.store and d.store.load() or {} end)
    for id, raw in pairs(ok and type(saved) == 'table' and saved or {}) do
        if type(id) == 'string' and TVCore.parseTvId(id) then
            local clean = cleanPolicy(raw)
            if clean and (clean.mode ~= 'public' or clean.range or clean.hear) then self.policies[id] = clean end
        end
    end
    return self
end

-- ===== identity =====
---The bucket-qualified id of the physical TV `key` names, for a player who is really next to it.
function M:resolve(src, key)
    local p = self.d.player(src)
    if not p then return nil, 'Unknown player.' end
    local model, x, y, z = TVCore.parseKey(key)
    if not model or not self.d.models()[model] then return nil, 'Not a TV.' end
    if not TVCore.nearKey(key, p.x, p.y, p.z, self.d.cfg.ControlRange) then return nil, 'Too far from the TV.' end
    return TVCore.tvId(p.bucket, model, x, y, z)
end

local function limited(self, src)
    local cfg, now = self.d.cfg, self.d.now()
    local keep = {}
    for _, t in ipairs(self.rate[src] or {}) do if now - t < cfg.RatePeriod then keep[#keep + 1] = t end end
    self.rate[src] = keep
    if #keep >= cfg.RateLimit then return true end
    keep[#keep + 1] = now
    return false
end

-- ===== roles =====
local function policyOf(self, id) return self.policies[id] or publicPolicy() end

local function isEmployee(self, src, policy)
    if policy.mode ~= 'jobs' then return false end
    local job = self.d.job(src)
    if type(job) ~= 'table' or type(job.name) ~= 'string' then return false end
    local min = policy.jobs[job.name]
    if min == nil or (tonumber(job.grade) or -1) < min then return false end
    if policy.onDuty and job.onduty ~= true then return false end
    return true
end

local function guestOf(self, src, id)
    local pin = self.pins[id]
    local g = pin and pin.guest
    if g and g.src == src and g.expires > self.d.now() then return g end
    return nil
end

---Draw distance an admin set for this TV (metres), or nil for the default.
function M:rangeOf(id) local p = self.policies[id]; return p and p.range or nil end
function M:hearOf(id) local p = self.policies[id]; return p and p.hear or nil end

---May this player change playback / power of this TV right now? (every restricted command asks this)
function M:allowedId(src, id)
    local policy = policyOf(self, id)
    if policy.mode == 'public' then return true end
    if self.d.isAdmin(src) == true then return true end
    if isEmployee(self, src, policy) then return true end
    return guestOf(self, src, id) ~= nil
end

-- ===== PIN (always four characters; leading zeroes are real) =====
local function newPin(self, previous)
    for _ = 1, 8 do
        local pin = ('%04d'):format(self.d.random(10000) % 10000)
        if pin ~= previous then return pin end
    end
    return ('%04d'):format(((tonumber(previous) or 0) + 1) % 10000)
end

local function ensurePin(self, id)
    local p = self.pins[id]
    if not p then p = { pin = newPin(self) }; self.pins[id] = p end
    return p
end

local function dropPin(self, id) self.pins[id] = nil end   -- the next look makes a fresh one

-- ===== what one player may see =====
local function jobList(self)
    local out = {}
    for name, def in pairs(self.d.jobs() or {}) do
        if type(name) == 'string' and name:match(JOB_NAME) and #name <= 32 and type(def) == 'table' then
            local grades = {}
            for level, g in pairs(type(def.grades) == 'table' and def.grades or {}) do
                local n = tonumber(level)
                if n and n >= 0 and n <= 100 and n % 1 == 0 and #grades < MAX_GRADES then
                    grades[#grades + 1] = { level = n, name = clip(type(g) == 'table' and g.name or n, 30) }
                end
            end
            table.sort(grades, function(a, b) return a.level < b.level end)
            out[#out + 1] = { name = name, label = clip(def.label or name, 40), grades = grades }
        end
    end
    table.sort(out, function(a, b) return a.label:lower() < b.label:lower() end)
    for i = #out, MAX_JOBS + 1, -1 do out[i] = nil end
    return out
end

function M:status(src, id)
    local policy = policyOf(self, id)
    local admin = self.d.isAdmin(src) == true
    local locked = policy.mode ~= 'public'
    local employee = not admin and isEmployee(self, src, policy)
    local guest = not admin and not employee and guestOf(self, src, id)
    local now = self.d.now()
    local out = {
        allowed = admin or not locked or employee or guest ~= nil,
        locked = locked, admin = admin, employee = employee, guest = guest ~= nil,
        settings = admin or (locked and (employee or guest ~= nil)),
        remaining = guest and math.max(0, math.floor(guest.expires - now)) or 0,
    }
    if locked and (admin or employee) then
        local p = ensurePin(self, id)
        out.pin = p.pin
        out.pinUsed = p.guest ~= nil and p.guest.expires > now
        out.pinRemaining = out.pinUsed and math.max(0, math.floor(p.guest.expires - now)) or 0
    end
    if admin then
        out.policy = copy(policy)
        out.jobs = jobList(self)
        out.jobsAvailable = #out.jobs > 0
        out.defaultRange = self.d.cfg.Range or 12
        out.rangeLimits = { MIN_RANGE, MAX_RANGE }
        out.defaultHear = self.d.cfg.HearDistance or 15
        out.hearLimits = { MIN_HEAR, MAX_HEAR }
    end
    return out
end

-- what a change of this status means to the page (it is sent again only when this differs)
local function signature(st)
    local parts = { tostring(st.allowed), tostring(st.locked), tostring(st.admin), tostring(st.employee), tostring(st.guest),
        tostring(st.pin), tostring(st.pinUsed) }
    if st.policy then
        local names = {}
        for name, grade in pairs(st.policy.jobs) do names[#names + 1] = name .. '=' .. grade end
        table.sort(names)
        parts[#parts + 1] = st.policy.mode .. '|' .. tostring(st.policy.onDuty) .. '|' .. tostring(st.policy.range) .. '|' .. tostring(st.policy.hear) .. '|' .. table.concat(names, ',')
    end
    return table.concat(parts, ';')
end

local function pushTo(self, src, id, force)
    local st = self:status(src, id)
    local sig = signature(st)
    if not force and self.sig[src] == sig then return end
    self.sig[src] = sig
    self.d.send(src, { key = TVCore.keyOf(id), ok = true, access = st })
end

local function pushAll(self, id)
    for src, watched in pairs(self.watch) do
        if watched == id then pushTo(self, src, id, true) end
    end
end

-- ===== requests from players =====
---action: status | release | save | redeem | regen | revoke | leave.   Returns { ok, message, access }.
function M:request(src, action, key, data)
    if type(action) ~= 'string' or type(data) ~= 'table' then return result(false, 'Invalid request.') end
    if limited(self, src) then return result(false, 'Too fast.') end
    local id, err = self:resolve(src, key)
    if not id then return result(false, err) end
    local now = self.d.now()

    if action == 'status' then
        self.watch[src] = id
        local st = self:status(src, id)
        self.sig[src] = signature(st)
        return result(true, nil, st)
    elseif action == 'release' then
        self.watch[src] = nil; self.sig[src] = nil
        return result(true)
    end

    local st = self:status(src, id)
    local manager = st.admin or st.employee

    if action == 'save' then
        if not st.admin then return result(false, 'Admin only.') end
        local known = {}
        for _, j in ipairs(st.jobs) do known[j.name] = true end
        local clean, why = cleanPolicy(data, known)
        if not clean then return result(false, why) end
        local nextPolicies = copy(self.policies)
        if clean.mode == 'public' and not clean.range and not clean.hear then nextPolicies[id] = nil else nextPolicies[id] = clean end
        local ok, saved = pcall(function() return self.d.store and self.d.store.save(nextPolicies) end)
        if not ok or saved ~= true then return result(false, 'Could not save TV access settings.') end
        self.policies = nextPolicies
        if self.d.changed then pcall(self.d.changed, id) end      -- the TV (if on) learns its new draw distance and volume radius
        dropPin(self, id)                               -- every guest ends, the next PIN is new
        self.watch[src] = id
        pushAll(self, id)
        return result(true, 'Saved.', self:status(src, id))
    elseif action == 'redeem' then
        if st.allowed then return result(true, nil, st) end
        local pin = type(data.pin) == 'string' and data.pin or nil
        if not pin or not pin:match('^%d%d%d%d$') then return result(false, 'Invalid PIN.') end
        local f = self.fails[src] or { n = 0, untilT = 0 }
        local tf = self.tvFails[id] or { n = 0, since = now }
        if now - tf.since > self.d.cfg.PinLockSeconds then tf = { n = 0, since = now } end
        if f.untilT > now or tf.n >= self.d.cfg.PinAttempts * 4 then return result(false, 'Too many attempts. Wait a moment.') end
        local current = ensurePin(self, id)
        if current.guest and current.guest.expires <= now then current.guest = nil end
        if current.pin == pin and not current.guest then
            current.guest = { src = src, expires = now + self.d.cfg.GuestSeconds }
            self.fails[src] = nil
            self.watch[src] = id
            pushAll(self, id)
            return result(true, 'Access granted.', self:status(src, id))
        end
        f.n = f.n + 1
        if f.n >= self.d.cfg.PinAttempts then f.n = 0; f.untilT = now + self.d.cfg.PinLockSeconds end
        self.fails[src] = f
        tf.n = tf.n + 1; self.tvFails[id] = tf
        return result(false, 'Wrong PIN.')
    elseif action == 'regen' then
        if not (manager and st.locked) then return result(false, 'Only employees can do that.') end
        local p = ensurePin(self, id)
        if p.guest and p.guest.expires > now then return result(false, 'A guest is using this PIN.') end
        self.pins[id] = { pin = newPin(self, p.pin) }
        pushAll(self, id)
        return result(true, 'New PIN created.', self:status(src, id))
    elseif action == 'revoke' then
        if not (manager and st.locked) then return result(false, 'Only employees can do that.') end
        dropPin(self, id)
        pushAll(self, id)
        return result(true, 'Guest access ended.', self:status(src, id))
    elseif action == 'leave' then
        if not st.guest then return result(false, 'Invalid request.') end
        dropPin(self, id)
        pushAll(self, id)
        return result(true, 'Guest access ended.', self:status(src, id))
    end
    return result(false, 'Invalid request.')
end

-- ===== housekeeping =====
---Players with a control screen open: { { src, id } } (they get live playlist / history updates).
function M:watchers()
    local out = {}
    for src, id in pairs(self.watch) do out[#out + 1] = { src = src, id = id } end
    return out
end

---Anything to look after? (the server loop only calls tick() while this is true)
function M:busy()
    if next(self.watch) ~= nil then return true end
    for _, p in pairs(self.pins) do if p.guest then return true end end
    return false
end

---Once a second: guests run out (a new PIN appears), and a changed job/duty/admin right reaches open Settings screens.
function M:tick()
    local now = self.d.now()
    local expired = {}
    for id, p in pairs(self.pins) do
        if p.guest and p.guest.expires <= now then expired[#expired + 1] = id end
    end
    for _, id in ipairs(expired) do
        self.pins[id] = nil
        pushAll(self, id)
    end
    local watching = {}
    for src, id in pairs(self.watch) do watching[#watching + 1] = { src, id } end
    for _, w in ipairs(watching) do
        local src, id = w[1], w[2]
        local p = self.d.player(src)
        local bucket = TVCore.parseTvId(id)
        if not p or p.bucket ~= bucket or not TVCore.near(id, p.x, p.y, p.z, self.d.cfg.ControlRange + 4) then
            self.watch[src] = nil; self.sig[src] = nil          -- walked away / changed bucket
        else
            pushTo(self, src, id, false)
        end
    end
end

---A player left the server.
function M:drop(src)
    self.watch[src] = nil; self.sig[src] = nil; self.rate[src] = nil; self.fails[src] = nil
    local ended = {}
    for id, p in pairs(self.pins) do
        if p.guest and p.guest.src == src then ended[#ended + 1] = id end
    end
    for _, id in ipairs(ended) do self.pins[id] = nil; pushAll(self, id) end
end

return M
