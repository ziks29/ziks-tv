-- per-TV access policy, guest PIN, privacy and enforcement (fake players; this is NOT a real FiveM run)
dofile('shared/core.lua')
dofile('server/access.lua')
dofile('server/tvs.lua')

local clock, saved, failSave = 100, {}, false
local players = { [1] = { bucket = 0, x = 0, y = 0, z = 0 }, [2] = { bucket = 0, x = 0, y = 0, z = 0 }, [3] = { bucket = 8, x = 0, y = 0, z = 0 },
    [4] = { bucket = 0, x = 0, y = 0, z = 0 }, [5] = { bucket = 0, x = 0, y = 0, z = 0 } }
local roles = { [4] = { name = 'police', grade = 2, onduty = true } }
local jobs = { police = { label = 'Police', grades = { [0] = { name = 'Recruit' }, [2] = { name = 'Officer' } } },
    ambulance = { label = 'EMS', grades = { ['0'] = { name = 'Medic' } } } }
local pins, sent = { 739, 1234, 42, 42, 7 }, {}
local function random() return table.remove(pins, 1) or 5555 end
local function deps()
    return { now = function() return clock end, player = function(s) return players[s] end,
        models = function() return { prop_tv = true } end, isAdmin = function(s) return s == 1 end,
        jobs = function() return jobs end, job = function(s) return roles[s] end, random = random,
        send = function(src, payload) sent[#sent + 1] = { src = src, payload = payload } end,
        cfg = { ControlRange = 6.0, GuestSeconds = 300, PinAttempts = 5, PinLockSeconds = 60, RateLimit = 100, RatePeriod = 3 },
        store = { load = function() return saved end, save = function(t) if failSave then return false end; saved = t; return true end } }
end
local a = TVAccess.new(deps())
local KEY, OTHER = 'prop_tv@0,0,0', 'prop_tv@2,0,0'
local function req(src, action, data, key) return a:request(src, action, key or KEY, data or {}) end
local function lockToJobs() return req(1, 'save', { mode = 'jobs', jobs = { police = 1 }, onDuty = false }) end

-- ---- a TV nobody locked is public: no secrets, no policy in a normal player's answer
local r = req(2, 'status'); assert(r.ok and r.access.allowed and not r.access.locked and not r.access.pin and not r.access.policy and not r.access.jobs and not r.access.settings)
assert(a:allowedId(2, TVCore.tvId(0, 'prop_tv', 0, 0, 0)), 'public TV: everyone may control')

-- ---- only an admin may read or write the policy
assert(req(2, 'save', { mode = 'admins', jobs = {}, onDuty = false }).message == 'Admin only.')
assert(req(1, 'status').access.policy.mode == 'public' and #req(1, 'status').access.jobs == 2 and req(1, 'status').access.jobsAvailable, 'admin sees the policy and the job list')
assert(not req(2, 'status').access.jobs, 'job list is admin-only')

-- ---- bad policies are refused and nothing is saved
for _, bad in ipairs({ { mode = 'x', jobs = {}, onDuty = false }, { mode = 'jobs', jobs = {}, onDuty = false }, { mode = 'jobs', jobs = { police = 1 } },
    { mode = 'jobs', jobs = { ghost = 0 }, onDuty = false }, { mode = 'jobs', jobs = { police = -1 }, onDuty = false }, { mode = 'jobs', jobs = { police = 1.5 }, onDuty = false },
    { mode = 'jobs', jobs = { ['bad name'] = 0 }, onDuty = false }, { mode = 'admins', jobs = 'x', onDuty = false } }) do
    assert(not req(1, 'save', bad).ok, 'refused: ' .. tostring(bad.mode))
end
assert(next(saved) == nil, 'nothing saved by bad policies')
failSave = true; assert(req(1, 'save', { mode = 'admins', jobs = {}, onDuty = false }).message == 'Could not save TV access settings.'); failSave = false
assert(req(2, 'status').access.allowed, 'a failed save changes nothing')

-- ---- lock to a job: admin saves, only that physical TV changes
assert(lockToJobs().ok)
assert(saved[TVCore.tvId(0, 'prop_tv', 0, 0, 0)].mode == 'jobs', 'persisted per bucket-qualified id')
assert(not req(2, 'status').access.allowed and req(2, 'status').access.locked and not req(2, 'status').access.pin and not req(2, 'status').access.settings, 'ordinary player: locked, no PIN, no settings')
assert(req(4, 'status').access.allowed and req(4, 'status').access.employee and req(4, 'status').access.pin == '0739', 'employee sees the PIN (leading zero kept)')
assert(req(1, 'status').access.allowed and req(1, 'status').access.pin == '0739', 'admin sees the same PIN')
assert(req(3, 'status').access.allowed, 'other routing bucket: separate TV, public')
assert(req(2, 'status', {}, OTHER).access.allowed, 'other physical TV: public')
assert(not req(2, 'status', {}, 'unknown@0,0,0').ok, 'not a TV')
players[2].x = 90; assert(not req(2, 'status').ok and req(2, 'status').message == 'Too far from the TV.'); players[2].x = 0

-- ---- employee rules: grade, duty, other job
roles[4] = { name = 'police', grade = 0, onduty = true }; assert(not req(4, 'status').access.allowed, 'below the minimum grade')
roles[4] = { name = 'ambulance', grade = 5, onduty = true }; assert(not req(4, 'status').access.allowed, 'other job')
roles[4] = { name = 'police', grade = 2, onduty = true }
assert(req(1, 'save', { mode = 'jobs', jobs = { police = 1 }, onDuty = true }).ok)
roles[4].onduty = false; assert(not req(4, 'status').access.allowed, 'off duty while duty is required')
roles[4].onduty = true; assert(req(4, 'status').access.allowed)
assert(req(1, 'save', { mode = 'admins', jobs = {}, onDuty = false }).ok)
assert(not req(4, 'status').access.allowed and req(1, 'status').access.allowed, 'admins only: employees are out')
assert(req(1, 'save', { mode = 'jobs', jobs = { police = 1 }, onDuty = false }).ok)
local pin = req(4, 'status').access.pin; assert(pin:match('^%d%d%d%d$'))

-- ---- guest PIN: wrong, malformed, right; five minutes from redemption; one guest per PIN
assert(req(2, 'redeem', { pin = 12 }).message == 'Invalid PIN.' and req(2, 'redeem', { pin = '12a4' }).message == 'Invalid PIN.' and req(2, 'redeem', {}).message == 'Invalid PIN.')
assert(req(2, 'redeem', { pin = pin == '0000' and '0001' or '0000' }).message == 'Wrong PIN.')
clock = 200
r = req(2, 'redeem', { pin = pin }); assert(r.ok and r.access.allowed and r.access.guest and r.access.remaining == 300 and not r.access.pin and not r.access.policy, 'guest: control for 300 s, still no PIN')
assert(a:allowedId(2, TVCore.tvId(0, 'prop_tv', 0, 0, 0)))
assert(not req(5, 'redeem', { pin = pin }).ok, 'the PIN works for one guest only')
assert(req(4, 'status').access.pinUsed and req(4, 'status').access.pin == pin, 'employee sees the PIN is in use')
assert(req(2, 'status').access.settings and not req(2, 'status').access.pin, 'guest has Settings (leave) but never the PIN')
clock = 499; assert(a:allowedId(2, TVCore.tvId(0, 'prop_tv', 0, 0, 0)) and req(2, 'status').access.remaining == 1)
clock = 500; assert(not a:allowedId(2, TVCore.tvId(0, 'prop_tv', 0, 0, 0)), 'five minutes are over')
sent = {}; a:tick()
local nextPin = req(4, 'status').access.pin; assert(nextPin ~= pin and not req(4, 'status').access.pinUsed, 'a new PIN arrives after the guest expires')
assert(not req(2, 'redeem', { pin = pin }).ok, 'the old PIN is dead')

-- ---- other TV / bucket isolation of a guest
r = req(5, 'redeem', { pin = nextPin }); assert(r.ok)
assert(req(5, 'status', {}, OTHER).access.allowed and a:allowedId(5, TVCore.tvId(8, 'prop_tv', 0, 0, 0)), 'a guest of one TV gains nothing on other TVs')

-- ---- employee: regenerate, revoke; guest: leave
local g = req(4, 'regen'); assert(not g.ok and g.message == 'A guest is using this PIN.')
r = req(4, 'revoke'); assert(r.ok and not r.access.pinUsed and r.access.pin ~= nextPin)
assert(not a:allowedId(5, TVCore.tvId(0, 'prop_tv', 0, 0, 0)), 'revoked guest loses control at once')
local before = req(4, 'status').access.pin
r = req(4, 'regen'); assert(r.ok and r.access.pin ~= before, 'regenerated')
assert(not req(2, 'regen').ok and not req(2, 'revoke').ok and req(2, 'regen').message == 'Only employees can do that.', 'ordinary players cannot')
assert(req(2, 'redeem', { pin = req(4, 'status').access.pin }).ok)
assert(req(2, 'leave').ok and not a:allowedId(2, TVCore.tvId(0, 'prop_tv', 0, 0, 0)), 'guest can leave early')
assert(not req(2, 'leave').ok, 'not a guest any more')

-- ---- wrong guesses are limited (per player, then per TV)
local good = req(4, 'status').access.pin
local wrong = good == '9999' and '9998' or '9999'
for _ = 1, 5 do assert(req(2, 'redeem', { pin = wrong }).message == 'Wrong PIN.') end
assert(req(2, 'redeem', { pin = good }).message == 'Too many attempts. Wait a moment.', 'locked out even with the right PIN')
clock = clock + 61; assert(req(2, 'redeem', { pin = good }).ok, 'allowed again after the pause'); req(2, 'leave')

-- ---- privilege changes reach an open screen (tick) and expiry notifies employee + guest
a:drop(2); sent = {}
req(4, 'status'); sent = {}
roles[4] = { name = 'ambulance', grade = 5, onduty = true }
a:tick(); local lost = sent[#sent]; assert(lost and lost.src == 4 and lost.payload.access.allowed == false and not lost.payload.access.pin, 'lost the job: screen is told, PIN gone')
sent = {}; a:tick(); assert(#sent == 0, 'no change, no message')
roles[4] = { name = 'police', grade = 2, onduty = true }; a:tick(); assert(sent[#sent].payload.access.pin, 'job back: PIN back')
players[4].x = 90; sent = {}; a:tick(); assert(not a.watch[4], 'a watcher who walked away is dropped')
players[4].x = 0

-- ---- saved policies survive a restart; garbage on disk is ignored; public is not stored
assert(req(1, 'save', { mode = 'jobs', jobs = { police = 1 }, onDuty = true }).ok)
local reload = TVAccess.new(setmetatable({ store = { load = function() return { [TVCore.tvId(0, 'prop_tv', 0, 0, 0)] = { mode = 'jobs', jobs = { police = 1 }, onDuty = true }, junk = { mode = 'admins' }, ['0:prop_tv@4,0,0'] = { mode = 'bogus' } } end, save = function() return true end } }, { __index = deps() }))
assert(reload:allowedId(4, TVCore.tvId(0, 'prop_tv', 0, 0, 0)) and not reload:allowedId(2, TVCore.tvId(0, 'prop_tv', 0, 0, 0)) and reload:allowedId(2, TVCore.tvId(0, 'prop_tv', 2, 0, 0)))
assert(req(1, 'save', { mode = 'public', jobs = {}, onDuty = false }).ok and next(saved) == nil, 'reset to public removes the policy')
assert(req(2, 'status').access.allowed and not req(2, 'status').access.locked)

-- ---- the TV service enforces it on EVERY restricted command (forged commands included)
do
    local notes = {}
    local access = TVAccess.new(deps())
    local svc = TVService.new({ now = function() return clock end, models = function() return { prop_tv = true } end, player = function(s) return players[s] end,
        allPlayers = function() return {} end, send = function(t, e, p) notes[#notes + 1] = { t, e, p } end, app = function() return nil end,
        authorize = function(src, id) return access:allowedId(src, id) end, cfg = { RateLimit = 1000 } })
    local id = TVCore.tvId(0, 'prop_tv', 0, 0, 0)
    assert(svc:cmd(2, 'power', KEY, { on = true }).ok, 'public: anyone powers it on')
    assert(access:request(1, 'save', KEY, { mode = 'jobs', jobs = { police = 1 }, onDuty = false }).ok)
    for _, c in ipairs({ { 'power', { on = false } }, { 'power', { on = true } }, { 'play', { kind = 'url', value = 'https://example.com/a.mp4' } }, { 'pause', {} }, { 'resume', {} },
        { 'seek', { t = 5 } }, { 'volume', { v = 0.2 } }, { 'stop', {} }, { 'appdata', { app = 'x', data = {} } }, { 'play', { kind = 'url', value = 'https://example.com/a.mp4', ifRev = 1 } } }) do
        local res = svc:cmd(2, c[1], KEY, c[2]); assert(not res.ok and res.message == 'This TV is locked.', 'forged ' .. c[1] .. ' refused')
    end
    assert(svc.tvs[id] ~= nil, 'the locked TV is untouched (still on)')
    assert(svc:cmd(2, 'ended', KEY, { rev = 99 }).ok, 'a viewer may still report the end of a video')
    assert(svc:cmd(4, 'play', KEY, { kind = 'url', value = 'https://example.com/a.mp4' }).ok, 'employee controls it')
    assert(svc:cmd(1, 'volume', KEY, { v = 0.3 }).ok, 'admin controls it')
    assert(svc:cmd(3, 'power', KEY, { on = true }).ok, 'another bucket is another (public) TV')
    local gpin = access:request(4, 'status', KEY, {}).access.pin
    assert(access:request(2, 'redeem', KEY, { pin = gpin }).ok and svc:cmd(2, 'pause', KEY, {}).ok, 'guest controls it with the PIN')
    clock = clock + 301; assert(not svc:cmd(2, 'resume', KEY, {}).ok, 'guest control is over after five minutes')
    for _, n in ipairs(notes) do assert(type(n[3]) ~= 'table' or (n[3].pin == nil and n[3].policy == nil and n[3].access == nil), 'no access data in broadcast TV state') end
end

-- ---- per-TV draw distance: admin-only, bounded, per physical TV, survives a restart, reaches the TV state
do
    local b = TVAccess.new(deps()); local id = TVCore.tvId(0, 'prop_tv', 0, 0, 0)
    local function rq(src, data, k) return b:request(src, 'save', k or KEY, data) end
    assert(not rq(2, { mode = 'public', jobs = {}, onDuty = false, range = 30 }).ok, 'only admins')
    for _, bad in ipairs({ 2, 61, 12.5, -5, '30', true, 0 }) do assert(not rq(1, { mode = 'public', jobs = {}, onDuty = false, range = bad }).ok, 'refused: ' .. tostring(bad)) end
    local changed = {}; b.d.changed = function(i) changed[#changed + 1] = i end
    assert(rq(1, { mode = 'public', jobs = {}, onDuty = false, range = 30 }).ok)
    assert(b:rangeOf(id) == 30 and b:rangeOf(TVCore.tvId(0, 'prop_tv', 2, 0, 0)) == nil, 'only that physical TV')
    assert(b:rangeOf(TVCore.tvId(8, 'prop_tv', 0, 0, 0)) == nil, 'other bucket untouched')
    assert(changed[1] == id, 'the TV service is told')
    assert(b:status(2, id).allowed and not b:status(2, id).locked, 'a distance alone does not lock the TV')
    local st = b:status(1, id); assert(st.policy.range == 30 and st.defaultRange == 12 and st.rangeLimits[2] == 60)
    assert(b:status(2, id).policy == nil, 'players do not get the policy')
    assert(next(saved) ~= nil and saved[id].range == 30, 'persisted although the TV stays public')
    local again = TVAccess.new(setmetatable({ store = { load = function() return saved end, save = function() return true end } }, { __index = deps() }))
    assert(again:rangeOf(id) == 30, 'survives a restart')
    assert(rq(1, { mode = 'public', jobs = {}, onDuty = false }).ok and b:rangeOf(id) == nil and next(saved) == nil, 'default again: record gone')
    -- the service puts it into the public TV state and updates a running TV
    local notes = {}; local rng = 25
    local svc = TVService.new({ now = function() return clock end, models = function() return { prop_tv = true } end, player = function(s) return players[s] end,
        allPlayers = function() return { { src = 2, bucket = 0, x = 0, y = 0, z = 0 } } end, send = function(t, e, p) notes[#notes + 1] = p end, app = function() return nil end,
        rangeOf = function() return rng end, cfg = { RateLimit = 1000 } })
    assert(svc:cmd(2, 'power', KEY, { on = true }).ok and notes[#notes].range == 25, 'range is in the TV state')
    rng = 40; svc:refresh(id); assert(notes[#notes].range == 40 and svc:snapshot(2)[1].range == 40, 'a running TV is updated at once')
end

-- ---- per-TV volume radius: admin-only, bounded, saved with the policy, in the TV state, independent of the draw distance
do
    local b = TVAccess.new(deps()); local id = TVCore.tvId(0, 'prop_tv', 0, 0, 0)
    local function rq(src, data) return b:request(src, 'save', KEY, data) end
    assert(not rq(2, { mode = 'public', jobs = {}, onDuty = false, hear = 20 }).ok, 'only admins')
    for _, bad in ipairs({ 1, 61, 7.5, -3, '20', true, 0 }) do assert(not rq(1, { mode = 'public', jobs = {}, onDuty = false, hear = bad }).ok, 'refused: ' .. tostring(bad)) end
    assert(rq(1, { mode = 'public', jobs = {}, onDuty = false, hear = 20 }).ok and b:hearOf(id) == 20 and b:rangeOf(id) == nil, 'radius without a draw distance')
    assert(b:hearOf(TVCore.tvId(0, 'prop_tv', 2, 0, 0)) == nil, 'only that physical TV')
    assert(b:status(2, id).allowed and not b:status(2, id).locked, 'a radius alone does not lock the TV')
    local st = b:status(1, id); assert(st.policy.hear == 20 and st.defaultHear == 15 and st.hearLimits[1] == 2 and st.hearLimits[2] == 60)
    assert(saved[id].hear == 20, 'persisted although the TV stays public')
    assert(TVAccess.new(setmetatable({ store = { load = function() return saved end, save = function() return true end } }, { __index = deps() })):hearOf(id) == 20, 'survives a restart')
    assert(rq(1, { mode = 'jobs', jobs = { police = 1 }, onDuty = false, range = 30, hear = 9 }).ok and b:hearOf(id) == 9 and b:rangeOf(id) == 30)
    assert(rq(1, { mode = 'jobs', jobs = { police = 1 }, onDuty = false, range = 30 }).ok and b:hearOf(id) == nil, 'default again')
    assert(rq(1, { mode = 'public', jobs = {}, onDuty = false }).ok and next(saved) == nil, 'everything default: record gone')
    local bad = TVAccess.new(setmetatable({ store = { load = function() return { [id] = { mode = 'public', jobs = {}, onDuty = false, hear = 999 } } end, save = function() return true end } }, { __index = deps() }))
    assert(bad:hearOf(id) == nil, 'a bad value in storage is ignored')
    -- the service carries it in the public TV state and updates a running TV
    local notes = {}; local hear = 11
    local svc = TVService.new({ now = function() return clock end, models = function() return { prop_tv = true } end, player = function(s) return players[s] end,
        allPlayers = function() return { { src = 2, bucket = 0, x = 0, y = 0, z = 0 } } end, send = function(t, e, p) notes[#notes + 1] = p end, app = function() return nil end,
        hearOf = function() return hear end, cfg = { RateLimit = 1000 } })
    assert(svc:cmd(2, 'power', KEY, { on = true }).ok and notes[#notes].hear == 11, 'radius is in the TV state')
    hear = 25; svc:refresh(id); assert(notes[#notes].hear == 25 and svc:snapshot(2)[1].hear == 25, 'a running TV is updated at once')
end

-- ---- the shared TV state never carries anything private
do
    local src = assert(io.open('server/tvs.lua')):read('*a')
    local ser = src:match('local function serial.-\nend\n')
    assert(ser and not ser:find('pin', 1, true) and not ser:find('policy', 1, true) and not ser:find('access', 1, true), 'serial() carries no access data')
end
print('access tests passed')
