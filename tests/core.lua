local Core = dofile('shared/core.lua')

-- ===== tv ids: bucket:model@half-metres =====
local id = Core.tvId(3, 'prop_tv_flat_01', 100.26, -50.74, 30.0)
assert(id == '3:prop_tv_flat_01@201,-101,60', id) -- coords rounded to 0.5 m, stored in half-metre units
local b, m, x, y, z = Core.parseTvId(id)
assert(b == 3 and m == 'prop_tv_flat_01' and x == 100.5 and y == -50.5 and z == 30.0, 'parse returns metres')
assert(Core.parseTvId('garbage') == nil and Core.parseTvId('1:bad model@1,2,3') == nil and Core.parseTvId('x:m@1,2,3') == nil)
assert(Core.tvId(0, 'prop_tv_flat_01', 100.24, 0, 0) == Core.tvId(0, 'prop_tv_flat_01', 100.0, 0, 0), 'same prop, jitter < 0.25 m')
assert(Core.tvId(1, 'prop_tv_flat_01', 1, 2, 3) ~= Core.tvId(2, 'prop_tv_flat_01', 1, 2, 3), 'bucket is part of the id')
assert(Core.near(id, 100, -50, 30, 6) and not Core.near(id, 110, -50, 30, 6))
assert(not Core.near('garbage', 0, 0, 0, 999))

-- ===== prop keys (what clients know) vs tv ids (bucket-qualified, server side) =====
assert(Core.propKey('prop_tv_flat_01', 100.26, -50.74, 30.0) == 'prop_tv_flat_01@201,-101,60')
assert(Core.tvId(3, 'prop_tv_flat_01', 100.26, -50.74, 30.0) == '3:' .. Core.propKey('prop_tv_flat_01', 100.26, -50.74, 30.0))
local pm, px, py, pz = Core.parseKey('prop_tv_flat_01@201,-101,60')
assert(pm == 'prop_tv_flat_01' and px == 100.5 and py == -50.5 and pz == 30.0, 'parseKey returns model + metres')
assert(Core.parseKey('bad') == nil and Core.parseKey('3:prop@1,2,3') == nil and Core.parseKey(5) == nil)
assert(Core.keyOf('3:prop_tv_flat_01@201,-101,60') == 'prop_tv_flat_01@201,-101,60' and Core.keyOf('x') == nil)
assert(Core.nearKey('prop_tv_flat_01@201,-101,60', 100, -50, 30, 6) and not Core.nearKey('prop_tv_flat_01@201,-101,60', 200, -50, 30, 6))

-- ===== model names + screen specs =====
assert(Core.validModel('prop_tv_flat_01') and Core.validModel('xm_prop_x17_tv_scrn_18'))
assert(not Core.validModel('') and not Core.validModel('a b') and not Core.validModel('../x') and not Core.validModel(5) and not Core.validModel(('a'):rep(65)))
local ok = { x = 0.01, y = -0.05, z = 0.4, w = 1.2, h = 0.7, tilt = 5, heading = 0 }
local spec = Core.validSpec(ok)
assert(spec and spec.w == 1.2 and spec.tilt == 5, 'valid spec passes')
assert(Core.validSpec({ x = 0, y = 0, z = 0, w = 1, h = 1 }).tilt == 0, 'tilt/heading default to 0')
local function bad(patch) local s = {}; for k, val in pairs(ok) do s[k] = val end; for k, val in pairs(patch) do s[k] = val end; local r, err = Core.validSpec(s); assert(r == nil and type(err) == 'string', 'should reject ' .. tostring(next(patch))) end
bad({ w = 0.01 }); bad({ w = 7 }); bad({ h = 0 }); bad({ h = 7 }); bad({ tilt = 91 }); bad({ heading = 361 })
bad({ x = 0 / 0 }); bad({ y = math.huge }); bad({ z = 'a' }); bad({ x = 11 })
assert(Core.validSpec('x') == nil and Core.validSpec(nil) == nil)

