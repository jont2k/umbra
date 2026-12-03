-- Player: movement, melee combos, parry, skills, virtues. Only the local player runs updateLocal;
-- other players' avatars are driven by network positions via updateRemote.
local U = require "src.util"
local D = require "src.data"
local Phys = require "src.physics"

local Player = {}
Player.__index = Player

local GRAV, JUMP, AIRJUMP, MAXFALL = 1800, 680, 600, 900
local SKIN = {0.93, 0.78, 0.62}

function Player.new(id, x, y, isLocal)
  local p = setmetatable({}, Player)
  p.id, p.x, p.y, p.w, p.h = id, x, y, 20, 28
  p.vx, p.vy = 0, 0
  p.tx, p.ty = x, y
  p.isLocal = isLocal
  p.color = D.playerColors[id] or {1, 1, 1}
  p.hp, p.maxHp, p.alive = 100, 100, true
  p.aim, p.face = 0, 1
  p.weapon = "spada"
  p.skill = "passo"
  p.skillCd = 0
  p.swingTimer, p.comboIdx, p.comboTimer = 0, 0, 0
  p.swing = nil
  p.parryT, p.parryCd, p.riposteT = 0, 0, 0
  p.invuln, p.dashTime, p.shieldTime, p.overTime = 0, 0, 0, 0
  p.coyote, p.jumpBuffer, p.airJumps, p.dropTimer = 0, 0, 0, 0
  p.hurt, p.hitCd = 0, 0
  p.perks = {}
  p.stats = {dmg = 1, rate = 1, speed = 1, cd = 1, reach = 1, jumps = 0, leech = 0, darkRes = 0, parry = 1, parryHeal = 0}
  p.safeX, p.safeY = x, y
  p.onGround = false
  p.walk = 0
  return p
end

function Player:cx() return self.x + self.w / 2 end
function Player:cy() return self.y + self.h / 2 end
function Player:handPos() return self:cx() + self.face * 5, self.y + 15 end
function Player:weaponId()
  if not self.isLocal then return self.remoteWeapon or "spada" end
  return self.weapon
end
function Player:hasShield()
  if self.isLocal then return self.shieldTime > 0 end
  return self.remoteShield
end

function Player:equip(pk)
  if pk.kind == "weapon" and D.weapons[pk.item] then
    self.weapon = pk.item
    self.comboIdx, self.comboTimer = 0, 0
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
  elseif id == "reach" then s.reach = s.reach + 0.2
  elseif id == "leech" then s.leech = s.leech + 4
  elseif id == "swift" then s.speed = s.speed + 0.12
  elseif id == "focus" then s.cd = s.cd * 0.8
  elseif id == "lantern" then s.darkRes = math.min(0.8, s.darkRes + 0.4)
  elseif id == "parry" then s.parry = s.parry + 0.5; s.parryHeal = s.parryHeal + 6
  end
end

