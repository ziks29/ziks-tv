-- TVClient.notify / TVClient.ox: ox_lib when running, native otherwise
local native = {}
Config = { UseOxLib = true }
function SetNotificationTextEntry() end
function AddTextComponentSubstringPlayerName(m) native[#native + 1] = m end
function DrawNotification() end
function CreateThread() end function RegisterNetEvent() end function RegisterCommand() end function RegisterNUICallback() end
function AddEventHandler() end function GetCurrentResourceName() return 'ziks-tv' end
local oxCalls, state = {}, 'missing'
function GetResourceState() return state end
exports = { ox_lib = { notify = function(_, d) oxCalls[#oxCalls + 1] = d end } }
-- load only the notify helpers out of main.lua
local src = io.open('client/main.lua'):read('*a')
local a = src:find('%-%- ox_lib is optional', 1)
local b = src:find('-- ===== screens =====', 1, true)
TVClient = {}; local M = TVClient
Config.Locale = 'en'; TVLocale = dofile('shared/locale.lua')
assert(load(src:sub(a, b - 1), 'notify', 't', setmetatable({ M = M, Config = Config, GetResourceState = GetResourceState, exports = exports, pcall = pcall, tostring = tostring, type = type,
    SetNotificationTextEntry = SetNotificationTextEntry, AddTextComponentSubstringPlayerName = AddTextComponentSubstringPlayerName, DrawNotification = DrawNotification }, { __index = _G })))()
M.notify('ziks-tv: admin only'); assert(#native == 1 and native[1] == 'admin only' and #oxCalls == 0, 'ox_lib not running: native, prefix stripped')
state = 'started'; M.notify('ziks-tv: the TV did not respond')
assert(#oxCalls == 1 and oxCalls[1].description == 'the TV did not respond' and oxCalls[1].title == 'TV' and #native == 1, 'ox_lib running: ox notification')
Config.UseOxLib = false; M.notify('x'); assert(#native == 2, 'disabled in config: native')
Config.UseOxLib = true; exports.ox_lib.notify = function() error('boom') end; M.notify('y'); assert(#native == 3, 'ox_lib error: falls back to native')
Config.UseOxLib = false; Config.Locale = 'ru'; M.notify('ziks-tv: admin only'); assert(native[#native] == 'Только для администраторов', 'Russian notification')
print('notify tests passed')
