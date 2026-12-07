-- Boss registry and the four chapter bosses (the Hollow Sun lives in boss.lua).
-- Every boss: telegraphs each attack in red first; has one attack you can parry to stagger it;
-- exposes hitCircles() for blades and bolts; runs on the host and mirrors to clients via snap().
local U = require "src.util"
local D = require "src.data"
local Divoratore = require "src.boss"

local Bosses = {}
local TAU = math.pi * 2
local floor = math.floor

------------------------------------------------------------------------------ shared behaviour
local Base = {}
function Base.init(b, kind, game, hpBase)
  b.kind, b.title, b.isBoss = kind, D.bossNames[kind], true
  local n = #game.playerList
  b.maxHp = floor(hpBase * (1 + 0.7 * (n - 1)))
  b.hp = b.maxHp
  b.state, b.t, b.phase, b.teles, b.anim, b.flash, b.face = "intro", 1.8, 1, {}, 0, 0, -1
end
function Base:snap()
  return {k = self.kind, x = self.x, y = self.y, h = self.hp, m = self.maxHp, s = self.state, ph = self.phase,
          tl = self.teles, f = self.face, ex = self.extra and self:extra() or nil}
end
function Base:applySnap(r)
  if self.hp and r.h < self.hp then self.flash = 0.08 end
  self.x, self.y, self.hp, self.maxHp, self.state, self.phase = r.x, r.y, r.h, r.m, r.s or "idle", r.ph or 1
  self.teles, self.face = r.tl or {}, r.f or -1
  if r.ex and self.applyExtra then self:applyExtra(r.ex) end
end
function Base:vulnerable() return self.state ~= "intro" and self.state ~= "dying" and self.hp > 0 end
function Base:damageMul() return self.state == "stagger" and 1.5 or 1 end
function Base:k() return self.phase == 2 and 0.75 or 1 end
function Base:toIdle()
  self.state = "idle"
  self.t = (self.phase == 2 and 0.5 or 0.9) + love.math.random() * 0.4
  self.teles, self.dur = {}, nil
end
function Base:tele(state, dur, teles)
  self.state, self.t, self.dur, self.teles = state, dur, dur, teles or {}
end
-- returns true while the common bookkeeping wants the caller to stop (dying)
function Base:common(dt, game)
  self.anim = self.anim + dt
  self.flash = math.max(0, self.flash - dt)
  self.t = self.t - dt
  if self.phase == 1 and self.hp <= self.maxHp * 0.5 and self.state ~= "dying" then
    self.phase = 2
    game:fxEvent({k = "shake", a = 12})
    game:fxEvent({k = "banner", text = self.title .. " is enraged!"})
  end
  if self.dur then
    local p = U.clamp(1 - self.t / self.dur, 0, 1)
    for _, t in ipairs(self.teles) do if not t.on then t.p = p end end
  end
  if self.state == "dying" then
    if love.math.random() < dt * 10 then
      local c = self:hitCircles()[1]
      game:fxEvent({k = "boom", x = c[1] + love.math.random(-50, 50), y = c[2] + love.math.random(-50, 50), r = 60})
    end
    if self.t <= 0 then game:bossDefeated() end
    return true
  end
  if self.state == "stagger" then
    if self.t <= 0 then self:toIdle() end
    return true
  end
  return false
end
function Base:stagger(game, dur)
  self.state, self.t, self.dur, self.teles = "stagger", dur or 2.2, nil, {}
  game:fxEvent({k = "banner", text = "Staggered! Strike now!"})
  game:fxEvent({k = "shake", a = 10})
