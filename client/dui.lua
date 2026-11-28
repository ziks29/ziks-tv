-- ziks-tv DUI pool. A DUI is an off-screen browser whose picture is a texture. They are expensive to
-- build and cheap to re-point, so released browsers are parked on about:blank and reused (max `maxSpare`).
-- Pattern from sd-computers' client/screens/dui.lua; deps injected so it is testable.
TVDui = {}
local M = TVDui
M.__index = M

---@param natives table CreateDui, DestroyDui, SetDuiUrl, GetDuiHandle, CreateRuntimeTxd, CreateRuntimeTextureFromDuiHandle, SendDuiMessage
---@param opts { width: integer, height: integer, maxSpare: integer, txd: string }
function M.new(natives, opts)
    return setmetatable({ n = natives, w = opts.width, h = opts.height, maxSpare = opts.maxSpare or 2,
        txdName = opts.txd, txd = nil, all = {}, spare = {}, made = 0 }, M)
end

function M:acquire(url)
    local b = table.remove(self.spare)
    if b then
        self.n.SetDuiUrl(b.obj, url)
        return b
    end
    self.txd = self.txd or self.n.CreateRuntimeTxd(self.txdName)
    self.made = self.made + 1
    local obj = self.n.CreateDui(url, self.w, self.h)
    b = { obj = obj, txn = 'screen_' .. self.made }
    self.n.CreateRuntimeTextureFromDuiHandle(self.txd, b.txn, self.n.GetDuiHandle(obj))
    self.all[b] = true
    return b
end

function M:release(b)
    if not self.all[b] then return end
    if #self.spare >= self.maxSpare then
        self.all[b] = nil
        self.n.DestroyDui(b.obj)
        return
    end
    self.n.SetDuiUrl(b.obj, 'about:blank')
    self.spare[#self.spare + 1] = b
end

function M:send(b, message)
    if self.all[b] then self.n.SendDuiMessage(b.obj, json.encode(message)) end
end

function M:destroyAll()
    for b in pairs(self.all) do self.n.DestroyDui(b.obj) end
    self.all, self.spare = {}, {}
end

return M
