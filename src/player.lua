-- Player: movement, shooting, skills, perks. Only the local player runs updateLocal;
-- everyone else's avatar is driven by network positions via updateRemote.
local U = require "src.util"
local D = require "src.data"
local Phys = require "src.physics"

local Player = {}
Player.__index = Player

local GRAV, JUMP, AIRJUMP, MAXFALL = 1800, 680, 600, 900

function Player.new(id, x, y, isLocal)
  local p = setmetatable({}, Player)
  p.id, p.x, p.y, p.w, p.h = id, x, y, 20, 28
  p.vx, p.vy = 0, 0
  p.tx, p.ty = x, y
  p.isLocal = isLocal
  p.color = D.playerColors[id] or {1, 1, 1}
  p.hp, p.maxHp, p.alive = 100, 100, true
  p.aim, p.face = 0, 1
  p.special = nil -- {id=, ammo=}
  p.slot = 1
  p.skill = "dash"
  p.skillCd = 0
  p.invuln, p.dashTime, p.shieldTime, p.overTime = 0, 0, 0, 0
  p.coyote, p.jumpBuffer, p.airJumps, p.dropTimer = 0, 0, 0, 0
  p.fireTimer, p.hurt, p.hitCd = 0, 0, 0
  p.perks = {}
  p.stats = {dmg = 1, rate = 1, speed = 1, cd = 1, pierce = 0, jumps = 0, leech = 0, darkRes = 0, ammo = 1}
  p.safeX, p.safeY = x, y
  p.onGround = false
  return p
end

function Player:cx() return self.x + self.w / 2 end
function Player:cy() return self.y + self.h / 2 end
function Player:gunPos()
  return self:cx() + math.cos(self.aim) * 16, self:cy() - 2 + math.sin(self.aim) * 16
end
function Player:weaponId()
  if not self.isLocal then return self.remoteWeapon or "pistol" end
  if self.slot == 2 and self.special then return self.special.id end
  return "pistol"
end
function Player:hasShield()
  if self.isLocal then return self.shieldTime > 0 end
  return self.remoteShield
end

function Player:swapWeapon(slot)
  if slot then
    if slot == 2 and not self.special then return end
    self.slot = slot
  else
    self.slot = (self.slot == 1 and self.special) and 2 or 1
  end
end

function Player:equip(pk)
  if pk.kind == "weapon" then
    local w = D.weapons[pk.item]
    if not w then return end
    self.special = {id = pk.item, ammo = math.floor(w.ammo * self.stats.ammo)}
    self.slot = 2
  elseif pk.kind == "skill" and D.skills[pk.item] then
    self.skill = pk.item
    self.skillCd = 0
  end
end

