-- /tvtool studio (client/studio.lua) driven end to end with fake natives, a real camera projection for the mouse and
-- scripted keys. NOT a real FiveM run: it proves the logic (spawn high up, drag -> spec, wheel, undo, save + next, cleanup).
local realprint = print
local threads, handlers, commands, server, notes, prints, mappings = {}, {}, {}, {}, {}, {}, {}
Config = { Range = 12.0, MaxScreens = 8, ScreenWidth = 1280, ScreenHeight = 720, MaxSpareDui = 2,
    Candidates = { 'prop_tv_flat_01', 'prop_tv_flat_02', 'prop_tv_flat_03' } }
_G.json = { encode = function(t) return t.action or '{}' end }
GlobalState = setmetatable({}, { __index = function() return nil end })
function AddStateBagChangeHandler() end
function RegisterNetEvent(n, f) handlers[n] = f end
function AddEventHandler(n, f) handlers[n] = f end
function RegisterCommand(n, f) commands[n] = f end
function RegisterKeyMapping(cmd, desc, mapper, key) mappings[cmd] = { mapper, key } end
function TriggerServerEvent(n, ...) server[#server + 1] = { n, ... } end
function GetCurrentResourceName() return 'ziks-tv' end
function joaat(s) local h = 0; for i = 1, #s do h = (h * 31 + s:byte(i)) % 4294967296 end; return h end
function CreateThread(f) threads[#threads + 1] = coroutine.create(f) end
function Wait() coroutine.yield() end
function print(...) prints[#prints + 1] = table.concat({ ... }, ' ') end
function SetNotificationTextEntry() end
function AddTextComponentSubstringPlayerName(m) notes[#notes + 1] = m end
function DrawNotification() end

-- world
local ents, nextEnt, deleted, frozenPed = { [1] = { x = 50, y = 60, z = 30 } }, 100, {}, false
local models = { [joaat('prop_tv_flat_01')] = 'prop_tv_flat_01', [joaat('prop_tv_flat_02')] = 'prop_tv_flat_02', [joaat('prop_tv_flat_03')] = 'prop_tv_flat_03' }
local missing = {}
function PlayerPedId() return 1 end
function GetEntityCoords(e) local t = ents[e]; return { x = t.x, y = t.y, z = t.z } end
function GetGamePool() return {} end
function GetEntityModel(e) return ents[e] and ents[e].hash or 0 end
function DoesEntityExist(e) return ents[e] ~= nil end
function GetEntityType() return 3 end
function IsModelInCdimage(h) return not missing[h] end
function RequestModel() end function HasModelLoaded() return true end function SetModelAsNoLongerNeeded() end
local created = {}
function CreateObjectNoOffset(h, x, y, z) nextEnt = nextEnt + 1; ents[nextEnt] = { hash = h, x = x, y = y, z = z }; created[#created + 1] = nextEnt; return nextEnt end
function DeleteEntity(e) ents[e] = nil; deleted[#deleted + 1] = e end
function SetEntityHeading(e, h) ents[e].heading = h end
function FreezeEntityPosition(e, f) if e == 1 then frozenPed = f else ents[e].frozen = f end end
function SetEntityLodDist() end
function GetModelDimensions() return { x = -0.8, y = -0.05, z = 0 }, { x = 0.8, y = 0.05, z = 0.9 } end
function GetOffsetFromEntityInWorldCoords(e, x, y, z) local t = ents[e]; return { x = t.x + x, y = t.y + y, z = t.z + z } end
function GetFinalRenderedCamCoord() return camPos or { x = 0, y = 0, z = 0 } end
function StartExpensiveSynchronousShapeTestLosProbe() return 1 end
function GetShapeTestResult() return 2, 0, nil, nil, 0 end
function GetAspectRatio() return 16 / 9 end
function GetActiveScreenResolution() return 1920, 1080 end
function GetFrameTime() return 0.016 end
function DrawLine() end function DrawPoly() end function DrawRect() end function DrawLightWithRange() end function DrawSpritePoly() end
function SetTextFont() end function SetTextScale() end function SetTextColour() end function SetTextOutline() end
function SetTextEntry() end function AddTextComponentString() end function DrawText() end
function SetEntityDrawOutline() end function SetEntityDrawOutlineColor() end function SetEntityDrawOutlineShader() end
-- dui
function CreateRuntimeTxd() return 'txd' end function CreateDui() return 'dui' end function GetDuiHandle(d) return d end
function CreateRuntimeTextureFromDuiHandle() end function SetDuiUrl() end function SendDuiMessage() end function DestroyDui() end
function IsDuiAvailable() return true end
-- camera / cursor / radar
local cam, camPos, camRot, rendering, cursor, radar = nil, nil, nil, false, false, true
function CreateCamWithParams(_, x, y, z) cam = { alive = true }; camPos = { x = x, y = y, z = z }; camRot = { 0, 0, 0 }; return 1 end
function SetCamNearClip() end function SetCamActive() end
function SetCamCoord(_, x, y, z) camPos = { x = x, y = y, z = z } end
function SetCamRot(_, rx, ry, rz) camRot = { rx, ry, rz } end
function DoesCamExist() return cam ~= nil and cam.alive end
function DestroyCam() cam.alive = false end
function RenderScriptCams(on) rendering = on end
function IsRadarHidden() return not radar end
function DisplayRadar(on) radar = on end
function EnterCursorMode() cursor = true end
function LeaveCursorMode() cursor = false end
local cur = { x = 960, y = 540 }
function GetNuiCursorPosition() return cur.x, cur.y end
-- keys
local now = 1000
function GetGameTimer() return now end
local justPressed, pressed, normals = {}, {}, {}
function IsDisabledControlJustPressed(_, k) return justPressed[k] == true end
function IsDisabledControlPressed(_, k) return pressed[k] == true or justPressed[k] == true end
function IsControlPressed(_, k) return pressed[k] == true end
function GetDisabledControlNormal(_, k) return normals[k] or 0.0 end
function DisableAllControlActions() end function EnableControlAction() end

TVLocale = dofile('shared/locale.lua')
TVCore, TVQuad = dofile('shared/core.lua'), dofile('shared/quad.lua')
TVToolEdit, TVToolState = dofile('shared/tooledit.lua'), dofile('shared/toolstate.lua')
TVScreener = dofile('shared/screener.lua')
TVDui = dofile('client/dui.lua')
assert(loadfile('client/main.lua'))()
assert(loadfile('client/studio.lua'))()
local S = TVScreener

local function frame() now = now + 16; for _, co in ipairs(threads) do if coroutine.status(co) == 'suspended' then assert(coroutine.resume(co)) end end end
local function frames(n) for _ = 1, n or 1 do frame() end end
local function press(key) justPressed[key] = true; frame(); justPressed[key] = nil; frame() end
local KEY = { ENTER = 191, ESC = 322, Q = 44, E = 38, R = 45, Z = 20, CTRL = 36, SHIFT = 21, RIGHT = 175, UP = 172, G = 47, DEL = 178 }

-- project a world point to window pixels through the CURRENT camera (the inverse of the tool's cursor ray)
local function project(p)
    local rx, _, rz = camRot[1], 0, camRot[3]
    local fwd = S.v(-math.sin(math.rad(rz)) * math.cos(math.rad(rx)), math.cos(math.rad(rz)) * math.cos(math.rad(rx)), math.sin(math.rad(rx)))
    local right = S.unit(S.v(fwd.y, -fwd.x, 0)); local up = S.cross(right, fwd)
    local d = S.sub(p, camPos); local f = S.dot(d, fwd)
    local reach = math.tan(math.rad(35) / 2)
    local x, y = S.dot(d, right) / f, S.dot(d, up) / f
    return (x / (reach * 16 / 9) + 1) / 2 * 1920, (1 - y / reach) / 2 * 1080
end
local function pointOn(propEnt, ax, az, ay) local o = ents[propEnt]; return S.v(o.x + ax, o.y + (ay or -0.05), o.z + az) end
-- (the camera eases towards the box's middle: let it settle so the pixel we point at is where the tool's ray will land)
local function moveCursor(p) cur.x, cur.y = project(p) end
local function settle() for _ = 1, 40 do frame() end end
local function near(a, b, e) return math.abs(a - b) < (e or 0.004) end
local function sentSaves() local out = {}; for _, e in ipairs(server) do if e[1] == 'ziks-tv:saveScreen' then out[#out + 1] = e end end; return out end

-- ===== it is registered like the real thing: mouse, wheel and model keys are key mappings =====
assert(mappings['+ziks_tv_grab'][2] == 'MOUSE_LEFT' and mappings['+ziks_tv_look'][2] == 'MOUSE_RIGHT')
assert(mappings['ziks_tv_wheel_in'][2] == 'IOM_WHEEL_UP' and mappings['ziks_tv_wheel_out'][2] == 'IOM_WHEEL_DOWN')
assert(mappings['ziks_tv_model_prev'][2] == 'PAGEUP' and mappings['ziks_tv_model_next'][2] == 'PAGEDOWN')

-- ===== start: first model without a screen, high above the map, camera square on, cursor out, player held =====
local run = coroutine.create(function() TVStudio.start() end); threads[#threads + 1] = run
frames(3)
assert(TVStudio.isActive(), 'studio is running')
local p1 = created[1]
assert(ents[p1].hash == joaat('prop_tv_flat_01') and ents[p1].z >= 450 and ents[p1].heading == 0 and ents[p1].frozen, 'prop on its own, far above the map, frozen, not turned')
assert(cam.alive and rendering and cursor and radar == false and frozenPed == true, 'scripted camera, cursor, hidden radar, player held')
assert(camPos.y < ents[p1].y - 0.3 and near(camPos.x, ents[p1].x, 0.01), 'camera in front of the screen (-y), square on')
-- first guess is the middle of the front: a box over the glass already
press(KEY.CTRL) -- harmless key
frames(2)

-- ===== draw a new box corner to corner (press outside the guess) =====
local function down() commands['+ziks_tv_grab']() end
local function up() commands['-ziks_tv_grab']() end
settle(); moveCursor(pointOn(p1, -0.7, 0.85)); frames(2)             -- outside the guess box
down(); frames(2)
moveCursor(pointOn(p1, 0.0, 0.5)); frames(2)
moveCursor(pointOn(p1, 0.7, 0.1)); frames(3)
up(); frames(2)
-- the box is the two corners: width 1.4, height 0.75, middle (0, 0.475)
local saved1
do
    -- read the spec through the print/copy command to get at the studio's current spec
    press(26)                                                  -- C: prints the config line
    local line = prints[#prints]
    local x, y, z, w, h = line:match('x = ([%-%d%.]+), y = ([%-%d%.]+), z = ([%-%d%.]+), w = ([%-%d%.]+), h = ([%-%d%.]+)')
    assert(x, line)
    x, y, z, w, h = tonumber(x), tonumber(y), tonumber(z), tonumber(w), tonumber(h)
    assert(near(w, 1.4) and near(h, 0.75) and near(x, 0.0) and near(z, 0.475) and near(y, -0.05), 'drawn box = the dragged corners: ' .. line)
    saved1 = { x = x, y = y, z = z, w = w, h = h }
end

-- ===== move: press inside, drag 10 cm right =====
settle(); moveCursor(pointOn(p1, 0.0, 0.475)); frames(2)
down(); frames(1); moveCursor(pointOn(p1, 0.1, 0.475)); frames(3); up(); frames(2)
press(26); do local x = tonumber(prints[#prints]:match('x = ([%-%d%.]+)')); assert(near(x, 0.1), 'dragging inside moves the box: ' .. x) end

-- ===== undo (Ctrl+Z) takes the move back =====
pressed[KEY.CTRL] = true; press(KEY.Z); pressed[KEY.CTRL] = nil
press(26); do local x = tonumber(prints[#prints]:match('x = ([%-%d%.]+)')); assert(near(x, 0.0, 0.0006), 'Ctrl+Z undoes the move: ' .. x) end

-- ===== resize: pull the right edge 10 cm out; left edge stays =====
settle(); moveCursor(pointOn(p1, 0.7, 0.475)); frames(2)
down(); frames(1); moveCursor(pointOn(p1, 0.8, 0.475)); frames(3); up(); frames(2)
press(26); do
    local line = prints[#prints]
    local x, w = tonumber(line:match('x = ([%-%d%.]+)')), tonumber(line:match('w = ([%-%d%.]+)'))
    assert(near(w, 1.5) and near(x - w / 2, -0.7), 'right edge pulled out, left edge fixed: ' .. line)
end

-- ===== wheel = depth (toward the viewer is out, 0.5 mm a notch; Shift x10), arrows nudge, Q/E tilt, R turns =====
press(26); local y0 = tonumber(prints[#prints]:match('y = ([%-%d%.]+)'))
commands['ziks_tv_wheel_in'](); frames(2)
press(26); assert(near(tonumber(prints[#prints]:match('y = ([%-%d%.]+)')), y0 + 0.0005, 1e-6), 'wheel in pushes the screen into the prop (+y) 0.5 mm')
pressed[KEY.SHIFT] = true; commands['ziks_tv_wheel_out'](); frames(2); pressed[KEY.SHIFT] = nil
press(26); assert(near(tonumber(prints[#prints]:match('y = ([%-%d%.]+)')), y0 + 0.0005 - 0.005, 1e-6), 'Shift: ten times as far, the other way')
local before = prints[#prints]
press(KEY.RIGHT); press(26); assert(tonumber(prints[#prints]:match('x = ([%-%d%.]+)')) > tonumber(before:match('x = ([%-%d%.]+)')), 'arrow nudges right')
press(KEY.Q); press(26); assert(prints[#prints]:match('tilt = ([%-%d%.]+)'), 'tilt appears in the line')
press(KEY.R); press(26); assert(near(tonumber(prints[#prints]:match('heading = ([%-%d%.]+)')), 90, 0.5), 'R turns the screen 90 degrees')
press(KEY.DEL); press(26); do local l = prints[#prints]; assert(near(tonumber(l:match('heading = ([%-%d%.]+)')), 0, 0.01) and near(tonumber(l:match('tilt = ([%-%d%.]+)')), 0, 0.01) and near(tonumber(l:match('w = ([%-%d%.]+)')), 1.12, 0.001), 'Delete goes back to how the model started: ' .. l) end

-- ===== a click that goes nowhere changes nothing and costs no undo step; turning is undoable =====
settle(); moveCursor(pointOn(p1, 0.0, 0.475)); frames(2)
press(26); local lineA = prints[#prints]
down(); frames(2); up(); frames(2)
press(26); assert(prints[#prints] == lineA, 'a bare click leaves the box as it was')
press(KEY.R); press(26); assert(near(tonumber(prints[#prints]:match('heading = ([%-%d%.]+)')), 90, 0.5))
pressed[KEY.CTRL] = true; press(KEY.Z); pressed[KEY.CTRL] = nil
press(26); assert(prints[#prints] == lineA, 'Ctrl+Z takes the turn back and the bare click left no step of its own')

frames(30)                                                -- past the nudge coalescing window
press(KEY.RIGHT); press(26); assert(prints[#prints] ~= lineA)
settle(); moveCursor(pointOn(p1, 0.0, 0.475)); frames(2); down(); frames(2); up(); frames(2)
pressed[KEY.CTRL] = true; press(KEY.Z); pressed[KEY.CTRL] = nil
press(26); assert(prints[#prints] == lineA, 'the bare click left no undo step: one Ctrl+Z undoes the nudge before it')

-- ===== right mouse held: look around (cursor goes, camera orbits) =====
commands['+ziks_tv_look'](); assert(cursor == false); normals[1] = -1.0; frames(6); normals[1] = 0.0
local c0 = { x = camPos.x, y = camPos.y }
frames(30)
commands['-ziks_tv_look'](); assert(cursor == true, 'cursor comes back')
assert(camPos.x < ents[p1].x - 0.1 or camPos.x > ents[p1].x + 0.1, 'the camera moved round the prop')
press(70)  -- unrelated key: nothing
press(23)  -- F: back to the front view
frames(60)
assert(near(camPos.x, ents[p1].x, 0.02), 'F brings the camera back square on')

-- ===== Enter: saves, deletes the prop, opens the NEXT model without a screen =====
press(KEY.DEL); frames(2)
press(KEY.ENTER)
local sv = sentSaves(); assert(#sv == 1 and sv[1][2] == 'prop_tv_flat_01', 'saved for the model')
assert(TVCore.validSpec(sv[1][3]) and sv[1][3].w > 1.0, 'a valid spec was sent')
assert(ents[p1] == nil, 'the first prop was deleted'); assert(ents[created[2]].hash == joaat('prop_tv_flat_02'), 'the next model is on the stage')
local savedLine = false; for _, p in ipairs(prints) do if p:find('prop_tv_flat_01 = {', 1, true) then savedLine = true end end; assert(savedLine, 'config line printed')

-- ===== a model missing from the game files is skipped with a notification =====
missing[joaat('prop_tv_flat_03')] = true
local n0 = #notes
press(KEY.ENTER)                                          -- save 02: next unsaved is 03 (missing) -> notified; the only other one is 01/02 (done) ...
local sv2 = sentSaves(); assert(#sv2 == 2 and sv2[2][2] == 'prop_tv_flat_02')
local mentioned = false; for i = n0 + 1, #notes do if notes[i]:find('prop_tv_flat_03') then mentioned = true end end
assert(mentioned, 'missing model reported')

-- ===== Escape leaves: prop, camera, cursor, radar and the player are all restored =====
if TVStudio.isActive() then press(KEY.ESC) end
assert(not TVStudio.isActive(), 'studio closed')
assert(cam.alive == false and rendering == false and cursor == false and radar == true and frozenPed == false, 'camera destroyed, cursor left, radar back, player released')
for _, e in ipairs(created) do assert(ents[e] == nil, 'no studio prop is left behind') end

-- ===== starting again works, /tvtool <model> picks the model, Esc in the middle of a drag only cancels the drag =====
missing = {}
frames(2)
threads[#threads + 1] = coroutine.create(function() TVStudio.start('prop_tv_flat_03') end); frames(3)
local pe = created[#created]; assert(ents[pe].hash == joaat('prop_tv_flat_03'), 'start on the requested model')
settle(); moveCursor(pointOn(pe, 0.0, 0.5)); frames(2); down(); frames(1); moveCursor(pointOn(pe, 0.2, 0.5)); frames(3)
press(KEY.ESC); assert(TVStudio.isActive(), 'Esc during a drag cancels the drag, not the tool')
up(); frames(2)
press(26); assert(near(tonumber(prints[#prints]:match('x = ([%-%d%.]+)')), 0.0, 0.0006), 'the cancelled drag changed nothing')
press(KEY.ESC); assert(not TVStudio.isActive(), 'second Esc leaves')

-- the resource stopping while the studio is open also cleans up
threads[#threads + 1] = coroutine.create(function() TVStudio.start('prop_tv_flat_01') end); frames(3)
assert(TVStudio.isActive()); handlers['onResourceStop']('ziks-tv'); frames(2)
assert(not TVStudio.isActive() and radar == true and frozenPed == false and cursor == false, 'onResourceStop cleans up')
realprint('studio tests passed')
