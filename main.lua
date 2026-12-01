-- UMBRA: a roguelike platformer. Run right, outpace the all-consuming darkness, slay the Devourer.
local Game = require "src.game"
local Net = require "src.net"
local D = require "src.data"

Fonts = {}

local state = "menu"           -- menu | joinInput | lobby | play | over
local menu = {sel = 1, items = {"Singleplayer", "Host Co-op", "Join Co-op", "Quit"}, ip = "127.0.0.1", msg = nil}
local lobby = nil              -- {net, isHost, myId, players = {ids}, peers = {[index] = id}, ...}
local game = nil
local overTimer = 0
local titleTime = 0

local SW, SH = 1280, 720

------------------------------------------------------------------------------ helpers
local function leaveToMenu(msg)
  if lobby and lobby.net then lobby.net:close() end
  lobby, game = nil, nil
  state = "menu"
  menu.msg = msg
  love.mouse.setVisible(true)
end

local function startGame(seed, ids, localId, isHost, net)
  game = Game.new({seed = seed, ids = ids, localId = localId, isHost = isHost, net = net})
  state = "play"
  overTimer = 0
  love.mouse.setVisible(false)
end

local function newSeed() return love.math.random(1, 2147483646) end

local function broadcastLobby()
  lobby.net:broadcast({t = "lobby", players = lobby.players}, true)
end

local function hostStart()
  local seed = newSeed()
  local ids = {}
  for i, id in ipairs(lobby.players) do ids[i] = id end
  lobby.net:broadcast({t = "start", seed = seed, ids = ids}, true)
  startGame(seed, ids, 1, true, lobby.net)
end

local function hostLobby()
  local net, err = Net.host(Net.PORT)
  if not net then menu.msg = err; return end
  lobby = {net = net, isHost = true, myId = 1, players = {1}, peers = {}, nextId = 2, ip = Net.localIP()}
  state = "lobby"
end

local function joinLobby(ip)
  local net, err = Net.join(ip, Net.PORT)
  if not net then menu.msg = err; state = "menu"; return end
  lobby = {net = net, isHost = false, players = {}, status = "Connecting to " .. ip .. " ...", t = 0, ip = ip}
  state = "lobby"
end

local function activate(i)
  local item = menu.items[i]
  menu.msg = nil
  if item == "Singleplayer" then startGame(newSeed(), {1}, 1, true, nil)
  elseif item == "Host Co-op" then hostLobby()
  elseif item == "Join Co-op" then state = "joinInput"
  elseif item == "Quit" then love.event.quit() end
end

