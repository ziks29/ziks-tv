-- client scan/draw logic with fake natives (this is NOT a real FiveM run)
local threads, handlers, commands, bagHandlers, drawn, calls = {}, {}, {}, {}, {}, {}
local function count(name) local n = 0; for _, c in ipairs(calls) do if c == name then n = n + 1 end end; return n end

dofile('config.lua')
for _, model in ipairs(Config.Candidates) do
    assert(model ~= 'xm_prop_x17_tv_ceiling_scn_01' and model ~= 'xm_prop_x17_tv_scrn_01', 'pictured ceiling/screen models removed from setup')
    assert(not model:match('^prop_tv_cabinet'), 'cabinet models must not appear in the setup list')
    assert(not model:match('^ch_prop_ch_tv_rt_'), 'ch TV render-target models must not appear in the setup list')
    assert(model ~= 'v_ilev_cin_screen' and model ~= 'prop_big_cin_screen' and model ~= 'xm_screen_1', 'cinema/legacy screen removed from setup')
    assert(not model:match('^prop_huge_display_0'), 'huge displays removed from setup')
    assert(not model:match('^xm_prop_x17_') or model:match('^xm_prop_x17_tv_flat_'), 'keep only flat TVs from the xm_prop_x17 family')
end
local candidates = {}
for _, model in ipairs(Config.Candidates) do candidates[model] = true end
assert(candidates.xm_prop_x17_tv_flat_01 and candidates.xm_prop_x17_tv_flat_02, 'both xm flat TVs remain in setup')