function Player:updateLocal(dt, game, inp)
  local L = game.level
  local w = D.weapons[self.weapon]
  self.skillCd = math.max(0, self.skillCd - dt)
  self.invuln = math.max(0, self.invuln - dt)
  self.shieldTime = math.max(0, self.shieldTime - dt)
  self.overTime = math.max(0, self.overTime - dt)
  self.swingTimer = math.max(0, self.swingTimer - dt)
  self.comboTimer = math.max(0, self.comboTimer - dt)
  self.parryT = math.max(0, self.parryT - dt)
  self.parryCd = math.max(0, self.parryCd - dt)
  self.riposteT = math.max(0, self.riposteT - dt)
  self.hurt = math.max(0, self.hurt - dt)
  self.jumpBuffer = math.max(0, self.jumpBuffer - dt)
  self.dropTimer = math.max(0, self.dropTimer - dt)
  if self.swing then
    self.swing.t = self.swing.t + dt
    if self.swing.t >= self.swing.dur then self.swing = nil end
  end
  self.aim = U.atan2(inp.my - self:cy(), inp.mx - self:cx())
  if not self.swing then self.face = math.cos(self.aim) >= 0 and 1 or -1 end
  if not self.alive then self.vx, self.vy = 0, 0; return end

  if self.dashTime > 0 then
    self.dashTime = self.dashTime - dt
    self.vx, self.vy = self.dashVx, self.dashVy
    if self.dashTime <= 0 then self.vx, self.vy = self.vx * 0.35, self.vy * 0.35 end
  else
    local dir = (inp.right and 1 or 0) - (inp.left and 1 or 0)
    local speed = 260 * self.stats.speed
    if self.swingTimer > 0 and w.slow then speed = speed * w.slow end
    if self.parryT > 0 then speed = speed * 0.4 end
    local accel = self.onGround and 2400 or 1500
    self.vx = U.approach(self.vx, dir * speed, accel * dt)
    self.vy = self.vy + GRAV * dt
    if inp.down and not self.onGround then self.vy = self.vy + 1400 * dt end
    if not inp.jumpHeld and self.vy < -260 then self.vy = -260 end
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
        game:addParticles(self:cx(), self.y + self.h, 6, {0.75, 0.68, 0.55}, 80, 0.3)
      elseif self.airJumps > 0 then
        self.airJumps = self.airJumps - 1
        self.vy, self.jumpBuffer = -AIRJUMP, 0
        game:addRing(self:cx(), self.y + self.h, 18, D.gold, 0.25)
      end
    end
    if inp.down and self.onGround then self.dropTimer = 0.2 end
  end

  Phys.move(self, L, dt, self.dropTimer > 0)
  if self.onGround and math.abs(self.vx) > 20 then self.walk = self.walk + dt * math.abs(self.vx) / 30 end

  if self.onGround then
    local T = L.TILE
    local by = math.floor((self.y + self.h + 1) / T) + 1
    local a, b = L:get(math.floor(self.x / T) + 1, by), L:get(math.floor((self.x + self.w) / T) + 1, by)
    if a ~= 0 and b ~= 0 and a ~= 3 and b ~= 3 then
      self.safeX, self.safeY = self.x, self.y
    end
  end
  -- spikes: bounce off and take a hit (the host applies the damage)
  if self.onGround and not self.ride then
    local T = L.TILE
    local by = math.floor((self.y + self.h + 1) / T) + 1
    if L:get(math.floor((self.x + 2) / T) + 1, by) == 3 or L:get(math.floor((self.x + self.w - 2) / T) + 1, by) == 3 then
      self.vy = -520
      game:addParticles(self:cx(), self.y + self.h, 8, {0.8, 0.8, 0.85}, 140, 0.3)
      if self.invuln <= 0 then
        self.invuln = 0.6
        game:localEvent("spike", {})
      end
    end
  end
  if self.y > L.H * L.TILE + 60 then
    self.x, self.y, self.vx, self.vy = self.safeX, self.safeY, 0, 0
    self.invuln = math.max(self.invuln, 1.0)
    game:localEvent("fall", {})
  end

  if inp.parryPressed and self.parryCd <= 0 then
    self.parryT = D.parry.window * self.stats.parry
    self.parryCd = D.parry.cd
    self.swing = nil
    game:localEvent("parry", {w = self.parryT})
  end
  if inp.fire and self.swingTimer <= 0 and self.parryT <= 0 then self:attack(game) end
  if inp.skillPressed and self.skillCd <= 0 then self:useSkill(game, inp) end
end

function Player:attack(game)
  local w = D.weapons[self.weapon]
  local rateMul = self.stats.rate * (self.overTime > 0 and 1.8 or 1)
  if self.comboTimer > 0 then self.comboIdx = self.comboIdx % w.combo + 1 else self.comboIdx = 1 end
  local finisher = self.comboIdx == w.combo
  self.swingTimer = w.rate / rateMul * (finisher and 1.35 or 1)
  self.comboTimer = self.swingTimer + 0.4
  local a = self.aim
  self.face = math.cos(a) >= 0 and 1 or -1
  local mul = self.stats.dmg * (finisher and w.finisher or 1)
  if self.riposteT > 0 then
    mul = mul * D.parry.riposteMul
    self.riposteT = 0
  end
  if self.onGround and self.dashTime <= 0 then self.vx = self.vx + math.cos(a) * w.lunge end
  local hit = game:playerSwing(self, self.weapon, self:cx(), self:cy(), a, self.comboIdx, mul, self.stats.reach)
  -- downward strike in the air bounces you off whatever you hit
  if hit and not self.onGround and math.sin(a) > 0.5 then
    self.vy = -560
    self.airJumps = self.stats.jumps
  end