-- ===== urls =====
assert(Core.validUrl('https://media.example.com/film.mp4'))
assert(not Core.validUrl('http://example.com/x.mp4') and not Core.validUrl('https://localhost/x.mp4') and not Core.validUrl('https://10.0.0.1/x'))
for _, url in ipairs({ 'https://www.youtube.com/watch?v=M7lc1UVf-VE', 'https://youtu.be/M7lc1UVf-VE?t=10', 'https://m.youtube.com/shorts/M7lc1UVf-VE', 'https://www.youtube.com/live/M7lc1UVf-VE' }) do
    assert(Core.youtubeId(url) == 'M7lc1UVf-VE', url)
end
assert(not Core.youtubeId('https://youtube.com.evil.com/watch?v=M7lc1UVf-VE') and not Core.youtubeId('https://youtube.com/watch?v=bad'))
assert(Core.youtubeHost('https://youtube.com/playlist?list=abc'))

-- ===== server-clock sync =====
local s = { revision = 0, offset = 0, playing = false }
Core.play(s, 'https://media.example.com/film.mp4', 0.4, 100)
assert(s.revision == 1 and s.playing and s.offset == 0 and s.volume == 0.4)
assert(Core.position(s, 105) == 5)
Core.pause(s, 105); assert(not s.playing and Core.position(s, 115) == 5)
Core.seek(s, 17, 115); assert(Core.position(s, 120) == 17, "paused stays at the sought position")
Core.resume(s, 120); assert(Core.position(s, 123) == 20)
Core.setVolume(s, 0.9); assert(s.volume == 0.9)
Core.stop(s); assert(not s.videoUrl and not s.playing and s.revision == 5)

-- ===== addon app data =====
assert(Core.validAppId('movies') and Core.validAppId('a_1') and not Core.validAppId('Movies') and not Core.validAppId('1a') and not Core.validAppId('link') and not Core.validAppId('power') and not Core.validAppId(('a'):rep(25)) and not Core.validAppId(5))
assert(Core.validResource('ziks-tv-movies') and not Core.validResource('a/b') and not Core.validResource('') and not Core.validResource('x y'))
assert(Core.validScript('html/movies.js') and Core.validScript('html/sub/a-b.js') and not Core.validScript('movies.js') and not Core.validScript('html/../x.js') and not Core.validScript('html/a.css') and not Core.validScript('html/a b.js'))
local d = Core.cleanAppData({ kp = 361, title = 'Te<b>st\n', ok = true, n = 1.5 })
assert(d.kp == 361 and d.title == 'Tebst' and d.ok == true and d.n == 1.5, 'flat data passes, text is cleaned')
assert(#Core.cleanAppData({ t = ('x'):rep(500) }).t == 200, 'long text is cut')
assert(Core.cleanAppData({ nested = {} }) == nil and Core.cleanAppData({ f = print }) == nil and Core.cleanAppData('x') == nil, 'only flat scalar data')
assert(Core.cleanAppData({ [1] = 'x' }) == nil and Core.cleanAppData({ ['a b'] = 1 }) == nil, 'keys are plain names')
assert(Core.cleanAppData({ n = 0 / 0 }) == nil and Core.cleanAppData({ n = 1e15 }) == nil, 'numbers are finite and bounded')
local many = {}; for i = 1, 17 do many['k' .. i] = i end; assert(Core.cleanAppData(many) == nil, 'at most 16 keys')
local st = { revision = 1, app = { id = 'x' }, videoUrl = 'u' }; Core.stop(st); assert(st.app == nil and st.videoUrl == nil, 'stop clears the running app')
-- ===== nearest-N selection (scan result trimming) =====
local list = { { id = 'far', dist = 9 }, { id = 'near', dist = 1 }, { id = 'mid', dist = 4 }, { id = 'out', dist = 30 } }
local picked = Core.select(list, 12, 2)
assert(#picked == 2 and picked[1].id == 'near' and picked[2].id == 'mid', 'nearest first, capped, out-of-range dropped')
assert(#Core.select(list, 12, 99) == 3 and #Core.select({}, 12, 3) == 0)
assert(#list == 4 and list[1].id == 'far', 'select does not reorder or modify its input')
print('core tests passed')
