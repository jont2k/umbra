-- The Hollow Sun: final boss. All attacks show a telegraph (self.teles) before going live (t.on = true).
local U = require "src.util"
local D = require "src.data"

local Boss = {}
Boss.__index = Boss
local TAU = math.pi * 2

function Boss.new(game)
  local L = game.level
  local n = #game.playerList
  local b = setmetatable({}, Boss)
  b.x, b.y, b.r = L.bossX, -100, 62
  b.isBoss, b.kind, b.title = true, "divoratore", D.bossNames.divoratore
  b.homeY = L.arenaY - 250 -- low enough that jump attacks connect
  b.maxHp = math.floor(1600 * (1 + 0.7 * (n - 1)))
  b.hp = b.maxHp
  b.state, b.t, b.phase, b.wave = "intro", 2.2, 1, 1
  b.teles = {}
  b.anim, b.flash, b.vy = 0, 0, 0
  return b
end

function Boss.fromSnap(r)
  local b = setmetatable({r = 62, anim = 0, flash = 0, teles = {}, kind = "divoratore", title = D.bossNames.divoratore, isBoss = true}, Boss)
  b:applySnap(r)
  return b
end

function Boss:applySnap(r)
  if self.hp and r.h < self.hp then self.flash = 0.08 end
  self.x, self.y, self.hp, self.maxHp = r.x, r.y, r.h, r.m
  self.state, self.phase, self.teles = r.s or "idle", r.ph or 1, r.tl or {}
end

function Boss:snap()
  return {k = "divoratore", x = self.x, y = self.y, h = self.hp, m = self.maxHp, s = self.state, ph = self.phase, tl = self.teles}
end

function Boss:vulnerable() return self.state ~= "intro" and self.state ~= "dying" and self.hp > 0 end
function Boss:hitCircles() return {{self.x, self.y, self.r}} end
function Boss:damageMul() return self.state == "stagger" and 1.5 or 1 end
function Boss:onParried(game) if self.state == "slamDrop" then self:stagger(game) end end

-- Parrying the slam knocks the Devourer to the floor, dazed and taking extra damage.
function Boss:stagger(game)
  local L = game.level
  self.state, self.t, self.dur, self.teles, self.vy = "stagger", 2.4, nil, {}, 0
  self.y = L.arenaY - self.r
  game:fxEvent({k = "banner", text = "Staggered! Strike now!"})
  game:fxEvent({k = "shake", a = 12})
end

function Boss:toIdle()
  self.state = "idle"
  self.t = (self.phase == 2 and 0.5 or 0.95) + love.math.random() * 0.5
  self.teles, self.dur = {}, nil
end

function Boss:setupBarrage()
  local n = self.phase == 2 and 16 or 12
  local off = love.math.random() * TAU
  self.teles = {}
  for i = 1, n do
    local a = off + (i - 1) / n * TAU
    self.teles[i] = {k = "circle", x = self.x + math.cos(a) * (self.r + 26), y = self.y + math.sin(a) * (self.r + 26), r = 10, p = 0, a = a}
  end
end