end

function Player:startSwingFx(wid, a, idx)
  local w = D.weapons[wid] or D.weapons.spada
  self.swing = {a = a, t = 0, dur = math.min(0.2, w.rate * 0.85 + 0.04), idx = idx, wid = wid}
  self.face = math.cos(a) >= 0 and 1 or -1
end

function Player:useSkill(game, inp)
  local id, sk = self.skill, D.skills[self.skill]
  if id == "passo" then
    self.dashVx, self.dashVy = math.cos(self.aim) * 1000, math.sin(self.aim) * 1000
    self.dashTime = 0.16
    self.invuln = math.max(self.invuln, 0.26)
    game:addParticles(self:cx(), self:cy(), 10, self.color, 120, 0.35)
  elseif id == "aegis" then
    self.shieldTime = sk.dur
    self.invuln = math.max(self.invuln, sk.dur)
  elseif id == "lux" then
    game:localEvent("flare", {x = self:cx(), y = self:cy()})
  elseif id == "fumo" then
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
        game:addParticles(cx, cy, 16, {0.55, 0.5, 0.48}, 120, 0.5)
        self.x, self.y = nx, ny
        self.vy = math.min(self.vy, 0)
        game:addParticles(self:cx(), self:cy(), 12, {0.55, 0.5, 0.48}, 90, 0.4)
        break
      end
    end
    self.invuln = math.max(self.invuln, 0.2)
  elseif id == "furia" then
    self.overTime = sk.dur
    game:addRing(self:cx(), self:cy(), 40, D.crimson, 0.4)
  elseif id == "archibugio" then
    local hx, hy = self:handPos()
    game:firePlayerShot(self, "shot", hx, hy, {self.aim})
    game:addParticles(hx + math.cos(self.aim) * 14, hy + math.sin(self.aim) * 14, 10, {0.8, 0.78, 0.75}, 90, 0.6)
    self.vx = self.vx - math.cos(self.aim) * 160
  end
  self.skillCd = sk.cd * self.stats.cd
end

function Player:updateRemote(dt)
  if U.dist(self.x, self.y, self.tx, self.ty) > 220 then
    self.x, self.y = self.tx, self.ty
  else
    local k = math.min(1, dt * 15)
    local ox = self.x
    self.x, self.y = U.lerp(self.x, self.tx, k), U.lerp(self.y, self.ty, k)
    self.walk = self.walk + math.abs(self.x - ox) / 30
  end
  self.hurt = math.max(0, self.hurt - dt)
  self.invuln = math.max(0, self.invuln - dt)
  self.parryT = math.max(0, self.parryT - dt)
  if self.swing then
    self.swing.t = self.swing.t + dt
    if self.swing.t >= self.swing.dur then self.swing = nil end
  else
    self.face = math.cos(self.aim) >= 0 and 1 or -1
  end
end

