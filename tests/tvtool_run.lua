-- /tvtool natives layer driven end-to-end with fake natives and scripted key presses (NOT a real FiveM run)
local realprint = print
local threads, handlers, commands, server, notes, prints = {}, {}, {}, {}, {}, {}
Config = { Range = 12.0, MaxScreens = 8, ScreenWidth = 1280, ScreenHeight = 720, MaxSpareDui = 2, Candidates = { 'prop_tv_flat_01', 'prop_tv_flat_02', 'prop_tv_flat_03' } }
_G.json = { encode = function(t) return t.action or '{}' end }
GlobalState = setmetatable({}, { __index = function() return nil end })
function AddStateBagChangeHandler() end
function RegisterNetEvent(n, f) handlers[n] = f end
function AddEventHandler(n, f) handlers[n] = f end
function RegisterCommand(n, f) commands[n] = f end
function TriggerServerEvent(n, ...) server[#server + 1] = { n, ... } end
function GetCurrentResourceName() return 'ziks-tv' end
function joaat(s) local h = 0; for i = 1, #s do h = (h * 31 + s:byte(i)) % 4294967296 end; return h end
function CreateThread(f) threads[#threads + 1] = coroutine.create(f) end
function Wait() coroutine.yield() end
function print(...) prints[#prints + 1] = table.concat({ ... }, ' ') end
-- notifications
function SetNotificationTextEntry() end
function AddTextComponentSubstringPlayerName(m) notes[#notes + 1] = m end
function DrawNotification() end
-- world
local entity = 101
local ents = { [101] = { model = 'prop_tv_flat_01', x = 3, y = 0, z = 0 }, [102] = { model = 'prop_mystery_tv', x = 5, y = 0, z = 0 } }
local aimed = 101
ents[1] = { x = 0, y = 0, z = 0 }   -- the player ped
function PlayerPedId() return 1 end
function GetGamePool() return {} end
function GetEntityModel(e) return ents[e] and joaat(ents[e].model) or 0 end
function DoesEntityExist(e) return ents[e] ~= nil end
function GetEntityType() return 3 end
function GetEntityCoords(e) local t = ents[e] or { x = 0, y = 0, z = 0 }; return { x = t.x, y = t.y, z = t.z } end
function GetOffsetFromEntityInWorldCoords(e, x, y, z) local t = ents[e]; return { x = t.x + x, y = t.y + y, z = t.z + z } end
function GetFinalRenderedCamCoord() return { x = 3, y = -5, z = 0.5 } end
function GetGameplayCamCoord() return { x = 0, y = -5, z = 1 } end
function GetGameplayCamRot() return { x = 0, y = 0, z = 0 } end
function vector3(x, y, z) return setmetatable({ x = x, y = y, z = z }, { __mul = function(a, k) return vector3(a.x * k, a.y * k, a.z * k) end,
    __add = function(a, b) return vector3(a.x + b.x, a.y + b.y, a.z + b.z) end }) end
function StartExpensiveSynchronousShapeTestLosProbe() return 1 end
function GetShapeTestResult() if aimed then return 2, 1, nil, nil, aimed end return 2, 0, nil, nil, 0 end
function GetModelDimensions() return { x = -0.8, y = -0.05, z = 0 }, { x = 0.8, y = 0.05, z = 0.9 } end
local spawnedEnts, nextEnt, deleted, modelOk = {}, 500, {}, true
function IsModelInCdimage(h) return modelOk end
function RequestModel() end function HasModelLoaded() return true end function SetModelAsNoLongerNeeded() end
function CreateObject(h, x, y, z) nextEnt = nextEnt + 1; local name; for _, m in ipairs({ 'prop_tv_flat_01', 'prop_tv_flat_02', 'prop_tv_flat_03' }) do if joaat(m) == h then name = m end end
    ents[nextEnt] = { model = name, x = x, y = y, z = z }; spawnedEnts[#spawnedEnts + 1] = nextEnt; return nextEnt end
function DeleteEntity(e) ents[e] = nil; deleted[#deleted + 1] = e end
function GetEntityHeading() return 90.0 end
function SetEntityHeading(e, h) ents[e].heading = h end
function FreezeEntityPosition(e, f) ents[e].frozen = f end
function SetEntityCollision(e, a) ents[e].collision = a end
function SetEntityDrawOutline() end
function SetEntityDrawOutlineColor() end
function SetEntityDrawOutlineShader() end
function DrawSpritePoly() end
function DrawLine() end
function DrawRect() end
function SetTextFont() end function SetTextScale() end function SetTextColour() end function SetTextOutline() end
function SetTextEntry() end function AddTextComponentString() end function DrawText() end
function DisableControlAction() end
function CreateRuntimeTxd() return 'txd' end
function CreateDui() return 'dui' end
function GetDuiHandle(d) return d end
function CreateRuntimeTextureFromDuiHandle() end
function SetDuiUrl() end
function SendDuiMessage(d, m) end
function DestroyDui() end
function IsDuiAvailable() return true end
local now = 1000
function GetGameTimer() return now end
-- scripted keys
local justPressed, pressed = {}, {}
function IsDisabledControlJustPressed(_, k) return justPressed[k] == true end
function IsDisabledControlPressed(_, k) return pressed[k] == true or justPressed[k] == true end
local kbText
function DisplayOnscreenKeyboard() end
function UpdateOnscreenKeyboard() return kbText and 1 or 2 end
function GetOnscreenKeyboardResult() return kbText end

TVLocale = dofile('shared/locale.lua')
TVCore, TVQuad = dofile('shared/core.lua'), dofile('shared/quad.lua')
TVToolEdit, TVToolState = dofile('shared/tooledit.lua'), dofile('shared/toolstate.lua')
TVDui = dofile('client/dui.lua')
assert(loadfile('client/main.lua'))()
assert(loadfile('client/tvtool.lua'))()

local function frame() now = now + 16; for _, co in ipairs(threads) do if coroutine.status(co) == 'suspended' then assert(coroutine.resume(co)) end end end
local function press(key) justPressed[key] = true; frame(); justPressed[key] = nil; frame() end
local KEY = { E = 38, ENTER = 191, BACK = 177, X = 73, Q = 44, C = 26, R = 45, UP = 172, DOWN = 173, LEFT = 174, RIGHT = 175 }

-- not admin: nothing starts
commands['tvtool'](nil, { 'world' }); handlers['ziks-tv:admin'](false); for _ = 1, 3 do frame() end
assert(#server == 1 and server[1][1] == 'ziks-tv:requestAdmin', 'only the admin request went out')

-- admin: tool runs, aim + select + nudge right + save
commands['tvtool'](nil, { 'world' }); handlers['ziks-tv:admin'](true); for _ = 1, 3 do frame() end
press(KEY.ENTER)             -- select 101 (prop_tv_flat_01, unsaved -> starts from the guess)
press(KEY.RIGHT)             -- move mode: x + 1 cm
press(KEY.ENTER)             -- save (the tool stays open for the next model)
local saved
for _, e in ipairs(server) do if e[1] == 'ziks-tv:saveScreen' then saved = e end end
assert(saved and saved[2] == 'prop_tv_flat_01', 'save event sent for the aimed model')
assert(math.abs(saved[3].x - 0.01) < 1e-9 and math.abs(saved[3].y - (-0.05)) < 1e-9 and saved[3].w < 1.6, 'spec = guess + nudge')
local printed = false; for _, p in ipairs(prints) do if p:match('prop_tv_flat_01 = { x = 0.01') then printed = true end end
assert(printed, 'config line printed to the console')

-- saving returns to aiming; X closes the tool; it can run again (running flag released) and X cancels without saving
press(KEY.X)
local before = #server
commands['tvtool'](nil, { 'world' }); handlers['ziks-tv:admin'](true); for _ = 1, 3 do frame() end
press(KEY.ENTER); press(KEY.X); press(KEY.X)
for i = before + 1, #server do assert(server[i][1] ~= 'ziks-tv:saveScreen', 'cancel never saves') end

-- unknown prop: Enter asks for the name; a name that matches the aimed hash registers the model
aimed = 102
commands['tvtool'](nil, { 'world' }); handlers['ziks-tv:admin'](true); for _ = 1, 3 do frame() end
kbText = 'wrong_name'; press(KEY.ENTER)
assert(TVClient.modelName(joaat('prop_mystery_tv')) == nil, 'a name that does not match the hash is rejected')
kbText = 'prop_mystery_tv'; press(KEY.ENTER)
assert(TVClient.modelName(joaat('prop_mystery_tv')) == 'prop_mystery_tv', 'matching name registered')
press(KEY.X)

-- spawn workflow: nothing aimed -> arrows pick a model, Enter spawns a copy in front of the player, save deletes it and moves on
aimed = nil
server = {}
commands['tvtool'](nil, { 'world' }); handlers['ziks-tv:admin'](true); for _ = 1, 3 do frame() end
press(KEY.RIGHT)                                  -- list: 01 -> 02
press(KEY.ENTER)                                  -- spawn prop_tv_flat_02
assert(#spawnedEnts == 1 and ents[spawnedEnts[1]].model == 'prop_tv_flat_02', 'the picked model was spawned')
local sp = ents[spawnedEnts[1]]
assert(sp.frozen == true and sp.collision == false and sp.heading == 270.0, 'frozen, no collision, facing the player')
press(KEY.RIGHT)                                  -- edit: x + 1 cm
press(KEY.ENTER)                                  -- save
local sv; for _, e in ipairs(server) do if e[1] == 'ziks-tv:saveScreen' then sv = e end end
assert(sv and sv[2] == 'prop_tv_flat_02' and math.abs(sv[3].x - 0.01) < 1e-9, 'saved for the spawned model')
assert(deleted[#deleted] == spawnedEnts[1] and ents[spawnedEnts[1]] == nil, 'the spawned prop is deleted after saving')
press(KEY.ENTER)                                  -- aiming again: the list advanced to the next unsaved model (03, since 02 is done)
assert(#spawnedEnts == 2 and ents[spawnedEnts[2]].model == 'prop_tv_flat_03', 'Enter spawns the next model without picking it')
press(KEY.X)                                      -- cancel the edit: no save, prop deleted
assert(ents[spawnedEnts[2]] == nil, 'cancel deletes the spawned prop')
local saves = 0; for _, e in ipairs(server) do if e[1] == 'ziks-tv:saveScreen' then saves = saves + 1 end end
assert(saves == 1, 'cancel saved nothing')
press(KEY.X)                                      -- closes the tool

-- a model that does not exist in the game files is reported, nothing spawned
modelOk = false
local n0, notes0 = #spawnedEnts, #notes
commands['tvtool'](nil, { 'world' }); handlers['ziks-tv:admin'](true); for _ = 1, 3 do frame() end
press(KEY.ENTER)
assert(#spawnedEnts == n0 and #notes > notes0, 'missing model: notified, nothing spawned')
press(KEY.X); modelOk = true

-- closing the tool while editing a spawned prop deletes it too; /tvtool <model> starts on that model
commands['tvtool'](nil, { 'world', 'prop_tv_flat_03' }); handlers['ziks-tv:admin'](true); for _ = 1, 3 do frame() end
press(KEY.ENTER)
local lastEnt = spawnedEnts[#spawnedEnts]; assert(ents[lastEnt].model == 'prop_tv_flat_03', '/tvtool <model> starts on that model')
press(KEY.X); assert(ents[lastEnt] == nil, 'cancelling an edit never leaves the helper prop behind')
press(KEY.X)
realprint("tvtool run tests passed")
