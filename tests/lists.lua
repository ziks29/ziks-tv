-- playlists + history: pure list logic and the TV service commands (fake players; NOT a real FiveM run)
dofile('shared/core.lua')
dofile('server/lists.lua')
dofile('server/tvs.lua')

local clock, saved, titles = 100, nil, {}
local function newLists(onTitle)
    return TVLists.new({ store = { load = function() return saved or {} end, save = function(t) saved = t; return true end },
        title = function(url, cb) titles[#titles + 1] = { url, cb } end, onTitle = onTitle })
end
local ID = TVCore.tvId(0, 'prop_tv', 0, 0, 0)
local YT1, YT2 = 'https://youtu.be/dQw4w9WgXcQ', 'https://youtu.be/aaaaaaaaaaa'

-- ---- links: youtube normalised, direct https kept, everything else refused
do
    local e = TVLists.entryFromLink('https://www.youtube.com/watch?v=dQw4w9WgXcQ&t=5'); assert(e.kind == 'youtube' and e.value == YT1 and e.yt == 'dQw4w9WgXcQ')
    assert(TVLists.entryFromLink('https://cdn.example.com/a.mp4').kind == 'url')
    for _, bad in ipairs({ 'http://example.com/a.mp4', 'javascript:alert(1)', 'https://localhost/a.mp4', 'https://127.0.0.1/a.mp4', 5, '' }) do assert(not TVLists.entryFromLink(bad), 'refused ' .. tostring(bad)) end
end

-- ---- playlist: add / limit / remove / repeat / persistence
do
    local L = newLists()
    for i = 1, TVLists.MAX_QUEUE do assert(L:add(ID, { kind = 'url', value = 'https://example.com/' .. i .. '.mp4' }) == i) end
    local n, why = L:add(ID, { kind = 'url', value = 'https://example.com/x.mp4' }); assert(not n and why == 'The playlist is full.')
    assert(L:remove(ID, 1) and #L:queue(ID).items == TVLists.MAX_QUEUE - 1 and not L:remove(ID, 99) and not L:remove(ID, 0) and not L:remove(ID, 1.5) and not L:remove(ID, 'x'))
    local function order() local o = {}; for _, e in ipairs(L:queue(ID).items) do o[#o + 1] = e.value:match('(%d+)%.mp4') end; return table.concat(o, ',') end
    L:clear(ID); for i = 1, 4 do L:add(ID, { kind = 'url', value = 'https://example.com/' .. i .. '.mp4' }) end
    assert(L:move(ID, 1, 3) and order() == '2,3,1,4' and L:move(ID, 4, 1) and order() == '4,2,3,1' and not L:move(ID, 2, 2) and not L:move(ID, 0, 1) and not L:move(ID, 1, 5) and not L:move(ID, 1.5, 2) and not L:move(ID, 'a', 2), 'move + bad arguments')
    L:clear(ID); assert(#L:queue(ID).items == 0)
    L:add(ID, TVLists.entryFromLink(YT1)); L:add(ID, TVLists.entryFromLink(YT2)); L:setRepeat(ID, true)
    assert(L:nextIndex(ID, 1) == 2 and L:nextIndex(ID, 2) == 1, 'repeat wraps'); L:setRepeat(ID, false); assert(L:nextIndex(ID, 2) == nil, 'no repeat: the end')
    L:setRepeat(ID, true)
    local again = newLists(); local q = again:queue(ID)
    assert(#q.items == 2 and q.items[1].value == YT1 and q.repeatOn == true, 'the playlist survives a restart')
    saved = { queues = { [ID] = { items = { { kind = 'url', value = 'http://bad.example/a.mp4' }, { kind = 'app', app = 'x', data = {} }, 'junk', { kind = 'url', value = 'https://ok.example.com/a.mp4' } } }, ['junk id'] = { items = {} } } }
    assert(#newLists():queue(ID).items == 1, 'bad entries on disk are dropped (http, app, junk)')
end

-- ---- history: newest first, one entry per link / per film, max 10, per app
do
    saved = nil; local L = newLists()
    for i = 1, 12 do L:remember(ID, { kind = 'url', value = 'https://example.com/' .. i .. '.mp4' }) end
    L:remember(ID, { kind = 'url', value = 'https://example.com/5.mp4' })
    local h = L:snapshot(ID).history.link
    assert(#h == 10 and h[1].value == 'https://example.com/5.mp4' and h[2].value == 'https://example.com/12.mp4', 'max 10, newest first, repeats move to the front')
    local seen = {}; for _, e in ipairs(h) do assert(not seen[e.value], 'no duplicates'); seen[e.value] = true end
    L:remember(ID, { kind = 'app', app = 'movies', data = { kp = 7, season = 1, episode = 1, title = 'Show S1E1' } })
    L:remember(ID, { kind = 'app', app = 'movies', data = { kp = 7, season = 1, episode = 2, title = 'Show S1E2' } })
    local m = L:snapshot(ID).history.movies
    assert(#m == 1 and m[1].data.episode == 2 and m[1].title == 'Show S1E2' and #L:snapshot(ID).history.link == 10, 'a series is one entry (latest episode); apps are separate lists')
    assert(newLists():snapshot(ID).history.movies[1].data.kp == 7, 'history survives a restart')
end

-- ---- titles arrive later and reach the playlist, the history and the screens
do
    saved = nil; titles = {}; local told = 0; local L = newLists(function() told = told + 1 end)
    L:add(ID, TVLists.entryFromLink(YT1)); L:remember(ID, TVLists.entryFromLink(YT1))
    assert(#titles >= 1 and titles[1][1] == YT1); titles[1][2]('Never <b>Gonna</b> Give You Up')
    assert(L:snapshot(ID).queue.items[1].title == 'Never bGonna/bGive You Up' or L:snapshot(ID).queue.items[1].title:find('Gonna'), 'title stored, markup stripped')
    assert(not L:snapshot(ID).queue.items[1].title:find('<'), 'no markup'); assert(told == 1 and L:snapshot(ID).history.link[1].title:find('Gonna'))
    titles[1][2](nil); titles[1][2](5)
end

-- ---- the TV service: commands, auto-next, privacy of the state
local players = { [1] = { bucket = 0, x = 0, y = 0, z = 0 }, [2] = { bucket = 0, x = 0, y = 0, z = 0 } }
local KEY = 'prop_tv@0,0,0'
local function service(auth)
    saved = nil
    local notes, pushed = {}, {}
    local L = newLists()
    local svc = TVService.new({ now = function() return clock end, models = function() return { prop_tv = true } end, player = function(s) return players[s] end,
        allPlayers = function() return { { src = 1, bucket = 0, x = 0, y = 0, z = 0 } } end,
        send = function(t, e, p) notes[#notes + 1] = { t, e, p } end, app = function(id) if id == 'movies' then return { validate = function(d) return { kp = d.kp, title = 'Film' } end } end end,
        authorize = auth, lists = L, sendLists = function(src, key, snap) pushed[#pushed + 1] = { src, key, snap } end,
        watchers = function() return { { src = 1, id = ID } } end, cfg = { RateLimit = 1000 } })
    return svc, L, notes, pushed
end
local function lastState(notes) for i = #notes, 1, -1 do if notes[i][2] == 'ziks-tv:state' then return notes[i][3] end end end

do
    local svc, L, notes, pushed = service()
    assert(svc:cmd(1, 'power', KEY, { on = true }).ok)
    -- a single play is remembered and leaves no playlist mode
    assert(svc:cmd(1, 'play', KEY, { kind = 'youtube', value = YT1 }).ok)
    assert(lastState(notes).queue == nil and L:snapshot(ID).history.link[1].value == YT1, 'play now -> history, not playlist')
    assert(pushed[#pushed][3].history.link[1].value == YT1, 'the open control screen is updated')
    -- playing: add does not interrupt; adding bad things is refused
    assert(svc:cmd(1, 'qadd', KEY, { value = YT2 }).ok and svc:cmd(1, 'qadd', KEY, { value = 'https://cdn.example.com/b.mp4' }).ok)
    assert(lastState(notes).youtubeId == 'dQw4w9WgXcQ' and #L:queue(ID).items == 2, 'adding does not interrupt the video')
    assert(not svc:cmd(1, 'qadd', KEY, { value = 'http://x.example/a.mp4' }).ok and not svc:cmd(1, 'qadd', KEY, {}).ok)
    -- play item 1 -> playlist mode, state carries index/count only
    assert(svc:cmd(1, 'qplay', KEY, { i = 1 }).ok)
    local st = lastState(notes); assert(st.youtubeId == 'aaaaaaaaaaa' and st.queue.index == 1 and st.queue.count == 2)
    assert(L:snapshot(ID).history.link[1].value == YT1, 'playing from the playlist is not a new history entry')
    -- the video ends -> next; the stale revision is ignored; end of list -> home
    local rev = lastState(notes).revision
    svc:cmd(2, 'ended', KEY, { rev = rev - 1 }); assert(lastState(notes).queue.index == 1, 'stale end report ignored')
    svc:cmd(2, 'ended', KEY, { rev = rev }); st = lastState(notes); assert(st.videoUrl == 'https://cdn.example.com/b.mp4' and st.queue.index == 2, 'auto-next')
    svc:cmd(1, 'ended', KEY, { rev = st.revision }); st = lastState(notes); assert(st.view == 'home' and st.queue == nil, 'end of the list: home screen')
    -- repeat, next / prev
    assert(svc:cmd(1, 'qloop', KEY, { on = true }).ok and svc:cmd(1, 'qplay', KEY, { i = 2 }).ok)
    svc:cmd(1, 'ended', KEY, { rev = lastState(notes).revision }); assert(lastState(notes).queue.index == 1, 'repeat wraps to the first')
    assert(svc:cmd(1, 'qnext', KEY, {}).ok and lastState(notes).queue.index == 2 and svc:cmd(1, 'qprev', KEY, {}).ok and lastState(notes).queue.index == 1)
    assert(svc:cmd(1, 'qprev', KEY, {}).ok and lastState(notes).queue.index == 2, 'prev on the first wraps with repeat')
    assert(svc:cmd(1, 'qloop', KEY, { on = false }).ok and svc:cmd(1, 'qnext', KEY, {}).ok and lastState(notes).view == 'home', 'next at the end without repeat stops')
    assert(not svc:cmd(1, 'qnext', KEY, {}).ok and not svc:cmd(1, 'qplay', KEY, { i = 9 }).ok and not svc:cmd(1, 'qplay', KEY, { i = 1.5 }).ok and not svc:cmd(1, 'qplay', KEY, { i = 'x' }).ok, 'not in a playlist / bad index')
    -- removing: before the playing item shifts the index, the playing item leaves playlist mode, clear empties
    svc:cmd(1, 'qplay', KEY, { i = 2 }); svc:cmd(1, 'qdel', KEY, { i = 1 }); assert(lastState(notes).queue.index == 1 and #L:queue(ID).items == 1)
    svc:cmd(1, 'qdel', KEY, { i = 1 }); st = lastState(notes); assert(st.queue == nil and st.videoUrl, 'the playing video goes on without the list')
    assert(not svc:cmd(1, 'qdel', KEY, { i = 1 }).ok)
    svc:cmd(1, 'qadd', KEY, { value = YT2 }); svc:cmd(1, 'qclear', KEY, {}); assert(#L:queue(ID).items == 0)
    -- reordering keeps the playing item marked correctly
    for i = 1, 3 do svc:cmd(1, 'qadd', KEY, { value = 'https://cdn.example.com/m' .. i .. '.mp4' }) end
    svc:cmd(1, 'qplay', KEY, { i = 2 }); local playing = lastState(notes).videoUrl
    assert(svc:cmd(1, 'qmove', KEY, { i = 3, to = 1 }).ok and lastState(notes).queue.index == 3 and L:queue(ID).items[3].value == playing, 'moved from below to above: index +1')
    assert(svc:cmd(1, 'qmove', KEY, { i = 1, to = 3 }).ok and lastState(notes).queue.index == 2, 'moved from above to below: index -1')
    assert(svc:cmd(1, 'qmove', KEY, { i = 2, to = 1 }).ok and lastState(notes).queue.index == 1 and L:queue(ID).items[1].value == playing, 'the playing item itself moves')
    assert(not svc:cmd(1, 'qmove', KEY, { i = 1, to = 9 }).ok and not svc:cmd(1, 'qmove', KEY, { i = 'x', to = 1 }).ok and not svc:cmd(1, 'qmove', KEY, {}).ok)
    svc:cmd(1, 'qclear', KEY, {})
    -- an app play (Movies) is remembered once per film, auto-next (ifRev) is not
    assert(svc:cmd(1, 'play', KEY, { kind = 'app', app = 'movies', data = { kp = 5 } }).ok)
    assert(L:snapshot(ID).history.movies[1].data.kp == 5 and L:snapshot(ID).history.movies[1].title == 'Film')
    local n = #L:snapshot(ID).history.link
    svc:cmd(1, 'play', KEY, { kind = 'url', value = 'https://cdn.example.com/z.mp4', ifRev = lastState(notes).revision }); assert(#L:snapshot(ID).history.link == n, 'auto-next plays are not history')
    -- lists go only to players who may control the TV
    for k in pairs(pushed) do pushed[k] = nil end; svc:listsFor(1, KEY); assert(#pushed == 1 and pushed[1][2] == KEY and pushed[1][3].queue, 'sent to the player who opened the TV')
    svc:listsFor(1, 'unknown@0,0,0'); assert(#pushed == 1)
    players[2].x = 90; svc:listsFor(2, KEY); players[2].x = 0; assert(#pushed == 1, 'too far: nothing')
    for _, nt in ipairs(notes) do assert(type(nt[3]) ~= 'table' or (nt[3].history == nil and nt[3].items == nil and nt[3].title == nil), 'the broadcast state never carries lists') end
end

-- ---- a locked TV: no playlist commands for players without access; no lists pushed to them
do
    local allowed = { [1] = true }
    local svc, L, _, pushed = service(function(src) return allowed[src] == true end)
    assert(svc:cmd(1, 'power', KEY, { on = true }).ok)
    for _, c in ipairs({ { 'qadd', { value = YT1 } }, { 'qplay', { i = 1 } }, { 'qdel', { i = 1 } }, { 'qclear', {} }, { 'qnext', {} }, { 'qprev', {} }, { 'qloop', { on = true } }, { 'qmove', { i = 1, to = 2 } } }) do
        local r = svc:cmd(2, c[1], KEY, c[2]); assert(not r.ok and r.message == 'This TV is locked.', 'forged ' .. c[1])
    end
    assert(#L:queue(ID).items == 0)
    svc:listsFor(2, KEY); assert(#pushed == 0, 'no lists for a player without access')
    svc:listsFor(1, KEY); assert(#pushed == 1)
end

-- ---- who sees what (bystanders): state goes to everybody near the TV, the lists only to open control screens of THIS TV
do
    saved = nil
    local notes, pushed = {}, {}
    local P = { [1] = { bucket = 0, x = 0, y = 0, z = 0 }, [2] = { bucket = 0, x = 1, y = 0, z = 0 }, [3] = { bucket = 0, x = 2, y = 0, z = 0 }, [4] = { bucket = 0, x = 3, y = 0, z = 0 }, [5] = { bucket = 7, x = 0, y = 0, z = 0 } }
    local L = newLists()
    local OTHER = TVCore.tvId(0, 'prop_tv', 50, 0, 0)
    local svc = TVService.new({ now = function() return clock end, models = function() return { prop_tv = true } end, player = function(s) return P[s] end,
        allPlayers = function() local o = {}; for s, p in pairs(P) do o[#o + 1] = { src = s, bucket = p.bucket, x = p.x, y = p.y, z = p.z } end; return o end,
        send = function(t, e, pl) notes[#notes + 1] = { t, e, pl } end, app = function() end, lists = L,
        sendLists = function(src, key, snap) pushed[#pushed + 1] = { src, key, snap } end,
        -- 1 and 2 have this TV's control screen open, 4 has ANOTHER TV open, 3 is just looking, 5 is in another bucket
        watchers = function() return { { src = 1, id = ID }, { src = 2, id = ID }, { src = 4, id = OTHER } } end,
        authorize = function(src) return src ~= 2 end, cfg = { RateLimit = 1000 } })
    assert(svc:cmd(1, 'power', KEY, { on = true }).ok)
    for k in pairs(notes) do notes[k] = nil end; for k in pairs(pushed) do pushed[k] = nil end
    assert(svc:cmd(1, 'qadd', KEY, { value = YT1 }).ok and svc:cmd(1, 'qadd', KEY, { value = YT2 }).ok and svc:cmd(1, 'qplay', KEY, { i = 2 }).ok)
    local got = {}
    for _, n in ipairs(notes) do if n[2] == 'ziks-tv:state' then got[n[1]] = n[3] end end
    assert(got[1] and got[2] and got[3] and got[4], 'every player near the TV (controlling or just looking) gets the playback state')
    assert(not got[5], 'another routing bucket gets nothing')
    assert(got[3].queue and got[3].queue.index == 2 and got[3].queue.count == 2, 'a bystander sees the playlist position')
    assert(got[3].youtubeId == got[1].youtubeId and got[3].revision == got[1].revision, 'and the same video on the same revision')
    assert(not got[3].items and not got[3].lists and not got[3].history, 'but never the list contents')
    local to = {}; for _, x in ipairs(pushed) do to[x[1]] = (to[x[1]] or 0) + 1 end
    assert(to[1] and to[1] >= 3, 'the controller gets list updates')
    assert(not to[3] and not to[5], 'a bystander / another bucket gets no lists')
    assert(not to[4], 'a screen open on ANOTHER TV gets nothing')
    assert(not to[2], 'an open screen WITHOUT access (locked TV) gets nothing')
    -- a second controller with access sees the first one\'s changes live
    local svc2 = svc; local ok2 = svc2.d.authorize; svc2.d.authorize = function() return true end
    for k in pairs(pushed) do pushed[k] = nil end
    assert(svc:cmd(1, 'qmove', KEY, { i = 1, to = 2 }).ok)
    local seen2; for _, x in ipairs(pushed) do if x[1] == 2 then seen2 = x[3] end end
    assert(seen2 and seen2.queue.items[2].value == YT1, 'controller 2 sees the reorder made by controller 1')
    svc2.d.authorize = ok2
end

-- ---- titles looked up by the players' screens (the game server may not reach the video site)
do
    local svc, L, notes, pushed = service()
    assert(svc:cmd(1, 'power', KEY, { on = true }).ok)
    assert(svc:cmd(1, 'qadd', KEY, { value = YT1 }).ok and svc:cmd(1, 'qadd', KEY, { value = YT2 }).ok and svc:cmd(1, 'play', KEY, { kind = 'youtube', value = YT2 }).ok)
    local n = #pushed
    local r = svc:cmd(1, 'titles', KEY, { items = { { id = 'dQw4w9WgXcQ', title = 'Never <b>Gonna</b>' }, { id = 'aaaaaaaaaaa', title = 'Second' }, { id = 'short', title = 'x' }, { id = 'bbbbbbbbbbb', title = 'Unknown' }, 'junk', { id = 'dQw4w9WgXcQ', title = 5 } } })
    assert(r.ok, 'always ok (nothing to toast)')
    local snap = L:snapshot(ID)
    assert(snap.queue.items[1].title == 'Never bGonna/b' or snap.queue.items[1].title:find('Gonna'), 'queue item 1 titled'); assert(not snap.queue.items[1].title:find('<'), 'markup stripped')
    assert(snap.queue.items[2].title == 'Second' and snap.history.link[1].title == 'Second', 'history entry titled too')
    assert(#pushed > n, 'the open screens get the new titles')
    -- a title already known is never overwritten; bad payloads change nothing
    n = #pushed
    assert(svc:cmd(1, 'titles', KEY, { items = { { id = 'aaaaaaaaaaa', title = 'Hijack' } } }).ok and L:snapshot(ID).queue.items[2].title == 'Second' and #pushed == n)
    assert(svc:cmd(1, 'titles', KEY, {}).ok and svc:cmd(1, 'titles', KEY, { items = 'x' }).ok)
    -- only THIS TV's entries are touched
    local OTHER = TVCore.tvId(0, 'prop_tv', 8, 0, 0)
    L:add(OTHER, TVLists.entryFromLink(YT1)); assert(L:queue(OTHER).items[1].title == nil)
    svc:cmd(1, 'titles', KEY, { items = { { id = 'dQw4w9WgXcQ', title = 'x' } } }); assert(L:queue(OTHER).items[1].title == nil, 'other TV untouched')
    -- a locked TV: a non-authorised player cannot set titles
    local svc2, L2 = service(function(src) return src == 1 end)
    svc2:cmd(1, 'power', KEY, { on = true }); svc2:cmd(1, 'qadd', KEY, { value = YT1 })
    assert(not svc2:cmd(2, 'titles', KEY, { items = { { id = 'dQw4w9WgXcQ', title = 'Nope' } } }).ok and L2:queue(ID).items[1].title == nil, 'locked: refused')
end
print('lists tests passed')