Config = { Range = 12.0, MaxScreens = 8, ScreenWidth = 1280, ScreenHeight = 720, MaxSpareDui = 2, Candidates = { 'prop_tv_flat_01' } }
_G.json = { encode = function(t) return t.action or '{}' end }
local bag = {}
GlobalState = setmetatable({}, { __index = function(_, k) return bag[k] end })
function AddStateBagChangeHandler(key, bagName, fn) bagHandlers[key] = fn end
function RegisterNetEvent(n, f) handlers[n] = f end
function AddEventHandler(n, f) handlers[n] = f end
function RegisterCommand(n, f) commands[n] = f end
function TriggerServerEvent(n, ...) calls[#calls + 1] = 'server:' .. n end
function GetCurrentResourceName() return 'ziks-tv' end
function joaat(s) local h = 0; for i = 1, #s do h = (h * 31 + s:byte(i)) % 4294967296 end; return h end
function CreateThread(f) threads[#threads + 1] = coroutine.create(f) end
function Wait() coroutine.yield() end
-- world: two TVs near the player, one far, one unconfigured model
local ents = { [101] = { model = 'prop_tv_flat_01', x = 3, y = 0, z = 0 }, [102] = { model = 'prop_tv_flat_01', x = 30, y = 0, z = 0 },
               [103] = { model = 'prop_unconfigured', x = 2, y = 0, z = 0 }, [104] = { model = 'prop_tv_flat_01', x = 6, y = 0, z = 0 } }
function PlayerPedId() return 1 end
local interiors = { [1] = 0 }
function GetInteriorFromEntity(e) return interiors[e] or (ents[e] and ents[e].interior) or 0 end
function GetRoomKeyFromEntity(e) return (ents[e] and ents[e].room) or 0 end
function GetGamePool() calls[#calls + 1] = 'pool'; return { 101, 102, 103, 104 } end
function GetEntityModel(e) return ents[e] and joaat(ents[e].model) or 0 end
function DoesEntityExist(e) return ents[e] ~= nil end
local player = { x = 0, y = 0, z = 0 }
function GetEntityCoords(e) if e == 1 then return player end local t = ents[e]; return { x = t.x, y = t.y, z = t.z } end
function GetOffsetFromEntityInWorldCoords(e, x, y, z) local t = ents[e]; return { x = t.x + x, y = t.y + y, z = t.z + z } end
local cam = { x = 3, y = -5, z = 0.5 }
function GetFinalRenderedCamCoord() return cam end
function DrawSpritePoly(...) drawn[#drawn + 1] = { ... } end
local solids = {}
function DrawPoly(...) solids[#solids + 1] = { ... } end
function CreateRuntimeTxd() return 'txd' end
local duis = 0
function CreateDui(url) duis = duis + 1; calls[#calls + 1] = 'create:' .. url; return 'dui' .. duis end
function GetDuiHandle(d) return d end
function CreateRuntimeTextureFromDuiHandle() end
function SetDuiUrl() end
function SendDuiMessage() end
function DestroyDui() end
local notes = {}
function SetNotificationTextEntry() end
function AddTextComponentSubstringPlayerName(m) notes[#notes + 1] = m end
function DrawNotification() end

TVLocale = dofile('shared/locale.lua')
TVCore, TVQuad, TVView = dofile('shared/core.lua'), dofile('shared/quad.lua'), dofile('shared/view.lua')
TVDui = dofile('client/dui.lua')
assert(loadfile('client/main.lua'))()

-- run each thread one step at a time
local function step(n) for _ = 1, n or 1 do for _, co in ipairs(threads) do if coroutine.status(co) == 'suspended' then assert(coroutine.resume(co)) end end end end

-- 1. nothing configured, nothing active: no scan, no draw, no browser
step(3)
assert(count('pool') == 0 and #drawn == 0 and duis == 0, 'idle cost is zero: no pool scan, no DUI')

-- 2. the state bag brings screens in
bagHandlers['ziks-tv:screens'](nil, nil, { prop_tv_flat_01 = { x = 0, y = -0.05, z = 0.4, w = 1.2, h = 0.7, tilt = 0, heading = 0 } })
assert(TVClient.quadFor('prop_tv_flat_01') and TVClient.quadFor('prop_tv_flat_01').aspect > 1.7, 'quad built from the spec')
assert(TVClient.quadFor('nope') == nil)
assert(TVClient.modelName(joaat('prop_tv_flat_01')) == 'prop_tv_flat_01', 'configured + candidate models resolve by hash')

TVClient.addModel('prop_new_tv'); assert(TVClient.modelName(joaat('prop_new_tv')) == 'prop_new_tv', 'tool can teach the client a model name')
assert(not pcall(TVClient.addModel, 'bad name') or TVClient.modelName(joaat('bad name')) == nil, 'invalid names are not registered')

-- 3. /tvtest is admin-only (asks the server first)
commands['tvtest']()
assert(count('server:ziks-tv:requestAdmin') == 1, 'asks the server whether we are admin')
handlers['ziks-tv:admin'](false); step(3)
assert(duis == 0 and #notes == 1, 'non-admin: still off (no test browser), and told why')
commands['tvtest'](); handlers['ziks-tv:admin'](true); step(3)
assert(count('pool') >= 1 and duis == 1, 'admin: test mode on, one shared pattern DUI')
for _, c in ipairs(calls) do if c:match('^create:') then assert(c:match('cfx%-nui%-ziks%-tv/html/test%.html'), c) end end

local vis = TVClient.visible()
assert(#vis == 2 and vis[1].model == 'prop_tv_flat_01' and vis[1].key == 'prop_tv_flat_01@6,0,0' and vis[1].dist < vis[2].dist, 'visible(): nearest first, with prop keys')
ents[101].interior, ents[101].room = 71, 5
step(1); assert(TVClient.visible()[1].interior == 71 and TVClient.visible()[1].room == 5, 'scan records interior + room of the prop')
local me = TVClient.me(); assert(me.interior == 0)
assert(TVClient.allowed(TVClient.visible()[1], { interior = 71, room = 9 }) == true and TVClient.allowed(TVClient.visible()[1], { interior = 0, room = 0 }) == false, 'allowed() = the interior gate')
ents[101].interior, ents[101].room = nil, nil; step(1)
-- 4. draws only the TVs in range with a configured model: 101 (3 m) and 104 (6 m); not 102 (30 m) nor 103 (no model)
drawn = {}; step(1)
assert(#drawn == 4, 'two triangles per visible screen, got ' .. #drawn)
-- 5. camera behind the screens -> nothing drawn (back-face)
cam = { x = 3, y = 5, z = 0.5 }; drawn = {}; step(1)
assert(#drawn == 0, 'no drawing from behind')
cam = { x = 3, y = -5, z = 0.5 }

-- 6. a TV that stops existing is skipped, not an error
ents[104] = nil; drawn = {}; step(1)
assert(#drawn == 2, 'deleted entity skipped')

-- 7. toggling off stops scanning and drawing
commands['tvtest'](); handlers['ziks-tv:admin'](true); step(3)
drawn = {}; step(4)
assert(#drawn == 0, 'test mode off again: no test pattern drawn')
-- 8. solid poster for TVs that are on but out of the browser budget
TVClient.drawSolid(101, TVClient.quadFor('prop_tv_flat_01'), 11, 11, 12)
assert(#solids == 2 and solids[1][10] == 11 and solids[1][12] == 12, 'two triangles with the poster colour')
cam = { x = 3, y = 5, z = 0.5 }; solids = {}; TVClient.drawSolid(101, TVClient.quadFor('prop_tv_flat_01'), 11, 11, 12)
assert(#solids == 0, 'not from behind')
-- 9. idle = no pool walk: with every TV off (hot=false, test mode off) the scan thread only sleeps; scanNow() scans on demand
TVClient.hot = false; calls = {}; step(6)
local walks = 0; for _, c in ipairs(calls) do if c == 'pool' then walks = walks + 1 end end
assert(walks == 0, 'no GetGamePool while all TVs are off, got ' .. walks)
calls = {}; TVClient.scanNow(); assert(calls[#calls] == 'pool', 'scanNow walks the pool once')
TVClient.hot = true; calls = {}; step(2); assert(#calls >= 1, 'hot: scanning again')
TVClient.hot = false
-- 10. a TV the pool walk does not list (map prop) is adopted from its entity and stays in every scan while it exists
ents[105] = { model = 'prop_tv_flat_01', x = 4, y = 1, z = 0 }
assert(TVClient.adopt(999) == nil and TVClient.adopt('x') == nil, 'unknown entity / junk: not adopted')
ents[106] = { model = 'prop_unconfigured', x = 1, y = 0, z = 0 }; assert(TVClient.adopt(106) == nil, 'not a TV model: not adopted')
local a = TVClient.adopt(105); assert(a and a.entity == 105 and a.key == 'prop_tv_flat_01@8,2,0', 'adopted: entry built from the entity')
assert(TVClient.isTv(105) == true and TVClient.isTv(106) == false and TVClient.isTv('x') == false, 'isTv: configured model only')
TVClient.scanNow(); local got; for _, v in ipairs(TVClient.visible()) do if v.entity == 105 then got = v end end
assert(got, 'adopted TV is part of the scan')
ents[105] = nil; TVClient.scanNow(); for _, v in ipairs(TVClient.visible()) do assert(v.entity ~= 105, 'gone entity dropped') end
-- Saved models resolve independently of the setup candidates, including removed cabinets.
local saved = { prop_tv_flat_01 = { x = 0, y = -0.05, z = 0.4, w = 1.2, h = 0.7, tilt = 0, heading = 0 } }
for _, model in ipairs({ 'prop_tv_cabinet_03', 'prop_tv_cabinet_04', 'prop_tv_cabinet_05' }) do
    saved[model] = { x = 0, y = -0.05, z = 0.4, w = 1.2, h = 0.7, tilt = 0, heading = 0 }
end
bagHandlers['ziks-tv:screens'](nil, nil, saved)
for model in pairs(saved) do
    assert(TVClient.modelName(joaat(model)) == model and TVClient.quadFor(model), 'saved model still resolves: ' .. model)
    ents[107] = { model = model, x = 2, y = 0, z = 0 }
    assert(TVClient.isTv(107) and TVClient.adopt(107), 'saved model still usable: ' .. model)
end
print('client tests passed')