------------------------------------------------------------------------------ networking pump
local function hostEvent(ev)
  local key = ev.peer and ev.peer:index()
  if ev.kind == "connect" then
    if state ~= "lobby" or #lobby.players >= 4 then ev.peer:disconnect(); return end
    local id = lobby.nextId
    lobby.nextId = id + 1
    lobby.peers[key] = id
    lobby.players[#lobby.players + 1] = id
    lobby.net:send(ev.peer, {t = "welcome", id = id}, true)
    broadcastLobby()
  elseif ev.kind == "disconnect" then
    local id = lobby.peers[key]
    if id then
      lobby.peers[key] = nil
      for i, pid in ipairs(lobby.players) do if pid == id then table.remove(lobby.players, i); break end end
      if game then game:removePlayer(id) end
      broadcastLobby()
    end
  elseif ev.kind == "msg" then
    local id = lobby.peers[key]
    if id and game and state ~= "lobby" then game:onMessage(ev.msg, id) end
  end
end

local function clientEvent(ev)
  if ev.kind == "connect" then
    lobby.connected = true
    lobby.status = "Connected! Waiting for the host to start..."
    lobby.net:toServer({t = "hello"}, true)
  elseif ev.kind == "disconnect" then
    leaveToMenu(lobby.connected and "Disconnected from host." or "Could not connect to host.")
  elseif ev.kind == "msg" then
    local m = ev.msg
    if m.t == "welcome" then lobby.myId = m.id
    elseif m.t == "lobby" then lobby.players = type(m.players) == "table" and m.players or {}
    elseif m.t == "start" then
      if lobby.myId and type(m.ids) == "table" and type(m.seed) == "number" then
        startGame(m.seed, m.ids, lobby.myId, false, lobby.net)
      end
    elseif game then
      game:onMessage(m)
    end
  end
end

local function pumpNet()
  if not lobby or not lobby.net then return end
  for _, ev in ipairs(lobby.net:poll()) do
    if lobby.isHost then hostEvent(ev) else clientEvent(ev) end
    if not lobby then return end
  end
end

------------------------------------------------------------------------------ LÖVE callbacks
function love.load()
  if love.system.getOS() == "Web" then
    -- the browser build has no UDP networking (and can't quit), so offer singleplayer only
    menu.items = {"Singleplayer"}
    menu.web = true
  end
  love.graphics.setDefaultFilter("linear", "linear")
  Fonts.tiny = love.graphics.newFont(12)
  Fonts.small = love.graphics.newFont(15)
  Fonts.med = love.graphics.newFont(22)
  Fonts.big = love.graphics.newFont(38)
  Fonts.title = love.graphics.newFont(96)
  love.keyboard.setKeyRepeat(true)
end

function love.update(dt)
  dt = math.min(dt, 1 / 30)
  titleTime = titleTime + dt
  if state == "lobby" or state == "play" or state == "over" then pumpNet() end
  if state == "lobby" and lobby and not lobby.isHost and not lobby.connected then
    lobby.t = lobby.t + dt
    if lobby.t > 8 then leaveToMenu("Could not reach " .. lobby.ip .. " (is the host running? UDP " .. Net.PORT .. ")") end
  end
  if state == "play" and game then
    local mx, my = love.mouse.getPosition()
    local kd = love.keyboard.isDown
    local inp = {
      left = kd("a"), right = kd("d"), down = kd("s"), jumpHeld = kd("w") or kd("space"),
      fire = love.mouse.isDown(1), mx = mx + game.cam.x, my = my + game.cam.y,
    }
    if game.menuOpen then inp = {mx = inp.mx, my = inp.my} end
    game.paused = game.menuOpen and not game.multiplayer
    game:update(dt, inp)
    if game.result then
      overTimer = overTimer + dt
      if overTimer > 2.5 then state = "over"; love.mouse.setVisible(true) end
    end
  end
end

local function drawButton(text, x, y, w, h, hot)
  local g = love.graphics
  g.setColor(hot and {0.3, 0.22, 0.42} or {0.13, 0.11, 0.2})
  g.rectangle("fill", x, y, w, h, 10, 10)
  g.setColor(hot and {1, 0.85, 0.5} or {0.5, 0.45, 0.65})
  g.setLineWidth(2)
  g.rectangle("line", x, y, w, h, 10, 10)
  g.setLineWidth(1)
  g.setFont(Fonts.med)
  g.setColor(1, 1, 1)
  g.printf(text, x, y + h / 2 - 13, w, "center")
end

local function menuButtonRect(i) return SW / 2 - 170, 330 + (i - 1) * 70, 340, 54 end

local function drawTitleBackdrop()
  local g = love.graphics
  for i = 0, 11 do
    local t = i / 11
    g.setColor(0.03 + t * 0.05, 0.025 + t * 0.02, 0.08 + t * 0.07)
    g.rectangle("fill", 0, i * 60, SW, 61)
  end
  local edge = 240 + math.sin(titleTime * 0.7) * 30
  g.setColor(0, 0, 0)
  g.rectangle("fill", 0, 0, edge, SH)
  for y = 0, SH, 24 do
    local o1 = math.sin(y * 0.031 + titleTime * 2.7) * 18
    local o2 = math.sin((y + 24) * 0.031 + titleTime * 2.7) * 18
    g.polygon("fill", edge - 1, y, edge + o1, y, edge + o2, y + 24, edge - 1, y + 24)
  end
  g.setColor(0.9, 0.1, 0.25, 0.8)
  g.ellipse("fill", 120, 300, 7, 3)
  g.ellipse("fill", 142, 300, 7, 3)
end

function love.draw()
  local g = love.graphics
  if state == "play" and game then game:draw(); return end

  drawTitleBackdrop()
  g.setFont(Fonts.title)
  g.setColor(0.85, 0.75, 1)
  g.printf("UMBRA", 0, 110, SW, "center")
  g.setFont(Fonts.med)
  g.setColor(0.7, 0.65, 0.85)
  g.printf("Outrun the all-consuming dark", 0, 225, SW, "center")

  local mx, my = love.mouse.getPosition()
  if state == "menu" then
    for i, item in ipairs(menu.items) do
      local x, y, w, h = menuButtonRect(i)
      local hot = (mx >= x and mx <= x + w and my >= y and my <= y + h) or menu.sel == i
      drawButton(item, x, y, w, h, hot)
    end
    if menu.web then
      g.setFont(Fonts.small)
      g.setColor(0.7, 0.65, 0.85)
      g.printf("Browser version: singleplayer only. Download the desktop build for online co-op.", 0, 420, SW, "center")
    end
    if menu.msg then
      g.setFont(Fonts.small)
      g.setColor(1, 0.5, 0.5)
      g.printf(menu.msg, 0, 630, SW, "center")
    end
    g.setFont(Fonts.tiny)
    g.setColor(0.6, 0.6, 0.7)
    g.printf("WASD move/jump/drop  -  Mouse aim, LMB shoot  -  RMB or Shift skill  -  Q / wheel / 1-2 swap weapon", 0, 680, SW, "center")
  elseif state == "joinInput" then
    g.setFont(Fonts.med)
    g.setColor(1, 1, 1)
    g.printf("Host IP address:", 0, 330, SW, "center")
    g.setColor(0.13, 0.11, 0.2)
    g.rectangle("fill", SW / 2 - 200, 370, 400, 50, 8, 8)
    g.setColor(1, 0.85, 0.5)
    local caret = math.floor(titleTime * 2) % 2 == 0 and "_" or ""
    g.printf(menu.ip .. caret, SW / 2 - 200, 382, 400, "center")
    g.setFont(Fonts.small)
    g.setColor(0.7, 0.7, 0.8)
    g.printf("Enter to connect  -  Esc to go back", 0, 440, SW, "center")
  elseif state == "lobby" and lobby then
    g.setFont(Fonts.med)
    g.setColor(1, 1, 1)
    if lobby.isHost then
      g.printf("Hosting co-op lobby", 0, 300, SW, "center")
      g.setFont(Fonts.small)
      g.setColor(0.8, 0.8, 0.9)
      g.printf("Friends join with your IP: " .. (lobby.ip or "?") .. "   (UDP port " .. Net.PORT .. ")", 0, 338, SW, "center")
    else
      g.printf(lobby.status or "", 0, 300, SW, "center")
    end
    for i, id in ipairs(lobby.players) do
      local c = D.playerColors[id] or {1, 1, 1}
      g.setColor(c)
      g.rectangle("fill", SW / 2 - 90, 380 + (i - 1) * 40, 24, 28, 5, 5)
      g.setFont(Fonts.med)
      g.print("Player " .. id .. ((id == (lobby.myId or 1) and " (you)") or ""), SW / 2 - 55, 380 + (i - 1) * 40)
    end
    g.setFont(Fonts.small)
    g.setColor(0.7, 0.7, 0.8)
    if lobby.isHost then
      g.printf("Enter to start (" .. #lobby.players .. "/4)  -  Esc to cancel", 0, 560, SW, "center")
    else
      g.printf("Esc to leave", 0, 560, SW, "center")
    end
  elseif state == "over" and game then
    g.setColor(0, 0, 0, 0.5)
    g.rectangle("fill", 0, 300, SW, 300)
    local win = game.result == "win"
    g.setFont(Fonts.big)
    g.setColor(win and {1, 0.9, 0.55} or {0.85, 0.3, 0.45})
    g.printf(win and "You escaped the dark" or "Consumed by the dark", 0, 320, SW, "center")
    g.setFont(Fonts.med)
    g.setColor(1, 1, 1)
    local L = game.level
    local pct = math.floor(math.min(1, game.me.x / L.arenaX) * 100)
    local t = game.endTime or game.time
    g.printf(string.format("Time %d:%02d    Kills %d    Distance %d%%", math.floor(t / 60), math.floor(t % 60), game.kills, pct), 0, 390, SW, "center")
    if #game.me.perks > 0 then
      local names = {}
      for _, id in ipairs(game.me.perks) do for _, pk in ipairs(D.perks) do if pk.id == id then names[#names + 1] = pk.name end end end
      g.setFont(Fonts.small)
      g.setColor(1, 0.85, 0.55)
      g.printf("Boons: " .. table.concat(names, ", "), 0, 430, SW, "center")
    end
    g.setFont(Fonts.small)
    g.setColor(0.75, 0.75, 0.85)
    local canRestart = not lobby or lobby.isHost
    g.printf(canRestart and "Enter - new run (new level)     Esc - title" or "Waiting for the host to start a new run...     Esc - leave", 0, 520, SW, "center")
  end
end

function love.keypressed(key)
  if state == "menu" then
    if key == "w" or key == "up" then menu.sel = (menu.sel - 2) % #menu.items + 1
    elseif key == "s" or key == "down" then menu.sel = menu.sel % #menu.items + 1
    elseif key == "return" or key == "space" then activate(menu.sel)
    elseif key == "escape" then love.event.quit() end
  elseif state == "joinInput" then
    if key == "backspace" then menu.ip = menu.ip:sub(1, -2)
    elseif key == "return" then joinLobby(menu.ip)
    elseif key == "escape" then state = "menu" end
  elseif state == "lobby" then
    if key == "escape" then leaveToMenu()
    elseif key == "return" and lobby.isHost then hostStart() end
  elseif state == "play" then
    if key == "escape" and not game.perkChoice then game.menuOpen = not game.menuOpen
    elseif game.menuOpen and key == "q" then leaveToMenu()
    elseif not game.menuOpen then game:keypressed(key) end
  elseif state == "over" then
    if key == "escape" then leaveToMenu()
    elseif key == "return" then
      if not lobby then startGame(newSeed(), {1}, 1, true, nil)
      elseif lobby.isHost then hostStart() end
    end
  end
end

function love.textinput(t)
  if state == "joinInput" and #menu.ip < 64 and t:match("^[%w%.%-:]+$") then menu.ip = menu.ip .. t end
end

function love.mousepressed(x, y, button)
  if state == "menu" and button == 1 then
    for i = 1, #menu.items do
      local bx, by, bw, bh = menuButtonRect(i)
      if x >= bx and x <= bx + bw and y >= by and y <= by + bh then activate(i); return end
    end
  elseif state == "play" and game and not game.menuOpen then
    game:mousepressed(x, y, button)
  end
end

function love.mousemoved(x, y)
  if state == "menu" then
    for i = 1, #menu.items do
      local bx, by, bw, bh = menuButtonRect(i)
      if x >= bx and x <= bx + bw and y >= by and y <= by + bh then menu.sel = i end
    end
  end
end

function love.wheelmoved(x, y)
  if state == "play" and game then game:wheelmoved(x, y) end
end

function love.quit()
  if lobby and lobby.net then lobby.net:close() end
end