function Player:applyPerk(id, game)
  self.perks[#self.perks + 1] = id
  local s = self.stats
  if id == "vital" then
    self.maxHp = self.maxHp + 25
    game:localEvent("heal", {amt = 999, mh = self.maxHp})
  elseif id == "power" then s.dmg = s.dmg + 0.2
  elseif id == "haste" then s.rate = s.rate + 0.15
  elseif id == "jump" then s.jumps = s.jumps + 1
  elseif id == "pierce" then s.pierce = s.pierce + 1
  elseif id == "leech" then s.leech = s.leech + 4
  elseif id == "swift" then s.speed = s.speed + 0.12
  elseif id == "focus" then s.cd = s.cd * 0.8
  elseif id == "lantern" then s.darkRes = math.min(0.8, s.darkRes + 0.4)
  elseif id == "ammo" then
    s.ammo = s.ammo + 0.5
    if self.special then self.special.ammo = math.floor(D.weapons[self.special.id].ammo * s.ammo) end
  end
end

function Player:updateLocal(dt, game, inp)
  local L = game.level
  self.skillCd = math.max(0, self.skillCd - dt)
  self.invuln = math.max(0, self.invuln - dt)
  self.shieldTime = math.max(0, self.shieldTime - dt)
  self.overTime = math.max(0, self.overTime - dt)
  self.fireTimer = math.max(0, self.fireTimer - dt)
  self.hurt = math.max(0, self.hurt - dt)
  self.jumpBuffer = math.max(0, self.jumpBuffer - dt)
  self.dropTimer = math.max(0, self.dropTimer - dt)
  self.aim = U.atan2(inp.my - self:cy(), inp.mx - self:cx())
  self.face = math.cos(self.aim) >= 0 and 1 or -1
  if not self.alive then self.vx, self.vy = 0, 0; return end

  if self.dashTime > 0 then
    self.dashTime = self.dashTime - dt
    self.vx, self.vy = self.dashVx, self.dashVy
    if self.dashTime <= 0 then self.vx, self.vy = self.vx * 0.35, self.vy * 0.35 end
  else
    local dir = (inp.right and 1 or 0) - (inp.left and 1 or 0)
    local accel = self.onGround and 2400 or 1500
    self.vx = U.approach(self.vx, dir * 260 * self.stats.speed, accel * dt)
    self.vy = self.vy + GRAV * dt
    if inp.down and not self.onGround then self.vy = self.vy + 1400 * dt end
    if not inp.jumpHeld and self.vy < -260 then self.vy = -260 end -- short hop when released
    self.vy = math.min(self.vy, MAXFALL + (inp.down and 300 or 0))
    if self.onGround then
      self.coyote = 0.1
      self.airJumps = self.stats.jumps
    else
      self.coyote = self.coyote - dt
    end
    if self.jumpBuffer > 0 then
      if self.coyote > 0 then
        self.vy, self.coyote, self.jumpBuffer = -JUMP, 0, 0
        game:addParticles(self:cx(), self.y + self.h, 6, {0.6, 0.6, 0.7}, 80, 0.3)
      elseif self.airJumps > 0 then
        self.airJumps = self.airJumps - 1
        self.vy, self.jumpBuffer = -AIRJUMP, 0
        game:addRing(self:cx(), self.y + self.h, 18, self.color, 0.25)
      end
    end
    if inp.down and self.onGround then self.dropTimer = 0.2 end
  end

  Phys.move(self, L, dt, self.dropTimer > 0)

  -- remember last fully-supported position for pit recovery
  if self.onGround then
    local T = L.TILE
    local by = math.floor((self.y + self.h + 1) / T) + 1
    if L:get(math.floor(self.x / T) + 1, by) ~= 0 and L:get(math.floor((self.x + self.w) / T) + 1, by) ~= 0 then
      self.safeX, self.safeY = self.x, self.y
    end
  end
  if self.y > L.H * L.TILE + 60 then
    self.x, self.y, self.vx, self.vy = self.safeX, self.safeY, 0, 0
    self.invuln = math.max(self.invuln, 1.0)
    game:localEvent("fall", {})
  end

  if inp.fire and self.fireTimer <= 0 then self:shoot(game) end
  if inp.skillPressed and self.skillCd <= 0 then self:useSkill(game, inp) end
end

function Player:shoot(game)
  local wid = self:weaponId()
  local w = D.weapons[wid]
  self.fireTimer = w.rate / (self.stats.rate * (self.overTime > 0 and 2 or 1))
  local gx, gy = self:gunPos()
  local angles = {}
  for i = 1, w.count do
    local off
    if w.count > 1 then off = ((i - (w.count + 1) / 2) / w.count) * w.spread * 2 + (love.math.random() - 0.5) * 0.06
    else off = (love.math.random() - 0.5) * 2 * w.spread end
    angles[i] = self.aim + off
  end
  game:firePlayerShot(self, wid, gx, gy, angles)
  if self.slot == 2 and self.special then
    self.special.ammo = self.special.ammo - 1
    if self.special.ammo <= 0 then
      self.special, self.slot = nil, 1
      game:addText(self:cx(), self.y - 14, "Out of ammo", {1, 0.6, 0.4})
    end
  end
  if w.recoil and self.dashTime <= 0 then self.vx = self.vx - math.cos(self.aim) * w.recoil end
end

function Player:useSkill(game, inp)
  local id, sk = self.skill, D.skills[self.skill]
  if id == "dash" then
    self.dashVx, self.dashVy = math.cos(self.aim) * 1000, math.sin(self.aim) * 1000
    self.dashTime = 0.16
    self.invuln = math.max(self.invuln, 0.26)
    game:addParticles(self:cx(), self:cy(), 10, self.color, 120, 0.35)
  elseif id == "shield" then
    self.shieldTime = sk.dur
    self.invuln = math.max(self.invuln, sk.dur)
  elseif id == "flare" then
    game:localEvent("flare", {x = self:cx(), y = self:cy()})
  elseif id == "blink" then
    local cx, cy = self:cx(), self:cy()
    local dx, dy = inp.mx - cx, inp.my - cy
    local d = math.sqrt(dx * dx + dy * dy)
    if d > sk.range then dx, dy = dx / d * sk.range, dy / d * sk.range end
    local L = game.level
    for i = 20, 0, -1 do
      local t = i / 20
      local nx, ny = cx + dx * t - self.w / 2, math.max(0, cy + dy * t - self.h / 2)
      if game.bossActive then nx = math.max(nx, L.arenaX + 4) end
      if not L:rectSolid(nx, ny, self.w, self.h) then
        game:addParticles(cx, cy, 12, self.color, 150, 0.4)
        self.x, self.y = nx, ny
        self.vy = math.min(self.vy, 0)
        game:addRing(self:cx(), self:cy(), 30, self.color, 0.3)
        break
      end
    end
    self.invuln = math.max(self.invuln, 0.2)
  elseif id == "overcharge" then
    self.overTime = sk.dur
    game:addRing(self:cx(), self:cy(), 40, {1, 0.8, 0.3}, 0.4)
  end
  self.skillCd = sk.cd * self.stats.cd
end

function Player:updateRemote(dt)
  if U.dist(self.x, self.y, self.tx, self.ty) > 220 then
    self.x, self.y = self.tx, self.ty
  else
    local k = math.min(1, dt * 15)
    self.x, self.y = U.lerp(self.x, self.tx, k), U.lerp(self.y, self.ty, k)
  end
  self.hurt = math.max(0, self.hurt - dt)
  self.invuln = math.max(0, self.invuln - dt)
  self.face = math.cos(self.aim) >= 0 and 1 or -1
end

function Player:draw(game)
  local g = love.graphics
  local cx, cy = self:cx(), self:cy()
  local c = self.color
  if not self.alive then
    local bob = math.sin(game.time * 3 + self.id) * 4
    g.setColor(c[1], c[2], c[3], 0.3)
    g.circle("line", cx, cy + bob, 12)
    g.circle("fill", cx - 4, cy - 2 + bob, 2)
    g.circle("fill", cx + 4, cy - 2 + bob, 2)
    return
  end
  -- lantern glow
  g.setBlendMode("add")
  g.setColor(c[1] * 0.10, c[2] * 0.10, c[3] * 0.08, 1)
  g.circle("fill", cx, cy, 90)
  g.setColor(c[1] * 0.12, c[2] * 0.12, c[3] * 0.10, 1)
  g.circle("fill", cx, cy, 50)
  g.setBlendMode("alpha")

  local blink = self.invuln > 0 and self.dashTime <= 0 and not self:hasShield() and math.floor(game.time * 20) % 2 == 0
  local flash = self.hurt > 0 and math.floor(self.hurt * 30) % 2 == 0
  if flash then g.setColor(1, 1, 1) else g.setColor(c[1], c[2], c[3], blink and 0.4 or 1) end
  g.rectangle("fill", self.x, self.y, self.w, self.h, 5, 5)
  g.setColor(c[1] * 0.6, c[2] * 0.6, c[3] * 0.6)
  g.rectangle("fill", self.x, self.y + self.h - 6, self.w, 6, 3, 3)
  -- eye
  g.setColor(0.05, 0.05, 0.12)
  g.rectangle("fill", cx + self.face * 4 - 3, self.y + 7, 6, 6, 2, 2)
  -- gun
  local gx, gy = self:gunPos()
  local wc = D.weapons[self:weaponId()].color
  g.setLineWidth(5)
  g.setColor(0.8, 0.8, 0.88)
  g.line(cx, cy - 2, gx, gy)
  g.setLineWidth(1)
  g.setColor(wc)
  g.circle("fill", gx, gy, 3)
  if self:hasShield() then
    g.setColor(1, 0.9, 0.5, 0.25)
    g.circle("fill", cx, cy, 26)
    g.setColor(1, 0.9, 0.5, 0.9)
    g.circle("line", cx, cy, 26)
  end
  if self.isLocal and self.overTime > 0 then
    g.setColor(1, 0.8, 0.3, 0.6)
    g.circle("line", cx, cy, 20 + math.sin(game.time * 20) * 2)
  end
  if game.multiplayer then
    g.setFont(Fonts.tiny)
    g.setColor(c)
    g.printf("P" .. self.id, cx - 30, self.y - 26, 60, "center")
    if not self.isLocal then
      g.setColor(0, 0, 0, 0.6)
      g.rectangle("fill", cx - 15, self.y - 10, 30, 4)
      g.setColor(0.9, 0.3, 0.35)
      g.rectangle("fill", cx - 15, self.y - 10, 30 * U.clamp(self.hp / self.maxHp, 0, 1), 4)
    end
  end
end

return Player
