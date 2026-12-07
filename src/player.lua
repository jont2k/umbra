-- Player: movement, melee combos, parry, roll, gadgets, relics. Only the local player runs updateLocal;
-- other players' avatars are driven by network positions via updateRemote.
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
  p.weapon = "spada"
  p.skill = "passo"
  p.skillCd = 0
  p.swingTimer, p.comboIdx, p.comboTimer = 0, 0, 0
  p.swing = nil
  p.parryT, p.parryCd, p.riposteT = 0, 0, 0
  p.rollT, p.rollCd, p.rollDir, p.airRolled, p.rollSpin = 0, 0, 1, false, 0
  p.coins = 0
  p.invuln, p.dashTime, p.shieldTime, p.overTime = 0, 0, 0, 0
  p.coyote, p.jumpBuffer, p.airJumps, p.dropTimer = 0, 0, 0, 0
  p.hurt, p.hitCd = 0, 0
  p.relics, p.relicList = {}, {}   -- set + ordered list of relic ids
  p.swingCount, p.killCharge, p.barrier, p.heartUsed = 0, 0, false, false
  p.echoes = {}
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
function Player:isRolling()
  if self.isLocal then return self.rollT > 0 end
  return self.remoteRoll
end
function Player:hasShield()
  if self.isLocal then return self.shieldTime > 0 end
  return self.remoteShield
end
function Player:hasBarrier()
  if self.isLocal then return self.barrier end
  return self.remoteBarrier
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

function Player:hasRelic(id) return self.relics[id] == true end