------------------------------------------------------------------------------ drawing
-- Draws a weapon from the hand (hx, hy) pointing at angle ang. ext = extra thrust length.
function Player.drawWeapon(wid, hx, hy, ang, ext)
  local g = love.graphics
  local w = D.weapons[wid] or D.weapons.spada
  local ca, sa = math.cos(ang), math.sin(ang)
  local len = w.len + (ext or 0)
  local px, py = -sa, ca
  local steel, gold, wood = {0.86, 0.86, 0.9}, D.gold, {0.45, 0.3, 0.16}
  local function blade(ox, oy, l, width)
    local tipx, tipy = ox + ca * l, oy + sa * l
    g.setLineWidth(width)
    g.setColor(steel)
    g.line(ox, oy, tipx, tipy)
    g.setLineWidth(2)
    g.setColor(gold)
    g.line(ox - px * 5, oy - py * 5, ox + px * 5, oy + py * 5)
    g.setColor(0.35, 0.2, 0.1)
    g.line(ox, oy, ox - ca * 5, oy - sa * 5)
  end
  if w.pole then
    g.setLineWidth(3)
    g.setColor(wood)
    g.line(hx - ca * 14, hy - sa * 14, hx + ca * len, hy + sa * len)
    local tx, ty = hx + ca * len, hy + sa * len
    g.setColor(steel)
    g.polygon("fill", tx - ca * 12 + px * 2, ty - sa * 12 + py * 2, tx + px * 11, ty + py * 11, tx - ca * 2 + px * 2, ty - sa * 2 + py * 2)
    g.polygon("fill", tx, ty, tx + ca * 10, ty + sa * 10, tx - ca * 3 - px * 3, ty - sa * 3 - py * 3)
  elseif w.quake then
    g.setLineWidth(3)
    g.setColor(wood)
    g.line(hx - ca * 4, hy - sa * 4, hx + ca * len, hy + sa * len)
    local tx, ty = hx + ca * len, hy + sa * len
    g.setColor(0.5, 0.5, 0.55)
    g.polygon("fill", tx - px * 9 - ca * 5, ty - py * 9 - sa * 5, tx + px * 9 - ca * 5, ty + py * 9 - sa * 5,
                      tx + px * 9 + ca * 5, ty + py * 9 + sa * 5, tx - px * 9 + ca * 5, ty - py * 9 + sa * 5)
  elseif w.twin then
    blade(hx, hy, len, 2)
    blade(hx - px * 6, hy - py * 6, len - 2, 2)
  else
    blade(hx, hy, len, w.slow and 4 or (w.thrust and 1.5 or 2.5))
  end
  g.setLineWidth(1)
end

