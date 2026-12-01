-- Thin wrapper around lua-enet (bundled with LÖVE). Channel 0 = reliable, 1 = unreliable.
local Ser = require "src.serialize"
local ok, enet = pcall(require, "enet")

local Net = {}
Net.__index = Net
Net.available = ok
Net.PORT = 22122

function Net.host(port)
  if not ok then return nil, "lua-enet is not available in this LÖVE build" end
  local h = enet.host_create("*:" .. port, 8, 2)
  if not h then return nil, "Could not open UDP port " .. port .. " (already in use?)" end
  return setmetatable({isHost = true, host = h}, Net)
end

function Net.join(addr, port)
  if not ok then return nil, "lua-enet is not available in this LÖVE build" end
  local h = enet.host_create(nil, 1, 2)
  if not h then return nil, "Could not create network host" end
  local okc, peer = pcall(h.connect, h, addr .. ":" .. port, 2)
  if not okc or not peer then return nil, "Bad address: " .. tostring(addr) end
  return setmetatable({isHost = false, host = h, server = peer}, Net)
end

-- Returns a list of {kind="connect"|"disconnect"|"msg", peer=, msg=}
function Net:poll()
  local events = {}
  if not self.host then return events end
  local ev = self.host:service(0)
  while ev do
    if ev.type == "receive" then
      local msg = Ser.decode(ev.data)
      if type(msg) == "table" then events[#events + 1] = {kind = "msg", peer = ev.peer, msg = msg} end
    elseif ev.type == "connect" then
      events[#events + 1] = {kind = "connect", peer = ev.peer}
    elseif ev.type == "disconnect" then
      events[#events + 1] = {kind = "disconnect", peer = ev.peer}
    end
    ev = self.host:service(0)
  end
  return events
end

local function flags(reliable) return reliable and 0 or 1, reliable and "reliable" or "unreliable" end

function Net:send(peer, msg, reliable)
  local ch, fl = flags(reliable)
  peer:send(Ser.encode(msg), ch, fl)
end

function Net:broadcast(msg, reliable)
  local ch, fl = flags(reliable)
  self.host:broadcast(Ser.encode(msg), ch, fl)
end

function Net:toServer(msg, reliable)
  if self.server then self:send(self.server, msg, reliable) end
end

function Net:close()
  if not self.host then return end
  pcall(function()
    if self.server then self.server:disconnect_now() end
    for i = 1, self.host:peer_count() do
      local p = self.host:get_peer(i)
      if p and p:state() == "connected" then p:disconnect_now() end
    end
    self.host:flush()
    self.host:destroy()
  end)
  self.host = nil
end

-- Best-effort LAN IP lookup (no packets are sent).
function Net.localIP()
  local okS, socket = pcall(require, "socket")
  if not okS then return nil end
  local u = socket.udp()
  if not u then return nil end
  u:setpeername("8.8.8.8", 80)
  local ip = u:getsockname()
  u:close()
  return ip
end

return Net
