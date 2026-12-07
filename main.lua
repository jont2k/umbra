-- UMBRA: a high-fantasy roguelike platformer. Run right, outpace the Gloom, quench the Hollow Sun.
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

-- Saved progress: the furthest chapter reached unlocks it as a starting point.
local Progress = {best = 1, wins = 0}
local chosenStage = 1
local function loadProgress()
  if not love.filesystem or not love.filesystem.getInfo or not love.filesystem.getInfo("progress.txt") then return end
  local data = love.filesystem.read("progress.txt") or ""
  Progress.best = math.max(1, math.min(#D.stages, tonumber(data:match("best=(%d+)")) or 1))
  Progress.wins = tonumber(data:match("wins=(%d+)")) or 0
end
local function saveProgress()
  if love.filesystem and love.filesystem.write then
    pcall(love.filesystem.write, "progress.txt", "best=" .. Progress.best .. "\nwins=" .. Progress.wins .. "\n")
  end
end

------------------------------------------------------------------------------ helpers
local function leaveToMenu(msg)
  if lobby and lobby.net then lobby.net:close() end
  lobby, game = nil, nil
  state = "menu"
  menu.msg = msg
  love.mouse.setVisible(true)
end

local function startGame(seed, ids, localId, isHost, net, startStage)
  game = Game.new({seed = seed, ids = ids, localId = localId, isHost = isHost, net = net, startStage = startStage or 1})
  game.recordedWin = false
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
  lobby.net:broadcast({t = "start", seed = seed, ids = ids, sg = chosenStage}, true)
  startGame(seed, ids, 1, true, lobby.net, chosenStage)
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
  if item == "Singleplayer" then
    if Progress.best > 1 then state = "canto"; chosenStage = math.min(chosenStage, Progress.best)
    else startGame(newSeed(), {1}, 1, true, nil, 1) end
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
        local sg = tonumber(m.sg) or 1
        if not D.stages[sg] then sg = 1 end
        startGame(m.seed, m.ids, lobby.myId, false, lobby.net, sg)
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
  local body, caps, uncial = "assets/fonts/AlegreyaSans-Medium.ttf", "assets/fonts/AlegreyaSC-Medium.ttf", "assets/fonts/UncialAntiqua-Regular.ttf"
  Fonts.tiny = love.graphics.newFont(body, 16)
  Fonts.small = love.graphics.newFont(body, 19)
  Fonts.med = love.graphics.newFont(caps, 25)
  Fonts.cinzel = love.graphics.newFont(caps, 21)
  Fonts.big = love.graphics.newFont(uncial, 42)
  Fonts.title = love.graphics.newFont(uncial, 128)
  love.keyboard.setKeyRepeat(true)
  loadProgress()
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
    if game.stage > Progress.best then Progress.best = game.stage; saveProgress() end
    if game.result == "win" and not game.recordedWin then
      game.recordedWin = true
      Progress.wins = Progress.wins + 1
      saveProgress()
    end
    if game.result then
      overTimer = overTimer + dt
      if overTimer > 2.5 then state = "over"; love.mouse.setVisible(true) end
    end
  end
end

local function drawButton(text, x, y, w, h, hot)
  local g = love.graphics
  Game.panel(x, y - (hot and 3 or 0), w, h)
  g.setFont(Fonts.cinzel)
  g.setColor(hot and D.sodium or D.paper)
  g.printf(text:upper(), x, y + h / 2 - 12 - (hot and 3 or 0), w, "center")
  if hot then
    g.setColor(D.sodium)
    g.polygon("fill", x + 16, y + h / 2 - 3 - 6, x + 26, y + h / 2 - 3, x + 16, y + h / 2 - 3 + 6)
  end
end

local function cantoRect(i)
  local w, gap = 220, 14
  local total = #D.stages * w + (#D.stages - 1) * gap
  return SW / 2 - total / 2 + (i - 1) * (w + gap), 340, w, 180
end

local function menuButtonRect(i) return SW / 2 - 170, 330 + (i - 1) * 70, 340, 54 end

local backdrop
local function drawTitleBackdrop()
  if not backdrop then
    local Level = require "src.level"
    local sd = 1517
    while Level.variantFor(sd + 7919, 1).id ~= "citta" do sd = sd + 1 end
    backdrop = Game.new({seed = sd, ids = {1}, localId = 1, isHost = true})
  end
  backdrop.time = titleTime
  backdrop.cam.x = titleTime * 25 % 4000
  backdrop:drawBackground()
  local g = love.graphics
  local edge = 240 + math.sin(titleTime * 0.7) * 30
  g.setColor(0.03, 0.01, 0.05)
  g.rectangle("fill", 0, 0, edge, SH)
  for y = 0, SH, 24 do
    local o1 = math.sin(y * 0.031 + titleTime * 2.7) * 18
    local o2 = math.sin((y + 24) * 0.031 + titleTime * 2.7) * 18
    g.polygon("fill", edge - 1, y, edge + o1, y, edge + o2, y + 24, edge - 1, y + 24)
  end
  g.setColor(0.8, 0.5, 1, 0.9)
  g.ellipse("fill", 120, 300, 4, 2.5)
  g.ellipse("fill", 138, 300, 4, 2.5)
end

local function shadowText(text, y, font, col)
  local g = love.graphics
  g.setFont(font)
  g.setColor(0, 0, 0, 0.85)
  g.printf(text, 3, y + 3, SW, "center")
  g.setColor(col)
  g.printf(text, 0, y, SW, "center")
end

function love.draw()
  local g = love.graphics
  if state == "play" and game then game:draw(); return end

  drawTitleBackdrop()
  shadowText("UMBRA", 86, Fonts.title, D.sodium)
  shadowText("THE GLOOM RISES  ·  OUTRUN IT", 232, Fonts.med, D.paper)

  local mx, my = love.mouse.getPosition()
  if state == "menu" then
    for i, item in ipairs(menu.items) do
      local x, y, w, h = menuButtonRect(i)
      local hot = (mx >= x and mx <= x + w and my >= y and my <= y + h) or menu.sel == i
      drawButton(item, x, y, w, h, hot)
    end
    if menu.web then
      shadowText("Browser version: singleplayer only. Download the desktop build for online co-op.", 420, Fonts.small, D.paper)
    end
    if menu.msg then
      shadowText(menu.msg, 630, Fonts.small, {1, 0.6, 0.5})
    end
    shadowText("WASD move · jump · drop    LMB strike / shoot    RMB / F parry    Shift roll    E spell    Q trade    F3 hitboxes", 676, Fonts.small, D.paper)
  elseif state == "canto" then
    shadowText("CHOOSE WHERE YOUR TALE BEGINS", 292, Fonts.cinzel, D.paper)
    for i, st in ipairs(D.stages) do
      local x, y, w, h = cantoRect(i)
      local open = i <= Progress.best
      local hot = open and ((mx >= x and mx <= x + w and my >= y and my <= y + h) or chosenStage == i)
      Game.panel(x, y - (hot and 4 or 0), w, h, open and 1 or 0.5)
      y = y - (hot and 4 or 0)
      g.setFont(Fonts.cinzel)
      g.setColor(open and (hot and D.sodium or D.paper) or {0.45, 0.45, 0.45})
      g.printf(st.name:upper(), x, y + 18, w, "center")
      g.setFont(Fonts.small)
      local vt = {}
      for _, v in ipairs(st.variants) do vt[#vt + 1] = v.title end
      g.printf(open and table.concat(vt, " or ") or "Locked", x + 4, y + 50, w - 8, "center")
      g.setFont(Fonts.tiny)
      g.setColor(0.7, 0.68, 0.62, open and 1 or 0.6)
      g.printf(open and ("Target: " .. D.bossNames[st.boss]) or "Reach it to unlock", x + 8, y + 98, w - 16, "center")
      if open and i > 1 then g.printf("Begin with a random weapon + " .. (i - 1) .. " relic" .. (i > 2 and "s" or ""), x + 8, y + 122, w - 16, "center") end
    end
    shadowText("Click or Enter to begin  ·  A / D to choose  ·  Esc back" .. (Progress.wins > 0 and ("     ·  Hollow Sun quenched " .. Progress.wins .. "x") or ""), 560, Fonts.small, D.paper)
  elseif state == "joinInput" then
    Game.panel(SW / 2 - 260, 310, 520, 170)
    g.setFont(Fonts.cinzel)
    g.setColor(D.paper)
    g.printf("HOST IP ADDRESS", 0, 330, SW, "center")
    g.setColor(0.06, 0.06, 0.07)
    g.rectangle("fill", SW / 2 - 200, 370, 400, 46, 3, 3)
    g.setFont(Fonts.med)
    g.setColor(D.sodium)
    local caret = math.floor(titleTime * 2) % 2 == 0 and "_" or ""
    g.printf(menu.ip .. caret, SW / 2 - 200, 378, 400, "center")
    g.setFont(Fonts.small)
    g.setColor(0.7, 0.68, 0.62)
    g.printf("Enter to connect  ·  Esc to go back", 0, 432, SW, "center")
  elseif state == "lobby" and lobby then
    Game.panel(SW / 2 - 330, 290, 660, 300)
    g.setFont(Fonts.cinzel)
    g.setColor(D.paper)
    if lobby.isHost then
      g.printf("GATHERING A FELLOWSHIP", 0, 308, SW, "center")
      g.setFont(Fonts.small)
      g.setColor(0.7, 0.68, 0.62)
      g.printf("Friends join with your IP: " .. (lobby.ip or "?") .. "   (UDP port " .. Net.PORT .. ")", 0, 340, SW, "center")
    else
      g.printf(lobby.status or "", 0, 308, SW, "center")
    end
    for i, id in ipairs(lobby.players) do
      local c = D.playerColors[id] or {1, 1, 1}
      g.setColor(c)
      g.rectangle("fill", SW / 2 - 90, 380 + (i - 1) * 40, 24, 28, 5, 5)
      g.setFont(Fonts.med)
      g.setColor(D.paper)
      g.print("Player " .. id .. ((id == (lobby.myId or 1) and " (you)") or ""), SW / 2 - 55, 378 + (i - 1) * 40)
    end
    g.setFont(Fonts.small)
    g.setColor(0.7, 0.68, 0.62)
    if lobby.isHost then
      local st = D.stages[chosenStage]
      g.printf("Begin at " .. st.name .. "   (A / D to change)", 0, 525, SW, "center")
      g.printf("Enter to start (" .. #lobby.players .. "/4)  ·  Esc to cancel", 0, 552, SW, "center")
    else
      g.printf("Esc to leave", 0, 550, SW, "center")
    end
  elseif state == "over" and game then
    Game.panel(SW / 2 - 380, 300, 760, 260)
    local win = game.result == "win"
    g.setFont(Fonts.big)
    g.setColor(win and D.sodium or D.signal)
    g.printf(win and "THE DAWN RETURNS" or "LOST TO THE GLOOM", 0, 322, SW, "center")
    g.setFont(Fonts.small)
    g.setColor(0.7, 0.68, 0.62)
    g.printf(win and "The Hollow Sun is quenched. The realm wakes to morning." or "The Gloom swallows all who stop moving.", 0, 372, SW, "center")
    g.setFont(Fonts.med)
    g.setColor(D.paper)
    local L = game.level
    local pct = math.floor(math.min(1, game.me.x / L.endX) * 100)
    local t = game.endTime or game.time
    g.printf(string.format("Reached %s    ·    Time %d:%02d    ·    Foes downed %d    ·    Chapter %d%%", D.stages[game.stage].name, math.floor(t / 60), math.floor(t % 60), game.kills, pct), 0, 410, SW, "center")
    if #game.me.relicList > 0 then
      local names = {}
      for _, id in ipairs(game.me.relicList) do names[#names + 1] = D.relicById[id].name end
      g.setFont(Fonts.small)
      g.setColor(D.teal)
      g.printf("Relics: " .. table.concat(names, ", "), 60, 450, SW - 120, "center")
    end
    g.setFont(Fonts.small)
    g.setColor(0.7, 0.68, 0.62)
    local canRestart = not lobby or lobby.isHost
    g.printf(canRestart and "Enter · new run (new level)     Esc · title" or "Waiting for the host to start a new run...     Esc · leave", 0, 510, SW, "center")
  end
end

function love.keypressed(key)
  if state == "menu" then
    if key == "w" or key == "up" then menu.sel = (menu.sel - 2) % #menu.items + 1
    elseif key == "s" or key == "down" then menu.sel = menu.sel % #menu.items + 1
    elseif key == "return" or key == "space" then activate(menu.sel)
    elseif key == "escape" then love.event.quit() end
  elseif state == "canto" then
    if key == "a" or key == "left" then chosenStage = math.max(1, chosenStage - 1)
    elseif key == "d" or key == "right" then chosenStage = math.min(Progress.best, chosenStage + 1)
    elseif key == "return" or key == "space" then startGame(newSeed(), {1}, 1, true, nil, chosenStage)
    elseif key == "escape" then state = "menu" end
  elseif state == "joinInput" then
    if key == "backspace" then menu.ip = menu.ip:sub(1, -2)
    elseif key == "return" then joinLobby(menu.ip)
    elseif key == "escape" then state = "menu" end
  elseif state == "lobby" then
    if key == "escape" then leaveToMenu()
    elseif key == "return" and lobby.isHost then hostStart()
    elseif lobby.isHost and (key == "a" or key == "left") then chosenStage = math.max(1, chosenStage - 1)
    elseif lobby.isHost and (key == "d" or key == "right") then chosenStage = math.min(Progress.best, chosenStage + 1) end
  elseif state == "play" then
    if key == "escape" and not game.perkChoice and not game.shop then game.menuOpen = not game.menuOpen
    elseif game.menuOpen and key == "q" then leaveToMenu()
    elseif not game.menuOpen then game:keypressed(key) end
  elseif state == "over" then
    if key == "escape" then leaveToMenu()
    elseif key == "return" then
      if not lobby then startGame(newSeed(), {1}, 1, true, nil, chosenStage)
      elseif lobby.isHost then hostStart() end
    end
  end
end

function love.textinput(t)
  if state == "joinInput" and #menu.ip < 64 and t:match("^[%w%.%-:]+$") then menu.ip = menu.ip .. t end
end

function love.mousepressed(x, y, button)
  if state == "canto" and button == 1 then
    for i = 1, Progress.best do
      local bx, by, bw, bh = cantoRect(i)
      if x >= bx and x <= bx + bw and y >= by and y <= by + bh then chosenStage = i; startGame(newSeed(), {1}, 1, true, nil, i); return end
    end
  end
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
