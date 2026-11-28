-- DUI pool with fake natives (this is NOT a real FiveM run)
local log = {}
local n = 0
local fake = {
    CreateRuntimeTxd = function(name) log[#log + 1] = 'txd:' .. name; return 'txd-handle' end,
    CreateDui = function(url, w, h) n = n + 1; log[#log + 1] = ('create:%s:%dx%d'):format(url, w, h); return 'dui' .. n end,
    GetDuiHandle = function(d) return 'h-' .. d end,
    CreateRuntimeTextureFromDuiHandle = function(txd, name, h) log[#log + 1] = ('tex:%s:%s'):format(name, h) end,
    SetDuiUrl = function(d, url) log[#log + 1] = ('url:%s:%s'):format(d, url) end,
    SendDuiMessage = function(d, m) log[#log + 1] = ('msg:%s:%s'):format(d, m) end,
    DestroyDui = function(d) log[#log + 1] = 'destroy:' .. d end,
}
_G.json = { encode = function(t) return '{"action":"' .. t.action .. '"}' end }
local Pool = dofile('client/dui.lua')
local p = Pool.new(fake, { width = 1280, height = 720, maxSpare = 2, txd = 'ziks_tv_screens' })

local a = p:acquire('https://x/a'); assert(a.txn == 'screen_1' and a.obj == 'dui1')
local b = p:acquire('https://x/b'); assert(b.txn == 'screen_2', 'every browser gets its own texture name')
local txds = 0; for _, l in ipairs(log) do if l:match('^txd:') then txds = txds + 1 end end
assert(txds == 1, 'the runtime texture dictionary is made once')
assert(log[2] == 'create:https://x/a:1280x720', 'size comes from the options')

p:release(a); assert(log[#log] == 'url:dui1:about:blank', 'a released browser parks on about:blank (costs nothing)')
local c = p:acquire('https://x/c'); assert(c == a, 'spare is reused instead of building another')
assert(log[#log] == 'url:dui1:https://x/c')

-- the spare cap: only 2 are kept, the rest destroyed
local d = p:acquire('https://x/d'); local e = p:acquire('https://x/e')
p:release(b); p:release(c); p:release(d)
local destroyed = 0; for _, l in ipairs(log) do if l:match('^destroy:') then destroyed = destroyed + 1 end end
assert(destroyed == 1, 'third spare is destroyed, got ' .. destroyed)

p:send(e, { action = 'ping' })
assert(log[#log] == 'msg:' .. e.obj .. ':{"action":"ping"}' or log[#log]:match('^msg:' .. e.obj .. ':'), 'send goes to the right browser')
p:release(e)
p:destroyAll()
local after = 0; for _, l in ipairs(log) do if l:match('^destroy:') then after = after + 1 end end
assert(after >= 4, 'destroyAll destroys every browser (including parked ones)')
p:release(a) -- releasing something already destroyed must not blow up
print('dui tests passed')