function Boss:setupErupt(game, parity)
  local L = game.level
  self.teles = {}
  local i, seg = 0, 96
  for x = L.arenaX, L.arenaEndX - 1, seg do
    if i % 2 == parity then
      self.teles[#self.teles + 1] = {k = "rect", x = x, y = L.arenaY - 120, w = math.min(seg, L.arenaEndX - x), h = 120, p = 0}
    end
    i = i + 1
  end
end

function Boss:chooseAttack(game)
  local L = game.level
  local pool = {"beam", "slam", "barrage", "erupt"}
  if #game.enemies < 3 then pool[#pool + 1] = "summon" end
  local pick
  for _ = 1, 6 do
    pick = pool[love.math.random(1, #pool)]
    if pick ~= self.last then break end
  end
  self.last = pick
  local target = game:randomAlivePlayer()
  if not target then self:toIdle(); return end
  local k = self.phase == 2 and 0.78 or 1

  if pick == "beam" then
    local base = U.atan2(target:cy() - self.y, target:cx() - self.x)
    local n = self.phase == 2 and 5 or 3
    self.teles = {}
    for i = 1, n do
      local a = base + (i - (n + 1) / 2) * 0.34
      local ex, ey = L:raycast(self.x, self.y, a, 1700)
      self.teles[i] = {k = "line", x1 = self.x, y1 = self.y, x2 = ex, y2 = ey, w = 26, p = 0}
    end
    self.state, self.t, self.dur = "beamTele", 1.05 * k, 1.05 * k
  elseif pick == "slam" then
    self.target = target.id
    self.state, self.t, self.dur = "slamTrack", 0.7, nil
  elseif pick == "barrage" then
    self.wave = 1
    self:setupBarrage()
    self.state, self.t, self.dur = "barrageTele", 0.85 * k, 0.85 * k
  elseif pick == "erupt" then
    self.wave = 1
    self.parity = love.math.random(0, 1)
    self:setupErupt(game, self.parity)
    self.state, self.t, self.dur = "eruptTele", 1.15 * k, 1.15 * k
  elseif pick == "summon" then
    self.teles = {}
    for i = 1, (self.phase == 2 and 3 or 2) do
      self.teles[i] = {k = "circle", x = love.math.random(L.arenaX + 120, L.arenaEndX - 120), y = L.arenaY - 24, r = 32, p = 0}
    end
    self.state, self.t, self.dur = "summonTele", 1.0, 1.0
  end
end

function Boss:update(dt, game)
  local L = game.level
  self.anim = self.anim + dt
  self.flash = math.max(0, self.flash - dt)
  self.t = self.t - dt
  if self.phase == 1 and self.hp <= self.maxHp * 0.5 and self.state ~= "dying" then
    self.phase = 2
    game:fxEvent({k = "shake", a = 14})
    game:fxEvent({k = "banner", text = "The Hollow Sun flares!"})
  end
  if self.dur then
    local p = U.clamp(1 - self.t / self.dur, 0, 1)
    for _, t in ipairs(self.teles) do if not t.on then t.p = p end end
  end
  local st = self.state

  if st == "intro" then
    self.y = U.lerp(self.y, self.homeY, math.min(1, dt * 2))
    if self.t <= 0 then self:toIdle() end

  elseif st == "idle" then
    local p = game:nearestPlayer(self.x, self.y, 99999)
    local tx = U.clamp(p and p:cx() or self.x, L.arenaX + 160, L.arenaEndX - 160)
    self.x = U.approach(self.x, tx, 110 * dt)
    self.y = U.approach(self.y, self.homeY + math.sin(self.anim * 1.6) * 24, 90 * dt)
    if self.t <= 0 then self:chooseAttack(game) end

  elseif st == "beamTele" then
    if self.t <= 0 then
      for _, t in ipairs(self.teles) do t.on = true end
      self.state, self.t, self.dur = "beamFire", 0.45, nil
      game:fxEvent({k = "shake", a = 6})
    end
  elseif st == "beamFire" then
    for _, t in ipairs(self.teles) do game:hurtPlayersNearSegment(t.x1, t.y1, t.x2, t.y2, t.w * 0.5, 22, self) end
    if self.t <= 0 then self:toIdle() end

  elseif st == "slamTrack" then
    local p = game:playerById(self.target)
    if p and p.alive then self.x = U.approach(self.x, U.clamp(p:cx(), L.arenaX + 80, L.arenaEndX - 80), 520 * dt) end
    self.teles = {{k = "rect", x = self.x - self.r, y = self.y + self.r, w = self.r * 2, h = L.arenaY - (self.y + self.r), p = 0.1}}
    if self.t <= 0 then
      self.state, self.t, self.dur = "slamTele", 0.7 * (self.phase == 2 and 0.78 or 1), nil
      self.slamDur = self.t
      self.teles[1].lock = true
    end
  elseif st == "slamTele" then
    self.teles[1].p = U.clamp(1 - self.t / self.slamDur, 0, 1)
    if self.t <= 0 then self.state, self.vy, self.teles = "slamDrop", 0, {} end
  elseif st == "slamDrop" then
    self.vy = self.vy + 4200 * dt
    self.y = self.y + self.vy * dt
    game:hurtPlayersInRect(self.x - self.r, self.y - self.r, self.r * 2, self.r * 2, 30, self)
    if self.state ~= "slamDrop" then return end
    if self.y + self.r >= L.arenaY then
      self.y = L.arenaY - self.r
      game:fxEvent({k = "shake", a = 16})
      game:fxEvent({k = "boom", x = self.x, y = L.arenaY, r = 160})
      if self.phase == 2 then
        game:spawnEnemyShot(self.x - self.r, L.arenaY - 16, math.pi, 300, 16, 14)
        game:spawnEnemyShot(self.x + self.r, L.arenaY - 16, 0, 300, 16, 14)
      end
      self.state, self.t = "slamRecover", 1.3 -- rests on the floor: a window to punish
    end
  elseif st == "stagger" then
    if self.t <= 0 then self.state, self.t = "slamRecover", 0.6 end
  elseif st == "slamRecover" then
    if self.t < 0.6 then self.y = U.lerp(self.y, self.homeY, math.min(1, dt * 4)) end
    if self.t <= 0 then self:toIdle() end

  elseif st == "barrageTele" then
    if self.t <= 0 then
      for _, t in ipairs(self.teles) do game:spawnEnemyShot(t.x, t.y, t.a, 230, 12, 9) end
      if self.phase == 2 and self.wave == 1 then
        self.wave = 2
        self:setupBarrage()
        self.t, self.dur = 0.55, 0.55
      else
        self:toIdle()
      end
    end

  elseif st == "eruptTele" then
    if self.t <= 0 then
      for _, t in ipairs(self.teles) do t.on = true end
      self.state, self.t, self.dur = "eruptOn", 0.5, nil
      game:fxEvent({k = "shake", a = 8})
    end
  elseif st == "eruptOn" then
    for _, t in ipairs(self.teles) do game:hurtPlayersInRect(t.x, t.y, t.w, t.h, 22, self) end
    if self.t <= 0 then
      if self.phase == 2 and self.wave == 1 then
        self.wave = 2
        self:setupErupt(game, 1 - self.parity)
        self.state, self.t, self.dur = "eruptTele", 0.75, 0.75
      else
        self:toIdle()
      end
    end

  elseif st == "summonTele" then
    if self.t <= 0 then
      for _, t in ipairs(self.teles) do game:spawnEnemy("crawler", t.x, L.arenaY) end
      self:toIdle()
    end

  elseif st == "dying" then
    self.y = self.y + 20 * dt
    if love.math.random() < dt * 10 then
      game:fxEvent({k = "boom", x = self.x + love.math.random(-60, 60), y = self.y + love.math.random(-60, 60), r = 70})
    end
    if self.t <= 0 then game:bossDefeated() end
  end
end

-- The Hollow Sun: an eclipsed sun of black glass wreathed in a violet corona, ringed by orbiting
-- sigils, with one great slitted eye that tracks you.
function Boss:draw(game, time)
  local g = love.graphics
  local x, y, r = self.x, self.y, self.r
  local rage = self.phase == 2
  if self.state == "dying" and math.floor(time * 16) % 2 == 0 then return end
  local glow = rage and {1, 0.35, 0.55} or {0.72, 0.45, 1}
  -- corona: flickering rays
  g.setBlendMode("add")
  for k = 0, 23 do
    local a = k / 24 * TAU + time * 0.15
    local len = r + 26 + math.sin(time * 3 + k * 1.7) * 10 + (k % 2) * 14
    g.setColor(glow[1] * 0.25, glow[2] * 0.25, glow[3] * 0.25)
    g.polygon("fill", x + math.cos(a - 0.07) * r, y + math.sin(a - 0.07) * r, x + math.cos(a) * len, y + math.sin(a) * len,
      x + math.cos(a + 0.07) * r, y + math.sin(a + 0.07) * r)
  end
  g.setColor(glow[1] * 0.16, glow[2] * 0.12, glow[3] * 0.16)
  g.circle("fill", x, y, r + 34 + math.sin(time * 3) * 5)
  g.setBlendMode("alpha")
  -- orbiting sigil ring (back half)
  local spin = time * (rage and 1.4 or 0.7)
  g.setColor(D.brass[1], D.brass[2], D.brass[3], 0.55)
  g.setLineWidth(3)
  g.ellipse("line", x, y, r + 30, (r + 30) * 0.35)
  g.setLineWidth(1)
  -- the black orb with a bright rim
  g.setColor(0.04, 0.03, 0.07)
  g.circle("fill", x, y, r)
  g.setColor(glow[1], glow[2], glow[3], 0.9)
  g.setLineWidth(4)
  g.circle("line", x, y, r)
  g.setLineWidth(1)
  g.setColor(1, 0.95, 1, 0.7)
  g.arc("line", "open", x, y, r - 3, math.pi * 1.1, math.pi * 1.5)
  -- cracks of light
  g.setColor(glow[1], glow[2], glow[3], 0.6 + 0.3 * math.sin(time * 5))
  for k = 0, 4 do
    local a = k / 5 * TAU + 0.4
    g.line(x + math.cos(a) * r, y + math.sin(a) * r, x + math.cos(a + 0.15) * r * 0.7, y + math.sin(a + 0.15) * r * 0.7,
      x + math.cos(a - 0.05) * r * 0.5, y + math.sin(a - 0.05) * r * 0.5)
  end
  -- the eye
  local p = game:nearestPlayer(x, y, 99999)
  local ea = p and U.atan2(p:cy() - y, p:cx() - x) or math.pi / 2
  local charging = self.state and self.state:find("Tele") ~= nil
  local dazed = self.state == "stagger"
  local open = dazed and 0.08 or (0.34 + (charging and 0.1 or 0) + math.sin(time * 2) * 0.03)
  g.setColor(0.02, 0.01, 0.03)
  g.ellipse("fill", x, y, r * 0.62, r * (open + 0.08))
  g.setColor(charging and 1 or 0.95, charging and 0.4 or 0.85, charging and 0.3 or 0.55)
  g.ellipse("fill", x, y, r * 0.56, r * open)
  if not dazed then
    local ix, iy = x + math.cos(ea) * r * 0.2, y + math.sin(ea) * r * 0.12
    g.setColor(glow)
    g.circle("fill", ix, iy, r * 0.16)
    g.setColor(0.02, 0.01, 0.03)
    g.ellipse("fill", ix, iy, r * 0.04, r * 0.14)
  else
    g.setColor(1, 0.92, 0.5)
    for i = 0, 3 do
      local a = time * 4 + i * 1.57
      local sx, sy = x + math.cos(a) * (r + 10), y - r - 6 + math.sin(a) * 6
      g.polygon("fill", sx, sy - 4, sx + 1.5, sy - 1.5, sx + 4, sy, sx + 1.5, sy + 1.5, sx, sy + 4, sx - 1.5, sy + 1.5, sx - 4, sy, sx - 1.5, sy - 1.5)
    end
  end
  -- orbiting sigils (front)
  for i = 0, 7 do
    local a = i / 8 * TAU + spin
    local sx, sy = x + math.cos(a) * (r + 30), y + math.sin(a) * (r + 30) * 0.35
    if math.sin(a) > -0.2 then
      g.setColor(D.brass)
      g.polygon("fill", sx, sy - 6, sx + 5, sy, sx, sy + 6, sx - 5, sy)
      g.setColor(glow)
      g.circle("fill", sx, sy, 1.8)
    end
  end
  -- drifting embers of shadow
  for i = 1, 6 do
    local k = (time * 0.5 + i / 6) % 1
    g.setColor(glow[1], glow[2], glow[3], (1 - k) * 0.6)
    g.circle("fill", x + math.sin(i * 2.3 + time) * r * 0.9, y + r - k * r * 2.4, 2 + (1 - k) * 2)
  end
  if self.flash > 0 then
    g.setColor(1, 1, 1, 0.5)
    g.circle("fill", x, y, r)
  end
end

return Boss