function Player:draw(game)
  local g = love.graphics
  local cx = self:cx()
  local c = self.color
  local t = game.time
  local f = self.face
  if not self.alive then
    local bob = math.sin(t * 3 + self.id) * 4
    g.setColor(0.95, 0.9, 0.75, 0.35)
    g.circle("line", cx, self:cy() + bob, 12)
    g.ellipse("line", cx, self:cy() - 16 + bob, 9, 3)
    return
  end
  -- candle-warm glow
  g.setBlendMode("add")
  g.setColor(0.05, 0.035, 0.012, 1)
  g.circle("fill", cx, self:cy(), 44)
  g.setBlendMode("alpha")

  local x, y = self.x, self.y
  local blink = self.invuln > 0 and self.dashTime <= 0 and not self:hasShield() and math.floor(t * 20) % 2 == 0
  local a = blink and 0.4 or 1
  local flash = self.hurt > 0 and math.floor(self.hurt * 30) % 2 == 0
  local function col(r, gg, b) if flash then g.setColor(1, 1, 1, a) else g.setColor(r, gg, b, a) end end

  -- cape
  local flutter = math.sin(t * 8 + self.id) * 3 - math.min(8, math.abs(self.vx) / 40)
  col(c[1] * 0.55, c[2] * 0.55, c[3] * 0.55)
  g.polygon("fill", cx - f * 3, y + 9, cx - f * 9, y + 9, cx - f * (14 - flutter), y + 25, cx - f * 4, y + 23)
  -- legs (hose + boots)
  local step = math.sin(self.walk * 1.6) * (self.onGround == false and 0 or 3)
  col(0.2, 0.15, 0.12)
  g.rectangle("fill", cx - 5 + step, y + 19, 4, 9)
  g.rectangle("fill", cx + 1 - step, y + 19, 4, 9)
  -- doublet with gold belt
  col(c[1], c[2], c[3])
  g.rectangle("fill", x + 4, y + 9, 12, 11, 3, 3)
  col(c[1] * 0.75, c[2] * 0.75, c[3] * 0.75)
  g.rectangle("fill", x + 4, y + 9, 12, 3, 2, 2)
  col(D.gold[1], D.gold[2], D.gold[3])
  g.rectangle("fill", x + 4, y + 18, 12, 2)
  -- ruff collar + head
  col(0.96, 0.94, 0.88)
  g.ellipse("fill", cx, y + 9, 6, 2)
  col(SKIN[1], SKIN[2], SKIN[3])
  g.circle("fill", cx + f, y + 5, 5)
  g.setColor(0.15, 0.1, 0.08, a)
  g.rectangle("fill", cx + f * 3, y + 4, 2, 2)
  -- beret with feather
  col(0.16, 0.1, 0.08)
  g.ellipse("fill", cx - f, y + 1, 8, 3)
  col(math.min(1, c[1] + 0.25), math.min(1, c[2] + 0.25), math.min(1, c[3] + 0.25))
  g.setLineWidth(2)
  g.line(cx - f * 4, y, cx - f * 9, y - 5, cx - f * 14, y - 4)
  g.setLineWidth(1)

  -- weapon / swing
  local wid = self:weaponId()
  local wd = D.weapons[wid] or D.weapons.spada
  local hx, hy = self:handPos()
  if self.parryT > 0 then
    local pa = self.aim
    Player.drawWeapon(wid, hx, hy, -math.pi / 2 + f * 0.25, 0)
    g.setColor(1, 0.9, 0.55, 0.9)
    g.setLineWidth(3)
    g.arc("line", "open", cx, self:cy(), 22, pa - 1.1, pa + 1.1)
    g.setLineWidth(1)
  elseif self.swing then
    local s = self.swing
    local k = U.clamp(s.t / s.dur, 0, 1)
    local e = 1 - (1 - k) * (1 - k)
    local reach = wd.reach * (self.isLocal and self.stats.reach or 1)
    if wd.thrust then
      Player.drawWeapon(wid, hx, hy, s.a, math.sin(k * math.pi) * reach * 0.55)
      g.setColor(1, 0.95, 0.8, (1 - k) * 0.6)
      g.setLineWidth(2)
      g.line(hx, hy, hx + math.cos(s.a) * reach, hy + math.sin(s.a) * reach)
    else
      local arc = wd.arc * (s.idx == wd.combo and 1.25 or 1)
      local dir = (s.idx % 2 == 1) and 1 or -1
      local a0, a1 = s.a - dir * arc / 2, s.a + dir * arc / 2
      local cur = U.lerp(a0, a1, e)
      local lo, hi = math.min(a0, cur), math.max(a0, cur)
      g.setColor(1, 0.94, 0.78, 0.55 * (1 - k))
      g.setLineWidth(s.idx == wd.combo and 9 or 6)
      g.arc("line", "open", cx, self:cy(), reach * 0.8, lo, hi)
      g.setColor(1, 1, 1, 0.8 * (1 - k))
      g.setLineWidth(2)
      g.arc("line", "open", cx, self:cy(), reach * 0.92, lo, hi)
      g.setLineWidth(1)
      Player.drawWeapon(wid, hx, hy, cur, 0)
    end
  else
    -- guard stance: blade held low and forward, leaning toward the cursor
    local rest = f > 0 and 0.7 or (math.pi - 0.7)
    local ang = U.atan2(math.sin(self.aim) + math.sin(rest), math.cos(self.aim) + math.cos(rest))
    Player.drawWeapon(wid, hx, hy, ang, 0)
  end

  if self:hasShield() then
    g.setColor(1, 0.85, 0.4, 0.18)
    g.circle("fill", cx, self:cy(), 27)
    g.setColor(1, 0.85, 0.4, 0.9)
    g.setLineWidth(2)
    g.circle("line", cx, self:cy(), 27)
    g.setLineWidth(1)
  end
  if self.isLocal and self.overTime > 0 then
    g.setColor(0.85, 0.15, 0.15, 0.6)
    g.circle("line", cx, self:cy(), 20 + math.sin(t * 20) * 2)
  end
  if self.isLocal and self.riposteT > 0 then
    g.setColor(1, 0.85, 0.3, 0.8)
    g.circle("line", cx, self:cy(), 16 + math.sin(t * 25) * 2)
  end
  if game.multiplayer then
    g.setFont(Fonts.tiny)
    g.setColor(0.1, 0.06, 0.03, 0.8)
    g.printf("P" .. self.id, cx - 29, self.y - 25, 60, "center")
    g.setColor(c)
    g.printf("P" .. self.id, cx - 30, self.y - 26, 60, "center")
    if not self.isLocal then
      g.setColor(0.2, 0.12, 0.08, 0.7)
      g.rectangle("fill", cx - 15, self.y - 10, 30, 4)
      g.setColor(D.crimson)
      g.rectangle("fill", cx - 15, self.y - 10, 30 * U.clamp(self.hp / self.maxHp, 0, 1), 4)
    end
  end
end

return Player