end
-- floor spots for summons that avoid water
local function floorSpots(game, n)
  local L, out = game.level, {}
  for _ = 1, 20 do
    if #out >= n then break end
    local x = love.math.random(L.arenaX + 100, L.arenaEndX - 100)
    if L:groundBelow(x, L.arenaY - 10) == L.arenaY then out[#out + 1] = x end
  end
  return out
end
local function summonTeles(game, n)
  local t = {}
  for _, x in ipairs(floorSpots(game, n)) do t[#t + 1] = {k = "circle", x = x, y = game.level.arenaY - 24, r = 32, p = 0} end
  return t
end
local function mixin(C)
  for k, v in pairs(Base) do if C[k] == nil then C[k] = v end end
  C.__index = C
end
local function stoneFlash(g, b) if b.flash > 0 then g.setColor(1, 1, 1, 0.55) return true end end

------------------------------------------------------------------------------ The Ironbound Knight (condottiere)
-- A giant knight in black-iron plate. Greatsword thrust (parry it!), cleave, leaping smash, summons wolves.
local Cond = {}
function Cond.new(game)
  local L = game.level
  local b = setmetatable({}, Cond)
  Base.init(b, "condottiere", game, 1000)
  b.x, b.y, b.vy = L.arenaX + (L.arenaEndX - L.arenaX) * 0.72, L.arenaY - 600, 0
  return b
end
function Cond:hitCircles() return {{self.x, self.y - 32, 32}, {self.x, self.y - 76, 24}} end
function Cond:onParried(game) if self.state == "dash" then self.vx = 0; self:stagger(game, 2.2) end end
function Cond:update(dt, game)
  if self:common(dt, game) then return end
  local L, k = game.level, self:k()
  local lo, hi = L.arenaX + 40, L.arenaEndX - 40
  local st = self.state
  if st == "intro" then
    if self.y < L.arenaY then
      self.vy = self.vy + 2400 * dt
      self.y = math.min(L.arenaY, self.y + self.vy * dt)
      if self.y >= L.arenaY then
        game:fxEvent({k = "shake", a = 14})
        game:fxEvent({k = "boom", x = self.x, y = L.arenaY, r = 140})
      end
    elseif self.t <= 0 then self:toIdle() end
  elseif st == "idle" then
    local p = game:nearestPlayer(self.x, self.y - 40, 99999)
    if p then
      self.face = p:cx() >= self.x and 1 or -1
      if math.abs(p:cx() - self.x) > 150 then self.x = U.clamp(self.x + self.face * 95 * dt, lo, hi) end
    end
    if self.t <= 0 then
      local d = p and math.abs(p:cx() - self.x) or 999
      local pool = {"thrust", "leap", d < 220 and "cleave" or "thrust", "cleave"}
      if #game.enemies < 3 then pool[#pool + 1] = "rally" end
      local pick = pool[love.math.random(1, #pool)]
      if pick == self.last then pick = pool[love.math.random(1, #pool)] end
      self.last = pick
      if pick == "thrust" then
        local len = 470
        local x1 = self.face > 0 and self.x or self.x - len
        self:tele("thrustTele", 0.85 * k, {{k = "rect", x = x1, y = L.arenaY - 62, w = len, h = 62, p = 0}})
        self.dashEnd = U.clamp(self.x + self.face * len, lo, hi)
      elseif pick == "cleave" then
        local x1 = self.face > 0 and self.x + 10 or self.x - 200
        self:tele("cleaveTele", 0.75 * k, {{k = "rect", x = x1, y = L.arenaY - 150, w = 190, h = 150, p = 0}})
      elseif pick == "leap" then
        local tp = game:randomAlivePlayer() or p
        self.leapTo = U.clamp(tp and tp:cx() or self.x, lo, hi)
        self:tele("leapTele", 0.9 * k, {{k = "circle", x = self.leapTo, y = L.arenaY - 10, r = 95, p = 0}})
      else
        self:tele("rallyTele", 1.0, summonTeles(game, self.phase == 2 and 3 or 2))
      end
    end
  elseif st == "thrustTele" then
    if self.t <= 0 then self.state, self.t, self.teles, self.dur = "dash", 0.6, {}, nil end
  elseif st == "dash" then
    self.x = U.approach(self.x, self.dashEnd, 950 * dt)
    game:hurtPlayersInRect(self.x - 28, self.y - 92, 56, 92, 22, self)
    if self.state ~= "dash" then return end
    if self.x == self.dashEnd or self.t <= 0 then self.state, self.t = "recover", 0.8 end
  elseif st == "cleaveTele" then
    if self.t <= 0 then
      local r = self.teles[1]
      game:hurtPlayersInRect(r.x, r.y, r.w, r.h, 28, self)
      game:fxEvent({k = "shake", a = 8})
      game:fxEvent({k = "boom", x = r.x + r.w / 2, y = L.arenaY, r = 100})
      if self.phase == 2 then
        game:spawnEnemyShot(self.x + self.face * 100, L.arenaY - 16, self.face > 0 and 0 or math.pi, 320, 16, 14)
      end
      self.state, self.t, self.teles, self.dur = "recover", 0.9, {}, nil
    end
  elseif st == "leapTele" then
    if self.t <= 0 then
      self.state, self.t, self.leapFrom, self.teles[1].lock, self.dur = "leap", 0.65, self.x, true, nil
    end
  elseif st == "leap" then
    local u = U.clamp(1 - self.t / 0.65, 0, 1)
    self.x = U.lerp(self.leapFrom, self.leapTo, u)
    self.y = L.arenaY - 4 * 260 * u * (1 - u)
    if self.t <= 0 then
      self.y = L.arenaY
      game:hurtPlayersInCircle(self.leapTo, L.arenaY - 30, 95, 26, self)
      game:fxEvent({k = "shake", a = 14})
      game:fxEvent({k = "boom", x = self.x, y = L.arenaY, r = 120})
      self.state, self.t, self.teles = "recover", 1.0, {}
    end
  elseif st == "rallyTele" then
    if self.t <= 0 then
      for _, t in ipairs(self.teles) do game:spawnEnemy("crawler", t.x, L.arenaY) end
      self:toIdle()
    end
  elseif st == "recover" then
    if self.t <= 0 then self:toIdle() end
  end
end
-- The Ironbound Knight: great helm, crimson plume and cape, a greatsword longer than you are
function Cond:draw(game, time)
  local g = love.graphics
  local x, y, f = self.x, self.y, self.face
  if self.state == "dying" and floor(time * 16) % 2 == 0 then return end
  local crouch = (self.state == "leapTele" or self.state == "stagger") and 12 or 0
  local fl = self.flash > 0
  local function c(r, gg, b) if fl then g.setColor(1, 1, 1) else g.setColor(r, gg, b) end end
  local stride = (self.state == "idle") and math.sin(self.anim * 6) * 6 or 0
  local rage = self.phase == 2
  -- cape
  c(rage and 0.55 or 0.42, 0.1, 0.12)
  g.polygon("fill", x - f * 20, y - 108 + crouch, x - f * 4, y - 108 + crouch, x - f * (34 + math.sin(time * 3) * 4), y - 10, x - f * 52, y - 18)
  -- armoured legs: greaves and sabatons
  for k, ph in ipairs({stride, -stride}) do
    local hx = x + (k == 1 and -12 or 12)
    c(0.5, 0.52, 0.58)
    g.polygon("fill", hx - 9, y - 62 + crouch, hx + 9, y - 62 + crouch, hx + 8 + ph * 0.5, y - 6, hx - 8 + ph * 0.5, y - 6)
    c(0.38, 0.4, 0.46)
    g.circle("fill", hx + ph * 0.25, y - 34 + crouch * 0.5, 7)
    c(0.32, 0.33, 0.38)
    g.polygon("fill", hx - 10 + ph, y - 6, hx + 14 * f + ph, y - 6, hx + 16 * f + ph, y, hx - 12 + ph, y)
  end
  -- breastplate and tabard
  c(0.56, 0.58, 0.64)
  g.polygon("fill", x - 30, y - 110 + crouch, x + 30, y - 110 + crouch, x + 24, y - 60 + crouch, x - 24, y - 60 + crouch)
  c(0.7, 0.72, 0.78)
  g.polygon("fill", x - 6, y - 108 + crouch, x + 6, y - 108 + crouch, x + 4, y - 66 + crouch, x - 4, y - 66 + crouch)
  c(rage and 0.6 or 0.46, 0.1, 0.13)
  g.polygon("fill", x - 16, y - 70 + crouch, x + 16, y - 70 + crouch, x + 14, y - 34 + crouch, x, y - 28 + crouch, x - 14, y - 34 + crouch)
  c(D.brass[1], D.brass[2], D.brass[3])
  g.rectangle("fill", x - 26, y - 70 + crouch, 52, 5)
  g.circle("fill", x, y - 52 + crouch, 5)
  -- pauldrons
  c(0.48, 0.5, 0.56)
  g.arc("fill", "pie", x - 30, y - 104 + crouch, 14, math.pi, 2 * math.pi)
  g.arc("fill", "pie", x + 30, y - 104 + crouch, 14, math.pi, 2 * math.pi)
  -- great helm with a visor slit and a crimson plume
  c(0.6, 0.62, 0.68)
  g.rectangle("fill", x - 14, y - 136 + crouch, 28, 28, 6, 6)
  c(0.45, 0.47, 0.53)
  g.rectangle("fill", x - 14, y - 124 + crouch, 28, 3)
  local lamp = (self.state:find("Tele") ~= nil) and {1, 0.25, 0.15} or (rage and {1, 0.5, 0.2} or {0.2, 0.2, 0.25})
  g.setColor(0.04, 0.04, 0.05)
  g.rectangle("fill", x + f * 3 - 10, y - 128 + crouch, 20, 4)
  g.setColor(lamp)
  g.rectangle("fill", x + f * 3 - 8, y - 127 + crouch, 16, 2)
  c(rage and 0.8 or 0.66, 0.12, 0.14)
  for i = 0, 4 do
    local k = i / 4
    g.circle("fill", x - f * (k * 22), y - 142 + crouch + k * k * 20 + math.sin(time * 5 + i) * 1.5, 6 - k * 2)
  end
  -- greatsword arm
  local ang
  if self.state == "cleaveTele" then ang = -math.pi / 2 - f * 0.3
  elseif self.state == "thrustTele" or self.state == "dash" then ang = f > 0 and 0 or math.pi
  elseif self.state == "recover" then ang = f > 0 and 0.9 or math.pi - 0.9
  else ang = f > 0 and 0.5 or math.pi - 0.5 end
  local hx, hy = x + f * 30, y - 86 + crouch
  local ext = (self.state == "dash") and 20 or 0
  local ca, sa = math.cos(ang), math.sin(ang)
  local L = 60 + ext
  c(0.5, 0.52, 0.58)
  g.setLineWidth(10)
  g.line(x + f * 22, y - 100 + crouch, hx, hy)
  g.setLineWidth(1)
  local bx, by = hx + ca * 8, hy + sa * 8
  g.setColor(0.86, 0.88, 0.94)
  g.polygon("fill", bx - sa * 7, by + ca * 7, bx + ca * (L + 30) - sa * 5, by + sa * (L + 30) + ca * 5,
    bx + ca * (L + 46), by + sa * (L + 46), bx + ca * (L + 30) + sa * 5, by + sa * (L + 30) - ca * 5, bx + sa * 7, by - ca * 7)
  g.setColor(0.6, 0.62, 0.7)
  g.line(bx, by, bx + ca * (L + 36), by + sa * (L + 36))
  c(D.brass[1], D.brass[2], D.brass[3])
  g.setLineWidth(5)
  g.line(bx - sa * 14, by + ca * 14, bx + sa * 14, by - ca * 14)
  g.setLineWidth(1)
  c(0.4, 0.42, 0.48)
  g.circle("fill", hx, hy, 8)
  if self.state == "stagger" then
    g.setColor(1, 0.92, 0.5)
    for i = 0, 3 do
      local a = time * 4 + i * 1.57
      local sx, sy = x + math.cos(a) * 30, y - 156 + math.sin(a) * 6
      g.polygon("fill", sx, sy - 4, sx + 1.5, sy - 1.5, sx + 4, sy, sx + 1.5, sy + 1.5, sx, sy + 4, sx - 1.5, sy + 1.5, sx - 4, sy, sx - 1.5, sy - 1.5)
    end
  end
end
mixin(Cond)

------------------------------------------------------------------------------ Morwen the Bone Witch (badessa)
-- A floating hag in a halo of bones. Hex columns, curse volleys (parry them back!), blink + ring burst, raises wolves.
local Bad = {}
function Bad.new(game)
  local L = game.level
  local b = setmetatable({}, Bad)
  Base.init(b, "badessa", game, 1050)
  b.homeY = L.arenaY - 185
  b.x, b.y, b.alpha = L.bossX, b.homeY, 0
  return b
end
function Bad:extra() return {a = self.alpha} end
function Bad:applyExtra(ex) self.alpha = ex.a or 1 end
function Bad:hitCircles() return {{self.x, self.y, 30}, {self.x, self.y + 34, 22}} end
function Bad:vulnerable() return Base.vulnerable(self) and self.state ~= "fade" end
function Bad:update(dt, game)
  if self:common(dt, game) then return end
  local L, k = game.level, self:k()
  local st = self.state
  if st == "intro" then
    self.alpha = U.clamp(1 - self.t / 1.8, 0, 1)
    if self.t <= 0 then self.alpha = 1; self:toIdle() end
  elseif st == "idle" then
    local p = game:nearestPlayer(self.x, self.y, 99999)
    local tx = U.clamp(p and (p:cx() + (p:cx() < self.x and 160 or -160)) or self.x, L.arenaX + 120, L.arenaEndX - 120)
    self.x = U.approach(self.x, tx, 120 * dt)
    self.y = U.approach(self.y, self.homeY + math.sin(self.anim * 1.7) * 22, 80 * dt)
    if p then self.face = p:cx() >= self.x and 1 or -1 end
    if self.t <= 0 then
      local pool = {"rain", "volley", "blink", "volley"}
      if #game.enemies < 3 then pool[#pool + 1] = "raise" end
      local pick = pool[love.math.random(1, #pool)]
      if pick == self.last then pick = pool[love.math.random(1, #pool)] end
      self.last = pick
      if pick == "rain" then
        self.wave = 1
        self:setupRain(game)
      elseif pick == "volley" then
        local tp = game:randomAlivePlayer()
        local base = tp and U.atan2(tp:cy() - self.y, tp:cx() - self.x) or math.pi / 2
        local n = self.phase == 2 and 5 or 3
        local teles = {}
        for i = 1, n do
          local a = base + (i - (n + 1) / 2) * 0.22
          local ex, ey = L:raycast(self.x, self.y, a, 900)
          teles[i] = {k = "line", x1 = self.x, y1 = self.y, x2 = ex, y2 = ey, p = 0, a = a}
        end
        self:tele("volleyTele", 0.8 * k, teles)
      elseif pick == "blink" then
        self.state, self.t, self.teles, self.dur = "fade", 0.35, {}, nil
      else
        self:tele("raiseTele", 1.0, summonTeles(game, 2))
      end
    end
  elseif st == "rainTele" then
    if self.t <= 0 then
      for _, t in ipairs(self.teles) do t.on = true end
      self.state, self.t, self.dur = "rainOn", 0.35, nil
      game:fxEvent({k = "shake", a = 5})
    end
  elseif st == "rainOn" then
    for _, t in ipairs(self.teles) do game:hurtPlayersInRect(t.x, t.y, t.w, t.h, 18, self) end
    if self.t <= 0 then
      if self.phase == 2 and self.wave == 1 then self.wave = 2; self:setupRain(game) else self:toIdle() end
    end
  elseif st == "volleyTele" then
    if self.t <= 0 then
      for _, t in ipairs(self.teles) do game:spawnEnemyShot(self.x, self.y, t.a, 400, 14, 8) end
      self:toIdle()
    end
  elseif st == "fade" then
    self.alpha = U.clamp(self.t / 0.35, 0, 1)
    if self.t <= 0 then
      local tp = game:randomAlivePlayer()
      local dx = U.clamp(tp and tp:cx() + love.math.random(-180, 180) or L.bossX, L.arenaX + 120, L.arenaEndX - 120)
      self.dest = {dx, self.homeY + love.math.random(-30, 20)}
      self:tele("blinkTele", 0.7 * k, {{k = "circle", x = self.dest[1], y = self.dest[2], r = 44, p = 0}})
    end
  elseif st == "blinkTele" then
    if self.t <= 0 then
      self.x, self.y, self.alpha = self.dest[1], self.dest[2], 1
      local n = self.phase == 2 and 14 or 10
      local off = love.math.random() * TAU
      for i = 1, n do game:spawnEnemyShot(self.x, self.y, off + i / n * TAU, 230, 12, 8) end
      game:fxEvent({k = "boom", x = self.x, y = self.y, r = 70})
      self:toIdle()
    end
  elseif st == "raiseTele" then
    if self.t <= 0 then
      for _, t in ipairs(self.teles) do game:spawnEnemy("crawler", t.x, L.arenaY) end
      self:toIdle()
    end
  end
end
function Bad:setupRain(game)
  local L = game.level
  local n = self.phase == 2 and 7 or 5
  local teles = {}
  local span = (L.arenaEndX - L.arenaX) / n
  for i = 1, n do
    local x = L.arenaX + (i - 1) * span + love.math.random(10, math.floor(span) - 60)
    teles[i] = {k = "rect", x = x, y = 0, w = 50, h = L.arenaY, p = 0}
  end
  self:tele("rainTele", (self.wave == 2 and 0.7 or 1.0) * self:k(), teles)
end
-- Morwen the Bone Witch: tattered robes, a skull staff and an orbit of bones
function Bad:draw(game, time)
  local g = love.graphics
  local x, y = self.x, self.y + math.sin(time * 2) * 3
  local a = self.alpha or 1
  if self.state == "dying" and floor(time * 16) % 2 == 0 then return end
  if a <= 0.02 then return end
  local rage = self.phase == 2
  local fl = self.flash > 0
  local function c(r, gg, b) if fl then g.setColor(1, 1, 1, a) else g.setColor(r, gg, b, a) end end
  local f = self.face
  local glow = rage and {0.95, 0.3, 0.9} or {0.5, 1, 0.55}
  -- a slow halo of orbiting bones and skulls
  g.setBlendMode("add")
  g.setColor(glow[1] * 0.12, glow[2] * 0.12, glow[3] * 0.12, a)
  g.circle("fill", x, y - 10, 70)
  g.setBlendMode("alpha")
  for k = 0, 7 do
    local an = time * (rage and 1.4 or 0.8) + k * math.pi / 4
    local ox, oy = x + math.cos(an) * 60, y - 20 + math.sin(an) * 18
    if k % 2 == 0 then
      c(0.88, 0.85, 0.75)
      g.circle("fill", ox, oy, 6)
      g.rectangle("fill", ox - 4, oy + 3, 8, 4)
      g.setColor(glow[1], glow[2], glow[3], a)
      g.circle("fill", ox - 2, oy, 1.4)
      g.circle("fill", ox + 2, oy, 1.4)
    else
      c(0.82, 0.8, 0.7)
      g.setLineWidth(3)
      g.line(ox - 6, oy - 3, ox + 6, oy + 3)
      g.setLineWidth(1)
    end
  end
  -- tattered robe, trailing into wisps (no feet)
  c(0.16, 0.12, 0.2)
  local sw = math.sin(time * 4)
  g.polygon("fill", x - 12, y - 16, x + 12, y - 16, x + 22 + sw * 4, y + 34, x + 12 + sw * 3, y + 52, x + 4, y + 40,
    x - 4 + sw * 2, y + 56, x - 12, y + 42, x - 22 + sw * 4, y + 34)
  c(0.26, 0.2, 0.3)
  g.polygon("fill", x - 8, y - 14, x + 8, y - 14, x + 4, y + 30, x - 4, y + 30)
  c(D.brass[1], D.brass[2], D.brass[3])
  g.rectangle("fill", x - 12, y + 4, 24, 3)
  -- bony hands and a skull-topped staff
  c(0.85, 0.82, 0.74)
  g.circle("fill", x + f * 18, y + 6, 3)
  g.setLineWidth(3)
  g.setColor(0.35, 0.25, 0.18, a)
  g.line(x + f * 18, y - 40, x + f * 20, y + 44)
  g.setLineWidth(1)
  c(0.9, 0.87, 0.78)
  g.circle("fill", x + f * 18, y - 44, 7)
  g.setColor(glow[1], glow[2], glow[3], a)
  g.circle("fill", x + f * 16, y - 45, 1.6)
  g.circle("fill", x + f * 20, y - 45, 1.6)
  -- gaunt face under a crooked pointed hat
  c(0.72, 0.78, 0.7)
  g.circle("fill", x + f * 2, y - 24, 9)
  g.setColor(glow[1], glow[2], glow[3], a)
  g.circle("fill", x + f * 5, y - 26, 2.4)
  g.circle("fill", x + f * 0, y - 26, 2)
  c(0.5, 0.55, 0.48)
  g.polygon("fill", x + f * 9, y - 24, x + f * 15, y - 20, x + f * 9, y - 19)
  c(0.12, 0.09, 0.15)
  g.ellipse("fill", x, y - 31, 20, 5)
  g.polygon("fill", x - 11, y - 32, x + 11, y - 32, x - f * 10, y - 62, x - f * 22, y - 56 + math.sin(time * 3) * 2)
  c(rage and 0.6 or 0.4, 0.1, rage and 0.5 or 0.2)
  g.rectangle("fill", x - 10, y - 38, 20, 4)
  -- strands of grey hair
  c(0.7, 0.72, 0.7)
  g.setLineWidth(2)
  g.line(x - f * 6, y - 28, x - f * 12, y - 8 + math.sin(time * 5) * 2)
  g.line(x - f * 3, y - 28, x - f * 7, y - 4 + math.sin(time * 5 + 1) * 2)
  g.setLineWidth(1)
end
mixin(Bad)

------------------------------------------------------------------------------ The Rune Golem (colosso)
-- A stone colossus rooted in its plinth. Fist slams (parry one to crack it), floor sweeps, falling rocks, rune-eye beams.
local Col = {}
function Col.new(game)
  local L = game.level
  local b = setmetatable({}, Col)
  Base.init(b, "colosso", game, 1300)
  b.x, b.y = L.bossX, L.arenaY - 290
  b.baseY = b.y
  b.hands = {{x = b.x - 230, y = L.arenaY - 150, hx = b.x - 230}, {x = b.x + 230, y = L.arenaY - 150, hx = b.x + 230}}
  b.rise = 1
  return b
end
function Col:extra() return {h1 = {self.hands[1].x, self.hands[1].y}, h2 = {self.hands[2].x, self.hands[2].y}, r = self.rise} end
function Col:applyExtra(ex)
  self.hands = self.hands or {{}, {}}
  self.hands[1].x, self.hands[1].y = ex.h1[1], ex.h1[2]
  self.hands[2].x, self.hands[2].y = ex.h2[1], ex.h2[2]
  self.rise = ex.r or 1
end
function Col:hitCircles()
  return {{self.x, self.y, 46}, {self.hands[1].x, self.hands[1].y, 32}, {self.hands[2].x, self.hands[2].y, 32}}
end
function Col:onParried(game) if self.state == "slamDrop" then self:stagger(game, 2.4) end end
function Col:homeHands(dt, game)
  local L = game.level
  for i, h in ipairs(self.hands) do
    if i ~= self.active or self.state == "idle" then
      h.x = U.approach(h.x, h.hx, 500 * dt)
      h.y = U.approach(h.y, L.arenaY - 150 + math.sin(self.anim * 1.5 + i) * 10, 400 * dt)
    end
  end
end
function Col:update(dt, game)
  local L, k = game.level, self:k()
  if self.state == "stagger" then
    self.y = U.approach(self.y, L.arenaY - 210, 300 * dt) -- the statue slumps forward: its head comes within reach
  else
    self.y = U.approach(self.y, self.baseY + math.sin(self.anim) * 6, 120 * dt)
  end
  if self:common(dt, game) then return end
  local st = self.state
  self:homeHands(dt, game)
  if st == "intro" then
    self.rise = U.clamp(1 - self.t / 1.8, 0, 1)
    if self.t <= 0 then self.rise = 1; self:toIdle() end
  elseif st == "idle" then
    if self.t <= 0 then
      local pool = {"slam", "slam", "sweep", "rubble"}
      if self.phase == 2 then pool[#pool + 1] = "gaze" end
      local pick = pool[love.math.random(1, #pool)]
      if pick == self.last and pick ~= "slam" then pick = "slam" end
      self.last = pick
      if pick == "slam" then
        self.active = (self.active == 1) and 2 or 1
        self.target = (game:randomAlivePlayer() or {}).id
        self.state, self.t, self.dur = "slamTrack", 0.7, nil
      elseif pick == "sweep" then
        self.active = love.math.random(1, 2)
        self:tele("sweepTele", 0.95 * k, {{k = "rect", x = L.arenaX, y = L.arenaY - 54, w = L.arenaEndX - L.arenaX, h = 54, p = 0}})
      elseif pick == "rubble" then
        local teles, n = {}, self.phase == 2 and 7 or 5
        local span = (L.arenaEndX - L.arenaX) / n
        for i = 1, n do
          teles[i] = {k = "rect", x = L.arenaX + (i - 1) * span + love.math.random(10, math.floor(span) - 66), y = 0, w = 56, h = L.arenaY, p = 0}
        end
        self:tele("rubbleTele", 1.0 * k, teles)
      else
        local teles = {}
        for i, ex in ipairs({-14, 14}) do
          local tp = game:randomAlivePlayer()
          local a = tp and U.atan2(tp:cy() - self.y, tp:cx() - (self.x + ex)) or math.pi / 2
          a = a + (i == 1 and -0.12 or 0.12)
          local x2, y2 = L:raycast(self.x + ex, self.y, a, 1400)
          teles[i] = {k = "line", x1 = self.x + ex, y1 = self.y, x2 = x2, y2 = y2, w = 20, p = 0}
        end
        self:tele("gazeTele", 0.9, teles)
      end
    end
  elseif st == "slamTrack" then
    local h = self.hands[self.active]
    local p = game:playerById(self.target)
    if p and p.alive then h.x = U.approach(h.x, U.clamp(p:cx(), L.arenaX + 60, L.arenaEndX - 60), 600 * dt) end
    h.y = U.approach(h.y, L.arenaY - 270, 600 * dt)
    self.teles = {{k = "rect", x = h.x - 55, y = h.y + 32, w = 110, h = L.arenaY - (h.y + 32), p = 0.1}}
    if self.t <= 0 then
      self.state, self.t, self.slamDur = "slamTele", 0.6 * k, 0.6 * k
      self.teles[1].lock = true
    end
  elseif st == "slamTele" then
    self.teles[1].p = U.clamp(1 - self.t / self.slamDur, 0, 1)
    if self.t <= 0 then self.state, self.vy, self.teles = "slamDrop", 0, {} end
  elseif st == "slamDrop" then
    local h = self.hands[self.active]
    self.vy = self.vy + 4000 * dt
    h.y = h.y + self.vy * dt
    game:hurtPlayersInCircle(h.x, h.y, 40, 28, self)
    if self.state ~= "slamDrop" then h.y = L.arenaY - 32; return end
    if h.y >= L.arenaY - 32 then
      h.y = L.arenaY - 32
      game:fxEvent({k = "shake", a = 14})
      game:fxEvent({k = "boom", x = h.x, y = L.arenaY, r = 130})
      if self.phase == 2 then
        game:spawnEnemyShot(h.x - 40, L.arenaY - 16, math.pi, 300, 16, 14)
        game:spawnEnemyShot(h.x + 40, L.arenaY - 16, 0, 300, 16, 14)
      end
      self.state, self.t = "slamRest", 1.3
    end
  elseif st == "slamRest" then
    if self.t <= 0 then self:toIdle() end
  elseif st == "sweepTele" then
    local h = self.hands[self.active]
    local fromX = self.active == 1 and L.arenaX + 30 or L.arenaEndX - 30
    h.x, h.y = U.approach(h.x, fromX, 900 * dt), U.approach(h.y, L.arenaY - 30, 500 * dt)
    if self.t <= 0 then
      self.state, self.t, self.dur = "sweep", 2.0, nil
      self.teles[1].on = nil
      self.sweepTo = self.active == 1 and L.arenaEndX - 30 or L.arenaX + 30
    end
  elseif st == "sweep" then
    local h = self.hands[self.active]
    h.x = U.approach(h.x, self.sweepTo, 1100 * dt)
    game:hurtPlayersInCircle(h.x, h.y, 36, 24, self)
    if h.x == self.sweepTo or self.t <= 0 then self.teles = {}; self:toIdle() end
  elseif st == "rubbleTele" then
    if self.t <= 0 then
      for _, t in ipairs(self.teles) do t.on = true end
      self.state, self.t, self.dur = "rubbleOn", 0.35, nil
      game:fxEvent({k = "shake", a = 6})
    end
  elseif st == "rubbleOn" then
    for _, t in ipairs(self.teles) do game:hurtPlayersInRect(t.x, t.y, t.w, t.h, 20, self) end
    if self.t <= 0 then self:toIdle() end
  elseif st == "gazeTele" then
    if self.t <= 0 then
      for _, t in ipairs(self.teles) do t.on = true end
      self.state, self.t, self.dur = "gaze", 0.45, nil
    end
  elseif st == "gaze" then
    for _, t in ipairs(self.teles) do game:hurtPlayersNearSegment(t.x1, t.y1, t.x2, t.y2, 10, 22, self) end
    if self.t <= 0 then self:toIdle() end
  end
end
-- The Rune Golem: stacked boulders around a glowing rune core, with two great stone fists
function Col:draw(game, time)
  local g = love.graphics
  local L = game.level
  local x, y = self.x, self.y
  if self.state == "dying" and floor(time * 16) % 2 == 0 then return end
  local rise = self.rise or 1
  local floorY = L.arenaY
  local hy = y + (1 - rise) * 300
  local fl = self.flash > 0
  local function c(r, gg, b, aa) if fl then g.setColor(1, 1, 1, aa or 1) else g.setColor(r, gg, b, aa or 1) end end
  local rune = self.phase == 2 and {1, 0.45, 0.2} or {0.4, 0.85, 1}
  local pulse = 0.7 + 0.3 * math.sin(time * 4)
  -- rubble mound it grows out of
  c(0.28, 0.27, 0.3)
  g.polygon("fill", x - 150, hy + 60, x + 150, hy + 60, x + 120, floorY, x - 120, floorY)
  -- torso of stacked boulders
  c(0.42, 0.41, 0.44)
  g.polygon("fill", x - 130, hy + 58, x + 130, hy + 58, x + 96, hy + 220, x - 96, hy + 220)
  c(0.36, 0.35, 0.38)
  g.polygon("fill", x - 130, hy + 58, x - 40, hy + 62, x - 70, hy + 140, x - 110, hy + 150)
  g.polygon("fill", x + 130, hy + 58, x + 60, hy + 70, x + 80, hy + 160, x + 104, hy + 150)
  -- moss
  c(0.32, 0.46, 0.26)
  g.ellipse("fill", x - 90, hy + 64, 34, 8)
  g.ellipse("fill", x + 70, hy + 62, 26, 7)
  -- the rune core
  g.setBlendMode("add")
  g.setColor(rune[1] * 0.25, rune[2] * 0.25, rune[3] * 0.25)
  g.circle("fill", x, hy + 145, 80)
  g.setBlendMode("alpha")
  g.setColor(0.08, 0.08, 0.1)
  g.circle("fill", x, hy + 145, 40)
  g.setColor(rune[1], rune[2], rune[3], pulse)
  g.setLineWidth(3)
  g.circle("line", x, hy + 145, 34)
  for k = 0, 5 do
    local a = time * 0.6 + k * math.pi / 3
    local ax, ay = x + math.cos(a) * 22, hy + 145 + math.sin(a) * 22
    g.polygon("line", ax, ay - 5, ax + 4, ay, ax, ay + 5, ax - 4, ay)
  end
  g.setLineWidth(1)
  g.circle("fill", x, hy + 145, 9)
  -- the plinth it stands in
  c(0.3, 0.29, 0.33)
  g.rectangle("fill", x - 130, floorY - 90, 260, 90)
  g.setColor(rune[1], rune[2], rune[3], 0.75)
  for k = 0, 12 do
    local rx = x - 120 + k * 20
    g.line(rx, floorY - 84, rx + 6, floorY - 78, rx, floorY - 72)
  end
  -- stone arms to boulder fists
  for i, h in ipairs(self.hands) do
    local sx = x + (i == 1 and -120 or 120)
    g.setLineWidth(24)
    c(0.4, 0.39, 0.42)
    g.line(sx, hy + 80, (sx + h.x) / 2, (hy + 80 + h.y) / 2 - 20)
    g.setLineWidth(18)
    c(0.46, 0.45, 0.48)
    g.line((sx + h.x) / 2, (hy + 80 + h.y) / 2 - 20, h.x, h.y)
    g.setLineWidth(1)
    c(0.5, 0.49, 0.52)
    g.polygon("fill", h.x - 34, h.y - 20, h.x - 20, h.y - 32, h.x + 22, h.y - 30, h.x + 34, h.y - 12, h.x + 30, h.y + 26, h.x - 30, h.y + 28)
    c(0.38, 0.37, 0.4)
    for kx = -1, 2 do g.rectangle("fill", h.x - 30 + kx * 15 + 6, h.y + 14, 12, 14, 4, 4) end
    g.setColor(rune[1], rune[2], rune[3], pulse)
    g.polygon("line", h.x, h.y - 16, h.x + 7, h.y - 6, h.x, h.y + 4, h.x - 7, h.y - 6)
  end
  -- head: a carved stone face with rune eyes and a crystal crown
  c(0.46, 0.45, 0.48)
  g.polygon("fill", x - 46, hy - 30, x - 30, hy - 44, x + 30, hy - 44, x + 46, hy - 30, x + 40, hy + 40, x - 40, hy + 40)
  c(0.38, 0.37, 0.4)
  g.rectangle("fill", x - 46, hy - 4, 92, 10)
  for k = -1, 1 do
    local cx2 = x + k * 18
    local hh = k == 0 and 40 or 26
    g.setColor(0.55, 0.85, 1, 0.9)
    g.polygon("fill", cx2 - 7, hy - 42, cx2, hy - 42 - hh, cx2 + 7, hy - 42)
    g.setColor(0.85, 0.97, 1, 0.8)
    g.polygon("fill", cx2 - 2, hy - 42, cx2, hy - 42 - hh + 6, cx2 + 2, hy - 42)
  end
  local glow = (self.state and (self.state:find("Tele") or self.state == "gaze")) or self.phase == 2
  local ec = glow and {1, 0.3, 0.15} or rune
  g.setBlendMode("add")
  g.setColor(ec[1] * 0.3, ec[2] * 0.3, ec[3] * 0.3)
  g.circle("fill", x - 18, hy - 14, 18)
  g.circle("fill", x + 18, hy - 14, 18)
  g.setBlendMode("alpha")
  g.setColor(ec)
  g.circle("fill", x - 18, hy - 14, 7)
  g.circle("fill", x + 18, hy - 14, 7)
  g.setColor(0.1, 0.1, 0.12)
  g.rectangle("fill", x - 24, hy + 16, 48, 6)
  -- cracks spreading as it takes damage
  local dmg = 1 - (self.hp or 1) / (self.maxHp or 1)
  g.setColor(rune[1], rune[2], rune[3], 0.85)
  g.setLineWidth(2)
  if dmg > 0.2 then g.line(x - 30, hy - 36, x - 16, hy - 20, x - 26, hy) end
  if dmg > 0.45 then g.line(x + 60, hy + 70, x + 30, hy + 120, x + 50, hy + 170) end
  if dmg > 0.7 then g.line(x - 70, hy + 80, x - 40, hy + 140, x - 75, hy + 190) end
  g.setLineWidth(1)
  if self.state == "stagger" then
    g.setColor(1, 0.92, 0.5)
    for i = 0, 3 do
      local a = time * 4 + i * 1.57
      local sx, sy = x + math.cos(a) * 54, hy - 96 + math.sin(a) * 8
      g.polygon("fill", sx, sy - 5, sx + 2, sy - 2, sx + 5, sy, sx + 2, sy + 2, sx, sy + 5, sx - 2, sy + 2, sx - 5, sy, sx - 2, sy - 2)
    end
  end
end
mixin(Col)

------------------------------------------------------------------------------ The Marsh Wyrm (leviatano)
-- A horned serpent in a flooded arena. Surfaces from a pool (watch the ripples), bites along the floor (parry it!),
-- spits water orbs, and in its rage sweeps its tail across the floor.
local Lev = {}
function Lev.new(game)
  local L = game.level
  local b = setmetatable({}, Lev)
  Base.init(b, "leviatano", game, 1300)
  b.pool = 2
  b.bx = (L.pools[2].x1 + L.pools[2].x2) / 2
  b.by = L.arenaY + 40
  b.x, b.y = b.bx, b.by + 40
  b.state, b.t = "intro", 1.6
  b.attacks = 0
  return b
end
function Lev:extra() return {bx = self.bx, by = self.by} end
function Lev:applyExtra(ex) self.bx, self.by = ex.bx, ex.by end
function Lev:hidden() return self.state == "intro" or self.state == "under" or self.state == "surfaceTele" end
function Lev:vulnerable() return Base.vulnerable(self) and not self:hidden() end
function Lev:hitCircles()
  if self:hidden() then return {} end
  local out = {{self.x, self.y, 30}}
  for i = 1, 3 do
    local u = i / 4
    out[#out + 1] = {U.lerp(self.bx, self.x, u), U.lerp(self.by - 40, self.y, u) - math.sin(u * math.pi) * 60, 22}
  end
  return out
end
function Lev:onParried(game) if self.state == "biteGo" then self:stagger(game, 2.4) end end
function Lev:update(dt, game)
  local L, k = game.level, self:k()
  if self.state == "stagger" then
    self.y = U.approach(self.y, L.arenaY - 28, 400 * dt)
  end
  if self:common(dt, game) then return end
  local st = self.state
  if st == "intro" or st == "under" then
    self.y = U.approach(self.y, self.by + 40, 600 * dt)
    if self.t <= 0 then
      local tp = game:randomAlivePlayer()
      local best, bd = 1, math.huge
      for i, pl in ipairs(L.pools) do
        local d = tp and math.abs((pl.x1 + pl.x2) / 2 - tp:cx()) or 0
        if i ~= self.pool and d < bd then best, bd = i, d end
      end
      self.pool = best
      local pl = L.pools[best]
      self.bx = (pl.x1 + pl.x2) / 2
      self.x = self.bx
      self:tele("surfaceTele", 0.9 * k, {{k = "rect", x = pl.x1, y = L.arenaY - 200, w = pl.x2 - pl.x1, h = 230, p = 0}})
    end
  elseif st == "surfaceTele" then
    if self.t <= 0 then
      local t = self.teles[1]
      game:hurtPlayersInRect(t.x, t.y, t.w, t.h, 20, self)
      game:fxEvent({k = "boom", x = self.bx, y = L.arenaY, r = 90})
      self.state, self.t, self.teles, self.dur, self.attacks = "rise", 0.4, {}, nil, 0
    end
  elseif st == "rise" then
    self.x = self.bx
    self.y = U.approach(self.y, L.arenaY - 170, 900 * dt)
    if self.t <= 0 then self:toIdle() end
  elseif st == "idle" then
    self.y = U.approach(self.y, L.arenaY - 170 + math.sin(self.anim * 2) * 14, 200 * dt)
    self.x = U.approach(self.x, self.bx + math.sin(self.anim * 1.3) * 30, 100 * dt)
    local p = game:nearestPlayer(self.x, self.y, 99999)
    if p then self.face = p:cx() >= self.x and 1 or -1 end
    if self.t <= 0 then
      if self.attacks >= (self.phase == 2 and 3 or 2) then
        self.state, self.t, self.teles = "under", 0.8, {}
        game:fxEvent({k = "boom", x = self.bx, y = L.arenaY, r = 70})
        return
      end
      self.attacks = self.attacks + 1
      local pool = {"bite", "spit", "bite"}
      if self.phase == 2 then pool[#pool + 1] = "tail" end
      local pick = pool[love.math.random(1, #pool)]
      if pick == "bite" and p then
        local dir = self.face
        self.biteTo = U.clamp(self.bx + dir * 360, L.arenaX + 30, L.arenaEndX - 30)
        local x1 = math.min(self.bx, self.biteTo)
        self:tele("biteTele", 0.75 * k, {{k = "rect", x = x1, y = L.arenaY - 70, w = math.abs(self.biteTo - self.bx), h = 70, p = 0}})
      elseif pick == "tail" then
        local other = self.pool == 1 and 3 or 1
        local pl = L.pools[other]
        local cx = (pl.x1 + pl.x2) / 2
        self:tele("tailTele", 0.9 * k, {{k = "rect", x = cx - 330, y = L.arenaY - 50, w = 660, h = 50, p = 0}})
      else
        local teles = {}
        for i = 1, (self.phase == 2 and 3 or 2) do
          local tp = game:randomAlivePlayer()
          local a = tp and U.atan2(tp:cy() - self.y, tp:cx() - self.x) or math.pi / 2
          a = a + (i - 1.5) * 0.15
          local x2, y2 = L:raycast(self.x, self.y, a, 900)
          teles[i] = {k = "line", x1 = self.x, y1 = self.y, x2 = x2, y2 = y2, p = 0, a = a}
        end
        self:tele("spitTele", 0.8 * k, teles)
      end
    end
  elseif st == "biteTele" then
    if self.t <= 0 then self.state, self.t, self.teles, self.dur = "biteGo", 0.3, {}, nil end
  elseif st == "biteGo" then
    self.x = U.approach(self.x, self.biteTo, 1400 * dt)
    self.y = U.approach(self.y, L.arenaY - 36, 900 * dt)
    game:hurtPlayersInCircle(self.x, self.y, 34, 24, self)
    if self.state ~= "biteGo" then return end
    if self.t <= 0 or self.x == self.biteTo then self.state, self.t = "biteHold", 0.9 end
  elseif st == "biteHold" then
    if self.t <= 0 then self:toIdle() end
  elseif st == "spitTele" then
    if self.t <= 0 then
      for _, t in ipairs(self.teles) do game:spawnEnemyShot(self.x, self.y, t.a, 380, 14, 9) end
      self:toIdle()
    end
  elseif st == "tailTele" then
    if self.t <= 0 then
      self.teles[1].on = true
      self.state, self.t, self.dur = "tail", 0.4, nil
      game:fxEvent({k = "shake", a = 8})
    end
  elseif st == "tail" then
    local t = self.teles[1]
    game:hurtPlayersInRect(t.x, t.y, t.w, t.h, 22, self)
    if self.t <= 0 then self:toIdle() end
  end
end
-- The Marsh Wyrm: scaled coils, a fin ridge and a fanged, horned head, rising from the bog
function Lev:draw(game, time)
  local g = love.graphics
  local L = game.level
  if self.state == "dying" and floor(time * 16) % 2 == 0 then return end
  if not self.bx then return end
  if self:hidden() then
    g.setColor(0.45, 0.7, 0.45, 0.55)
    for i = 1, 3 do
      local r = ((time * 40 + i * 20) % 60) + 10
      g.ellipse("line", self.bx, L.arenaY + 20, r, r * 0.25)
    end
    g.setColor(0.6, 0.9, 0.5, 0.5)
    for i = 1, 4 do g.circle("fill", self.bx + math.sin(time * 3 + i * 2) * 30, L.arenaY + 16, 3) end
    return
  end
  local fl = self.flash > 0
  local rage = self.phase == 2
  local n = 12
  local pts = {}
  for i = 0, n do
    local u = i / n
    pts[#pts + 1] = {U.lerp(self.bx, self.x, u), U.lerp(self.by - 20, self.y, u) - math.sin(u * math.pi) * 60 + math.sin(time * 4 + i) * 3}
  end
  -- scaled coils, darker along the back, a pale belly and a ridge of fins
  for i = 1, #pts do
    local p = pts[i]
    local r = 26 - i * 0.7
    if fl then g.setColor(1, 1, 1) else g.setColor(0.2, 0.38, 0.3) end
    g.circle("fill", p[1], p[2], r)
    g.setColor(0.12, 0.26, 0.2)
    g.arc("fill", "pie", p[1], p[2], r, math.pi * 1.1, math.pi * 1.9)
    g.setColor(0.72, 0.7, 0.5)
    g.ellipse("fill", p[1] + 2, p[2] + r * 0.55, r * 0.6, r * 0.3)
    if i % 2 == 0 then
      g.setColor(0.35, 0.55, 0.42, 0.9)
      g.arc("line", "open", p[1], p[2] - r * 0.1, r * 0.6, math.pi * 1.2, math.pi * 1.8)
    end
    if i % 2 == 1 then
      g.setColor(rage and 0.7 or 0.55, rage and 0.2 or 0.22, 0.25)
      g.polygon("fill", p[1] - 7, p[2] - r + 2, p[1] - 2, p[2] - r - 14, p[1] + 7, p[2] - r + 2)
    end
  end
  -- the head: horned, long-snouted, a jaw full of fangs
  local x, y, f = self.x, self.y, self.face
  local open = (self.state == "biteTele" or self.state == "biteGo" or self.state == "spitTele") and 12 or 3
  if fl then g.setColor(1, 1, 1) else g.setColor(0.22, 0.42, 0.32) end
  g.polygon("fill", x - f * 24, y - 22, x + f * 18, y - 22, x + f * 50, y - 10 - open * 0.3, x + f * 50, y - 2 - open * 0.3, x - f * 24, y + 2)
  if fl then g.setColor(1, 1, 1) else g.setColor(0.18, 0.34, 0.26) end
  g.polygon("fill", x - f * 22, y + 2, x + f * 46, y + 4 + open * 0.5, x + f * 40, y + 14 + open * 0.5, x - f * 20, y + 14)
  g.setColor(0.95, 0.93, 0.85)
  for k = 0, 4 do
    local tx = x + f * (18 + k * 6)
    g.polygon("fill", tx, y - 2 - open * 0.3, tx + f * 3, y + 4 - open * 0.3 + open * 0.3, tx + f * 6, y - 2 - open * 0.3)
    g.polygon("fill", tx, y + 4 + open * 0.5, tx + f * 3, y - 2 + open * 0.3, tx + f * 6, y + 4 + open * 0.5)
  end
  g.setColor(0.8, 0.75, 0.6)
  g.polygon("fill", x - f * 14, y - 20, x - f * 34, y - 40, x - f * 22, y - 18)
  g.polygon("fill", x - f * 4, y - 22, x - f * 18, y - 46, x - f * 10, y - 20)
  local eyeC = rage and {1, 0.3, 0.15} or {1, 0.85, 0.2}
  g.setColor(eyeC)
  g.circle("fill", x + f * 10, y - 12, 5)
  g.setColor(0.05, 0.05, 0.05)
  g.ellipse("fill", x + f * 10, y - 12, 1.5, 4.5)
  if self.state == "spitTele" then
    g.setColor(0.55, 1, 0.4, 0.7)
    g.circle("fill", x + f * 50, y, 5 + math.sin(time * 30) * 2)
  end
  -- bog splash at the base
  g.setColor(0.25, 0.38, 0.25, 0.8)
  for i = 1, 5 do g.circle("fill", self.bx + math.sin(time * 6 + i) * 24, L.arenaY + 10 - math.abs(math.sin(time * 5 + i * 2)) * 14, 5) end
  if self.state == "stagger" then
    g.setColor(1, 0.92, 0.5)
    for i = 0, 3 do
      local a = time * 4 + i * 1.57
      local sx, sy = x + math.cos(a) * 30, y - 52 + math.sin(a) * 6
      g.polygon("fill", sx, sy - 4, sx + 1.5, sy - 1.5, sx + 4, sy, sx + 1.5, sy + 1.5, sx, sy + 4, sx - 1.5, sy + 1.5, sx - 4, sy, sx - 1.5, sy - 1.5)
    end
  end
end
mixin(Lev)

------------------------------------------------------------------------------ registry
local kinds = {condottiere = Cond, badessa = Bad, colosso = Col, leviatano = Lev}

function Bosses.new(kind, game)
  if kind == "divoratore" or not kinds[kind] then return Divoratore.new(game) end
  return kinds[kind].new(game)
end

function Bosses.fromSnap(r)
  if r.k == "divoratore" or not kinds[r.k] then return Divoratore.fromSnap(r) end
  local C = kinds[r.k]
  local b = setmetatable({kind = r.k, title = D.bossNames[r.k], isBoss = true, anim = 0, flash = 0, teles = {}, face = -1}, C)
  if r.k == "colosso" then b.hands = {{x = 0, y = 0}, {x = 0, y = 0}}; b.rise = 1 end
  if r.k == "badessa" then b.alpha = 1 end
  b:applySnap(r)
  return b
end

return Bosses
