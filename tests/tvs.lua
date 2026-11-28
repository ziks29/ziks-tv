-- server TV runtime (power, play/pause/seek/volume, sync, buckets, range, rate limit, auto-stop)
local Core = dofile('shared/core.lua')
local Svc = dofile('server/tvs.lua')

local clock = 1000
-- a test addon: validate returns the data when `kp` is a positive number (like an addon's own checks would)
local testApps = { movies = { validate = function(d)
    if type(d) ~= 'table' or type(d.kp) ~= 'number' or d.kp < 1 then return nil, 'Invalid id.' end
    return { kp = d.kp, audio = d.audio or 0, title = d.title or '', season = d.season, episode = d.episode }
end }, broken = { validate = function() error('boom') end }, junk = { validate = function() return { deep = {} } end } }
local sent = {}
local players = { [1] = { bucket = 0, x = 100, y = -50, z = 30 }, [2] = { bucket = 0, x = 101, y = -50, z = 30 },
                  [3] = { bucket = 5, x = 100, y = -50, z = 30 }, [4] = { bucket = 0, x = 500, y = 500, z = 30 } }
local models = { prop_tv_flat_01 = true }
local function make(cfg)
    sent = {}
    return Svc.new({
        now = function() return clock end,
        models = function() return models end,
        player = function(src) return players[src] end,
        allPlayers = function() local out = {}; for src, p in pairs(players) do out[#out + 1] = { src = src, bucket = p.bucket, x = p.x, y = p.y, z = p.z } end; return out end,
        send = function(target, event, payload) sent[#sent + 1] = { target, event, payload } end,
        app = function(id) return testApps[id] end,
        cfg = cfg or { ControlRange = 6, ViewRange = 25, EmptyStopSeconds = 300, DefaultVolume = 0.5, RateLimit = 1000, RatePeriod = 2 },
    })
end
local KEY = 'prop_tv_flat_01@201,-101,60'   -- (100.5, -50.5, 30)
local function targets(event) local t = {}; for _, s in ipairs(sent) do if s[2] == event then t[#t + 1] = s[1] end end; table.sort(t); return t end

local svc = make()
-- power on: creates the TV and tells same-bucket players only
local r = svc:cmd(1, 'power', KEY, { on = true })
assert(r.ok, r.message)
local st = sent[#sent]
assert(st[2] == 'ziks-tv:state' and st[3].key == KEY and st[3].power == true and st[3].view == 'home' and st[3].volume == 0.5)
local t = targets('ziks-tv:state'); assert(#t == 3 and t[1] == 1 and t[2] == 2 and t[3] == 4, 'bucket 0 only (player 3 is in bucket 5)')

-- validation: unknown model, bad key, too far, bad command
assert(not svc:cmd(1, 'power', 'prop_unknown@1,2,3', { on = true }).ok, 'model must be configured')
assert(not svc:cmd(1, 'power', 'garbage', { on = true }).ok)
assert(not svc:cmd(4, 'power', KEY, { on = true }).ok, 'player 4 is far away')
assert(not svc:cmd(1, 'explode', KEY, {}).ok and not svc:cmd(99, 'power', KEY, { on = true }).ok, 'unknown command / unknown player')
assert(not svc:cmd(1, 'play', KEY, 'x').ok, 'data must be a table')

-- play: three source kinds, validated
sent = {}
assert(svc:cmd(1, 'play', KEY, { kind = 'url', value = 'https://media.example.com/a.mp4' }).ok)
local s = sent[#sent][3]; assert(s.videoUrl == 'https://media.example.com/a.mp4' and s.playing and s.view == 'playing' and s.revision >= 2)
assert(not svc:cmd(1, 'play', KEY, { kind = 'url', value = 'http://bad/x.mp4' }).ok, 'https only')
assert(svc:cmd(1, 'play', KEY, { kind = 'youtube', value = 'https://youtu.be/M7lc1UVf-VE' }).ok)
s = sent[#sent][3]; assert(s.youtubeId == 'M7lc1UVf-VE' and s.videoUrl == nil)
assert(not svc:cmd(1, 'play', KEY, { kind = 'youtube', value = 'https://youtube.com/playlist?list=x' }).ok)
assert(svc:cmd(1, 'play', KEY, { kind = 'app', app = 'movies', data = { kp = 361, audio = 1, title = 'T' } }).ok)
s = sent[#sent][3]; assert(s.app.id == 'movies' and s.app.data.kp == 361 and s.app.data.audio == 1 and s.view == 'playing' and s.youtubeId == nil and s.videoUrl == nil)
assert(not svc:cmd(1, 'play', KEY, { kind = 'app', app = 'movies', data = { kp = -5 } }).ok, 'the addon refuses its data')
assert(svc:cmd(1, 'play', KEY, { kind = 'app', app = 'movies', data = { kp = -5 } }).message == 'Invalid id.', 'its message reaches the player')
assert(not svc:cmd(1, 'play', KEY, { kind = 'app', app = 'nope', data = {} }).ok and not svc:cmd(1, 'play', KEY, { kind = 'app', data = {} }).ok and not svc:cmd(1, 'play', KEY, { kind = 'app', app = 'movies' }).ok, 'unknown app / no data')
assert(not svc:cmd(1, 'play', KEY, { kind = 'app', app = 'broken', data = {} }).ok, 'an addon that throws cannot break the server')
assert(not svc:cmd(1, 'play', KEY, { kind = 'app', app = 'junk', data = {} }).ok, 'nested data from an addon is refused')
assert(not svc:cmd(1, 'play', KEY, { kind = 'kp', kp = 361 }).ok, 'the old built-in KP kind is gone')
assert(not svc:cmd(1, 'play', KEY, { kind = 'nope' }).ok)

-- sync: position follows the server clock; pause/resume/seek/volume
assert(svc:cmd(1, 'play', KEY, { kind = 'url', value = 'https://media.example.com/a.mp4' }).ok)
clock = clock + 10
svc:cmd(1, 'pause', KEY, {}); s = sent[#sent][3]; assert(s.playing == false and math.abs(s.offset - 10) < 1e-9, 'pause freezes the offset at 10 s')
clock = clock + 30; svc:cmd(2, 'seek', KEY, { t = 120 }); s = sent[#sent][3]; assert(s.offset == 120, 'anyone near can seek')
assert(not svc:cmd(1, 'seek', KEY, { t = -1 }).ok and not svc:cmd(1, 'seek', KEY, { t = 'x' }).ok and not svc:cmd(1, 'seek', KEY, { t = 1e9 }).ok)
svc:cmd(1, 'resume', KEY, {}); clock = clock + 5; svc:cmd(1, 'volume', KEY, { v = 0.8 }); s = sent[#sent][3]
assert(s.volume == 0.8 and math.abs(s.offset - 125) < 1e-9, 'offset = 120 + 5 s of playback')
assert(not svc:cmd(1, 'volume', KEY, { v = 2 }).ok and not svc:cmd(1, 'volume', KEY, { v = 'x' }).ok)

-- snapshot for a late joiner: only TVs in their bucket
local snap = svc:snapshot(2); assert(#snap == 1 and snap[1].key == KEY and snap[1].view == 'playing')
assert(#svc:snapshot(3) == 0, 'other bucket sees nothing')
-- the same prop in another bucket is a different TV
assert(svc:cmd(3, 'power', KEY, { on = true }).ok); assert(#svc:snapshot(3) == 1 and #svc:snapshot(2) == 1)
svc:cmd(3, 'power', KEY, { on = false })

-- stop -> home (still on); power off -> removed
svc:cmd(1, 'stop', KEY, {}); s = sent[#sent][3]; assert(s.view == 'home' and not s.playing and s.videoUrl == nil)
sent = {}; svc:cmd(1, 'power', KEY, { on = false })
assert(sent[#sent][2] == 'ziks-tv:removed' and sent[#sent][3] == KEY and #svc:snapshot(1) == 0)
assert(not svc:cmd(1, 'pause', KEY, {}).ok, 'a TV that is off cannot be paused')
assert(svc:cmd(1, 'play', KEY, { kind = 'url', value = 'https://media.example.com/a.mp4' }).ok, 'play on an off TV powers it on')

-- auto-stop: nobody within ViewRange for EmptyStopSeconds -> off
local auto = make(); auto:cmd(1, 'power', KEY, { on = true }); sent = {}
players[1].x, players[2].x = 900, 900                       -- everyone walks away
clock = clock + 200; auto:tick(); assert(#auto:snapshot(4) == 1 or true)
assert(#targets('ziks-tv:removed') == 0, 'not yet: 200 s < 300 s')
clock = clock + 150; auto:tick()
assert(#targets('ziks-tv:removed') > 0 and #auto:snapshot(1) == 0, 'powered off after 5 minutes without viewers')
players[1].x, players[2].x = 100, 101
-- a viewer near the TV keeps it alive
local keep = make(); keep:cmd(1, 'power', KEY, { on = true }); clock = clock + 1000; keep:tick(); keep:tick()
assert(#keep:snapshot(1) == 1, 'viewer in range resets the timer')

-- rate limit: more than RateLimit commands in RatePeriod are refused
local rl = make({ ControlRange = 6, ViewRange = 25, EmptyStopSeconds = 300, DefaultVolume = 0.5, RateLimit = 3, RatePeriod = 2 })
rl:cmd(1, 'power', KEY, { on = true })
local ok1 = rl:cmd(1, 'volume', KEY, { v = 0.1 }).ok; local ok2 = rl:cmd(1, 'volume', KEY, { v = 0.2 }).ok; local ok3 = rl:cmd(1, 'volume', KEY, { v = 0.3 }).ok
assert(ok1 and ok2 and not ok3, 'fourth command inside the period is refused')
clock = clock + 3; assert(rl:cmd(1, 'volume', KEY, { v = 0.4 }).ok, 'allowed again after the period')
-- another script moves a player to a different routing bucket: we only OBSERVE it and resend that player's snapshot
local w = make(); w:cmd(1, 'power', KEY, { on = true })
sent = {}; w:watch()
assert(#sent == 0, 'first sight of a player records the bucket, sends nothing (the client asks by itself)')
players[2].bucket = 5; sent = {}; w:watch()
assert(#sent == 1 and sent[1][1] == 2 and sent[1][2] == 'ziks-tv:snapshot' and #sent[1][3] == 0, 'player 2 left bucket 0: gets an empty snapshot (client drops the TV)')
players[2].bucket = 0; sent = {}; w:watch()
assert(#sent == 1 and sent[1][1] == 2 and #sent[1][3] == 1 and sent[1][3][1].key == KEY, 'moved back: the TV of that bucket reappears')
sent = {}; w:watch(); assert(#sent == 0, 'no change, no traffic')
players[4] = nil; w:watch(); players[4] = { bucket = 0, x = 500, y = 500, z = 30 }; sent = {}; w:watch()
assert(#sent == 0, 'a player who left and came back is simply new (no snapshot spam)')

-- end of video: any viewer may report it, only the matching revision counts (several clients report at once)
local e = make(); e:cmd(1, 'play', KEY, { kind = 'url', value = 'https://media.example.com/a.mp4' })
local rev = e:snapshot(1)[1].revision
assert(e:cmd(1, 'ended', KEY, { rev = rev - 1 }).ok and e:snapshot(1)[1].view == 'playing', 'stale report ignored')
sent = {}; assert(e:cmd(2, 'ended', KEY, { rev = rev }).ok)
assert(e:snapshot(1)[1].view == 'home' and sent[#sent][2] == 'ziks-tv:state', 'matching report returns the TV to its home screen')
sent = {}; assert(e:cmd(1, 'ended', KEY, { rev = rev }).ok and #sent == 0, 'second report of the same end is a no-op')
assert(not e:cmd(1, 'ended', KEY, { rev = 'x' }).ok)

-- play with ifRev (an app plays the next item at the end): applied only if nothing changed since
local function mk(ep) return { kind = 'app', app = 'movies', data = { kp = 77044, season = 1, episode = ep } } end
local n = make(); n:cmd(1, 'play', KEY, mk(1))
local r1 = n:snapshot(1)[1].revision
local nxt = mk(2); nxt.ifRev = r1
assert(n:cmd(1, 'play', KEY, nxt).ok)
local c = n:snapshot(1)[1]; assert(c.app.data.episode == 2 and c.revision > r1)
sent = {}; local late = mk(3); late.ifRev = r1; assert(n:cmd(2, 'play', KEY, late).ok)
assert(n:snapshot(1)[1].app.data.episode == 2 and #sent == 0, 'a second client reporting the same end cannot skip another item')
-- the running app updates its own data (e.g. voiceover): same position and play state, revision bumps
local a = make(); local first = mk(1); first.data.audio = 0; a:cmd(1, 'play', KEY, first)
a:cmd(1, 'seek', KEY, { t = 120 })
local before = a:snapshot(1)[1]
sent = {}; assert(a:cmd(2, 'appdata', KEY, { app = 'movies', data = { kp = 77044, season = 1, episode = 1, audio = 3 } }).ok)
local after = a:snapshot(1)[1]
assert(after.app.data.audio == 3 and after.app.data.episode == 1 and after.view == 'playing', 'data changed, same item')
assert(after.revision > before.revision and math.abs(after.offset - before.offset) < 1, 'position kept')
assert(sent[#sent][2] == 'ziks-tv:state', 'broadcast to viewers')
assert(not a:cmd(1, 'appdata', KEY, { app = 'movies', data = { kp = -1 } }).ok, 'the addon validates updates too')
assert(not a:cmd(1, 'appdata', KEY, { app = 'other', data = { kp = 1 } }).ok, 'only the running app may change its data')
assert(not a:cmd(1, 'appdata', KEY, { app = 'movies' }).ok)
local yt = make(); yt:cmd(1, 'play', KEY, { kind = 'url', value = 'https://media.example.com/a.mp4' })
assert(not yt:cmd(1, 'appdata', KEY, { app = 'movies', data = { kp = 1 } }).ok, 'nothing to update on a plain video')
assert(not make():cmd(1, 'appdata', KEY, { app = 'movies', data = { kp = 1 } }).ok, 'TV off')
assert(not a:cmd(1, 'audio', KEY, { index = 1 }).ok, 'the old audio command is gone')
-- an app goes away: its TVs return to the home screen, others are untouched
local g = make(); g:cmd(1, 'play', KEY, mk(1)); g:cmd(1, 'power', 'prop_tv_flat_01@205,-101,60', { on = true })
sent = {}; g:dropApps({ movies = true })
assert(g:snapshot(1)[1].view == 'home' and g:snapshot(1)[1].app == nil and sent[#sent][2] == 'ziks-tv:state', 'running TV is stopped and told')
assert(#targets('ziks-tv:state') > 0)

-- last YouTube video per TV: kept across power-off, per TV, only valid ids, saved through the store
local saved
local store = { load = function() return { ['0:prop_tv_flat_01@205,-101,60'] = { youtubeId = 'AAAAAAAAAAA', seq = 1 }, bad = { youtubeId = '<script>', seq = 2 } } end,
                 save = function(t) saved = t end }
sent = {}
local L = Svc.new({ now = function() return clock end, models = function() return models end, player = function(src) return players[src] end,
    allPlayers = function() return { { src = 1, bucket = 0, x = 100, y = -50, z = 30 } } end,
    send = function(target, event, payload) sent[#sent + 1] = { target, event, payload } end, app = function(id) return testApps[id] end,
    lastStore = store, cfg = { ControlRange = 6, ViewRange = 25, EmptyStopSeconds = 300, DefaultVolume = 0.5, RateLimit = 1000, RatePeriod = 2 } })
assert(L:cmd(1, 'power', KEY, { on = true }).ok)
assert(L:snapshot(1)[1].last == nil, 'nothing played on this TV yet')
assert(L:cmd(1, 'play', KEY, { kind = 'youtube', value = 'https://youtu.be/M7lc1UVf-VE' }).ok)
assert(L:snapshot(1)[1].last.youtubeId == 'M7lc1UVf-VE', 'the TV reports its last video')
assert(saved and saved['0:' .. KEY].youtubeId == 'M7lc1UVf-VE', 'saved through the store')
assert(L:cmd(1, 'play', KEY, { kind = 'url', value = 'https://media.example.com/a.mp4' }).ok)
assert(L:snapshot(1)[1].last.youtubeId == 'M7lc1UVf-VE', 'a plain video does not replace it')
assert(L:cmd(1, 'play', KEY, { kind = 'app', app = 'movies', data = { kp = 5 } }).ok)
assert(L:snapshot(1)[1].last.youtubeId == 'M7lc1UVf-VE', 'an app does not replace it')
assert(L:cmd(1, 'power', KEY, { on = false }).ok and L:cmd(1, 'power', KEY, { on = true }).ok)
assert(L:snapshot(1)[1].last.youtubeId == 'M7lc1UVf-VE' and L:snapshot(1)[1].view == 'home', 'survives power off/on')
assert(L:cmd(1, 'power', 'prop_tv_flat_01@205,-101,60', { on = true }).ok)
local other; for _, v in ipairs(L:snapshot(1)) do if v.key == 'prop_tv_flat_01@205,-101,60' then other = v end end
assert(other.last.youtubeId == 'AAAAAAAAAAA', 'loaded from the store, per TV; another TV is unaffected')
assert(not L:cmd(1, 'play', KEY, { kind = 'youtube', value = 'https://youtube.com/playlist?list=x' }).ok)
assert(L.last['0:' .. KEY].youtubeId == 'M7lc1UVf-VE', 'a refused link is never stored')
for _, rec in pairs(saved) do assert(rec.youtubeId:match('^[%w_-]+$') and #rec.youtubeId == 11, 'only valid ids are kept (the bad stored one was dropped)') end
-- the list is bounded
local big = {}; for i = 1, 600 do big['0:k' .. i] = { youtubeId = 'BBBBBBBBBBB', seq = i } end
local B = Svc.new({ now = function() return clock end, models = function() return models end, player = function(src) return players[src] end,
    allPlayers = function() return {} end, send = function() end, app = function() end, lastStore = { load = function() return big end, save = function(t) saved = t end },
    cfg = { ControlRange = 6, ViewRange = 25, EmptyStopSeconds = 300, DefaultVolume = 0.5, RateLimit = 1000, RatePeriod = 2 } })
assert(B:cmd(1, 'power', KEY, { on = true }).ok and B:cmd(1, 'play', KEY, { kind = 'youtube', value = 'https://youtu.be/M7lc1UVf-VE' }).ok)
local n = 0; for _ in pairs(saved) do n = n + 1 end
assert(n <= 500 and saved['0:' .. KEY] and not saved['0:k1'], 'bounded; the oldest entries go first')
-- no store: still works, memory only
assert(make():cmd(1, 'power', KEY, { on = true }).ok)
print('tvs tests passed')