function Player:addRelic(id)
  if not D.relicById[id] or self.relics[id] then return end
  self.relics[id] = true
  self.relicList[#self.relicList + 1] = id
  if id == "cloud" then self.stats.jumps = self.stats.jumps + 1 end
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
  self.rollCd = math.max(0, self.rollCd - dt)
  self.hurt = math.max(0, self.hurt - dt)
  self.jumpBuffer = math.max(0, self.jumpBuffer - dt)
  self.dropTimer = math.max(0, self.dropTimer - dt)
  if self.swing then
    self.swing.t = self.swing.t + dt
    if self.swing.t >= self.swing.dur then self.swing = nil end
  end
  self.aim = U.atan2(inp.my - self:cy(), inp.mx - self:cx())
  self.aimX, self.aimY = inp.mx, inp.my
  -- Hawk Familiar: a spirit hawk shoots the nearest foe every 2.5s
  if self:hasRelic("hawk") and self.alive then
    self.hawkT = (self.hawkT or 2.5) - dt
    if self.hawkT <= 0 then
      local best, bd = nil, 520
      for _, e in ipairs(game.enemies) do
        if not e.dead then
          local d = U.dist(self:cx(), self:cy(), e.x + e.w / 2, e.y + e.h / 2)
          if d < bd then best, bd = e, d end
        end
      end
      if best then
        self.hawkT = 2.5
        local hx, hy = self:cx() + math.cos(game.time * 2) * 22, self.y - 22
        local a = U.atan2(best.y + best.h / 2 - hy, best.x + best.w / 2 - hx)
        game:firePlayerShot(self, "arrow", hx, hy, {a - 0.04}, self.stats.dmg * 0.9)
      else
        self.hawkT = 0.3
      end
    end
  end
  if not self.swing then self.face = math.cos(self.aim) >= 0 and 1 or -1 end
  if not self.alive then self.vx, self.vy = 0, 0; return end

  -- dodge roll: Shift. Untouchable for the first part of the roll; once per jump in the air.
  if inp.rollPressed and self.rollCd <= 0 and self.rollT <= 0 and self.dashTime <= 0 and not (not self.onGround and self.airRolled) then
    local dir = (inp.right and 1 or 0) - (inp.left and 1 or 0)
    self.rollDir = dir ~= 0 and dir or self.face
    self.face = self.rollDir
    self.rollT, self.rollCd = D.roll.time, D.roll.cd
    self.invuln = math.max(self.invuln, D.roll.iframes)
    self.swing, self.parryT = nil, 0
    if not self.onGround then self.airRolled = true; self.vy = math.min(self.vy, 80) end
    game:addParticles(self:cx(), self.y + self.h, 8, {0.6, 0.58, 0.55}, 100, 0.35)
    if self:hasRelic("mines") then game:firePlayerShot(self, "mine", self:cx(), self.y + self.h - 8, {0}) end
  end
  if self.onGround then self.airRolled = false end

  if self.rollT > 0 then
    self.rollT = self.rollT - dt
    self.rollSpin = self.rollSpin + dt * 22 * self.rollDir
    self.vx = self.rollDir * D.roll.speed * self.stats.speed * (0.55 + 0.45 * math.max(0, self.rollT) / D.roll.time)
    self.vy = math.min(self.vy + GRAV * dt, MAXFALL)
    if self.onGround then self.coyote = 0.1 end
    if self.jumpBuffer > 0 and self.coyote > 0 then
      self.vy, self.coyote, self.jumpBuffer, self.rollT = -JUMP, 0, 0, 0 -- roll-jump keeps the momentum
    end
  elseif self.dashTime > 0 then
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

  -- ghost-blade echoes of earlier swings
  for i = #self.echoes, 1, -1 do
    local ec = self.echoes[i]
    ec.t = ec.t - dt
    if ec.t <= 0 then
      table.remove(self.echoes, i)
      if D.weapons[ec.wid].ranged then
        self:loose(game, ec.wid, ec.a, ec.idx, ec.mul, true)
      else
        game:playerSwing(self, ec.wid, self:cx(), self:cy(), ec.a, ec.idx, ec.mul, self.stats.reach, {ghost = true})
      end
    end
  end
  if self.rollT > 0 then
    -- Gimbal Harness: attacking mid-roll spins the blade all the way round
    if inp.fire and self.swingTimer <= 0 and self:hasRelic("spin") then
      self.swingTimer = 0.32
      game:playerSwing(self, self.weapon, self:cx(), self:cy(), self.aim, 1, self.stats.dmg * 1.2, self.stats.reach, {spin = true})
    end
    return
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
  local wid = self.weapon
  local w = D.weapons[wid]
  local rateMul = self.stats.rate * (self.overTime > 0 and 1.8 or 1)
  if self.comboTimer > 0 then self.comboIdx = self.comboIdx % w.combo + 1 else self.comboIdx = 1 end
  local idx = self.comboIdx
  local finisher = idx == w.combo
  self.swingTimer = w.rate / rateMul * (finisher and 1.35 or 1)
  self.comboTimer = self.swingTimer + 0.4
  local a = self.aim
  self.face = math.cos(a) >= 0 and 1 or -1
  -- Roulette Breech: every 4th swing borrows a random other weapon at finisher power
  self.swingCount = self.swingCount + 1
  local opts
  if self:hasRelic("roulette") and self.swingCount % 4 == 0 then
    local pool = {}
    for id in pairs(D.weapons) do if id ~= self.weapon then pool[#pool + 1] = id end end
    table.sort(pool)
    wid = pool[love.math.random(1, #pool)]
    w = D.weapons[wid]
    idx, finisher = w.combo, true
    opts = {roulette = true}
    game:addText(self:cx(), self.y - 34, w.name .. "!", D.brass)
  end
  local mul = self.stats.dmg * (finisher and w.finisher or 1)
  if self:hasRelic("bloodpact") and self.hp < self.maxHp * 0.4 then mul = mul * 2 end
  if self.riposteT > 0 then
    mul = mul * D.parry.riposteMul
    self.riposteT = 0
  end
  if self.onGround and self.dashTime <= 0 then self.vx = self.vx + math.cos(a) * w.lunge end
  local hit
  if w.ranged then
    self:loose(game, wid, a, idx, mul)
  else
    hit = game:playerSwing(self, wid, self:cx(), self:cy(), a, idx, mul, self.stats.reach, opts)
  end
  if self:hasRelic("echo") then
    self.echoes[#self.echoes + 1] = {t = 0.16, wid = wid, a = a, idx = idx, mul = mul * 0.5}
  end
  if finisher and self:hasRelic("starfall") and self.aimX then
    game:firePlayerShot(self, "star", self.aimX + 60, self.aimY - 418, {math.pi / 2 + 0.14}, self.stats.dmg)
  end
  if finisher and self:hasRelic("overpress") then
    game:firePlayerShot(self, "wave", self:cx() + math.cos(a) * 20, self:cy() + math.sin(a) * 20, {a})
  end
  -- downward strike in the air bounces you off whatever you hit
  if hit and not self.onGround and math.sin(a) > 0.5 then
    self.vy = -560
    self.airJumps = self.stats.jumps
  end
end

-- Ranged weapons: loose an arrow / firebolt at the cursor. Finishers volley or throw a fireball.
function Player:loose(game, wid, a, idx, mul, ghost)
  local w = D.weapons[wid]
  local finisher = idx == w.combo
  local hx, hy = self:cx() + math.cos(a) * 16, self:cy() - 4 + math.sin(a) * 16
  local bolt, angles = w.ranged, {a}
  if finisher and w.volley then angles = {a - 0.12, a, a + 0.12}
  elseif finisher and w.finBolt then bolt = w.finBolt end
  game:firePlayerShot(self, bolt, hx, hy, angles, mul, ghost)
  if not ghost then
    self.swing = {a = a, t = 0, dur = math.min(0.22, w.rate * 0.7), idx = idx, wid = wid, shot = true}
    self.vx = self.vx - math.cos(a) * (finisher and 90 or 30)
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
function Player.drawWeapon(wid, hx, hy, ang, ext, pull)
  local g = love.graphics
  local w = D.weapons[wid] or D.weapons.spada
  local ca, sa = math.cos(ang), math.sin(ang)
  local len = w.len + (ext or 0)
  local px, py = -sa, ca
  local steel, gold, grip = {0.82, 0.85, 0.9}, D.brass, {0.36, 0.22, 0.12}
  local tx, ty = hx + ca * len, hy + sa * len
  local time = love.timer and love.timer.getTime() or 0
  if wid == "longbow" then
    -- a tall yew bow held across the aim line, string drawn back by `pull`
    pull = pull or 0
    local r = 20
    local bx, by = hx + ca * 6, hy + sa * 6
    local tipA = {bx + px * r - ca * 4, by + py * r - sa * 4}
    local tipB = {bx - px * r - ca * 4, by - py * r - sa * 4}
    g.setColor(0.5, 0.32, 0.16)
    g.setLineWidth(3)
    g.line(tipA[1], tipA[2], bx + px * r * 0.5 + ca * 4, by + py * r * 0.5 + sa * 4, bx + ca * 5, by + sa * 5,
      bx - px * r * 0.5 + ca * 4, by - py * r * 0.5 + sa * 4, tipB[1], tipB[2])
    g.setLineWidth(1)
    g.setColor(gold)
    g.rectangle("fill", bx + ca * 3 - 2, by + sa * 3 - 2, 4, 4)
    local nx, ny = bx - ca * (pull * 14), by - sa * (pull * 14)
    g.setColor(0.92, 0.9, 0.8)
    g.line(tipA[1], tipA[2], nx, ny, tipB[1], tipB[2])
    if pull > 0.05 then
      g.setColor(0.55, 0.4, 0.24)
      g.setLineWidth(2)
      g.line(nx, ny, nx + ca * 26, ny + sa * 26)
      g.setLineWidth(1)
      g.setColor(steel)
      g.polygon("fill", nx + ca * 30, ny + sa * 30, nx + ca * 25 + px * 3, ny + sa * 25 + py * 3, nx + ca * 25 - px * 3, ny + sa * 25 - py * 3)
    end
    return
  elseif wid == "staff" then
    -- a gnarled staff cradling an ember
    g.setLineWidth(3.5)
    g.setColor(0.42, 0.28, 0.15)
    g.line(hx - ca * 16, hy - sa * 16, tx, ty)
    g.setLineWidth(2)
    g.line(tx, ty, tx + ca * 6 + px * 5, ty + sa * 6 + py * 5)
    g.line(tx, ty, tx + ca * 6 - px * 5, ty + sa * 6 - py * 5)
    g.setLineWidth(1)
    local ox, oy = tx + ca * 7, ty + sa * 7
    local fl = 1 + 0.15 * math.sin(time * 12)
    g.setBlendMode("add")
    g.setColor(0.35, 0.12, 0.02)
    g.circle("fill", ox, oy, 14 * fl)
    g.setBlendMode("alpha")
    g.setColor(1, 0.5, 0.12)
    g.circle("fill", ox, oy, 5 * fl)
    g.setColor(1, 0.9, 0.55)
    g.circle("fill", ox, oy, 2.5)
    g.setColor(gold)
    g.rectangle("fill", hx + ca * 10 - 2, hy + sa * 10 - 2, 4, 4)
    return
  end
  if w.pole then
    -- moonglaive: a long ash haft and a silver crescent blade
    g.setLineWidth(3)
    g.setColor(0.45, 0.32, 0.2)
    g.line(hx - ca * 14, hy - sa * 14, tx, ty)
    g.setLineWidth(1)
    g.setColor(gold)
    g.rectangle("fill", tx - 2, ty - 2, 4, 4)
    g.setColor(0.8, 0.88, 1)
    g.polygon("fill", tx + px * 7, ty + py * 7, tx + ca * 18 + px * 4, ty + sa * 18 + py * 4, tx + ca * 22, ty + sa * 22,
      tx + ca * 12 - px * 2, ty + sa * 12 - py * 2, tx - px * 3, ty - py * 3)
    g.setColor(0.6, 0.85, 1, 0.8)
    g.line(tx + px * 5, ty + py * 5, tx + ca * 18 + px * 2, ty + sa * 18 + py * 2)
  elseif w.quake then
    -- dwarven warhammer: a stout haft and a gold-banded runed head
    g.setLineWidth(3)
    g.setColor(0.4, 0.26, 0.14)
    g.line(hx - ca * 4, hy - sa * 4, tx, ty)
    g.setLineWidth(1)
    g.push(); g.translate(tx, ty); g.rotate(ang)
    g.setColor(0.5, 0.52, 0.58)
    g.rectangle("fill", -7, -12, 14, 24, 2, 2)
    g.setColor(gold)
    g.rectangle("fill", -7, -4, 14, 3)
    g.rectangle("fill", -7, 2, 14, 3)
    g.setColor(0.4, 0.8, 1, 0.8)
    g.line(-3, -9, 3, -7, -3, -5)
    g.pop()
  elseif w.slow then
    -- runic greatsword: a broad blade etched with glowing blue runes
    g.push(); g.translate(hx, hy); g.rotate(ang)
    g.setColor(grip)
    g.rectangle("fill", -8, -2, 10, 4)
    g.setColor(gold)
    g.rectangle("fill", 1, -8, 4, 16, 1, 1)
    g.circle("fill", -9, 0, 3)
    g.setColor(steel)
    g.polygon("fill", 5, -5, len - 6, -4, len + 4, 0, len - 6, 4, 5, 5)
    g.setColor(0.6, 0.62, 0.7)
    g.line(6, 0, len - 2, 0)
    g.setColor(0.4, 0.8, 1, 0.65 + 0.3 * math.sin(time * 4))
    for k = 12, len - 10, 9 do
      g.line(k, -2, k + 3, 2)
      g.line(k + 3, -2, k + 5, 0)
    end
    g.pop()
  elseif w.twin then
    -- twin daggers with leaf-shaped blades
    for k = 0, 1 do
      local ox, oy = hx - px * 6 * k, hy - py * 6 * k
      local l2 = len - 2 * k
      g.setColor(steel)
      g.polygon("fill", ox + px * 2, oy + py * 2, ox + ca * l2 * 0.6 + px * 3, oy + sa * l2 * 0.6 + py * 3, ox + ca * l2, oy + sa * l2,
        ox + ca * l2 * 0.6 - px * 3, oy + sa * l2 * 0.6 - py * 3, ox - px * 2, oy - py * 2)
      g.setColor(gold)
      g.setLineWidth(2)
      g.line(ox + px * 4, oy + py * 4, ox - px * 4, oy - py * 4)
      g.setLineWidth(1)
    end
  elseif w.thrust then
    -- elven rapier: a needle blade with a swept golden basket
    g.setLineWidth(1.5)
    g.setColor(steel)
    g.line(hx, hy, tx, ty)
    g.setLineWidth(1)
    g.setColor(0.6, 1, 0.85, 0.6)
    g.line(hx + ca * 6, hy + sa * 6, hx + ca * len * 0.5, hy + sa * len * 0.5)
    g.setColor(gold)
    g.setLineWidth(1.5)
    g.arc("line", "open", hx, hy, 6, ang + 1.0, ang + 3.6)
    g.arc("line", "open", hx + ca * 2, hy + sa * 2, 4, ang - 2.2, ang - 0.4)
    g.setLineWidth(3)
    g.setColor(grip)
    g.line(hx - ca * 8, hy - sa * 8, hx, hy)
  else
    -- longsword: straight double-edged blade, gold crossguard and pommel
    g.setColor(steel)
    g.polygon("fill", hx + px * 2.2, hy + py * 2.2, tx - ca * 5 + px * 2, ty - sa * 5 + py * 2, tx, ty,
      tx - ca * 5 - px * 2, ty - sa * 5 - py * 2, hx - px * 2.2, hy - py * 2.2)
    g.setColor(0.6, 0.62, 0.7)
    g.line(hx, hy, tx - ca * 5, ty - sa * 5)
    g.setColor(gold)
    g.setLineWidth(3)
    g.line(hx + px * 6, hy + py * 6, hx - px * 6, hy - py * 6)
    g.setColor(grip)
    g.line(hx - ca * 7, hy - sa * 7, hx, hy)
    g.setColor(gold)
    g.circle("fill", hx - ca * 8, hy - sa * 8, 2.2)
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
    -- a fading spirit, waiting to be revived at a shrine
    local bob = math.sin(t * 3 + self.id) * 4
    g.setColor(0.8, 0.85, 1, 0.35)
    g.circle("line", cx, self:cy() + bob, 12)
    g.circle("fill", cx - 4, self:cy() + bob - 2, 1.5)
    g.circle("fill", cx + 4, self:cy() + bob - 2, 1.5)
    g.arc("line", "open", cx, self:cy() + bob + 18, 8, math.pi * 1.2, math.pi * 1.8)
    return
  end
  -- a halo tinted with the player's colour, and a ring at their feet, so you can find yourself
  g.setBlendMode("add")
  g.setColor(0.05 + c[1] * 0.07, 0.04 + c[2] * 0.07, 0.02 + c[3] * 0.07, 1)
  g.circle("fill", cx, self:cy(), 50)
  g.setColor(c[1] * 0.08, c[2] * 0.08, c[3] * 0.08, 1)
  g.circle("fill", cx, self:cy(), 30)
  g.setBlendMode("alpha")
  if not self:isRolling() then
    local fy = self.y + self.h + 1
    g.setColor(c[1], c[2], c[3], 0.25)
    g.ellipse("fill", cx, fy, 16, 4.5)
    g.setColor(math.min(1, c[1] + 0.35), math.min(1, c[2] + 0.35), math.min(1, c[3] + 0.35), 0.85)
    g.setLineWidth(2)
    g.ellipse("line", cx, fy, 16, 4.5)
    g.setLineWidth(1)
  end

  local x, y = self.x, self.y
  local blink = self.invuln > 0 and self.dashTime <= 0 and not self:hasShield() and math.floor(t * 20) % 2 == 0
  local a = blink and 0.4 or 1
  local flash = self.hurt > 0 and math.floor(self.hurt * 30) % 2 == 0
  local function col(r, gg, b) if flash then g.setColor(1, 1, 1, a) else g.setColor(r, gg, b, a) end end

  if self:isRolling() then
    -- a tumbling bundle of cloak
    self.rollSpin = (self.rollSpin or 0) + 0.35 * f
    local cy = self.y + self.h - 11
    col(c[1] * 0.55, c[2] * 0.55, c[3] * 0.55)
    g.ellipse("fill", cx - f * 10, cy + 2, 12, 7)
    col(c[1], c[2], c[3])
    g.circle("fill", cx, cy, 11)
    col(0.45, 0.3, 0.18)
    g.setLineWidth(3)
    g.line(cx + math.cos(self.rollSpin) * 10, cy + math.sin(self.rollSpin) * 10, cx - math.cos(self.rollSpin) * 10, cy - math.sin(self.rollSpin) * 10)
    g.setLineWidth(1)
    col(0.9, 0.75, 0.6)
    g.circle("fill", cx + math.cos(self.rollSpin + 1.6) * 7, cy + math.sin(self.rollSpin + 1.6) * 7, 4)
    return
  end
  -- the body is drawn twice: first as a dark silhouette nudged in four directions (an outline that
  -- separates the hero from any background), then normally on top
  local sil = false
  local function col(r, gg, b)
    if sil then g.setColor(0.03, 0.02, 0.05, a)
    elseif flash then g.setColor(1, 1, 1, a) else g.setColor(r, gg, b, a) end
  end
  local function drawBody()
    local x, y = x, y
    local cx = cx
    -- flowing cloak behind
    local flutter = math.sin(t * 8 + self.id) * 3 - math.min(8, math.abs(self.vx) / 40)
    col(c[1] * 0.62, c[2] * 0.62, c[3] * 0.62)
    g.polygon("fill", cx - f * 1, y + 7, cx - f * 7, y + 8, cx - f * (13 - flutter), y + 27, cx - f * 3, y + 25)
    -- legs: hose and tall boots
    local step = math.sin(self.walk * 1.6) * (self.onGround == false and 0 or 3)
    col(0.3, 0.26, 0.22)
    g.rectangle("fill", cx - 5 + step, y + 19, 4, 9)
    g.rectangle("fill", cx + 1 - step, y + 19, 4, 9)
    col(0.32, 0.2, 0.12)
    g.rectangle("fill", cx - 6 + step, y + 23, 6, 5)
    g.rectangle("fill", cx + 0 - step, y + 23, 6, 5)
    -- leather jerkin with a belt and a gold buckle
    col(0.5, 0.34, 0.2)
    g.rectangle("fill", x + 4, y + 9, 12, 13, 3, 3)
    col(0.4, 0.27, 0.16)
    g.line(cx - 1, y + 10, cx - 1, y + 20)
    col(0.22, 0.14, 0.08)
    g.rectangle("fill", x + 4, y + 17, 12, 2)
    col(D.brass[1], D.brass[2], D.brass[3])
    g.rectangle("fill", cx + f * 1 - 1.5, y + 16.5, 3, 3)
    -- cloak clasp and shoulders
    col(c[1], c[2], c[3])
    g.ellipse("fill", cx, y + 9, 7, 3)
    col(D.brass[1], D.brass[2], D.brass[3])
    g.circle("fill", cx + f * 2, y + 9, 1.5)
    -- head under a pointed hood
    col(0.9, 0.75, 0.6)
    g.circle("fill", cx + f, y + 5, 5)
    col(0.1, 0.08, 0.06)
    g.rectangle("fill", cx + f * 3, y + 4.5, 2, 2)
    col(c[1] * 0.85, c[2] * 0.85, c[3] * 0.85)
    g.arc("fill", "pie", cx + f * 0.5, y + 4.5, 6.5, math.pi, 2 * math.pi)
    g.rectangle("fill", cx - f * 4 - 2, y + 4, 4, 5)
    g.polygon("fill", cx - f * 5, y + 4, cx - f * 1, y - 1, cx - f * 9, y + 1 + math.sin(t * 6) * 1)
    g.rectangle("fill", cx - f * 6 - 1.5, y + 3, 3, 7)

  end
  sil = true
  for _, o in ipairs({{-1.5, 0}, {1.5, 0}, {0, -1.5}, {0, 1.5}}) do
    g.push(); g.translate(o[1], o[2]); drawBody(); g.pop()
  end
  sil = false
  drawBody()

  -- weapon / attack
  local wid = self:weaponId()
  local wd = D.weapons[wid] or D.weapons.spada
  local hx, hy = self:handPos()
  if self.parryT > 0 then
    local pa = self.aim
    Player.drawWeapon(wid, hx, hy, -math.pi / 2 + f * 0.25, 0)
    g.setColor(1, 0.85, 0.4, 0.9)
    g.setLineWidth(3)
    g.arc("line", "open", cx, self:cy(), 22, pa - 1.1, pa + 1.1)
    g.setLineWidth(1)
  elseif wd.ranged then
    -- bows and staves track the cursor; a shot snaps the string / flares the ember
    local s = self.swing
    local ang = self.aim
    local pull = 0.25
    if s and s.shot then
      local k = U.clamp(s.t / s.dur, 0, 1)
      ang = s.a
      pull = k < 0.25 and 0 or (k - 0.25) / 0.75 * 0.6
      if wid == "staff" and k < 0.5 then
        g.setBlendMode("add")
        g.setColor(0.4 * (1 - k * 2), 0.15 * (1 - k * 2), 0.02)
        g.circle("fill", hx + math.cos(ang) * (wd.len + 7), hy + math.sin(ang) * (wd.len + 7), 22)
        g.setBlendMode("alpha")
      end
    elseif self.swingTimer and self.swingTimer > 0 then
      pull = 0.1
    else
      pull = 0.6
    end
    Player.drawWeapon(wid, hx, hy, ang, 0, pull)
  elseif self.swing then
    local s = self.swing
    local k = U.clamp(s.t / s.dur, 0, 1)
    local e = 1 - (1 - k) * (1 - k)
    local reach = wd.reach * (self.isLocal and self.stats.reach or 1)
    if wd.thrust then
      Player.drawWeapon(wid, hx, hy, s.a, math.sin(k * math.pi) * reach * 0.55)
      g.setColor(0.85, 1, 0.9, (1 - k) * 0.6)
      g.setLineWidth(2)
      g.line(hx, hy, hx + math.cos(s.a) * reach, hy + math.sin(s.a) * reach)
    else
      local arc = wd.arc * (s.idx == wd.combo and 1.25 or 1)
      local dir = (s.idx % 2 == 1) and 1 or -1
      local a0, a1 = s.a - dir * arc / 2, s.a + dir * arc / 2
      local cur = U.lerp(a0, a1, e)
      local lo, hi = math.min(a0, cur), math.max(a0, cur)
      local trail = wd.slow and {0.45, 0.8, 1} or {1, 0.9, 0.6}
      g.setColor(trail[1], trail[2], trail[3], 0.55 * (1 - k))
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
    -- arcane ward: a ring of turning runes
    g.setColor(0.6, 0.5, 1, 0.16)
    g.circle("fill", cx, self:cy(), 27)
    g.setColor(0.75, 0.6, 1, 0.9)
    g.setLineWidth(2)
    g.circle("line", cx, self:cy(), 27)
    g.setLineWidth(1)
    for k = 0, 5 do
      local a0 = t * 2 + k * math.pi / 3
      local rx, ry = cx + math.cos(a0) * 27, self:cy() + math.sin(a0) * 27
      g.polygon("fill", rx, ry - 3.5, rx + 3.5, ry, rx, ry + 3.5, rx - 3.5, ry)
    end
  end
  if self:hasBarrier() then
    g.setColor(0.55, 0.9, 1, 0.8)
    g.setLineWidth(1.5)
    g.polygon("line", cx, self.y - 8, cx + 16, self.y + 6, cx + 12, self.y + 28, cx - 12, self.y + 28, cx - 16, self.y + 6)
    g.setLineWidth(1)
  end
  if self.isLocal and self.overTime > 0 then
    g.setColor(0.9, 0.2, 0.15, 0.6)
    g.circle("line", cx, self:cy(), 20 + math.sin(t * 20) * 2)
  end
  if self.isLocal and self.riposteT > 0 then
    g.setColor(1, 0.85, 0.3, 0.8)
    g.circle("line", cx, self:cy(), 16 + math.sin(t * 25) * 2)
  end
  if self.isLocal and self:hasRelic("hawk") then
    -- the spirit hawk circling overhead
    local hx, hy = cx + math.cos(t * 2) * 22, self.y - 22 + math.sin(t * 4) * 3
    local flap = math.sin(t * 14) * 4
    g.setColor(0.65, 0.9, 1, 0.85)
    g.polygon("fill", hx - 9, hy - flap, hx, hy + 2, hx + 9, hy - flap, hx, hy - 2)
    g.circle("fill", hx + (math.sin(t * 2) > 0 and -3 or 3), hy - 1, 2)
  end
  if self.isLocal and self:hasRelic("bloodpact") and self.hp < self.maxHp * 0.4 then
    g.setColor(0.9, 0.1, 0.15, 0.5 + 0.3 * math.sin(t * 10))
    g.setLineWidth(2)
    g.circle("line", cx, self:cy(), 22)
    g.setLineWidth(1)
  end
  -- a "P1" tag with a pointer, always shown
  do
    local tag = "P" .. self.id
    local ty = self.y - 34 + math.sin(t * 4 + self.id) * 2
    local bright = {math.min(1, c[1] + 0.35), math.min(1, c[2] + 0.35), math.min(1, c[3] + 0.35)}
    g.setFont(Fonts.tiny)
    local tw = Fonts.tiny:getWidth(tag) + 14
    g.setColor(0.05, 0.04, 0.1, 0.9)
    g.rectangle("fill", cx - tw / 2, ty - 10, tw, 19, 5, 5)
    g.setColor(bright)
    g.setLineWidth(2)
    g.rectangle("line", cx - tw / 2, ty - 10, tw, 19, 5, 5)
    g.setLineWidth(1)
    g.polygon("fill", cx - 5, ty + 9, cx + 5, ty + 9, cx, ty + 15)
    g.setColor(1, 1, 1)
    g.printf(tag, cx - 30, ty - 10, 60, "center")
  end
  if game.multiplayer then
    if not self.isLocal then
      g.setColor(0.05, 0.05, 0.05, 0.7)
      g.rectangle("fill", cx - 15, self.y - 9, 30, 4)
      g.setColor(D.crimson)
      g.rectangle("fill", cx - 15, self.y - 9, 30 * U.clamp(self.hp / self.maxHp, 0, 1), 4)
    end
  end
end

return Player
